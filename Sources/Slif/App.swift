// Entry point. Slif lives in the menu bar: no Dock icon, no main window.
import AppKit
import SlifCore

@main
struct SlifApp {
    static func main() {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            if CommandLine.arguments.contains("--quality") {
                return Quality.run()
            }
            if CommandLine.arguments.contains("--bench") {
                return Bench.run(send: CommandLine.arguments.contains("--run"))
            }
            if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
                return Snapshot.write(to: CommandLine.arguments[i + 1])
            }
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var iconReset: Task<Void, Never>?
    let settings = Settings()
    private var hotKeys: HotKeys?
    private var panel: PanelController!
    private var label: LabelController!
    private var settingsWindow: SettingsWindow!
    private var engine: Engine!
    private var guide: GuideWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(iconClicked)
        setIcon(.idle)

        label = LabelController()
        engine = Engine(settings: settings, label: label) { [unowned self] in setIcon($0) }
        settingsWindow = SettingsWindow(settings: settings)
        panel = PanelController(
            settings: settings,
            run: { [unowned self] mode, instruction in engine.run(mode, instruction: instruction) },
            openSettings: { [unowned self] in settingsWindow.show() })

        hotKeys = HotKeys { [unowned self] id in
            if id == Shortcut.panelID { panel.toggle(below: nil) }
            else if let mode = settings.prompts.mode(id) { panel.close(); engine.run(mode) }
        }
        settings.shortcutsChanged = { [unowned self] in
            if settings.recording { hotKeys?.unregister() }
            else { settings.refused = hotKeys?.register(settings.shortcuts.map { (id: $0.id, shortcut: $0.shortcut) }) ?? [] }
        }
        settings.shortcutsChanged?()
        settings.showGuide = { [unowned self] in guide.show() }
        guide = GuideWindow(settings: settings)
        installEditMenu()

        // First run: walk through the permission and key. Later, open Settings if something is missing.
        settings.whenKeyIsRead { [unowned self] in
            let ready = Selection.isTrusted() && !settings.apiKey.isEmpty
            if !UserDefaults.standard.bool(forKey: "guideSeen") {
                UserDefaults.standard.set(true, forKey: "guideSeen")
                if !ready { guide.show() }
            } else if !ready {
                settingsWindow.show()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return true
    }

    @objc private func iconClicked() { panel.toggle(below: statusItem.button) }

    enum IconState { case idle, busy, done, failed }

    func setIcon(_ state: IconState) {
        iconReset?.cancel()
        let symbol: String? = switch state {
        case .idle: nil
        case .busy: "ellipsis"
        case .done: "checkmark"
        case .failed: "exclamationmark"
        }
        let image = symbol.map { NSImage(systemSymbolName: $0, accessibilityDescription: "Slif") } ?? MenuIcon.loop()
        image?.isTemplate = true   // macOS colours menu bar icons itself
        statusItem.button?.image = image
        if state == .done || state == .failed {
            iconReset = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.4))
                if !Task.isCancelled { self?.setIcon(.idle) }
            }
        }
    }

    // Menu bar apps have no visible menu, but ⌘V and friends only work in text fields if one exists.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu(), item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
    }
}
