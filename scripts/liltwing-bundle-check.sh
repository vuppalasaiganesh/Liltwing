#!/bin/bash
# Temporary native client bundle only. Never launch or install.
set -eu
cd "$(dirname "$0")/../app"
out="$(mktemp -d "$PWD/.build/verify.XXXXXXXX")/Liltwing.app"
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
cp .build/debug/FreefallApp "$out/Contents/MacOS/Liltwing"
cp Resources/Freefall-Info.plist "$out/Contents/Info.plist"
cp Resources/AppIcon.icns "$out/Contents/Resources/"
plutil -lint "$out/Contents/Info.plist"
test "$(plutil -extract CFBundleIdentifier raw "$out/Contents/Info.plist")" = dev.liltwing.mac
test -x "$out/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$out/Contents/Info.plist")"
scripts/landmarks.sh "$out/Contents"
codesign --force --options runtime --entitlements Resources/Freefall.entitlements --sign - "$out"
codesign --verify --deep --strict "$out"
if [ "$(uname -m)" = arm64 ] && [ "${LILTWING_MODELS:-1}" != 0 ]; then
    root="$out/Contents"
    "$root/MacOS/landmarks" "$root/Frameworks/libmediapipe.dylib" \
        "$root/Resources/face.task" "$root/Resources/hand.task" \
        "$root/Frameworks/libonnxruntime.dylib" "$root/Resources/gaze.onnx" </dev/null >"$out.ready"
    test "$(od -An -tu1 "$out.ready" | tr -d ' ')" = 1
    echo "Face, hand and MobileGaze models loaded from the signed bundle."
fi
echo "Temporary client bundle passed signature and identity checks."
