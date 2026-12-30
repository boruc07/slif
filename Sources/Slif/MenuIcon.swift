// The loop from the app icon, sized for the menu bar.
import AppKit

enum MenuIcon {
    static func loop() -> NSImage {
        // Same curve as scripts/make-icon.swift, on a 100 x 100 grid with y pointing down.
        let curves: [[CGFloat]] = [
            [24, 62, 40, 50, 40, 39], [40, 30, 30, 31, 30, 42], [30, 56, 40, 66, 48, 62], [56, 58, 66, 46, 66, 37],
            [66, 28, 56, 29, 56, 40], [56, 55, 66, 64, 72, 62], [77, 60, 80, 57, 84, 52],
        ]
        let image = NSImage(size: NSSize(width: 24, height: 16), flipped: true) { _ in
            let scale: CGFloat = 0.32
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: 12 + (x - 50) * scale, y: 8 + (y - 48) * scale) }
            let path = NSBezierPath()
            path.move(to: point(16, 62))
            for c in curves { path.curve(to: point(c[4], c[5]), controlPoint1: point(c[0], c[1]), controlPoint2: point(c[2], c[3])) }
            path.lineWidth = 1.6
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true   // macOS colours menu bar icons itself
        image.accessibilityDescription = "Slif"
        return image
    }
}
