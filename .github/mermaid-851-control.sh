#!/usr/bin/env bash
set -euo pipefail
adb install build/app/outputs/flutter-apk/app-release.apk
adb shell dumpsys webviewupdate | head -25 || true
for variant in before after; do
 for run in 1 2 3; do
  adb shell am force-stop com.johntsui.stroom
  adb shell pm clear com.johntsui.stroom >/dev/null
  adb logcat -c
  adb shell monkey -p com.johntsui.stroom 1 >/dev/null
  sleep 2
  if [ "$variant" = after ]; then adb shell input tap 110 50; fi
  sleep 16
  adb exec-out screencap -p > "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}-error.png"
  adb shell input tap 160 343
  sleep 20
  adb exec-out screencap -p > "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}-retry.png"
  adb logcat -d -v threadtime > "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}.log"
  echo "===== $variant $run ====="
  grep -iE 'WebView was not created|mermaid|SyntaxError|FATAL EXCEPTION' "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}.log" | tail -25 || true
  for phase in error retry; do printf 'SCREEN_%s-%s-%s=' "$variant" "$run" "$phase"; base64 -w0 "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}-${phase}.png"; printf '\n'; done
 done
done
