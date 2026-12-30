// What the user can change. Saved on this Mac; the API key goes to the Keychain.
import AppKit
import Security
import ServiceManagement
import SlifCore

enum FinishStyle: String, CaseIterable { case label = "Label", tick = "Tick", none = "Nothing" }

/// Light or dark for the menu and pill. "System" follows your Mac.
enum Look: String, CaseIterable {
    case system = "System", light = "Light", dark = "Dark"

    static var saved: Look { Look(rawValue: UserDefaults.standard.string(forKey: "look") ?? "") ?? .system }

    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
final class Settings: ObservableObject {
    private let store = UserDefaults.standard

    @Published var wholeField: Bool { didSet { store.set(wholeField, forKey: "wholeField") } }
    @Published var protectNotion: Bool { didSet { store.set(protectNotion, forKey: "protectNotion") } }
    @Published var finish: FinishStyle { didSet { store.set(finish.rawValue, forKey: "finish") } }
    @Published var panelShortcut: Shortcut? {
        didSet {
            store.set(panelShortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "panelShortcut")
            shortcutsChanged?()
        }
    }
    @Published var recording = false { didSet { shortcutsChanged?() } }
    @Published var refused: Set<String> = []
    /// Set by the app, which owns the system-wide shortcuts.
    var shortcutsChanged: (() -> Void)?
    var showGuide: (() -> Void)?
    var showGeneral: (() -> Void)?

    @Published var look: Look { didSet { store.set(look.rawValue, forKey: "look") } }
    @Published var model: String { didSet { store.set(model, forKey: "model") } }
    @Published var effort: Claude.Effort { didSet { store.set(effort.rawValue, forKey: "effort") } }
    @Published var prompts: Prompts {
        didSet {
            store.set(try? JSONEncoder().encode(prompts), forKey: "prompts")
            if oldValue.modes.map(\.shortcut) != prompts.modes.map(\.shortcut) || oldValue.modes.map(\.id) != prompts.modes.map(\.id) {
                shortcutsChanged?()
            }
        }
    }
    @Published private(set) var apiKey = ""
    /// True while the Keychain is being read. macOS may be asking you to allow it.
    @Published private(set) var readingKey = false
    private var keyWaiters: [() -> Void] = []

    init(readKey: Bool = true) {
        wholeField = store.object(forKey: "wholeField") as? Bool ?? true
        protectNotion = store.object(forKey: "protectNotion") as? Bool ?? true
        finish = FinishStyle(rawValue: store.string(forKey: "finish") ?? "") ?? .label
        look = Look.saved
        // Nothing saved means the default; saved but empty means you removed it.
        panelShortcut = store.data(forKey: "panelShortcut").map { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? Shortcut.panel
        model = store.string(forKey: "model") ?? Claude.defaultModel
        effort = Claude.Effort(rawValue: store.string(forKey: "effort") ?? "") ?? .low
        prompts = store.data(forKey: "prompts").flatMap { try? JSONDecoder().decode(Prompts.self, from: $0) } ?? .standard
        if readKey {
            moveOldShortcuts()
            loadKey()
        }
    }

    /// Off the main thread: macOS can hold this up with a dialog, and the app must not freeze.
    private func loadKey() {
        readingKey = true
        Task {
            let stored = await Task.detached { Keychain.read() }.value
            if apiKey.isEmpty { apiKey = stored ?? "" }
            readingKey = false
            keyWaiters.forEach { $0() }
            keyWaiters = []
        }
    }

    /// Runs once the key has been read, or right away if it already has.
    func whenKeyIsRead(_ action: @escaping () -> Void) {
        if readingKey { keyWaiters.append(action) } else { action() }
    }

    /// Earlier versions saved shortcuts on their own.
    private func moveOldShortcuts() {
        enum Old: String, Codable { case fix, flow, panel }
        guard let data = store.data(forKey: "shortcuts"),
              let old = try? JSONDecoder().decode([Old: Shortcut].self, from: data) else { return }
        if let panel = old[.panel] { panelShortcut = panel }
        var changed = prompts
        for (key, id) in [(Old.fix, "fix"), (.flow, "flow")] {
            if let shortcut = old[key], var mode = changed.mode(id) {
                mode.shortcut = shortcut
                changed.update(mode)
            }
        }
        prompts = changed
        store.set(try? JSONEncoder().encode(prompts), forKey: "prompts")
        store.removeObject(forKey: "shortcuts")
    }

    /// Everything that has a shortcut: the quick menu first, then your types.
    var shortcuts: [(id: String, name: String, shortcut: Shortcut)] {
        let panel = panelShortcut.map { [(id: Shortcut.panelID, name: "Quick menu", shortcut: $0)] } ?? []
        return panel + prompts.modes.compactMap { mode in mode.shortcut.map { (id: mode.id, name: mode.name, shortcut: $0) } }
    }

    func shortcut(_ id: String) -> Shortcut? {
        id == Shortcut.panelID ? panelShortcut : prompts.mode(id)?.shortcut
    }

    func setShortcut(_ id: String, _ shortcut: Shortcut?) {
        if id == Shortcut.panelID { panelShortcut = shortcut }
        else if var mode = prompts.mode(id) { mode.shortcut = shortcut; prompts.update(mode) }
    }

    /// Why `shortcut` can't be given to `id`, or nil.
    func problem(_ shortcut: Shortcut, for id: String) -> String? {
        shortcut.problem(others: shortcuts.filter { $0.id != id }.map { (name: $0.name, shortcut: $0.shortcut) })
    }

    var shortcutsAreStandard: Bool {
        ([Shortcut.panelID] + Mode.builtIn.map(\.id)).allSatisfy { shortcut($0) == Shortcut.standard[$0] }
    }

    /// Built-in shortcuts go back to how they came. One of yours that is in the way is removed.
    func restoreShortcuts() {
        let standard = Array(Shortcut.standard.values)
        var changed = prompts
        for var mode in changed.modes {
            if mode.isBuiltIn { mode.shortcut = Shortcut.standard[mode.id] }
            else if let own = mode.shortcut, standard.contains(where: own.sameKeys) { mode.shortcut = nil }
            changed.update(mode)
        }
        panelShortcut = Shortcut.panel
        prompts = changed
    }

    var claude: Claude { Claude(apiKey: apiKey, model: model.isEmpty ? Claude.defaultModel : model, effort: effort) }

    /// Returns false if the Keychain refused to save.
    func saveKey(_ key: String) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Keychain.write(key) else { return false }
        apiKey = key
        return true
    }

    var startsAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { NSLog("Slif: login item change failed: \(error.localizedDescription)") }
            objectWillChange.send()
        }
    }
}

enum Keychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "dev.slif.app",
         kSecAttrAccount as String: "anthropic-api-key"]
    }

    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        if value.isEmpty { return true }
        var q = query
        q[kSecValueData as String] = Data(value.utf8)
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
