#!/usr/bin/env bash
set -euo pipefail
adb install build/app/outputs/flutter-apk/app-release.apk
adb shell dumpsys webviewupdate | head -25 || true
for condition in online offline; do
 if [ "$condition" = offline ]; then adb shell svc wifi disable; adb shell svc data disable; else adb shell svc wifi enable; fi
 for variant in initial current; do
  for run in 1 2 3; do
   adb shell am force-stop com.johntsui.stroom
   adb shell pm clear com.johntsui.stroom >/dev/null
   adb logcat -c
   adb shell monkey -p com.johntsui.stroom 1 >/dev/null
   sleep 3
   if [ "$variant" = current ]; then adb shell input tap 150 50; fi
   sleep 27
   adb exec-out screencap -p > "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.png"
   adb logcat -d -v threadtime > "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.log"
   if [ "$variant" = current ]; then grep -q EXPERIMENT_LOCAL_SELECTED "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.log"; fi
  echo "===== ${condition} ${variant} ${run} ====="
   grep -iE 'mermaid|ERR_INTERNET_DISCONNECTED|ERR_NAME_NOT_RESOLVED|Permission denied|SecurityException|FATAL EXCEPTION|chromium.*ERROR' "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.log" | tail -25 || true
   printf 'SCREEN_%s-%s-%s=' "$condition" "$variant" "$run"; base64 -w0 "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.png"; printf '\n'
  done
 done
done
