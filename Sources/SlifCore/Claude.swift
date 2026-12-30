import Foundation

/// The one network call. Swift has no official Anthropic SDK, so this is plain HTTPS.
public struct Claude: Sendable {
    public static let defaultModel = "claude-haiku-5-5"
    /// The models offered in Settings.
    public static let models: [(id: String, name: String, note: String)] = [
        (defaultModel, "Claude Haiku 5.5", "Fastest and cheapest. Right for most messages"),
        ("claude-sonnet-5-6", "Claude Sonnet 5.6", "Better rewrites, slower, costs about 20x Haiku"),
        ("claude-opus-5-6", "Claude Opus 5.6", "Most capable, slowest, costs about 40x Haiku"),
    ]

    /// How hard the model works on an answer.
    public enum Effort: String, CaseIterable, Sendable {
        case low, medium, high
        public var title: String { rawValue.capitalized }
    }

    public var apiKey: String
    public var model: String
    public var effort: Effort

    public init(apiKey: String, model: String = Claude.defaultModel, effort: Effort = .low) {
        self.apiKey = apiKey
        self.model = model
        self.effort = effort
    }

    public enum Failure: LocalizedError, Equatable {
        case noKey, badKey, noCredit, busy, offline, declined, tooLong, other(String)
        public var errorDescription: String? {
            switch self {
            case .noKey: "Add your API key in Settings"
            case .badKey: "The API key was rejected"
            case .noCredit: "Your Claude API credit has run out"
            case .busy: "Claude is busy, try again"
            case .offline: "Can't reach Claude"
            case .declined: "Claude declined this text"
            case .tooLong: "This text is too long"
            case .other(let message): message
            }
        }
    }

    public func request(system: String, message: String, instruction: String = "") throws -> URLRequest {
        guard !apiKey.isEmpty else { throw Failure.noKey }
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        // Following an instruction of yours takes more care than fixing typos.
        let effort = instruction.isEmpty || self.effort != .low ? self.effort : .medium
        // More effort means more time before the answer arrives.
        request.timeoutInterval = effort == .low && model == Claude.defaultModel ? 30 : 90
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": system,
            "messages": [["role": "user", "content": Claude.content(message, instruction)]],
        ]
        if Claude.models.contains(where: { $0.id == model }) {
            body["output_config"] = ["effort": effort.rawValue]
        }
        if model == Claude.defaultModel {
            // Fixing a sentence needs no "thinking" step; at low effort it is off to keep replies fast.
            if effort == .low { body["thinking"] = ["type": "disabled"] }
        } else if Claude.models.contains(where: { $0.id == model }) {
            // If a safety filter wrongly declines a message, Anthropic retries it on another model.
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
            body["fallbacks"] = "default"
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Small models follow an instruction far better when it sits right next to the text.
    static func content(_ message: String, _ instruction: String) -> String {
        let text = "<message>\n\(message)\n</message>"
        if instruction.isEmpty { return text }
        return "Instruction for this edit: \(instruction)\nThe edited message must clearly show this change.\n\n\(text)"
    }

    public static func parse(status: Int, data: Data) throws -> String {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let message = (json?["error"] as? [String: Any])?["message"] as? String ?? ""
        switch status {
        case 200: break
        case 401, 403: throw Failure.badKey
        case 429, 500..<600: throw Failure.busy
        default:
            throw message.localizedCaseInsensitiveContains("credit balance") ? Failure.noCredit
                : Failure.other(message.isEmpty ? "Claude returned error \(status)" : message)
        }
        switch json?["stop_reason"] as? String {
        case "end_turn", "stop_sequence": break
        case "max_tokens": throw Failure.tooLong   // never paste a half-finished answer
        default: throw Failure.declined
        }
        var text = (json?["content"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("<message>"), text.hasSuffix("</message>") {
            text = String(text.dropFirst(9).dropLast(10)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !text.isEmpty else { throw Failure.declined }
        return text
    }

    /// Opens the connection while the text is still being copied, to save a round trip.
    public static func warmUp() {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/")!)
        request.httpMethod = "HEAD"
        URLSession.shared.dataTask(with: request).resume()
    }

    public func edit(system: String, message: String, instruction: String = "") async throws -> String {
        let request = try request(system: system, message: message, instruction: instruction)
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw Failure.offline }
        return try Self.parse(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
    }
}
