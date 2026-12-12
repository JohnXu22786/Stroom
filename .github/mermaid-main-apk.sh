#!/usr/bin/env bash
set -uo pipefail
out="$RUNNER_TEMP/mermaid-evidence"
adb install build/app/outputs/flutter-apk/app-release.apk
adb shell dumpsys webviewupdate > "$out/webview.txt"
adb shell dumpsys package com.johntsui.stroom > "$out/package.txt"
adb shell getprop > "$out/device.txt"
python3 .github/mermaid-main-apk.py "$out"
