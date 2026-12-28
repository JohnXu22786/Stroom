# Offline TeX comparison

This experiment lives outside the Flutter bundle. Use **only trusted test
fixtures**. The native harness executes a local script, loads a trusted module
and accepts already prepared TeX. It has neither Stroom's input policy nor a
wall-clock watchdog. Never expose it to messages or downloaded AOT files.

The same six TeX inputs in [browser_test.py](../browser_test.py) drive all
three engines. Chromium runs Stroom's actual drawTex and captures its normalized
source, packages, libraries and reference SVG. The WebKitGTK helper receives the
original sources and runs through drawTex. The WAMR hosts take the normalized
jobs, bind all 19 imports to the pinned worker through QuickJS-NG, restore the
sparse snapshot in fresh module memory, produce DVI, use the same DVI converter
and replace TeX text with bundled glyph paths. The test compares the XML tree
and attributes, including every path, and repeats the first job after all
package changes. SMILES uses a different engine and is excluded.

The endpoint is an outlined SVG. The WebView also pays for input validation,
worker messaging and a DOM. Native jobs start after normalization. None of the
three timings includes Flutter, final filtering, cropping, dark mode or PNG
rasterization. Do not interpret these timings as release UI latency.

## Reproduce on Linux x86-64

Use Python 3.11+, Chromium, Git, curl, GCC/G++, CMake 3.21+, Ninja, Xvfb, xauth,
pkg-config and WebKitGTK 4.1 development headers. Chromium generates fixtures.
Only the baseline helper needs WebKitGTK. From the repository root in Bash,
with an active Python virtual environment, run

```bash
set -eu
python -m pip install pillow playwright psutil
b="$PWD/tools/science/bench"
d=$(mktemp -d)
bash "$b/deps.sh" "$d"
python "$b/prepare.py" "$d"
python "$b/verify.py" "$d"
bash "$b/aot.sh" "$d"
for mode in interp aot; do
  aot=OFF
  if [ "$mode" = aot ]; then aot=ON; fi
  cmake -G Ninja -S "$b" -B "$d/$mode" -DDEPS="$d" -DAOT="$aot" -DCMAKE_BUILD_TYPE=MinSizeRel
  cmake --build "$d/$mode" --target renderer --parallel 3
done
python "$b/verify.py" "$d" "$d/interp/renderer" tex.wasm
python "$b/verify.py" "$d" "$d/aot/renderer" tex.aot
bash "$b/webkit.sh" "$d"
cd "$d"
xvfb-run -a timeout 20m python "$b/measure.py" webkit aot interp
```

Run any mode individually by passing its name to measure.py. Save
`webkit.json`, `aot.json` and `interp.json` from the temporary directory.
Each includes per-file sizes, ZIP Deflate bytes, and three fresh processes
with a cold TikZ request, three warm repeats, then 3D, chemfig, mhchem, LaTeX
and PGFPlots. Cold includes process startup with an uncontrolled OS file cache.
Milliseconds include JSON transport and exclude checking against the reference.
Each process tree is sampled at roughly 50 ms intervals. Peak bytes are the
maximum summed RSS and PSS, respectively. Sampling can miss short spikes and
RSS double-counts shared pages. The console reports medians by position.
A timeout or invalid result fails the run.

## CI measurements

The `science` integration test records the first and subsequent
`drawTex`-to-SVG times for the shared fixtures. CI instruments the bundled
WebView script before the integration test; the timer includes TeX worker
startup and stops before SVG export to PNG. It excludes WebView page startup,
Flutter validation, and PNG image-codec decoding. The first sample includes
TeX worker startup. It reports the Flutter host's current and peak RSS. That process
metric does not include an out-of-process browser engine where the platform
runs one (including WKWebView, WebView2, WebKitGTK, or Android WebView). The CI
check annotation carries the compact JSON so the measurements remain readable
when Actions log archives are unavailable.

The `science-bench` workflow records package payload sizes for the same native
renderer inputs on Linux, Windows, macOS, iOS simulator, and Android emulator.
It prints each native request time and the renderer process's peak RSS on all
five targets. Desktop jobs also collect process-tree RSS/PSS across three
trials. Native output is the outlined SVG stage and each request includes a
fresh WAMR module instance, but excludes process and module loading, Flutter,
PNG rasterization, and system WebView startup. Treat those timing stages as
separate measurements rather than a direct same-stage latency comparison.
Simulator and emulator values are CI-host results, not physical-device
measurements. The system-WebView package estimate includes its TeX worker
assets and excludes the separately bundled SMILES library and OS WebView
runtime.

## Linux observations

On Debian trixie x86-64 with GCC 14.2, WebKitGTK 2.54.5 and assets from
716f907b, all three rendered the six reference drawings. The table reports
medians across three trials for process startup plus first TikZ, the nine
warm TikZ requests pooled together, the two heaviest package requests and
each trial's peak RSS and PSS. Follow the engine links for all raw timings
and file sizes. Measurements preceded extra host argument checks and a
skipped-sample counter, so the original JSON has no skipped count. Background
load varied considerably on the shared machine. Repeat on target hardware.

| Engine | Cold ms | Warm ms | mhchem ms | PGFPlots ms | RSS MiB | PSS MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [WebKitGTK](linux-x64/webkit.json) | 2491 | 498 | 5048 | 2506 | 683.57 | 552.57 |
| [Fast interpreter](linux-x64/interp.json) | 3028 | 2057 | 38641 | 15956 | 72.59 | 70.74 |
| [AOT](linux-x64/aot.json) | 417 | 136 | 1483 | 1551 | 71.75 | 69.94 |

| TeX payload | Files, MiB | ZIP, MiB | Extra system dependency |
| --- | ---: | ---: | --- |
| WebKitGTK helper | 5.64 | 3.81 | WebKitGTK and JavaScriptCore alone occupied 127.15 MiB installed |
| Fast interpreter | 5.54 | 4.12 | glibc and libm |
| AOT | 6.20 | 4.43 | glibc and libm |

Counts include one stripped helper, its runtime where embedded and the TeX
resources required to draw the fixtures. They exclude system libraries,
toolchains, test drivers, notices, unrelated assets and Flutter. WAMR,
QuickJS-NG and zlib are statically linked. The compressed snapshot and packages
in files.bin stay compressed on disk. The 2,500-page WASM address space is
distinct from resident memory. AOT is the only tested standalone option
to stay below eight seconds on every request in these runs.
The interpreter uses less disk but misses the budget. The existing WebView
has the smallest incremental ZIP where its system runtime is already present.

The default AOT compiler targets the build host CPU. The CI workflow uses
generic x86-64, Windows x64 and ARM64 targets, and checks the desktop hosts,
an Android x86-64 emulator and an iOS ARM64 simulator against Chromium.
Check each job result before claiming compatibility. Simulator success cannot
establish signed device support, executable memory policy or store approval.
Web stays on the existing browser WASM path. Future production work would
also require isolation, cancellation, input and SVG policies, PNG export and
license review. See the [asset notices](../../../assets/vendor/science/NOTICES.txt).
