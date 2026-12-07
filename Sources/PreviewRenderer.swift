import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Local developer preview. Uses generated fixtures, never the user's screenshot library.
@MainActor
enum PreviewRenderer {
    private static var windows: [NSWindow] = []
    static func requestedDirectory(in arguments: [String]) throws -> String? {
        guard let index = arguments.firstIndex(of: "--preview") else { return nil }
        guard arguments.count > index + 1, !arguments[index + 1].isEmpty,
            !arguments[index + 1].hasPrefix("--")
        else { throw PreviewArgumentsError.missingDirectory }
        return arguments[index + 1]
    }

    static func run(directory: String) {
        Task { @MainActor in
            do {
                try await render(directory: directory)
                NSApplication.shared.terminate(nil)
            } catch { fail(error) }
        }
    }

    private static func render(directory: String) async throws {
        let output = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let fixtureFolder = output.appendingPathComponent("fixtures")
        let fixtures = try makeFixtures(in: fixtureFolder)
        let preferences = Preferences(defaults: MemoryPreferencesStorage())
        preferences.configuration.customFolder = fixtureFolder.path
        let store = ScreenshotStore(configuration: preferences.configuration, monitoring: false)
        store.loadPreview(fixtures)
        let state = LineState()
        state.expanded = true
        state.fullHeight = preferences.configuration.shelfHeight(for: 940)
        state.visibleHeight = state.fullHeight
        let shelfWindow = host(
            ShelfView(preferences: preferences, store: store, state: state)
                .frame(width: 940, height: state.fullHeight),
            size: NSSize(width: 940, height: state.fullHeight))
        // Every Settings tab, in light and dark appearance, plus General with More options open.
        // Each window fits its content, as the real Settings window does.
        let settingsSize = NSSize(width: 680, height: 780)
        var settingsPages: [(NSWindow, String)] = []
        let pages: [(SettingsTab, Bool, String)] = [
            (.appearance, false, "appearance"), (.general, false, "general"),
            (.general, true, "general-more"), (.library, false, "library"),
        ]
        for (tab, more, name) in pages {
            for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                let fitted = WindowBox()
                let settings = SettingsView(
                    preferences: preferences, store: store, lineState: state, shortcuts: ShortcutStatus(),
                    tab: tab, showMoreOptions: more,
                    fitHeight: { height, _ in fitted.fit(height) })
                let window = host(
                    settings.frame(width: settingsSize.width).frame(maxHeight: .infinity)
                        .environment(\.prefersGlassFallback, true),
                    size: settingsSize)
                fitted.attach(window)
                window.appearance = NSAppearance(named: appearance)
                settingsPages.append((window, "settings-\(name)-\(suffix).png"))
            }
        }
        // A look changed by hand, which matches no style.
        let custom = Preferences(defaults: MemoryPreferencesStorage())
        custom.configuration = preferences.configuration
        custom.configuration.setFrame(.borderless)
        custom.configuration.attachment = .tab
        let customBox = WindowBox()
        let customWindow = host(
            SettingsView(
                preferences: custom, store: store, lineState: state, shortcuts: ShortcutStatus(),
                fitHeight: { height, _ in customBox.fit(height) }
            )
            .frame(width: settingsSize.width).frame(maxHeight: .infinity)
            .environment(\.prefersGlassFallback, true),
            size: settingsSize)
        customBox.attach(customWindow)
        settingsPages.append((customWindow, "settings-appearance-custom-dark.png"))
        windows = [shelfWindow] + settingsPages.map(\.0)
        // Give asynchronous thumbnails and native layout a turn on the run loop.
        try await Task.sleep(for: .seconds(2))
        try capture(shelfWindow, to: output.appendingPathComponent("shelf-minimal.png"))
        for (window, file) in settingsPages { try capture(window, to: output.appendingPathComponent(file)) }
        preferences.configuration.apply(.classic)
        state.fullHeight = preferences.configuration.shelfHeight(for: 940)
        state.visibleHeight = state.fullHeight
        let classic = host(
            ShelfView(preferences: preferences, store: store, state: state)
                .frame(width: 940, height: state.fullHeight),
            size: NSSize(width: 940, height: state.fullHeight))
        windows.append(classic)
        try await Task.sleep(for: .seconds(1))
        try capture(classic, to: output.appendingPathComponent("shelf-original.png"))
        print("Native previews saved to \(output.path)")
    }

    private static func fail(_ error: Error) {
        fputs("Preview failed: \(error)\n", stderr)
        exit(1)
    }
    private static func host<V: View>(_ view: V, size: NSSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.appearance = NSAppearance(named: .darkAqua)
        let hosting = NSHostingView(rootView: view)
        window.contentView = hosting
        window.setContentSize(size)
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        return window
    }
    private static func capture(_ window: NSWindow, to url: URL) throws {
        guard let view = window.contentView else { throw CocoaError(.fileWriteUnknown) }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }
    static func makeFixtures(in folder: URL) throws -> [Shot] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let labels = [
            "A quiet place", "Build notes", "Weekend plans", "A little inspiration", "Capture ideas",
        ]
        for (index, title) in labels.enumerated() {
            let image = NSImage(size: NSSize(width: 640, height: 420), flipped: false) { rect in
                let backgrounds = [
                    NSColor(red: 0.28, green: 0.40, blue: 0.38, alpha: 1), NSColor(white: 0.09, alpha: 1),
                    NSColor(white: 0.92, alpha: 1), NSColor(red: 0.63, green: 0.39, blue: 0.29, alpha: 1),
                    NSColor(white: 0.15, alpha: 1),
                ]
                backgrounds[index].setFill()
                rect.fill()
                let ink = index == 2 ? NSColor.black : .white
                (title as NSString).draw(
                    at: NSPoint(x: 40, y: 320),
                    withAttributes: [
                        .font: NSFont.systemFont(ofSize: 32, weight: .medium), .foregroundColor: ink,
                    ])
                if index == 0 || index == 3 {
                    NSColor(white: 1, alpha: 0.18).setFill()
                    let hill = NSBezierPath()
                    hill.move(to: .zero)
                    hill.line(to: NSPoint(x: 220, y: 250))
                    hill.line(to: NSPoint(x: 450, y: 0))
                    hill.close()
                    hill.fill()
                    NSColor(white: 1, alpha: 0.12).setFill()
                    let second = NSBezierPath()
                    second.move(to: NSPoint(x: 200, y: 0))
                    second.line(to: NSPoint(x: 470, y: 220))
                    second.line(to: NSPoint(x: 640, y: 0))
                    second.close()
                    second.fill()
                } else {
                    for row in 0..<6 {
                        ink.withAlphaComponent(row == 0 ? 0.7 : 0.2).setFill()
                        NSRect(x: 40, y: 260 - row * 34, width: 220 + ((row + index) % 3) * 80, height: 10)
                            .fill()
                    }
                }
                ("Kodi preview fixture" as NSString).draw(
                    at: NSPoint(x: 40, y: 24),
                    withAttributes: [
                        .font: NSFont.systemFont(ofSize: 14), .foregroundColor: ink.withAlphaComponent(0.7),
                    ])
                return true
            }
            guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                let png = bitmap.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: folder.appendingPathComponent("Screenshot \(index + 1).png"))
        }
        // Unusual shapes: a very wide terminal capture and a tall phone-style capture.
        for (name, size) in [
            ("Screenshot wide.png", NSSize(width: 1600, height: 330)),
            ("Screenshot tall.png", NSSize(width: 300, height: 900)),
        ] {
            let image = NSImage(size: size, flipped: false) { rect in
                NSColor(white: 0.12, alpha: 1).setFill()
                rect.fill()
                NSColor(white: 1, alpha: 0.55).setFill()
                for row in 0..<Int(rect.height / 36) {
                    NSRect(
                        x: 24, y: rect.height - 40 - CGFloat(row) * 36,
                        width: rect.width * (0.25 + 0.1 * CGFloat(row % 5)), height: 10
                    ).fill()
                }
                return true
            }
            guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                let png = bitmap.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: folder.appendingPathComponent(name))
        }
        return try ScreenshotScanner.scan(folder: folder, allImages: false, order: .newest, limit: 10)
    }
}

/// The preview process never constructs the normal app controller or persistent preferences.
@MainActor
final class PreviewApplicationDelegate: NSObject, NSApplicationDelegate {
    private let directory: String
    init(directory: String) { self.directory = directory }
    func applicationDidFinishLaunching(_ notification: Notification) {
        PreviewRenderer.run(directory: directory)
    }
}

private enum PreviewArgumentsError: LocalizedError {
    case missingDirectory
    var errorDescription: String? { "Usage: Kodi --preview /path/to/output-directory" }
}

/// Lets a preview's Settings view resize the window that hosts it, including a fit requested while
/// the window was still being built.
@MainActor
private final class WindowBox {
    private weak var window: NSWindow?
    private var height: CGFloat?

    func fit(_ value: CGFloat) {
        height = value.rounded(.up)
        apply()
    }

    func attach(_ value: NSWindow) {
        window = value
        apply()
    }

    private func apply() {
        guard let window, let height else { return }
        window.setContentSize(NSSize(width: window.frame.width, height: height))
    }
}
