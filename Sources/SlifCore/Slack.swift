import Foundation

/// Slack puts no HTML on the clipboard. Its formatting lives in a "slack/texty" entry:
/// a list of pieces ("ops"), each with text and optional attributes such as bold or link.
/// It is packed inside Chromium's custom clipboard data.
public enum Slack {
    /// The clipboard type Chromium apps (Slack, Chrome) use for their own formats.
    public static let pasteboardType = "org.chromium.web-custom-data"

    /// Unpacks Chromium's custom data: a size, a count, then pairs of UTF-16 strings padded to 4 bytes.
    public static func customData(_ data: Data) -> [String: String] {
        let bytes = [UInt8](data)
        var position = 4   // skip the total size
        func number() -> Int? {
            guard position + 4 <= bytes.count else { return nil }
            defer { position += 4 }
            return (0..<4).reduce(0) { $0 | Int(bytes[position + $1]) << (8 * $1) }
        }
        func string() -> String? {
            guard let length = number(), length <= (bytes.count - position) / 2 else { return nil }
            let units = (0..<length).map { UInt16(bytes[position + $0 * 2]) | UInt16(bytes[position + $0 * 2 + 1]) << 8 }
            position += (length * 2 + 3) / 4 * 4
            return String(decoding: units, as: UTF16.self)
        }
        var result: [String: String] = [:]
        for _ in 0..<min(number() ?? 0, 64) {
            guard let key = string(), let value = string() else { break }
            result[key] = value
        }
        return result
    }

    /// The reverse of `customData`, used to put an edited message back.
    public static func pack(_ entries: [(String, String)]) -> Data {
        var body: [UInt8] = []
        func number(_ n: Int) { body += (0..<4).map { UInt8(n >> (8 * $0) & 255) } }
        func string(_ s: String) {
            number(s.utf16.count)
            for unit in s.utf16 { body += [UInt8(unit & 255), UInt8(unit >> 8)] }
            while body.count % 4 != 0 { body.append(0) }
        }
        number(entries.count)
        for (key, value) in entries { string(key); string(value) }
        let size = body.count
        return Data((0..<4).map { UInt8(size >> (8 * $0) & 255) } + body)
    }
}

/// A Slack message turned into marked text for the AI, and back.
/// Same idea as `RichText`: the AI only ever sees words and numbered markers.
public struct SlackMessage {
    public typealias Op = [String: Any]

    public let marked: String
    /// `<tN>…</tN>`: bold, italic, link and so on. `isLine` marks a list item or quote line.
    private let pairs: [Int: (attributes: [String: Any], isLine: Bool)]
    /// `<xN/>`: mentions, emoji, code. Put back exactly as they were.
    private let atoms: [Int: (ops: [Op], plain: String, endsLine: Bool)]
    private let hasList: Bool
    private let readsLists: Bool
    /// True if pasting plain text would lose something.
    public var hasMarkers: Bool { !pairs.isEmpty || !atoms.isEmpty || hasList }
    /// Numbers from here up stand for list lines in the answer.
    private static let listIDs = 10_000

    /// Returns nil if this isn't a Slack message we fully understand.
    public init?(customData data: Data) {
        guard let texty = Slack.customData(data)["slack/texty"] else { return nil }
        self.init(texty: texty)
    }

    public init?(texty: String) {
        guard let json = try? JSONSerialization.jsonObject(with: Data(texty.utf8)) as? [String: Any],
              let ops = json["ops"] as? [Op] else { return nil }

        // Group the pieces into lines. In Slack, a line's style (list, quote) sits on its line break.
        var lines: [(pieces: [Op], style: [String: Any], hasBreak: Bool)] = []
        var current: [Op] = []
        for op in ops {
            let attributes = op["attributes"] as? [String: Any] ?? [:]
            guard let text = op["insert"] as? String else {
                guard op["insert"] is [String: Any] else { return nil }
                current.append(op)
                continue
            }
            if looksLikeMarker(text) { return nil }
            for (index, part) in text.components(separatedBy: "\n").enumerated() {
                if index > 0 {
                    lines.append((current, attributes, true))
                    current = []
                }
                if !part.isEmpty { current.append(Self.op(part, attributes)) }
            }
        }
        if !current.isEmpty { lines.append((current, [:], false)) }

        var out = "", n = 0, i = 0
        var pairs: [Int: (attributes: [String: Any], isLine: Bool)] = [:]
        var atoms: [Int: (ops: [Op], plain: String, endsLine: Bool)] = [:]

        var hasList = false, numbers = ListLine.Counter()

        func add(_ piece: Op) {
            let attributes = piece["attributes"] as? [String: Any] ?? [:]
            let text = piece["insert"] as? String
            if text == nil || attributes["slackmention"] != nil || attributes["code"] != nil {
                n += 1
                atoms[n] = ([piece], text ?? "", false)
                out += "<x\(n)/>"
            } else if attributes.isEmpty {
                out += text!
            } else {
                n += 1
                pairs[n] = (attributes, false)
                out += "<t\(n)>\(text!)</t\(n)>"
            }
        }

        while i < lines.count {
            let line = lines[i]
            if line.style["code-block"] != nil {
                // A whole code block is one untouchable object.
                var block: [Op] = [], plain: [String] = []
                while i < lines.count, lines[i].style["code-block"] != nil {
                    block += lines[i].pieces + [Self.op("\n", lines[i].style)]
                    plain.append(lines[i].pieces.compactMap { $0["insert"] as? String }.joined())
                    i += 1
                }
                n += 1
                atoms[n] = (block, plain.joined(separator: "\n"), true)
                out += "<x\(n)/>" + (i < lines.count ? "\n" : "")
                continue
            }
            if let kind = line.style["list"] as? String, ["bullet", "ordered"].contains(kind),
               Set(line.style.keys).isSubset(of: ["list", "indent"]) {
                // List lines are written the way you'd type them, so the AI can change them.
                let depth = line.style["indent"] as? Int ?? 0
                out += ListLine.prefix(depth: depth, number: numbers.next(depth: depth, ordered: kind == "ordered"))
                line.pieces.forEach(add)
                if i < lines.count - 1 { out += "\n" }
                hasList = true
                i += 1
                continue
            }
            numbers = ListLine.Counter()
            if line.style.isEmpty {
                line.pieces.forEach(add)
                if line.hasBreak { out += "\n" }
            } else {
                n += 1
                let id = n
                pairs[id] = (line.style, true)
                out += "<t\(id)>"
                line.pieces.forEach(add)
                out += "</t\(id)>" + (i < lines.count - 1 ? "\n" : "")
            }
            i += 1
        }
        self.marked = out
        self.pairs = pairs
        self.atoms = atoms
        self.hasList = hasList
        self.readsLists = hasList || !out.components(separatedBy: "\n").contains { ListLine($0) != nil }
    }

