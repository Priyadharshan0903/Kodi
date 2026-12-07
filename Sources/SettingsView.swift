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
    @State private var tab: SettingsTab
    @State private var showMoreOptions = false
    @State private var showLineKeys = false
    @State private var confirmReset = false
    @State private var displays = NSScreen.screens
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @Namespace private var tabSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        preferences: Preferences, store: ScreenshotStore, lineState: LineState, shortcuts: ShortcutStatus,
        tab: SettingsTab = .appearance, showMoreOptions: Bool = false,
        chooseFolder: @escaping () -> Void = {}, toggleClothesline: @escaping () -> Void = {},
        retryShortcuts: @escaping () -> Void = {}
    ) {
        self.preferences = preferences
        self.store = store
        self.lineState = lineState
        self.shortcuts = shortcuts
        self.chooseFolder = chooseFolder
        self.toggleClothesline = toggleClothesline
        self.retryShortcuts = retryShortcuts
        _tab = State(initialValue: tab)
        _showMoreOptions = State(initialValue: showMoreOptions)
    }

    private var configuration: Configuration { preferences.configuration }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch tab {
                    case .appearance: appearance
                    case .general: general
                    case .library: library
                    }
                }
                .padding(.horizontal, SettingsLayout.margin).padding(.top, 10).padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(tab)
        }
        .font(.system(size: 13))
        .tint(.primary)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 620, minHeight: 600)
        .onAppear { loginStatus = SMAppService.mainApp.status }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
        ) { _ in displays = NSScreen.screens }
        .confirmationDialog("Reset the look to Minimal?", isPresented: $confirmReset) {
            Button("Reset look") { preferences.configuration.apply(.minimal) }
        } message: {
            Text("Your folder, shortcuts, and how the line shows and hides stay the same.")
        }
    }

    // MARK: Header: the live line under a floating glass tab bar

    private var header: some View {
        GeometryReader { geometry in
            LivePreview(
                configuration: configuration, shots: Array(store.shots.prefix(4)), size: geometry.size)
        }
        .frame(height: SettingsLayout.headerHeight)
        .background(StoneBackdrop())
        .overlay(alignment: .top) {
            tabBar
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) { lineButton.padding(.trailing, 14) }
                .padding(.top, 10)
        }
        .overlay(alignment: .bottom) { Divider() }
    }

    /// Says what it does in words: an arrow alone read as Download.
    private var lineButton: some View {
        let showing = lineState.expanded
        return Button(action: toggleClothesline) {
            Label(showing ? "Hide line" : "Show line", systemImage: showing ? "eye.slash" : "eye")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12).frame(height: 34)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glass(in: Capsule())
        .help(showing ? "Tuck the clothesline away" : "Bring down the clothesline")
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases) { item in
                let selected = item == tab
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { tab = item }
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
                .buttonStyle(.plain)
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
        VStack(alignment: .leading, spacing: 0) {
            row("Style", alignment: .top) {
                HStack(spacing: 10) {
                    let active = configuration.matchingPreset
                    ForEach(AppearancePreset.allCases) { preset in
                        StyleCard(
                            preset: preset, shots: Array(store.shots.prefix(2)), selected: active == preset
                        ) { preferences.configuration.apply(preset) }
                    }
                }
            }
            divider
            row("Frame") {
                strip("Frame", FrameStyle.allCases, selection: configuration.frame) {
                    preferences.configuration.setFrame($0)
                }
            }
            row("Peg") {
                strip("Peg", [.wood, .tab, .binder, .none], selection: configuration.attachment) {
                    preferences.configuration.attachment = $0
                }
            }
            row("Line") {
                strip("Line", [.curved, .straight, .none], selection: configuration.rail) {
                    preferences.configuration.setRail($0)
                }
            }
            row("Size") { stepStrip("Size", ImageSizeStep.self) }
            row("Shadow") { stepStrip("Shadow", DepthStep.self) }
            row("Details") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Show filenames", isOn: $preferences.configuration.showNames)
                    Toggle("Sway gently", isOn: $preferences.configuration.sway)
                }
                .toggleStyle(.checkbox)
            }
            divider
            Button("Reset look to Minimal…") { confirmReset = true }
                .buttonStyle(.link).foregroundStyle(.secondary)
                .padding(.leading, SettingsLayout.labelWidth + SettingsLayout.columnGap).padding(.top, 10)
                .disabled(configuration.matchingPreset == .minimal)
        }
    }

    // MARK: General

    private var general: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("Show the line") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("When I point at the notch", isOn: $preferences.configuration.revealOnHover)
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
                    preferences.configuration.clickAction = $0
                }
            }
            divider
            row("Shortcuts") { shortcutControls }
            row("Startup") { startupControls }
            divider
            DisclosureGroup(isExpanded: $showMoreOptions) {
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
        .buttonStyle(.plain)
        .help("Keys you can use on the line")
        .accessibilityLabel("Keys you can use on the line")
        .popover(isPresented: $showLineKeys, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("After you click the line, or press \(KeyCombination.search.symbols):")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                    ForEach(SettingsLayout.lineKeys, id: \.key) { item in
                        GridRow {
                            Text(item.key).font(.system(size: 12, weight: .semibold))
                            Text(item.action).font(.system(size: 12))
                        }
                    }
                }
                Text("Keys typed in other apps always go to those apps.")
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
                .pickerStyle(.menu).labelsHidden().frame(width: 240)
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
                Toggle("Animate showing and hiding", isOn: $preferences.configuration.animate)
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
                strip("Order", SortOrder.allCases, selection: configuration.sortOrder) {
                    preferences.configuration.sortOrder = $0
                }
            }
            row("Show up to", hint: "Pinned screenshots are always shown and don’t count.") {
                Stepper(value: $preferences.configuration.maximumShots, in: 10...500, step: 10) {
                    Text("\(configuration.maximumShots) screenshots").monospacedDigit()
                }
                .fixedSize()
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

    private func strip<Value: SettingChoice>(
        _ label: String, _ options: [Value], selection: Value, select: @escaping (Value) -> Void
    ) -> some View {
        ChoiceStrip(
            label: label, options: options.map { ($0, $0.title) }, selection: selection, select: select)
    }

    private func stepStrip<Step: SettingStep>(_ label: String, _ type: Step.Type) -> some View {
        ChoiceStrip(
            label: label, options: Step.allCases.map { ($0, $0.title) },
            selection: Step.current(in: configuration)
        ) { step in step.apply(to: &preferences.configuration) }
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
    static let headerHeight: CGFloat = 182
    /// Where the line hangs from in the header: just below the floating tab bar.
    static let wireTop: CGFloat = 56
    static let lineKeys: [(key: String, action: String)] = [
        ("Space", "Quick Look"), ("Delete", "Move to Trash"), ("⌘C", "Copy"), ("⌘Z", "Put back"),
        ("⌘A", "Select all"), ("Esc", "Clear the selection or search"),
    ]
}

/// A row of mutually exclusive choices. The selected one is a solid pill in the text color, so the
/// control reads in monochrome, in light and dark appearance, and with Increase Contrast.
private struct ChoiceStrip<Value: Hashable>: View {
    let label: String
    let options: [(Value, String)]
    let selection: Value
    let select: (Value) -> Void
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                let selected = value == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { select(value) }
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
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(2)
        .background(Capsule().fill(.primary.opacity(0.06)))
        .overlay(Capsule().strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
        .fixedSize()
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
        .buttonStyle(.plain)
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
    var scaleLimit: CGFloat = 0.62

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
            let count = CGFloat(shots.count)
            let natural = count * configuration.slotWidth + (count - 1) * configuration.spacing + 56
            let scale = min(scaleLimit, size.width / max(1, natural))
            let width = size.width / scale
            let height = configuration.shelfHeight(for: width)
            ScreenshotStrip(configuration: configuration, shots: shots)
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

/// A quiet stone surface behind the line: pale in light appearance, graphite in dark.
private struct StoneBackdrop: View {
    var body: some View {
        LinearGradient(
            colors: [
                .adaptive(light: NSColor(white: 0.925, alpha: 1), dark: NSColor(white: 0.17, alpha: 1)),
                .adaptive(light: NSColor(white: 0.86, alpha: 1), dark: NSColor(white: 0.115, alpha: 1)),
            ],
            startPoint: .top, endPoint: .bottom)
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
