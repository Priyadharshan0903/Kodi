#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
APP_PATH="$PWD/Kodi.app"
if [ ! -f "$APP_PATH/Contents/Resources/Kodi.icns" ]; then
    echo "Kodi.app is missing its icon. Run ./build.sh --no-open first." >&2
    exit 1
fi
touch "$APP_PATH"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_PATH"
echo "Refreshed Kodi's bundle registration."
