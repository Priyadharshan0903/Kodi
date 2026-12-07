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
    /// Paths of pinned screenshots and the current selection, so tiles can mark them.
    var pinned: Set<String> = []
    var selection: Set<URL> = []
    var perform: (Shot, ShotAction) -> Void = { _, _ in }
    /// A click on the screenshot itself. Handles modifier keys for selection.
    var click: ((Shot) -> Void)?
    var drag: (Shot) -> NSItemProvider = { _ in NSItemProvider() }
    /// Trashes exactly this screenshot, as its × button does.
    var trash: (Shot) -> Void = { _ in }
    /// Trashes this screenshot, or the whole selection when it is part of it.
    var trashTargets: ((Shot) -> Void)?
    var copyTargets: ((Shot) -> Void)?
    var setPinned: ((Shot, Bool) -> Void)?
    var share: ((Shot) -> Void)?
    var quickLook: ((Shot) -> Void)?
    var toggleSelection: ((Shot) -> Void)?
    var hover: (Shot, Bool) -> Void = { _, _ in }

    func isPinned(_ shot: Shot) -> Bool { pinned.contains(shot.url.path) }
    func isSelected(_ shot: Shot) -> Bool { selection.contains(shot.url) }
    /// How many screenshots an action on `shot` affects.
    func targetCount(_ shot: Shot) -> Int { isSelected(shot) ? max(1, selection.count) : 1 }
}
