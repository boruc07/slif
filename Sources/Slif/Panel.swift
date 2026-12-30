// The panel: extra instruction on top, the modes below. Fully keyboard driven.
import SwiftUI
import SlifCore

@MainActor
final class PanelModel: ObservableObject {
    static let suggestions = ["Friendlier", "Professional"]
    @Published var modes = Prompts.standard.menuModes
    @Published var instruction = ""
    @Published var selected = 0
    @Published var scope = ""
    /// An extra instruction always runs as Better flow, so the types don't mix.
    var instructed: Bool { !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// The highlighted row: your choice, or Better flow while there's an instruction (none if it's hidden).
    var highlighted: Int? { instructed ? modes.firstIndex { $0.id == Mode.flow.id } : selected }
    private var suggestion = PanelModel.suggestions.count

    func reset(scope: String) {
        suggestion = Self.suggestions.count
        instruction = ""
        selected = 0
        self.scope = scope
    }
    func move(_ step: Int) {
        if !instructed { selected = min(max(selected + step, 0), modes.count - 1) }   // never Settings
    }
    func cycle(_ step: Int) {
        let slots = Self.suggestions.count + 1   // the extra slot is "empty"
        suggestion = (suggestion + step + slots) % slots
        instruction = suggestion < Self.suggestions.count ? Self.suggestions[suggestion] : ""
    }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let panel = FloatingPanel()
    private let model = PanelModel()
    private let run: (Mode, String) -> Void
    private let openSettings: () -> Void
    private var keys: Any?
    private let settings: Settings

    init(settings: Settings, run: @escaping (Mode, String) -> Void, openSettings: @escaping () -> Void) {
        self.settings = settings
        self.run = run
        self.openSettings = openSettings
        super.init()
        panel.wantsKeyboard = true
        panel.delegate = self
    }

    func toggle(below button: NSStatusBarButton?) {
        if panel.isVisible { return close() }
        let app = NSWorkspace.shared.frontmostApplication
        model.modes = settings.prompts.menuModes
        model.reset(scope: scope(of: app))
        let view = NSHostingView(rootView: PanelView(model: model) { [unowned self] in choose($0) })
        view.layoutSubtreeIfNeeded()
        panel.appearance = Look.saved.appearance
        panel.contentView = view
        panel.setContentSize(view.fittingSize)

        let margin = PanelView.margin, size = panel.frame.size
        if let button, let window = button.window {
            // Opened from the menu bar icon.
            panel.place(NSPoint(x: window.frame.midX - size.width / 2, y: window.frame.minY - 6 - size.height + margin), margin: margin)
        } else if let app, let field = Selection.focusedFrame(of: app) {
            let above = field.maxY + 8
            let fits = above + size.height - 2 * margin < (NSScreen.main?.visibleFrame.maxY ?? 0)
            panel.place(NSPoint(x: field.minX - margin, y: fits ? above - margin : field.minY - 8 - size.height + margin), margin: margin)
        } else {
            let mouse = NSEvent.mouseLocation
            panel.place(NSPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2), margin: margin)
        }
        panel.makeKeyAndOrderFront(nil)
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [unowned self] event in
            let code = event.keyCode, shift = event.modifierFlags.contains(.shift)
            let command = event.modifierFlags.contains(.command)
            return MainActor.assumeIsolated { handle(code, shift: shift, command: command) } ? nil : event
        }
    }

    /// What the next action will work on, if the app tells us.
    private func scope(of app: NSRunningApplication?) -> String {
        guard let app else { return "" }
        guard let selected = Selection.selectedText(in: app) else { return "In \(app.localizedName ?? "this app")" }
        let words = selected.split(whereSeparator: \.isWhitespace).count
        if words > 0 { return "\(words) \(words == 1 ? "word" : "words") selected" }
        return settings.wholeField ? "Whole message" : "Nothing selected"
    }

    func close() {
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    /// Returns true if the key was used by the panel.
    private func handle(_ code: UInt16, shift: Bool, command: Bool) -> Bool {
        if command, code == 43 { choose(model.modes.count); return true }          // ⌘,
        switch code {
        case 125: model.move(1)                                                  // ↓
        case 126: model.move(-1)                                                 // ↑
        case 48: model.cycle(shift ? -1 : 1)      // tab
        case 36, 76: choose(model.highlighted ?? 0)                              // return
        case 53: close()                                                         // esc
        default: return false
        }
        return true
    }

    private func choose(_ index: Int) {
        let instruction = model.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        close()
        guard index < model.modes.count else { return openSettings() }
        let mode = instruction.isEmpty ? model.modes[index] : settings.prompts.mode(Mode.flow.id) ?? Mode.flow
        // Give the keyboard back to your app before copying from it.
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            run(mode, instruction)
        }
    }
}

