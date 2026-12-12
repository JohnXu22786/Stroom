#!/usr/bin/env bash
set -euo pipefail
adb install build/app/outputs/flutter-apk/app-release.apk
adb shell dumpsys webviewupdate | head -25 || true
coords=''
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
    types=1
    if [ "$network" = online ]; then types=5; fi
    for diagram in $(seq 1 "$types"); do
      sleep 35
      name="${network}-${n}-${diagram}"
      adb exec-out screencap -p > "$RUNNER_TEMP/evidence/$name.png"
      adb logcat -d > "$RUNNER_TEMP/evidence/$name.log"
      echo "RESULT_$name"
      grep -E 'CONTROL_RENDER_|CONTROL_ERROR_|FATAL EXCEPTION' "$RUNNER_TEMP/evidence/$name.log" || true
      if [ "$network" = online ]; then grep -q CONTROL_RENDER_OK "$RUNNER_TEMP/evidence/$name.log"; else grep -q 'CONTROL_ERROR_.*network' "$RUNNER_TEMP/evidence/$name.log"; fi
      if [ "$diagram" -lt "$types" ]; then
        if [ -z "$coords" ]; then
          adb shell uiautomator dump /sdcard/stroom-ui.xml >/dev/null
          adb exec-out cat /sdcard/stroom-ui.xml > "$RUNNER_TEMP/evidence/$name.xml"
          coords=$(python3 - "$RUNNER_TEMP/evidence/$name.xml" <<'PY'
import re,sys,xml.etree.ElementTree as ET
root=ET.parse(sys.argv[1]).getroot()
for node in root.iter():
 if 'NEXT_DIAGRAM' in (node.get('content-desc','') + node.get('text','')):
  match=re.fullmatch(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]',node.get('bounds',''))
  if match:
   a,b,c,d=map(int,match.groups()); print((a+c)//2,(b+d)//2); break
else: raise SystemExit('NEXT_DIAGRAM button not found')
PY
)
        fi
        adb logcat -c
        adb shell input tap $coords
      fi
    done
    adb shell dumpsys connectivity | grep 'Active default network' | tee "$RUNNER_TEMP/evidence/${network}-${n}-network-after.txt"
  done
done
