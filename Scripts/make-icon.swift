import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Reuse the exact system basket glyph already used in Kodi's menu bar.
// CoreText renders it without launching NSApplication or requiring a graphical session.
let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Assets")
let iconset = output.appendingPathComponent("Kodi.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for (name, pixels) in [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
] {
    let size = CGFloat(pixels)
    guard
        let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
            bytesPerRow: pixels * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else {
        fatalError("Unable to create icon context")
    }
    let font = CTFontCreateWithName("AppleColorEmoji" as CFString, size * 0.84, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "🧺", attributes: attributes))
    let bounds = CTLineGetImageBounds(line, context)
    context.textPosition = CGPoint(
        x: (size - bounds.width) / 2 - bounds.minX, y: (size - bounds.height) / 2 - bounds.minY)
    CTLineDraw(line, context)
    guard let image = context.makeImage(),
        let destination = CGImageDestinationCreateWithURL(
            iconset.appendingPathComponent(name) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else {
        fatalError("Unable to write icon")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Unable to finalize icon") }
}
try Data(contentsOf: iconset.appendingPathComponent("icon_512x512@2x.png")).write(
    to: output.appendingPathComponent("Kodi.png"), options: .atomic)
print("Basket icon PNGs written to \(output.path)")

// Modern ICNS is a container of typed PNG records. Package the generated sizes
// directly, keeping this reproducible without iconutil's graphical services.
func word(_ value: Int) -> Data {
    var bigEndian = UInt32(value).bigEndian
    return withUnsafeBytes(of: &bigEndian) { Data($0) }
}
let representations = [
    ("icp4", "icon_16x16.png"), ("icp5", "icon_32x32.png"), ("icp6", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"), ("ic08", "icon_256x256.png"), ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png"), ("ic11", "icon_16x16@2x.png"),
    ("ic12", "icon_32x32@2x.png"), ("ic13", "icon_128x128@2x.png"), ("ic14", "icon_256x256@2x.png"),
]
var records = Data()
for (type, filename) in representations {
    let png = try Data(contentsOf: iconset.appendingPathComponent(filename))
    records.append(Data(type.utf8))
    records.append(word(png.count + 8))
    records.append(png)
}
var icon = Data("icns".utf8)
icon.append(word(records.count + 8))
icon.append(records)
let iconURL = output.appendingPathComponent("Kodi.icns")
try icon.write(to: iconURL, options: .atomic)
guard let source = CGImageSourceCreateWithURL(iconURL as CFURL, nil) else {
    fatalError("macOS could not read the app icon")
}
var decodedSizes = Set<Int>()
for index in 0..<CGImageSourceGetCount(source) {
    guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else {
        fatalError("Invalid icon representation")
    }
    decodedSizes.insert(image.width)
}
guard Set([16, 32, 64, 128, 256, 512, 1024]).isSubset(of: decodedSizes) else {
    fatalError("Missing icon sizes: \(decodedSizes)")
}
print("Verified macOS basket icon at \(decodedSizes.sorted()) pixels")
