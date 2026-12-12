#!/usr/bin/env bash
set -uo pipefail
out="$RUNNER_TEMP/mermaid-evidence"
adb install build/app/outputs/flutter-apk/app-release.apk
adb shell dumpsys webviewupdate > "$out/webview.txt"
adb shell dumpsys package com.johntsui.stroom > "$out/package.txt"
adb shell getprop > "$out/device.txt"
adb shell am force-stop com.johntsui.stroom
adb logcat -c
adb shell monkey -p com.johntsui.stroom 1
sleep 45
adb exec-out screencap -p > "$out/start.png"
adb shell uiautomator dump /sdcard/window.xml
adb pull /sdcard/window.xml "$out/start.xml"
adb logcat -d -v threadtime > "$out/start.log"
