#!/bin/sh
set -eu
cd "$(dirname "$0")"
case "${1:-}" in ""|--no-open|--package-only|--dmg) ;; *) echo "Usage: ./build.sh [--no-open|--package-only|--dmg]" >&2; exit 2 ;; esac
if [ -L .build ] || [ -L Kodi.app ]; then
    echo "Refusing to build through a symlink at .build or Kodi.app." >&2
    exit 1
fi
if [ -e Kodi.app ] && [ ! -d Kodi.app ]; then
    echo "Kodi.app exists and is not an app directory; it will not be replaced." >&2
    exit 1
fi
mkdir -p .build/module-cache
if [ "${1:-}" = --dmg ]; then
    STAGING_DIR=$(mktemp -d "${TMPDIR:-/tmp}/kodi-dmg.XXXXXX")
else
    STAGING_DIR=$(mktemp -d "$PWD/.build/package.XXXXXX")
fi
PREVIOUS_APP="$STAGING_DIR/previous.app"
KEEP_PACKAGE=0
cleanup() {
    if [ "$KEEP_PACKAGE" = 1 ]; then return; fi
    # Restore the previous build if installation was interrupted between renames.
    if [ -d "$PREVIOUS_APP" ] && [ ! -e Kodi.app ]; then mv "$PREVIOUS_APP" Kodi.app; fi
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
APP="$STAGING_DIR/Kodi.app"
if [ "${1:-}" = --dmg ]; then APP="$STAGING_DIR/image/Kodi.app"; fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Assets/Kodi.icns "$APP/Contents/Resources/Kodi.icns"
compile() {
    swiftc -O -swift-version 6 -warnings-as-errors -target "$1-apple-macosx14.0" -parse-as-library \
        -module-cache-path .build/module-cache Kodi.swift Sources/*.swift -o "$2"
}
if [ "${1:-}" = --dmg ]; then
    for arch in arm64 x86_64; do compile "$arch" "$STAGING_DIR/$arch"; done
    lipo -create "$STAGING_DIR/arm64" "$STAGING_DIR/x86_64" -output "$APP/Contents/MacOS/Kodi"
    lipo "$APP/Contents/MacOS/Kodi" -verify_arch arm64 x86_64
else
    compile "$(uname -m)" "$APP/Contents/MacOS/Kodi"
fi
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Kodi</string>
<key>CFBundleIdentifier</key><string>local.kodi</string>
<key>CFBundleName</key><string>Kodi</string>
<key>CFBundleDisplayName</key><string>Kodi</string>
<key>CFBundleIconFile</key><string>Kodi.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.5.0</string>
<key>CFBundleVersion</key><string>12</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>Kodi displays your screenshots so you can open, share, and organize them.</string>
</dict></plist>
PLIST
codesign --force --sign - --identifier local.kodi "$APP"
codesign --verify --deep --strict "$APP"
if [ "${1:-}" = --dmg ]; then
    ln -s /Applications "$STAGING_DIR/image/Applications"
    cp Assets/Installer/FinderLayout "$STAGING_DIR/image/.DS_Store"
    # Give Finder one background representation for each display scale, at the same point size.
    sips -s format tiff -z 452 720 -s dpiWidth 72 -s dpiHeight 72 Assets/Installer/Welcome.png \
        --out "$STAGING_DIR/welcome.tiff" >/dev/null
    sips -s format tiff -s dpiWidth 144 -s dpiHeight 144 Assets/Installer/Welcome.png \
        --out "$STAGING_DIR/welcome@2x.tiff" >/dev/null
    tiffutil -cathidpicheck "$STAGING_DIR/welcome.tiff" "$STAGING_DIR/welcome@2x.tiff" \
        -out "$STAGING_DIR/image/.welcome.tiff"
    hdiutil makehybrid -hfs -hfs-volume-name "Install Kodi" -hfs-openfolder "$STAGING_DIR/image" \
        -o "$STAGING_DIR/volume.dmg" "$STAGING_DIR/image"
    hdiutil convert "$STAGING_DIR/volume.dmg" -format UDZO -o "$STAGING_DIR/Kodi.dmg"
    hdiutil verify "$STAGING_DIR/Kodi.dmg"
    mv -f "$STAGING_DIR/Kodi.dmg" .build/Kodi.dmg
    echo "Built universal installer: .build/Kodi.dmg"
    exit 0
fi
if [ "${1:-}" = --package-only ]; then
    KEEP_PACKAGE=1
    touch "$APP"
    printf 'Built app: %s\n' "$APP"
    exit 0
fi
# Replace the whole generated bundle; copying over it leaves removed resources behind
# and can overwrite the executable of a running instance.
if [ -e Kodi.app ]; then mv Kodi.app "$PREVIOUS_APP"; fi
mv "$APP" Kodi.app
touch Kodi.app
if [ "${1:-}" != "--no-open" ]; then open Kodi.app; fi
