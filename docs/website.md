# Kodi website

The landing page is a static site in `website/`. It serves HTML, CSS, JavaScript and its assets directly. The capture controls load a bundled copy of html2canvas on first use. It is designed for GitHub Pages at `https://priyadharshan0903.github.io/Kodi/`.

## Preview

From the repository root, use an available port. For example,

```sh
python3 -m http.server 8743 --bind 127.0.0.1 --directory website
```

Open `http://127.0.0.1:8743/`. Use HTTP locally or HTTPS on GitHub Pages so the browser can load the capture module and export images.

## Publish with GitHub Actions

1. In the repository's **Settings → Pages**, select **GitHub Actions** as the build and deployment source.
2. Push the website and `.github/workflows/pages.yml` to `master`, or run **Deploy website** from the Actions tab after the workflow is on the default branch.
3. Wait for the validation and deployment jobs to finish. The deployment environment links to the published page.

Pull requests validate without deploying. Changes to website files or the workflow on `master` trigger deployment. The artifact contains only `website/`. The actions are pinned to commit hashes. No hosting token or repository secret is needed.

## Edit and check

```sh
python3 Tests/WebsiteChecks.py
node --check website/script.js
node --check website/appearance.js
node --check website/playground.js
node --check website/capture.js
node --check website/markup.js
npm ci --prefix Tests/Website
npm test --prefix Tests/Website
```

The Python checks verify local asset links, repository-relative paths, fragment targets, image alternatives and dimensions, the social image, and the publication directory's contents and size. The Node tests use jsdom to exercise the page controls. With Chrome installed and the local preview running, use `npm run test:raster --prefix Tests/Website` to check real PNG dimensions and pixel colours for all three capture modes. GitHub Actions also runs this check before deployment. These are development-only dependencies and are not included in the published site or the native app.

## Try the browser edition

- **Screen** renders the current Kodi workspace into a PNG, including its windows and any visible clothesline. **Window** outlines the available windows. Click a window or focus its capture button and press Enter. Escape cancels.
- **Selection** freezes the workspace. Drag out a rectangle, or use the arrow keys to move it and Shift + arrows to resize it. Enter adds the crop to the line. Cancel or Escape discards it. All three tools work within the page without screen sharing.
- Open, drop or paste an image to add a local file. Hover at the center of the desktop menu bar or activate **Clothesline** to reveal the line. Hover over a shot and press Space for Quick Look. Press Space again to close it. Click a shot to select it in Preview. Drag it to Basket or use the Keep button. Remove and Undo affect the line. An image kept in Basket stays there when removed from the line.
- Preview supports saving the original file, copying image pixels where clipboard writes are supported, and sharing imported files where native file sharing is available. Open a full preview and choose **Mark up image** to draw on a copy.
- Choose **Appearance** in the top menu to try Minimal, Gallery or Original on the current screenshots. **More options** opens individual settings, including hover area width and reverse horizontal scrolling. When the shots overflow, **Jump to shot** takes you straight to a filename. Images and preferences last for the current page session.
- On macOS, Kodi watches the screenshot folder and displays new images beneath the menu bar. The website provides its own within-page capture tools for trying that workflow.

Before publishing, exercise each capture mode on a narrow and a wide viewport, including an imported image in Preview and Basket. Verify that exported PNGs match the chosen content, that auto-hide and keyboard navigation work, and that assets resolve under the repository path.

## Assets

The website's logo spells கொடி, Tamil for clothesline, in dots (`assets/kodi-mark*.svg`, and inline in the footer), and the desktop wallpaper is a CSS grid with two soft glows (`--wall` in `style.css`). The browser tab icon and the Mac app icon still share `assets/line-mark.svg`. The Basket window uses `assets/basket.svg`. The wooden peg follows the geometry in `Sources/WoodenPeg.swift`. The example screenshots (`assets/shot-*.png`) are synthetic, rendered from HTML for this page.

Geist's SIL Open Font License is in `website/assets/geist-OFL.txt`. The vendored html2canvas 1.4.1 distribution and MIT license are in `website/vendor/`. The download button points to a versioned DMG asset on GitHub Releases. To prepare a new pilot, run `./build.sh --dmg` with the macOS 26 SDK and Swift 6, upload `.build/Kodi.dmg` to the corresponding prerelease, then update the asset link in the install section. The page names no version, so only the link changes. The source-build option remains available below the first-open instructions.

The DMG opens a Finder window with Kodi hanging from a peg and the Applications shortcut at the other end of the arrow. The real files supply both icons. To change the artwork, edit `Scripts/dmg-background.swift` and run `swift Scripts/dmg-background.swift Assets/Installer/Welcome.png`. The `--dmg` build uses `create-dmg` and a logged-in Finder session. Finder saves the artwork reference and icon positions on the mounted image. Their coordinates are in `build.sh`. The **Build Mac installer** workflow builds the DMG on macOS, remounts it read-only, and checks which background Finder displays before making the installer available for download as a workflow artifact.
