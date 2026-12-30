#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
PATH="${FLUTTER_XCODE_PATH:+$FLUTTER_XCODE_PATH:}$PATH"
for candidate in \
  /opt/homebrew/bin \
  /usr/local/bin \
  /opt/local/bin \
  "$HOME/.volta/bin" \
  "$HOME/.asdf/shims" \
  "$HOME/.local/share/mise/shims" \
  "$HOME/.nvm/current/bin" \
  "$HOME"/.nvm/versions/node/*/bin \
  "$HOME"/.asdf/installs/nodejs/*/bin \
  "$HOME"/.local/share/mise/installs/node/*/bin
do
  if [ -d "$candidate" ]; then
    PATH="$candidate:$PATH"
  fi
done
export PATH

configuration=$1
dart_defines=$2
environment=$3
platform=$4
enabled=$(python3 "$root/tools/mobile-runtime/node_mobile_build_config.py" \
  --configuration "$configuration" \
  --dart-defines "$dart_defines" \
  --environment "$environment")
if [ "$enabled" != true ]; then
  rm -f "$root/assets/mobile-node/packages.bundle.cjs"
  echo 'Node Mobile is disabled for this build'
  exit 0
fi
if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
  echo 'Node Mobile staging requires Node.js and npm in the Xcode build PATH. Add their bin directory to FLUTTER_XCODE_PATH or install Node with Homebrew, nvm, asdf, mise, or Volta.' >&2
  exit 1
fi
python3 "$root/tools/mobile-runtime/stage_node_mobile.py" "$platform"
