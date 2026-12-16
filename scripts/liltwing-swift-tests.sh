#!/bin/bash
set -eu
cd "$(dirname "$0")/../app"
mkdir -p .build/cache .build/test-home
export HOME="$PWD/.build/test-home"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
unset FREEFALL_KEYCHAIN_TESTS
args=(--disable-sandbox --jobs 2 --no-parallel)
plugin="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [[ -f "$plugin/libTestingMacros.dylib" ]]; then
  args+=(-Xswiftc -plugin-path -Xswiftc "$plugin")
fi
exec scripts/test.sh "${args[@]}" "$@"
