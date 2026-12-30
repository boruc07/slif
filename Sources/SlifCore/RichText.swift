import Foundation

/// Keeps formatting safe while the AI edits the words.
///
/// The HTML from the clipboard is turned into plain text with numbered markers
/// (`<t1>bold</t1>`, `<x2/>` for a mention). The AI never sees real HTML.
/// Afterwards we check every marker survived, and only then rebuild the HTML.
public struct RichText: Sendable {
    public let marked: String
    private let pairs: [Int: (open: String, close: String, isBlock: Bool)]
    private let atoms: [Int: (html: String, plain: String)]
    private let prefix: String
    private let suffix: String
    /// Line breaks added only so the AI can read blocks as separate lines.
    private let breakBefore: Set<Int>
    private let breakAfter: Set<Int>
    private let lists: [ListBlock]
    /// Whether "- " and "1. " in the answer mean a list, rather than characters you typed.
    private let readsLists: Bool
    /// True if pasting plain text would lose something.
    public let hasMarkers: Bool

    private indirect enum Node {
        case text(String)
        case atom(html: String, plain: String)
        case element(open: String, close: String, isBlock: Bool, children: [Node])
        /// Markup with nothing to read in it, such as an empty line.
        case hidden(String)
        case list(ListBlock)
    }

    /// A list, plus whatever wraps it. The AI sees only its lines.
    private struct ListBlock {
        var before = "", after = ""
        /// The original opening tag, by whether the list is numbered.
        var tags: [Bool: String]
        var items: [Item]
    }
    private struct Item {
        var open: String, close: String
        var depth: Int, ordered: Bool
        var children: [Node]
    }

