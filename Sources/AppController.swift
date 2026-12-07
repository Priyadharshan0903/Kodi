import AppKit
import Combine
import CoreServices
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
                    interaction: { [weak self] _ in self?.updatePointer() })))
        hosting.sizingOptions = []
        panel.contentView = hosting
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
        add(state.expanded ? "Hide clothesline" : "Show clothesline", #selector(toggle), "k")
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
        let target = revealDisplay(at: pointer)
        if target == nil { hoverSuppressed = false }
        if state.expanded, let screen {
            let frame = ClotheslineGeometry.frame(in: screen.visibleFrame, configuration: preferences.configuration)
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
            !choosingFolder,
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
            guard !self.choosingFolder else { return }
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
        store.shutdown()
        animationGeneration += 1
        hoverFallback?.invalidate()
        hiddenWork?.cancel()
        hoverWork?.cancel()
    }
}
