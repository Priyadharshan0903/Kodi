import Foundation
import AppKit
import Vision

// Read what Finder actually rendered. A valid TIFF and a resolvable alias alone
// both passed inspection on a disk image that opened with a blank background.
let image = URL(fileURLWithPath: CommandLine.arguments[1])
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["en-US"]
try VNImageRequestHandler(url: image).perform([request])
let words = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
let text = words.joined(separator: " ").lowercased()
guard text.contains("unpeg kodi"), text.contains("open kodi from applications") else {
    throw NSError(domain: "InstallerArtwork", code: 1, userInfo: [
        NSLocalizedDescriptionKey: "Finder window is missing the installer instructions. Visible text: " + text
    ])
}
print("Finder rendered the welcome heading and first-launch instructions.")

if CommandLine.arguments.dropFirst(2).contains("--expanded") {
    guard let bitmap = try NSBitmapImageRep(data: Data(contentsOf: image)) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    let x = bitmap.pixelsWide - 32
    let samples = stride(from: 32, to: bitmap.pixelsHigh - 32, by: 8).compactMap {
        // screencapture can leave the PNG untagged. Read its stored RGB values.
        bitmap.colorAt(x: x, y: $0)
    }
    func matches(_ color: NSColor, _ rgb: (Int, Int, Int)) -> Bool {
        return abs(color.redComponent * 255 - CGFloat(rgb.0)) < 12
            && abs(color.greenComponent * 255 - CGFloat(rgb.1)) < 12
            && abs(color.blueComponent * 255 - CGFloat(rgb.2)) < 12
    }
    guard bitmap.pixelsWide >= 1000, bitmap.pixelsHigh >= 640,
          samples.contains(where: { matches($0, (36, 76, 76)) }),
          samples.contains(where: { matches($0, (247, 241, 229)) }) else {
        throw NSError(domain: "InstallerArtwork", code: 2, userInfo: [
            NSLocalizedDescriptionKey: "The expanded Finder window is missing the teal band or paper near its right edge."
        ])
    }
    print("Finder rendered the teal band and paper across the expanded window.")
}
