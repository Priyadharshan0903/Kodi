import AppKit
import Combine
import CoreServices
import Quartz
import ServiceManagement
import SwiftUI

final class ShelfPanel: NSPanel {
    var reverseHorizontalScrolling = false

    override func sendEvent(_ event: NSEvent) {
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

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
final class FirstClickView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let preferences = Preferences()
    lazy var store = ScreenshotStore(configuration: preferences.configuration)
    let state = LineState()
    private var panel: ShelfPanel!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var subscription: AnyCancellable?
    private var hiddenWork: DispatchWorkItem?
    private var hoverWork: DispatchWorkItem?
    private var hoverDisplayID: String?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var hoverFallback: Timer?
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
    private var storeSubscription: AnyCancellable?
    private var globalShortcutIDs: [UInt32] = []
    private var globalShortcutsRegistered = false
    private var lineKeyIDs: [LineKey: UInt32] = [:]
    private var lastPointerActivity: TimeInterval = 0
    private var lastPointerLocation = CGPoint(x: -1, y: -1)
    private var lineKeysExpiry: DispatchWorkItem?
    /// A line shown with the keyboard shortcut stays down until the pointer visits it, or briefly.
    private var revealedByShortcut = false
    private var shortcutRevealWork: DispatchWorkItem?
    /// Line shortcuts stay armed this long after the pointer last moved, unless the line has keyboard focus.
    private static let lineKeysIdleWindow: TimeInterval = 8
    private var screen: NSScreen? {
        let setting = preferences.configuration.screenID
        let id = setting == Configuration.pointerDisplay ? revealedDisplayID : setting
        return NSScreen.screens.first { $0.kodiID == id } ?? NSScreen.screens.first
    }
    private var lineFrame: CGRect? {
        screen.map {
            ClotheslineGeometry.frame(in: $0.visibleFrame, configuration: preferences.configuration)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        for application in NSRunningApplication.runningApplications(withBundleIdentifier: "local.kodi")
        where application.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            application.terminate()
        }
        panel = ShelfPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        panel.title = "Kodi Clothesline"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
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
        // Line shortcuts follow hover, selection, search, and undo state.
        storeSubscription = store.objectWillChange.merge(with: state.objectWillChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshLineKeys() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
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
            NSLog("Kodi: application registration refresh failed (%d)", result)
        }
    }

    private func makeMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let icon = NSApp.applicationIconImage?.copy() as? NSImage {
            icon.size = NSSize(width: 18, height: 18)
            statusItem.button?.image = icon
        } else {
            statusItem.button?.title = "Kodi"
        }
        statusItem.button?.setAccessibilityLabel("Kodi")
        statusItem.button?.toolTip = "Kodi · Click for clothesline controls"
        let menu = NSMenu()
        menu.delegate = self
        populate(menu)
        statusItem.menu = menu
    }

