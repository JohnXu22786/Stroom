# Opt-in Node Mobile host probe

This is a development and simulator integration only. Normal Android and iOS
builds do not stage, link, or launch Node Mobile. The community runtime is not
enabled for distribution builds and this work does not establish that arbitrary
npm packages are compatible or safe to execute.

## Reproducible setup

The staging script downloads only the pinned RockinChaos Node Mobile v26.15.1
release artifacts. It checks the archive SHA-256, Node version and tag, upstream
Node source commit, and the declared ABI slices before writing generated files.
No runtime binary is committed to the repository.

The loopback bridge authenticates both peers with fresh HMAC-SHA256 challenges;
the shared key stays in app-private startup arguments and is never sent on the
socket. A broker that loses its Flutter host retries for at most two minutes.
The JavaScript broker protocol test runs in both simulator workflow jobs.

Android emulator (x86_64):

```sh
python3 tools/mobile-runtime/stage_node_mobile.py android --android-abis x86_64
STROOM_NODE_MOBILE=1 STROOM_CI_ANDROID_ABI=x86_64 \
  flutter test -d emulator-5554 integration_test/mobile/mobile_node_runtime_test.dart \
  --dart-define=STROOM_NODE_MOBILE=true
```

Android arm64 development build:

```sh
python3 tools/mobile-runtime/stage_node_mobile.py android --android-abis arm64-v8a
STROOM_NODE_MOBILE=1 flutter build apk --debug \
  --dart-define=STROOM_NODE_MOBILE=true
```

iOS Simulator:

```sh
python3 tools/mobile-runtime/stage_node_mobile.py ios-simulator
FLUTTER_XCODE_STROOM_NODE_MOBILE=1 flutter test -d 'iPhone 17 Pro' \
  integration_test/mobile/mobile_node_runtime_test.dart \
  --dart-define=STROOM_NODE_MOBILE=true
```

The script stages generated Android libraries under
`android/app/build/generated/node-mobile-libs` and the simulator framework
under `ios/.node-mobile`. Delete those generated
directories to remove the staged runtime. Android staging replaces the prior
generated ABI set, so each run packages only the ABIs passed to the script. The
checked CI probe uses x86_64, while the normal release ABI setting is
unchanged. The iOS artifact staged here contains arm64 and x86_64 Simulator
slices only. A physical-device iOS slice is deliberately not part of this
simulator-only setup.

## Bridge and probe

`MobileNodeRuntime` starts Node once on demand in a native background thread.
Node runs the bundled JavaScript broker and connects to a Dart-owned server on
127.0.0.1 using a fresh 256-bit token. The server accepts loopback peers only.
Requests and responses use a correlated JSON-lines envelope, with a 1 MiB
frame limit, 60-second startup timeout, and 15-second request timeout. The API
exposes `request(method, params)`, plus health and UTF-8 echo probes. Mobile
local MCP servers run as Node `worker_threads` as their actual main entrypoint,
with a preloaded input/output shim for line-oriented stdio. The Dart MCP client uses the same initialize, list, and
call flow as desktop stdio; Android and iOS do not use `Process.start`.
`npx -y package[@version] [server arguments...]` resolves an already installed
package inside the app-private package root. Package installation and management
remain a separate feature.
`runtime.stop` stops the active broker session while keeping the single Node
engine and loopback listener available for a later `runtime.start`. Socket
disconnects retry the authenticated connection with bounded backoff. The
terminal `shutdown()` API ends Node naturally; the process-wide engine cannot
be initialized again until the app process is restarted.

The stable package root is `<application-support>/mcp-packages/`. The next
installer phase should store each package under its npm name relative to that
root (for example `@scope/name`), with `package.json` recording the installed
version. `npx` version selectors choose the matching installed package version;
the broker accepts exact `major.minor.patch` versions or `latest` and never
downloads packages or starts a shell. A direct `node`
configuration may use an entry script contained under the same root.

The integration test checks Node v26.15.1, round-trips multilingual text,
lists and calls tools through a local MCP fixture, exercises worker crash
recovery, stops the broker, and starts it again. CI prints the first-start-to-probe time
and reports the APK/app and staged runtime sizes. These measurements are for
GitHub-hosted simulators and should not be used as production budgets. The
upstream Android x86_64 library is about 86.3 MB. The staged iOS simulator
framework binary is about 241.5 MB because it contains both simulator slices;
the final app size can differ after signing and packaging.

## Provenance and limitations

The artifacts are from the community-maintained
[RockinChaos/nodejs-mobile v26.15.1 release](https://github.com/RockinChaos/nodejs-mobile/releases/tag/v26.15.1),
not an official Node Mobile release. The verified Node source commit is
`941629326e97614302fbb7094fc4881da338ca26`. The pinned archive digests and
artifact metadata checks are in `tools/mobile-runtime/stage_node_mobile.py`.
This verifies downloaded bytes and the archive's declared build metadata; it
does not independently reproduce native builds or verify their supply-chain
provenance. Maintenance cadence, security response, all other Android ABI
slices, physical devices, app-store policy acceptance, real workloads, and
release-size/performance remain unverified. Distribution stays disabled pending
those reviews.
