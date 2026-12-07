import SwiftUI

/// A choice saved in preferences.
///
/// `rawValue` is the key written to disk. It must never change once shipped: renaming a case would
/// silently reset that setting for everyone who saved it. `title` is what people see and can be
/// reworded freely. Before keys were separated from titles, the title was saved; `legacyTitles`
/// freezes those old titles so existing preferences still load, and are re-saved with keys.
protocol SettingChoice: RawRepresentable, CaseIterable, Identifiable, Codable, Hashable, Sendable
where RawValue == String {
    var title: String { get }
    /// Titles saved by earlier versions. Never edit these to match a new `title`.
    static var legacyTitles: [String: Self] { get }
}

extension SettingChoice {
    var id: String { rawValue }

    /// A saved key, or a title saved by an earlier version.
    init?(stored: String) {
        guard let value = Self(rawValue: stored) ?? Self.legacyTitles[stored] else { return nil }
        self = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let stored = try container.decode(String.self)
        guard let value = Self(stored: stored) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Unknown \(Self.self) value")
        }
        self = value
    }
}

enum FrameStyle: String, SettingChoice {
    case rim, borderless, outline, photo

    var title: String {
        switch self {
        case .rim: return "Rim"
        case .borderless: return "Borderless"
        case .outline: return "Outline"
        case .photo: return "Paper"
        }
    }
    static let legacyTitles: [String: Self] = [
        "Translucent rim": .rim, "Borderless": .borderless, "Fine border": .outline, "Photo paper": .photo,
    ]
}
enum AttachmentStyle: String, SettingChoice {
    case tab, wood, binder, none

    var title: String {
        switch self {
        case .wood: return "Wood peg"
        case .tab: return "Tab"
        case .binder: return "Binder clip"
        case .none: return "None"
        }
    }
    static let legacyTitles: [String: Self] = [
        "Small tab": .tab, "Original wooden peg": .wood, "Binder clip": .binder, "None": .none,
    ]
}
extension AttachmentStyle {
    var baseHeight: Double {
        switch self {
        case .wood: return 55
        case .tab: return 26
        case .binder: return 30
        case .none: return 0
        }
    }
}

enum ShelfSurface: String, SettingChoice {
    case charcoal, light, clear

    var title: String {
        switch self {
        case .charcoal: return "Charcoal"
        case .light: return "Light"
        case .clear: return "Desktop only"
        }
    }
    static let legacyTitles: [String: Self] = [
        "Charcoal": .charcoal, "Light": .light, "Desktop only": .clear,
    ]
}
enum RailStyle: String, SettingChoice {
    case straight, curved, none

    var title: String {
        switch self {
        case .straight: return "Straight"
        case .curved: return "Clothesline"
        case .none: return "None"
        }
    }
    static let legacyTitles: [String: Self] = ["Straight": .straight, "Clothesline": .curved, "None": .none]
}
enum SortOrder: String, SettingChoice {
    case newest, oldest

    var title: String {
        switch self {
        case .newest: return "Newest first"
        case .oldest: return "Oldest first"
        }
    }
    static let legacyTitles: [String: Self] = ["Newest first": .newest, "Oldest first": .oldest]
}
enum ClickAction: String, SettingChoice {
    case open, copyImage, copyFile

    var title: String {
        switch self {
        case .open: return "Open"
        case .copyImage: return "Copy image"
        case .copyFile: return "Copy file"
        }
    }
    static let legacyTitles: [String: Self] = [
        "Open": .open, "Copy image": .copyImage, "Copy file": .copyFile,
    ]
}
/// Not saved, but its key identifies menu items, so it follows the same rules.
enum AppearancePreset: String, SettingChoice {
    case minimal, gallery, classic

    var title: String {
        switch self {
        case .minimal: return "Minimal"
        case .gallery: return "Gallery"
        case .classic: return "Original"
        }
    }
    static let legacyTitles: [String: Self] = [
        "Minimal": .minimal, "Gallery": .gallery, "Original": .classic,
    ]
}