    /// The menu is rebuilt each time it opens, so checkmarks always reflect the current settings.
    func menuNeedsUpdate(_ menu: NSMenu) { populate(menu) }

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
        let toggleItem = add(state.expanded ? "Hide clothesline" : "Show clothesline", #selector(toggle), "k")
        let searchItem = add("Search screenshots…", #selector(searchAction), "f")
        if configuration.globalShortcuts {
            toggleItem.keyEquivalentModifierMask = [.control, .option]
            searchItem.keyEquivalentModifierMask = [.control, .option]
        }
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
            let item = add(preset.rawValue, #selector(applyPresetAction(_:)), to: lookMenu)
            item.representedObject = preset.rawValue
        }
        look.submenu = lookMenu
        menu.addItem(look)
        let click = NSMenuItem(title: "When clicking a screenshot", action: nil, keyEquivalent: "")
        let clickMenu = NSMenu(title: "When clicking a screenshot")
        for action in ClickAction.allCases {
            let item = add(
                action.rawValue, #selector(setClickAction(_:)),
                checked: configuration.clickAction == action ? .on : .off, to: clickMenu)
            item.representedObject = action.rawValue
        }
        click.submenu = clickMenu
        menu.addItem(click)
        menu.addItem(.separator())
        add("Keyboard shortcuts", #selector(toggleGlobalShortcuts), checked: configuration.globalShortcuts ? .on : .off)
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
            NSLog("Kodi: could not change Open at login: %@", error.localizedDescription)
            let alert = NSAlert()
            alert.messageText = "Couldn’t change Open at login"
            alert.informativeText =
                "\(error.localizedDescription)\n\nMove Kodi.app to Applications and try again."
            alert.runModal()
        }
    }

    private func installHoverMonitoring() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        // Mouse-only monitoring does not request keyboard monitoring or Accessibility access.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in
            Task { @MainActor [weak self] in self?.updatePointer() }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            Task { @MainActor [weak self] in self?.updatePointer() }
            return event
        }
        if globalMonitor == nil {
            hoverFallback = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.updatePointer() }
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
        guard panel != nil else { return }
        let pointer = NSEvent.mouseLocation
        if pointer != lastPointerLocation {
            lastPointerLocation = pointer
            lastPointerActivity = ProcessInfo.processInfo.systemUptime
        }
        defer { refreshLineKeys() }
        let target = revealDisplay(at: pointer)
        if target == nil { hoverSuppressed = false }
        if state.expanded, let screen {
            let frame = ClotheslineGeometry.frame(in: screen.visibleFrame, configuration: preferences.configuration)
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
        guard let target, !state.expanded || target.kodiID != screen?.kodiID,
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
    @objc private func toggle() { state.expanded ? hideFromMenu() : setExpanded(true) }
    private func hideFromMenu() {
        hoverSuppressed = true
        setExpanded(false)
    }
    @objc private func settingsAction() { showSettings() }
    @objc private func folderAction() { chooseFolder() }
    @objc private func openFolderAction() { NSWorkspace.shared.open(store.folder) }
    @objc private func refreshAction() { store.reload() }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    func setExpanded(_ expanded: Bool, animated: Bool = true) {
        guard panel != nil else { return }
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
            panel.orderFrontRegardless()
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
        if !expanded { panel.orderOut(nil) } else { scheduleHideIfNeeded() }
    }
    private func scheduleHideIfNeeded() {
        guard hiddenWork == nil, preferences.configuration.autoHide, state.expanded,
            !choosingFolder, !store.searchActive, !sharing.isOpen, !quickLook.isVisible, !revealedByShortcut,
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
            guard !self.choosingFolder, !self.store.searchActive, !self.sharing.isOpen else { return }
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
        hiddenWork?.cancel()
        hiddenWork = nil
        settingsOpen = true
        store.setVisible(true)
        hideFromMenu()
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 940, height: 760),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
            )
            window.title = "Kodi Settings"
            window.contentView = NSHostingView(
                rootView: SettingsView(
                    preferences: preferences, store: store, lineState: state, chooseFolder: chooseFolder,
                    toggleClothesline: { [weak self] in self?.toggle() }))
            window.minSize = NSSize(width: 900, height: 680)
            window.appearance = NSAppearance(named: .aqua)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
    func windowDidResignKey(_ notification: Notification) {
        // Clicking elsewhere closes an empty search, so the line can tuck away again.
        guard let window = notification.object as? NSWindow, window === panel, store.query.isEmpty else { return }
        store.endSearch()
        updatePointer()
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
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        HotKeyCenter.shared.unregisterAll()
        store.shutdown()
        animationGeneration += 1
        hoverFallback?.invalidate()
        hiddenWork?.cancel()
        hoverWork?.cancel()
    }

    // MARK: Search, Quick Look, and Share

