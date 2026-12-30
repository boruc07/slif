// The first-run guide: permission, key, first try.
import Combine
import SwiftUI
import SlifCore

@MainActor
final class GuideWindow {
    private let settings: Settings
    private var window: NSWindow?

    init(settings: Settings) { self.settings = settings }

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: GuideView(settings: settings) { [weak self] in
                self?.window?.close()
            }))
            w.title = "Set up Slif"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct GuideView: View {
    @ObservedObject var settings: Settings
    let done: () -> Void
    @State private var trusted = Selection.isTrusted()
    @State private var key = ""
    @State private var status = ""
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let sample = "i think its ready but we should of tested it first"

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Three steps and you're set").font(.title2.weight(.semibold))
                Text("Slif lives in your menu bar, under the handwriting loops icon").foregroundStyle(.secondary)
            }

            step(1, "Let Slif read and replace your text", done: trusted) {
                Text("macOS calls this Accessibility. Turn on Slif in the list.").foregroundStyle(.secondary)
                if !trusted {
                    Button("Open System Settings") {
                        _ = Selection.isTrusted(prompt: true)
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
            }

            step(2, "Add your Claude API key", done: !settings.apiKey.isEmpty) {
                Text("You pay Anthropic for what you use. The key is stored in your Keychain.").foregroundStyle(.secondary)
                if settings.apiKey.isEmpty {
                    HStack {
                        SecureField("", text: $key, prompt: Text("sk-ant-…")).textFieldStyle(.roundedBorder)
                        Button("Save") {
                            status = settings.saveKey(key) ? "" : "The Keychain refused to save it"
                            key = ""
                        }
                        .disabled(key.isEmpty)
                    }
                    Link("Create a key", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                }
                if !status.isEmpty { Text(status).foregroundStyle(.orange) }
            }

            step(3, "Try it", done: false) {
                Text("Paste this sentence into any app, select it and press \(settings.shortcut("fix")?.display ?? "your Fix shortcut")")
                    .foregroundStyle(.secondary)
                HStack {
                    Text(sample).textSelection(.enabled)
                    Spacer()
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(sample, forType: .string)
                    }
                }
                .padding(10)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                Text("Better flow: \(settings.shortcut("flow")?.display ?? "not set")    Quick menu: \(settings.panelShortcut?.display ?? "not set")    Undo: ⌘Z")
                    .font(.callout).foregroundStyle(.secondary)
            }

            HStack { Spacer(); Button("Done", action: done).keyboardShortcut(.defaultAction) }
        }
        .padding(26)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(timer) { _ in trusted = Selection.isTrusted() }
    }

    private func step(_ number: Int, _ title: String, done: Bool, @ViewBuilder _ body: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title2)
                .foregroundStyle(done ? Color.green : .secondary)
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.headline)
                body()
            }
        }
    }
}
