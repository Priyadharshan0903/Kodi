import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

#if SELF_CHECK
    @main
    struct CoreChecks {
        @MainActor static func main() async throws {
            var count = 0
            func check(_ condition: @autoclosure () -> Bool, _ message: String) {
                guard condition() else { fatalError("FAIL: \(message)") }
                count += 1
            }
            let fileManager = FileManager.default
            let folder = fileManager.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
                "kodi-check-\(UUID().uuidString)")
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? fileManager.removeItem(at: folder) }

            var configuration = Configuration()
            check(!configuration.reverseHorizontalScrolling, "Follow the Mac scroll direction by default")
            configuration.reverseHorizontalScrolling = true
            let roundTrip = try JSONDecoder().decode(
                Configuration.self, from: JSONEncoder().encode(configuration))
            check(roundTrip == configuration, "Configuration round trip")
            configuration.customFolder = folder.path
            configuration.autoHide = true
            configuration.apply(.classic)
            check(
                configuration.attachment == .wood && configuration.frame == .photo
                    && configuration.rail == .curved, "Original preset preserves original treatments")
            check(
                configuration.customFolder == folder.path && configuration.autoHide && configuration.reverseHorizontalScrolling,
                "Appearance preset keeps library and behavior")
            configuration.apply(.gallery)
            check(configuration.attachment == .none && configuration.showNames, "Gallery preset")
            configuration.apply(.minimal)
            check(
                configuration.frame == .rim && configuration.attachment == .wood
                    && configuration.surface == .clear && configuration.rail == .curved
                    && !configuration.sway, "Minimal preset")
            configuration.imageHeight = .nan
            configuration.shelfWidth = 90000
            configuration.maximumShots = -3
            configuration.sanitize()
            check(
                configuration.imageHeight == 104 && configuration.shelfWidth == 3200
                    && configuration.maximumShots == 10, "Invalid persisted ranges are bounded")

            check(
                Configuration().startFolded && Configuration().revealOnHover && Configuration().autoHide,
                "Default behavior is hover to reveal and leave to hide")
            configuration.screenID = "retained-display"
            configuration.maximumShots = 80
            configuration.sortOrder = .oldest
            configuration.restoreClothesline()
            check(
                configuration.surface == .clear && configuration.rail == .curved
                    && configuration.attachment == .wood, "Migration restores transparent clothesline")
            check(
                configuration.customFolder == folder.path && configuration.screenID == "retained-display"
                    && configuration.maximumShots == 80 && configuration.sortOrder == .oldest,
                "Migration preserves library and selected display")
            check(
                configuration.startFolded && configuration.revealOnHover && configuration.autoHide
                    && configuration.shelfWidth == 0, "Migration replaces drawer reveal behavior")

            for visible in [
                CGRect(x: 0, y: 0, width: 1440, height: 875),
                CGRect(x: -1920, y: -250, width: 1920, height: 1080),
                CGRect(x: 1440, y: 500, width: 800, height: 600),
            ] {
                let screen = CGRect(
                    x: visible.minX, y: visible.minY, width: visible.width, height: visible.height + 28)
                for position in [0.0, 0.5, 1.0] {
                    configuration.verticalPosition = position
                    let line = ClotheslineGeometry.frame(in: visible, configuration: configuration)
                    let withUndo = ClotheslineGeometry.frame(in: visible, configuration: configuration, showingUndo: true)
                    check(withUndo.maxY == line.maxY && withUndo.midX == line.midX
                          && withUndo.height == line.height + ClotheslineGeometry.undoRowHeight,
                          "Undo extends the panel below the controls and keeps the clothesline anchored")
                    check(
                        line.minX == visible.minX && line.width == visible.width,
                        "Full-width clothesline follows selected display")
                    check(
                        line.minY >= visible.minY && line.maxY < visible.maxY,
                        "Line stays below menu bar and within display")
                    check(abs(line.midX - visible.midX) < 0.001, "Line stays horizontally centered")
                }
                let zone = ClotheslineGeometry.menuBarZone(
                    screen: screen, visibleScreen: visible, leftArea: .zero, rightArea: .zero, widthScale: 1)
                check(zone.width == 96 && zone.midX == screen.midX, "Displays without a notch use a centered 96-point trigger")
                check(!zone.contains(CGPoint(x: screen.midX + 49, y: screen.maxY - 8)), "Nearby menu items do not trigger Kodi")
                check(
                    zone.contains(CGPoint(x: screen.midX, y: screen.maxY - 8)),
                    "Middle menu bar triggers reveal")
                check(
                    !zone.contains(CGPoint(x: screen.minX + 10, y: screen.maxY - 8)),
                    "App menus stay outside hover zone")
                check(
                    !zone.contains(CGPoint(x: screen.midX, y: visible.maxY - 30)),
                    "Desktop does not trigger reveal")
                let line = ClotheslineGeometry.frame(in: visible, configuration: configuration)
                check(
                    ClotheslineGeometry.shouldStayOpen(
                        pointer: CGPoint(x: line.midX, y: line.midY), line: line, screen: screen), "Hovering images keeps line visible")
                check(
                    ClotheslineGeometry.shouldStayOpen(
                        pointer: CGPoint(x: line.midX, y: visible.maxY), line: line, screen: screen), "Pointer can cross the gap below menu bar")
                check(
                    !ClotheslineGeometry.shouldStayOpen(
                        pointer: CGPoint(x: line.midX, y: line.minY - 30), line: line, screen: screen), "Leaving line permits retraction")
                check(
                    !ClotheslineGeometry.shouldStayOpen(
                        pointer: CGPoint(x: screen.maxX + 10, y: line.midY), line: line, screen: screen), "Adjacent display does not keep line open")
            }
            let notched = CGRect(x: -1440, y: 100, width: 1440, height: 900)
            let builtIn = CGRect(x: 0, y: 0, width: 1440, height: 900)
            let above = CGRect(x: 0, y: 900, width: 1920, height: 1080)
            let displays = [above, notched, builtIn]
            func target(_ point: CGPoint) -> CGRect? {
                ClotheslineGeometry.displayUnderPointer(point, in: displays) { $0 }
            }
            check(target(CGPoint(x: -720, y: 998)) == notched, "Pointer selects the external display at a negative origin")
            check(target(CGPoint(x: 720, y: 900)) == builtIn, "The shared top edge belongs to the lower display")
            check(target(CGPoint(x: 960, y: 1980)) == above, "The upper display can reveal at its top edge")
            check(target(CGPoint(x: -2000, y: 500)) == nil, "A gap in the display arrangement has no target")
            check(Configuration().screenID == Configuration.pointerDisplay, "New installs reveal on the hovered display")
            let pinned = try JSONDecoder().decode(Configuration.self, from: Data(#"{"screenID":"primary"}"#.utf8))
            check(pinned.screenID == "primary", "Saved primary-display choice remains pinned")
            let left = CGRect(x: -1440, y: 968, width: 637, height: 32)
            let right = CGRect(x: -643, y: 968, width: 643, height: 32)
            for scale in [0.5, 1, 2] {
                let zone = ClotheslineGeometry.menuBarZone(screen: notched, visibleScreen: notched, leftArea: left,
                                                        rightArea: right, widthScale: scale)
                check(zone.midX == -723 && zone.width == 160 * scale && zone.minY == 968,
                      "Trigger scales around the reported notch on an offset display")
            }
            var hover = try JSONDecoder().decode(Configuration.self, from: Data("{}".utf8))
            check(hover.hoverWidthScale == 1 && !hover.revealOnIconHover, "Existing installs get the notch-only default")
            hover.hoverWidthScale = 9
            hover.revealOnIconHover = true
            hover.sanitize()
            let restored = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(hover))
            check(restored.hoverWidthScale == 2 && restored.revealOnIconHover, "Custom hover settings are bounded and persisted")
            configuration.shelfWidth = 600
            let centered = ClotheslineGeometry.frame(
                in: CGRect(x: -1920, y: 0, width: 1920, height: 1080), configuration: configuration)
            check(
                centered.width == 600 && centered.midX == -960,
                "Custom-width line stays centered on negative-origin display")

            func writeImage(_ name: String, red: CGFloat, width: Int = 100) throws -> URL {
                let url = folder.appendingPathComponent(name)
                let context = CGContext(
                    data: nil, width: width, height: 80, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.setFillColor(CGColor(red: red, green: 0.4, blue: 0.2, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: width, height: 80))
                let destination = CGImageDestinationCreateWithURL(
                    url as CFURL, UTType.png.identifier as CFString, 1, nil)!
                CGImageDestinationAddImage(destination, context.makeImage()!, nil)
                guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
                return url
            }
            let first = try writeImage("Screenshot one.png", red: 1)
            let second = try writeImage("Screen Shot two.png", red: 0)
            let renamed = try writeImage("renamed.png", red: 0.5)
            _ = try writeImage("ordinary.png", red: 0.8)
            _ = try writeImage(".hidden.png", red: 0.8)
            try fileManager.createDirectory(
                at: folder.appendingPathComponent("Screenshot directory.png"),
                withIntermediateDirectories: false)
            let flag = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
            let setResult = flag.withUnsafeBytes { buffer in
                setxattr(
                    renamed.path, "com.apple.metadata:kMDItemIsScreenCapture", buffer.baseAddress,
                    buffer.count, 0, 0)
            }
            check(setResult == 0, "Screenshot metadata fixture")
            try fileManager.setAttributes(
                [.creationDate: Date(timeIntervalSinceNow: -300)], ofItemAtPath: first.path)
            try fileManager.setAttributes(
                [.creationDate: Date(timeIntervalSinceNow: -200)], ofItemAtPath: second.path)
            try fileManager.setAttributes(
                [.creationDate: Date(timeIntervalSinceNow: -100)], ofItemAtPath: renamed.path)
            let screenshots = try ScreenshotScanner.scan(
                folder: folder, allImages: false, order: .newest, limit: 60)
            check(
                screenshots.count == 3,
                "Name and metadata detection excludes ordinary images, directories, hidden files")
            // Directory enumeration canonicalizes /var to /private/var on macOS.
            check(
                screenshots.first?.url.lastPathComponent == renamed.lastPathComponent
                    && screenshots.last?.url.lastPathComponent == first.lastPathComponent,
                "Newest-first ordering")
            let oldest = try ScreenshotScanner.scan(
                folder: folder, allImages: false, order: .oldest, limit: 2)
            check(
                oldest.map { $0.url.lastPathComponent } == [
                    first.lastPathComponent, second.lastPathComponent,
                ], "Oldest-first ordering and limit")
            let all = try ScreenshotScanner.scan(folder: folder, allImages: true, order: .newest, limit: 60)
            check(all.count == 4, "All-image mode includes imports")
            do {
                _ = try ScreenshotScanner.scan(
                    folder: folder.appendingPathComponent("missing"), allImages: true, order: .newest,
                    limit: 60)
                fatalError("FAIL: Missing folder must throw")
            } catch { count += 1 }
            let service = ThumbnailService()
            let original = screenshots.first { $0.url.lastPathComponent == first.lastPathComponent }!
            _ = try ScreenshotFile.imageSource(ScreenshotFile.read(original))
            let thumbnail = await service.load(original, pixels: 40)
            check(
                thumbnail?.image.width == 40 && thumbnail?.image.height == 32,
                "Thumbnail respects size and aspect ratio")
            let cached = await service.load(original, pixels: 40)
            check(thumbnail === cached, "Repeated thumbnail uses cache")
            let key = service.cacheKey(for: original, pixels: 40)
            check(thumbnail != nil && service.cachedThumbnail(forKey: key) === thumbnail,
                  "A returning card can display its cached pixels synchronously")
            let revisit = Configuration().imageSize(aspectRatio: service.knownAspectRatio(for: original))
            check(revisit.width == 130 && revisit.height == 104,
                  "A returning card reserves its decoded width before its image appears")
            check(service.cachedThumbnail(forKey: service.cacheKey(for: original, pixels: 80)) == nil,
                  "Cached layout can be reused while a different thumbnail resolution loads")
            _ = try writeImage("Screenshot one.png", red: 0.2, width: 200)
            try fileManager.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: first.path)
            let changed = try ScreenshotScanner.scan(
                folder: folder, allImages: false, order: .newest, limit: 60
            ).first { $0.url.lastPathComponent == first.lastPathComponent }!
            check(original.revision != changed.revision, "In-place edits change cache identity")
            check(service.knownAspectRatio(for: changed) == nil, "An edited file cannot reuse stale layout dimensions")
            let updated = await service.load(changed, pixels: 40)
            check(updated?.image.height == 16 && updated !== thumbnail, "Updated file decodes fresh content")
            service.clear()
            check(service.knownAspectRatio(for: original) == nil && service.cachedThumbnail(forKey: key) == nil,
                  "Clearing the thumbnail service releases both images and dimensions")
            let badURL = folder.appendingPathComponent("Screenshot broken.png")
            try Data("not an image".utf8).write(to: badURL)
            let invalid = Shot(url: badURL, date: Date(), modified: Date(), fileSize: 12)
            let invalidThumbnail = await service.load(invalid, pixels: 40)
            check(invalidThumbnail == nil, "Corrupt images fail safely")

            let store = ScreenshotStore(configuration: Configuration(), monitoring: false)
            store.loadPreview(screenshots)
            check(store.shots == screenshots && !store.loading, "Preview does not scan personal files")
            count += try await RegressionChecks.run()
            count += try await FeatureChecks.run()
            print(
                "Passed \(count) core checks: configuration, top-hover geometry, migration, discovery, sorting, edits, thumbnails, pins, selection, and search."
            )
        }
    }
#endif
