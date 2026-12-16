#!/bin/bash
set -eu
cd "$(dirname "$0")/../app"
mkdir -p .build/cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
swiftc -swift-version 5 Sources/FreefallCore/Liltwing.swift Sources/FreefallCore/LiltwingSession.swift ../scripts/LiltwingChecks.swift -o .build/liltwing-checks
.build/liltwing-checks
swiftc -swift-version 5 Sources/FreefallCore/Liltwing{,Session}.swift ../scripts/LiltwingReplay.swift -o .build/liltwing-replay
.build/liltwing-replay
swiftc -swift-version 5 Sources/FreefallCore/WingGaze.swift ../scripts/WingGazeChecks.swift -o .build/wing-gaze-checks
.build/wing-gaze-checks
swiftc -swift-version 5 Sources/FreefallCore/{Liltwing,WingGaze,WingSelection}.swift ../scripts/WingSelectionChecks.swift -o .build/wing-selection-checks
.build/wing-selection-checks
swiftc -swift-version 5 Sources/FreefallCore/{Liltwing,WingSelection}.swift ../scripts/WingSurfaceChecks.swift -o .build/wing-surface-checks
.build/wing-surface-checks
swift build --disable-sandbox --jobs 2 --target FreefallApp
