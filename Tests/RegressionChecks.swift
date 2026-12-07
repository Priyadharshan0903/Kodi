import AppKit
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
enum RegressionChecks {
    static func run() async throws -> Int {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            precondition(condition(), "FAIL: \(message)")
            count += 1
        }
        func rejects(_ message: String, _ operation: () throws -> Void) {
            do {
                try operation()
                preconditionFailure("FAIL: \(message)")
            } catch { count += 1 }
        }
        func waitFor(_ predicate: () -> Bool) async throws {
            for _ in 0..<200 {
                if predicate() { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            preconditionFailure("Timed out waiting for a background scan")
        }

        let normalLaunch = try PreviewRenderer.requestedDirectory(in: ["Kodi"])
        let previewLaunch = try PreviewRenderer.requestedDirectory(in: [
            "Kodi", "--preview", "/example/previews",
        ])
        check(normalLaunch == nil, "Normal launches do not select the fixture renderer")
        check(previewLaunch == "/example/previews", "Preview arguments select an isolated output directory")
        rejects("A missing preview path must not launch the real app") {
            _ = try PreviewRenderer.requestedDirectory(in: ["Kodi", "--preview"])
        }
        rejects("A flag cannot be mistaken for a preview path") {
            _ = try PreviewRenderer.requestedDirectory(in: ["Kodi", "--preview", "--other"])
        }

        let storage = MemoryPreferencesStorage()
        storage.set(true, forKey: "kodi.topClothesline.v1")
        storage.set(
            Data(
                #"{"customFolder":"/example/screenshots","frame":"future-frame","imageHeight":"invalid","hideDelay":1.4}"#
                    .utf8), forKey: Preferences.key)
        let preferences = Preferences(defaults: storage)
        check(
            preferences.configuration.customFolder == "/example/screenshots",
            "Partial preferences preserve the folder")
        check(
            preferences.configuration.frame == .rim && preferences.configuration.imageHeight == 104,
            "Invalid fields recover independently")
        check(preferences.configuration.hideDelay == 1.4, "Valid fields survive an unknown enum value")
        preferences.configuration.imageHeight = .infinity
        preferences.configuration.maximumShots = 9000
        check(
            preferences.configuration.imageHeight == 104 && preferences.configuration.maximumShots == 500,
            "Runtime writes are sanitized")
        let restored = Preferences(defaults: storage)
        check(restored.configuration == preferences.configuration, "Sanitized preferences persist and reload")
        for (stored, expected) in [(4.0, 10.0), (7.0, 7.0)] {
            let upgrade = MemoryPreferencesStorage()
            upgrade.set(true, forKey: "kodi.topClothesline.v1")
            upgrade.set(Data(#"{"cornerRadius":\#(stored)}"#.utf8), forKey: Preferences.key)
            check(
                Preferences(defaults: upgrade).configuration.cornerRadius == expected,
                "Only the old default corner radius is upgraded (\(stored))")
            upgrade.set(Data(#"{"cornerRadius":4}"#.utf8), forKey: Preferences.key)
            check(
                Preferences(defaults: upgrade).configuration.cornerRadius == 4,
                "A later explicit 4 pt choice is respected once the upgrade has run")
        }
        var layout = Configuration()
        let borderless = try JSONDecoder().decode(Configuration.self, from: Data(#"{"frame":"Borderless"}"#.utf8))
        check(borderless.frame == .borderless && borderless.frameInset == 0, "Saved borderless style survives upgrade")
        check(layout.wireSag(for: 1440) == 28.8 && layout.wireSag(for: 3200) == 30, "Curve scales up to its cap")
        for frame in FrameStyle.allCases {
            layout.frame = frame
            for ratio in [0.001, 0.4, 1.0, 1.48, 2.4, 8.0] {
                let fit = layout.imageSize(aspectRatio: ratio)
                check(abs(fit.width / fit.height - ratio) < 1e-9, "Card keeps the image aspect ratio (\(ratio))")
                check(layout.slotWidth == 150 && fit.width + 2 * layout.frameInset <= layout.slotWidth
                      && fit.height <= layout.imageHeight, "Framed image fits the same peg slot (\(frame))")
            }
        }
        check(Configuration().clickAction == .open, "Clicking still opens a screenshot by default")
        let copying = try JSONDecoder().decode(
            Configuration.self, from: Data(#"{"clickAction":"Copy image"}"#.utf8))
        check(copying.clickAction == .copyImage, "Click action persists")
        let unknownClick = try JSONDecoder().decode(
            Configuration.self, from: Data(#"{"clickAction":"Teleport","hideDelay":2}"#.utf8))
        check(
            unknownClick.clickAction == .open && unknownClick.hideDelay == 2,
            "An unknown click action recovers to Open without losing other settings")
        check(
            ClickAction.allCases.map(\.shotAction) == [.open, .copyImage, .copyFile],
            "Click actions map to store actions")

        // Saved keys are frozen: renaming a case would reset that setting for everyone who saved it.
        check(FrameStyle.allCases.map(\.rawValue) == ["rim", "borderless", "outline", "photo"], "Frame keys")
        check(
            AttachmentStyle.allCases.map(\.rawValue) == ["tab", "wood", "binder", "none"], "Attachment keys")
        check(ShelfSurface.allCases.map(\.rawValue) == ["charcoal", "light", "clear"], "Surface keys")
        check(RailStyle.allCases.map(\.rawValue) == ["straight", "curved", "none"], "Line keys")
        check(SortOrder.allCases.map(\.rawValue) == ["newest", "oldest"], "Sort keys")
        check(ClickAction.allCases.map(\.rawValue) == ["open", "copyImage", "copyFile"], "Click action keys")
        check(AppearancePreset.allCases.map(\.rawValue) == ["minimal", "gallery", "classic"], "Preset keys")
        func legacyTitlesLoad<T: SettingChoice>(_ type: T.Type) -> Bool {
            Set(T.legacyTitles.values) == Set(T.allCases)
                && T.legacyTitles.allSatisfy { title, value in T(stored: title) == value }
                && T.allCases.allSatisfy { T(stored: $0.rawValue) == $0 }
        }
        check(
            legacyTitlesLoad(FrameStyle.self) && legacyTitlesLoad(AttachmentStyle.self)
                && legacyTitlesLoad(ShelfSurface.self) && legacyTitlesLoad(RailStyle.self)
                && legacyTitlesLoad(SortOrder.self) && legacyTitlesLoad(ClickAction.self)
                && legacyTitlesLoad(AppearancePreset.self),
            "Every choice loads from its key and from the title earlier versions saved")
        let legacyJSON =
            #"{"frame":"Fine border","attachment":"Binder clip","surface":"Charcoal","#
            + #""rail":"Straight","sortOrder":"Oldest first","clickAction":"Copy file","imageHeight":150}"#
        let legacy = try JSONDecoder().decode(Configuration.self, from: Data(legacyJSON.utf8))
        check(
            legacy.frame == .outline && legacy.attachment == .binder && legacy.surface == .charcoal
                && legacy.rail == .straight && legacy.sortOrder == .oldest && legacy.clickAction == .copyFile
                && legacy.imageHeight == 150,
            "Preferences saved with titles by earlier versions load unchanged")
        let migrating = MemoryPreferencesStorage()
        migrating.set(Data(legacyJSON.utf8), forKey: Preferences.key)
        migrating.set(true, forKey: "kodi.topClothesline.v1")
        let migrated = Preferences(defaults: migrating).configuration
        let resaved = String(decoding: migrating.data(forKey: Preferences.key) ?? Data(), as: UTF8.self)
        check(
            migrated.frame == .outline && migrated.clickAction == .copyFile
                && resaved.contains(#""frame":"outline""#) && resaved.contains(#""clickAction":"copyFile""#)
                && !resaved.contains("Fine border"),
            "Launching re-saves preferences with stable keys instead of titles")
        check(
            FrameStyle.rim.title == "Translucent rim" && ClickAction.copyImage.title == "Copy image",
            "Titles are separate from keys")
        let placeholder = Configuration().imageSize(aspectRatio: nil)
        check(
            placeholder.width == 143 && placeholder.height == 104, "Loading placeholder fits the default rim"
        )
        let empty = try JSONDecoder().decode(Configuration.self, from: Data("{}".utf8))
        check(empty == Configuration(), "New configuration fields can be absent from older preferences")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "kodi-regression-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let imageURL = folder.appendingPathComponent("Screenshot valid.png")
        let context = CGContext(
            data: nil, width: 100, height: 80, bitsPerComponent: 8, bytesPerRow: 400,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.4, green: 0.6, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 80))
        let image = context.makeImage()!
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        precondition(CGImageDestinationFinalize(destination))
        let png = output as Data
        try png.write(to: imageURL)
        let original = try ScreenshotScanner.scan(folder: folder, allImages: true, order: .newest, limit: 10)[
            0]
        let snapshot = try ScreenshotFile.read(original)
        check(snapshot == png, "Descriptor-based image reads preserve bytes")
        let copied = try ScreenshotFile.clipboardPNG(snapshot)
        check(copied == png, "PNG clipboard copy avoids full-resolution TIFF expansion")

        let jpeg = NSMutableData()
        let jpegDestination = CGImageDestinationCreateWithData(
            jpeg, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(jpegDestination, image, [kCGImagePropertyOrientation: 6] as CFDictionary)
        precondition(CGImageDestinationFinalize(jpegDestination))
        let converted = try ScreenshotFile.clipboardPNG(jpeg as Data)
        let convertedSource = try ScreenshotFile.imageSource(converted)
        let convertedImage = CGImageSourceCreateImageAtIndex(convertedSource, 0, nil)!
        check(
            convertedImage.width == 80 && convertedImage.height == 100,
            "JPEG clipboard conversion respects orientation")
        rejects("Non-images must not reach file actions") {
            _ = try ScreenshotFile.imageSource(Data("#!/bin/sh\necho unsafe".utf8))
        }

        let link = folder.appendingPathComponent("Screenshot link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: imageURL)
        let linked = Shot(url: link, date: Date(), modified: Date(), fileSize: png.count)
        rejects("Symlinks cannot be decoded") { _ = try ScreenshotFile.read(linked) }
        let names = try ScreenshotScanner.scan(folder: folder, allImages: true, order: .newest, limit: 10).map
        { $0.url.lastPathComponent }
        check(!names.contains(link.lastPathComponent), "Discovery skips image symlinks")

        let fifo = folder.appendingPathComponent("Screenshot pipe.png")
        precondition(mkfifo(fifo.path, S_IRUSR | S_IWUSR) == 0)
        rejects("Named pipes cannot block decoding") {
            _ = try ScreenshotFile.read(Shot(url: fifo, date: Date(), modified: Date(), fileSize: 0))
        }
        let oversized = folder.appendingPathComponent("Screenshot oversized.png")
        precondition(FileManager.default.createFile(atPath: oversized.path, contents: nil))
        let handle = try FileHandle(forWritingTo: oversized)
        try handle.truncate(atOffset: UInt64(ScreenshotFile.maximumBytes + 1))
        try handle.close()
        rejects("Sparse oversized files are rejected before allocation") {
            _ = try ScreenshotFile.read(
                Shot(
                    url: oversized, date: Date(), modified: Date(), fileSize: ScreenshotFile.maximumBytes + 1)
            )
        }
        let bounded = try ScreenshotScanner.scan(folder: folder, allImages: true, order: .newest, limit: 10)
        check(
            !bounded.contains { $0.url.lastPathComponent == oversized.lastPathComponent },
            "Discovery skips oversized files")

        let markedFalse = folder.appendingPathComponent("not-a-capture.png")
        try png.write(to: markedFalse)
        let flag = try PropertyListSerialization.data(fromPropertyList: false, format: .binary, options: 0)
        let result = flag.withUnsafeBytes {
            setxattr(
                markedFalse.path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, $0.count, 0, 0)
        }
        precondition(result == 0)
        check(!ScreenshotScanner.isScreenshot(markedFalse), "False capture metadata is not accepted as true")

        // Replace the inode with identical bytes and the old modification time.
        let replacement = folder.appendingPathComponent("replacement.tmp")
        try png.write(to: replacement)
        try FileManager.default.setAttributes(
            [.modificationDate: original.modified], ofItemAtPath: replacement.path)
        try FileManager.default.removeItem(at: imageURL)
        try FileManager.default.moveItem(at: replacement, to: imageURL)
        check(
            !ScreenshotFile.isCurrent(original),
            "Identity checks catch replacements with the same size and modification time")
        rejects("An old tile cannot read a replacement file") { _ = try ScreenshotFile.read(original) }
        let actionsStore = ScreenshotStore(configuration: Configuration(), monitoring: false)
        actionsStore.loadPreview([original])
        let provider = actionsStore.dragProvider(original)
        check(
            actionsStore.error != nil && provider.registeredTypeIdentifiers.isEmpty,
            "Stale tiles cannot hand off a replacement file")

        let secondFolder = folder.appendingPathComponent("second", isDirectory: true)
        try FileManager.default.createDirectory(at: secondFolder, withIntermediateDirectories: true)
        try png.write(to: secondFolder.appendingPathComponent("Screenshot second.png"))
        var configuration = Configuration()
        configuration.customFolder = folder.path
        let store = ScreenshotStore(configuration: configuration)
        try await Task.sleep(for: .milliseconds(30))
        check(store.loading && store.shots.isEmpty, "Hidden stores do not scan on initialization")
        store.setVisible(true)
        configuration.customFolder = secondFolder.path
        store.configure(configuration)
        try await waitFor {
            !store.loading && store.shots.first?.url.lastPathComponent == "Screenshot second.png"
        }
        check(store.shots.count == 1, "A source change during a scan discards the obsolete result")
        store.setVisible(false)
        try png.write(to: secondFolder.appendingPathComponent("Screenshot third.png"))
        try await Task.sleep(for: .milliseconds(500))
        check(store.shots.count == 1, "Directory events defer scans while hidden")
        store.setVisible(true)
        try await waitFor { store.shots.count == 2 }
        check(store.shots.count == 2, "Revealing the line refreshes deferred changes")
        store.shutdown()
        try png.write(to: secondFolder.appendingPathComponent("Screenshot fourth.png"))
        try await Task.sleep(for: .milliseconds(500))
        check(store.shots.count == 2, "Shutdown stops directory monitoring and refresh tasks")
        return count
    }
}
