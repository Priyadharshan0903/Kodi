import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A filesystem revision, including inode identity and change time, not just a filename.
struct FileVersion: Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let size: Int64
    let modifiedSeconds: Int64
    let modifiedNanoseconds: Int64
    let changedSeconds: Int64
    let changedNanoseconds: Int64

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        modifiedSeconds = Int64(info.st_mtimespec.tv_sec)
        modifiedNanoseconds = Int64(info.st_mtimespec.tv_nsec)
        changedSeconds = Int64(info.st_ctimespec.tv_sec)
        changedNanoseconds = Int64(info.st_ctimespec.tv_nsec)
    }

    var cacheKey: String {
        "\(device):\(inode):\(size):\(modifiedSeconds):\(modifiedNanoseconds):\(changedSeconds):\(changedNanoseconds)"
    }
}

enum ScreenshotFileError: LocalizedError {
    case changed, unsupported, tooLarge, unreadable, conversionFailed

    var errorDescription: String? {
        switch self {
        case .changed: return "This screenshot changed or moved. Refresh the line and try again."
        case .unsupported: return "This file is not a supported image."
        case .tooLarge: return "This image exceeds the processing limit. You can open it directly in Finder."
        case .unreadable: return "This screenshot could not be read."
        case .conversionFailed: return "This image could not be copied. Try Copy file instead."
        }
    }
}

enum ScreenshotFile {
    private static let supportedTypes: Set<String> = [
        "public.png", "public.jpeg", "public.heic", "public.heif", "public.tiff", "org.webmproject.webp",
    ]
    static let maximumBytes = 64 * 1024 * 1024
    static let maximumSourcePixels: Double = 100_000_000
    static let maximumConversionPixels: Double = 32_000_000

    static func version(at url: URL) -> FileVersion? {
        guard url.isFileURL else { return nil }
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return FileVersion(info)
    }

    static func isCurrent(_ shot: Shot) -> Bool {
        guard let current = version(at: shot.url), let expected = shot.version else { return false }
        return current == expected
    }

    /// Open without following a symlink at the file entry and read a bounded snapshot from that descriptor.
    /// An image changed while it is being read is discarded instead of cached or copied.
    static func read(_ shot: Shot) throws -> Data {
        guard shot.url.isFileURL else { throw ScreenshotFileError.unsupported }
        let descriptor = open(shot.url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw ScreenshotFileError.changed }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var initial = stat()
        guard fstat(descriptor, &initial) == 0, initial.st_mode & S_IFMT == S_IFREG else {
            throw ScreenshotFileError.unsupported
        }
        let version = FileVersion(initial)
        if let expected = shot.version, expected != version { throw ScreenshotFileError.changed }
        guard initial.st_size >= 0, initial.st_size <= maximumBytes else {
            throw ScreenshotFileError.tooLarge
        }
        var data = Data()
        while data.count <= maximumBytes {
            let chunk = try handle.read(upToCount: min(1024 * 1024, maximumBytes + 1 - data.count)) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        guard data.count <= maximumBytes else { throw ScreenshotFileError.tooLarge }
        var final = stat()
        guard fstat(descriptor, &final) == 0, FileVersion(final) == version else {
            throw ScreenshotFileError.changed
        }
        return data
    }

    static func imageSource(_ data: Data) throws -> CGImageSource {
        guard
            let source = CGImageSourceCreateWithData(
                data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            let type = CGImageSourceGetType(source), supportedTypes.contains(type as String),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
            let height = properties[kCGImagePropertyPixelHeight] as? NSNumber
        else { throw ScreenshotFileError.unsupported }
        let pixels = width.doubleValue * height.doubleValue
        guard width.doubleValue > 0, height.doubleValue > 0, pixels.isFinite, pixels <= maximumSourcePixels
        else {
            throw ScreenshotFileError.tooLarge
        }
        return source
    }

    /// PNG screenshots can be copied byte-for-byte, without expanding them into a TIFF.
    static func clipboardPNG(_ data: Data) throws -> Data {
        let source = try imageSource(data)
        if CGImageSourceGetType(source) as String? == UTType.png.identifier { return data }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
            let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
            width.doubleValue * height.doubleValue <= maximumConversionPixels
        else { throw ScreenshotFileError.tooLarge }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width.intValue, height.intValue),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ScreenshotFileError.conversionFailed
        }
        let output = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                output, UTType.png.identifier as CFString, 1, nil)
        else {
            throw ScreenshotFileError.conversionFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination), output.length <= maximumBytes else {
            throw ScreenshotFileError.conversionFailed
        }
        return output as Data
    }
}
