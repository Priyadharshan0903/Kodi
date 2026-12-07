import AppKit
import Quartz

/// The Quick Look window Finder uses, for one screenshot or a set. The app delegate hands control
/// of the shared panel to this object when Quick Look asks the responder chain.
@MainActor
final class QuickLookController: NSObject, QLPreviewPanelDataSource {
    private var urls: [URL] = []

    var isVisible: Bool {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared() else { return false }
        return panel.isVisible
    }

    /// Opens Quick Look on `urls` at `index`.
    func open(_ urls: [URL], index: Int) {
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        self.urls = urls
        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.updateController()
        panel.reloadData()
        panel.currentPreviewItemIndex = min(max(0, index), urls.count - 1)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Closes Quick Look, as a second Space does in Finder.
    func close() {
        guard isVisible else { return }
        QLPreviewPanel.shared()?.orderOut(nil)
    }

    func attach(_ panel: QLPreviewPanel) {
        panel.dataSource = self
    }

    func detach(_ panel: QLPreviewPanel) {
        panel.dataSource = nil
        urls = []
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let url: URL? = MainActor.assumeIsolated { urls.indices.contains(index) ? urls[index] : nil }
        guard let url else { return nil }
        return url as NSURL
    }
}

/// The share menu macOS shows in every app: AirDrop, Messages, Mail, and more.
/// It hangs from a small invisible window at the pointer, so it survives the line tucking away.
@MainActor
final class ShareController: NSObject, NSSharingServicePickerDelegate {
    private var picker: NSSharingServicePicker?
    private(set) var isOpen = false
    private lazy var anchor: NSWindow = {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.collectionBehavior = [.transient, .ignoresCycle, .canJoinAllSpaces]
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        return window
    }()

    func share(_ urls: [URL], at point: NSPoint) {
        guard !urls.isEmpty else { return }
        anchor.setFrame(NSRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2), display: false)
        anchor.orderFrontRegardless()
        NSApplication.shared.activate(ignoringOtherApps: true)
        let picker = NSSharingServicePicker(items: urls.map { $0 as NSURL })
        picker.delegate = self
        self.picker = picker
        isOpen = true
        guard let view = anchor.contentView else {
            finish()
            return
        }
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    private func finish() {
        anchor.orderOut(nil)
        picker = nil
        isOpen = false
    }

    nonisolated func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?
    ) {
        MainActor.assumeIsolated { finish() }
    }
}
