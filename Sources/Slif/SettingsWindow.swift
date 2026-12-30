// The settings window, laid out like other Mac apps: icon tabs on top, grouped rows below.
import Combine
import SwiftUI
import SlifCore

@MainActor
final class SettingsWindow {
    private let settings: Settings
    private var window: NSWindow?

    init(settings: Settings) { self.settings = settings }

    func show() {
        if window == nil { window = Self.make(settings) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    static func make(_ settings: Settings) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        settings.showGeneral = { [weak tabs] in tabs?.selectedTabViewItemIndex = 0 }
        add("General", "gearshape", GeneralTab(settings: settings), size: NSSize(width: 520, height: 700), to: tabs)
        add("Types", "text.quote", PromptTab(settings: settings), size: NSSize(width: 740, height: 700), to: tabs)
        add("AI", "sparkles", AITab(settings: settings), size: NSSize(width: 520, height: 500), to: tabs)
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    private static func add(_ title: String, _ symbol: String, _ view: some View, size: NSSize, to tabs: NSTabViewController) {
        let page = NSHostingController(rootView: view.frame(width: size.width, height: size.height))
        page.title = title
        page.preferredContentSize = size
        let item = NSTabViewItem(viewController: page)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        tabs.addTabViewItem(item)
    }
}

struct Keys: View {
    let keys: [String]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key).font(.system(size: 12, weight: .medium))
                    .frame(width: 22, height: 20)
                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            }
        }
    }
}

struct GeneralTab: View {
    @ObservedObject var settings: Settings
    @State private var trusted = true
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            if !trusted {
                Section {
                    LabeledContent {
                        Button("Open System Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    } label: {
                        Label("Slif needs Accessibility access", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }
            Section {
                LabeledContent("Quick menu") { ShortcutRecorder(id: Shortcut.panelID, settings: settings) }
                ForEach(settings.prompts.modes) { mode in
                    LabeledContent(mode.name) { ShortcutRecorder(id: mode.id, settings: settings) }
                }
                HStack {
                    Spacer()
                    Button("Restore default shortcuts") { settings.restoreShortcuts() }
                        .disabled(settings.shortcutsAreStandard)
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Types you create appear here too").font(.callout).foregroundStyle(.secondary)
            }
            Section("Appearance") {
                Picker("Menu and pill", selection: $settings.look) {
                    ForEach(Look.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }
            Section("Behaviour") {
                Toggle("Fix the whole field when nothing is selected", isOn: $settings.wholeField)
                Toggle("Always require a selection in Notion", isOn: $settings.protectNotion)
                Picker("When it finishes, show", selection: $settings.finish) {
                    ForEach(FinishStyle.allCases, id: \.self) { Text($0.rawValue) }
                }
                Toggle("Start when I log in", isOn: Binding(get: { settings.startsAtLogin }, set: { settings.startsAtLogin = $0 }))
            }
            Section {
                LabeledContent("Slif") {
                    Button("Setup guide") { settings.showGuide?() }
                    Button("Quit") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { trusted = Selection.isTrusted() }
        .onReceive(timer) { _ in trusted = Selection.isTrusted() }
    }
}

struct AITab: View {
    @ObservedObject var settings: Settings
    @State private var key = ""
    @State private var status = ""

    var body: some View {
        Form {
            Section {
                LabeledContent("Status") {
                    Label(settings.readingKey ? "Waiting for the Keychain" : settings.apiKey.isEmpty ? "No key yet" : "Key saved in your Keychain",
                          systemImage: settings.apiKey.isEmpty ? "exclamationmark.circle" : "checkmark.circle.fill")
                        .foregroundStyle(settings.apiKey.isEmpty ? .orange : .secondary)
                }
                SecureField("New key", text: $key, prompt: Text("sk-ant-…"))
                HStack {
                    Text(status).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Test connection") { test() }.disabled(settings.apiKey.isEmpty)
                    Button("Save key") {
                        status = settings.saveKey(key) ? "Saved" : "The Keychain refused to save it"
                        key = ""
                    }
                    .disabled(key.isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            } header: {
                Text("Claude API key")
            } footer: {
                Link("Create a key on platform.claude.com", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                    .font(.callout)
            }
            Section {
                Picker("Model", selection: $settings.model) {
                    ForEach(Claude.models, id: \.id) { Text($0.name).tag($0.id) }
                    // A model set by hand stays selectable.
                    if !Claude.models.contains(where: { $0.id == settings.model }) {
                        Text(settings.model).tag(settings.model)
                    }
                }
                Picker("Effort", selection: $settings.effort) {
                    ForEach(Claude.Effort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Model")
            } footer: {
                Text((Claude.models.first { $0.id == settings.model }?.note ?? "") + ". Higher effort is slower and costs more.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func test() {
        status = "Testing…"
        Task {
            do {
                let start = Date()
                _ = try await settings.claude.edit(system: "Reply with the single word OK.", message: "ping")
                status = String(format: "Works (%.1f s)", Date().timeIntervalSince(start))
            } catch { status = error.localizedDescription }
        }
    }
}
