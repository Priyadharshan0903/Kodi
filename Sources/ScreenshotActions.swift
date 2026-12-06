import AppKit

// File operations belong to the store rather than individual SwiftUI tiles.
enum ShotAction: Sendable { case open, reveal, copyImage, copyFile }

extension ClickAction {
    var shotAction: ShotAction {
        switch self {
        case .open: return .open
        case .copyImage: return .copyImage
        case .copyFile: return .copyFile
        }
    }
}

@MainActor
struct ShotActionHandlers {
    /// The screenshot that was just copied, so its tile can confirm it.
    var copiedID: URL?
    var perform: (Shot, ShotAction) -> Void = { _, _ in }
    var drag: (Shot) -> NSItemProvider = { _ in NSItemProvider() }
    var trash: (Shot) -> Void = { _ in }
}
