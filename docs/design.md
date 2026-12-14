# Design and architecture

Kodi presents screenshots as a clothesline over the desktop wallpaper. The default appearance uses a shallow curved wire, evenly spaced wooden pegs, and a translucent rim around each image. Alternative frames, attachments, and motion settings let users change the presentation without changing their files.

The interface is built with SwiftUI and AppKit. A separate Settings window contains Appearance, Behavior, and Library sections. The desktop presentation remains transparent; controls are available through the basket menu and screenshot context menus.

## Reveal and retraction

A mouse-only event monitor detects the pointer in the camera housing gap reported by AppKit, with a centered 96-point fallback on other displays. Behavior settings scale this target and optionally enable hover on the Kodi icon. A 0.3-second dwell avoids incidental reveals. A transition corridor keeps the line open while the pointer moves from the menu bar onto a screenshot.

Leaving starts a configurable hide delay. File dragging, context menus, and folder selection postpone hiding. Opening Settings tucks the desktop line away; the Settings preview keeps refreshing independently. Its Show/Hide button can reveal or dismiss the line, and normal automatic hiding still applies. Explicit Hide suppresses another reveal until the pointer leaves the trigger area. Reduce Motion disables transition and sway animations.

The content keeps a fixed full-height layout inside a vertically expanding viewport below the menu bar. This makes the line slide into view without drawing onto a display above the selected one. The hidden window is ordered out and ignores mouse events.

## Images and attachments

Each peg has a fixed-width slot for the selected image height. Portraits and panoramas fit beneath the center of the peg at their original proportions. The frame hugs the image inside that slot. The wire reaches the edges of the line window. Each attachment's vertical position follows the wire at the image's current viewport position, including after horizontal scrolling.

The wooden peg is drawn in `Sources/WoodenPeg.swift`. Small metal tabs, outlined binder clips, and no attachment are also available. Settings keeps a scaled three-image preview above the scrolling controls.

## Loading and caching

Directory notifications trigger debounced background scans. A slower safety scan runs while the line or Settings is visible to detect in-place edits. Thumbnail decoding uses two background workers and an orientation-aware downsampling pipeline. Cache keys include the file path, inode identity, modification/change times, size, and requested resolution. Offscreen views release decoded images.

## Application identity

The basket glyph is used in the menu bar, Settings, and the bundled application icon. The icon generator packages multiple PNG resolutions into an ICNS resource and verifies them through ImageIO. The build updates the outer bundle timestamp, and the app refreshes its own Launch Services registration once per build so Finder can notice icon changes.

## File operations and preferences

`ScreenshotFile.swift` owns descriptor-based reads, revision checks, byte/pixel limits, image type validation, and PNG clipboard preparation. `ScreenshotStore` coordinates these operations and reports errors; SwiftUI tiles receive action handlers instead of performing filesystem or clipboard work. Only one explicit screenshot action runs at a time, while thumbnail decoding uses its own two-worker queue.

`Preferences` validates updates before saving. Its decoder recovers missing or invalid fields independently to preserve unrelated settings across versions. A small storage interface lets tests and the preview renderer use memory-backed preferences. The preview has its own application delegate and fixture source, so it never constructs the normal app controller or monitors the screenshot folder. Visibility-driven refresh tasks and directory watchers stop when the store shuts down.

## Pins, selection, search, and shortcuts

Pins are stored as file paths under `kodi.pins.v1`, separate from the appearance configuration. The scanner places pinned screenshots first and applies the display limit only to the rest. Pins for files that disappear from the scanned folder are forgotten; Undo restores a pin together with its file.

Selection, hover, search, and the undo stack live in `ScreenshotStore`. Tiles receive the pinned and selected sets and action handlers, so they stay free of file and clipboard work. Moving to Trash uses `NSWorkspace.recycle`, and Undo moves the most recent batch back from the Trash locations it reported, refusing to overwrite a file that has taken the original name.

Search folds case, accents, and width, and requires every query word. Text recognition runs one screenshot at a time on a utility task with Vision's accurate recognizer on a downsampled copy, keyed by file revision so edits are read again.

`HotKeyCenter` wraps Carbon hot keys. The global show/hide and search shortcuts are registered while enabled. For first-hover Quick Look, the unfocused shelf temporarily registers Space while a screenshot is under the pointer. It checks the card’s visible bounds and the frontmost window at the pointer. If macOS declines the shortcut, the nonactivating panel takes temporary preview focus until the pointer leaves the card. Copy, Trash, Undo, Select All, and Escape require deliberate shelf focus. Quick Look uses the shared `QLPreviewPanel` with the app delegate as its controller. Share uses `NSSharingServicePicker` anchored to a small invisible window at the pointer.