struct PanelView: View {
    static let margin: CGFloat = 30
    @ObservedObject var model: PanelModel
    let choose: (Int) -> Void
    @FocusState private var typing: Bool
    @Namespace private var highlight

    private let dim = Color.primary.opacity(0.74)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("", text: $model.instruction, prompt: Text("Extra instruction").foregroundColor(dim))
                .textFieldStyle(.plain)
                .font(.system(size: 18))
                .focused($typing)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)

            HStack(spacing: 6) {
                ForEach(PanelModel.suggestions, id: \.self) { text in
                    Button { model.instruction = text; typing = true } label: {
                        Text(text).font(.system(size: 13)).padding(.horizontal, 11).padding(.vertical, 5)
                            .background(.primary.opacity(0.09), in: Capsule())
                    }
                }
                Spacer()
                Text("⇥").font(.system(size: 13)).foregroundStyle(dim)
            }
            .padding(EdgeInsets(top: 4, leading: 6, bottom: 12, trailing: 6))

            VStack(spacing: 2) {
                ForEach(Array(model.modes.enumerated()), id: \.element.id) { index, mode in
                    row(index, mode.name, mode.summary, mode.glyph, mode.color, hint: mode.shortcut?.display ?? "")
                }
                row(model.modes.count, "Settings", nil, .sliders, dim, hint: "⌘ ,")
            }

            HStack {
                Text(model.scope)
                Spacer()
                Text(model.instructed ? "↩ run as Better flow" : "↑↓ choose   ↩ run")
            }
            .font(.system(size: 13))
            .foregroundStyle(dim)
            .padding(EdgeInsets(top: 10, leading: 11, bottom: 2, trailing: 11))
        }
        .buttonStyle(.plain)
        .padding(12)
        .frame(width: 340)
        .background { GlassSurface(radius: 22) }
        .padding(Self.margin)
        .onAppear { typing = true }
    }

    private func row(_ index: Int, _ title: String, _ subtitle: String?, _ glyph: Glyph.Kind, _ color: Color, hint: String) -> some View {
        let selected = model.highlighted == index
        // With an instruction, the other types are out of play.
        let off = model.instructed && index < model.modes.count && !selected
        return Button { choose(index) } label: {
            HStack(spacing: 12) {
                Glyph(kind: glyph).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 14, weight: subtitle == nil ? .regular : .medium))
                        .foregroundStyle(subtitle == nil ? dim : .primary)
                    if let subtitle, !subtitle.isEmpty { Text(subtitle).font(.system(size: 13)).foregroundStyle(dim) }
                }
                Spacer()
                Text(selected ? "↩" : hint).font(.system(size: 13)).foregroundStyle(dim)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.primary.opacity(0.09))
                        .matchedGeometryEffect(id: "selection", in: highlight)
                }
            }
            .contentShape(Rectangle())
            .opacity(off ? 0.7 : 1)
        }
        .disabled(off)
        .animation(.easeOut(duration: 0.14), value: model.highlighted)
    }
}
