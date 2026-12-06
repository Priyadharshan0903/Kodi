#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p .build/module-cache
swiftc -swift-version 6 -warnings-as-errors -D SELF_CHECK -parse-as-library \
    -module-cache-path .build/module-cache Sources/*.swift Tests/CoreChecks.swift -o .build/core-checks
.build/core-checks
