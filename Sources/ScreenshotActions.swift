import AppKit

// File operations belong to the store rather than individual SwiftUI tiles.
enum ShotAction: Sendable { case open, reveal, copyImage, copyFile }

@MainActor
struct ShotActionHandlers {
    var perform: (Shot, ShotAction) -> Void = { _, _ in }
    var drag: (Shot) -> NSItemProvider = { _ in NSItemProvider() }
    var trash: (Shot) -> Void = { _ in }
}
