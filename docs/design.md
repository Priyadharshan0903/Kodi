# Design and architecture

Kodi presents screenshots as a clothesline over the desktop wallpaper. The default appearance uses a thin curved wire, wooden pegs, and borderless images. Alternative frames, attachments, and motion settings let users change the presentation without changing their files.

The interface is built with SwiftUI and AppKit. A separate Settings window contains Appearance, Behavior, and Library sections. The desktop presentation remains transparent; controls are available through the basket menu and screenshot context menus.

## Reveal and retraction

A mouse-only event monitor detects the pointer in the middle of the selected display's menu bar or over the basket icon. A 0.3-second dwell avoids incidental reveals. A transition corridor keeps the line open while the pointer moves from the menu bar onto a screenshot.

Leaving starts a configurable hide delay. File dragging, context menus, Settings, and folder selection postpone hiding. Explicit Hide suppresses another reveal until the pointer leaves the trigger area. Reduce Motion disables transition and sway animations.

The content keeps a fixed full-height layout inside a vertically expanding viewport below the menu bar. This makes the line slide into view without drawing onto a display above the selected one. The hidden window is ordered out and ignores mouse events.

## Images and attachments

Image proportions are preserved, with transparent unused space unless a paper frame is selected. The wire reaches the edges of the line window. Each attachment's vertical position follows the wire at the image's current viewport position, including after horizontal scrolling.

The wooden peg is drawn in `Sources/WoodenPeg.swift`. Small metal tabs, outlined binder clips, and no attachment are also available. Settings keeps a scaled three-image preview above the scrolling controls.

## Loading and caching

Directory notifications trigger debounced background scans. A slower safety scan runs while the line or Settings is visible to detect in-place edits. Thumbnail decoding uses two background workers and an orientation-aware downsampling pipeline. Cache keys include the file path, modification time, size, and requested resolution. Offscreen views release decoded images.

## Application identity

The basket glyph is used in the menu bar, Settings, and the bundled application icon. The icon generator packages multiple PNG resolutions into an ICNS resource and verifies them through ImageIO. The build updates the outer bundle timestamp, and the app refreshes its own Launch Services registration once per build so Finder can notice icon changes.
