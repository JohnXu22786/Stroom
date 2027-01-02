#!/usr/bin/env bash
# Linux x86-64 build machine only. Cross-compile optional target variants for CI.
set -eu
cd "$1"
archive=wamrc-2.4.4-x86_64-ubuntu-22.04.tar.gz
if [ ! -f "$archive" ]; then
  curl -fL --retry 3 -O "https://github.com/bytecodealliance/wasm-micro-runtime/releases/download/WAMR-2.4.4/$archive"
fi
echo "71cb2a47ec5df45e9221511ddbf6f3cfb5bcee530b3889cae5d5c3a6526056e8  $archive" | sha256sum -c -
tar xf "$archive"
compile() {
  ./wamrc --disable-simd --bounds-checks=1 "$@" tex.wasm
}
if [ "${2:-}" = cross ]; then
  compile --target=x86_64 --cpu=x86-64 -o tex.aot
  # Windows x64 cannot resolve the TeX jump tables' absolute 32-bit addresses.
  compile --target=x86_64 --cpu=x86-64 --target-abi=msvc --disable-llvm-jump-tables -o windows.aot
  # The Apple ARM64 ABI reserves x18 for the platform.
  compile --target=aarch64 --cpu=generic --cpu-features=+reserve-x18 -o arm.aot
else
  compile -o tex.aot
fi
