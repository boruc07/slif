// The whole job: copy the text, ask Claude, check the answer, paste it back.
import AppKit
import os
import SlifCore

@MainActor
final class Engine {
    private let settings: Settings
    private let label: LabelController
    private let icon: (AppDelegate.IconState) -> Void
    private var busy = false
    /// Read with: log show --last 1h --predicate 'subsystem == "dev.slif.app"'. Timings only, never your text.
    private let log = Logger(subsystem: "dev.slif.app", category: "timing")

    init(settings: Settings, label: LabelController, icon: @escaping (AppDelegate.IconState) -> Void) {
        self.settings = settings
        self.label = label
        self.icon = icon
    }

    func run(_ requested: Mode, instruction: String = "") {
        guard !busy, let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        guard Selection.isTrusted(prompt: true) else { return fail("Allow Slif under Accessibility first", app) }
        guard !settings.readingKey else { return fail("Allow Slif in the Keychain dialog first", app) }
        guard !settings.apiKey.isEmpty else { return fail(Claude.Failure.noKey.localizedDescription, app) }
        busy = true
        Task {
            await perform(requested, instruction: instruction, app: app)
            busy = false
        }
    }

    private func perform(_ requested: Mode, instruction: String, app: NSRunningApplication) async {
        let started = Date()
        Claude.warmUp()
        label.show(.working(requested), near: app)
        guard let captured = await Selection.capture(app: app, wholeField: settings.wholeField,
                                                     protectNotion: settings.protectNotion) else {
            return fail("Select some text first", app)
        }

        let job: Job
        do {
            job = try Job(text: captured.text, html: captured.html, custom: captured.custom,
                          requested: requested, instruction: instruction, prompts: settings.prompts)
        } catch {
            return fail(error.localizedDescription, app)
        }
        let mode = job.mode
        icon(.busy)
        label.show(.working(mode), near: app)

        let copied = Date()
        let kind = captured.custom != nil ? "Slack" : captured.html != nil ? "formatted" : "plain"
        log.notice("\(mode.isBuiltIn ? mode.id : "custom", privacy: .public): \(job.message.count) characters, \(kind, privacy: .public), extra instruction \(job.instruction.count) characters")
        var exchange = "TYPE \(mode.name)\nINSTRUCTION \(job.instruction)\nMESSAGE\n\(job.message)\n"
        if let html = captured.html { exchange += "\nHTML\n\(html)\n" }
        defer { keepForDebugging(exchange) }
        do {
            let claude = settings.claude
            let outcomeOfAsking = try await job.perform(ask: { system in
                let answer = try await claude.edit(system: system, message: job.message, instruction: job.instruction)
                exchange += "\nANSWER\n\(answer)\n"
                return answer
            }, notes: { [log] note in
                log.notice("\(note, privacy: .public)")
                exchange += "PROBLEM \(note)\n"
            })
            let answered = Date()
            let copyTime = copied.timeIntervalSince(started), claudeTime = answered.timeIntervalSince(copied)
            log.notice("copy \(copyTime, format: .fixed(precision: 2))s (keys held \(Selection.keyWait, format: .fixed(precision: 2))s), Claude \(claudeTime, format: .fixed(precision: 2))s")
            guard let result = outcomeOfAsking else { return finish(mode, job.instruction.isEmpty ? "Already good" : "Claude left it unchanged", app) }
            let pasting = Date()
            let outcome = await Selection.replace(captured, with: result.edited)
            guard outcome == .replaced else {
                log.notice("not pasted: \(outcome == .switchedApp ? "switched app" : "selection did not match", privacy: .public)")
                icon(.failed)
                let why = outcome == .switchedApp ? "You switched apps, so nothing was replaced"
                                                  : "Couldn't confirm the selection, nothing replaced"
                label.show(.message(why, button: "Copy", action: { [label] in
                    Selection.write(result.edited)
                    label.hide()
                }), near: app)
                return
            }
            log.notice("pasted: paste step \(Date().timeIntervalSince(pasting), format: .fixed(precision: 2))s, \(Date().timeIntervalSince(started), format: .fixed(precision: 2))s in total")
            let edits = countEdits(job.message, result.answer)
            let done = switch mode.id {
            case "fix": "\(edits) \(edits == 1 ? "fix" : "fixes")"
            case "flow": "Rewritten"
            case "concise": "Shortened"
            default: "Done"
            }
            finish(mode, done, app)
        } catch {
            log.notice("failed: \(error.localizedDescription, privacy: .public)")
            fail(error.localizedDescription, app, retry: (requested, instruction))
        }
    }

    /// Off unless you turn it on: `defaults write dev.slif.app debug -bool true`.
    /// Keeps only the last message and answer, in a file on this Mac, to find out why an edit failed.
    private func keepForDebugging(_ exchange: String) {
        guard UserDefaults.standard.bool(forKey: "debug") else { return }
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Slif")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data(exchange.utf8).write(to: folder.appendingPathComponent("last-exchange.txt"))
    }

    private func finish(_ mode: Mode, _ text: String, _ app: NSRunningApplication) {
        icon(.done)
        switch settings.finish {
        case .label: label.show(.done(mode, text), near: app)
        case .tick: label.show(.done(mode, nil), near: app)
        case .none: label.hide()
        }
    }

    private func fail(_ text: String, _ app: NSRunningApplication, retry: (Mode, String)? = nil) {
        icon(.failed)
        label.show(.message(text, button: retry == nil ? nil : "Retry", action: { [weak self] in
            self?.label.hide()
            if let retry { self?.run(retry.0, instruction: retry.1) }
        }), near: app)
    }
}
