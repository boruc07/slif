// The small coloured label next to your text: working, done, or what went wrong.
import SwiftUI
import SlifCore

enum LabelState {
    case working(Mode)
    case done(Mode, String?)
    case message(String, button: String?, action: () -> Void)
}

@MainActor
final class LabelController {
    private let panel = FloatingPanel()
    private var hiding: Task<Void, Never>?
    private var origin: NSPoint?
    /// When the current loading animation began, so it isn't restarted half way.
    private var working: Date?
    private var finishing: Task<Void, Never>?
    private var shown: LabelState?

    func show(_ state: LabelState, near app: NSRunningApplication) {
        hiding?.cancel()
        finishing?.cancel()
        // Done while the line is still being written? Let it finish first.
        if case .done = state, let started = working, case .working(let mode) = shown, LoadingStyle.current != .wave {
            working = nil
            render(LabelView(state: .working(mode), started: started, finishing: Date()))
            finishing = Task { [weak self] in
                try? await Task.sleep(for: .seconds(LoadingLine.finishTime + 0.05))
                if !Task.isCancelled { self?.show(state, near: app) }
            }
            return
        }
        if case .working = state { working = working ?? Date() } else { working = nil }
        shown = state
        render(LabelView(state: state, started: working ?? Date()), near: app)
        if case .message(_, let button, _) = state {
            panel.ignoresMouseEvents = false
            hide(after: button == nil ? 2.5 : 8)
        } else {
            panel.ignoresMouseEvents = true
            if case .done(_, let text) = state { hide(after: text == nil ? 0.7 : 1.1) }
        }
        panel.orderFrontRegardless()
    }

    private func render(_ label: LabelView, near app: NSRunningApplication? = nil) {
        let view = NSHostingView(rootView: label)
        view.layoutSubtreeIfNeeded()
        panel.appearance = Look.saved.appearance
        panel.contentView = view
        panel.setContentSize(view.fittingSize)

        // Stay in the same spot while one job goes from "working" to "done".
        if let app, !panel.isVisible || origin == nil {
            if let field = Selection.focusedFrame(of: app) {
                origin = NSPoint(x: field.minX - LabelView.margin, y: field.maxY + 4 - LabelView.margin)
            } else {
                let mouse = NSEvent.mouseLocation
                origin = NSPoint(x: mouse.x + 12, y: mouse.y + 12)
            }
        }
        panel.place(origin!, margin: LabelView.margin)
        panel.alphaValue = 1
    }

    func hide() {
        hiding?.cancel()
        finishing?.cancel()
        working = nil
        panel.orderOut(nil)
        origin = nil
    }

    private func hide(after seconds: Double) {
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                self.panel.animator().alphaValue = 0
            }
            if !Task.isCancelled { self.hide() }
        }
    }
}

struct LabelView: View {
    static let margin: CGFloat = 22
    let state: LabelState
    var started = Date()
    var finishing: Date? = nil
    var style = LoadingStyle.current

    var body: some View {
        HStack(spacing: 7) {
            icon
            content
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.primary)
        .padding(.horizontal, hasText ? 11 : 9)
        .frame(minWidth: 30, minHeight: 30)
        .background { GlassSurface(radius: 15) }
        .padding(Self.margin)
        .fixedSize()
    }

    @ViewBuilder private var icon: some View {
        switch state {
        case .working(let mode):
            LoadingLine(style: style, started: started, finishing: finishing).foregroundStyle(mode.color)
        case .done(let mode, _): Glyph(kind: .check, size: 15).foregroundStyle(mode.color)
        case .message: Image(systemName: "exclamationmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color(light: 0xa8641c, dark: 0xe8b273))
        }
    }

    private var hasText: Bool {
        switch state {
        case .working: false
        case .done(_, let text): text != nil
        case .message: true
        }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .working: EmptyView()
        case .done(_, let text): if let text { Text(text) }
        case .message(let text, let button, let action):
            Text(text)
            if let button {
                Button(button, action: action).buttonStyle(.plain).fontWeight(.semibold)
                    .foregroundStyle(Color.accentColor)
            }
        }
    }
}
