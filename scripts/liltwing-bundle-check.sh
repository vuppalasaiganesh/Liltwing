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
codesign --force --options runtime --entitlements Resources/Freefall.entitlements --sign - "$out"
codesign --verify --strict "$out"
echo "Temporary client bundle passed signature and identity checks."
