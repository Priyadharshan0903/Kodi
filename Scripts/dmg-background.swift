import AppKit
import ImageIO
import UniformTypeIdentifiers

// Draw in Finder points. The exported image carries a 144 dpi resolution for Retina displays.
// Finder anchors pictures at the upper left. Keep the install steps in its
// 720-point opening window and extend the scene for expanded windows.
let width = 5120, height = 2880, scale = 2
let output = URL(fileURLWithPath: CommandLine.arguments[1])
let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("website/assets")
let context = CGContext(data: nil, width: width * scale, height: height * scale,
    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
context.translateBy(x: 0, y: CGFloat(height))
context.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
context.interpolationQuality = .high

func color(_ rgb: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
}
let paper = color(0xf7f1e5), ink = color(0x173839), gold = color(0xeab36d)
func fill(_ rect: CGRect, _ tint: NSColor) {
    tint.setFill()
    NSBezierPath(rect: rect).fill()
}
func text(_ value: String, x: CGFloat, y: CGFloat, font: String, size: CGFloat, tint: NSColor) {
    let face = NSFont(name: font, size: size) ?? NSFont.systemFont(ofSize: size)
    (value as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: face, .foregroundColor: tint])
}
func stroke(_ path: NSBezierPath, _ tint: NSColor, _ weight: CGFloat) {
    tint.setStroke()
    path.lineWidth = weight
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.stroke()
}
func image(_ name: String, in box: CGRect) {
    guard let image = NSImage(contentsOf: assets.appendingPathComponent(name)) else { fatalError(name) }
    image.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}

// Each little print is an actual screenshot from the Kodi website.
func hang(_ name: String, at pin: CGPoint, angle: CGFloat, size: CGSize) {
    context.saveGState()
    context.translateBy(x: pin.x, y: pin.y)
    context.rotate(by: angle * .pi / 180)
    let printBox = CGRect(x: -size.width / 2, y: 4, width: size.width, height: size.height)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 1, height: -3), blur: 4, color: color(0x172d2d).withAlphaComponent(0.22).cgColor)
    fill(printBox, .white)
    context.restoreGState()
    image(name, in: CGRect(x: printBox.minX + 3, y: 7, width: size.width - 6, height: (size.width - 6) * 2 / 3))
    image("peg.svg", in: CGRect(x: -5, y: -9, width: 10, height: 25))
    context.restoreGState()
}

fill(CGRect(x: 0, y: 0, width: width, height: height), paper)
image("kodi-mark.svg", in: CGRect(x: 38, y: 25, width: 53, height: 22))
text("Kodi", x: 99, y: 24, font: "HelveticaNeue-Medium", size: 17, tint: ink)
text("Unpeg Kodi.", x: 35, y: 54, font: "Georgia-Italic", size: 48, tint: ink)
text("Drag the hanging app into Applications.", x: 39, y: 123,
     font: "HelveticaNeue", size: 16, tint: ink)

let wire = NSBezierPath()
wire.move(to: CGPoint(x: 327, y: -3))
wire.curve(to: CGPoint(x: 724, y: 17), controlPoint1: CGPoint(x: 458, y: 50), controlPoint2: CGPoint(x: 583, y: 60))
wire.curve(to: CGPoint(x: 800, y: -8), controlPoint1: CGPoint(x: 750, y: 9), controlPoint2: CGPoint(x: 775, y: 1))
stroke(wire, color(0x6b7469), 1.25)
hang("shot-kolam.png", at: CGPoint(x: 452, y: 32), angle: -8, size: CGSize(width: 103, height: 79))
hang("shot-recipe.png", at: CGPoint(x: 574, y: 41), angle: 6, size: CGSize(width: 110, height: 84))
hang("shot-weather.png", at: CGPoint(x: 695, y: 25), angle: -7, size: CGSize(width: 91, height: 70))

// This field holds the two live Finder items. The arrow is the only printed element between them.
let rail = CGRect(x: 0, y: 163, width: width, height: 179)
fill(rail, color(0x244c4c))
for y in stride(from: 171, through: 339, by: 13) {
    for x in stride(from: 5, through: width, by: 13) {
        color(0x42615c).setFill()
        NSBezierPath(ovalIn: CGRect(x: CGFloat(x), y: CGFloat(y), width: 1.1, height: 1.1)).fill()
    }
}
// The real app icon sits under this peg. Pull down and across to the real folder.
let installLine = NSBezierPath()
installLine.move(to: CGPoint(x: -3, y: 179))
installLine.curve(to: CGPoint(x: 330, y: 162), controlPoint1: CGPoint(x: 101, y: 204), controlPoint2: CGPoint(x: 220, y: 202))
stroke(installLine, color(0xc4ab7d), 1.5)

// Mount the live icon and its Finder label on a print, like the photos above.
let kodiCenter = CGPoint(x: 176, y: 238)
let applicationsCenter = CGPoint(x: 535, y: 253)
let printBox = CGRect(x: kodiCenter.x - 47, y: kodiCenter.y - 47, width: 94, height: 114)
context.saveGState()
context.setShadow(offset: CGSize(width: 1, height: -3), blur: 5, color: ink.withAlphaComponent(0.55).cgColor)
fill(printBox, paper)
context.restoreGState()
stroke(NSBezierPath(rect: printBox.insetBy(dx: 0.5, dy: 0.5)), .white, 1)
image("peg.svg", in: CGRect(x: 170, y: 179, width: 13, height: 32.5))

// Draw along the line joining the two icon centers in the Finder layout in build.sh.
context.saveGState()
context.translateBy(x: kodiCenter.x, y: kodiCenter.y)
let dx = applicationsCenter.x - kodiCenter.x, dy = applicationsCenter.y - kodiCenter.y
context.rotate(by: atan2(dy, dx))
let tipX = hypot(dx, dy) - 63
let arrow = NSBezierPath()
arrow.move(to: CGPoint(x: 73, y: 0))
arrow.line(to: CGPoint(x: tipX, y: 0))
arrow.move(to: CGPoint(x: tipX - 13, y: -8))
arrow.line(to: CGPoint(x: tipX, y: 0))
arrow.line(to: CGPoint(x: tipX - 13, y: 8))
stroke(arrow, gold, 2.25)
context.restoreGState()

text("Open Kodi from Applications.", x: 38, y: 363, font: "Georgia", size: 23, tint: ink)
text("Hover at the notch to reveal the line. Point at a screenshot and press Space to preview it.",
     x: 39, y: 405, font: "HelveticaNeue", size: 14, tint: ink)

// The wider view reveals another row of prints beyond the installation steps.
let lowerWire = NSBezierPath()
lowerWire.move(to: CGPoint(x: -3, y: 491))
lowerWire.curve(to: CGPoint(x: 1970, y: 343),
                controlPoint1: CGPoint(x: 650, y: 625), controlPoint2: CGPoint(x: 1320, y: 589))
stroke(lowerWire, color(0xb2ac98), 1.25)
hang("shot-boarding.png", at: CGPoint(x: 756, y: 568), angle: 5, size: CGSize(width: 123, height: 94))
hang("shot-calendar.png", at: CGPoint(x: 944, y: 562), angle: -4, size: CGSize(width: 105, height: 81))
hang("shot-review.png", at: CGPoint(x: 1108, y: 549), angle: -6, size: CGSize(width: 116, height: 90))

let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, [
    kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144
] as CFDictionary)
guard CGImageDestinationFinalize(destination) else { fatalError("Couldn't write the installer artwork") }
