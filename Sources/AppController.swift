import AppKit
import Combine
import CoreServices
import Quartz
import ServiceManagement
import SwiftUI
import os

final class ShelfPanel: NSPanel {
    let previewAreas = NSHashTable<PreviewHitArea.Area>.weakObjects()
    var previewLayoutChanged: (() -> Void)?
    var previewOnlyFocus = false
    var reverseHorizontalScrolling = false

    func screenshot(at screenPoint: NSPoint) -> Shot? {
        guard frame.contains(screenPoint),
              NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0) == windowNumber
        else { return nil }
        let point = convertPoint(fromScreen: screenPoint)
        return previewAreas.allObjects.first { $0.containsPointer(point, from: nil) }?.shot
    }

    private func handleScroll(_ event: NSEvent) {
        guard reverseHorizontalScrolling, event.type == .scrollWheel,
              !event.modifierFlags.contains(.control),
              abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY), event.scrollingDeltaX != 0,
              let contentView,
              let hit = contentView.hitTest(contentView.convert(event.locationInWindow, from: nil)),
              let scroll = (hit as? NSScrollView) ?? hit.enclosingScrollView,
              let document = scroll.documentView, document.frame.width > scroll.contentSize.width
        else {
            super.sendEvent(event)
            return
        }
        let clip = scroll.contentView
        var bounds = clip.bounds
        // AppKit already applies the system direction to the delta, including momentum events.
        bounds.origin.x += event.scrollingDeltaX * (event.hasPreciseScrollingDeltas ? 1 : scroll.horizontalLineScroll)
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
    }

    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .rightMouseDown].contains(event.type) {
            previewOnlyFocus = false
            if !isKeyWindow { makeKey() }
        }
        handleScroll(event)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
final class FirstClickView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Collapses a burst of signals into one main-thread action per run loop turn. Mouse monitors fire
/// for every pointer movement anywhere on screen, often hundreds of times a second; the pointer
/// check needs to run once for the latest position, not once per event. `signal()` is safe from any
/// thread and allocates nothing while an action is already pending.
final class PointerCoalescer: Sendable {
    private let pending = OSAllocatedUnfairLock(initialState: false)
    private let action: @MainActor @Sendable () -> Void

    init(_ action: @escaping @MainActor @Sendable () -> Void) {
        self.action = action
    }

