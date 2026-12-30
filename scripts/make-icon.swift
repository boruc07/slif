// Draws the app icon (handwriting loops on milk glass) into an .iconset folder.
import AppKit

let out = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: s, y: s)

    let context = NSGraphicsContext.current!.cgContext
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x000000, 0.25); shadow.shadowBlurRadius = 28 * s; shadow.shadowOffset = NSSize(width: 0, height: -12 * s)
    shadow.set(); color(0xffffff).setFill(); tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [color(0xffffff), color(0xe7e3f1)])!.draw(in: tile, angle: -45)
    color(0xffffff, 0.8).setStroke(); tile.lineWidth = 8; tile.stroke()

    // The curve is on a 100 x 100 grid with y pointing down (see Sources/Slif/MenuIcon.swift).
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 512 + (x - 50) * 9, y: 512 - (y - 48) * 9) }
    let curves: [[CGFloat]] = [
        [24, 62, 40, 50, 40, 39], [40, 30, 30, 31, 30, 42], [30, 56, 40, 66, 48, 62], [56, 58, 66, 46, 66, 37],
        [66, 28, 56, 29, 56, 40], [56, 55, 66, 64, 72, 62], [77, 60, 80, 57, 84, 52],
    ]
    context.saveGState()
    context.move(to: point(16, 62))
    for c in curves { context.addCurve(to: point(c[4], c[5]), control1: point(c[0], c[1]), control2: point(c[2], c[3])) }
    context.setLineWidth(pixels <= 64 ? 84 : 60); context.setLineCap(.round); context.setLineJoin(.round)
    context.replacePathWithStrokedPath()
    context.clip()
    let ink = CGGradient(colorsSpace: nil, colors: [color(0x8c4560).cgColor, color(0x524c87).cgColor] as CFArray, locations: nil)!
    context.drawLinearGradient(ink, start: point(16, 30), end: point(84, 66), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
    NSGraphicsContext.current!.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size)@2x.png"))
}
