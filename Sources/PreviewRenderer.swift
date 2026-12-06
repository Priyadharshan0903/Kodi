import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Local developer preview. Uses generated fixtures, never the user's screenshot library.
@MainActor
enum PreviewRenderer {
    private static var windows: [NSWindow] = []
    static func run(directory: String) {
        do {
            let output = URL(fileURLWithPath: directory)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let fixtures = try makeFixtures(in: output.appendingPathComponent("fixtures"))
            let preferences = Preferences(defaults: UserDefaults(suiteName: "local.kodi.preview")!)
            preferences.configuration = Configuration()
            let store = ScreenshotStore(configuration: Configuration(), monitoring: false)
            store.loadPreview(fixtures)
            let state = LineState()
            state.expanded = true
            state.fullHeight = Configuration().shelfHeight
            state.visibleHeight = Configuration().shelfHeight
            let shelf = ShelfView(preferences: preferences, store: store, state: state)
                .frame(width: 940, height: Configuration().shelfHeight)
            let settings = SettingsView(preferences: preferences, store: store)
                .frame(width: 940, height: 760)
            let shelfWindow = host(shelf, size: NSSize(width: 940, height: Configuration().shelfHeight))
            let settingsWindow = host(settings, size: NSSize(width: 940, height: 760))
            windows = [shelfWindow, settingsWindow]
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                do {
                    try capture(shelfWindow, to: output.appendingPathComponent("shelf-minimal.png"))
                    try capture(settingsWindow, to: output.appendingPathComponent("settings-appearance.png"))
                    preferences.configuration.apply(.classic)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        do {
                            // Rebuild with the preset's own intrinsic shelf height.
                            state.fullHeight = preferences.configuration.shelfHeight
                            state.visibleHeight = state.fullHeight
                            let classic = host(ShelfView(preferences: preferences, store: store, state: state)
                                .frame(width: 940, height: preferences.configuration.shelfHeight),
                                size: NSSize(width: 940, height: preferences.configuration.shelfHeight))
                            windows.append(classic)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                do {
                                    try capture(classic, to: output.appendingPathComponent("shelf-original.png"))
                                    print("Native previews saved to \(output.path)")
                                    NSApplication.shared.terminate(nil)
                                } catch { fail(error) }
                            }
                        }
                    }
                } catch { fail(error) }
            }
        } catch { fail(error) }
    }
    private static func fail(_ error: Error) {
        fputs("Preview failed: \(error)\n", stderr)
        exit(1)
    }
    private static func host<V: View>(_ view: V, size: NSSize) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.backgroundColor = .clear; window.isOpaque = false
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
        view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }
    static func makeFixtures(in folder: URL) throws -> [Shot] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let labels = ["A quiet place", "Build notes", "Weekend plans", "A little inspiration", "Capture ideas"]
        for (index, title) in labels.enumerated() {
            let image = NSImage(size: NSSize(width: 640, height: 420), flipped: false) { rect in
                let backgrounds = [NSColor(red: 0.28, green: 0.40, blue: 0.38, alpha: 1), NSColor(white: 0.09, alpha: 1), NSColor(white: 0.92, alpha: 1), NSColor(red: 0.63, green: 0.39, blue: 0.29, alpha: 1), NSColor(white: 0.15, alpha: 1)]
                backgrounds[index].setFill(); rect.fill()
                let ink = index == 2 ? NSColor.black : .white
                (title as NSString).draw(at: NSPoint(x: 40, y: 320), withAttributes: [.font: NSFont.systemFont(ofSize: 32, weight: .medium), .foregroundColor: ink])
                if index == 0 || index == 3 {
                    NSColor(white: 1, alpha: 0.18).setFill()
                    let hill = NSBezierPath(); hill.move(to: .zero); hill.line(to: NSPoint(x: 220, y: 250)); hill.line(to: NSPoint(x: 450, y: 0)); hill.close(); hill.fill()
                    NSColor(white: 1, alpha: 0.12).setFill()
                    let second = NSBezierPath(); second.move(to: NSPoint(x: 200, y: 0)); second.line(to: NSPoint(x: 470, y: 220)); second.line(to: NSPoint(x: 640, y: 0)); second.close(); second.fill()
                } else {
                    for row in 0..<6 {
                        ink.withAlphaComponent(row == 0 ? 0.7 : 0.2).setFill()
                        NSRect(x: 40, y: 260 - row * 34, width: 220 + ((row + index) % 3) * 80, height: 10).fill()
                    }
                }
                ("Kodi preview fixture" as NSString).draw(at: NSPoint(x: 40, y: 24), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: ink.withAlphaComponent(0.7)])
                return true
            }
            guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: folder.appendingPathComponent("Screenshot \(index + 1).png"))
        }
        return try ScreenshotScanner.scan(folder: folder, allImages: false, order: .newest, limit: 10)
    }
}
