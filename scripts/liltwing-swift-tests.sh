#!/bin/bash
set -eu
cd "$(dirname "$0")/../app"
mkdir -p .build/cache
# Darwin limits Unix socket names to 103 bytes plus NUL.
testhome="$(mktemp -d /private/tmp/liltwing.XXXXXXXX)"
export HOME="$testhome"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$testhome"' EXIT
export PYTHONPATH="$PWD/../src"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
unset FREEFALL_KEYCHAIN_TESTS
args=(--disable-sandbox --jobs 2 --no-parallel)
plugin="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [[ -f "$plugin/libTestingMacros.dylib" ]]; then
  args+=(-Xswiftc -plugin-path -Xswiftc "$plugin")
fi
scripts/test.sh "${args[@]}" "$@"
