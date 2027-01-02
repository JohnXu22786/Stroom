#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/../../.."
assets="$1/data/flutter_assets/assets/vendor/science"
mkdir -p "$1/lib" "$assets"
g++ -Os -s linux/runner/science_worker.cc -o "$1/lib/stroom_science" \
  $(pkg-config --cflags --libs webkit2gtk-4.1 gio-unix-2.0)
cp assets/vendor/science/{render.html,render.js,engine.js,glyphs.js} "$assets/"
# Stop at the same outlined SVG stage as the two WAMR builds.
cat >> "$assets/render.js" <<'JS'
window.renderScience = async ({language, source}) =>
  new XMLSerializer().serializeToString(await drawTex(language, source));
JS
