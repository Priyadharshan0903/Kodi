import AppKit
import ServiceManagement
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case appearance, general, library
    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "Appearance"
        case .general: return "General"
        case .library: return "Library"
        }
    }

    /// Position in the tab bar, so switching tabs can slide the right way.
    var order: Int {
        switch self {
        case .appearance: return 0
        case .general: return 1
        case .library: return 2
        }
    }
}

/// Settings: the live clothesline runs across the top of the window, a floating glass tab bar hangs
/// over it, and every option below sits on one two-column grid. Choices are named steps rather
/// than sliders; each step writes the detailed values it stands for (see `SettingStep`).
struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var store: ScreenshotStore
    @ObservedObject var lineState: LineState
    @ObservedObject var shortcuts: ShortcutStatus
    var chooseFolder: () -> Void = {}
    var toggleClothesline: () -> Void = {}
    var retryShortcuts: () -> Void = {}
    /// Asks the window to fit this much content, and whether to animate the change.
    var fitHeight: (CGFloat, Bool) -> Void = { _, _ in }
    var tabChanged: (SettingsTab) -> Void = { _ in }
    @State private var tab: SettingsTab
    @State private var tabForward = true
    @State private var showMoreOptions = false
    @State private var showLineKeys = false
    @State private var confirmReset = false
    @State private var displays = NSScreen.screens
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    /// Each tab's content height, measured inside its scroll view.
    @State private var contentHeights: [SettingsTab: CGFloat] = [:]
    @State private var width: CGFloat = 680
    @State private var hasFitted = false
    /// The look the header shows while the pointer rests on a choice, and the control showing it.
    @State private var previewLook: Configuration?
    @State private var previewOwner: String?
    /// True while the header's screenshots hang up, once each time the window opens.
    @State private var hangingUp: Bool
    @Namespace private var tabSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        preferences: Preferences, store: ScreenshotStore, lineState: LineState, shortcuts: ShortcutStatus,
        tab: SettingsTab = .appearance, showMoreOptions: Bool = false, hangsUp: Bool = true,
        chooseFolder: @escaping () -> Void = {}, toggleClothesline: @escaping () -> Void = {},
        retryShortcuts: @escaping () -> Void = {}, fitHeight: @escaping (CGFloat, Bool) -> Void = { _, _ in },
        tabChanged: @escaping (SettingsTab) -> Void = { _ in }
    ) {
        self.preferences = preferences
        self.store = store
        self.lineState = lineState
        self.shortcuts = shortcuts
        self.chooseFolder = chooseFolder
        self.toggleClothesline = toggleClothesline
        self.retryShortcuts = retryShortcuts
        self.fitHeight = fitHeight
        self.tabChanged = tabChanged
        _tab = State(initialValue: tab)
        _showMoreOptions = State(initialValue: showMoreOptions)
        _hangingUp = State(initialValue: hangsUp)
    }

    private var configuration: Configuration { preferences.configuration }
    private var headerShots: [Shot] { Array(store.shots.prefix(4)) }
    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.28) }

    /// Follows the saved look, never a preview, so pointing at a choice can't move the controls.
    private var headerHeight: CGFloat {
        let thumbnails = ThumbnailService.shared
        return SettingsLayout.headerHeight(
            for: configuration,
            imageHeights: headerShots.map {
                configuration.imageSize(aspectRatio: thumbnails.knownAspectRatio(for: $0)).height
            },
            width: width)
    }

    /// The whole window's content: the header plus the current tab, once it has been measured.
    private var fittedHeight: CGFloat? { contentHeights[tab].map { headerHeight + $0 } }

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack(alignment: .top) {
                ScrollView {
                    tabContent
                        .padding(.horizontal, SettingsLayout.margin).padding(.top, 10).padding(.bottom, 28)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: { [tab] height in
                            contentHeights[tab] = height
                        }
                }
                .id(tab)
                // The new tab slides in from the side of the tab you chose; the old one fades out.
                .transition(
                    .asymmetric(
                        insertion: .offset(x: tabForward ? 36 : -36).combined(with: .opacity),
                        removal: .opacity))
            }
            .clipped()
        }
        .font(.system(size: 13))
        .tint(.primary)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: SettingsLayout.minimumWidth, minHeight: SettingsLayout.minimumHeight)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .onChange(of: fittedHeight, initial: true) { _, height in
            guard let height else { return }
            fitHeight(height, hasFitted && !reduceMotion)
            hasFitted = true
        }
        .onAppear { loginStatus = SMAppService.mainApp.status }
        .task {
            // Let the header's screenshots finish hanging up, then show them at rest from now on.
            guard hangingUp else { return }
            try? await Task.sleep(for: .seconds(1.8))
            hangingUp = false
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
        ) { _ in displays = NSScreen.screens }
        .confirmationDialog("Reset the look to Minimal?", isPresented: $confirmReset) {
            Button("Reset look") { withAnimation(motion) { preferences.configuration.apply(.minimal) } }
        } message: {
            Text("Your folder, shortcuts, and how the line shows and hides stay the same.")
        }
    }

    @ViewBuilder private var tabContent: some View {
        switch tab {
        case .appearance: appearance
        case .general: general
        case .library: library
        }
    }

    private func select(_ item: SettingsTab) {
        guard item != tab else { return }
        tabForward = item.order > tab.order
        previewLook = nil
        previewOwner = nil
        withAnimation(motion) { tab = item }
        tabChanged(item)
    }

    // MARK: Header: the live line under a floating glass tab bar

    private var header: some View {
        let shots = headerShots
        return GeometryReader { geometry in
            LivePreview(
                configuration: previewLook ?? configuration, shots: shots, size: geometry.size,
                entranceStep: hangingUp && !reduceMotion ? SettingsLayout.entranceStep : nil)
        }
        .frame(height: headerHeight)
        .background(StoneBackdrop(fadesIntoWindow: true))
        .overlay(alignment: .top) {
            tabBar
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) { lineButton.padding(.trailing, 14) }
                .padding(.top, 10)
        }
    }

    /// Says what it does in words: an arrow alone read as Download.
    private var lineButton: some View {
        let showing = lineState.expanded
        return Button(action: toggleClothesline) {
            HStack(spacing: 6) {
                Image(systemName: showing ? "eye.slash" : "eye")
                    .contentTransition(.symbolEffect(.replace))
                Text(showing ? "Hide line" : "Show line")
                    .contentTransition(.opacity)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12).frame(height: 34)
            .contentShape(Capsule())
            .animation(motion, value: showing)
        }
        .focusRingButton(Capsule())
        .glass(in: Capsule())
        .help(showing ? "Tuck the clothesline away" : "Bring down the clothesline")
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases) { item in
                let selected = item == tab
                Button {
                    select(item)
                } label: {
                    // Explicit colors: glass would otherwise tint its content to match what is behind it.
                    Text(item.title)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Palette.inverseInk : Palette.ink)
                        .padding(.horizontal, 16).frame(height: 28)
                        .background {
                            if selected {
                                Capsule().fill(Palette.ink).matchedGeometryEffect(id: "tab", in: tabSelection)
                            }
                        }
                        .contentShape(Capsule())
                }
                .focusRingButton(Capsule())
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(3)
        .glass(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings sections")
    }

    // MARK: Appearance

    private var appearance: some View {
        let active = configuration.matchingPreset
        return VStack(alignment: .leading, spacing: 0) {
            row(
                "Style",
                hint: active == nil ? "You’ve made a custom look. Choosing a style replaces it." : nil,
                alignment: .top
            ) {
                HStack(spacing: 10) {
                    ForEach(AppearancePreset.allCases) { preset in
                        StyleCard(
                            preset: preset, shots: Array(store.shots.prefix(2)), selected: active == preset,
                            choose: {
                                withAnimation(motion) { preferences.configuration.apply(preset) }
                                preview("Style", nil)
                            },
                            hover: { inside in
                                var look = configuration
                                look.apply(preset)
                                preview("Style", inside ? look : nil)
                            })
                    }
                }
            }
            divider
            row("Frame") {
                strip("Frame", FrameStyle.allCases, selection: configuration.frame, previews: true) {
                    $0.setFrame($1)
                }
            }
            row("Peg") {
                // Pegs drop onto the line with a little bounce when chosen.
                strip(
                    "Peg", [.wood, .tab, .binder, .none], selection: configuration.attachment, previews: true,
                    animation: .bouncy(duration: 0.45, extraBounce: 0.1)
                ) { $0.attachment = $1 }
            }
            row("Line") {
                strip("Line", [.curved, .straight, .none], selection: configuration.rail, previews: true) {
                    $0.setRail($1)
                }
            }
            row("Size") { stepStrip("Size", ImageSizeStep.self, previews: true) }
            row("Shadow") { stepStrip("Shadow", DepthStep.self, previews: true) }
            row("Details") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Show filenames", isOn: $preferences.configuration.showNames.animation(motion))
                    Toggle("Sway gently", isOn: $preferences.configuration.sway)
                }
                .toggleStyle(.checkbox)
            }
            divider
            Button("Reset look to Minimal…") { confirmReset = true }
                .buttonStyle(.link).foregroundStyle(.secondary)
                .padding(.leading, SettingsLayout.labelWidth + SettingsLayout.columnGap).padding(.top, 10)
                .disabled(active == .minimal)
        }
    }

    /// Shows `look` in the header while the pointer rests on a choice; nil puts the saved look back,
    /// unless another control has started its own preview since.
    private func preview(_ owner: String, _ look: Configuration?) {
        let animation: Animation? = reduceMotion ? nil : .easeOut(duration: 0.18)
        if let look {
            previewOwner = owner
            withAnimation(animation) { previewLook = look }
        } else if previewOwner == owner {
            previewOwner = nil
            withAnimation(animation) { previewLook = nil }
        }
    }

    // MARK: General

    private var general: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("Show the line") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(
                        "When I point at the notch",
                        isOn: $preferences.configuration.revealOnHover.animation(motion))
                    if configuration.revealOnHover {
                        Toggle(
                            "Also when I point at the Kodi icon in the menu bar",
                            isOn: $preferences.configuration.revealOnIconHover)
                    }
                }
                .toggleStyle(.checkbox)
            }
            row("Hide it", hint: "After the pointer leaves the line.") { stepStrip("Hide it", HideStep.self) }
            row("Clicking", hint: "Right-click a screenshot for every action.") {
                strip("Clicking a screenshot", ClickAction.allCases, selection: configuration.clickAction) {
                    $0.clickAction = $1
                }
            }
            divider
            row("Shortcuts") { shortcutControls }
            row("Startup") { startupControls }
            row(
                "Sounds",
                hint: LineSoundPlayer.systemAllowsSoundEffects
                    ? "When a screenshot hangs up, goes to the Trash, or is put back."
                    : "Sound effects are turned off in System Settings → Sound, so Kodi stays quiet."
            ) {
                Toggle(
                    "Play sounds",
                    isOn: Binding(
                        get: { configuration.playSounds },
                        set: { on in
                            preferences.configuration.playSounds = on
                            // A sample, so you hear what you turned on.
                            if on { LineSoundPlayer.shared.play(.arrive) }
                        })
                )
                .toggleStyle(.checkbox)
            }
            divider
            DisclosureGroup(isExpanded: $showMoreOptions.animation(motion)) {
                moreOptions.padding(.top, 4)
            } label: {
                Text("More options").font(.system(size: 13, weight: .semibold))
            }
            .padding(.top, 10)
        }
    }

    private var shortcutControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Toggle(isOn: $preferences.configuration.globalShortcuts) {
                    Text(
                        "\(KeyCombination.toggleLine.symbols) shows the line, "
                            + "\(KeyCombination.search.symbols) searches it")
                }
                .toggleStyle(.checkbox)
                lineKeysButton
            }
            if configuration.globalShortcuts, let message = shortcuts.message {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(message).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    Button("Try again", action: retryShortcuts).controlSize(.small)
                }
            }
        }
    }

    private var startupControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(
                "Open Kodi when I log in",
                isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                    set: { setOpenAtLogin($0) })
            )
            .toggleStyle(.checkbox)
            if loginStatus == .requiresApproval {
                HStack(spacing: 8) {
                    hint("Waiting for your approval in System Settings.")
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                        .controlSize(.small)
                }
            } else if let loginError {
                hint(loginError)
            }
        }
    }

    private var lineKeysButton: some View {
        Button {
            showLineKeys.toggle()
        } label: {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
        .focusRingButton(Circle())
        .help("Keys you can use on the line")
        .accessibilityLabel("Keys you can use on the line")
        .popover(isPresented: $showLineKeys, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Hover a screenshot and press Space to preview it.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                    ForEach(SettingsLayout.lineKeys, id: \.key) { item in
                        GridRow {
                            Text(item.key).font(.system(size: 12, weight: .semibold))
                            Text(item.action).font(.system(size: 12))
                        }
                    }
                }
                Text("For the other shortcuts, click the line or press \(KeyCombination.search.symbols).")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(16).frame(width: 300, alignment: .leading)
        }
    }

    private var moreOptions: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("Display") {
                Picker("Display", selection: $preferences.configuration.screenID) {
                    Text("The one under the pointer").tag(Configuration.pointerDisplay)
                    Text("Primary display").tag("primary")
                    ForEach(displays, id: \.kodiID) { screen in
                        Text(screen.localizedName).tag(screen.kodiID)
                    }
                    if configuration.screenID != Configuration.pointerDisplay,
                        configuration.screenID != "primary",
                        !displays.contains(where: { $0.kodiID == configuration.screenID })
                    {
                        Text("Disconnected display").tag(configuration.screenID)
                    }
                }
                .pickerStyle(.menu).labelsHidden().fixedSize()
            }
            row("Width") { stepStrip("Width", LineWidthStep.self) }
            row("Below menu bar") { stepStrip("Space below the menu bar", MenuBarGapStep.self) }
            row("Notch target") { stepStrip("Notch target width", HoverAreaStep.self) }
            row("Window") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Keep above other windows", isOn: $preferences.configuration.keepOnTop)
                    Toggle("Start tucked away", isOn: $preferences.configuration.startFolded)
                    Toggle(
                        "Reverse horizontal scrolling",
                        isOn: $preferences.configuration.reverseHorizontalScrolling)
                }
                .toggleStyle(.checkbox)
            }
            row("Motion", hint: "Reduce Motion in macOS always turns this off.") {
                Toggle("Animate the line", isOn: $preferences.configuration.animate)
                    .toggleStyle(.checkbox)
            }
        }
    }

    // MARK: Library

    private var library: some View {
        VStack(alignment: .leading, spacing: 0) {
            row(
                "Folder",
                hint: configuration.customFolder.isEmpty
                    ? "Following the folder macOS saves screenshots to." : "Using a folder you chose."
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text((store.folder.path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    } icon: {
                        Image(systemName: "folder").foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Button("Choose…", action: chooseFolder)
                        if !configuration.customFolder.isEmpty {
                            Button("Use macOS folder") { preferences.configuration.customFolder = "" }
                        }
                        Button("Refresh") { store.reload() }
                    }
                    .controlSize(.small)
                }
            }
            row("Include", hint: "For pictures saved without screenshot details.") {
                Toggle("Imported images too", isOn: $preferences.configuration.includeAllImages)
                    .toggleStyle(.checkbox)
            }
            divider
            row("Order") {
                strip("Order", SortOrder.allCases, selection: configuration.sortOrder) { $0.sortOrder = $1 }
            }
            row("Show up to", hint: "Pinned screenshots are always shown and don’t count.") {
                HStack(spacing: 8) {
                    stepStrip("Show up to", ShotLimitStep.self)
                    Text("screenshots").foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            row("Pinned") {
                let count = store.folderPins.count
                HStack(spacing: 10) {
                    Text(count == 1 ? "1 in this folder" : "\(count) in this folder").monospacedDigit()
                    Button("Unpin all") { store.unpinAllInFolder() }.controlSize(.small).disabled(count == 0)
                }
            }
        }
    }

    // MARK: Building blocks

    /// One grid row: a fixed label column, then the control and an optional one-line hint.
    private func row<Content: View>(
        _ label: String, hint text: String? = nil, alignment: VerticalAlignment = .firstTextBaseline,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: alignment, spacing: SettingsLayout.columnGap) {
            Text(label)
                .frame(width: SettingsLayout.labelWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                content()
                if let text { hint(text) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 9)
    }

    private var divider: some View { Divider().padding(.vertical, 8) }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A strip of choices. `apply` writes a choice into a configuration: the saved one when a choice
    /// is clicked, or a copy for the header while the pointer rests on it, when `previews` is set.
    private func strip<Value: SettingChoice>(
        _ label: String, _ options: [Value], selection: Value, previews: Bool = false,
        animation: Animation = .snappy(duration: 0.2),
        apply: @escaping (inout Configuration, Value) -> Void
    ) -> some View {
        ChoiceStrip(
            label: label, options: options.map { ($0, $0.title) }, selection: selection,
            animation: reduceMotion ? nil : animation,
            select: { value in
                apply(&preferences.configuration, value)
                preview(label, nil)
            },
            preview: previews ? { value in previewChoice(label, value, apply) } : nil)
    }

    private func stepStrip<Step: SettingStep>(_ label: String, _ type: Step.Type, previews: Bool = false)
        -> some View
    {
        let apply: (inout Configuration, Step) -> Void = { configuration, step in
            step.apply(to: &configuration)
        }
        return ChoiceStrip(
            label: label, options: Step.allCases.map { ($0, $0.title) },
            selection: Step.current(in: configuration), animation: motion,
            select: { step in
                apply(&preferences.configuration, step)
                preview(label, nil)
            },
            preview: previews ? { step in previewChoice(label, step, apply) } : nil)
    }

    private func previewChoice<Value>(
        _ owner: String, _ value: Value?, _ apply: (inout Configuration, Value) -> Void
    ) {
        guard let value else { return preview(owner, nil) }
        var look = configuration
        apply(&look, value)
        preview(owner, look)
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError =
                "Couldn’t change this: \(error.localizedDescription) Move Kodi to Applications and try again."
        }
        loginStatus = SMAppService.mainApp.status
    }
}

/// Measurements for the Settings window, in points.
enum SettingsLayout {
    static let margin: CGFloat = 28
    static let labelWidth: CGFloat = 116
    static let columnGap: CGFloat = 16
    static let minimumWidth: CGFloat = 620
    static let minimumHeight: CGFloat = 420
    /// Where the line hangs from in the header: just below the floating tab bar.
    static let wireTop: CGFloat = 56
    static let minimumHeaderHeight: CGFloat = 150
    static let maximumHeaderHeight: CGFloat = 280
    /// Room below the lowest screenshot for its shadow.
    static let headerBottomMargin: CGFloat = 18
    static let previewScaleLimit: CGFloat = 0.62
    /// Seconds between the header's screenshots hanging up when the window opens.
    static let entranceStep: Double = 0.08
    static let lineKeys: [(key: String, action: String)] = [
        ("Space", "Quick Look"), ("⌘⌫", "Move to Trash"), ("⌘C", "Copy"), ("⌘Z", "Put back"),
        ("⌘A", "Select all"), ("Esc", "Clear the selection or search"),
    ]

    /// How much a preview shrinks `count` screenshots so they fit `width`.
    static func previewScale(for look: Configuration, count: Int, width: CGFloat, limit: CGFloat) -> CGFloat {
        let slots = CGFloat(max(1, count))
        let natural = slots * look.slotWidth + (slots - 1) * look.spacing + 56
        return min(limit, width / max(1, natural))
    }

    /// Tall enough for the tallest screenshot in the header and its shadow, and no taller.
    /// `imageHeights` are the screenshots' own heights on the line, before scaling.
    static func headerHeight(for look: Configuration, imageHeights: [CGFloat], width: CGFloat) -> CGFloat {
        guard let tallest = imageHeights.max(), width > 0 else { return minimumHeaderHeight }
        let scale = previewScale(for: look, count: imageHeights.count, width: width, limit: previewScaleLimit)
        // In the line's own coordinates: the wire is 14 points down, and cards hang from 12.
        let card =
            12 + look.attachmentHeight + 2 * look.frameInset + tallest + (look.showNames ? 26 : 0)
            + look.wireSag(for: width / scale)
        let height = wireTop - 14 * scale + card * scale + headerBottomMargin
        return min(maximumHeaderHeight, max(minimumHeaderHeight, height.rounded()))
    }
}

/// Where the Settings window goes when it fits its content: the top edge stays put, the height
/// follows the content within the minimum and the screen, and the window stays on screen.
enum SettingsWindowSizing {
    static func frame(
        fitting contentHeight: CGFloat, in current: NSRect, minimumHeight: CGFloat, visible: NSRect?
    )
        -> NSRect
    {
        var height = max(minimumHeight, contentHeight.rounded(.up))
        if let visible { height = min(height, visible.height) }
        var frame = current
        frame.origin.y = current.maxY - height
        frame.size.height = height
        if let visible {
            if frame.minY < visible.minY { frame.origin.y = visible.minY }
            if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - height }
        }
        return frame
    }
}

