// Reading and replacing text in other apps.
// It does what you would do by hand: ⌘C, then ⌘V, and then puts your clipboard back.
import AppKit
import ApplicationServices
import SlifCore

struct Captured {
    let app: NSRunningApplication
    let text: String
    let html: String?
    /// Chromium's custom data, where Slack keeps its formatting.
    let custom: Data?
    let selectedAll: Bool
}

@MainActor
enum Selection {
    static let requireSelectionApps: Set<String> = ["notion.id"]

    /// Your clipboard is put back a moment after pasting, without making you wait.
    private static var restoring: Task<Void, Never>?

    private static var asked: Set<pid_t> = []
    /// How long the last capture waited for you to let go of the shortcut keys.
    private(set) static var keyWait: TimeInterval = 0

    static func isTrusted(prompt: Bool = false) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }

    /// The text field with keyboard focus, if the app tells us about it.
    static func focusedElement(of app: NSRunningApplication) -> AXUIElement? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // Slack, Notion (Electron) and Chrome only describe their contents once asked.
        if asked.insert(app.processIdentifier).inserted {
            AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func string(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value as? String
    }

    /// Empty when nothing is selected, nil when the app doesn't say.
    static func selectedText(in app: NSRunningApplication) -> String? {
        focusedElement(of: app).flatMap { string(kAXSelectedTextAttribute, of: $0) }
    }

    /// Where the focused field is on screen, in AppKit coordinates (origin bottom left).
    static func focusedFrame(of app: NSRunningApplication) -> NSRect? {
        guard let element = focusedElement(of: app) else { return nil }
        var position: CFTypeRef?, size: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position)
        AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size)
        var point = CGPoint.zero, dimensions = CGSize.zero
        guard let position, let size,
              AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
              dimensions.width > 20, let screen = NSScreen.screens.first else { return nil }
        return NSRect(x: point.x, y: screen.frame.maxY - point.y - dimensions.height,
                      width: dimensions.width, height: dimensions.height)
    }

    /// Selecting everything is only safe inside a text box, never on a web page or document view.
    private static func isTextField(_ app: NSRunningApplication) -> Bool {
        guard let element = focusedElement(of: app), let role = string(kAXRoleAttribute, of: element) else { return false }
        return [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role)
    }

    static func capture(app: NSRunningApplication, wholeField: Bool, protectNotion: Bool) async -> Captured? {
        await restoring?.value
        let start = Date()
        await waitForModifiersUp()
        keyWait = Date().timeIntervalSince(start)
        let saved = snapshot()
        defer { restore(saved) }
        if let copied = await copy() { return Captured(app: app, text: copied.text, html: copied.html,
                                                    custom: copied.custom, selectedAll: false) }
        guard wholeField, !(protectNotion && requireSelectionApps.contains(app.bundleIdentifier ?? "")), isTextField(app) else { return nil }
        press(0)   // ⌘A
        try? await Task.sleep(for: .milliseconds(60))
        guard let copied = await copy() else { return nil }
        return Captured(app: app, text: copied.text, html: copied.html,
                        custom: copied.custom, selectedAll: true)
    }

    /// Pastes the result over the original. Refuses if you moved on in the meantime.
    enum Outcome { case replaced, switchedApp, selectionChanged }

    static func replace(_ original: Captured, with result: Edited) async -> Outcome {
        await waitForModifiersUp()
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == original.app.processIdentifier else { return .switchedApp }
        let saved = snapshot()
        if original.selectedAll {
            guard isTextField(original.app) else { return .selectionChanged }
            press(0)
            try? await Task.sleep(for: .milliseconds(60))
        }
        // Still the same text selected? Otherwise we'd paste in the wrong place.
        guard await copy().map({ normalised($0.text) }) == normalised(original.text) else { restore(saved); return .selectionChanged }
        write(result, temporary: true)
        let written = NSPasteboard.general.changeCount
        press(9)   // ⌘V
        restoring = Task {
            try? await Task.sleep(for: .milliseconds(600))   // give the app time to read it
            if NSPasteboard.general.changeCount == written { restore(saved) }
        }
        return .replaced
    }

    private static func normalised(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func write(_ result: Edited, temporary: Bool = false) {
        let item = NSPasteboardItem()
        item.setString(result.plain, forType: .string)
        if let html = result.html { item.setString(html, forType: .html) }
        if let custom = result.custom { item.setData(custom, forType: NSPasteboard.PasteboardType(Slack.pasteboardType)) }
        // Asks clipboard managers not to record our short-lived entry.
        if temporary { item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }

    private static func copy() async -> (text: String, html: String?, custom: Data?)? {
        let pasteboard = NSPasteboard.general
        let before = pasteboard.changeCount
        press(8)   // ⌘C
        var waited = 0, limit = 400   // milliseconds to wait for the app to react at all
        while waited < limit {
            try? await Task.sleep(for: .milliseconds(10))
            waited += 10
            if pasteboard.changeCount != before {
                if pasteboard.string(forType: .string) == nil, limit == 400 { limit = waited + 700 }   // it's coming
                if pasteboard.string(forType: .string) == nil, waited < limit { continue }
                guard let text = pasteboard.string(forType: .string),
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                let custom = pasteboard.data(forType: NSPasteboard.PasteboardType(Slack.pasteboardType))
                return (text, pasteboard.string(forType: .html), custom)
            }
        }
        return nil
    }

    private static func press(_ key: CGKeyCode) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            // The key-up must carry no ⌘, or macOS keeps thinking ⌘ is held and we wait for it.
            event?.flags = down ? .maskCommand : []
            event?.post(tap: .cghidEventTap)
        }
    }

    // The shortcut's ⌃⌥ keys must be released first, or ⌘C arrives as ⌃⌥⌘C.
    private static func waitForModifiersUp() async {
        for _ in 0..<100 where !NSEvent.modifierFlags.intersection([.control, .option, .shift, .command]).isEmpty {
            try? await Task.sleep(for: .milliseconds(15))
        }
    }

    private static func snapshot() -> [[(NSPasteboard.PasteboardType, Data)]] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
    }

    private static func restore(_ saved: [[(NSPasteboard.PasteboardType, Data)]]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(saved.map { pairs in
            let item = NSPasteboardItem()
            for (type, data) in pairs { item.setData(data, forType: type) }
            return item
        })
    }
}
