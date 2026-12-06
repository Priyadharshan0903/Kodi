# Kodi

A native macOS screenshot clothesline. Rest the pointer in the middle of the menu bar, or over 🧺, and your screenshots drop into reach. Move away and the line slides back above the screen.

## Run

Requires macOS 14 or later and the Xcode command line tools. No dependencies, server, account, or network connection.

```sh
./build.sh                # compile, ad-hoc sign, and open Kodi.app
./build.sh --no-open      # compile without launching
./test.sh                # executable core checks
```

Builds for the current Mac's architecture with a macOS 14 deployment target. Launching a new build asks older `local.kodi` instances to quit. The original basket emoji is retained in the menu bar and packaged as the application icon for Finder and the application switcher.

## Use the clothesline

- Rest your pointer in the middle of the menu bar, or over the basket, for 0.3 seconds. The line drops down below the menu bar.
- Move onto a screenshot to use it. The line stays open while your pointer is over its area or crossing from the menu bar.
- Move away to tuck the line out of sight after a short delay. The hidden window is removed and does not catch clicks.
- Click a screenshot to open it. Drag it into another app to share the file.
- Right-click a screenshot for Open, Show in Finder, Copy image, Copy file, and Move to Trash.
- Open Settings or manually show/hide the line from the 🧺 menu. Right-clicking an empty part of the line also offers Settings and Hide.

The desktop view draws only the clothesline, pegs, and screenshots. There is no enclosing panel, title bar, footer, or edge tab. The default is a full-display curved wire, original wooden pegs, borderless images, and a transparent background. Files stay in their source folder. Move to Trash uses macOS Trash and leaves recovery to Finder.

## Customize

Appearance has three starting looks and individual controls:

- **Minimal:** original wooden pegs, curved line, borderless images, no continuous sway.
- **Gallery:** larger borderless images without attachments or a line, with filenames.
- **Original:** the original hand-drawn wooden peg, white photo paper, curved line, and gentle sway.

Settings keeps a scaled live preview above the scrolling controls, uses a fixed-width navigation sidebar, and aligns compact control rows. The wire and scrolling images extend to the edges of the line window. Binder clips have a light outline and highlighted metal arms for contrast against dark screenshots.

Controls include image height, spacing, corner radius, paper border, attachment style and size, opacity, shadow, filenames, and line style/opacity. Every look floats directly on the desktop. Appearance presets preserve folder and reveal behavior preferences.

Behavior includes menu-bar hover reveal, automatic hiding and delay, start tucked away, keep above windows, full-display or custom centered width, space below the menu bar, display selection, drop/retract animation, and sway. macOS Reduce Motion overrides animations. The initial state is hidden; hover over the basket to discover the line. Disable automatic hiding to leave it on screen.

Library includes a folder chooser, following the macOS screenshot folder, all-image mode, sorting, and a 10–500 screenshot display limit.

Kodi follows macOS's screenshot folder, falling back to Desktop. macOS may ask for access to that folder. Screenshot detection uses macOS metadata or the English `Screenshot` / `Screen Shot` filename prefixes. For imported files without metadata or localized names, enable Include all images. Scanning is nonrecursive and ignores hidden files and directories. PNG, JPG, JPEG, HEIC, TIF, TIFF and WebP extensions are recognized; decoding depends on macOS ImageIO support.

## Performance

Directory changes trigger a debounced background scan. A 30-second safety scan runs while the line or Settings is open to detect in-place edits and recover from folder changes; it stops while hidden. Revealing the line refreshes it. Thumbnail decoding uses two utility workers, orientation-aware downsampling, a cache with 48 MiB cost and 100-entry limits, and keys that include modification time, size, and resolution. Offscreen views release their images; cancelled requests skip queued decoding. Finding the newest files still enumerates the folder.

Reveal uses mouse-only local/global event monitoring. No keyboard event capture, Accessibility request, or transparent window over the menu bar is needed. A slow pointer-position fallback is used only if a global mouse monitor cannot be installed.

## Source and migration

`Kodi.swift` is the entry point. `Sources/` contains preferences, discovery/caching, native clothesline control, SwiftUI views, the original peg, and a developer preview renderer. Preferences use `local.kodi`, key `kodi.configuration.v2`.

Preferences from the earlier drawer layout migrate automatically to the top-hover clothesline. The selected folder, display, sorting, and collection limit are preserved. The one-time migration marker is `kodi.topClothesline.v1`.

## Validation and previews

```sh
./test.sh
Kodi.app/Contents/MacOS/Kodi --preview /private/tmp/kodi-previews
```

The preview command renders native views from generated fixtures into PNGs and exits. It does not scan your screenshot library or replace an existing running app. It requires a macOS graphical session.

Core checks cover configuration, migration, display geometry, screenshot discovery, sorting, thumbnail decoding, and cache invalidation. For changes to the interface, also check hover reveal/retraction, file dragging, context menus, Settings, multiple displays, and Reduce Motion in a normal desktop session.

## App icon

The basket in `Assets/Kodi.icns` is the same system emoji used in the menu bar. `CFBundleIconFile` embeds it in the app, and the running app also loads it explicitly. All icon sizes from 16 to 1024 pixels are provided. Regenerate the PNG/iconset/ICNS assets with:

```sh
swift -module-cache-path .build/module-cache Scripts/make-icon.swift Assets
```

The generator draws the system glyph through CoreText and packages standard PNG-backed ICNS records, then verifies every representation through macOS ImageIO. No graphic session or third-party image library is required.

The build updates the outer `Kodi.app` timestamp after copying, so Finder notices resource changes. On first launch of each build, Kodi refreshes only its own Launch Services registration. This is needed when Finder previously cached the generic icon. `Scripts/refresh-icon.sh` performs the same targeted registration manually from a normal desktop terminal if needed.
