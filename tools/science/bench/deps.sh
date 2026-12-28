#!/usr/bin/env bash
# Keep checkout and build trees outside the Flutter application.
set -eu
repo_root=$(cd "$(dirname "$0")/../../.." && pwd)
mkdir -p "$1"
cd "$1"
checkout() {
  if [ ! -d "$1" ]; then
    git clone --depth 1 --branch "$3" "https://github.com/$2.git" "$1"
  fi
  test "$(git -C "$1" rev-parse HEAD)" = "$4"
}
checkout wamr bytecodealliance/wasm-micro-runtime WAMR-2.4.4 8c18e3f68b16c4bcaf05996b2636f6ed2b4cf629
checkout qjs quickjs-ng/quickjs v0.11.0 6a9fe9af5ca0bf7c49ae697edef44864272317d1
checkout zlib madler/zlib v1.3.2 da607da739fa6047df13e66a2af6b8bec7c2a498
# Keep WAMR's otherwise generic allocation error actionable on Apple runners.
python3 "$repo_root/tools/science/bench/patch_wamr.py" wamr
