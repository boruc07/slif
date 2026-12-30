// The look: milky frosted glass, light or dark, with a small touch of colour per mode.
import SwiftUI
import SlifCore

extension Mode.Tint {
    /// Deeper in light mode, paler in dark mode, so it stays readable on both.
    var color: Color {
        switch self {
        case .plum: Color(light: 0x8c4560, dark: 0xe2a3b8)
        case .indigo: Color(light: 0x524c87, dark: 0xb5afe8)
        case .brown: Color(light: 0x80553a, dark: 0xdcb094)
        case .teal: Color(light: 0x1f6b6b, dark: 0x8fd0cd)
        case .green: Color(light: 0x4a6b34, dark: 0xb2d294)
        case .blue: Color(light: 0x2f5d8c, dark: 0x9cc3ee)
        case .rose: Color(light: 0x9a3f3f, dark: 0xeea7a2)
        case .slate: Color(light: 0x55606e, dark: 0xbcc5d3)
        }
    }
}

extension Mode {
    var color: Color { tint.color }
    var glyph: Glyph.Kind {
        switch id {
        case "fix": .check
        case "flow": .waves
        case "concise": .lines
        default: .spark
        }
    }
}

extension Color {
    init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

/// The thin line icons from the mockup, drawn on its 24 × 24 grid.
struct Glyph: View {
    enum Kind { case check, waves, lines, spark, sliders }
    let kind: Kind
    var size: CGFloat = 20

    var body: some View {
        GlyphShape(kind: kind)
            .stroke(style: StrokeStyle(lineWidth: size * 0.077, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

private struct GlyphShape: Shape {
    let kind: Glyph.Kind

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            p.move(to: point(x1, y1)); p.addLine(to: point(x2, y2))
        }
        switch kind {
        case .check:
            p.move(to: point(4, 13)); p.addLine(to: point(8.5, 17.5)); p.addLine(to: point(20, 6))
        case .waves:
            for y in [CGFloat(8), 16] {
                p.move(to: point(3, y))
                p.addCurve(to: point(12, y), control1: point(6, y - 3), control2: point(9, y - 3))
                p.addCurve(to: point(21, y), control1: point(15, y + 3), control2: point(18, y + 3))
            }
        case .lines:
            line(4, 7, 20, 7); line(7, 12, 17, 12); line(10, 17, 14, 17)
        case .spark:
            p.move(to: point(12, 4))
            p.addQuadCurve(to: point(20, 12), control: point(13.2, 10.8))
            p.addQuadCurve(to: point(12, 20), control: point(13.2, 13.2))
            p.addQuadCurve(to: point(4, 12), control: point(10.8, 13.2))
            p.addQuadCurve(to: point(12, 4), control: point(10.8, 10.8))
        case .sliders:
            line(4, 8, 13, 8); line(19, 8, 20, 8); line(4, 16, 5, 16); line(11, 16, 20, 16)
            p.addEllipse(in: CGRect(x: 13, y: 5, width: 6, height: 6))
            p.addEllipse(in: CGRect(x: 5, y: 13, width: 6, height: 6))
        }
        return p.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

/// A sheet of frosted glass: system blur, a faint white sheen, a bright edge and a soft shadow.
struct GlassSurface: View {
    @MainActor static var forPicture = false
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let small = radius < 20
        let shape = RoundedRectangle(cornerRadius: radius, style: small ? .circular : .continuous)
        let light = scheme == .light
        ZStack {
            // Shadow around the sheet, cut out underneath so the glass stays clear.
            shape.fill(.black)
                .shadow(color: .black.opacity(small ? 0.18 : 0.24), radius: small ? 8 : 14, y: small ? 3 : 8)
                .overlay(shape.blendMode(.destinationOut))
                .compositingGroup()
            // The system blur can't be drawn into a picture, so pictures show the tint alone.
            if !GlassSurface.forPicture { Frost(radius: radius) }
            // The tint that keeps text readable whatever is behind the glass.
            shape.fill(light ? Color(light: 0xf4f3f7, dark: 0xf4f3f7).opacity(0.68)
                             : Color(light: 0x3b3944, dark: 0x3b3944).opacity(0.68))
            shape.fill(LinearGradient(stops: [
                .init(color: .white.opacity(light ? 0.40 : 0.13), location: 0),
                .init(color: .white.opacity(light ? 0.14 : 0.04), location: 0.45),
                .init(color: .white.opacity(light ? 0.30 : 0.09), location: 1),
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(light ? 0.95 : 0.38), .white.opacity(light ? 0.6 : 0.14)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
            shape.stroke(.black.opacity(light ? 0.10 : 0.45), lineWidth: 0.5)
        }
    }
}

/// The system's background blur. Forced "active" so it looks the same in a window that isn't focused.
struct Frost: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow   // the most see-through of the system materials
        view.blendingMode = .behindWindow
        view.state = .active
        // A stretchable rounded rectangle, so the blur has the same corners as the sheet.
        let side = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { [radius] rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A floating window that never takes over from the app you're typing in.
final class FloatingPanel: NSPanel {
    var wantsKeyboard = false
    override var canBecomeKey: Bool { wantsKeyboard }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false   // the glass draws its own, without a dark outline
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        animationBehavior = .none
    }

    /// Keeps what you can see on screen. `margin` is the empty room around it for the shadow.
    func place(_ origin: NSPoint, margin: CGFloat) {
        let screen = NSScreen.screens.first { $0.frame.contains(origin) } ?? NSScreen.main
        var p = origin
        if let area = screen?.visibleFrame.insetBy(dx: 6 - margin, dy: 6 - margin) {
            p.x = min(max(p.x, area.minX), area.maxX - frame.width)
            p.y = min(max(p.y, area.minY), area.maxY - frame.height)
        }
        setFrameOrigin(p)
    }
}
