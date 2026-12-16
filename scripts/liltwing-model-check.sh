#!/bin/bash
# Run native inference on public MediaPipe test images. No camera, microphone or app launch.
set -eu
cd "$(dirname "$0")/../app"
mkdir -p .build/cache
tmp="$(mktemp -d "$PWD/.build/landmark-test.XXXXXXXX")"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$tmp"' EXIT
scripts/landmarks.sh "$tmp/Contents"
photo() {
    local path=".build/landmarks/$1.jpg"
    if [ ! -f "$path" ]; then
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 "https://storage.googleapis.com/mediapipe-assets/$1.jpg" -o "$path"
    fi
    echo "$2  $path" | shasum -a 256 -c -
    cp "$path" "$tmp/"
}
photo portrait a6f11efaa834706db23f275b6115058fa87fc7f14362681e6abe14e82749de3e
photo pointing_up ecf8ca2611d08fa25948a4fc10710af9120e88243a54da6356bacea17ff3e36e
photo right_hands 4b5134daa4cb60465535239535f9f74c2842aba3aa5fd30bf04ef5678f93d87f
swiftc -O -module-cache-path .build/cache -emit-module -module-name FreefallCore \
    Sources/FreefallCore/WingGaze.swift -emit-library -o "$tmp/libFreefallCore.dylib"
swiftc -O -I "$tmp" -L "$tmp" -lFreefallCore -module-cache-path .build/cache \
    Sources/FreefallApp/WingLandmarks.swift ../scripts/WingModelChecks.swift -o "$tmp/check"
"$tmp/check" "$tmp"
