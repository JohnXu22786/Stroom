#!/usr/bin/env bash
set -euo pipefail
adb install build/app/outputs/flutter-apk/app-release.apk
adb shell dumpsys webviewupdate | head -25 || true
for condition in online offline; do
 if [ "$condition" = offline ]; then adb shell svc wifi disable; adb shell svc data disable; else adb shell svc wifi enable; fi
 for variant in baseline candidate; do
  for run in 1 2 3; do
   adb shell am force-stop com.johntsui.stroom
   adb shell pm clear com.johntsui.stroom >/dev/null
   adb logcat -c
   adb shell monkey -p com.johntsui.stroom 1 >/dev/null
   sleep 3
   if [ "$variant" = candidate ]; then adb shell input tap 180 50; fi
   sleep 27
   adb exec-out screencap -p > "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.png"
   adb logcat -d -v threadtime > "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.log"
   echo "===== ${condition} ${variant} ${run} ====="
   grep -q "CONTROL_SELECTED_${variant}" "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.log"
   if [ "$1" = 30 ] && [ "$variant" = baseline ]; then
     grep -q "CONTROL_ERROR_.*mermaid is not defined" "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.log"
   else
     grep -q "CONTROL_RENDER_${variant}_OK" "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.log"
   fi
   grep -iE 'mermaid|chromium.*ERROR|FATAL EXCEPTION' "$RUNNER_TEMP/mermaid-evidence/${condition}-${variant}-${run}.log" | tail -25 || true
  done
 done
done
