/// A key with modifiers. The numbers are macOS key codes and Carbon modifier bits.
public struct Shortcut: Codable, Equatable, Sendable {
    public static let command: UInt32 = 256, shift: UInt32 = 512, option: UInt32 = 2048, control: UInt32 = 4096

    public var keyCode: UInt32
    public var modifiers: UInt32
    /// What is printed on the key.
    public var key: String

    public init(keyCode: UInt32, modifiers: UInt32, key: String) {
        (self.keyCode, self.modifiers, self.key) = (keyCode, modifiers, key)
    }

    public static let fix = Shortcut(keyCode: 3, modifiers: control | option, key: "F")
    public static let flow = Shortcut(keyCode: 11, modifiers: control | option, key: "B")
    public static let panel = Shortcut(keyCode: 14, modifiers: control | option, key: "E")
    /// The id used for the shortcut that opens the quick menu.
    public static let panelID = "panel"
    public static let standard: [String: Shortcut] = [panelID: panel, "fix": fix, "flow": flow]

    public var parts: [String] {
        [(Shortcut.control, "⌃"), (Shortcut.option, "⌥"), (Shortcut.shift, "⇧"), (Shortcut.command, "⌘")]
            .filter { modifiers & $0.0 != 0 }.map(\.1) + [key]
    }

    public var display: String { parts.joined() }

    public func sameKeys(as other: Shortcut) -> Bool { keyCode == other.keyCode && modifiers == other.modifiers }

    /// Why this shortcut can't be used, or nil if it's fine. `others` are the shortcuts already taken.
    public func problem(others: [(name: String, shortcut: Shortcut)]) -> String? {
        if modifiers & (Shortcut.control | Shortcut.option | Shortcut.command) == 0 {
            return "Add ⌃, ⌥ or ⌘"
        }
        // Slif itself presses ⌘C, ⌘V and ⌘A, and the others are too important to take over.
        if modifiers == Shortcut.command, ["A", "C", "Q", "V", "W", "X", "Z"].contains(key) {
            return "\(display) is needed by other apps"
        }
        if let other = others.first(where: { sameKeys(as: $0.shortcut) }) {
            return "Already used by \(other.name)"
        }
        return nil
    }
}