    private static let inline: Set = ["a", "b", "strong", "i", "em", "u", "s", "strike", "del", "span", "font", "mark", "sub", "sup"]
    private static let block: Set = ["p", "div", "li", "ul", "ol", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6", "table", "tbody", "tr", "td", "th"]
    private static let locked: Set = ["code", "pre", "svg", "style", "script", "button", "video"]
    private static let empty: Set = ["img", "br", "hr", "meta", "input", "link", "wbr"]

    private enum Token { case text(String), open(name: String, raw: String, selfClosing: Bool), close(name: String, raw: String), other(String) }

    public init?(html: String) {
        var tokens = Self.tokenize(html)
        // Keep document wrappers (<meta>, <html>, <body>, comments) outside of what the AI edits.
        var head = "", tail = ""
        while let first = tokens.first, Self.isWrapper(first) { head += Self.raw(first); tokens.removeFirst() }
        while let last = tokens.last, Self.isWrapper(last) { tail = Self.raw(last) + tail; tokens.removeLast() }

        var stack: [(name: String, raw: String, children: [Node])] = [("", "", [])]
        var i = 0
        func add(_ node: Node) { stack[stack.count - 1].children.append(node) }
        while i < tokens.count {
            switch tokens[i] {
            case .text(let t):
                // Text that already looks like one of our markers would confuse the rebuild.
                if looksLikeMarker(Self.decode(t)) { return nil }
                add(.text(Self.decode(t).replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: " ")))
            case .other(let raw):
                add(.hidden(raw))
            case .open(let name, let raw, let selfClosing):
                if name == "br" { add(.text("\n")) }
                else if Self.locked.contains(name) || Self.isMention(raw) {
                    // Swallow the whole element, untouched.
                    var depth = selfClosing || Self.empty.contains(name) ? 0 : 1, whole = raw, plain = ""
                    while depth > 0, i + 1 < tokens.count {
                        i += 1
                        switch tokens[i] {
                        case .open(let m, let r, let sc): whole += r; if m == name && !sc { depth += 1 }; if m == "br" { plain += "\n" }
                        case .close(let m, let r): whole += r; if m == name { depth -= 1 }
                        case .text(let t): whole += t; plain += Self.decode(t)
                        case .other(let r): whole += r
                        }
                    }
                    add(.atom(html: whole, plain: plain))
                } else if selfClosing || Self.empty.contains(name) {
                    add(.atom(html: raw, plain: Self.attribute("alt", in: raw) ?? ""))
                } else {
                    stack.append((name, raw, []))
                }
            case .close(let name, _):
                // HTML from apps is well formed; anything else means we can't protect it.
                guard stack.count > 1, let top = stack.popLast(), top.name == name else { return nil }
                add(.element(open: top.raw, close: "</\(name)>", isBlock: Self.block.contains(name), children: top.children))
            }
            i += 1
        }
        guard stack.count == 1 else { return nil }

        // Fewer, simpler markers: the AI edits far better when it isn't buried in them.
        var nodes = Self.tidy(stack[0].children)
        var hoisted = false
        while nodes.count == 1, case .element(let open, let close, true, let children) = nodes[0] {
            head += open; tail = close + tail; nodes = children; hoisted = true
        }

        var out = "", n = 0
        var pairs: [Int: (open: String, close: String, isBlock: Bool)] = [:]
        var atoms: [Int: (html: String, plain: String)] = [:]
        var breakBefore = Set<Int>(), breakAfter = Set<Int>()
        var closedBlock: Int?
        var lists: [ListBlock] = [], afterList = false, numbers = ListLine.Counter()
        func startLineAfterBlock() {
            if let id = closedBlock, !out.hasSuffix("\n") { out += "\n"; breakAfter.insert(id) }
            if afterList, !out.hasSuffix("\n") { out += "\n" }
            closedBlock = nil
            afterList = false
        }
        func emit(_ node: Node) {
            switch node {
            case .text(let t):
                if t.hasPrefix("\n") { closedBlock = nil; afterList = false } else if !t.isEmpty { startLineAfterBlock() }
                out += t
            case .atom(let html, let plain):
                startLineAfterBlock()
                n += 1; atoms[n] = (html, plain); out += "<x\(n)/>"
            case .hidden(let html):
                n += 1; atoms[n] = (html, ""); out += "<x\(n)/>"
            case .element(let open, let close, let isBlock, let children):
                closedBlock = isBlock ? nil : closedBlock
                if !isBlock { startLineAfterBlock() }
                n += 1
                let id = n
                if isBlock {
                    closedBlock = nil
                    afterList = false
                    if !out.isEmpty, !out.hasSuffix("\n") { out += "\n"; breakBefore.insert(id) }
                }
                pairs[id] = (open, close, isBlock)
                out += "<t\(id)>"
                children.forEach(emit)
                out += "</t\(id)>"
                closedBlock = isBlock ? id : nil
            case .list(let block):
                lists.append(block)
                numbers = ListLine.Counter()
                for item in block.items {
                    if !out.isEmpty, !out.hasSuffix("\n") { out += "\n" }
                    closedBlock = nil
                    afterList = false
                    out += ListLine.prefix(depth: item.depth, number: numbers.next(depth: item.depth, ordered: item.ordered))
                    item.children.forEach(emit)
                }
                closedBlock = nil
                afterList = true
            }
        }
        nodes.forEach(emit)

        self.lists = lists
        self.readsLists = !lists.isEmpty || !out.components(separatedBy: "\n").contains { ListLine($0) != nil }
        self.marked = out
        self.pairs = pairs
        self.atoms = atoms
        self.breakBefore = breakBefore
        self.breakAfter = breakAfter
        self.hasMarkers = !pairs.isEmpty || !atoms.isEmpty || hoisted || !lists.isEmpty
        self.prefix = head
        self.suffix = tail
    }

