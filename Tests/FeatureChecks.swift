import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pin, selection, search, and shortcut checks that run without touching the user's files or Trash.
@MainActor
enum FeatureChecks {
    static func run() async throws -> Int {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            precondition(condition(), "FAIL: \(message)")
            count += 1
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "kodi-features-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = CGContext(
            data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 160,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        check(CGImageDestinationFinalize(destination), "Fixture image encodes")
        let names = ["Screenshot alpha.png", "Screenshot beta.png", "Screenshot gamma.png", "Screenshot delta.png"]
        for (index, name) in names.enumerated() {
            let url = folder.appendingPathComponent(name)
            try (output as Data).write(to: url)
            try FileManager.default.setAttributes(
                [.creationDate: Date(timeIntervalSince1970: 1_000_000 + Double(index) * 60)],
                ofItemAtPath: url.path)
        }

        // Pins hang first and do not count toward the limit.
        let all = try ScreenshotScanner.scan(folder: folder, allImages: false, order: .newest, limit: 60)
        check(all.count == 4, "Fixture screenshots are found")
        let oldest = try ScreenshotScanner.scan(folder: folder, allImages: false, order: .oldest, limit: 60)
            .first!
        let limited = try ScreenshotScanner.scan(
            folder: folder, allImages: false, order: .newest, limit: 2, pinned: [oldest.url.path])
        check(limited.count == 3, "A pinned screenshot is shown in addition to the limit")
        check(limited.first?.url == oldest.url, "Pinned screenshots hang first")
        let unpinned = try ScreenshotScanner.scan(folder: folder, allImages: false, order: .newest, limit: 2)
        check(
            unpinned.count == 2 && !unpinned.contains { $0.url == oldest.url },
            "Without the pin, the oldest screenshot is pushed off by the limit")
        let arranged = ShotArrangement.arrange(all, pinned: [all[2].url.path], limit: 1)
        check(arranged.map(\.url) == [all[2].url, all[0].url], "Arrangement keeps pinned first, then the limit")

        // Pins persist through storage, not the user's defaults.
        let storage = MemoryPreferencesStorage()
        let store = ScreenshotStore(configuration: Configuration(), monitoring: false, pinStorage: storage)
        store.loadPreview(all)
        check(store.pinned.isEmpty, "A new store starts without pins")
        store.setPinned([all[3]], true)
        check(store.isPinned(all[3]) && store.shots.first == all[3], "Pinning moves a screenshot to the front")
        check(PinStorage.load(from: storage) == [all[3].url.path], "Pins are saved")
        let reopened = ScreenshotStore(configuration: Configuration(), monitoring: false, pinStorage: storage)
        check(reopened.pinned == [all[3].url.path], "Pins survive a relaunch")
        store.setPinned([all[3]], false)
        check(!store.isPinned(all[3]) && PinStorage.load(from: storage).isEmpty, "Unpinning is saved")
        let previewStore = ScreenshotStore(configuration: Configuration(), monitoring: false)
        check(previewStore.pinned.isEmpty, "Previews and tests never read pins from user defaults")

        // Selection with Command and Shift.
        store.loadPreview(all)
        store.click(all[0], action: .open, modifiers: [.command])
        check(store.selection == [all[0].url], "Command-click selects without opening")
        store.click(all[2], action: .open, modifiers: [.shift])
        check(store.selection == Set(all[0...2].map(\.url)), "Shift-click extends the selection as a range")
        check(store.targets(for: all[1]).count == 3, "Actions on a selected screenshot apply to the selection")
        check(store.targets(for: all[3]) == [all[3]], "Actions on an unselected screenshot apply to it alone")
        store.click(all[1], action: .open, modifiers: [.command])
        check(store.selection.count == 2 && !store.selection.contains(all[1].url), "Command-click toggles")
        store.click(all[3], action: .open, modifiers: [])
        check(store.selection.isEmpty, "A plain click clears the selection instead of opening")
        store.selectAll()
        check(store.selection.count == 4, "Select all")
        store.clearSelection()
        store.hover(all[1], inside: true)
        check(store.keyboardTargets == [all[1]], "Keyboard actions apply to the hovered screenshot")
        store.hover(all[1], inside: false)
        check(store.keyboardTargets.isEmpty, "Leaving a screenshot clears the keyboard target")

        // Search matches recognized text and filenames, ignoring case and accents.
        store.loadRecognizedText([all[0].revision: "Invoice total ₹4,200", all[1].revision: "Café menu"])
        store.query = "invoice"
        check(store.visibleShots == [all[0]], "Search finds recognized text")
        store.query = "CAFE MENU"
        check(store.visibleShots == [all[1]], "Search ignores case and accents")
        let filenameWord = all[2].url.deletingPathExtension().lastPathComponent.split(separator: " ").last
            .map(String.init) ?? ""
        store.query = filenameWord
        check(store.visibleShots == [all[2]], "Search matches filenames")
        store.query = "menu invoice"
        check(store.visibleShots.isEmpty && store.isFiltering, "Every word of the query must match")
        store.endSearch()
        check(store.query.isEmpty && store.visibleShots.count == 4, "Ending a search shows the whole line")
        check(ShotSearch.words("  Menú   Card ") == ["menu", "card"], "Query words are folded and split")

        // Nothing to undo is a safe no-op.
        check(!store.canUndo, "Nothing to undo before trashing")
        store.undoTrash()
        check(store.error == nil, "Undo with nothing trashed does nothing")

        // Preferences and shortcuts.
        check(Configuration().globalShortcuts, "Global shortcuts are on by default")
        let shortcutsOff = try JSONDecoder().decode(
            Configuration.self, from: Data(#"{"globalShortcuts":false,"hideDelay":3}"#.utf8))
        check(!shortcutsOff.globalShortcuts && shortcutsOff.hideDelay == 3, "Shortcut preference decodes")
        check(KeyCombination.toggleLine.symbols == "⌃⌥K", "Show/hide shortcut is ⌃⌥K")
        check(KeyCombination.search.symbols == "⌃⌥F", "Search shortcut is ⌃⌥F")
        check(HotKeyCenter.carbonModifiers([]) == 0, "No modifiers map to zero")

        // Line keys: exact modifier matching, so ⌘⌥C or ⇧Space never trigger a line action.
        let copyKey = KeyCombination.copy.keyCode
        check(LineKey.matching(keyCode: copyKey, modifiers: [.command]) == .copy, "⌘C is Copy")
        check(
            LineKey.matching(keyCode: copyKey, modifiers: [.command, .option]) == nil,
            "Extra modifiers do not match a line key")
        check(LineKey.matching(keyCode: copyKey, modifiers: []) == nil, "Plain C is not Copy")
        check(
            LineKey.matching(keyCode: KeyCombination.quickLook.keyCode, modifiers: [.capsLock]) == .quickLook,
            "Caps Lock does not change a line key")
        check(
            LineKey.matching(keyCode: KeyCombination.trash.keyCode, modifiers: [.shift]) == nil,
            "Shift-Delete is not Move to Trash")

        // Line keys apply only when they have something to act on; otherwise the key passes through.
        let keys = ScreenshotStore(configuration: Configuration(), monitoring: false)
        check(!keys.canPerform(.selectAll), "Select all needs screenshots")
        keys.loadPreview(all)
        check(keys.canPerform(.selectAll), "Select all applies to a line with screenshots")
        check(
            !keys.canPerform(.trash) && !keys.canPerform(.copy) && !keys.canPerform(.quickLook),
            "Without a hovered or selected screenshot, Delete, ⌘C, and Space are left alone")
        check(
            !keys.canPerform(.escape) && !keys.canPerform(.undo),
            "Escape and ⌘Z need a selection, search, or something to undo")
        keys.hover(all[0], inside: true)
        check(
            keys.canPerform(.trash) && keys.canPerform(.copy),
            "A hovered screenshot can be trashed or copied")
        keys.hover(all[0], inside: false)
        keys.selectAll()
        check(keys.canPerform(.trash) && keys.canPerform(.escape), "A selection can be trashed or cleared")

        // Share, Quick Look, and other file actions receive only files unchanged since the scan.
        let verifying = ScreenshotStore(configuration: Configuration(), monitoring: false)
        verifying.loadPreview(Array(all.prefix(3)))
        check(verifying.verified(Array(all.prefix(3))) == Array(all.prefix(3)), "Unchanged screenshots pass")
        check(verifying.error == nil, "Unchanged screenshots raise no error")
        check(verifying.verified([all[3]]).isEmpty, "A screenshot that is not on the line is refused")
        check(
            verifying.error == ScreenshotFileError.changed.localizedDescription,
            "Refusing the only target explains why")
        verifying.error = nil
        // Replace a displayed file with a symlink to another file, as a swap after the scan would.
        let secret = folder.appendingPathComponent("secret.txt")
        try Data("private".utf8).write(to: secret)
        try FileManager.default.removeItem(at: all[1].url)
        try FileManager.default.createSymbolicLink(at: all[1].url, withDestinationURL: secret)
        // Rewrite another file in place with different content.
        try Data("changed".utf8).write(to: all[2].url)
        let survivors = verifying.verified(Array(all.prefix(3)))
        check(survivors == [all[0]], "Symlinked and rewritten screenshots are never handed on")
        check(
            verifying.error?.hasPrefix("2 of 3 screenshots") == true,
            "Skipping part of a selection is reported")
        verifying.error = nil
        let neighbors = verifying.verified([all[0], all[1]], reportingSkipped: false)
        check(
            neighbors == [all[0]] && verifying.error == nil,
            "Quick Look neighbors are filtered without an error")
        return count
    }
}
