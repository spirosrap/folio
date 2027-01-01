// Draws Folio's mark (Upstream/icon.svg: the rising line and its dot) in the shape a Mac icon has.
//   swift Scripts/make_icon.swift OUTPUT.png
import AppKit

guard CommandLine.arguments.count == 2 else {
    fputs("usage: make_icon.swift OUTPUT.png\n", stderr)
    exit(2)
}

let side = 1024
guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fputs("could not make a canvas\n", stderr)
    exit(1)
}
NSGraphicsContext.current = context

func colour(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

// The plate: 824 of the 1024 points, as Mac icons are, with a soft shadow under it.
let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGraphicsContext.saveGraphicsState()
let under = NSShadow()
under.shadowColor = NSColor.black.withAlphaComponent(0.32)
under.shadowBlurRadius = 26
under.shadowOffset = NSSize(width: 0, height: -12)
under.set()
colour(0x12161c).setFill()
plate.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(colors: [colour(0x0d1116), colour(0x1c232d)])!.draw(in: plate, angle: 90)

// The icon is drawn on a 128-point grid with its origin at the top left; the plate's is at the bottom left.
func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
    NSPoint(x: 100 + x * 824 / 128, y: 100 + (128 - y) * 824 / 128)
}

NSGraphicsContext.saveGraphicsState()
plate.addClip()
let glow = NSShadow()
glow.shadowColor = colour(0x3987e5, 0.45)
glow.shadowBlurRadius = 44
glow.shadowOffset = NSSize(width: 0, height: -6)
glow.set()
let line = NSBezierPath()
line.move(to: at(22, 86))
line.line(to: at(46, 62))
line.line(to: at(64, 76))
line.line(to: at(106, 34))
line.lineWidth = 10 * 824 / 128
line.lineCapStyle = .round
line.lineJoinStyle = .round
colour(0x3987e5).setStroke()
line.stroke()
NSGraphicsContext.restoreGraphicsState()

let r: CGFloat = 9 * 824 / 128
let dot = at(106, 34)
colour(0xf0efec).setFill()
NSBezierPath(ovalIn: NSRect(x: dot.x - r, y: dot.y - r, width: r * 2, height: r * 2)).fill()

// A hairline of light along the plate's edge.
NSColor.white.withAlphaComponent(0.07).setStroke()
let edge = NSBezierPath(roundedRect: NSRect(x: 101.5, y: 101.5, width: 821, height: 821), xRadius: 183.5, yRadius: 183.5)
edge.lineWidth = 3
edge.stroke()

context.flushGraphics()
guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("could not write the picture\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
