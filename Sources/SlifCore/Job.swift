import Foundation

/// The edited message, in every format the app needs.
public struct Edited: Equatable, Sendable {
    public let plain: String
    public var html: String?
    public var custom: Data?

    public init(plain: String, html: String? = nil, custom: Data? = nil) {
        (self.plain, self.html, self.custom) = (plain, html, custom)
    }
}

/// Text that already looks like a formatting marker, such as "<t1>".
func looksLikeMarker(_ text: String) -> Bool {
    text.range(of: "</?[txlg]\\d+/?>", options: .regularExpression) != nil
}

/// One edit from start to finish, minus the parts that need a screen or a network:
/// what to send to the AI, and what to do with its answer.
public struct Job {
    public enum Failure: LocalizedError, Equatable {
        case unreadableFormatting, lostFormatting, noInstructions, addedText
        public var errorDescription: String? {
            switch self {
            case .unreadableFormatting: "Couldn't read the formatting, text unchanged"
            case .lostFormatting: "Couldn't keep the formatting, text unchanged"
            case .noInstructions: "This type has no instructions yet"
            case .addedText: "Claude added extra text, nothing changed"
            }
        }
    }

    public let mode: Mode
    public let system: String
    public let message: String
    /// What you typed for this message only, or empty.
    public let instruction: String
    private let slack: SlackMessage?
    private let rich: RichText?
    private let hadKeyword: Bool

    public init(text: String, html: String? = nil, custom: Data? = nil, requested: Mode,
                instruction: String = "", prompts: Prompts) throws {
        var slack: SlackMessage?, rich: RichText?
        if let custom, Slack.customData(custom)["slack/texty"] != nil {
            // Slack has its own format and ignores HTML.
            guard let parsed = SlackMessage(customData: custom) else { throw Failure.unreadableFormatting }
            if parsed.hasMarkers { slack = parsed }
        } else if let html {
            rich = RichText(html: html)
            if rich == nil, html.range(of: "<(a|b|strong|em|i|code|pre|ul|ol)[ >]", options: .regularExpression) != nil {
                throw Failure.unreadableFormatting
            }
            if rich?.hasMarkers == false { rich = nil }
        }
        let stripped = stripKeyword(slack?.marked ?? rich?.marked ?? text)
        let mode = stripped.keyword ? prompts.mode("flow") ?? .flow : requested
        guard !mode.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.noInstructions }
        var system = prompts.system(for: mode, protected: slack != nil || rich != nil)
        let extra = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty {
            system += """


            Extra instruction from the author, for this message only:
            \(extra)

            This instruction takes priority over the mode and every rule above wherever they conflict, including \
            the ones about length, wording, structure and adding content. Make sure the change it asks for is \
            clearly visible. Do not answer "\(nothingToChange)". Still return only the edited message.
            """
            // Your writing habits are how you write, so an instruction about tone doesn't drop them.
            if !prompts.habits.isEmpty {
                system += "\n\nThe author's writing habits still apply, unless the instruction itself asks otherwise:\n"
                    + Habit.allCases.filter(prompts.habits.contains).map { "* " + $0.rule }.joined(separator: "\n")
            }
        }
        self.mode = mode
        self.system = system
        self.message = stripped.text
        self.instruction = extra
        self.slack = slack
        self.rich = rich
        self.hadKeyword = stripped.keyword
    }

    /// Returns nil when there is nothing to change.
    public func finish(_ answer: String) throws -> (edited: Edited, answer: String)? {
        var answer = answer
        let unchanged = answer.trimmingCharacters(in: CharacterSet(charactersIn: ".")) == nothingToChange
        if unchanged || answer == message {
            if !hadKeyword { return nil }
            answer = message   // nothing to fix, but the "bf" keyword still has to go
        }
        // Fixing typos barely changes the length. Much longer means notes or a reply crept in.
        if mode.id == Mode.fix.id, instruction.isEmpty, answer.count > message.count * 3 / 2 + 40 { throw Failure.addedText }
        if let slack {
            guard let rebuilt = slack.rebuild(answer) else { throw Failure.lostFormatting }
            let custom = Slack.pack([("public.utf8-plain-text", rebuilt.plain), ("slack/texty", rebuilt.texty)])
            return (Edited(plain: rebuilt.plain, custom: custom), answer)
        }
        if let rich {
            guard let rebuilt = rich.rebuild(answer) else { throw Failure.lostFormatting }
            return (Edited(plain: rebuilt.plain, html: rebuilt.html), answer)
        }
        return (Edited(plain: answer), answer)
    }

    /// Asks the AI, and gives it one more try if the first answer can't be used.
    /// `ask` gets the system prompt. `notes` say what went wrong, without any of your words.
    public func perform(ask: (String) async throws -> String,
                        notes: (String) -> Void = { _ in }) async throws -> (edited: Edited, answer: String)? {
        let first = try await ask(system)
        let correction: String
        do {
            if let result = try finish(first) { return result }
            notes(first == message ? "the same text came back" : "the answer was \"\(nothingToChange)\"")
            // Nothing to change is a fine answer, unless you asked for something.
            if instruction.isEmpty { return nil }
            correction = "Your previous answer left the message unchanged. Apply the instruction now."
        } catch Failure.addedText {
            notes("the answer had extra text")
            correction = "Your previous answer added text that is not part of the message. Return only the corrected message."
        } catch Failure.lostFormatting {
            let broken = markerProblem(first)
            notes("formatting markers broken: \(broken)")
            correction = "Your previous answer broke the formatting markers (\(broken)). Answer again, using every marker from the message exactly once."
        }
        return try finish(try await ask(system + "\n\n" + correction))
    }

    /// Which markers the answer lost, repeated or invented.
    func markerProblem(_ answer: String) -> String {
        func count(_ text: String) -> [String: Int] {
            let pattern = try! NSRegularExpression(pattern: "</?[tx]\\d+/?>")
            var found: [String: Int] = [:]
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                found[String(text[Range(match.range, in: text)!]), default: 0] += 1
            }
            return found
        }
        let wanted = count(message), got = count(answer)
        let missing = wanted.keys.filter { got[$0, default: 0] < wanted[$0]! }.sorted()
        let extra = got.keys.filter { got[$0]! > wanted[$0, default: 0] }.sorted()
        var parts: [String] = []
        if !missing.isEmpty { parts.append("missing " + missing.joined(separator: " ")) }
        if !extra.isEmpty { parts.append("extra " + extra.joined(separator: " ")) }
        return parts.isEmpty ? "wrong order or nesting" : parts.joined(separator: ", ")
    }
}
