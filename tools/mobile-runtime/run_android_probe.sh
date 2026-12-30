#!/usr/bin/env bash
set -uo pipefail

log="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/mobile-node-android-test.log"
run_probe() {
  timeout --signal=TERM --kill-after=15s 12m flutter test \
    -d emulator-5554 \
    integration_test/mobile/mobile_node_runtime_test.dart \
    --dart-define=STROOM_NODE_MOBILE=true \
    --reporter expanded \
    --verbose >"$log" 2>&1
}

set +e
run_probe
result=$?
if [ "$result" -ne 0 ] && \
  python3 tools/mobile-runtime/report_android_probe.py retryable-429 "$log"; then
  echo '::notice::Retrying the Android integration probe once after an HTTP 429 response.'
  log="${log}.retry"
  run_probe
  result=$?
fi
set -e

if [ "$result" -ne 0 ]; then
  python3 tools/mobile-runtime/report_android_probe.py failure "$log"
  exit "$result"
fi

if ! python3 tools/mobile-runtime/report_android_probe.py metrics "$log" --platform android \
  | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"; then
  exit 1
fi

du -h \
  build/app/outputs/flutter-apk/app-debug.apk \
  android/app/build/generated/node-mobile-libs/x86_64/libnode.so
