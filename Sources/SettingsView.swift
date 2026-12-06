import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var store: ScreenshotStore
    @ObservedObject var lineState: LineState
    var chooseFolder: () -> Void = {}
    var toggleClothesline: () -> Void = {}
    @State private var section = "Appearance"
    @State private var confirmReset = false
    private let sections = [
        ("Appearance", "paintbrush"), ("Behavior", "arrow.down.to.line"), ("Library", "photo.stack"),
    ]
    private let muted = Color(white: 0.70)
    private let sidebarWidth: CGFloat = 208
    private var configuration: Configuration { preferences.configuration }

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                sidebar
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(section).font(.system(size: 22, weight: .semibold))
                            Text(subtitle).font(.system(size: 12)).foregroundStyle(muted)
                        }
                        Spacer(minLength: 12)
                        Text("Auto-saved").font(.system(size: 11)).foregroundStyle(muted)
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
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(white: 0.035))
            }
        }
        .foregroundStyle(.white).preferredColorScheme(.dark)
        .frame(minWidth: 880, minHeight: 640)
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
                        section == name ? Color.white.opacity(0.08) : .clear,
                        in: RoundedRectangle(cornerRadius: 7)
                    )
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(section == name ? .white : muted)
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
            Text("Screenshots, within reach.").font(.system(size: 11)).foregroundStyle(muted)
                .padding(.top, 8).frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(16).frame(width: sidebarWidth)
        .background(Color(white: 0.065))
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
            HStack(spacing: 8) {
                Text("Presets").font(.system(size: 12, weight: .medium)).foregroundStyle(muted).padding(
                    .trailing, 6)
                ForEach(AppearancePreset.allCases) { preset in
                    Button(preset.rawValue) { preferences.configuration.apply(preset) }.controlSize(.regular)
                }
                Spacer(minLength: 8)
                Button("Reset…") { confirmReset = true }.controlSize(.small)
            }
            settingGroup("Images & attachments") {
                choice("Frame", selection: $preferences.configuration.frame)
                choice("Attachment", selection: $preferences.configuration.attachment)
                slider(
                    "Image height", value: $preferences.configuration.imageHeight, range: 72...220, unit: "pt"
                )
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
            }
            settingGroup("Clothesline") {
                choice("Line style", selection: $preferences.configuration.rail)
                if configuration.rail != .none {
                    slider(
                        "Line opacity", value: $preferences.configuration.railOpacity, range: 0...1,
                        percent: true)
                }
            }
            Text("Original uses the wooden pegs and white photo paper.").font(.system(size: 11))
                .foregroundStyle(muted)
        }
    }

    private func preview(width: CGFloat) -> some View {
        // Fit all three previews, even with the largest images and widest paper frame.
        let count = max(1, min(3, store.shots.count))
        let maximumCardWidth =
            configuration.imageHeight * 2.4
            + (configuration.frame == .photo ? configuration.paperWidth * 2 : 0)
        let naturalWidth = CGFloat(count) * maximumCardWidth + CGFloat(count - 1) * configuration.spacing
        let scale = min(0.72, width / max(1, naturalWidth))
        let height = configuration.cardHeight + 46
        return VStack(alignment: .leading, spacing: 8) {
            Text("Live preview").font(.system(size: 11, weight: .medium)).foregroundStyle(muted)
            Group {
                if store.shots.isEmpty {
                    VStack(spacing: 8) {
                        Attachment(style: configuration.attachment, scale: configuration.clipScale)
                        Text("Your screenshots will appear here").font(.system(size: 12))
                    }.frame(width: width, height: 120)
                } else {
                    ScreenshotStrip(
                        configuration: configuration, shots: Array(store.shots.prefix(3)),
                        centersShortCollection: true
                    )
                    .frame(width: width / scale, height: height)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: width, height: height * scale, alignment: .topLeading)
                    .clipped()
                }
            }
            .foregroundStyle(configuration.ink)
            .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 9))
            .allowsHitTesting(false)
        }
    }

    private var behavior: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingGroup("Reveal & hide") {
                helpText(
                    "Hover in the middle of the menu bar or over the Kodi icon to reveal the line. Move onto your images to use them, or move away to tuck them out of sight."
                )
                toggle("Reveal on menu-bar hover", isOn: $preferences.configuration.revealOnHover)
                toggle("Hide when the pointer leaves", isOn: $preferences.configuration.autoHide)
                if configuration.autoHide {
                    slider(
                        "Hide after", value: $preferences.configuration.hideDelay, range: 0.2...5, unit: "s")
                }
                toggle("Start tucked away", isOn: $preferences.configuration.startFolded)
                toggle("Keep above other windows", isOn: $preferences.configuration.keepOnTop)
            }
            settingGroup("Position") {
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
                        Text("Primary display").tag("primary")
                        ForEach(NSScreen.screens, id: \.kodiID) { screen in
                            Text(screen.localizedName).tag(screen.kodiID)
                        }
                    }.labelsHidden().frame(maxWidth: .infinity)
                }
                helpText("Disconnected displays fall back to the primary display.")
            }
            settingGroup("Motion") {
                toggle("Animate dropping & retracting", isOn: $preferences.configuration.animate)
                toggle("Gently sway images", isOn: $preferences.configuration.sway)
                helpText("Kodi respects the macOS Reduce Motion setting.")
            }
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingGroup("Screenshot folder") {
                Text(store.folder.path).font(.system(size: 12)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).padding(.vertical, 8)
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
                helpText("Files in your folder are kept when you change this limit.")
                Button("Refresh screenshots") { store.reload() }.padding(.top, 10)
            }
        }
    }

    private func settingGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content)
        -> some View
    {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 13, weight: .semibold)).padding(.bottom, 10)
            content()
        }
        .font(.system(size: 12)).controlSize(.regular)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.075), in: RoundedRectangle(cornerRadius: 9))
    }
    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 20) {
            Text(title).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 8)
            content().frame(width: 244, alignment: .trailing)
        }.frame(minHeight: 34)
    }
    private func helpText(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(muted)
            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 7)
    }
    private func choice<T: SettingChoice>(_ title: String, selection: Binding<T>) -> some View {
        row(title) {
            Picker(title, selection: selection) { ForEach(Array(T.allCases)) { Text($0.rawValue).tag($0) } }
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
