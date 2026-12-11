#!/usr/bin/env bash
set -euo pipefail
adb install build/app/outputs/flutter-apk/app-release.apk
adb shell dumpsys webviewupdate | head -25 || true
for condition in online offline; do
 if [ "$condition" = offline ]; then adb shell svc wifi disable; adb shell svc data disable; else adb shell svc wifi enable; fi
 for run in 1 2 3; do
  adb shell am force-stop com.johntsui.stroom
  adb shell pm clear com.johntsui.stroom >/dev/null
  adb logcat -c
  adb shell monkey -p com.johntsui.stroom 1 >/dev/null
  sleep 20
  adb exec-out screencap -p > "$RUNNER_TEMP/mermaid-evidence/${condition}-${run}.png"
  adb logcat -d -v threadtime > "$RUNNER_TEMP/mermaid-evidence/${condition}-${run}.log"
  echo "===== ${condition} ${run} ====="
  grep -iE 'mermaid|Permission denied|SecurityException|FATAL EXCEPTION|chromium.*ERROR' "$RUNNER_TEMP/mermaid-evidence/${condition}-${run}.log" | tail -30 || true
  printf 'SCREEN_%s-%s=' "$condition" "$run"; base64 -w0 "$RUNNER_TEMP/mermaid-evidence/${condition}-${run}.png"; printf '\n'
 done
done
