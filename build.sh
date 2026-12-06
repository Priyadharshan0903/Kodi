#!/bin/sh
set -eu
cd "$(dirname "$0")"
case "${1:-}" in ""|--no-open) ;; *) echo "Usage: ./build.sh [--no-open]" >&2; exit 2 ;; esac
mkdir -p .build/Kodi.app/Contents/MacOS .build/Kodi.app/Contents/Resources .build/module-cache
APP=.build/Kodi.app
cp Assets/Kodi.icns "$APP/Contents/Resources/Kodi.icns"
swiftc -O -swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macosx14.0" -parse-as-library \
    -module-cache-path .build/module-cache Kodi.swift Sources/*.swift -o "$APP/Contents/MacOS/Kodi"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Kodi</string>
<key>CFBundleIdentifier</key><string>local.kodi</string>
<key>CFBundleName</key><string>Kodi</string>
<key>CFBundleDisplayName</key><string>Kodi</string>
<key>CFBundleIconFile</key><string>Kodi.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.3.2</string>
<key>CFBundleVersion</key><string>5</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSDesktopFolderUsageDescription</key><string>Kodi displays your screenshots so you can open, share, and organize them.</string>
</dict></plist>
PLIST
codesign --force --sign - --identifier local.kodi "$APP"
ditto "$APP" Kodi.app
# ditto preserves the existing outer directory timestamp. Update it so Finder
# notices changed bundle resources and invalidates the previous generic icon.
touch Kodi.app
if [ "${1:-}" != "--no-open" ]; then open Kodi.app; fi
