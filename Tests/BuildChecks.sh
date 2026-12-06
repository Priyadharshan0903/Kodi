#!/bin/sh
# Exercise packaging using the already-compiled test executable as compiler output.
set -eu
cd "$(dirname "$0")/.."
TEST_EXECUTABLE="$PWD/.build/core-checks"
FIXTURE=$(mktemp -d "$PWD/.build/build-check.XXXXXX")
trap 'rm -rf "$FIXTURE"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$FIXTURE/Assets" "$FIXTURE/bin" "$FIXTURE/Kodi.app/Contents/Resources"
cp build.sh "$FIXTURE/build.sh"
cp Assets/Kodi.icns "$FIXTURE/Assets/Kodi.icns"
printf 'obsolete' > "$FIXTURE/Kodi.app/Contents/Resources/removed.txt"
cat > "$FIXTURE/bin/swiftc" <<'COMPILER'
#!/bin/sh
set -eu
if [ "${KODI_TEST_FAIL_COMPILER:-0}" = 1 ]; then exit 42; fi
while [ "$#" -gt 0 ]; do
    if [ "$1" = -o ]; then shift; cp "$KODI_TEST_EXECUTABLE" "$1"; exit 0; fi
    shift
done
exit 2
COMPILER
chmod +x "$FIXTURE/bin/swiftc"
(
    cd "$FIXTURE"
    export PATH="$FIXTURE/bin:$PATH" KODI_TEST_EXECUTABLE="$TEST_EXECUTABLE"
    ./build.sh --no-open
    test ! -e Kodi.app/Contents/Resources/removed.txt
    codesign --verify --deep --strict Kodi.app
    BEFORE=$(shasum Kodi.app/Contents/MacOS/Kodi)
    if KODI_TEST_FAIL_COMPILER=1 ./build.sh --no-open; then
        echo "FAIL: A failed compiler must fail the build." >&2; exit 1
    fi
    AFTER=$(shasum Kodi.app/Contents/MacOS/Kodi)
    test "$BEFORE" = "$AFTER"
    codesign --verify --deep --strict Kodi.app
    for directory in .build/package.*; do test ! -e "$directory"; done
)
echo "Passed packaging checks: clean resources, valid signature, and preservation after a failed build."