/// A row of mutually exclusive choices. The selected one is a solid pill in the text color, so the
/// control reads in monochrome, in light and dark appearance, and with Increase Contrast.
private struct ChoiceStrip<Value: Hashable>: View {
    let label: String
    let options: [(Value, String)]
    let selection: Value
    let animation: Animation?
    let select: (Value) -> Void
    /// Called with the choice under the pointer, and with nil when the pointer leaves the strip.
    var preview: ((Value?) -> Void)?
    @State private var hovered: Value?
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                let selected = value == selection
                Button {
                    withAnimation(animation) { select(value) }
                } label: {
                    Text(title)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color(nsColor: .windowBackgroundColor) : .primary)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 12).frame(height: 24)
                        .background {
                            if selected {
                                Capsule().fill(.primary).matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .focusRingButton(Capsule())
                .accessibilityLabel(title)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
                .onHover { inside in
                    // Leaving one choice and entering the next can arrive in either order.
                    if inside {
                        hovered = value
                    } else if hovered == value {
                        hovered = nil
                    }
                }
            }
        }
        .padding(2)
        .background(Capsule().fill(.primary.opacity(0.06)))
        .overlay(Capsule().strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
        .fixedSize()
        .onChange(of: hovered) { _, value in preview?(value) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// One of the three starting looks, drawn with the person's own screenshots in that look.
private struct StyleCard: View {
    let preset: AppearancePreset
    let shots: [Shot]
    let selected: Bool
    let choose: () -> Void
    let hover: (Bool) -> Void

    private var look: Configuration {
        var look = Configuration()
        look.apply(preset)
        return look
    }

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 7) {
                GeometryReader { geometry in
                    LivePreview(
                        configuration: look, shots: shots, size: geometry.size, wireTop: 4, scaleLimit: 0.34)
                }
                .frame(height: 66)
                .background(StoneBackdrop())
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(.primary.opacity(selected ? 1 : 0.12), lineWidth: selected ? 2 : 0.5)
                }
                Text(preset.title).font(.system(size: 12, weight: selected ? .semibold : .regular))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .focusRingButton(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onHover(perform: hover)
        .accessibilityLabel("\(preset.title) style")
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// The clothesline as it will look, scaled to fit. With no screenshots yet, a peg and a prompt.
private struct LivePreview: View {
    let configuration: Configuration
    let shots: [Shot]
    let size: CGSize
    var wireTop: CGFloat = SettingsLayout.wireTop
    var scaleLimit: CGFloat = SettingsLayout.previewScaleLimit
    var entranceStep: Double?

    var body: some View {
        if shots.isEmpty {
            VStack(spacing: 6) {
                Attachment(style: configuration.attachment, scale: configuration.clipScale * 0.7)
                if size.height > 100 {
                    Text("Take a screenshot to see it here.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .frame(width: size.width, height: size.height)
        } else {
            let scale = SettingsLayout.previewScale(
                for: configuration, count: shots.count, width: size.width, limit: scaleLimit)
            let width = size.width / scale
            let height = configuration.shelfHeight(for: width)
            ScreenshotStrip(configuration: configuration, shots: shots, entranceStep: entranceStep)
                .frame(width: width, height: height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .offset(y: wireTop - 14 * scale)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A quiet stone surface behind the line: pale in light appearance, graphite in dark. Behind the
/// header it fades into the window, so the line and the settings below meet without a hard edge.
private struct StoneBackdrop: View {
    var fadesIntoWindow = false

    var body: some View {
        let top = Color.adaptive(light: NSColor(white: 0.925, alpha: 1), dark: NSColor(white: 0.17, alpha: 1))
        let bottom =
            fadesIntoWindow
            ? Color(nsColor: .windowBackgroundColor)
            : .adaptive(light: NSColor(white: 0.86, alpha: 1), dark: NSColor(white: 0.115, alpha: 1))
        let middle = Color.adaptive(
            light: NSColor(white: 0.87, alpha: 1), dark: NSColor(white: 0.145, alpha: 1))
        LinearGradient(
            stops: fadesIntoWindow
                ? [
                    .init(color: top, location: 0), .init(color: middle, location: 0.6),
                    .init(color: bottom, location: 1),
                ]
                : [.init(color: top, location: 0), .init(color: bottom, location: 1)],
            startPoint: .top, endPoint: .bottom)
    }
}

extension View {
    /// A plain button with a monochrome focus ring in place of the system's accent-colored one.
    fileprivate func focusRingButton<S: InsettableShape>(_ shape: S) -> some View {
        buttonStyle(FocusRingStyle(shape: shape)).focusEffectDisabled()
    }
}

/// A plain button that draws a ring in the text color while it has keyboard focus. Buttons take
/// focus only when keyboard navigation is turned on in System Settings, as everywhere in macOS.
private struct FocusRingStyle<S: InsettableShape>: ButtonStyle {
    let shape: S

    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        FocusRingLabel(label: configuration.label, shape: shape, pressed: configuration.isPressed)
    }
}

private struct FocusRingLabel<Label: View, S: InsettableShape>: View {
    let label: Label
    let shape: S
    let pressed: Bool
    @Environment(\.isFocused) private var focused

    var body: some View {
        label
            .opacity(pressed ? 0.7 : 1)
            .overlay { shape.inset(by: -3).stroke(Palette.ink, lineWidth: 2).opacity(focused ? 1 : 0) }
    }
}

extension Color {
    fileprivate static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            })
    }
}

/// The monochrome palette. Ink is the text color, so selections read in light, dark, and with
/// Increase Contrast; frost is the tint of the glass fallback.
enum Palette {
    static let ink = Color(nsColor: .labelColor)
    static let inverseInk = Color(nsColor: .windowBackgroundColor)
    static let frost = Color.adaptive(
        light: NSColor(white: 1, alpha: 0.62), dark: NSColor(white: 0.32, alpha: 0.55))
}

private struct GlassFallbackKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Draw glass as a frosted material instead of Liquid Glass. Offscreen previews set this,
    /// because Liquid Glass is composited by the window server and does not appear in them.
    var prefersGlassFallback: Bool {
        get { self[GlassFallbackKey.self] }
        set { self[GlassFallbackKey.self] = newValue }
    }
}

private struct Glass<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.prefersGlassFallback) private var fallback

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !fallback {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(Palette.frost, in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Palette.ink.opacity(0.12), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        }
    }
}

extension View {
    /// Liquid Glass on macOS 26 and later; a frosted material with a fine edge before that.
    fileprivate func glass<S: Shape>(in shape: S) -> some View { modifier(Glass(shape: shape)) }
}

extension NSScreen {
    var kodiID: String {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? "primary"
    }
}
