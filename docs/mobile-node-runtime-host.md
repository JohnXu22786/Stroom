# Mobile Node runtime host

Android and iOS release builds include the pinned Node Mobile runtime by
default. Debug builds omit it unless explicitly enabled. Any mobile build can
disable it with `--dart-define=STROOM_NODE_MOBILE=false` for a special
distribution channel. Including the runtime does not start Node during app
startup, chat, configuration import, package status checks, or package listing;
the runtime starts on the first actual local MCP server launch or explicit
package-management request. Desktop continues to use system Node.

## Reproducible setup

Install Node.js and npm on the build host. The staging script runs npm ci with
lifecycle scripts disabled and bundles the locked JavaScript installer into
`assets/mobile-node/packages.bundle.cjs` before Flutter packages the app. It
also downloads the pinned RockinChaos Node Mobile v26.15.1 release artifacts.
It checks the archive SHA-256, Node version and tag, upstream Node source commit,
and declared ABI slices before writing generated files. No runtime binary is
committed to the repository.

Android emulator (x86_64):

```sh
python3 tools/mobile-runtime/stage_node_mobile.py android --android-abis x86_64
STROOM_NODE_MOBILE=1 STROOM_CI_ANDROID_ABI=x86_64 \
  flutter test -d emulator-5554 integration_test/mobile/mobile_node_runtime_test.dart \
  --dart-define=STROOM_NODE_MOBILE=true
```

Android arm64 release build (enabled by default):

```sh
python3 tools/mobile-runtime/stage_node_mobile.py android --android-abis arm64-v8a
flutter build apk --release

# Special release channel without embedded Node:
flutter build apk --release --dart-define=STROOM_NODE_MOBILE=false
```

iOS Simulator:

```sh
python3 tools/mobile-runtime/stage_node_mobile.py ios-simulator
FLUTTER_XCODE_STROOM_NODE_MOBILE=1 flutter test -d 'iPhone 17 Pro' \
  integration_test/mobile/mobile_node_runtime_test.dart \
  --dart-define=STROOM_NODE_MOBILE=true
```

iOS arm64 device release build (enabled by default):

```sh
python3 tools/mobile-runtime/stage_node_mobile.py ios-device
flutter build ios --release --no-codesign

# Special release channel without embedded Node:
flutter build ios --release --no-codesign \
  --dart-define=STROOM_NODE_MOBILE=false
```

The script stages generated Android libraries under
`android/app/build/generated/node-mobile-libs`, and the selected iOS framework
under `ios/.node-mobile`. Android staging replaces the generated ABI set, so
each run packages only the ABIs passed to the script. Release packaging selects
Android `arm64-v8a` and iOS `ios-arm64`; the simulator probe uses Android
`x86_64` and iOS arm64/x86_64 simulator slices. Delete generated directories to
remove staged runtimes. Device installation and testing are not part of this
simulator-only task.

## Runtime behavior and verification

`MobileNodeRuntime` starts Node once on demand in a native background thread.
Node runs the bundled JavaScript broker and connects to a Dart-owned server on
127.0.0.1 using a fresh 256-bit token. The server accepts loopback peers only.
Requests and responses use correlated JSON-lines envelopes with a 1 MiB frame
limit, 60-second startup timeout, and 15-second request timeout (five minutes
for installs and updates). Mobile local MCP servers run as Node
`worker_threads` as their actual main entrypoint, with a preloaded input/output
shim for line-oriented stdio. The Dart MCP client uses the same initialize,
list, and call flow as desktop stdio; Android and iOS do not use `Process.start`.

Importing a configuration does not install a package or launch Node. Package
status and listing operations read local manifests without starting Node. An
explicit install, update, or remove request starts the installer bundle. Node
also starts when an enabled local stdio MCP server is actually launched. The installer uses
the public npm registry, accepts exact versions or latest, checks tarball
integrity, and skips lifecycle scripts. Packages requiring native addons or
build scripts may fail. Only enable trusted code. Import review covers
configuration, not downloaded dependencies. Node workers have the app's
permissions; runtime isolation is not provided.

The simulator integration checks Node v26.15.1, multilingual round trips,
fixture MCP discovery and calls, worker crash recovery, broker stop/restart,
and a full npm package installation and call. It records cold startup, warm
echo latency, and process memory before and after Node starts. Android reports
PSS; iOS reports resident memory. Broad CI bounds catch regressions without
claiming production budgets. CI separately builds Android arm64 and iOS
arm64 device release artifacts with Node enabled and disabled, checks runtime
presence and architecture, and reports app sizes and runtime size deltas. These
simulator timings do not establish ARM64 release performance or physical-device
behavior. Review CI summaries before making size or performance claims.

## Provenance and limitations

The artifacts are from the community-maintained
[RockinChaos/nodejs-mobile v26.15.1 release](https://github.com/RockinChaos/nodejs-mobile/releases/tag/v26.15.1),
not an official Node Mobile release. The verified Node source commit is
`941629326e97614302fbb7094fc4881da338ca26`. The pinned archive digests and
artifact metadata checks are in `tools/mobile-runtime/stage_node_mobile.py`.
This verifies downloaded bytes and declared build metadata; it does not
independently reproduce native builds or verify supply-chain provenance.
Maintenance cadence and security response remain ecosystem risks. Only Android
arm64-v8a and iOS arm64 device artifacts are selected for release; the runtime
probe still uses Android x86_64 and iOS Simulator. Physical-device behavior,
sustained workload performance, and store review remain outside this task.
