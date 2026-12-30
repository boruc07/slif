/// A type of edit: the three built-in ones, and any you add.
public struct Mode: Codable, Equatable, Identifiable, Sendable {
    public enum Tint: String, CaseIterable, Codable, Sendable {
        case plum, indigo, brown, teal, green, blue, rose, slate
        public var title: String { rawValue.capitalized }
    }

    public var id: String
    public var name: String
    /// The short line under the name in the quick menu.
    public var summary: String
    public var instructions: String
    public var tint: Tint
    public var shortcut: Shortcut?
    public var inMenu: Bool

    public init(id: String, name: String, summary: String, instructions: String,
                tint: Tint, shortcut: Shortcut? = nil, inMenu: Bool = false) {
        (self.id, self.name, self.summary, self.instructions) = (id, name, summary, instructions)
        (self.tint, self.shortcut, self.inMenu) = (tint, shortcut, inMenu)
    }

    /// Built-in types can be changed and hidden, but not deleted.
    public var isBuiltIn: Bool { Mode.builtIn.contains { $0.id == id } }

    public static let fix = Mode(id: "fix", name: "Fix", summary: "Typos and errors only", instructions: """
        * Fix grammatical errors, typos, and wrong tense usage
        * Fix subject-verb agreement issues
        * Fix misused words (e.g. "their" vs "there", "affect" vs "effect")
        * Fix missing or wrong articles and prepositions, and basic punctuation errors
        * Fix capitalization of proper nouns, tool names and ticket IDs
        * Keep the original structure, wording, and style as close as possible
        * Only change what is actually wrong - do not rephrase for style
        * Reply with exactly Nothing to change when nothing is wrong, no extra text
        """, tint: .plum, shortcut: Shortcut.fix, inMenu: true)

    public static let flow = Mode(id: "flow", name: "Better flow", summary: "Rewrites for readability", instructions: """
        * Rewrite the message for better readability and logical flow
        * You may reorganize sentences and paragraphs
        * You must keep all the original content and meaning - nothing gets dropped
        * Try to preserve the author's voice and style as much as possible
        * Improve transitions between ideas where needed
        * Split into short paragraphs where it helps readability
        * Do not add new facts or opinions the author did not express
        """, tint: .indigo, shortcut: Shortcut.flow, inMenu: true)

    public static let concise = Mode(id: "concise", name: "Concise", summary: "Same meaning, shorter", instructions: """
        * Shorten the message while keeping all key content and meaning
        * Remove redundancy, filler words, and unnecessary qualifiers
        * Combine sentences where it makes sense
        * Be aggressive about cutting but never cut actual substance
        """, tint: .brown, inMenu: true)

    public static let builtIn = [fix, flow, concise]
}