    /// Removes markers that carry no choice for the AI: empty elements, wrappers around a single
    /// element, list containers, and neighbouring pieces with exactly the same style.
    private static func tidy(_ nodes: [Node]) -> [Node] {
        var flat: [Node] = []
        for node in nodes {
            guard case .element(var open, var close, var isBlock, let inner) = node else { flat.append(node); continue }
            var children = tidy(inner)
            let tag = tagName(open)
            if tag == "ul" || tag == "ol", let block = list(open, ordered: tag == "ol", children) {
                flat.append(.list(block))
                continue
            }
            if tag == "li" {
                flat.append(mergeSingleChild(open, close, isBlock, children))
                continue
            }
            // A wrapper around nothing but a list goes with the list.
            if children.count == 1, case .list(var block) = children[0] {
                block.before = open + block.before
                block.after += close
                flat.append(.list(block))
                continue
            }
            // Nothing to read inside: an empty element or an empty line.
            if children.allSatisfy({ if case .text(let t) = $0 { return t.allSatisfy(\.isNewline) }; if case .hidden = $0 { return true }; return false }) {
                let inside = children.map { if case .hidden(let html) = $0 { return html }; if case .text(let t) = $0 { return String(repeating: "<br>", count: t.count) }; return "" }.joined()
                flat.append(.hidden(open + inside + close))
                continue
            }
            while children.count == 1, case .element(let o, let c, let b, let deeper) = children[0], tagName(o) != "li" {
                open += o; close = c + close; isBlock = isBlock || b; children = deeper
            }
            let blocksOnly = children.allSatisfy { if case .element(_, _, true, _) = $0 { return true }; return false }
            if isBlock, blocksOnly, case .element(let o, let c, _, let first) = children[0] {
                children[0] = .element(open: open + o, close: c, isBlock: true, children: first)
                if case .element(let o, let c, _, let last) = children[children.count - 1] {
                    children[children.count - 1] = .element(open: o, close: c + close, isBlock: true, children: last)
                }
                flat += children
            } else {
                flat.append(.element(open: open, close: close, isBlock: isBlock, children: children))
            }
        }

        // Tuck hidden markup into a neighbouring element, then join twins.
        var out: [Node] = [], waiting = ""
        for node in flat {
            switch node {
            case .hidden(let html):
                if case .element(let o, let c, let b, let children) = out.last {
                    out[out.count - 1] = .element(open: o, close: c + html, isBlock: b, children: children)
                } else if case .list(var block) = out.last {
                    block.after += html
                    out[out.count - 1] = .list(block)
                } else {
                    waiting += html
                }
            case .element(let o, let c, let b, let children):
                if waiting.isEmpty, !b, case .element(let open, let close, false, let before) = out.last, open == o, close == c {
                    out[out.count - 1] = .element(open: o, close: c, isBlock: false, children: before + children)
                } else {
                    out.append(.element(open: waiting + o, close: c, isBlock: b, children: children))
                    waiting = ""
                }
            case .list(var block):
                block.before = waiting + block.before
                waiting = ""
                out.append(.list(block))
            default:
                if !waiting.isEmpty { out.append(.hidden(waiting)); waiting = "" }
                out.append(node)
            }
        }
        if !waiting.isEmpty { out.append(.hidden(waiting)) }
        return out
    }

    private static func tagName(_ tag: String) -> String {
        tag.dropFirst().prefix { $0.isLetter || $0.isNumber }.lowercased()
    }

    private static func mergeSingleChild(_ open: String, _ close: String, _ isBlock: Bool, _ children: [Node]) -> Node {
        var open = open, close = close, children = children
        while children.count == 1, case .element(let o, let c, _, let deeper) = children[0] {
            open += o; close = c + close; children = deeper
        }
        return .element(open: open, close: close, isBlock: isBlock, children: children)
    }

    /// Returns nil if the list holds something other than items and sub-lists.
    private static func list(_ tag: String, ordered: Bool, _ children: [Node]) -> ListBlock? {
        var block = ListBlock(tags: [ordered: tag], items: [])
        func nest(_ inner: ListBlock) {
            block.items += inner.items.map { var item = $0; item.depth += 1; return item }
            block.tags.merge(inner.tags) { first, _ in first }
        }
        for child in children {
            switch child {
            case .element(let open, let close, _, let content) where tagName(open) == "li":
                let words = content.filter { if case .list = $0 { return false }; return true }
                if !words.isEmpty {
                    block.items.append(Item(open: open, close: close, depth: 0, ordered: ordered, children: words))
                }
                for case .list(let inner) in content { nest(inner) }
            case .list(let inner):
                nest(inner)
            case .hidden:
                continue
            case .text(let t) where t.allSatisfy(\.isWhitespace):
                continue
            default:
                return nil
            }
        }
        return block.items.isEmpty ? nil : block
    }

