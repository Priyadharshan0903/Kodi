import AppKit
import ImageIO
import Darwin

struct Shot: Identifiable, Equatable, Sendable {
    let url: URL
    let date: Date
    let modified: Date
    let fileSize: Int
    var id: URL { url }
    var revision: String { "\(url.path)|\(modified.timeIntervalSince1970)|\(fileSize)" }
}

enum ScreenshotScanner {
    static let extensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "webp"]
    static func systemFolder() -> URL {
        if let path = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !path.isEmpty {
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
        return getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }
    static func scan(folder: URL, allImages: Bool, order: SortOrder, limit: Int) throws -> [Shot] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .creationDateKey, .contentModificationDateKey, .fileSizeKey]
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        return files.compactMap { url -> Shot? in
            guard extensions.contains(url.pathExtension.lowercased()), allImages || isScreenshot(url),
                  let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            let modified = values.contentModificationDate ?? .distantPast
            return Shot(url: url, date: values.creationDate ?? modified, modified: modified, fileSize: values.fileSize ?? 0)
        }.sorted {
            if $0.date == $1.date { return $0.url.path < $1.url.path }
            return order == .newest ? $0.date > $1.date : $0.date < $1.date
        }.prefix(max(0, limit)).map { $0 }
    }
}

final class DecodedThumbnail: @unchecked Sendable {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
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
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "local.kodi.thumbnails"
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = 2
        return queue
    }()
    init() { cache.totalCostLimit = 48 * 1024 * 1024; cache.countLimit = 100 }
    func load(_ shot: Shot, pixels: Int) async -> DecodedThumbnail? {
        let key = "\(shot.revision)|\(pixels)"
        if let cached = cache.object(forKey: key as NSString) { return cached }
        let cancellation = DecodeCancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.addOperation { [self] in
                    guard !cancellation.cancelled else { continuation.resume(returning: nil); return }
                    if let cached = cache.object(forKey: key as NSString) { continuation.resume(returning: cached); return }
                    let result: DecodedThumbnail? = autoreleasepool {
                        guard let source = CGImageSourceCreateWithURL(shot.url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
                        let options: [CFString: Any] = [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceThumbnailMaxPixelSize: pixels,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceShouldCacheImmediately: true
                        ]
                        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
                        let decoded = DecodedThumbnail(cgImage)
                        cache.setObject(decoded, forKey: key as NSString, cost: cgImage.bytesPerRow * cgImage.height)
                        return decoded
                    }
                    continuation.resume(returning: result)
                }
            }
        } onCancel: { cancellation.cancel() }
    }
    func clear() { cache.removeAllObjects() }
}

final class FolderWatcher {
    private var source: DispatchSourceFileSystemObject?
    init?(url: URL, changed: @escaping @Sendable () -> Void) {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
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
    @Published private(set) var folder: URL
    private var configuration: Configuration
    private var watcher: FolderWatcher?
    private var timer: Timer?
    private var pendingScan: Task<Void, Never>?
    private var generation = 0
    private var scanning = false
    private var needsRescan = false
    private var suspended = false
    private var monitoring = true

    init(configuration: Configuration, monitoring: Bool = true) {
        self.configuration = configuration
        self.monitoring = monitoring
        folder = ScreenshotScanner.folder(for: configuration)
        if monitoring { watch(); reload() }
    }
    func configure(_ value: Configuration) {
        let newFolder = ScreenshotScanner.folder(for: value)
        let sourceChanged = newFolder != folder
        let filterChanged = value.includeAllImages != configuration.includeAllImages || value.maximumShots != configuration.maximumShots || value.sortOrder != configuration.sortOrder
        configuration = value
        if sourceChanged || filterChanged { generation += 1 }
        if sourceChanged {
            folder = newFolder; shots = []; loading = true
            ThumbnailService.shared.clear()
            watch()
        }
        if sourceChanged || filterChanged { reload() }
    }
    private func watch() {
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
        suspended = !visible
        timer?.invalidate(); timer = nil
        if visible && monitoring {
            configure(configuration)
            reload()
            // A slow safety scan catches in-place edits and unavailable/moved folders.
            timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.configure(self.configuration)
                    self.watch()
                    self.reload()
                }
            }
        }
    }
    func reload() {
        guard monitoring, !suspended else { needsRescan = true; return }
        guard !scanning else { needsRescan = true; return }
        scanning = true; needsRescan = false
        let target = folder, currentGeneration = generation
        let allImages = configuration.includeAllImages, order = configuration.sortOrder, limit = configuration.maximumShots
        Task {
            let result = await Task.detached(priority: .utility) {
                Result { try ScreenshotScanner.scan(folder: target, allImages: allImages, order: order, limit: limit) }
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
            if needsRescan && !suspended { reload() }
        }
    }
    func trash(_ shot: Shot) {
        NSWorkspace.shared.recycle([shot.url]) { [weak self] _, problem in
            Task { @MainActor [weak self] in
                if let problem { self?.error = "Couldn’t move \(shot.url.lastPathComponent) to Trash: \(problem.localizedDescription)" }
                else { self?.reload() }
            }
        }
    }
    func loadPreview(_ values: [Shot]) { shots = values; loading = false }
}
