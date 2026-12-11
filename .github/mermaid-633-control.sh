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
  sleep 5
  if [ "$variant" = after ]; then adb shell input tap 110 50; fi
  sleep 20
  adb exec-out screencap -p > "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}.png"
  adb logcat -d -v threadtime > "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}.log"
  if [ "$variant" = after ]; then grep -q EXPERIMENT_AFTER_SELECTED "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}.log"; fi
  grep -q EXPERIMENT_SOURCE_TOGGLE_TWO "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}.log"
  echo "CREATION_COUNT_$(grep -c EXPERIMENT_WEBVIEW_CREATED "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}.log")"
  echo "===== $variant $run ====="
  grep -iE 'EXPERIMENT_AFTER_SELECTED|EXPERIMENT_SOURCE_TOGGLE_ONE|EXPERIMENT_SOURCE_TOGGLE_TWO|EXPERIMENT_WEBVIEW_CREATED|WebView was not created|mermaid|SyntaxError|FATAL EXCEPTION' "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}.log" | tail -25 || true
  printf 'SCREEN_%s-%s=' "$variant" "$run"; base64 -w0 "$RUNNER_TEMP/mermaid-evidence/${variant}-${run}.png"; printf '\n'
 done
done
