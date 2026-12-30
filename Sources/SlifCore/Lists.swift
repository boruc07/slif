import Foundation

/// The AI reads and writes lists the way you'd type them: "- item" or "1. item",
/// indented two spaces per level. That lets it change a list, not just its words.
struct ListLine {
    let depth: Int
    let ordered: Bool
    let text: String

    init?(_ line: String) {
        let pattern = try! NSRegularExpression(pattern: "^( *)([-*•]|\\d{1,3}[.)]) +(\\S.*)$")
        guard let match = pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        let part = { String(line[Range(match.range(at: $0), in: line)!]) }
        depth = part(1).count / 2
        ordered = part(2).first!.isNumber
        text = part(3)
    }

    static func prefix(depth: Int, number: Int?) -> String {
        String(repeating: "  ", count: depth) + (number.map { "\($0). " } ?? "- ")
    }

    /// Numbers ordered items, restarting for each new list and level.
    struct Counter {
        private var counts: [Int: Int] = [:]
        mutating func next(depth: Int, ordered: Bool) -> Int? {
            counts = counts.filter { $0.key <= depth }
            guard ordered else { counts[depth] = nil; return nil }
            counts[depth, default: 0] += 1
            return counts[depth]
        }
    }

    /// True if a list in this text has no blank line before or after it.
    static func isTight(_ text: String) -> Bool {
        let lines = text.components(separatedBy: "\n")
        let isItem = lines.map { ListLine($0) != nil }, isBlank = lines.map { $0.allSatisfy(\.isWhitespace) }
        return isItem.contains(true) && !lines.indices.dropLast().contains { (isBlank[$0] && isItem[$0 + 1]) || (isItem[$0] && isBlank[$0 + 1]) }
    }

    /// Splits a text into runs of list lines and runs of everything else.
    /// Blank lines between two items belong to the list, so they can't add gaps.
    static func runs(_ text: String, tight: Bool) -> [(items: [ListLine], text: String)] {
        let lines = text.components(separatedBy: "\n")
        var runs: [(items: [ListLine], text: [String])] = []
        for (index, line) in lines.enumerated() {
            if let item = ListLine(line) {
                if runs.last?.items.isEmpty == false { runs[runs.count - 1].items.append(item) }
                else { runs.append(([item], [])) }
            } else if line.allSatisfy(\.isWhitespace), runs.last?.items.isEmpty == false,
                      lines[(index + 1)...].first(where: { !$0.allSatisfy(\.isWhitespace) }).flatMap(ListLine.init) != nil {
                continue
            } else if runs.last?.items.isEmpty == true {
                runs[runs.count - 1].text.append(line)
            } else {
                runs.append(([], [line]))
            }
        }
        // If your lists had no gaps around them, don't let the AI add any.
        if tight {
            func blank(_ line: String?) -> Bool { line?.allSatisfy(\.isWhitespace) == true }
            for i in runs.indices where runs[i].items.isEmpty {
                while i > 0, blank(runs[i].text.first) { runs[i].text.removeFirst() }
                while i < runs.count - 1, blank(runs[i].text.last) { runs[i].text.removeLast() }
            }
            runs.removeAll { $0.items.isEmpty && $0.text.isEmpty }
        }
        return runs.map { ($0.items, $0.text.joined(separator: "\n")) }
    }
}
