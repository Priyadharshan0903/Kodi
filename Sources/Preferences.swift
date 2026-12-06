import SwiftUI

protocol SettingChoice: RawRepresentable, CaseIterable, Identifiable, Codable, Hashable, Sendable
where RawValue == String {}
extension SettingChoice { var id: String { rawValue } }

enum FrameStyle: String, SettingChoice {
    case borderless = "Borderless"
    case outline = "Fine border"
    case photo = "Photo paper"
}
enum AttachmentStyle: String, SettingChoice {
    case tab = "Small tab"
    case wood = "Original wooden peg"
    case binder = "Binder clip"
    case none = "None"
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
    case charcoal = "Charcoal"
    case light = "Light"
    case clear = "Desktop only"
}
enum RailStyle: String, SettingChoice {
    case straight = "Straight"
    case curved = "Clothesline"
    case none = "None"
}
enum SortOrder: String, SettingChoice {
    case newest = "Newest first"
    case oldest = "Oldest first"
}
enum AppearancePreset: String, SettingChoice {
    case minimal = "Minimal"
    case gallery = "Gallery"
    case classic = "Original"
}

struct Configuration: Codable, Equatable, Sendable {
    var frame: FrameStyle = .borderless
    var attachment: AttachmentStyle = .wood
    var surface: ShelfSurface = .clear
    var rail: RailStyle = .curved
    var imageHeight: Double = 104
    var spacing: Double = 22
    var cornerRadius: Double = 4
    var paperWidth: Double = 5
    var clipScale: Double = 0.72
    var imageOpacity: Double = 1
    var shadow: Double = 0.24
    var railOpacity: Double = 0.85
    var showNames = false
    var sway = false
    var shelfWidth: Double = 0
    var verticalPosition: Double = 0
    var screenID = "primary"
    var keepOnTop = true
    var autoHide = true
    var hideDelay: Double = 0.7
    var revealOnHover = true
    var startFolded = true
    var animate = true
    var maximumShots = 60
    var sortOrder: SortOrder = .newest
    var customFolder = ""
    var includeAllImages = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case frame, attachment, surface, rail, imageHeight
        case spacing, cornerRadius, paperWidth, clipScale, imageOpacity
        case shadow, railOpacity, showNames, sway, shelfWidth
        case verticalPosition, screenID, keepOnTop, autoHide, hideDelay
        case revealOnHover, startFolded, animate, maximumShots, sortOrder
        case customFolder, includeAllImages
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
        revealOnHover = value(.revealOnHover, fallback: revealOnHover)
        startFolded = value(.startFolded, fallback: startFolded)
        animate = value(.animate, fallback: animate)
        maximumShots = value(.maximumShots, fallback: maximumShots)
        sortOrder = value(.sortOrder, fallback: sortOrder)
        customFolder = value(.customFolder, fallback: customFolder)
        includeAllImages = value(.includeAllImages, fallback: includeAllImages)
        sanitize()
    }

    mutating func apply(_ preset: AppearancePreset) {
        frame = .borderless
        attachment = .wood
        rail = .curved
        surface = .clear
        imageHeight = 104
        spacing = 22
        cornerRadius = 4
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
            attachment = .none
            rail = .none
            imageHeight = 154
            showNames = true
            cornerRadius = 4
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
        cornerRadius = bound(cornerRadius, 0...24, 4)
        paperWidth = bound(paperWidth, 2...16, 5)
        clipScale = bound(clipScale, 0.4...1.2, 0.72)
        imageOpacity = bound(imageOpacity, 0.4...1, 1)
        shadow = bound(shadow, 0...0.5, 0.24)
        railOpacity = bound(railOpacity, 0...1, 0.85)
        if shelfWidth != 0 { shelfWidth = bound(shelfWidth, 420...3200, 0) }
        verticalPosition = bound(verticalPosition, 0...1, 0)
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
    var cardHeight: Double {
        imageHeight + (frame == .photo ? paperWidth * 2 : 0) + attachmentHeight + (showNames ? 26 : 0)
    }
    var shelfHeight: Double { cardHeight + 64 }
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
        saved.sanitize()
        stored = saved
        persist(saved)
        if requiresMigration { defaults.set(true, forKey: "kodi.topClothesline.v1") }
    }

    private func persist(_ value: Configuration) {
        // Configuration contains only Codable enums and finite, sanitized primitives.
        do { defaults.set(try JSONEncoder().encode(value), forKey: Self.key) } catch {
            NSLog("Kodi: preferences could not be encoded")
        }
    }
}

/// Global AppKit coordinates: origin at the lower-left, including displays with negative origins.
enum ClotheslineGeometry {
    static func frame(in visibleScreen: CGRect, configuration: Configuration) -> CGRect {
        let width =
            configuration.shelfWidth == 0
            ? visibleScreen.width : min(CGFloat(configuration.shelfWidth), visibleScreen.width)
        let height = min(CGFloat(configuration.shelfHeight), visibleScreen.height)
        let gap = min(72 * configuration.verticalPosition + 4, max(0, visibleScreen.height - height))
        return CGRect(
            x: visibleScreen.midX - width / 2, y: visibleScreen.maxY - gap - height, width: width,
            height: height)
    }

    static func menuBarZone(screen: CGRect, visibleScreen: CGRect) -> CGRect {
        let width = min(640, screen.width * 0.42)
        let height = max(24, screen.maxY - visibleScreen.maxY)
        // The middle of the menu bar avoids the app menus and status icons. It also spans either side of a notch.
        return CGRect(x: screen.midX - width / 2, y: screen.maxY - height, width: width, height: height + 1)
    }

    static func shouldStayOpen(pointer: CGPoint, line: CGRect, screen: CGRect, visibleScreen: CGRect) -> Bool
    {
        // The corridor covers the small gap between the menu bar and the line.
        let corridor = CGRect(
            x: line.minX, y: line.minY - 8, width: line.width, height: max(0, screen.maxY - line.minY + 8))
        return corridor.contains(pointer)
            || menuBarZone(screen: screen, visibleScreen: visibleScreen).contains(pointer)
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