    private func toggleFromShortcut() {
        if state.expanded {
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
        if !state.expanded { setExpanded(true) }
        store.beginSearch()
        // The panel never activates Kodi, but it can take the keyboard for the search field.
        panel.makeKey()
    }

    private func showQuickLook(from shot: Shot?) {
        let list = store.selection.isEmpty ? store.visibleShots : store.selectedShots
        guard !list.isEmpty else { return }
        let index = shot.flatMap { target in list.firstIndex { $0.url == target.url } } ?? 0
        quickLook.toggle(list.map(\.url), index: index)
    }

    private func share(_ shots: [Shot]) {
        guard !shots.isEmpty else { return }
        hiddenWork?.cancel()
        hiddenWork = nil
        sharing.share(shots.map(\.url), at: NSEvent.mouseLocation)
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

    private func registerGlobalShortcuts() {
        let wanted = preferences.configuration.globalShortcuts
        guard wanted != globalShortcutsRegistered else { return }
        for identifier in globalShortcutIDs { HotKeyCenter.shared.unregister(identifier) }
        globalShortcutIDs = []
        globalShortcutsRegistered = wanted
        guard wanted else { return }
        let bindings: [(KeyCombination, () -> Void)] = [
            (.toggleLine, { [weak self] in self?.toggleFromShortcut() }),
            (.search, { [weak self] in self?.beginSearch() }),
        ]
        for (combination, action) in bindings {
            if let identifier = HotKeyCenter.shared.register(
                keyCode: combination.keyCode, modifiers: combination.modifiers, action: action)
            {
                globalShortcutIDs.append(identifier)
            } else {
                NSLog("Kodi: %@ is in use by another app", combination.symbols)
            }
        }
    }

    private enum LineKey: CaseIterable {
        case quickLook, trash, copy, undo, selectAll, escape

        var combination: KeyCombination {
            switch self {
            case .quickLook: return .quickLook
            case .trash: return .trash
            case .copy: return .copy
            case .undo: return .undo
            case .selectAll: return .selectAll
            case .escape: return .escape
            }
        }
    }

    /// Line shortcuts are borrowed only while the pointer is on the line and recently moved, or while
    /// the line has keyboard focus, and never while you type in the search field.
    private func refreshLineKeys() {
        guard panel != nil else { return }
        let wanted = wantedLineKeys()
        for key in LineKey.allCases {
            if wanted.contains(key) {
                guard lineKeyIDs[key] == nil else { continue }
                let combination = key.combination
                lineKeyIDs[key] = HotKeyCenter.shared.register(
                    keyCode: combination.keyCode, modifiers: combination.modifiers
                ) { [weak self] in self?.performLineKey(key) }
            } else if let identifier = lineKeyIDs.removeValue(forKey: key) {
                HotKeyCenter.shared.unregister(identifier)
            }
        }
        scheduleLineKeysExpiry(active: !wanted.isEmpty)
    }

    private func wantedLineKeys() -> Set<LineKey> {
        guard state.expanded, !state.transitioning, panel.isVisible, !store.searchFocused,
            panel.frame.contains(NSEvent.mouseLocation)
        else { return [] }
        let recent =
            ProcessInfo.processInfo.systemUptime - lastPointerActivity < Self.lineKeysIdleWindow
        guard recent || panel.isKeyWindow else { return [] }
        var keys: Set<LineKey> = []
        if !store.keyboardTargets.isEmpty { keys.formUnion([.quickLook, .trash, .copy]) }
        if store.canUndo { keys.insert(.undo) }
        if !store.selection.isEmpty || store.searchActive { keys.insert(.escape) }
        if !store.visibleShots.isEmpty { keys.insert(.selectAll) }
        return keys
    }

    private func scheduleLineKeysExpiry(active: Bool) {
        lineKeysExpiry?.cancel()
        lineKeysExpiry = nil
        guard active else { return }
        let work = DispatchWorkItem { [weak self] in self?.refreshLineKeys() }
        lineKeysExpiry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.lineKeysIdleWindow + 0.1, execute: work)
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
        refreshLineKeys()
    }
}
