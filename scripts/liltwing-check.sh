#!/bin/bash
set -eu
cd "$(dirname "$0")/../app"
mkdir -p .build/cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
swiftc -swift-version 5 Sources/FreefallCore/Liltwing.swift Sources/FreefallCore/LiltwingSession.swift ../scripts/LiltwingChecks.swift -o .build/liltwing-checks
.build/liltwing-checks
swift build --disable-sandbox --jobs 2 --target FreefallApp
