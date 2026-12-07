import Foundation

/// A simple choice in Settings that stands for one or more fine-grained configuration values.
///
/// Settings shows a few named steps instead of sliders. Choosing a step writes exact values;
/// reading finds the step whose range contains the saved value, so a value saved by an earlier
/// version, or by a preset, still shows the nearest step. Steps are derived, never saved.
protocol SettingStep: CaseIterable, Hashable, Sendable {
    var title: String { get }
    func apply(to configuration: inout Configuration)
    static func current(in configuration: Configuration) -> Self
}

/// Image height and the space between screenshots.
enum ImageSizeStep: SettingStep {
    case small, medium, large

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    var imageHeight: Double {
        switch self {
        case .small: return 84
        case .medium: return 104
        case .large: return 144
        }
    }

    var spacing: Double {
        switch self {
        case .small: return 16
        case .medium: return 22
        case .large: return 28
        }
    }

    func apply(to configuration: inout Configuration) {
        configuration.imageHeight = imageHeight
        configuration.spacing = spacing
    }

    static func current(in configuration: Configuration) -> Self {
        switch configuration.imageHeight {
        case ..<94: return .small
        case ..<124: return .medium
        default: return .large
        }
    }
}

/// The shadow under each screenshot.
enum DepthStep: SettingStep {
    case flat, soft, lifted

    var title: String {
        switch self {
        case .flat: return "Flat"
        case .soft: return "Soft"
        case .lifted: return "Lifted"
        }
    }

    var shadow: Double {
        switch self {
        case .flat: return 0
        case .soft: return 0.24
        case .lifted: return 0.42
        }
    }

    func apply(to configuration: inout Configuration) { configuration.shadow = shadow }

    static func current(in configuration: Configuration) -> Self {
        switch configuration.shadow {
        case ..<0.08: return .flat
        case ..<0.33: return .soft
        default: return .lifted
        }
    }
}

/// Whether and how quickly the line tucks away after the pointer leaves it.
enum HideStep: SettingStep {
    case never, quickly, afterMoment, slowly

    var title: String {
        switch self {
        case .never: return "Never"
        case .quickly: return "Quickly"
        case .afterMoment: return "After a moment"
        case .slowly: return "Slowly"
        }
    }

    var delay: Double? {
        switch self {
        case .never: return nil
        case .quickly: return 0.35
        case .afterMoment: return 0.7
        case .slowly: return 2
        }
    }

    func apply(to configuration: inout Configuration) {
        configuration.autoHide = delay != nil
        if let delay { configuration.hideDelay = delay }
    }

    static func current(in configuration: Configuration) -> Self {
        guard configuration.autoHide else { return .never }
        switch configuration.hideDelay {
        case ..<0.5: return .quickly
        case ..<1.3: return .afterMoment
        default: return .slowly
        }
    }
}

/// How wide the hover target at the notch or top center is.
enum HoverAreaStep: SettingStep {
    case narrow, standard, wide

    var title: String {
        switch self {
        case .narrow: return "Narrow"
        case .standard: return "Standard"
        case .wide: return "Wide"
        }
    }

    var scale: Double {
        switch self {
        case .narrow: return 0.75
        case .standard: return 1
        case .wide: return 1.6
        }
    }

    func apply(to configuration: inout Configuration) { configuration.hoverWidthScale = scale }

    static func current(in configuration: Configuration) -> Self {
        switch configuration.hoverWidthScale {
        case ..<0.88: return .narrow
        case ..<1.3: return .standard
        default: return .wide
        }
    }
}

/// How much of the display the line spans.
enum LineWidthStep: SettingStep {
    case full, wide, centered

    var title: String {
        switch self {
        case .full: return "Full width"
        case .wide: return "Wide"
        case .centered: return "Centered"
        }
    }

    /// Zero means the full width of the display.
    var shelfWidth: Double {
        switch self {
        case .full: return 0
        case .wide: return 1600
        case .centered: return 1100
        }
    }

    func apply(to configuration: inout Configuration) { configuration.shelfWidth = shelfWidth }

    static func current(in configuration: Configuration) -> Self {
        switch configuration.shelfWidth {
        case 0: return .full
        case 1350...: return .wide
        default: return .centered
        }
    }
}

/// The space between the menu bar and the line.
enum MenuBarGapStep: SettingStep {
    case none, small, large

    var title: String {
        switch self {
        case .none: return "None"
        case .small: return "Small"
        case .large: return "Large"
        }
    }

    var verticalPosition: Double {
        switch self {
        case .none: return 0
        case .small: return 0.25
        case .large: return 0.6
        }
    }

    func apply(to configuration: inout Configuration) { configuration.verticalPosition = verticalPosition }

    static func current(in configuration: Configuration) -> Self {
        switch configuration.verticalPosition {
        case ..<0.12: return .none
        case ..<0.42: return .small
        default: return .large
        }
    }
}

/// How many screenshots the line shows, not counting pinned ones.
enum ShotLimitStep: SettingStep {
    case thirty, sixty, oneTwenty, twoFifty, fiveHundred

    var count: Int {
        switch self {
        case .thirty: return 30
        case .sixty: return 60
        case .oneTwenty: return 120
        case .twoFifty: return 250
        case .fiveHundred: return 500
        }
    }

    var title: String { "\(count)" }

    func apply(to configuration: inout Configuration) { configuration.maximumShots = count }

    static func current(in configuration: Configuration) -> Self {
        switch configuration.maximumShots {
        case ..<45: return .thirty
        case ..<90: return .sixty
        case ..<185: return .oneTwenty
        case ..<375: return .twoFifty
        default: return .fiveHundred
        }
    }
}

extension Configuration {
    /// Changing the frame in Settings also restores the corner it needs: photo paper is square, and
    /// a rounded frame chosen after Original (which squares corners) gets the standard radius back.
    mutating func setFrame(_ frame: FrameStyle) {
        self.frame = frame
        if frame != .photo, cornerRadius == 0 { cornerRadius = 10 }
    }

    /// Choosing a visible line in Settings makes sure it can be seen, since its opacity has no control.
    mutating func setRail(_ rail: RailStyle) {
        self.rail = rail
        if rail != .none, railOpacity < 0.3 { railOpacity = 0.85 }
    }

    /// The preset this configuration matches exactly, or nil for a custom look.
    var matchingPreset: AppearancePreset? {
        AppearancePreset.allCases.first { preset in
            var candidate = self
            candidate.apply(preset)
            return candidate == self
        }
    }
}
