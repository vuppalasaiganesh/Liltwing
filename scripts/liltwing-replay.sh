#!/bin/bash
set -eu
cd "$(dirname "$0")/../app"
out="$(mktemp -d)"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$out"' EXIT
swiftc -swift-version 5 -module-cache-path "$out/cache" Sources/FreefallCore/Liltwing{,Session}.swift ../scripts/LiltwingReplay.swift -o "$out/replay"
"$out/replay"
