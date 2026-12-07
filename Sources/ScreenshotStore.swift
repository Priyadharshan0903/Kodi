import AppKit
import Darwin
import ImageIO

struct Shot: Identifiable, Equatable, Sendable {
    let url: URL
    let date: Date
    let modified: Date
    let fileSize: Int
    let version: FileVersion?
    var id: URL { url }
    let revision: String

    init(url: URL, date: Date, modified: Date, fileSize: Int, version: FileVersion? = nil) {
        self.url = url
        self.date = date
        self.modified = modified
        self.fileSize = fileSize
        self.version = version
        revision = "\(url.path)|\(version?.cacheKey ?? "\(modified.timeIntervalSince1970)|\(fileSize)")"
    }
}

enum ScreenshotScanner {
    static let extensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "webp"]
    static func systemFolder() -> URL {
        if let path = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
            !path.isEmpty
        {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }
    static func folder(for configuration: Configuration) -> URL {
        configuration.customFolder.isEmpty ? systemFolder() : URL(fileURLWithPath: configuration.customFolder)
    }
    static func isScreenshot(_ url: URL) -> Bool {
        guard extensions.contains(url.pathExtension.lowercased()) else { return false }
        let name = url.lastPathComponent
        if name.hasPrefix("Screenshot") || name.hasPrefix("Screen Shot") { return true }
        let attribute = "com.apple.metadata:kMDItemIsScreenCapture"
        let length = getxattr(url.path, attribute, nil, 0, 0, XATTR_NOFOLLOW)
        guard length > 0, length <= 4096 else { return false }
        var data = Data(count: length)
        let read = data.withUnsafeMutableBytes { buffer in
            getxattr(url.path, attribute, buffer.baseAddress, buffer.count, 0, XATTR_NOFOLLOW)
        }
        guard read == length,
            let value = try? PropertyListSerialization.propertyList(from: data, format: nil) as? Bool
        else { return false }
        return value
    }
    static func scan(folder: URL, allImages: Bool, order: SortOrder, limit: Int) throws -> [Shot] {
        guard limit > 0 else { return [] }
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .creationDateKey, .contentModificationDateKey, .fileSizeKey,
        ]
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        return files.compactMap { url -> Shot? in
            guard extensions.contains(url.pathExtension.lowercased()), allImages || isScreenshot(url),
                let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                let version = ScreenshotFile.version(at: url), version.size <= ScreenshotFile.maximumBytes
            else { return nil }
            let modified = values.contentModificationDate ?? .distantPast
            return Shot(
                url: url, date: values.creationDate ?? modified, modified: modified,
                fileSize: values.fileSize ?? 0, version: version)
        }.sorted {
            if $0.date == $1.date { return $0.url.path < $1.url.path }
            return order == .newest ? $0.date > $1.date : $0.date < $1.date
        }.prefix(max(0, limit)).map { $0 }
    }
}

final class DecodedThumbnail: @unchecked Sendable {
    let image: CGImage
    let cacheKey: String
    var aspectRatio: Double { Double(image.width) / Double(image.height) }

    init(image: CGImage, cacheKey: String) {
        self.image = image
        self.cacheKey = cacheKey
    }
}

final class DecodeCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var cancelled: Bool { lock.withLock { value } }
    func cancel() { lock.withLock { value = true } }
}

