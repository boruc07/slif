// Click a shortcut in Settings, press the new keys.
import AppKit
import SwiftUI
import SlifCore

struct ShortcutRecorder: View {
    /// A type's id, or `Shortcut.panelID`.
    let id: String
    @ObservedObject var settings: Settings
    @State private var monitor: Any?
    @State private var problem: String?

    var body: some View {
        HStack(spacing: 8) {
            if let problem = problem ?? (settings.refused.contains(id) ? "macOS refused this one" : nil) {
                Text(problem).font(.callout).foregroundStyle(.orange)
            }
            if let standard = Shortcut.standard[id], settings.shortcut(id) != standard {
                Button { assign(standard) } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.borderless)
                    .help("Restore \(standard.display)")
            }
            if settings.shortcut(id) != nil, monitor == nil {
                Button { problem = nil; settings.setShortcut(id, nil) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.tertiary)
                    .help("Remove this shortcut")
            }
            Button { monitor == nil ? start() : stop() } label: {
                if monitor != nil {
                    Text("Press keys, or Esc").foregroundStyle(.secondary).frame(minWidth: 110)
                } else if let shortcut = settings.shortcut(id) {
                    Keys(keys: shortcut.parts)
                } else {
                    Label("Add shortcut", systemImage: "plus").frame(minWidth: 90)
                }
            }
            .buttonStyle(.bordered)
        }
        .onDisappear { stop() }
    }

    /// Gives these keys to this row, unless they are taken.
    @discardableResult
    private func assign(_ shortcut: Shortcut) -> Bool {
        problem = settings.problem(shortcut, for: id)
        if problem != nil { return false }
        settings.setShortcut(id, shortcut)
        return true
    }

    private func start() {
        problem = nil
        settings.recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let code = event.keyCode, flags = event.modifierFlags
            let typed = event.charactersIgnoringModifiers ?? ""
            MainActor.assumeIsolated { record(code: code, flags: flags, typed: typed) }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        settings.recording = false
    }

    private func record(code: UInt16, flags: NSEvent.ModifierFlags, typed: String) {
        if code == 53 { return stop() }   // Esc
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= Shortcut.control }
        if flags.contains(.option) { modifiers |= Shortcut.option }
        if flags.contains(.shift) { modifiers |= Shortcut.shift }
        if flags.contains(.command) { modifiers |= Shortcut.command }
        let names: [UInt16: String] = [49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
                                       122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
                                       100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        let shortcut = Shortcut(keyCode: UInt32(code), modifiers: modifiers, key: names[code] ?? typed.uppercased())
        if assign(shortcut) { stop() }
    }
}