struct Configuration: Codable, Equatable, Sendable {
    var frame: FrameStyle = .rim
    var attachment: AttachmentStyle = .wood
    var surface: ShelfSurface = .clear
    var rail: RailStyle = .curved
    var imageHeight: Double = 104
    var spacing: Double = 22
    var cornerRadius: Double = 10
    var paperWidth: Double = 5
    var clipScale: Double = 0.72
    var imageOpacity: Double = 1
    var shadow: Double = 0.24
    var railOpacity: Double = 0.85
    var showNames = false
    var sway = false
    var shelfWidth: Double = 0
    var verticalPosition: Double = 0
    static let pointerDisplay = "pointer"
    var screenID = Self.pointerDisplay
    var keepOnTop = true
    var autoHide = true
    var hideDelay: Double = 0.7
    static let hoverWidthRange = 0.5...2.0
    var hoverWidthScale = 1.0
    var revealOnIconHover = false
    var revealOnHover = true
    var startFolded = true
    var animate = true
    var maximumShots = 60
    var reverseHorizontalScrolling = false
    var sortOrder: SortOrder = .newest
    var customFolder = ""
    var includeAllImages = false
    var clickAction: ClickAction = .open
    /// ⌃⌥K shows or hides the line and ⌃⌥F searches it, from any app.
    var globalShortcuts = true
    /// Sounds when a screenshot arrives, moves to the Trash, or is put back.
    var playSounds = true

    init() {}

