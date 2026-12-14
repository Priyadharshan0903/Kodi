import Foundation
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
