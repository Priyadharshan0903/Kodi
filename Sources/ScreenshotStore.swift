import AppKit
import Darwin
import ImageIO
import SwiftUI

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
    static func scan(
        folder: URL, allImages: Bool, order: SortOrder, limit: Int, pinned: Set<String> = []
    ) throws -> [Shot] {
        guard limit > 0 || !pinned.isEmpty else { return [] }
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .creationDateKey, .contentModificationDateKey, .fileSizeKey,
        ]
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        let sorted = files.compactMap { url -> Shot? in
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
        }
        return ShotArrangement.arrange(sorted, pinned: pinned, limit: limit)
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
    @Published private(set) var shots: [Shot] = [] { didSet { refreshVisibleShots() } }
    /// The screenshots on the line, filtered by the search query when one is entered. Views and
    /// keyboard actions read this many times per update, so it is kept current when the line, the
    /// query, or recognized text changes instead of being filtered again on every read.
    @Published private(set) var visibleShots: [Shot] = []
    @Published private(set) var loading = true
    @Published var error: String?
    /// Set briefly after a successful copy so the tile can show a confirmation.
    @Published private(set) var copiedID: URL?
    @Published private(set) var folder: URL
    /// Paths of pinned screenshots. Pinned shots hang first and are never pushed off by the limit.
    @Published private(set) var pinned: Set<String>
    @Published private(set) var selection: Set<URL> = []
    @Published private(set) var hoveredID: URL?
    @Published private(set) var canUndo = false
    /// A short confirmation after moving screenshots to the Trash, with an Undo button.
    @Published private(set) var undoNotice: String?
    @Published private(set) var searchActive = false
    /// Incremented to ask the search field to take focus.
    @Published private(set) var searchRequest = 0
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            queryWords = ShotSearch.words(query)
            refreshVisibleShots()
        }
    }
    /// The folded words of `query`, split once per edit rather than once per screenshot.
    private var queryWords: [String] = []
    /// Folded recognized text, keyed by screenshot revision.
    @Published private(set) var recognizedText: [String: String] = [:] {
        // New text can only change which screenshots match while a query is entered.
        didSet { if isFiltering { refreshVisibleShots() } }
    }
    @Published private(set) var pendingTextCount = 0
    private var configuration: Configuration
    private var watcher: FolderWatcher?
    private var refreshTask: Task<Void, Never>?
    private var pendingScan: Task<Void, Never>?
    private var indexTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var generation = 0
    /// Screenshots put back from the Trash, so the scan that finds them hangs them up again.
    private var returning: Set<URL> = []
    /// Set when a setting changes what the folder shows, so the next scan doesn't treat the
    /// screenshots it reveals as new arrivals.
    private var suppressArrivals = false
    /// Plays a line sound. The app connects this to the system; tests record what was asked for.
    var playSound: (LineSound) -> Void = { _ in }
    private var actionInFlight = false
    private var scanning = false
    private var needsRescan = false
    private var isVisible = false
    private var monitoring = true
    private var selectionAnchor: URL?
    /// The screenshots the last Shift-click added, which the next Shift-click replaces.
    private var shiftRange: Set<URL> = []
    private var undoStack: [[TrashedShot]] = []
    private let pinStorage: (any PreferencesStorage)?
    /// Reads a screenshot's text off the main thread. Nil disables text search indexing.
    private let recognizeText: (@Sendable (Shot) -> String?)?
    /// Text is read only after the first search, then kept current for the rest of the session.
    private var textIndexingEnabled = false
    static let undoLimit = 20

    /// `textRecognizer` defaults to on-device recognition for a monitoring store, and to none for
    /// previews and tests, which can pass their own to exercise indexing without Vision.
    init(
        configuration: Configuration, monitoring: Bool = true, pinStorage: (any PreferencesStorage)? = nil,
        textRecognizer: (@Sendable (Shot) -> String?)? = nil
    ) {
        self.configuration = configuration
        self.monitoring = monitoring
        recognizeText = textRecognizer ?? (monitoring ? { @Sendable in TextRecognizer.text(in: $0) } : nil)
        if let pinStorage {
            self.pinStorage = pinStorage
        } else if monitoring {
            self.pinStorage = UserDefaults.standard
        } else {
            self.pinStorage = nil
        }
        pinned = PinStorage.load(from: self.pinStorage)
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
        if sourceChanged || filterChanged {
            generation += 1
            suppressArrivals = true
        }
        if sourceChanged {
            folder = newFolder
            returning = []
            shots = []
            loading = true
            clearSelection()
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
        indexTask?.cancel()
        indexTask = nil
        noticeTask?.cancel()
        noticeTask = nil
        watcher = nil
    }

    deinit {
        pendingScan?.cancel()
        refreshTask?.cancel()
        indexTask?.cancel()
        noticeTask?.cancel()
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
        let pins = pinned
        Task {
            let result = await Task.detached(priority: .utility) {
                Result {
                    try ScreenshotScanner.scan(
                        folder: target, allImages: allImages, order: order, limit: limit, pinned: pins)
                }
            }.value
            scanning = false
            if currentGeneration == generation {
                switch result {
                case .success(let found):
                    if found != shots {
                        let arriving =
                            loading || suppressArrivals
                            ? [] : Self.arrivals(old: shots, new: found, returning: returning, now: Date())
                        returning.subtract(found.map(\.url))
                        // New screenshots hang up with a swing; everything else changes in place.
                        withAnimation(arriving.isEmpty ? nil : lineMotion(.lineArrival)) { shots = found }
                        if !arriving.isEmpty { sound(.arrive) }
                    }
                    suppressArrivals = false
                    error = nil
                    forgetMissingPins(in: target)
                case .failure(let problem):
                    shots = []
                    error = "Couldn’t read \(target.lastPathComponent): \(problem.localizedDescription)"
                }
                loading = false
                tidyAfterScan()
            }
            if needsRescan && isVisible { reload() }
        }
    }

    /// Drop selection, hover, and text for screenshots that are gone.
    private func tidyAfterScan() {
        let live = Set(shots.map(\.url))
        if !selection.isSubset(of: live) { selection = selection.intersection(live) }
        if let anchor = selectionAnchor, !live.contains(anchor) { selectionAnchor = nil }
        shiftRange.formIntersection(live)
        if let hoveredID, !live.contains(hoveredID) { self.hoveredID = nil }
        let revisions = Set(shots.map(\.revision))
        if recognizedText.keys.contains(where: { !revisions.contains($0) }) {
            recognizedText = recognizedText.filter { revisions.contains($0.key) }
        }
        indexText()
    }

    /// Pins for files that no longer exist in the scanned folder are forgotten. Pins in other folders
    /// are kept for when that folder is chosen again, and are not checked, because touching a folder
    /// the person has moved away from could raise a macOS privacy prompt for it.
    func forgetMissingPins(in scannedFolder: URL) {
        let missing = PinStorage.pins(pinned, in: scannedFolder).filter {
            !FileManager.default.fileExists(atPath: $0)
        }
        guard !missing.isEmpty else { return }
        pinned.subtract(missing)
        PinStorage.save(pinned, to: pinStorage)
    }

    private func accepts(_ shot: Shot) -> Bool { !verified([shot]).isEmpty }

    /// The targets that are still on the line and unchanged on disk since the scan. Every file action
    /// that hands paths to macOS (open, copy, drag, share, Quick Look, Trash) goes through this, so a
    /// file replaced by a symlink or by different content is never passed on. Skipped targets trigger
    /// a rescan and, when `reportingSkipped`, an error on the line.
    func verified(_ targets: [Shot], reportingSkipped: Bool = true) -> [Shot] {
        let onLine = Dictionary(shots.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        let accepted = targets.filter { onLine[$0.url] == $0 && ScreenshotFile.isCurrent($0) }
        let skipped = targets.count - accepted.count
        guard skipped > 0 else { return accepted }
        if reportingSkipped {
            error =
                accepted.isEmpty
                ? ScreenshotFileError.changed.localizedDescription
                : "\(skipped) of \(targets.count) screenshots changed or moved and were skipped. Refresh the line and try again."
        }
        reload()
        return accepted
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

    /// A plain click runs the click action. Command-click toggles a screenshot in the selection,
    /// Shift-click extends the selection, and a plain click while a selection exists clears it.
    func click(_ shot: Shot, action: ShotAction, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) || modifiers.contains(.shift) {
            select(shot, extend: modifiers.contains(.shift))
        } else if !selection.isEmpty {
            clearSelection()
        } else {
            perform(shot, action: action)
        }
    }

    /// Copies one screenshot as an image, or several as files.
    func copy(_ targets: [Shot]) {
        if targets.count == 1, let shot = targets.first {
            perform(shot, action: .copyImage)
            return
        }
        let accepted = verified(targets)
        guard !accepted.isEmpty else { return }
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.writeObjects(accepted.map { $0.url as NSURL }) {
            if let first = accepted.first { confirmCopy(first) }
        } else {
            error = "These files could not be copied."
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

    // MARK: Pins

    func isPinned(_ shot: Shot) -> Bool { pinned.contains(shot.url.path) }

    func setPinned(_ targets: [Shot], _ value: Bool) {
        let paths = targets.map(\.url.path)
        guard !paths.isEmpty else { return }
        if value { pinned.formUnion(paths) } else { pinned.subtract(paths) }
        PinStorage.save(pinned, to: pinStorage)
        // Rearrange at once; the next scan applies the limit again.
        let pins = pinned
        let pinnedShots = shots.filter { pins.contains($0.url.path) }
        let others = shots.filter { !pins.contains($0.url.path) }
        shots = pinnedShots + others
        reload()
    }

    /// Pins in the current folder: the ones the person can see on the line and in Settings.
    var folderPins: Set<String> { PinStorage.pins(pinned, in: folder) }

    /// Unpins every screenshot in the current folder. Pins in other folders are left alone.
    func unpinAllInFolder() {
        let here = folderPins
        guard !here.isEmpty else { return }
        pinned.subtract(here)
        PinStorage.save(pinned, to: pinStorage)
        reload()
    }

    // MARK: Selection and hover

    var selectedShots: [Shot] { visibleShots.filter { selection.contains($0.url) } }

    /// The screenshots an action on `shot` applies to: the whole selection when `shot` is part of it.
    func targets(for shot: Shot) -> [Shot] {
        selection.contains(shot.url) ? selectedShots : [shot]
    }

    func select(_ shot: Shot, extend: Bool) {
        let order = visibleShots.map(\.url)
        if extend, let anchor = selectionAnchor, let start = order.firstIndex(of: anchor),
            let end = order.firstIndex(of: shot.url)
        {
            // As in Finder: the anchor stays put, and this range replaces the last Shift-click's.
            let range = Set(order[min(start, end)...max(start, end)])
            selection = selection.subtracting(shiftRange).union(range)
            shiftRange = range
        } else {
            if selection.contains(shot.url) { selection.remove(shot.url) } else { selection.insert(shot.url) }
            selectionAnchor = shot.url
            shiftRange = []
        }
    }

    func selectAll() {
        selection = Set(visibleShots.map(\.url))
        selectionAnchor = visibleShots.first?.url
        shiftRange = []
    }

    func clearSelection() {
        if !selection.isEmpty { selection = [] }
        selectionAnchor = nil
        shiftRange = []
    }

    func hover(_ shot: Shot, inside: Bool) {
        if inside {
            if hoveredID != shot.url { hoveredID = shot.url }
        } else if hoveredID == shot.url {
            hoveredID = nil
        }
    }

    var hoveredShot: Shot? { hoveredID.flatMap { id in visibleShots.first { $0.url == id } } }

    /// What keyboard actions apply to: the selection, or else the screenshot under the pointer.
    var keyboardTargets: [Shot] {
        if !selection.isEmpty { return selectedShots }
        return hoveredShot.map { [$0] } ?? []
    }

    /// Whether a line key has something to act on now. Keys that do not apply are left to the system.
    func canPerform(_ key: LineKey) -> Bool {
        switch key {
        case .quickLook, .trash, .copy: return !keyboardTargets.isEmpty
        case .undo: return canUndo
        case .selectAll: return !visibleShots.isEmpty
        case .escape: return !selection.isEmpty || searchActive
        }
    }

    // MARK: Trash and undo

    func trash(_ shot: Shot) { trash([shot]) }

    func trash(_ targets: [Shot]) {
        let accepted = verified(targets)
        guard !accepted.isEmpty else { return }
        let urls = accepted.map(\.url)
        let pinnedPaths = pinned.intersection(urls.map(\.path))
        NSWorkspace.shared.recycle(urls) { [weak self] moved, problem in
            let message = problem?.localizedDescription
            let destinations = Dictionary(
                moved.map { ($0.key.path, $0.value) }, uniquingKeysWith: { first, _ in first })
            Task { @MainActor [weak self] in
                self?.finishTrash(
                    requested: urls, destinations: destinations, pinnedPaths: pinnedPaths, message: message)
            }
        }
    }

    private func finishTrash(
        requested: [URL], destinations: [String: URL], pinnedPaths: Set<String>, message: String?
    ) {
        let batch = requested.compactMap { url -> TrashedShot? in
            guard let trashed = destinations[url.path] else { return nil }
            return TrashedShot(original: url, trashed: trashed, wasPinned: pinnedPaths.contains(url.path))
        }
        if !batch.isEmpty {
            undoStack.append(batch)
            if undoStack.count > Self.undoLimit { undoStack.removeFirst(undoStack.count - Self.undoLimit) }
            canUndo = true
            let paths = Set(batch.map(\.original.path))
            if !pinned.isDisjoint(with: paths) {
                pinned.subtract(paths)
                PinStorage.save(pinned, to: pinStorage)
            }
            selection.subtract(batch.map(\.original))
            let gone = Set(batch.map(\.original))
            withAnimation(lineMotion(.lineDeparture)) { shots.removeAll { gone.contains($0.url) } }
            sound(.trash)
            showNotice(
                batch.count == 1
                    ? "Moved \(batch[0].original.lastPathComponent) to Trash"
                    : "Moved \(batch.count) screenshots to Trash")
        }
        if let message {
            let name = requested.count == 1 ? requested[0].lastPathComponent : "\(requested.count) screenshots"
            error = "Couldn’t move \(name) to Trash: \(message)"
        }
        reload()
    }

    /// Puts the most recent batch of trashed screenshots back where they were.
    func undoTrash() {
        guard let batch = undoStack.popLast() else { return }
        canUndo = !undoStack.isEmpty
        hideNotice()
        Task {
            let restored = await Task.detached(priority: .userInitiated) { () -> [TrashedShot] in
                batch.filter { item in
                    guard !FileManager.default.fileExists(atPath: item.original.path) else { return false }
                    do {
                        try FileManager.default.moveItem(at: item.trashed, to: item.original)
                        return true
                    } catch {
                        return false
                    }
                }
            }.value
            returning.formUnion(restored.map(\.original))
            if !restored.isEmpty { sound(.putBack) }
            let repinned = restored.filter(\.wasPinned).map(\.original.path)
            if !repinned.isEmpty {
                pinned.formUnion(repinned)
                PinStorage.save(pinned, to: pinStorage)
            }
            if restored.count < batch.count {
                let missing = batch.filter { !restored.contains($0) }.map(\.original.lastPathComponent)
                error =
                    "Couldn’t put back \(missing.joined(separator: ", ")). It may have been removed from the Trash, or a file with that name already exists."
            }
            reload()
        }
    }

    // MARK: Motion

    /// How long after it was created a screenshot still counts as new when a scan finds it.
    nonisolated static let arrivalWindow: TimeInterval = 30

    /// Screenshots in `new` that just arrived: not on the line before, and either created moments
    /// ago or put back from the Trash. Older ones revealed by a scan simply take their place.
    nonisolated static func arrivals(old: [Shot], new: [Shot], returning: Set<URL>, now: Date) -> Set<URL> {
        let known = Set(old.map(\.url))
        let recent = now.addingTimeInterval(-arrivalWindow)
        return Set(
            new.lazy.filter { !known.contains($0.url) && (returning.contains($0.url) || $0.date > recent) }
                .map(\.url))
    }

    /// One sound per change, however many screenshots it covers, when Settings allows sounds.
    private func sound(_ sound: LineSound) {
        if configuration.playSounds { playSound(sound) }
    }

    /// The line's motion, or nil when animation is turned off in Settings or by Reduce Motion.
    private func lineMotion(_ animation: Animation) -> Animation? {
        configuration.animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? animation : nil
    }

    private func showNotice(_ text: String) {
        undoNotice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.undoNotice = nil
        }
    }

    private func hideNotice() {
        noticeTask?.cancel()
        noticeTask = nil
        undoNotice = nil
    }

    // MARK: Search

    var isFiltering: Bool { !queryWords.isEmpty }

    private func refreshVisibleShots() {
        let words = queryWords
        let filtered =
            words.isEmpty ? shots : shots.filter { ShotSearch.matches(words, in: searchableText(for: $0)) }
        // Publishing an identical list would still redraw every tile on the line.
        if filtered != visibleShots { visibleShots = filtered }
    }

    func searchableText(for shot: Shot) -> String {
        ShotSearch.fold(shot.url.deletingPathExtension().lastPathComponent) + "\n"
            + (recognizedText[shot.revision] ?? "")
    }

    func beginSearch() {
        searchActive = true
        searchRequest += 1
        textIndexingEnabled = true
        indexText()
    }

    func endSearch() {
        guard searchActive || !query.isEmpty else { return }
        searchActive = false
        query = ""
    }

    /// Reads the text in screenshots that have not been read yet, one at a time in the background,
    /// in line order. Scans call this often: a running reader is never restarted, it simply picks
    /// up the current line when it finishes each screenshot, so no screenshot is read twice and at
    /// most one recognition runs at a time.
    private func indexText() {
        guard textIndexingEnabled, let recognizeText else { return }
        updatePendingTextCount()
        guard indexTask == nil, pendingTextCount > 0 else { return }
        indexTask = Task { [weak self] in
            while !Task.isCancelled, let shot = self?.nextUnreadShot() {
                let text = await Task.detached(priority: .utility) { recognizeText(shot) }.value
                guard !Task.isCancelled, let self else { return }
                self.finishReading(shot, text: text)
            }
            if !Task.isCancelled { self?.indexTask = nil }
        }
    }

    private func nextUnreadShot() -> Shot? { shots.first { recognizedText[$0.revision] == nil } }

    private func finishReading(_ shot: Shot, text: String?) {
        // A screenshot that changed or left the line while it was read is not kept; its new revision,
        // if any, is read in turn. A failed read is stored as empty, so it is not retried endlessly.
        if shots.contains(where: { $0.revision == shot.revision }) {
            recognizedText[shot.revision] = ShotSearch.fold(text ?? "")
        }
        updatePendingTextCount()
    }

    private func updatePendingTextCount() {
        let pending = shots.count { recognizedText[$0.revision] == nil }
        if pending != pendingTextCount { pendingTextCount = pending }
    }

    /// Test and preview support: supplies recognized text without running text recognition.
    func loadRecognizedText(_ values: [String: String]) {
        recognizedText = values.mapValues(ShotSearch.fold)
    }

    func loadPreview(_ values: [Shot]) {
        shots = values
        loading = false
    }
}
