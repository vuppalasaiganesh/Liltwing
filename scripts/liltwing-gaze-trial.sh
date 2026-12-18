#!/bin/bash
# Standalone camera preview, isolated from normal preferences and the backend.
set -eu
case "${1:-}" in
    ""|--eyes-only|--targets) ;;
    *) echo "Usage: $0 [--eyes-only|--targets]" >&2; exit 2 ;;
esac
cd "$(dirname "$0")/../app"
mkdir -p .build/cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
swift build --disable-sandbox --disable-index-store -Xswiftc -gnone --jobs 2 --product FreefallApp
dir="$(mktemp -d "/private/tmp/liltwing-gaze.XXXXXXXX")"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$dir"' EXIT
out="$dir/Liltwing Trial.app/Contents"
mkdir -p "$out/MacOS"
cp .build/debug/FreefallApp "$out/MacOS/Liltwing"
cp Resources/Freefall-Info.plist "$out/Info.plist"
plutil -replace CFBundleIdentifier -string dev.liltwing.preview "$out/Info.plist"
plutil -replace CFBundleDisplayName -string "Liltwing Trial" "$out/Info.plist"
plutil -replace CFBundleName -string "Liltwing Trial" "$out/Info.plist"
scripts/landmarks.sh "$out"
codesign --force --options runtime --entitlements Resources/Freefall.entitlements --sign - "$dir/Liltwing Trial.app"
for key in NSSpeechRecognitionUsageDescription NSMicrophoneUsageDescription NSCameraUsageDescription; do
    plutil -extract "$key" raw "$out/Info.plist" >/dev/null
done
# LaunchServices gives the preview its own privacy identity. A direct child
# process can inherit a terminal's identity and crash on the speech prompt.
echo "Preview diagnostics $dir"
touch "$dir/counts"
open -n -W --stdout "$dir/counts" "$dir/Liltwing Trial.app" --args --gaze-trial "${1:-}"
cat "$dir/counts"