    /// Turns list lines in the answer into markers, and works out the HTML each one stands for.
    private func placeLists(_ answer: String) -> (text: String, inserts: [String: (html: String, plain: String)]) {
        guard readsLists else { return (answer, [:]) }
        var text = "", inserts: [String: (html: String, plain: String)] = [:]
        var block = 0, item = 0, numbers = ListLine.Counter()
        let originals = lists.flatMap(\.items)

        func listTag(_ ordered: Bool) -> String {
            let tags = (block < lists.count ? lists[block] : lists.last)?.tags
            let name = ordered ? "ol" : "ul"
            if let own = tags?[ordered] { return own }
            // Same look, other kind of list.
            guard let other = tags?[!ordered] else { return "<\(name)>" }
            return "<\(name)" + other.dropFirst(3).replacingOccurrences(of: " type=\"[^\"]*\"", with: "", options: .regularExpression)
        }

        for run in ListLine.runs(answer, tight: ListLine.isTight(marked)) {
            guard !run.items.isEmpty else { text += run.text; continue }
            var open: [(ordered: Bool, itemClose: String)] = []
            func closeLevel() -> String {
                let level = open.removeLast()
                return level.itemClose + (level.ordered ? "</ol>" : "</ul>")
            }
            numbers = ListLine.Counter()
            for line in run.items {
                let depth = min(line.depth, open.count)
                let original = item < originals.count ? originals[item] : originals.last
                let li = (open: original?.open ?? "<li>", close: original?.close ?? "</li>")
                var html = ""
                if open.isEmpty { html += block < lists.count ? lists[block].before : "" }
                if depth == open.count {
                    html += listTag(line.ordered)
                } else {
                    while open.count > depth + 1 { html += closeLevel() }
                    if open[depth].ordered != line.ordered {
                        html += closeLevel() + listTag(line.ordered)
                    } else {
                        html += open.removeLast().itemClose
                    }
                }
                open.append((line.ordered, li.close))
                let number = numbers.next(depth: depth, ordered: line.ordered)
                inserts["<l\(item)>"] = (html + li.open, ListLine.prefix(depth: depth, number: number))
                text += "<l\(item)>" + line.text
                item += 1
            }
            var end = ""
            while !open.isEmpty { end += closeLevel() }
            inserts["<g\(block)>"] = (end + (block < lists.count ? lists[block].after : ""), "")
            text += "<g\(block)>"
            block += 1
        }
        return (text, inserts)
    }

    /// Rebuilds HTML and plain text from the AI's answer.
    /// Returns nil if any marker was lost, duplicated or badly nested.
    public func rebuild(_ edited: String) -> (html: String, plain: String)? {
        let pattern = try! NSRegularExpression(pattern: "<(/?)([txlg])(\\d+)(/?)>")
        let (placed, inserts) = placeLists(edited)
        let ns = placed as NSString
        var html = prefix, plain = "", stack: [Int] = [], seen = Set<Int>(), position = 0
        var afterBlock = false, closed: Int?, lastBlock = 0

        func addText(_ text: String, before opening: Int?) {
            var text = text
            // Take back the line breaks that were only there for the AI.
            if let id = closed, breakAfter.contains(id), text.hasPrefix("\n") { text.removeFirst() }
            if let id = opening, breakBefore.contains(id) {
                if text.hasSuffix("\n") { text.removeLast() }
            }
            closed = nil
            // Line breaks the model puts between list items or paragraphs must not add empty lines.
            if !(afterBlock && text.allSatisfy(\.isWhitespace)) {
                html += Self.encode(text).replacingOccurrences(of: "\n", with: "<br>")
                plain += text
            }
            if let id = opening, breakBefore.contains(id), !plain.isEmpty, !plain.hasSuffix("\n") { plain += "\n" }
        }
        for match in pattern.matches(in: placed, range: NSRange(location: 0, length: ns.length)) {
            let closing = ns.substring(with: match.range(at: 1)) == "/"
            let kind = ns.substring(with: match.range(at: 2))
            guard let id = Int(ns.substring(with: match.range(at: 3))) else { return nil }
            addText(ns.substring(with: NSRange(location: position, length: match.range.location - position)),
                    before: kind == "t" && !closing ? id : nil)
            position = match.range.location + match.range.length
            afterBlock = pairs[id]?.isBlock == true
            if kind == "l" || kind == "g" {
                guard let insert = inserts[ns.substring(with: match.range)] else { return nil }
                if !plain.isEmpty, !plain.hasSuffix("\n") { plain += "\n" }
                html += insert.html; plain += insert.plain
                afterBlock = true
            } else if kind == "x" {
                guard let atom = atoms[id], !closing, seen.insert(id).inserted else { return nil }
                html += atom.html; plain += atom.plain
            } else if closing {
                guard let pair = pairs[id], stack.popLast() == id else { return nil }
                html += pair.close
                if pair.isBlock, !plain.hasSuffix("\n") { plain += "\n" }
                closed = id
            } else {
                guard let pair = pairs[id], seen.insert(id).inserted else { return nil }
                // Lines can't swap places: the list around them starts with the first and ends with the last.
                if pair.isBlock {
                    guard id > lastBlock else { return nil }
                    lastBlock = id
                }
                html += pair.open; stack.append(id)
            }
        }
        addText(ns.substring(from: position), before: nil)
        guard stack.isEmpty, seen.count == pairs.count + atoms.count else { return nil }
        return (html + suffix, plain.trimmingCharacters(in: .newlines))
    }