/// Bounded cache, two decoding workers, and no image decoding on the UI thread.
final class ThumbnailService: @unchecked Sendable {
    static let shared = ThumbnailService()
    private let cache = NSCache<NSString, DecodedThumbnail>()
    // Keep the layout of previously visited shots even after their larger bitmap is evicted.
    private let aspectRatios = NSCache<NSString, NSNumber>()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "local.kodi.thumbnails"
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = 2
        return queue
    }()
    init() {
        cache.totalCostLimit = 48 * 1024 * 1024
        cache.countLimit = 100
        aspectRatios.countLimit = 500
    }
    func cacheKey(for shot: Shot, pixels: Int) -> String {
        "\(shot.revision)|\(min(max(1, pixels), 2048))"
    }

    func cachedThumbnail(forKey key: String) -> DecodedThumbnail? {
        cache.object(forKey: key as NSString)
    }

    func knownAspectRatio(for shot: Shot) -> Double? {
        aspectRatios.object(forKey: shot.revision as NSString)?.doubleValue
    }

    func load(_ shot: Shot, pixels: Int) async -> DecodedThumbnail? {
        guard !Task.isCancelled else { return nil }
        let pixels = min(max(1, pixels), 2048)
        let key = cacheKey(for: shot, pixels: pixels)
        if let cached = cachedThumbnail(forKey: key) { return cached }
        let cancellation = DecodeCancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.addOperation { [self] in
                    guard !cancellation.cancelled else {
                        continuation.resume(returning: nil)
                        return
                    }
                    if let cached = cache.object(forKey: key as NSString) {
                        continuation.resume(returning: cached)
                        return
                    }
                    let result: DecodedThumbnail? = autoreleasepool {
                        guard !cancellation.cancelled, let data = try? ScreenshotFile.read(shot),
                            !cancellation.cancelled, let source = try? ScreenshotFile.imageSource(data)
                        else { return nil }
                        let options: [CFString: Any] = [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceThumbnailMaxPixelSize: pixels,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceShouldCacheImmediately: true,
                        ]
                        guard
                            let cgImage = CGImageSourceCreateThumbnailAtIndex(
                                source, 0, options as CFDictionary)
                        else { return nil }
                        guard !cancellation.cancelled else { return nil }
                        let decoded = DecodedThumbnail(image: cgImage, cacheKey: key)
                        aspectRatios.setObject(NSNumber(value: decoded.aspectRatio), forKey: shot.revision as NSString)
                        cache.setObject(
                            decoded, forKey: key as NSString, cost: cgImage.bytesPerRow * cgImage.height)
                        return decoded
                    }
                    continuation.resume(returning: result)
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }
    func clear() {
        cache.removeAllObjects()
        aspectRatios.removeAllObjects()
    }
}

final class FolderWatcher {
    private var source: DispatchSourceFileSystemObject?
    init?(url: URL, changed: @escaping @Sendable () -> Void) {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let watcher = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete, .attrib, .revoke], queue: .main)
        watcher.setEventHandler(handler: changed)
        watcher.setCancelHandler { close(descriptor) }
        source = watcher
        watcher.resume()
    }
    deinit { source?.cancel() }
}

@MainActor
final class ScreenshotStore: ObservableObject {
    @Published private(set) var shots: [Shot] = []
    @Published private(set) var loading = true
    @Published var error: String?
    /// Set briefly after a successful copy so the tile can show a confirmation.
    @Published private(set) var copiedID: URL?
    @Published private(set) var folder: URL
    private var configuration: Configuration
    private var watcher: FolderWatcher?
    private var refreshTask: Task<Void, Never>?
    private var pendingScan: Task<Void, Never>?
    private var generation = 0
    private var actionInFlight = false
    private var scanning = false
    private var needsRescan = false
    private var isVisible = false
    private var monitoring = true

