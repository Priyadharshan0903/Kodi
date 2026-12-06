import SwiftUI

protocol SettingChoice: RawRepresentable, CaseIterable, Identifiable, Codable, Hashable, Sendable where RawValue == String {}
extension SettingChoice { var id: String { rawValue } }

enum FrameStyle: String, SettingChoice { case borderless = "Borderless", outline = "Fine border", photo = "Photo paper" }
enum AttachmentStyle: String, SettingChoice { case tab = "Small tab", wood = "Original wooden peg", binder = "Binder clip", none = "None" }
extension AttachmentStyle { var baseHeight: Double { switch self { case .wood: return 55; case .tab: return 26; case .binder: return 30; case .none: return 0 } } }

enum ShelfSurface: String, SettingChoice { case charcoal = "Charcoal", light = "Light", clear = "Desktop only" }
enum RailStyle: String, SettingChoice { case straight = "Straight", curved = "Clothesline", none = "None" }
enum SortOrder: String, SettingChoice { case newest = "Newest first", oldest = "Oldest first" }
enum AppearancePreset: String, SettingChoice { case minimal = "Minimal", gallery = "Gallery", classic = "Original" }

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

    mutating func apply(_ preset: AppearancePreset) {
        frame = .borderless; attachment = .wood; rail = .curved
        surface = .clear; imageHeight = 104; spacing = 22
        cornerRadius = 4; paperWidth = 5; clipScale = 0.72
        imageOpacity = 1; shadow = 0.24; railOpacity = 0.85
        showNames = false; sway = false
        switch preset {
        case .minimal: break
        case .gallery:
            attachment = .none; rail = .none; imageHeight = 154
            showNames = true; cornerRadius = 4; spacing = 22
        case .classic:
            frame = .photo; attachment = .wood; rail = .curved
            surface = .clear; imageHeight = 100; cornerRadius = 0
            clipScale = 1; shadow = 0.3; sway = true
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
        switch surface { case .charcoal: return Color(white: 0.065)
        case .light: return Color(white: 0.96)
        case .clear: return .clear }
    }
    var attachmentHeight: Double { attachment == .none ? 6 : max(0, attachment.baseHeight * clipScale - 10) }
    var cardHeight: Double { imageHeight + (frame == .photo ? paperWidth * 2 : 0) + attachmentHeight + (showNames ? 26 : 0) }
    var shelfHeight: Double { cardHeight + 64 }
}

@MainActor
final class Preferences: ObservableObject {
    static let key = "kodi.configuration.v2"
    @Published var configuration: Configuration {
        didSet {
            if let encoded = try? JSONEncoder().encode(configuration) { defaults.set(encoded, forKey: Self.key) }
        }
    }
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Configuration.self, from: $0) } ?? Configuration()
        if !defaults.bool(forKey: "kodi.topClothesline.v1") {
            saved.restoreClothesline()
            if let encoded = try? JSONEncoder().encode(saved) {
                defaults.set(encoded, forKey: Self.key)
                defaults.set(true, forKey: "kodi.topClothesline.v1")
            }
        }
        saved.sanitize()
        configuration = saved
    }
}

/// Global AppKit coordinates: origin at the lower-left, including displays with negative origins.
enum ClotheslineGeometry {
    static func frame(in visibleScreen: CGRect, configuration: Configuration) -> CGRect {
        let width = configuration.shelfWidth == 0 ? visibleScreen.width : min(CGFloat(configuration.shelfWidth), visibleScreen.width)
        let height = min(CGFloat(configuration.shelfHeight), visibleScreen.height)
        let gap = min(72 * configuration.verticalPosition + 4, max(0, visibleScreen.height - height))
        return CGRect(x: visibleScreen.midX - width / 2, y: visibleScreen.maxY - gap - height, width: width, height: height)
    }

    static func menuBarZone(screen: CGRect, visibleScreen: CGRect) -> CGRect {
        let width = min(640, screen.width * 0.42)
        let height = max(24, screen.maxY - visibleScreen.maxY)
        // The middle of the menu bar avoids the app menus and status icons. It also spans either side of a notch.
        return CGRect(x: screen.midX - width / 2, y: screen.maxY - height, width: width, height: height + 1)
    }

    static func shouldStayOpen(pointer: CGPoint, line: CGRect, screen: CGRect, visibleScreen: CGRect) -> Bool {
        // The corridor covers the small gap between the menu bar and the line.
        let corridor = CGRect(x: line.minX, y: line.minY - 8, width: line.width, height: max(0, screen.maxY - line.minY + 8))
        return corridor.contains(pointer) || menuBarZone(screen: screen, visibleScreen: visibleScreen).contains(pointer)
    }
}

extension Configuration {
    /// Migrate legacy drawer preferences while preserving the library configuration.
    mutating func restoreClothesline() {
        apply(.minimal)
        shelfWidth = 0; verticalPosition = 0
        autoHide = true; hideDelay = 0.7; revealOnHover = true; startFolded = true
        keepOnTop = true
    }
}