    private enum CodingKeys: String, CodingKey {
        case frame, attachment, surface, rail, imageHeight
        case spacing, cornerRadius, paperWidth, clipScale, imageOpacity
        case shadow, railOpacity, showNames, sway, shelfWidth
        case verticalPosition, screenID, keepOnTop, autoHide, hideDelay
        case hoverWidthScale, revealOnIconHover
        case revealOnHover, startFolded, animate, maximumShots, sortOrder, reverseHorizontalScrolling
        case customFolder, includeAllImages, clickAction, globalShortcuts, playSounds
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // A missing field or unknown enum value should not erase unrelated preferences.
        func value<T: Decodable>(_ key: CodingKeys, fallback: T) -> T {
            (try? values.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        frame = value(.frame, fallback: frame)
        attachment = value(.attachment, fallback: attachment)
        surface = value(.surface, fallback: surface)
        rail = value(.rail, fallback: rail)
        imageHeight = value(.imageHeight, fallback: imageHeight)
        spacing = value(.spacing, fallback: spacing)
        cornerRadius = value(.cornerRadius, fallback: cornerRadius)
        paperWidth = value(.paperWidth, fallback: paperWidth)
        clipScale = value(.clipScale, fallback: clipScale)
        imageOpacity = value(.imageOpacity, fallback: imageOpacity)
        shadow = value(.shadow, fallback: shadow)
        railOpacity = value(.railOpacity, fallback: railOpacity)
        showNames = value(.showNames, fallback: showNames)
        sway = value(.sway, fallback: sway)
        shelfWidth = value(.shelfWidth, fallback: shelfWidth)
        verticalPosition = value(.verticalPosition, fallback: verticalPosition)
        screenID = value(.screenID, fallback: screenID)
        keepOnTop = value(.keepOnTop, fallback: keepOnTop)
        autoHide = value(.autoHide, fallback: autoHide)
        hideDelay = value(.hideDelay, fallback: hideDelay)
        hoverWidthScale = value(.hoverWidthScale, fallback: hoverWidthScale)
        revealOnIconHover = value(.revealOnIconHover, fallback: revealOnIconHover)
        revealOnHover = value(.revealOnHover, fallback: revealOnHover)
        startFolded = value(.startFolded, fallback: startFolded)
        animate = value(.animate, fallback: animate)
        maximumShots = value(.maximumShots, fallback: maximumShots)
        reverseHorizontalScrolling = value(.reverseHorizontalScrolling, fallback: reverseHorizontalScrolling)
        sortOrder = value(.sortOrder, fallback: sortOrder)
        customFolder = value(.customFolder, fallback: customFolder)
        includeAllImages = value(.includeAllImages, fallback: includeAllImages)
        clickAction = value(.clickAction, fallback: clickAction)
        globalShortcuts = value(.globalShortcuts, fallback: globalShortcuts)
        playSounds = value(.playSounds, fallback: playSounds)
        sanitize()
    }

    mutating func apply(_ preset: AppearancePreset) {
        frame = .rim
        attachment = .wood
        rail = .curved
        surface = .clear
        imageHeight = 104
        spacing = 22
        cornerRadius = 10
        paperWidth = 5
        clipScale = 0.72
        imageOpacity = 1
        shadow = 0.24
        railOpacity = 0.85
        showNames = false
        sway = false
        switch preset {
        case .minimal: break
        case .gallery:
            frame = .borderless
            attachment = .none
            rail = .none
            imageHeight = 154
            showNames = true
            cornerRadius = 10
            spacing = 22
        case .classic:
            frame = .photo
            attachment = .wood
            rail = .curved
            surface = .clear
            imageHeight = 100
            cornerRadius = 0
            clipScale = 1
            shadow = 0.3
            sway = true
        }
    }

    mutating func sanitize() {
        func bound(_ value: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
        }
        imageHeight = bound(imageHeight, 72...220, 104)
        spacing = bound(spacing, 8...48, 22)
        cornerRadius = bound(cornerRadius, 0...24, 10)
        paperWidth = bound(paperWidth, 2...16, 5)
        clipScale = bound(clipScale, 0.4...1.2, 0.72)
        imageOpacity = bound(imageOpacity, 0.4...1, 1)
        shadow = bound(shadow, 0...0.5, 0.24)
        railOpacity = bound(railOpacity, 0...1, 0.85)
        if shelfWidth != 0 { shelfWidth = bound(shelfWidth, 420...3200, 0) }
        verticalPosition = bound(verticalPosition, 0...1, 0)
        hoverWidthScale = bound(hoverWidthScale, Self.hoverWidthRange, 1)
        hideDelay = bound(hideDelay, 0.2...15, 0.7)
        maximumShots = min(max(maximumShots, 10), 500)
    }

    var isLight: Bool { surface == .light }
    var ink: Color { isLight ? Color(white: 0.08) : .white }
    var secondaryInk: Color { isLight ? Color(white: 0.35) : Color(white: 0.71) }
    var background: Color {
        switch surface {
        case .charcoal: return Color(white: 0.065)
        case .light: return Color(white: 0.96)
        case .clear: return .clear
        }
    }
    var attachmentHeight: Double { attachment == .none ? 6 : max(0, attachment.baseHeight * clipScale - 10) }
    var frameInset: Double {
        switch frame {
        case .rim: return 3.5
        case .photo: return paperWidth
        case .borderless, .outline: return 0
        }
    }
    /// Each peg owns one slot, including the frame. Decoding a thumbnail cannot move its neighbors.
    var slotWidth: Double { (imageHeight * 1.44).rounded() }
    var maximumImageWidth: Double { slotWidth - 2 * frameInset }
    func imageSize(aspectRatio: Double?) -> CGSize {
        guard let aspectRatio, aspectRatio.isFinite, aspectRatio > 0 else {
            return CGSize(width: maximumImageWidth, height: imageHeight)
        }
        let width = min(maximumImageWidth, imageHeight * aspectRatio)
        return CGSize(width: width, height: min(imageHeight, width / aspectRatio))
    }
    var cardHeight: Double {
        imageHeight + frameInset * 2 + attachmentHeight + (showNames ? 26 : 0)
    }
    func wireSag(for width: Double) -> Double { rail == .curved ? min(30, width * 0.02) : 0 }
    func shelfHeight(for width: Double) -> Double { cardHeight + 42 + wireSag(for: width) }
}

protocol PreferencesStorage: AnyObject {
    func data(forKey key: String) -> Data?
    func bool(forKey key: String) -> Bool
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: PreferencesStorage {}

/// Previews and tests use volatile preferences instead of writing to a user domain.
final class MemoryPreferencesStorage: PreferencesStorage {
    private var values: [String: Any] = [:]
    func data(forKey key: String) -> Data? { values[key] as? Data }
    func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}

@MainActor
final class Preferences: ObservableObject {
    static let key = "kodi.configuration.v2"
    static let finishKey = "kodi.finish.v1"
    @Published private var stored: Configuration
    var changes: Published<Configuration>.Publisher { $stored }
    var configuration: Configuration {
        get { stored }
        set {
            var value = newValue
            value.sanitize()
            guard value != stored else { return }
            stored = value
            persist(value)
        }
    }
    private let defaults: any PreferencesStorage

