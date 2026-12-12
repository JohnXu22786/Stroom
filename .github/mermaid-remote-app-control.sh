#!/usr/bin/env bash
set -euo pipefail
adb install build/app/outputs/flutter-apk/app-release.apk
adb shell dumpsys webviewupdate | head -25 || true
for network in offline online; do
  if [ "$network" = offline ]; then adb shell cmd connectivity airplane-mode enable; adb shell svc wifi disable; adb shell svc data disable; else adb shell cmd connectivity airplane-mode disable; adb shell svc wifi enable; adb shell svc data enable; fi
  sleep 15
  for n in 1 2 3; do
    adb shell am force-stop com.johntsui.stroom
    adb shell pm clear com.johntsui.stroom | grep -q Success
    adb shell dumpsys connectivity | grep 'Active default network' | tee "$RUNNER_TEMP/evidence/${network}-${n}-network.txt"
    if [ "$network" = offline ]; then grep -q 'Active default network: none' "$RUNNER_TEMP/evidence/${network}-${n}-network.txt"; else grep -Eq 'Active default network: [0-9]+' "$RUNNER_TEMP/evidence/${network}-${n}-network.txt"; fi
    adb logcat -c
    adb shell monkey -p com.johntsui.stroom 1 >/dev/null
    sleep 45
    adb shell dumpsys connectivity | grep 'Active default network' | tee "$RUNNER_TEMP/evidence/${network}-${n}-network-after.txt"
    adb exec-out screencap -p > "$RUNNER_TEMP/evidence/${network}-${n}.png"
    adb logcat -d > "$RUNNER_TEMP/evidence/${network}-${n}.log"
    echo "RESULT_${network}_${n}"
    grep -E 'CONTROL_RENDER_|CONTROL_ERROR_|FATAL EXCEPTION' "$RUNNER_TEMP/evidence/${network}-${n}.log" || true
    printf 'SCREEN_%s_%s=' "$network" "$n"; base64 -w0 "$RUNNER_TEMP/evidence/${network}-${n}.png"; printf '\n'
    if [ "$network" = online ]; then test "$(grep -c CONTROL_RENDER_OK "$RUNNER_TEMP/evidence/${network}-${n}.log")" -ge 5; else test "$(grep -c 'CONTROL_ERROR_.*network' "$RUNNER_TEMP/evidence/${network}-${n}.log")" -ge 5; fi
  done
done
