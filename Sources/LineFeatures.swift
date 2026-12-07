import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Pinned screenshots hang first and never count toward the screenshot limit.
enum ShotArrangement {
    static func arrange(_ sorted: [Shot], pinned: Set<String>, limit: Int) -> [Shot] {
        let pinnedShots = sorted.filter { pinned.contains($0.url.path) }
        let others = sorted.filter { !pinned.contains($0.url.path) }
        return pinnedShots + others.prefix(max(0, limit))
    }
}

/// Pins are saved as file paths, so they survive relaunches and folder changes. Paths are stored
/// in the clear: they name files already listed in a folder the person can read, so hashing them
/// would hide nothing and would prevent pruning pins for files that are gone.
enum PinStorage {
    static let key = "kodi.pins.v1"

    static func load(from storage: (any PreferencesStorage)?) -> Set<String> {
        guard let data = storage?.data(forKey: key),
            let paths = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return Set(paths)
    }

    static func save(_ pins: Set<String>, to storage: (any PreferencesStorage)?) {
        guard let storage, let data = try? JSONEncoder().encode(pins.sorted()) else { return }
        storage.set(data, forKey: key)
    }

    /// The pins whose file sits directly in `folder`. Paths are compared in standard form, so a
    /// trailing slash or `..` in the folder setting does not hide its pins.
    static func pins(_ pins: Set<String>, in folder: URL) -> Set<String> {
        let folderPath = folder.standardizedFileURL.path
        return pins.filter {
            URL(fileURLWithPath: $0).deletingLastPathComponent().standardizedFileURL.path == folderPath
        }
    }
}

/// A file Kodi moved to the Trash, remembered so Undo can put it back.
struct TrashedShot: Sendable, Equatable {
    let original: URL
    let trashed: URL
    let wasPinned: Bool
}

/// Matching ignores case, accents, and character width, and every word of the query must appear.
enum ShotSearch {
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    static func words(_ query: String) -> [String] {
        fold(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    static func matches(_ words: [String], in foldedText: String) -> Bool {
        words.allSatisfy { foldedText.contains($0) }
    }
}

/// Reads the words in a screenshot with on-device text recognition. Nothing leaves the Mac.
enum TextRecognizer {
    static let maximumPixels = 2400

    static func text(in shot: Shot) -> String? {
        autoreleasepool { () -> String? in
            guard let data = try? ScreenshotFile.read(shot), let source = try? ScreenshotFile.imageSource(data)
            else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumPixels,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            do {
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            } catch {
                return nil
            }
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return lines.joined(separator: "\n")
        }
    }
}
