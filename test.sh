#!/bin/sh
set -eu
cd "$(dirname "$0")"
case "${1:-}" in ""|--packaging) ;; *) echo "Usage: ./test.sh [--packaging]" >&2; exit 2 ;; esac
mkdir -p .build/module-cache
swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 6 -warnings-as-errors -D SELF_CHECK -parse-as-library \
    -module-cache-path .build/module-cache Sources/*.swift Tests/*.swift -o .build/core-checks
.build/core-checks
if [ "${1:-}" = --packaging ]; then ./Tests/BuildChecks.sh; fi
