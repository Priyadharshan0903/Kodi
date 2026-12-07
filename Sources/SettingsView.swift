import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var store: ScreenshotStore
    @ObservedObject var lineState: LineState
    @ObservedObject var shortcuts: ShortcutStatus
    var chooseFolder: () -> Void = {}
    var toggleClothesline: () -> Void = {}
    var retryShortcuts: () -> Void = {}
    @State private var section = "Appearance"
    @State private var confirmReset = false
    private let sections = [
        ("Appearance", "paintbrush"), ("Behavior", "arrow.down.to.line"), ("Library", "photo.stack"),
    ]
    private let ink = Color(red: 0.08, green: 0.17, blue: 0.16)
    private let muted = Color(red: 0.30, green: 0.38, blue: 0.35)
    private let paper = Color(red: 0.965, green: 0.964, blue: 0.94)
    private let sage = Color(red: 0.89, green: 0.92, blue: 0.88)
    private let teal = Color(red: 0.09, green: 0.30, blue: 0.30)
    @State private var showFineAdjustments = false
    @State private var showPlacement = false
    @State private var displays = NSScreen.screens
    @State private var showMotion = false
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    private let sidebarWidth: CGFloat = 208
    private var configuration: Configuration { preferences.configuration }

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                sidebar
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(section).font(.system(size: 26, weight: .semibold)).accessibilityAddTraits(
                                .isHeader)
                            Text(subtitle).font(.system(size: 12)).foregroundStyle(muted)
                        }
                        Spacer(minLength: 12)
                        if section == "Appearance" {
                            Button("Reset appearance…") { confirmReset = true }
                                .controlSize(.small)
                        }
                    }.padding(24)
                    if section == "Appearance" {
                        preview(width: max(200, geometry.size.width - sidebarWidth - 48))
                            .padding(.horizontal, 24).padding(.bottom, 18)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if section == "Appearance" {
                                appearance
                            } else if section == "Behavior" {
                                behavior
                            } else {
                                library
                            }
                        }.padding(.horizontal, 24).padding(.bottom, 24)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.id(section)
                    .onAppear { loginStatus = SMAppService.mainApp.status }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(paper)
            }
        }
        .foregroundStyle(ink).tint(teal).preferredColorScheme(.light)
        .frame(minWidth: 880, minHeight: 640)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = NSScreen.screens
        }
        .confirmationDialog("Reset appearance to Minimal?", isPresented: $confirmReset) {
            Button("Reset appearance") { preferences.configuration.apply(.minimal) }
        } message: {
            Text("Your folder and reveal behavior will be kept.")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon).resizable().scaledToFit()
                        .frame(width: 32, height: 32).accessibilityHidden(true)
                }
                Text("Kodi").font(.system(size: 21, weight: .semibold))
            }.padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 26)
            ForEach(sections, id: \.0) { name, symbol in
                Button {
                    section = name
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: symbol).font(.system(size: 14)).frame(width: 18)
                        Text(name).font(.system(size: 13, weight: section == name ? .semibold : .regular))
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(
                        section == name ? Color.white.opacity(0.88) : .clear,
                        in: RoundedRectangle(cornerRadius: 7)
                    )
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(section == name ? teal : muted)
                    .accessibilityAddTraits(section == name ? .isSelected : [])
            }
            Spacer()
            Button(action: toggleClothesline) {
                Label(
                    lineState.expanded ? "Hide clothesline" : "Show clothesline",
                    systemImage: lineState.expanded ? "arrow.up.to.line" : "arrow.down.to.line"
                )
                .font(.system(size: 12)).lineLimit(1)
                .frame(maxWidth: .infinity).padding(.vertical, 8)
            }.buttonStyle(.bordered).controlSize(.regular)
        }
        .padding(16).frame(width: sidebarWidth)
        .background(sage)
    }

    private var subtitle: String {
        switch section {
        case "Appearance": return "Choose the frames, pegs, and details of your line."
        case "Behavior": return "Choose when your clothesline appears."
        default: return "Choose where your screenshots come from."
        }
    }

    private var appearance: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingGroup("Clothesline style") {
                HStack(spacing: 6) {
                    let active = AppearancePreset.allCases.first { preset in
                        var candidate = configuration
                        candidate.apply(preset)
                        return candidate == configuration
                    }
                    ForEach(AppearancePreset.allCases) { preset in
                        Button {
                            preferences.configuration.apply(preset)
                        } label: {
                            Text(preset.title)
                                .font(.system(size: 13, weight: .medium))
                                .frame(minWidth: 68).padding(.horizontal, 8).padding(.vertical, 6)
                                .foregroundStyle(active == preset ? Color.white : ink)
                                .background(active == preset ? teal : sage, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active == preset ? .isSelected : [])
                    }
                    if active == nil { Text("Custom").foregroundStyle(muted) }
                }.padding(.bottom, 10)
                choice("Frame", selection: $preferences.configuration.frame)
                choice("Attachment", selection: $preferences.configuration.attachment)
                choice("Line style", selection: $preferences.configuration.rail)
                slider(
                    "Image height", value: $preferences.configuration.imageHeight, range: 72...220, unit: "pt"
                )
            }
            detailGroup("Fine adjustments", expanded: $showFineAdjustments) {
                slider("Spacing", value: $preferences.configuration.spacing, range: 8...48, unit: "pt")
                slider(
                    "Corner radius", value: $preferences.configuration.cornerRadius, range: 0...24, unit: "pt"
                )
                if configuration.frame == .photo {
                    slider(
                        "Paper border", value: $preferences.configuration.paperWidth, range: 2...16,
                        unit: "pt")
                }
                if configuration.attachment != .none {
                    slider(
                        "Attachment size", value: $preferences.configuration.clipScale, range: 0.4...1.2,
                        percent: true)
                }
                slider(
                    "Image opacity", value: $preferences.configuration.imageOpacity, range: 0.4...1,
                    percent: true)
                slider("Shadow", value: $preferences.configuration.shadow, range: 0...0.5, percent: true)
                toggle("Show filenames", isOn: $preferences.configuration.showNames)
                if configuration.rail != .none {
                    slider(
                        "Line opacity", value: $preferences.configuration.railOpacity, range: 0...1,
                        percent: true)
                }
            }
        }
    }

    private func preview(width: CGFloat) -> some View {
        // Fit all three previews, even with the largest images and widest paper frame.
        let count = max(1, min(3, store.shots.count))
        let naturalWidth = CGFloat(count) * configuration.slotWidth + CGFloat(count - 1) * configuration.spacing + 56
        let scale = min(0.72, width / max(1, naturalWidth))
        let height = configuration.shelfHeight(for: width / scale)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Live preview").font(.system(size: 11, weight: .medium)).foregroundStyle(muted)
            Group {
                if store.shots.isEmpty {
                    VStack(spacing: 8) {
                        Attachment(style: configuration.attachment, scale: configuration.clipScale)
                        Text("Take a screenshot to see it on your clothesline.").font(.system(size: 12))
                    }.frame(width: width, height: 120)
                } else {
                    ScreenshotStrip(
                        configuration: configuration, shots: Array(store.shots.prefix(3))
                    )
                    .frame(width: width / scale, height: height)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: width, height: height * scale, alignment: .topLeading)
                    .clipped()
                }
            }
            .foregroundStyle(configuration.isLight ? ink : .white)
            .background(configuration.isLight ? sage : teal)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .allowsHitTesting(false)
        }
    }

    private var behavior: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingGroup("Reveal & hide") {
                helpText(
                    "Rest the pointer at the camera notch to reveal your screenshots. On a display without a notch, use the top center of the menu bar."
                )
                toggle("Reveal on menu-bar hover", isOn: $preferences.configuration.revealOnHover)
                if configuration.revealOnHover {
                    slider("Hover area width", value: $preferences.configuration.hoverWidthScale,
                           range: Configuration.hoverWidthRange, percent: true)
                    toggle("Also reveal over the Kodi icon", isOn: $preferences.configuration.revealOnIconHover)
                }
                toggle("Hide when the pointer leaves", isOn: $preferences.configuration.autoHide)
                if configuration.autoHide {
                    slider(
                        "Hide after", value: $preferences.configuration.hideDelay, range: 0.2...5, unit: "s")
                }
                toggle("Start tucked away", isOn: $preferences.configuration.startFolded)
                toggle("Keep above other windows", isOn: $preferences.configuration.keepOnTop)
            }
            settingGroup("Startup") {
                toggle(
                    "Open at login",
                    isOn: Binding(
                        get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                        set: { setOpenAtLogin($0) }))
                if loginStatus == .requiresApproval {
                    helpText("macOS needs your approval in System Settings › General › Login Items.")
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                        .padding(.bottom, 6)
                } else if let loginError {
                    helpText(loginError)
                } else {
                    helpText("Kodi starts quietly in the menu bar after you log in, so your line is ready.")
                }
            }
            settingGroup("Keyboard") {
                toggle(
                    "\(KeyCombination.toggleLine.symbols) shows or hides, \(KeyCombination.search.symbols) searches",
                    isOn: $preferences.configuration.globalShortcuts)
                if configuration.globalShortcuts, let message = shortcuts.message {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text(message).font(.system(size: 12)).foregroundStyle(ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Try again", action: retryShortcuts)
                    }
                    .padding(.vertical, 4)
                }
                helpText(
                    "These work from any app. After you click the line or press ⌃⌥F: Space opens Quick Look, Delete moves to Trash, ⌘C copies, ⌘Z puts back, ⌘A selects all, and Escape clears. Keys typed in other apps are never taken. ⌘-click or ⇧-click screenshots to select several."
                )
            }
            settingGroup("Browsing the line") {
                toggle("Reverse horizontal scrolling", isOn: $preferences.configuration.reverseHorizontalScrolling)
                helpText("Kodi follows your Mac’s scrolling direction by default. On a long clothesline, use Jump to shot to go straight to a screenshot.")
            }
            settingGroup("Clicking a screenshot") {
                choice("When clicked", selection: $preferences.configuration.clickAction)
                helpText(
                    "Copy image places the picture on the clipboard and shows “Copied”. The right-click menu always offers Open, Show in Finder and both copy actions."
                )
            }
            detailGroup("Position & display", expanded: $showPlacement) {
                toggle(
                    "Use full display width",
                    isOn: Binding(
                        get: { configuration.shelfWidth == 0 },
                        set: { preferences.configuration.shelfWidth = $0 ? 0 : 1200 }))
                if configuration.shelfWidth != 0 {
                    slider(
                        "Clothesline width", value: $preferences.configuration.shelfWidth, range: 420...3200,
                        unit: "pt")
                }
                slider(
                    "Space below menu bar",
                    value: Binding(
                        get: { configuration.verticalPosition * 72 },
                        set: { preferences.configuration.verticalPosition = $0 / 72 }), range: 0...72,
                    unit: "pt")
                row("Display") {
                    Picker("Display", selection: $preferences.configuration.screenID) {
                        Text("Display under pointer").tag(Configuration.pointerDisplay)
                        Text("Primary display").tag("primary")
                        ForEach(displays, id: \.kodiID) { screen in
                            Text(screen.localizedName).tag(screen.kodiID)
                        }
                        if configuration.screenID != Configuration.pointerDisplay, configuration.screenID != "primary",
                           !displays.contains(where: { $0.kodiID == configuration.screenID }) {
                            Text("Disconnected display").tag(configuration.screenID)
                        }
                    }.labelsHidden().frame(maxWidth: .infinity)
                }
                helpText(configuration.screenID == Configuration.pointerDisplay
                    ? "Hover at the top center of either display to open the clothesline there."
                    : "Disconnected displays fall back to the primary display.")
            }
            detailGroup("Motion", expanded: $showMotion) {
                toggle("Animate dropping & retracting", isOn: $preferences.configuration.animate)
                toggle("Gently sway images", isOn: $preferences.configuration.sway)
                helpText("Kodi respects the macOS Reduce Motion setting.")
            }
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingGroup("Screenshot folder") {
                Label {
                    Text((store.folder.path as NSString).abbreviatingWithTildeInPath)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "folder").foregroundStyle(teal)
                }.padding(.bottom, 10)
                HStack {
                    Button("Choose folder…", action: chooseFolder)
                    Button("Use macOS location") { preferences.configuration.customFolder = "" }.disabled(
                        configuration.customFolder.isEmpty)
                }.padding(.bottom, 8)
                helpText(
                    configuration.customFolder.isEmpty
                        ? "Following the macOS screenshot location." : "Using your selected folder.")
                toggle("Include all images", isOn: $preferences.configuration.includeAllImages)
                helpText("Include imported images and screenshots without capture metadata.")
            }
            settingGroup("Collection") {
                choice("Sort order", selection: $preferences.configuration.sortOrder)
                row("Screenshot limit") {
                    Stepper(
                        "\(configuration.maximumShots)", value: $preferences.configuration.maximumShots,
                        in: 10...500, step: 10
                    )
                    .monospacedDigit().fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
                }
                helpText(
                    "Files in your folder are kept when you change this limit. Pinned screenshots are always shown and don’t count toward it."
                )
                row("Pinned in this folder") {
                    let folderPins = store.folderPins.count
                    HStack(spacing: 12) {
                        Text("\(folderPins)").monospacedDigit().foregroundStyle(muted)
                        Button("Unpin all") { store.unpinAllInFolder() }.disabled(folderPins == 0)
                    }.frame(maxWidth: .infinity, alignment: .trailing)
                }
                Button("Refresh screenshots") { store.reload() }.padding(.top, 10)
            }
        }
    }

    private func settingGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content)
        -> some View
    {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader).padding(.bottom, 10)
            content()
        }
        .font(.system(size: 12)).controlSize(.regular)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
    }
    private func detailGroup<Content: View>(
        _ title: String, expanded: Binding<Bool>, @ViewBuilder content: () -> Content
    ) -> some View {
        let rows = VStack(alignment: .leading, spacing: 0, content: content)
        return DisclosureGroup(isExpanded: expanded) {
            rows.font(.system(size: 12)).padding(.top, 8)
        } label: {
            Text(title).font(.headline)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
    }
    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 20) {
            Text(title).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 8)
            content().frame(width: 244, alignment: .trailing)
        }.frame(minHeight: 34)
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
            loginError = "Couldn’t change Open at login: \(error.localizedDescription) Move Kodi.app to Applications and try again."
        }
        loginStatus = SMAppService.mainApp.status
    }

    private func helpText(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(muted)
            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 7)
    }
    private func choice<T: SettingChoice>(_ title: String, selection: Binding<T>) -> some View {
        row(title) {
            Picker(title, selection: selection) { ForEach(Array(T.allCases)) { Text($0.title).tag($0) } }
                .labelsHidden().frame(maxWidth: .infinity).accessibilityLabel(title)
        }
    }
    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 12)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
                .accessibilityLabel(title)
        }.frame(minHeight: 34)
    }
    private func slider(
        _ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String = "",
        percent: Bool = false
    ) -> some View {
        row(title) {
            HStack(spacing: 12) {
                Slider(value: value, in: range).controlSize(.small).accessibilityLabel(title)
                Text(
                    percent
                        ? "\(Int((value.wrappedValue * 100).rounded()))%"
                        : unit == "s"
                            ? String(format: "%.1f s", value.wrappedValue)
                            : "\(Int(value.wrappedValue.rounded())) \(unit)"
                )
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(muted)
                .frame(width: 48, alignment: .trailing)
            }
        }
    }
}

extension NSScreen {
    var kodiID: String {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? "primary"
    }
}
