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

        // Pins belong to their folder: Settings counts and clears only the current folder's pins.
        var inFolder = Configuration()
        inFolder.customFolder = folder.path
        let scoped = ScreenshotStore(
            configuration: inFolder, monitoring: false, pinStorage: MemoryPreferencesStorage())
        let elsewhere = URL(fileURLWithPath: "/Volumes/Elsewhere/Screenshot old.png")
        let gone = folder.appendingPathComponent("Screenshot gone.png")
        func shot(_ url: URL) -> Shot {
            Shot(url: url, date: .distantPast, modified: .distantPast, fileSize: 0)
        }
        scoped.setPinned([all[0], shot(gone), shot(elsewhere)], true)
        check(scoped.folderPins == [all[0].url.path, gone.path], "Only this folder's pins are counted")
        check(
            PinStorage.pins(scoped.pinned, in: URL(fileURLWithPath: folder.path + "/")) == scoped.folderPins
                && PinStorage.pins(
                    scoped.pinned, in: folder.appendingPathComponent("sub").appendingPathComponent("..")
                ) == scoped.folderPins,
            "A trailing slash or .. in the folder path does not hide its pins")
        scoped.forgetMissingPins(in: folder)
        check(
            scoped.pinned == [all[0].url.path, elsewhere.path],
            "A missing file's pin is forgotten; another folder's pin is not checked or dropped")
        scoped.unpinAllInFolder()
        check(scoped.pinned == [elsewhere.path], "Unpin all leaves pins in other folders alone")
        check(scoped.folderPins.isEmpty, "Unpin all clears this folder's pins")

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

        // The filtered line stays current as the line, the query, and recognized text change.
        let filtering = ScreenshotStore(configuration: Configuration(), monitoring: false)
        filtering.loadPreview(Array(all.prefix(3)))
        check(filtering.visibleShots == Array(all.prefix(3)), "Without a query, the whole line is visible")
        filtering.query = "receipt"
        check(
            filtering.visibleShots.isEmpty && filtering.isFiltering, "A query with no match hides every shot")
        filtering.loadRecognizedText([all[1].revision: "Receipt"])
        check(filtering.visibleShots == [all[1]], "Text recognized during a search updates the results")
        filtering.loadPreview(all)
        filtering.loadRecognizedText([all[1].revision: "Receipt", all[3].revision: "receipt copy"])
        check(filtering.visibleShots == [all[1], all[3]], "New screenshots are filtered as they arrive")
        filtering.loadPreview([all[3]])
        check(filtering.visibleShots == [all[3]], "Screenshots that leave the line leave the results")
        filtering.query = "   "
        check(
            !filtering.isFiltering && filtering.visibleShots == [all[3]],
            "A blank query shows the whole line")

        // Text is read only after the first search, each screenshot once, one at a time.
        let reader = RecognizerProbe()
        let indexing = ScreenshotStore(
            configuration: Configuration(), monitoring: false, textRecognizer: { reader.read($0) })
        indexing.loadPreview(all)
        try await Task.sleep(for: .milliseconds(50))
        check(reader.calls == 0 && indexing.pendingTextCount == 0, "No text is read before the first search")
        indexing.beginSearch()
        check(indexing.pendingTextCount == all.count, "The first search queues every screenshot")
        // Repeated searches and rescans while reading must not restart or duplicate work.
        for _ in 0..<5 {
            indexing.endSearch()
            indexing.beginSearch()
            indexing.loadPreview(all)
            try await Task.sleep(for: .milliseconds(5))
        }
        for _ in 0..<300 where indexing.pendingTextCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        check(indexing.pendingTextCount == 0, "Every screenshot is read")
        check(reader.calls == all.count, "Each screenshot is read exactly once, despite rescans")
        check(reader.peakConcurrency == 1, "At most one recognition runs at a time")
        indexing.query = "probe"
        check(indexing.visibleShots.count == all.count, "Recognized text is searchable")
        indexing.endSearch()
        indexing.beginSearch()
        try await Task.sleep(for: .milliseconds(50))
        check(reader.calls == all.count, "Searching again does not read anything twice")

        // Nothing to undo is a safe no-op, and makes no sound.
        let sounds = SoundLog()
        store.playSound = { sounds.record($0) }
        check(!store.canUndo, "Nothing to undo before trashing")
        store.undoTrash()
        try await Task.sleep(for: .milliseconds(50))
        check(store.error == nil && sounds.played.isEmpty, "Undo with nothing trashed does nothing")

        // Preferences and shortcuts.
        check(Configuration().globalShortcuts, "Global shortcuts are on by default")
        check(Configuration().playSounds, "Sounds are on by default")
        let quiet = try JSONDecoder().decode(Configuration.self, from: Data(#"{"playSounds":false}"#.utf8))
        let older = try JSONDecoder().decode(Configuration.self, from: Data(#"{"hideDelay":3}"#.utf8))
        check(!quiet.playSounds && older.playSounds, "Turning sounds off is saved; older settings start on")
        let start = Date()
        check(
            LineSoundPlayer.shouldPlay(lastPlayed: nil, now: start)
                && !LineSoundPlayer.shouldPlay(lastPlayed: start, now: start.addingTimeInterval(0.05))
                && LineSoundPlayer.shouldPlay(lastPlayed: start, now: start.addingTimeInterval(0.2)),
            "A sound repeated straight away is skipped")
        check(LineSound.allCases.allSatisfy { $0.url != nil }, "Every line sound has a file on this Mac")
        let shortcutsOff = try JSONDecoder().decode(
            Configuration.self, from: Data(#"{"globalShortcuts":false,"hideDelay":3}"#.utf8))
        check(!shortcutsOff.globalShortcuts && shortcutsOff.hideDelay == 3, "Shortcut preference decodes")
        check(KeyCombination.toggleLine.symbols == "⌃⌥K", "Show/hide shortcut is ⌃⌥K")
        check(KeyCombination.search.symbols == "⌃⌥F", "Search shortcut is ⌃⌥F")
        check(HotKeyCenter.carbonModifiers([]) == 0, "No modifiers map to zero")

        // A shortcut another app holds is named, so Kodi does not advertise one that does nothing.
        check(ShortcutStatus.message(for: []) == nil, "No message while every shortcut works")
        check(
            ShortcutStatus.message(for: [.search])?.hasPrefix("⌃⌥F is already used by another app") == true,
            "One unavailable shortcut is named")
        check(
            ShortcutStatus.message(for: [.toggleLine, .search])?
                .hasPrefix("⌃⌥K and ⌃⌥F are already used") == true,
            "Both unavailable shortcuts are named")
        check(GlobalShortcut.toggleLine.combination == .toggleLine, "⌃⌥K shows or hides the line")
        check(GlobalShortcut.search.combination == .search, "⌃⌥F searches")

        // A burst of pointer events runs one pointer check, and later movement runs another.
        let pointerChecks = CallCounter()
        let coalescer = PointerCoalescer { pointerChecks.increment() }
        for _ in 0..<500 { coalescer.signal() }
        check(pointerChecks.value == 0, "Pointer checks run on a later run loop turn, not inside the event")
        try await Task.sleep(for: .milliseconds(30))
        check(pointerChecks.value == 1, "A burst of 500 pointer events runs one pointer check")
        // Signal from many threads at once while the main thread is busy until all signals are sent.
        DispatchQueue.concurrentPerform(iterations: 200) { _ in coalescer.signal() }
        try await Task.sleep(for: .milliseconds(30))
        check(pointerChecks.value == 2, "Events from other threads are coalesced too")

        // A card must be discoverable by position before the shelf has received a click or hover event.
        let viewport = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 50))
        let card = PreviewHitArea.Area(frame: NSRect(x: 20, y: 10, width: 100, height: 30))
        viewport.clipsToBounds = true
        viewport.addSubview(card)
        let insideCard = NSPoint(x: 45, y: 25)
        check(card.containsPointer(insideCard, from: viewport), "First hover finds the image without keyboard focus")
        check(!card.containsPointer(NSPoint(x: 10, y: 25), from: viewport), "Line background has no preview target")
        check(!card.containsPointer(NSPoint(x: 90, y: 25), from: viewport), "A clipped image cannot claim Space")
        check(card.hitTest(insideCard) == nil, "The preview area leaves clicks and drags to the image")
        viewport.isHidden = true
        check(!card.containsPointer(insideCard, from: viewport), "Hiding a card's ancestor removes its preview target")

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
        let deleteKey = KeyCombination.trash.keyCode
        check(LineKey.matching(keyCode: deleteKey, modifiers: [.command]) == .trash, "⌘⌫ is Move to Trash")
        check(
            LineKey.matching(keyCode: deleteKey, modifiers: []) == nil
                && LineKey.matching(keyCode: deleteKey, modifiers: [.shift]) == nil,
            "Delete on its own never trashes, as in Finder")

        // Line keys apply only when they have something to act on; otherwise the key passes through.
        let keys = ScreenshotStore(configuration: Configuration(), monitoring: false)
        check(!keys.canPerform(.selectAll), "Select all needs screenshots")
        keys.loadPreview(all)
        check(keys.canPerform(.selectAll), "Select all applies to a line with screenshots")
        check(
            !keys.canPerform(.trash) && !keys.canPerform(.copy) && !keys.canPerform(.quickLook),
            "Without a hovered or selected screenshot, ⌘⌫, ⌘C, and Space are left alone")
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
        keys.clearSelection()
        keys.beginSearch()
        keys.query = "no screenshot is called this"
        check(
            keys.visibleShots.isEmpty && !keys.canPerform(.selectAll),
            "⌘A is left alone when the search matches nothing")
        keys.endSearch()

        // ⇧-click works as in Finder: the anchor stays, and each ⇧-click replaces the last range.
        let range = ScreenshotStore(configuration: Configuration(), monitoring: false)
        range.loadPreview(all)
        let ids = range.visibleShots.map(\.url)
        range.select(range.visibleShots[0], extend: false)
        range.select(range.visibleShots[3], extend: true)
        check(range.selection == Set(ids[0...3]), "⇧-click selects from the anchor to the screenshot")
        range.select(range.visibleShots[1], extend: true)
        check(range.selection == Set(ids[0...1]), "A second ⇧-click shrinks the range")
        range.clearSelection()
        range.select(range.visibleShots[0], extend: false)
        range.select(range.visibleShots[3], extend: false)
        range.select(range.visibleShots[2], extend: true)
        check(
            range.selection == [ids[0], ids[2], ids[3]],
            "⌘-click starts a new range and keeps what was selected before")

        // The line folds away unless something is using it. A search left behind no longer counts.
        func blocked(searching: Bool = false, lineIsKey: Bool = false, quickLook: Bool = false) -> Bool {
            AppController.hideBlocked(
                choosingFolder: false, sharing: false, quickLook: quickLook, revealedByShortcut: false,
                searching: searching, lineIsKey: lineIsKey)
        }
        check(blocked(searching: true, lineIsKey: true), "A search in use keeps the line out")
        check(!blocked(searching: true, lineIsKey: false), "A search left behind lets the line hide")
        check(blocked(quickLook: true) && !blocked(), "Quick Look keeps the line out")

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

        // Settings choices: each named step writes values that read back as the same step and
        // survive sanitizing, and values saved by older versions show the nearest step.
        func roundTrips<Step: SettingStep>(_ type: Step.Type) -> Bool {
            Step.allCases.allSatisfy { step in
                var configuration = Configuration()
                step.apply(to: &configuration)
                configuration.sanitize()
                return Step.current(in: configuration) == step
            }
        }
        check(
            roundTrips(ImageSizeStep.self) && roundTrips(DepthStep.self) && roundTrips(HideStep.self)
                && roundTrips(HoverAreaStep.self) && roundTrips(LineWidthStep.self)
                && roundTrips(MenuBarGapStep.self) && roundTrips(ShotLimitStep.self),
            "Every Settings step reads back as itself")
        var legacy = Configuration()
        legacy.imageHeight = 130
        legacy.shadow = 0.05
        legacy.hideDelay = 1.1
        legacy.shelfWidth = 1240
        check(
            ImageSizeStep.current(in: legacy) == .large && DepthStep.current(in: legacy) == .flat
                && HideStep.current(in: legacy) == .afterMoment
                && LineWidthStep.current(in: legacy) == .centered,
            "Values from the old sliders show the nearest step")
        var hiding = Configuration()
        hiding.hideDelay = 1.7
        HideStep.never.apply(to: &hiding)
        check(
            !hiding.autoHide && hiding.hideDelay == 1.7 && HideStep.current(in: hiding) == .never,
            "Never hiding keeps the saved delay for when hiding is turned back on")
        var look = Configuration()
        check(look.matchingPreset == .minimal, "The default look is Minimal")
        look.apply(.classic)
        check(look.matchingPreset == .classic && look.cornerRadius == 0, "Original squares the corners")
        look.setFrame(.rim)
        check(
            look.cornerRadius == 10 && look.matchingPreset == nil,
            "A rounded frame after Original is rounded")
        look.railOpacity = 0
        look.setRail(.straight)
        check(look.railOpacity == 0.85, "Choosing a visible line makes it visible")
        var limits = Configuration()
        limits.maximumShots = 80
        check(ShotLimitStep.current(in: limits) == .sixty, "An old limit shows the nearest choice")

        // Motion: only screenshots that just arrived, or came back from the Trash, hang up.
        let now = Date()
        func made(_ name: String, secondsAgo: TimeInterval) -> Shot {
            let date = now.addingTimeInterval(-secondsAgo)
            return Shot(url: folder.appendingPathComponent(name), date: date, modified: date, fileSize: 1)
        }
        let old = made("old.png", secondsAgo: 3600)
        let fresh = made("fresh.png", secondsAgo: 2)
        let revealed = made("revealed.png", secondsAgo: 7200)
        let putBack = made("back.png", secondsAgo: 9000)
        check(
            ScreenshotStore.arrivals(
                old: [old], new: [fresh, old, revealed, putBack], returning: [putBack.url], now: now)
                == [fresh.url, putBack.url],
            "New and put-back screenshots arrive; ones revealed by the limit don't")
        check(
            ScreenshotStore.arrivals(old: [fresh, old], new: [fresh, old], returning: [], now: now).isEmpty,
            "Screenshots already on the line never arrive again")

        // Settings window: the header fits its screenshots, and the window fits its content.
        let base = Configuration()
        let empty = SettingsLayout.headerHeight(for: base, imageHeights: [], width: 680)
        let landscape = SettingsLayout.headerHeight(for: base, imageHeights: [89, 89, 89, 89], width: 680)
        let portrait = SettingsLayout.headerHeight(for: base, imageHeights: [104, 60], width: 680)
        var large = base
        ImageSizeStep.large.apply(to: &large)
        let bigger = SettingsLayout.headerHeight(for: large, imageHeights: [144, 144, 144, 144], width: 680)
        check(
            empty == SettingsLayout.minimumHeaderHeight && landscape <= portrait && portrait <= bigger
                && bigger <= SettingsLayout.maximumHeaderHeight,
            "The header grows with its tallest screenshot, within its limits")
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let window = NSRect(x: 200, y: 100, width: 680, height: 700)
        let shorter = SettingsWindowSizing.frame(
            fitting: 500, in: window, minimumHeight: 420, visible: visible)
        check(shorter.maxY == window.maxY && shorter.height == 500, "Fitting keeps the top edge in place")
        let floor = SettingsWindowSizing.frame(fitting: 200, in: window, minimumHeight: 420, visible: visible)
        check(floor.height == 420, "The window never shrinks below its minimum")
        let tall = SettingsWindowSizing.frame(fitting: 2000, in: window, minimumHeight: 420, visible: visible)
        check(
            tall.height == visible.height && tall.minY >= visible.minY && tall.maxY <= visible.maxY,
            "A tall tab is capped at the screen and stays on it")
        return count
    }
}

/// A stand-in text recognizer that records how often and how concurrently it is called.
final class RecognizerProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private var total = 0
    private var peak = 0
    var calls: Int { lock.withLock { total } }
    var peakConcurrency: Int { lock.withLock { peak } }

    func read(_ shot: Shot) -> String? {
        lock.withLock {
            total += 1
            active += 1
            peak = max(peak, active)
        }
        Thread.sleep(forTimeInterval: 0.02)
        lock.withLock { active -= 1 }
        return "probe \(shot.url.lastPathComponent)"
    }
}

/// A thread-safe call counter for checks that run work on the main queue.
final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

/// Records the sounds a store asks for, in order.
@MainActor
final class SoundLog {
    private(set) var played: [LineSound] = []
    func record(_ sound: LineSound) { played.append(sound) }
}