    // MARK: - Helpers

    private static func isWrapper(_ token: Token) -> Bool {
        switch token {
        case .other(let raw): return raw.hasPrefix("<!")
        case .open(let name, _, _): return ["html", "head", "body", "meta"].contains(name)
        case .close(let name, _): return ["html", "head", "body"].contains(name)
        case .text(let t): return t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private static func raw(_ token: Token) -> String {
        switch token {
        case .text(let t), .other(let t): t
        case .open(_, let r, _), .close(_, let r): r
        }
    }

    /// Mentions and channel links must stay exactly as they were, or they stop notifying people.
    static func isMention(_ rawTag: String) -> Bool {
        let t = rawTag.lowercased()
        return t.contains("data-stringify-type=\"mention\"") || t.contains("data-stringify-type=\"channel\"")
            || t.contains("data-stringify-type=\"emoji\"") || t.contains("data-member-id")
            || t.contains("data-mention") || t.contains("class=\"c-member_slug")
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        guard let r = tag.range(of: "\(name)=\"", options: .caseInsensitive),
              let end = tag.range(of: "\"", range: r.upperBound..<tag.endIndex) else { return nil }
        return decode(String(tag[r.upperBound..<end.lowerBound]))
    }

    private static func tokenize(_ html: String) -> [Token] {
        var tokens: [Token] = [], text = ""
        var i = html.startIndex
        func flush() { if !text.isEmpty { tokens.append(.text(text)); text = "" } }
        while i < html.endIndex {
            guard html[i] == "<" else { text.append(html[i]); i = html.index(after: i); continue }
            if html[i...].hasPrefix("<!--"), let end = html.range(of: "-->", range: i..<html.endIndex) {
                flush(); tokens.append(.other(String(html[i..<end.upperBound]))); i = end.upperBound; continue
            }
            // Find the closing ">" while skipping quoted attribute values.
            var j = html.index(after: i), quote: Character? = nil
            while j < html.endIndex {
                let c = html[j]
                if let q = quote { if c == q { quote = nil } }
                else if c == "\"" || c == "'" { quote = c }
                else if c == ">" { break }
                j = html.index(after: j)
            }
            guard j < html.endIndex else { text.append(contentsOf: html[i...]); break }
            let raw = String(html[i...j])
            flush()
            let body = raw.dropFirst().dropLast()
            let name = body.drop(while: { $0 == "/" }).prefix(while: { $0.isLetter || $0.isNumber }).lowercased()
            if raw.hasPrefix("<!") || name.isEmpty { tokens.append(.other(raw)) }
            else if raw.hasPrefix("</") { tokens.append(.close(name: name, raw: raw)) }
            else { tokens.append(.open(name: name, raw: raw, selfClosing: body.hasSuffix("/"))) }
            i = html.index(after: j)
        }
        flush()
        return tokens
    }

    private static func decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var r = s
        // One pass, so "&amp;lt;" stays the text "&lt;".
        let named = ["lt": "<", "gt": ">", "amp": "&", "quot": "\"", "apos": "'", "nbsp": "\u{00a0}", "ndash": "–",
                     "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”"]
        let pattern = try! NSRegularExpression(pattern: "&(#x?[0-9a-fA-F]+|[a-zA-Z]+);")
        for match in pattern.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            guard let whole = Range(match.range, in: r), let inner = Range(match.range(at: 1), in: r) else { continue }
            let name = String(r[inner])
            var value = named[name]
            if name.hasPrefix("#") {
                let hex = name.hasPrefix("#x") || name.hasPrefix("#X")
                value = UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10)
                    .flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            }
            if let value { r.replaceSubrange(whole, with: value) }
        }
        return r
    }

    private static func encode(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