    func signal() {
        let schedule = pending.withLock { pending -> Bool in
            guard !pending else { return false }
            pending = true
            return true
        }
        guard schedule else { return }
        DispatchQueue.main.async { [self] in
            // Clear first, so movement during the action schedules one more check.
            pending.withLock { $0 = false }
            MainActor.assumeIsolated { action() }
        }
    }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let preferences = Preferences()
    lazy var store: ScreenshotStore = {
        let store = ScreenshotStore(configuration: preferences.configuration)
        store.playSound = { LineSoundPlayer.shared.play($0) }
        return store
    }()
    let state = LineState()
    /// First accessed at did-finish-launching, after Kodi has set its accessory activation policy.
    private lazy var panel = AppController.makePanel()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    /// The Settings tab to reopen on, and whether the window has been placed on screen yet.
    private var settingsTab: SettingsTab = .appearance
    private var settingsPlaced = false
    private var subscription: AnyCancellable?
    private var undoLayoutSubscription: AnyCancellable?
    private var hiddenWork: DispatchWorkItem?
    private var hoverWork: DispatchWorkItem?
    private var hoverDisplayID: String?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var hoverFallback: Timer?
    private lazy var pointerUpdates = PointerCoalescer { [weak self] in self?.updatePointer() }
    private var progress: CGFloat = 0
    // Keeps preview data refreshed without pinning the desktop clothesline open.
    private var settingsOpen = false
    private var choosingFolder = false
    private var hoverSuppressed = false
    private var animationGeneration = 0
    // Keep the open panel anchored until another display receives a deliberate reveal.
    private var revealedDisplayID: String?
    private let quickLook = QuickLookController()
    private let sharing = ShareController()
    private var globalShortcutIDs: [GlobalShortcut: UInt32] = [:]
    let shortcutStatus = ShortcutStatus()
    private var keyMonitor: Any?
    private var hoverSpaceID: UInt32?
    private var hoverPreviewTimer: Timer?
    /// A line shown with the keyboard shortcut stays down until the pointer visits it, or briefly.
    private var revealedByShortcut = false
    private var shortcutRevealWork: DispatchWorkItem?
    private var screen: NSScreen? {
        let setting = preferences.configuration.screenID
        let id = setting == Configuration.pointerDisplay ? revealedDisplayID : setting
        return NSScreen.screens.first { $0.kodiID == id } ?? NSScreen.screens.first
    }
    private var lineFrame: CGRect? {
        screen.map { lineFrame(on: $0) }
    }
    private var lineIsOpenHere: Bool {
        state.expanded && panel.isVisible && panel.isOnActiveSpace
    }
    private func lineFrame(on screen: NSScreen) -> CGRect {
        ClotheslineGeometry.frame(in: screen.visibleFrame, configuration: preferences.configuration,
                                  showingUndo: store.undoNotice != nil)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        for application in NSRunningApplication.runningApplications(withBundleIdentifier: "local.kodi")
        where application.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            application.terminate()
        }
        let hosting = FirstClickView(
            rootView: ShelfView(
                preferences: preferences, store: store, state: state,
                actions: ShelfActions(
                    settings: showSettings, fold: hideFromMenu, chooseFolder: chooseFolder,
                    interaction: { [weak self] _ in self?.updatePointer() },
                    search: { [weak self] in self?.beginSearch() },
                    share: { [weak self] shots in self?.share(shots) },
                    quickLook: { [weak self] shot in self?.showQuickLook(from: shot) })))
        hosting.sizingOptions = []
        panel.previewLayoutChanged = { [pointerUpdates] in pointerUpdates.signal() }
        panel.contentView = hosting
        panel.delegate = self
        if let iconURL = Bundle.main.url(forResource: "Kodi", withExtension: "icns"),
            let icon = NSImage(contentsOf: iconURL)
        {
            NSApplication.shared.applicationIconImage = icon
        }
        refreshApplicationRegistration()
        makeMenu()
        subscription = preferences.changes.dropFirst().debounce(
            for: .milliseconds(80), scheduler: RunLoop.main
        )
        .sink { [weak self] _ in self?.applyConfiguration() }
        undoLayoutSubscription = store.$undoNotice.map { $0 != nil }.removeDuplicates().dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.place()
                self?.updatePointer()
            }
        installKeyMonitor()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activeSpaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        applyConfiguration()
        installHoverMonitoring()
        setExpanded(!preferences.configuration.startFolded, animated: false)
    }

    private func refreshApplicationRegistration() {
        // Refresh this app once per build so Finder notices updated icon resources.
        let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let key = "kodi.finderIcon.registeredBuild"
        guard !version.isEmpty, UserDefaults.standard.string(forKey: key) != version else { return }
        let result = LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
        if result == noErr {
            UserDefaults.standard.set(version, forKey: key)
        } else {
            Log.app.error("Launch Services registration refresh failed: \(result, privacy: .public)")
        }
    }

    private static func makePanel() -> ShelfPanel {
        let panel = ShelfPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        panel.title = "Kodi Clothesline"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        // Hover can reveal the panel while another app owns the active full-screen Space.
        panel.collectionBehavior = [.canJoinAllApplications, .moveToActiveSpace, .fullScreenAuxiliary, .stationary]
        return panel
    }

    private func makeMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let icon = NSApp.applicationIconImage?.copy() as? NSImage {
            icon.size = NSSize(width: 18, height: 18)
            item.button?.image = icon
        } else {
            item.button?.title = "Kodi"
        }
        item.button?.setAccessibilityLabel("Kodi")
        item.button?.toolTip = "Kodi · Click for clothesline controls"
        let menu = NSMenu()
        menu.delegate = self
        populate(menu)
        item.menu = menu
        statusItem = item
    }

    /// The menu is rebuilt each time it opens, so checkmarks always reflect the current settings.
    /// A shortcut another app held earlier may be free now, so registration is retried first.
    func menuNeedsUpdate(_ menu: NSMenu) {
        registerGlobalShortcuts()
        populate(menu)
    }

    private func populate(_ menu: NSMenu) {
        menu.removeAllItems()
        let configuration = preferences.configuration
        @discardableResult
        func add(
            _ title: String, _ selector: Selector, _ key: String = "", checked: NSControl.StateValue = .off,
            to target: NSMenu? = nil
        ) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            item.target = self
            item.state = checked
            (target ?? menu).addItem(item)
            return item
        }
        let toggleItem = add(lineIsOpenHere ? "Hide clothesline" : "Show clothesline", #selector(toggle), "k")
        let searchItem = add("Search screenshots…", #selector(searchAction), "f")
        // Show ⌃⌥ only for shortcuts that are registered; a taken one would do nothing from other apps.
        let anywhere: NSEvent.ModifierFlags = [.control, .option]
        if globalShortcutIDs[.toggleLine] != nil { toggleItem.keyEquivalentModifierMask = anywhere }
        if globalShortcutIDs[.search] != nil { searchItem.keyEquivalentModifierMask = anywhere }
        if store.canUndo {
            add("Undo Move to Trash", #selector(undoAction))
        }
        add("Refresh screenshots", #selector(refreshAction), "r")
        menu.addItem(.sectionHeader(title: "Screenshots"))
        add("Choose screenshot folder…", #selector(folderAction))
        add("Open screenshot folder", #selector(openFolderAction))
        menu.addItem(.sectionHeader(title: "Clothesline"))
        add(
            "Reveal on hover", #selector(toggleRevealOnHover),
            checked: configuration.revealOnHover ? .on : .off)
        add("Hide automatically", #selector(toggleAutoHide), checked: configuration.autoHide ? .on : .off)
        add("Keep above windows", #selector(toggleKeepOnTop), checked: configuration.keepOnTop ? .on : .off)
        let look = NSMenuItem(title: "Look", action: nil, keyEquivalent: "")
        let lookMenu = NSMenu(title: "Look")
        for preset in AppearancePreset.allCases {
            let item = add(preset.title, #selector(applyPresetAction(_:)), to: lookMenu)
            item.representedObject = preset.rawValue
        }
        look.submenu = lookMenu
        menu.addItem(look)
        let click = NSMenuItem(title: "When clicking a screenshot", action: nil, keyEquivalent: "")
        let clickMenu = NSMenu(title: "When clicking a screenshot")
        for action in ClickAction.allCases {
            let item = add(
                action.title, #selector(setClickAction(_:)),
                checked: configuration.clickAction == action ? .on : .off, to: clickMenu)
            item.representedObject = action.rawValue
        }
        click.submenu = clickMenu
        menu.addItem(click)
        menu.addItem(.separator())
        add("Keyboard shortcuts", #selector(toggleGlobalShortcuts), checked: configuration.globalShortcuts ? .on : .off)
        if configuration.globalShortcuts, !shortcutStatus.unavailable.isEmpty {
            let symbols = shortcutStatus.unavailable.map(\.combination.symbols).joined(separator: ", ")
            let note = NSMenuItem(title: "\(symbols) in use by another app", action: nil, keyEquivalent: "")
            note.isEnabled = false
            note.toolTip =
                "Quit the other app or change its shortcut. Kodi tries again each time you open this menu."
            menu.addItem(note)
        }
        add("Open at login", #selector(toggleOpenAtLogin), checked: loginState)
        add("Settings…", #selector(settingsAction), ",")
        menu.addItem(.separator())
        add("Quit Kodi", #selector(quit), "q")
    }

    private var loginState: NSControl.StateValue {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .mixed
        default: return .off
        }
    }

    @objc private func toggleRevealOnHover() { preferences.configuration.revealOnHover.toggle() }
    @objc private func toggleAutoHide() { preferences.configuration.autoHide.toggle() }
    @objc private func toggleKeepOnTop() { preferences.configuration.keepOnTop.toggle() }
    @objc private func toggleGlobalShortcuts() { preferences.configuration.globalShortcuts.toggle() }
    @objc private func searchAction() { beginSearch() }
    @objc private func undoAction() { store.undoTrash() }
    @objc private func applyPresetAction(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let preset = AppearancePreset(rawValue: name)
        else { return }
        preferences.configuration.apply(preset)
    }
    @objc private func setClickAction(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let action = ClickAction(rawValue: name)
        else { return }
        preferences.configuration.clickAction = action
    }
    @objc private func toggleOpenAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            Log.app.error("Could not change Open at login: \(error.localizedDescription, privacy: .private)")
            let alert = NSAlert()
            alert.messageText = "Couldn’t change Open at login"
            alert.informativeText =
                "\(error.localizedDescription)\n\nMove Kodi.app to Applications and try again."
            alert.runModal()
        }
    }

    private func installHoverMonitoring() {
        let events: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .leftMouseUp, .scrollWheel,
        ]
        // Mouse-only monitoring does not request keyboard monitoring or Accessibility access.
        let pointerUpdates = pointerUpdates
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { _ in pointerUpdates.signal() }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { event in
            pointerUpdates.signal()
            return event
        }
        if globalMonitor == nil {
            hoverFallback = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { _ in
                pointerUpdates.signal()
            }
        }
    }

    private func pointerDisplay(at point: CGPoint) -> NSScreen? {
        ClotheslineGeometry.displayUnderPointer(point, in: NSScreen.screens) { $0.frame }
    }

    private func revealDisplay(at point: CGPoint) -> NSScreen? {
        let configuration = preferences.configuration
        let followsPointer = configuration.screenID == Configuration.pointerDisplay
        guard let screen = followsPointer && configuration.revealOnHover ? pointerDisplay(at: point) : screen
        else { return nil }
        let zone = ClotheslineGeometry.menuBarZone(
            screen: screen.frame, visibleScreen: screen.visibleFrame, leftArea: screen.auxiliaryTopLeftArea,
            rightArea: screen.auxiliaryTopRightArea, widthScale: configuration.hoverWidthScale)
        if zone.contains(point) { return screen }
        if configuration.revealOnIconHover, let button = statusItem?.button, let window = button.window {
            if window.convertToScreen(button.convert(button.bounds, to: nil)).contains(point) { return screen }
        }
        return nil
    }

    private func updatePointer() {
        let pointer = NSEvent.mouseLocation
        updateHoverPreview()
        let target = revealDisplay(at: pointer)
        if target == nil { hoverSuppressed = false }
        if state.expanded, let screen {
            let frame = lineFrame(on: screen)
            if revealedByShortcut, frame.contains(pointer) {
                revealedByShortcut = false
                shortcutRevealWork?.cancel()
                shortcutRevealWork = nil
            }
            if ClotheslineGeometry.shouldStayOpen(
                pointer: pointer, line: frame, screen: screen.frame)
                || target != nil
            {
                hiddenWork?.cancel()
                hiddenWork = nil
            } else {
                scheduleHideIfNeeded()
            }
        }
        guard let target, target.kodiID != screen?.kodiID || !lineIsOpenHere,
              preferences.configuration.revealOnHover, !hoverSuppressed, NSEvent.pressedMouseButtons == 0
        else {
            cancelHover()
            return
        }
        let id = target.kodiID
        guard hoverDisplayID != id else { return }
        cancelHover()
        hoverDisplayID = id
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.hoverDisplayID == id else { return }
            self.cancelHover()
            guard self.revealDisplay(at: NSEvent.mouseLocation)?.kodiID == id, NSEvent.pressedMouseButtons == 0,
                  !self.hoverSuppressed, self.preferences.configuration.revealOnHover else { return }
            self.setExpanded(true)
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func cancelHover() {
        hoverWork?.cancel()
        hoverWork = nil
        hoverDisplayID = nil
    }

    private func applyConfiguration() {
        panel.reverseHorizontalScrolling = preferences.configuration.reverseHorizontalScrolling
        store.configure(preferences.configuration)
        panel.level =
            preferences.configuration.keepOnTop
            ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        place()
        registerGlobalShortcuts()
        hiddenWork?.cancel()
        hiddenWork = nil
        cancelHover()
        updatePointer()
    }
    @objc private func screenChanged() {
        cancelHover()
        if !NSScreen.screens.contains(where: { $0.kodiID == revealedDisplayID }) {
            revealedDisplayID = pointerDisplay(at: NSEvent.mouseLocation)?.kodiID
        }
        place()
        updatePointer()
    }
    @objc private func activeSpaceChanged() {
        // Swiping between full-screen apps need not produce a mouse-moved event.
        cancelHover()
        hiddenWork?.cancel()
        hiddenWork = nil
        place()
        if state.expanded, !lineIsOpenHere {
            if preferences.configuration.autoHide {
                // Leave the previous Space immediately. Hover in the new one gets a fresh dwell.
                setExpanded(false, animated: false)
            } else {
                presentPanel()
            }
        }
        updatePointer()
    }
    private func place() {
        guard let frame = lineFrame else { return }
        let height = frame.height * progress
        state.fullHeight = frame.height
        state.visibleHeight = height
        // Reveal inside the area below the menu bar, with nothing drawn onto a display above it.
        panel.setFrame(
            NSRect(x: frame.minX, y: frame.maxY - max(1, height), width: frame.width, height: max(1, height)),
            display: true)
    }
    @objc private func toggle() { lineIsOpenHere ? hideFromMenu() : setExpanded(true) }
    private func hideFromMenu() {
        hoverSuppressed = true
        setExpanded(false)
    }
    @objc private func settingsAction() { showSettings() }
    @objc private func folderAction() { chooseFolder() }
    @objc private func openFolderAction() { NSWorkspace.shared.open(store.folder) }
    @objc private func refreshAction() { store.reload() }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    private func presentPanel() {
        // A panel still ordered into a previous Space needs a new order-in on this one.
        if panel.isVisible, !panel.isOnActiveSpace { panel.orderOut(nil) }
        panel.orderFrontRegardless()
    }

    func setExpanded(_ expanded: Bool, animated: Bool = true) {
        hiddenWork?.cancel()
        hiddenWork = nil
        cancelHover()
        if expanded, preferences.configuration.screenID == Configuration.pointerDisplay {
            revealedDisplayID = pointerDisplay(at: NSEvent.mouseLocation)?.kodiID
            place()
        }
        animationGeneration += 1
        let generation = animationGeneration
        let previous = progress
        let target: CGFloat = expanded ? 1 : 0
        state.expanded = expanded
        state.transitioning = true
        releaseHoverPreview()
        if !expanded {
            store.endSearch()
            store.clearSelection()
            revealedByShortcut = false
            shortcutRevealWork?.cancel()
            shortcutRevealWork = nil
        }
        store.setVisible(expanded || settingsOpen)
        if expanded {
            panel.ignoresMouseEvents = false
            presentPanel()
        } else {
            panel.ignoresMouseEvents = true
        }
        let animate =
            animated && preferences.configuration.animate
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animate && abs(previous - target) > 0.001 {
            let started = ProcessInfo.processInfo.systemUptime
            Task { @MainActor [weak self] in
                guard let self else { return }
                while self.animationGeneration == generation {
                    let t = min(1, (ProcessInfo.processInfo.systemUptime - started) / 0.32)
                    let eased = t * t * (3 - 2 * t)
                    self.progress = previous + (target - previous) * eased
                    self.place()
                    if t >= 1 {
                        self.finishTransition(expanded)
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
        } else {
            progress = target
            place()
            finishTransition(expanded)
        }
    }
    private func finishTransition(_ expanded: Bool) {
        state.transitioning = false
        updateHoverPreview()
        if !expanded { panel.orderOut(nil) } else { scheduleHideIfNeeded() }
    }
    /// Reasons the line stays down after the pointer leaves it. Checked when a hide is scheduled and
    /// again when it fires, so a reason that appears in between, such as Quick Look opening, counts.
    private var hideBlocked: Bool {
        Self.hideBlocked(
            choosingFolder: choosingFolder, sharing: sharing.isOpen, quickLook: quickLook.isVisible,
            revealedByShortcut: revealedByShortcut, searching: store.searchActive, lineIsKey: panel.isKeyWindow)
    }

    nonisolated static func hideBlocked(
        choosingFolder: Bool, sharing: Bool, quickLook: Bool, revealedByShortcut: Bool, searching: Bool,
        lineIsKey: Bool
    ) -> Bool {
        choosingFolder || sharing || quickLook || revealedByShortcut
            // A search holds the line only while it is in use. One left behind when you click into
            // another app keeps its text for next time, but no longer keeps the line out.
            || (searching && lineIsKey)
    }

    private func scheduleHideIfNeeded() {
        guard hiddenWork == nil, preferences.configuration.autoHide, state.expanded, !hideBlocked,
            let screen, let frame = lineFrame
        else { return }
        let point = NSEvent.mouseLocation
        guard
            !ClotheslineGeometry.shouldStayOpen(
                pointer: point, line: frame, screen: screen.frame),
            revealDisplay(at: point) == nil
        else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hiddenWork = nil
            guard !self.hideBlocked else { return }
            if NSEvent.pressedMouseButtons != 0 || RunLoop.current.currentMode == .eventTracking {
                self.scheduleHideIfNeeded()
                return
            }
            // Recheck the current pointer position; it may have returned without another delivered event.
            guard let display = self.screen, let line = self.lineFrame,
                !ClotheslineGeometry.shouldStayOpen(
                    pointer: NSEvent.mouseLocation, line: line, screen: display.frame),
                self.revealDisplay(at: NSEvent.mouseLocation) == nil
            else { return }
            self.setExpanded(false)
        }
        hiddenWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + preferences.configuration.hideDelay, execute: work)
    }

    func showSettings() {
        registerGlobalShortcuts()
        hiddenWork?.cancel()
        hiddenWork = nil
        settingsOpen = true
        store.setVisible(true)
        hideFromMenu()
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 680, height: 720),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            // The title stays for Mission Control and VoiceOver; the content runs under a clear title
            // bar so the live line and the floating tab bar fill the top of the window.
            window.title = "Kodi Settings"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.minSize = NSSize(width: SettingsLayout.minimumWidth, height: SettingsLayout.minimumHeight)
            window.isReleasedWhenClosed = false
            window.delegate = self
            settingsWindow = window
        }
        if let window = settingsWindow, !window.isVisible {
            // A fresh view each time the window opens, so its screenshots hang up again. The tab is kept.
            let hosting = NSHostingView(
                rootView: SettingsView(
                    preferences: preferences, store: store, lineState: state, shortcuts: shortcutStatus,
                    tab: settingsTab, chooseFolder: chooseFolder,
                    toggleClothesline: { [weak self] in self?.toggle() },
                    retryShortcuts: { [weak self] in self?.registerGlobalShortcuts() },
                    fitHeight: { [weak self] height, animated in
                        self?.fitSettings(to: height, animated: animated)
                    },
                    tabChanged: { [weak self] in self?.settingsTab = $0 }))
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            // Centered once it has fitted its content; until then, centered as it is.
            if !settingsPlaced { window.center() }
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
    /// Grows or shrinks the Settings window to fit its content, keeping its top edge in place.
    private func fitSettings(to height: CGFloat, animated: Bool) {
        guard let window = settingsWindow else { return }
        let frame = SettingsWindowSizing.frame(
            fitting: height, in: window.frame, minimumHeight: window.minSize.height,
            visible: (window.screen ?? NSScreen.main)?.visibleFrame)
        guard frame != window.frame else { return }
        if animated && window.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                window.animator().setFrame(frame, display: true)
            }
        } else {
            window.setFrame(frame, display: window.isVisible)
        }
        if !settingsPlaced {
            settingsPlaced = true
            window.center()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if notification.object as? NSWindow === panel { pointerUpdates.signal() }
    }

    func windowDidResignKey(_ notification: Notification) {
        // Clicking elsewhere closes an empty search. Either way the line may now tuck away.
        guard let window = notification.object as? NSWindow, window === panel else { return }
        panel.previewOnlyFocus = false
        if store.query.isEmpty { store.endSearch() }
        pointerUpdates.signal()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        settingsOpen = false
        store.setVisible(state.expanded)
        updatePointer()
    }
    func chooseFolder() {
        hiddenWork?.cancel()
        hiddenWork = nil
        choosingFolder = true
        let picker = NSOpenPanel()
        picker.title = "Choose your screenshot folder"
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.allowsMultipleSelection = false
        picker.directoryURL = store.folder
        NSApplication.shared.activate(ignoringOtherApps: true)
        if picker.runModal() == .OK, let url = picker.url {
            preferences.configuration.customFolder = url.path
            store.configure(preferences.configuration)
        }
        choosingFolder = false
        updatePointer()
    }
    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(
            self, name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        hoverPreviewTimer?.invalidate()
        HotKeyCenter.shared.unregisterAll()
        store.shutdown()
        animationGeneration += 1
        hoverFallback?.invalidate()
        hiddenWork?.cancel()
        hoverWork?.cancel()
    }

    // MARK: Search, Quick Look, and Share

    private func toggleFromShortcut() {
        if lineIsOpenHere {
            hideFromMenu()
            return
        }
        hoverSuppressed = false
        revealedByShortcut = true
        setExpanded(true)
        shortcutRevealWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.shortcutRevealWork = nil
            self.revealedByShortcut = false
            self.scheduleHideIfNeeded()
        }
        shortcutRevealWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    func beginSearch() {
        hoverSuppressed = false
        if !lineIsOpenHere { setExpanded(true) }
        store.beginSearch()
        // The panel never activates Kodi, but it can take the keyboard for the search field.
        panel.previewOnlyFocus = false
        panel.makeKey()
    }

    /// Quick Look opens at `shot` and can page through the selection, or the whole line. Only files
    /// that are unchanged since the scan are previewed; a changed `shot` shows an error instead.
    private func showQuickLook(from shot: Shot?) {
        if quickLook.isVisible {
            quickLook.close()
            return
        }
        if let shot, store.verified([shot]).isEmpty { return }
        let useSelection = !store.selection.isEmpty && (shot.map { store.selection.contains($0.url) } ?? true)
        let candidates = useSelection ? store.selectedShots : store.visibleShots
        // Neighbors are only for paging, so a changed one is left out without interrupting the preview.
        let list = store.verified(candidates, reportingSkipped: false)
        guard !list.isEmpty else { return }
        let index = shot.flatMap { target in list.firstIndex { $0.url == target.url } } ?? 0
        quickLook.open(list.map(\.url), index: index)
    }

    /// Shares only files that are unchanged since the scan, so a file swapped for a symlink or other
    /// content after it was displayed is never sent to AirDrop, Mail, or Messages.
    private func share(_ shots: [Shot]) {
        let verified = store.verified(shots)
        guard !verified.isEmpty else { return }
        hiddenWork?.cancel()
        hiddenWork = nil
        sharing.share(verified.map(\.url), at: NSEvent.mouseLocation)
    }

    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            if let shared = QLPreviewPanel.shared() { quickLook.attach(shared) }
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            if let shared = QLPreviewPanel.shared() { quickLook.detach(shared) }
        }
    }

    // MARK: Keyboard shortcuts

    /// Registers each enabled global shortcut that is not registered yet, or removes them all when
    /// turned off. Safe to call often: a shortcut another app held earlier is retried, a registered
    /// one is left alone, and `shortcutStatus` always names the ones that are unavailable.
    private func registerGlobalShortcuts() {
        guard preferences.configuration.globalShortcuts else {
            for identifier in globalShortcutIDs.values { HotKeyCenter.shared.unregister(identifier) }
            globalShortcutIDs = [:]
            if !shortcutStatus.unavailable.isEmpty { shortcutStatus.unavailable = [] }
            return
        }
        for shortcut in GlobalShortcut.allCases where globalShortcutIDs[shortcut] == nil {
            let combination = shortcut.combination
            globalShortcutIDs[shortcut] = HotKeyCenter.shared.register(
                keyCode: combination.keyCode, modifiers: combination.modifiers
            ) { [weak self] in self?.performGlobalShortcut(shortcut) }
        }
        let unavailable = GlobalShortcut.allCases.filter { globalShortcutIDs[$0] == nil }
        guard unavailable != shortcutStatus.unavailable else { return }
        for shortcut in unavailable where !shortcutStatus.unavailable.contains(shortcut) {
            Log.shortcuts.notice(
                "\(shortcut.combination.symbols, privacy: .public) is in use by another app")
        }
        shortcutStatus.unavailable = unavailable
    }

    private func performGlobalShortcut(_ shortcut: GlobalShortcut) {
        switch shortcut {
        case .toggleLine: toggleFromShortcut()
        case .search: beginSearch()
        }
    }

    private var hoverPreviewShot: Shot? {
        guard state.expanded, !state.transitioning, panel.isVisible, panel.isOnActiveSpace,
              !panel.ignoresMouseEvents, !quickLook.isVisible, !sharing.isOpen, !choosingFolder,
              NSApp.modalWindow == nil, !(NSApp.keyWindow?.firstResponder is NSText),
              NSEvent.pressedMouseButtons == 0,
              RunLoop.current.currentMode != .eventTracking
        else { return nil }
        return panel.screenshot(at: NSEvent.mouseLocation)
    }

    private func releaseHoverPreview() {
        hoverPreviewTimer?.invalidate()
        hoverPreviewTimer = nil
        if let hoverSpaceID { HotKeyCenter.shared.unregister(hoverSpaceID) }
        hoverSpaceID = nil
        if panel.previewOnlyFocus {
            panel.previewOnlyFocus = false
            if panel.isKeyWindow {
                // Ordering out releases the nonactivating panel's keyboard focus back to the
                // previous app. Keep the shelf visible if it is still expanded.
                let keepVisible = state.expanded && panel.isOnActiveSpace
                panel.orderOut(nil)
                if keepVisible { presentPanel() }
            }
        }
    }

    private func updateHoverPreview() {
        guard !panel.isKeyWindow || panel.previewOnlyFocus, hoverPreviewShot != nil else {
            releaseHoverPreview()
            return
        }
        guard hoverSpaceID == nil, !panel.previewOnlyFocus else { return }
        let space = KeyCombination.quickLook
        hoverSpaceID = HotKeyCenter.shared.register(keyCode: space.keyCode, modifiers: []) { [weak self] in
            guard let self else { return }
            let shot = self.hoverPreviewShot
            self.releaseHoverPreview()
            guard let shot else { return }
            self.panel.makeKey()
            self.showQuickLook(from: shot)
        }
        if hoverSpaceID == nil {
            // Some macOS configurations refuse an unmodified hot key. Borrow focus for
            // Quick Look only until the pointer leaves, or a click chooses the shelf.
            panel.previewOnlyFocus = true
            panel.makeKey()
        }
        // A different window can cover a stationary pointer without a mouse event.
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHoverPreview() }
        }
        hoverPreviewTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Handles keys delivered directly to the shelf, including temporary Quick Look focus.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handleLineKey(event) ?? false }
            return handled ? nil : event
        }
    }

    /// Returns true when the event was a line key that Kodi consumed.
    private func handleLineKey(_ event: NSEvent) -> Bool {
        guard event.window === panel, panel.isKeyWindow, state.expanded, !state.transitioning,
            !(panel.firstResponder is NSText),
            let key = LineKey.matching(keyCode: Int(event.keyCode), modifiers: event.modifierFlags),
            !panel.previewOnlyFocus || key == .quickLook
        else { return false }
        if key == .quickLook, let shot = hoverPreviewShot {
            if !event.isARepeat { showQuickLook(from: shot) }
            return true
        }
        guard !panel.previewOnlyFocus, store.canPerform(key) else { return false }
        // Holding a key down must not trash or copy one screenshot after another.
        if !event.isARepeat { performLineKey(key) }
        return true
    }

    private func performLineKey(_ key: LineKey) {
        switch key {
        case .quickLook:
            showQuickLook(from: store.hoveredShot ?? store.selectedShots.first)
        case .trash:
            store.trash(store.keyboardTargets)
        case .copy:
            store.copy(store.keyboardTargets)
        case .undo:
            store.undoTrash()
        case .selectAll:
            store.selectAll()
        case .escape:
            if !store.selection.isEmpty { store.clearSelection() } else { store.endSearch() }
        }
    }
}