    init(configuration: Configuration, monitoring: Bool = true) {
        self.configuration = configuration
        self.monitoring = monitoring
        folder = ScreenshotScanner.folder(for: configuration)
        if monitoring { watch() }
    }
    func configure(_ value: Configuration) {
        let newFolder = ScreenshotScanner.folder(for: value)
        let sourceChanged = newFolder != folder
        let filterChanged =
            value.includeAllImages != configuration.includeAllImages
            || value.maximumShots != configuration.maximumShots || value.sortOrder != configuration.sortOrder
        configuration = value
        if sourceChanged || filterChanged { generation += 1 }
        if sourceChanged {
            folder = newFolder
            shots = []
            loading = true
            ThumbnailService.shared.clear()
            watch()
        }
        if sourceChanged || filterChanged { reload() }
    }
    private func watch() {
        guard monitoring else { return }
        watcher = nil
        watcher = FolderWatcher(url: folder) { [weak self] in
            Task { @MainActor [weak self] in self?.scheduleReload() }
        }
    }
    private func scheduleReload() {
        pendingScan?.cancel()
        pendingScan = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.reload()
        }
    }
    func setVisible(_ visible: Bool) {
        guard monitoring, isVisible != visible else { return }
        isVisible = visible
        refreshTask?.cancel()
        refreshTask = nil
        if visible {
            configure(configuration)
            reload()
            refreshTask = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    guard !Task.isCancelled else { return }
                    self?.refreshSource()
                }
            }
        }
    }

    private func refreshSource() {
        configure(configuration)
        watch()
        reload()
    }

    func shutdown() {
        isVisible = false
        generation += 1
        pendingScan?.cancel()
        pendingScan = nil
        refreshTask?.cancel()
        refreshTask = nil
        watcher = nil
    }

    deinit {
        pendingScan?.cancel()
        refreshTask?.cancel()
    }

    func reload() {
        guard monitoring, isVisible else {
            needsRescan = true
            return
        }
        guard !scanning else {
            needsRescan = true
            return
        }
        scanning = true
        needsRescan = false
        let target = folder
        let currentGeneration = generation
        let allImages = configuration.includeAllImages
        let order = configuration.sortOrder
        let limit = configuration.maximumShots
        Task {
            let result = await Task.detached(priority: .utility) {
                Result {
                    try ScreenshotScanner.scan(
                        folder: target, allImages: allImages, order: order, limit: limit)
                }
            }.value
            scanning = false
            if currentGeneration == generation {
                switch result {
                case .success(let found):
                    if found != shots { shots = found }
                    error = nil
                case .failure(let problem):
                    shots = []
                    error = "Couldn’t read \(target.lastPathComponent): \(problem.localizedDescription)"
                }
                loading = false
            }
            if needsRescan && isVisible { reload() }
        }
    }
    private func accepts(_ shot: Shot) -> Bool {
        guard shots.contains(shot), ScreenshotFile.isCurrent(shot) else {
            error = ScreenshotFileError.changed.localizedDescription
            return false
        }
        return true
    }

    func perform(_ shot: Shot, action: ShotAction) {
        guard !actionInFlight, accepts(shot) else { return }
        actionInFlight = true
        let sourceGeneration = generation
        Task {
            defer { actionInFlight = false }
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    try autoreleasepool { () throws -> Data? in
                        let data = try ScreenshotFile.read(shot)
                        _ = try ScreenshotFile.imageSource(data)
                        return action == .copyImage ? try ScreenshotFile.clipboardPNG(data) : nil
                    }
                }
            }.value
            guard sourceGeneration == generation, accepts(shot) else { return }
            switch result {
            case .failure(let problem): error = problem.localizedDescription
            case .success(let png):
                switch action {
                case .open:
                    if !NSWorkspace.shared.open(shot.url) { error = "This screenshot could not be opened." }
                case .reveal: NSWorkspace.shared.activateFileViewerSelecting([shot.url])
                case .copyImage:
                    guard let png else { return }
                    NSPasteboard.general.clearContents()
                    if NSPasteboard.general.setData(png, forType: .png) {
                        confirmCopy(shot)
                    } else {
                        error = "This image could not be copied."
                    }
                case .copyFile:
                    NSPasteboard.general.clearContents()
                    if NSPasteboard.general.writeObjects([shot.url as NSURL]) {
                        confirmCopy(shot)
                    } else {
                        error = "This file could not be copied."
                    }
                }
            }
        }
    }

    private func confirmCopy(_ shot: Shot) {
        copiedID = shot.url
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1400))
            if self?.copiedID == shot.url { self?.copiedID = nil }
        }
    }

    func dragProvider(_ shot: Shot) -> NSItemProvider {
        guard accepts(shot) else { return NSItemProvider() }
        return NSItemProvider(contentsOf: shot.url) ?? NSItemProvider()
    }

    func trash(_ shot: Shot) {
        guard accepts(shot) else { return }
        NSWorkspace.shared.recycle([shot.url]) { [weak self] _, problem in
            Task { @MainActor [weak self] in
                if let problem {
                    self?.error =
                        "Couldn’t move \(shot.url.lastPathComponent) to Trash: \(problem.localizedDescription)"
                } else {
                    self?.reload()
                }
            }
        }
    }
    func loadPreview(_ values: [Shot]) {
        shots = values
        loading = false
    }
}