    init(defaults: any PreferencesStorage = UserDefaults.standard) {
        self.defaults = defaults
        var saved =
            defaults.data(forKey: Self.key).flatMap {
                try? JSONDecoder().decode(Configuration.self, from: $0)
            } ?? Configuration()
        let requiresMigration = !defaults.bool(forKey: "kodi.topClothesline.v1")
        if requiresMigration { saved.restoreClothesline() }
        // The earlier default corner radius (4 pt) looked unfinished; adopt the softer default once.
        if !defaults.bool(forKey: Self.finishKey) {
            if saved.cornerRadius == 4 { saved.cornerRadius = 10 }
            defaults.set(true, forKey: Self.finishKey)
        }
        saved.sanitize()
        stored = saved
        persist(saved)
        if requiresMigration { defaults.set(true, forKey: "kodi.topClothesline.v1") }
    }

    private func persist(_ value: Configuration) {
        // Configuration contains only Codable enums and finite, sanitized primitives.
        do { defaults.set(try JSONEncoder().encode(value), forKey: Self.key) } catch {
            Log.preferences.error("Preferences could not be encoded")
        }
    }
}

/// Global AppKit coordinates: origin at the lower-left, including displays with negative origins.
enum ClotheslineGeometry {
    static let undoRowHeight: CGFloat = 40
    /// AppKit's unflipped hit test includes the top edge, even when another display sits directly above it.
    static func displayUnderPointer<Display>(
        _ pointer: CGPoint, in displays: [Display], frame: (Display) -> CGRect
    ) -> Display? {
        displays.first { NSMouseInRect(pointer, frame($0), false) }
    }

    static func frame(in visibleScreen: CGRect, configuration: Configuration, showingUndo: Bool = false) -> CGRect {
        let width =
            configuration.shelfWidth == 0
            ? visibleScreen.width : min(CGFloat(configuration.shelfWidth), visibleScreen.width)
        let height = min(configuration.shelfHeight(for: width) + (showingUndo ? undoRowHeight : 0), visibleScreen.height)
        let gap = min(72 * configuration.verticalPosition + 4, max(0, visibleScreen.height - height))
        return CGRect(
            x: visibleScreen.midX - width / 2, y: visibleScreen.maxY - gap - height, width: width,
            height: height)
    }

    static func menuBarZone(
        screen: CGRect, visibleScreen: CGRect, leftArea: CGRect?, rightArea: CGRect?, widthScale: Double
    ) -> CGRect {
        var center = screen.midX
        var baseWidth: CGFloat = 96
        var height = max(1, screen.maxY - visibleScreen.maxY)
        // AppKit reports the usable rectangles on either side of the camera housing.
        if let leftArea, let rightArea, !leftArea.isEmpty, !rightArea.isEmpty, leftArea.maxX < rightArea.minX {
            center = (leftArea.maxX + rightArea.minX) / 2
            baseWidth = rightArea.minX - leftArea.maxX
            height = max(height, min(leftArea.height, rightArea.height))
        }
        let width = min(screen.width, baseWidth * widthScale)
        let x = min(max(center - width / 2, screen.minX), screen.maxX - width)
        return CGRect(x: x, y: screen.maxY - height, width: width, height: height + 1)
    }

    static func shouldStayOpen(pointer: CGPoint, line: CGRect, screen: CGRect) -> Bool {
        // Once open, allow crossing the small gap between the menu bar and any screenshot.
        CGRect(x: line.minX, y: line.minY - 8, width: line.width, height: max(0, screen.maxY - line.minY + 8))
            .contains(pointer)
    }
}

extension Configuration {
    /// Migrate legacy drawer preferences while preserving the library configuration.
    mutating func restoreClothesline() {
        apply(.minimal)
        shelfWidth = 0
        verticalPosition = 0
        autoHide = true
        hideDelay = 0.7
        revealOnHover = true
        startFolded = true
        keepOnTop = true
    }
}
