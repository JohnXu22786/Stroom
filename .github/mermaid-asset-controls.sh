#!/usr/bin/env bash
set -euo pipefail
adb install /tmp/mermaid_asset_control/build/app/outputs/flutter-apk/app-debug.apk
adb logcat -c
adb shell monkey -p com.example.mermaid_asset_control 1 >/dev/null
sleep 15
adb logcat -d -v threadtime > "$RUNNER_TEMP/mermaid-evidence/asset-controls.log"
grep -E 'CONTROL_815|CONTROL_966|CONTROLS_PASS' "$RUNNER_TEMP/mermaid-evidence/asset-controls.log"
grep -q 'CONTROLS_PASS' "$RUNNER_TEMP/mermaid-evidence/asset-controls.log"
