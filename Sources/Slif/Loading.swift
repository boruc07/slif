// The loading animation: a line being written. Shapes come from design/line-options.html.
import SwiftUI

enum LoadingStyle {
    case loops      // 5: handwriting loops (current)
    case squiggle   // 1: one short squiggle
    case wave       // 6: a wave that keeps travelling

    /// To switch animation, change this line and run scripts/build-app.sh.
    static let current: LoadingStyle = .loops

    var cycle: Double { switch self { case .loops: 1.7; case .squiggle: 0.85; case .wave: 0.567 } }
    var width: CGFloat { self == .loops ? 28 : 16 }
}

struct LoadingLine: View {
    /// How long the last bit of the line takes to finish once the answer is here.
    static let finishTime = 0.16

    var style = LoadingStyle.current
    let started: Date
    var finishing: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var still

    private let pen = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)

    /// How much of the line is drawn, and how visible it is, `elapsed` seconds in.
    /// One cycle: write (70%), hold (15%), fade (15%).
    private func frame(_ elapsed: Double) -> (drawn: Double, opacity: Double) {
        let t = elapsed.truncatingRemainder(dividingBy: style.cycle) / style.cycle
        let ease = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.45, y: 0), endControlPoint: UnitPoint(x: 0.35, y: 1))
        return (ease.value(at: min(t / 0.7, 1)), t < 0.85 ? 1 : max(0, (1 - t) / 0.15))
    }

    /// Once the answer is here, complete the stroke from where it was instead of cutting it off.
    private func stroke(at now: Date) -> (drawn: Double, opacity: Double) {
        if still { return (1, 1) }   // "Reduce motion" is on: show the finished line
        var (drawn, opacity) = frame((finishing ?? now).timeIntervalSince(started))
        if let finishing {
            drawn += (1 - drawn) * min(max(now.timeIntervalSince(finishing) / Self.finishTime, 0), 1)
            opacity = 1
        }
        return (drawn, opacity)
    }

    var body: some View {
        TimelineView(.animation(paused: still)) { context in
            content(at: context.date)
        }
        .frame(width: style.width, height: 16)
    }

    @ViewBuilder private func content(at now: Date) -> some View {
        if style == .wave {
            // Soft edges, so the wave never looks chopped off.
            LineShape(style: .wave, phase: still ? 0 : now.timeIntervalSince(started) / style.cycle)
                .stroke(style: pen)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25),
                                             .init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
        } else {
            let (drawn, opacity) = stroke(at: now)
            LineShape(style: style)
                .trim(from: 0, to: drawn)
                .stroke(style: pen)
                .opacity(opacity)
        }
    }
}

private struct LineShape: Shape {
    let style: LoadingStyle
    var phase: Double = 0

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            p.addCurve(to: point(x, y), control1: point(x1, y1), control2: point(x2, y2))
        }
        switch style {
        case .loops:
            p.move(to: point(2, 11))
            curve(5, 11, 8, 4, 6, 4);       curve(4, 4, 5, 11, 8, 11)
            curve(11, 11, 14, 4, 12, 4);    curve(10, 4, 11, 11, 14, 11)
            curve(17, 11, 20, 4, 18, 4);    curve(16, 4, 17, 11, 20, 11)
            curve(23, 11, 24, 9, 26, 7)
        case .squiggle:
            p.move(to: point(2, 10))
            curve(4, 4, 6, 4, 7, 8);        curve(8, 12, 10, 11, 11, 8);    curve(12, 5, 13, 5, 14, 6)
        case .wave:
            // One wave is 8 points long; sliding it left by up to 8 makes it loop seamlessly.
            let shift = CGFloat(phase.truncatingRemainder(dividingBy: 1)) * 8
            var x = -8 - shift
            p.move(to: point(x, 8))
            while x < 24 {
                p.addQuadCurve(to: point(x + 4, 8), control: point(x + 2, 4))
                p.addQuadCurve(to: point(x + 8, 8), control: point(x + 6, 12))
                x += 8
            }
        }
        return p
    }
}
