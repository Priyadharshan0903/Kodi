# Kodi

A native macOS screenshot clothesline. Rest the pointer at the camera notch, or at the top center of a display without a notch, and your screenshots drop into reach. Move away and the line slides back above the screen.

## Website

The product landing page lives in `website/`, with a browser edition for capturing its own desktop, opening local images, and collecting them on the clothesline. It also includes appearance controls, the [Mac pilot download and first-open instructions](https://priyadharshan0903.github.io/Kodi/#install), and a source-build option. Preview it locally and configure GitHub Pages using [the website guide](docs/website.md). The `Deploy website` workflow validates pull requests and publishes website changes from `master` once Pages is enabled.

Agents can find the browser demo, Mac app documentation, and build instructions in [llms.txt](https://priyadharshan0903.github.io/Kodi/llms.txt).

## Run

Requires macOS 14 or later and the Xcode command line tools. No dependencies, server, account, or network connection.

```sh
./build.sh                # compile, ad-hoc sign, and open Kodi.app
./build.sh --no-open      # compile without launching
./build.sh --package-only # build a signed copy in .build without replacing the installed app
./build.sh --dmg          # package the universal pilot installer at .build/Kodi.dmg
./test.sh                # executable core checks
./test.sh --packaging    # also verify clean packaging and failed-build preservation
```

Regular builds target the current Mac’s architecture with a macOS 14 deployment target. Launching a new build asks older `local.kodi` instances to quit. Finder, the menu bar, and Settings use the hanging-photo icon.

## Use the clothesline

- Rest your pointer at the notch for 0.3 seconds to reveal the line. On a display without a notch, the default target is the center 96 points of the menu bar. Under **Settings → Behavior → Reveal & hide**, adjust **Hover area width** from 50% to 200% or enable **Also reveal over the Kodi icon**.
- Move onto a screenshot to use it. The line stays open while your pointer is over its area or crossing from the menu bar.
- Move away to tuck the line out of sight after a short delay. The hidden window is removed and does not catch clicks.
- Screenshots hang together in the center. When they fill the line, swipe horizontally or use **Jump to shot** to go directly to a filename. Kodi follows the Mac’s scrolling direction by default. Enable **Settings → Behavior → Reverse horizontal scrolling** to flip it for Kodi.
- Click a screenshot to open it. Drag it into another app to share the file.
- Hover a screenshot and click the × button to move it to Trash. Right-click for Open, Show in Finder, Copy image, Copy file, and Move to Trash.
- Right-click a screenshot and choose **Pin** to keep it. Pinned screenshots hang first with an orange pin, survive relaunches, and never count toward the screenshot limit.
- ⌘-click screenshots to select several, or ⇧-click to select a range. As in Finder, another ⇧-click changes that range instead of adding to it. Right-click a selected screenshot to share, copy, pin, or trash them all. A plain click clears the selection.
- Right-click and choose **Share…** for AirDrop, Messages, Mail, and the other services on your Mac.
- After moving screenshots to Trash, click **Undo** in the note on the line, or press ⌘Z while the line has keyboard focus, to put them back.
- Opening Settings tucks the line away. Its Show/Hide clothesline button lets you reveal or hide the live line, and normal automatic hiding still applies. You can also show/hide the line from the Kodi menu. Right-clicking an empty part of the line also offers Settings and Hide.

The desktop view draws only the clothesline, pegs, and screenshots. There is no enclosing panel, title bar, footer, or edge tab. The default is a full-display curved wire, evenly spaced wooden pegs, a slim translucent rim around each screenshot, and a transparent background. Files stay in their source folder. Move to Trash uses macOS Trash and leaves recovery to Finder.

## Search

Press ⌃⌥F, or hover the line and click the magnifying glass, then type. The first search starts reading the words in each screenshot with macOS on-device text recognition, one screenshot at a time in the background, newest first; until then no text is read. Kodi also matches filenames. Matching ignores case and accents, and every word you type must appear. Return opens the first match in Quick Look; Escape closes the search. If you click into another app with text still in the search, the line can tuck away as usual and keeps the search for next time. Recognized text stays in memory on your Mac and is read again after a relaunch.

## Keyboard

| Shortcut | Action |
|:--|:--|
| ⌃⌥K | Show or hide the clothesline, from any app |
| ⌃⌥F | Search the clothesline, from any app |
| Space | Quick Look the screenshot under the pointer (or the selection) |
| ⌘⌫ | Move it, or the selection, to Trash |
| ⌘C | Copy it as an image, or copy the selected files |
| ⌘Z | Put back what you last moved to Trash |
| ⌘A | Select every screenshot on the line, or every match while searching |
| Escape | Clear the selection or close the search |

The two global shortcuts can be turned off under Settings → General → Shortcuts or from the 🧺 menu. They use the Carbon hot key API, so no Accessibility or Input Monitoring permission is needed. If another app already uses one of them, Settings and the Kodi menu say which; free it in that app, then choose **Try again** in Settings or reopen the menu.

The other shortcuts work only while the line has keyboard focus: click the line (for example, ⌘-click to select a screenshot) or press ⌃⌥F. Kodi never registers them system-wide, so keys you type in other apps, including Space, ⌘⌫, ⌘A, ⌘C, and ⌘Z, always go to those apps, even with the pointer resting on the line. The search field keeps its own typing.

## Customize

Appearance has three starting looks and individual controls:

- **Minimal:** original wooden pegs, curved line, translucent rims, no continuous sway.
- **Gallery:** larger borderless images without attachments or a line, with filenames.
- **Original:** the original hand-drawn wooden peg, white photo paper, curved line, and gentle sway.

Settings shows your clothesline live across the top of the window, with Appearance, General, and Library in a floating tab bar over it. It follows the system's light or dark appearance and stays monochrome. Every option is a named choice instead of a slider, and each choice writes the exact values behind it, so looks saved by earlier versions show the nearest choice. Pointing at a look choice previews it on the line at the top, and clicking keeps it. The window resizes to fit each tab, and the line's screenshots hang up one after another when it opens. With keyboard navigation turned on in System Settings, Tab moves through every choice. The wire and scrolling images extend to the edges of the line window. Binder clips have a light outline and highlighted metal arms for contrast against dark screenshots.

Appearance sets the Frame (Rim, Borderless, Outline, Paper), Peg, Line, Size, Shadow, filenames, and gentle sway. Every look floats directly on the desktop. A look that matches none of the three styles is marked as custom. Choosing a style, or Reset look to Minimal, keeps your folder, shortcuts, and how the line shows and hides.

General covers showing the line at the notch or the menu-bar icon, when it hides (Never, Quickly, After a moment, Slowly), what clicking a screenshot does, global keyboard shortcuts, Open at login, and sounds. With **Play sounds** on, a new screenshot pops onto the line, moving one to the Trash makes Finder's Trash sound, and Put back plays a soft rising tone. They play at the alert volume and stay quiet when "Play user interface sound effects" is off in System Settings → Sound. **More options** holds the display, line width, space below the menu bar, notch target width, keep above windows, start tucked away, reverse scrolling, and **Animate the line**. With animation on, the line drops down and tucks away, a new screenshot hangs up with a small swing, a screenshot moved to the Trash falls off the line, Put back hangs it up again, and pointing at a screenshot lifts it slightly. macOS Reduce Motion turns off this motion. The line starts hidden. Click the Kodi icon for manual controls. Choose Never under Hide it to leave it on screen.

With multiple monitors, select **Settings → General → More options → Display → The one under the pointer**. Hover at the notch or top center of either screen to open the clothesline on that screen. To move an open line, hover at the other screen’s trigger for the usual 0.3 seconds. New installations use this mode by default. Existing installations keep their saved display choice.

Library includes a folder chooser, following the macOS screenshot folder, all-image mode, sorting, how many screenshots to show (30, 60, 120, 250, or 500), and the number of screenshots pinned in the current folder with Unpin all. Pins in other folders are kept for when you choose that folder again.

Kodi follows macOS's screenshot folder, falling back to Desktop. macOS may ask for access to that folder. Screenshot detection uses macOS metadata or the English `Screenshot` / `Screen Shot` filename prefixes. For imported files without metadata or localized names, enable Include all images. Scanning is nonrecursive and ignores hidden files and directories. PNG, JPG, JPEG, HEIC, TIF, TIFF and WebP extensions are recognized; decoding depends on macOS ImageIO support.

## Performance

Directory changes trigger a debounced background scan. A 30-second safety scan runs while the line or Settings is open to detect in-place edits and recover from folder changes; it stops while hidden. Revealing the line refreshes it. Thumbnail decoding uses two utility workers, orientation-aware downsampling, a cache with 48 MiB cost and 100-entry limits, and keys that include modification time, size, and resolution. Offscreen views release their images; cancelled requests skip queued decoding. Finding the newest files still enumerates the folder.

Reveal uses mouse-only local/global event monitoring. No keyboard event capture, Accessibility request, or transparent window over the menu bar is needed. A slow pointer-position fallback is used only if a global mouse monitor cannot be installed.

## Source and migration

`Kodi.swift` is the entry point. `Sources/` contains preferences, discovery/caching, native clothesline control, SwiftUI views, the original peg, and a developer preview renderer. Preferences use `local.kodi`, key `kodi.configuration.v2`. Choices are saved as stable keys (for example `rim` or `copyImage`), separate from the labels shown in Settings, so labels can be reworded without resetting anyone's settings. Labels saved by earlier versions still load and are re-saved as keys on the next launch.

Preferences from the earlier drawer layout migrate automatically to the top-hover clothesline. The selected folder, display, sorting, and collection limit are preserved. The one-time migration marker is `kodi.topClothesline.v1`.

## Validation and previews

```sh
./test.sh
Kodi.app/Contents/MacOS/Kodi --preview /private/tmp/kodi-previews
```

The preview command uses an isolated application delegate and in-memory settings to render native views from generated fixtures into PNGs, then exits. It does not scan your screenshot library or replace an existing running app. It requires a macOS graphical session.

Core checks cover pins, selection, search matching, shortcut preferences, configuration recovery and persistence, migration, display geometry, screenshot discovery, sorting, bounded image reads, symlinks, stale-file rejection, clipboard conversion, cache invalidation, and visibility/shutdown behavior. Packaging checks use a compiler fixture to verify that removed resources disappear and a failed build preserves the installed app. For changes to the interface, also check hover reveal/retraction, file dragging, context menus, Settings, multiple displays, and Reduce Motion in a normal desktop session.

## App icon

The app and website share the hanging-photo artwork in `website/assets/line-mark.svg`. The app loads the packaged `Assets/Kodi.icns` for Finder, the menu bar, and Settings. All icon sizes from 16 to 1024 pixels are provided. Regenerate the PNG/iconset/ICNS assets with:

```sh
swift -module-cache-path .build/module-cache Scripts/make-icon.swift Assets
```

The generator renders the SVG at each size with AppKit, packages the PNGs in an ICNS file, and verifies each representation with ImageIO. No graphical session or third-party image library is required.

The build assembles and verifies a fresh bundle before replacing `Kodi.app`, then updates its outer timestamp, so Finder notices resource changes. On first launch of each build, Kodi refreshes only its own Launch Services registration. This is needed when Finder previously cached the generic icon. `Scripts/refresh-icon.sh` performs the same targeted registration manually from a normal desktop terminal if needed.

## File handling

Kodi rejects symlink entries, reads regular image files through a file descriptor, and checks file identity before decoding or performing file actions. Reads are limited to 64 MiB and image headers to 100 million pixels. PNG clipboard copies preserve the original image bytes; conversions from other supported formats are limited to 32 million pixels. Larger images can be opened directly in Finder. These are processing limits, not a fixed cap on the process's total memory.

File actions check that a displayed file has not changed before handing it to macOS. Another process with write access can still change a path after that check; OS-level open, drag, and Trash operations are not atomic with the check. The app uses macOS ImageIO codecs and the user's filesystem permissions. Local builds are ad-hoc signed and are not App Sandbox or notarized distribution builds.

## Code style

Swift formatting is configured in `.swift-format`. Use the formatter included with the Swift toolchain:

```sh
swift format lint --strict --configuration .swift-format Kodi.swift Sources/*.swift Tests/*.swift Scripts/make-icon.swift
```