    /// Rebuilds the Slack message from the AI's answer.
    /// Returns nil if any marker was lost, duplicated or badly nested.
    public func rebuild(_ edited: String) -> (texty: String, plain: String)? {
        let pattern = try! NSRegularExpression(pattern: "<(/?)([tx])(\\d+)(/?)>")
        var pairs = pairs, edited = edited
        if readsLists {
            var id = Self.listIDs
            edited = ListLine.runs(edited, tight: ListLine.isTight(marked)).map { run in
                guard !run.items.isEmpty else { return run.text }
                return run.items.map { item in
                    var style: [String: Any] = ["list": item.ordered ? "ordered" : "bullet"]
                    if item.depth > 0 { style["indent"] = item.depth }
                    pairs[id] = (style, true)
                    defer { id += 1 }
                    return "<t\(id)>\(item.text)</t\(id)>"
                }.joined(separator: "\n")
            }.joined(separator: "\n")
        }
        let ns = edited as NSString
        var ops: [Op] = [], plain = "", stack: [Int] = [], seen = Set<Int>(), position = 0
        var swallowBreak = false   // the line break after a list item is already written

        var atLineStart: Bool { (ops.last?["insert"] as? String)?.hasSuffix("\n") ?? ops.isEmpty }
        func append(_ text: String, _ attributes: [String: Any]) {
            guard !text.isEmpty else { return }
            ops.append(Self.op(text, attributes))
            plain += text
        }
        func addText(_ text: String) {
            var text = text
            if swallowBreak, !text.isEmpty {
                if text.hasPrefix("\n") { text.removeFirst() }
                swallowBreak = false
            }
            var inline: [String: Any] = [:], line: [String: Any] = [:]
            for id in stack {
                guard let pair = pairs[id] else { continue }
                if pair.isLine { line = pair.attributes } else { inline.merge(pair.attributes) { $1 } }
            }
            for (index, part) in text.components(separatedBy: "\n").enumerated() {
                if index > 0 { append("\n", line) }
                append(part, inline)
            }
        }

        for match in pattern.matches(in: edited, range: NSRange(location: 0, length: ns.length)) {
            addText(ns.substring(with: NSRange(location: position, length: match.range.location - position)))
            position = match.range.location + match.range.length
            let closing = ns.substring(with: match.range(at: 1)) == "/"
            let kind = ns.substring(with: match.range(at: 2))
            guard let id = Int(ns.substring(with: match.range(at: 3))) else { return nil }
            swallowBreak = false
            if kind == "x" {
                guard let atom = atoms[id], !closing, seen.insert(id).inserted else { return nil }
                if atom.endsLine, !atLineStart { append("\n", [:]) }
                ops += atom.ops
                plain += atom.plain + (atom.endsLine ? "\n" : "")
                swallowBreak = atom.endsLine
            } else if closing {
                guard let pair = pairs[id], stack.popLast() == id else { return nil }
                if pair.isLine {
                    append("\n", pair.attributes)
                    swallowBreak = true
                }
            } else {
                guard let pair = pairs[id], seen.insert(id).inserted else { return nil }
                if pair.isLine {
                    guard stack.isEmpty else { return nil }
                    if !atLineStart { append("\n", [:]) }
                }
                stack.append(id)
            }
        }
        addText(ns.substring(from: position))
        guard stack.isEmpty, seen.filter({ $0 < Self.listIDs }).count == self.pairs.count + atoms.count,
              let data = try? JSONSerialization.data(withJSONObject: ["ops": ops], options: .withoutEscapingSlashes)
        else { return nil }
        return (String(decoding: data, as: UTF8.self), plain.trimmingCharacters(in: .newlines))
    }

    private static func op(_ text: String, _ attributes: [String: Any]) -> Op {
        attributes.isEmpty ? ["insert": text] : ["insert": text, "attributes": attributes]
    }
}
