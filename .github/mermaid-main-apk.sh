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
echo XML_START; cat "$out/start.xml"; echo XML_END
echo PNG_START; base64 -w0 "$out/start.png"; echo; echo PNG_END
echo WEBVIEW_START; cat "$out/webview.txt"; echo WEBVIEW_END
adb logcat -d -v threadtime > "$out/start.log"
