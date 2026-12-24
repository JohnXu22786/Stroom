#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
# Input: the upstream mermaid@11.16.1 dist/mermaid.min.js.
input=${1:?Pass the upstream mermaid.min.js}
echo '18327bef70d96fb505fe7287d9f6a7362ebf07ff6576ddfaffb1a06f3e1a2954  '"$input" | sha256sum -c -
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
esbuild=tool/mermaid-bundle/node_modules/.bin/esbuild
"$esbuild" tool/mermaid-bundle/polyfills.js --bundle --target=chrome83 --minify --outfile="$tmp/polyfills.js"
"$esbuild" "$input" --target=chrome83 --minify --outfile="$tmp/mermaid.js"
cat "$tmp/polyfills.js" "$tmp/mermaid.js" > assets/vendor/mermaid.min.js
gzip -n -9 -c assets/vendor/mermaid.min.js > assets/vendor/mermaid.min.js.gz
