# Mobile Node.js, npm, TypeScript, and MCP feasibility prototype

This prototype is tracked in the `v0.7` line as an isolated feasibility harness. It exercises Node.js v26.15.1 Android and iOS Simulator libraries from the community-maintained `RockinChaos/nodejs-mobile` v26.15.1 release (tag commit `4de8cbc482840daf308ed5f09aee3abae93df3c0`) in the upstream v18.20.4 sample hosts. The runtime archives are pinned to the v26.15.1 release and their SHA-256 digests are checked in CI. This is a community build of Node.js commit `941629326e97614302fbb7094fc4881da338ca26`; it is not an official `nodejs-mobile` release. It does **not** embed the runtime in Stroom or make npm packages available to the Stroom app.

The Android and iOS Simulator CI workflows check:

1. Exact Node runtime version (`v26.15.1`) and raw UTF-8 behavior. Each platform checks a Unicode Buffer round-trip without a compatibility shim and requires exact decoded bytes.
2. A clean `npm ci` into an app-private fixture directory from the checked-in manifest and lockfile. The manifest uses a real npm `overrides` entry pinning transitive `fast-uri` to 3.1.0.
3. Runtime verification of the installed override, TypeScript-to-JavaScript transpilation with Sucrase, and execution of the result.
4. MCP `initialize`, `tools/list`, and `tools/call` using the SDK's linked in-memory client/server transport.

The MCP test runs both endpoints in the same embedded Node process. It does **not** test a separately spawned MCP server or Stroom's host transport.

The Android workflow downloads the community v26.15.1 archive and packages its arm64-v8a, armeabi-v7a, and x86_64 libraries in the sample APK; CI exercises the x86_64 library on an emulator only. The sample's NDK pin is aligned to the release builder's NDK r29 (29.0.14206865) so its JNI host and runtime share the native toolchain. The iOS archive includes arm64 device and arm64/x86_64 Simulator slices; CI exercises an iOS Simulator only, with the framework declaring minimum iOS 14.0. The upstream v18.20.4 sample harness remains pinned to retain its known host integration. Its Gradle 6.7.1 wrapper uses the official `downloads.gradle.org` distribution and verifies the pinned SHA-256 because the default URL redirects to GitHub Releases. Both workflows download npm 10.8.2, verify its published SHA-512 integrity, and bundle it only into the sample app. The npm package is Artistic-2.0 licensed; its license file is included in the test app. These are not Stroom release artifacts or release-size estimates.

The Android CI runner removes the upstream sample's unconditional `AtExitHook` failure sentinel. It polls each Node launch for an explicit result marker and fails after a bounded wait if no marker appears. Marker checks accept only `TestNode` info-priority runtime output, so the sample's verbose `Args:` echo and error source lines cannot satisfy a check. A focused regression test covers both the echoed-argument failure and a real runtime marker.

## Lifecycle bridge experiment

Both simulator workflows install eleven local npm fixtures and core-js 3.45.1 through npm 10.8.2 while the embedded Node process is running:

- node postinstall.cjs must run in-process and write a marker file.
- An asynchronous timer plus `fs.promises` postinstall must complete before npm reports success.
- An asynchronous `process.exit(0)` must complete its lifecycle without terminating the npm host.
- A no-argument asynchronous `process.exit()` preserves the current exit code.
- An asynchronous lifecycle error must stop its interval and report the original error instead of masking it with a timeout.
- A synchronous `process.exit(0)` must complete its lifecycle without leaving an interval running.
- A lifecycle with a persistent interval must time out and cancel its interval instead of hanging npm.
- A `node -e "try{require('./postinstall')}catch(e){}"` fixture checks the inline JS command form used by core-js 3.45.1.
- The actual core-js 3.45.1 package must install and run its postinstall hook, confirmed by the hook's output.
- node postinstall.ts must transpile with the installed Sucrase package, run in-process, and write a marker file.
- A JS hook calling child_process.execFileSync must fail with an unsupported-external-executable error.
- node-gyp rebuild must fail with an unsupported-lifecycle-command error.

The prototype intercepts npm's internal @npmcli/promise-spawn implementation. This is not a supported npm extension point and is pinned to npm 10.8.2. The bridge accepts direct CommonJS JS/TS file entries and a simple quoted `node -e` entry, and waits for finite asynchronous work before reporting success. A lifecycle hook that does not become idle within 30 seconds fails. Shell compositions, ESM lifecycle files, native compilers/modules, and unavailable external programs remain unsupported. It is not a security boundary and does not ask an assistant to substitute or invent commands. Passing simulator tests would establish only these fixtures and this npm version, not general package compatibility.

The CI workflows run for pull requests targeting `v0.7`, for changes merged to `v0.7`, or by manual dispatch. Desktop runtime behavior, a polished end-user interface, production Stroom integration, physical devices, and App Store acceptance are not tested here.

## Phase 2 runtime measurements and architecture decision

The simulator workflows now report upstream runtime library size, installed npm fixture disk size, launch-to-result wall time, and a Node-side snapshot of RSS, heap, and external memory. `runtime-benchmark.cjs` runs a deterministic 1 MiB allocation and eight overlapping timer tasks, emits one JSON record, and exits. CI also removes the installed packages/cache and checks cleanup. These values are measurements of the upstream sample on GitHub-hosted simulators; they are not Stroom app-size deltas, low-end student-device results, or production capacity limits. Android's logcat polling is one-second-granularity. The iOS launch wall time includes simulator launch and process completion. Re-run on representative physical devices before using these as product budgets.

The harness deliberately does not execute remote MCP servers or arbitrary user code. Its current MCP API check is an in-memory client/server pair in one Node process. The npm lifecycle bridge runs package hooks inside that process and is an interception of npm 10.8.2 internals, not an isolation boundary. A hook can access the app's process permissions and data; unsupported native commands are rejected for compatibility, not security. Node Mobile does not provide a separate app sandbox or per-package permission system. Therefore this prototype is unsuitable for executing untrusted packages or student-submitted code on-device.

For a student-facing execution feature, use one of these bounded directions:

- Prefer a server-side isolated execution service with per-run disposable containers or microVMs, strict resource/time/network limits, no secrets, and explicit data retention rules. This supports broader package ecosystems but adds service cost, network dependence, and operational security work.
- For offline/mobile use, define a small capability-limited language or vetted WASM module set with no filesystem/network/process access by default. This is less compatible than npm/Node but gives the app an enforceable permission surface.
- Keep Node Mobile as an app-owned trusted runtime only for bundled, reviewed extensions. Do not treat process hooks, a JS wrapper, or the OS app sandbox as isolation between mutually untrusted scripts.

Store-policy constraints need product review before any code-loading feature ships. Apple's [App Review Guidelines, section 2.5.2](https://developer.apple.com/app-store/review/guidelines/#software-requirements) restrict downloading and executing code that introduces or changes app functionality, with a narrow education exception for code that is completely viewable and editable by the user. Google's [Google Play Device and Network Abuse policy](https://support.google.com/googleplay/android-developer/answer/16559646?hl=en) restricts downloading executable code outside Google Play but describes an interpreter/VM exception with limits; Android's [security guidance on dynamic code loading](https://developer.android.com/privacy-and-security/risks/dynamic-code-loading) describes its integrity risks. These policies do not establish approval for this prototype; seek current platform-policy review for a concrete product design.

The existing simulator CI measures the upstream sample, not a Stroom-integrated application, installed release size, peak memory during real workloads, multi-process concurrency, cleanup after OS termination, physical-device performance, or store acceptance. Those remain release gates for any future integration. No production runtime or code-execution path is changed by this POC.

## Runtime upgrade assessment (checked 2026-12-19)

Node.js v26.15.1 is the latest stable release and is an active LTS line. The mobile artifacts used here are published by [RockinChaos/nodejs-mobile](https://github.com/RockinChaos/nodejs-mobile/releases/tag/v26.15.1), built from the Node.js v26.15.1 source tag. They are community-maintained binaries, not official Node Mobile artifacts. The archive sizes are download sizes, not compressed Stroom APK/IPA deltas or installed runtime sizes. The original official Node Mobile sample remains at v18.20.4 only as the test harness; all runtime version checks target v26.15.1.

The archive build-info records Node.js commit `941629326e97614302fbb7094fc4881da338ca26`, module ABI 147, and N-API 10. Android CI builds the legacy sample harness with Android API 26, NDK r29 / 29.0.14206865, and emulator API 29; iOS CI uses the sample's Xcode project on the Xcode 26 simulator image with a NodeMobile framework minimum of iOS 14.0. These checks establish compatibility only for those build and simulator configurations. The output remains a community port and needs independent reproducible-build and security-maintenance review before any production use.

This prototype now measures a Node 26 port through both simulator harnesses, but it does not validate physical devices, all Android ABIs, deployment targets, or production behavior. Before treating the port as a production candidate, independently verify the fork's source/build provenance, reproduce native artifacts, establish a security patch and major-version update cadence, and rerun benchmarks on representative devices.

### Isolation choices by platform

| Approach | Android | iOS | Limitation |
| --- | --- | --- | --- |
| Embedded JS engine with a small host API | A bundled interpreter can expose an explicit capability bridge. | Same model; keep APIs behind a small bridge. | The guest shares the app process and its OS sandbox, so there is no OS-level boundary. Guest access to app data depends on which host APIs are exposed; CPU and memory use share the app's process budget and need explicit limits. Engines without Node compatibility do not provide Node built-ins or npm packages by default. |
| OS-managed secondary process | Android's [`isolatedProcess` service](https://developer.android.com/guide/topics/manifest/service-element) runs with no permissions of its own and communicates through the service API. | App extensions run as OS-managed separate processes. Apple defines supported extension APIs; iOS 26 also supports host-defined extension points through [`AppExtensionPoint`](https://developer.apple.com/documentation/extensionfoundation/appextensionpoint). Extensions still use signed bundled executables and constrained lifecycles, and are not general-purpose arbitrary student-code workers. See [Apple's app extension overview](https://developer.apple.com/documentation/technologyoverviews/app-extensions). | Android would need a narrow IPC protocol, explicit resource limits, and careful access mediation; the sample does not implement or benchmark this. iOS extensions cannot be treated as a drop-in Node child process or generic downloaded-code sandbox. Store policy still applies on both platforms. |
| Remote disposable runner | Same client protocol as iOS. | Same client protocol as Android. | A server-side container or microVM can enforce per-run filesystem, network, memory, CPU, and time limits consistently. It adds service cost, connectivity requirements, and privacy/retention responsibilities. |

For student code, the practical choices are a deliberately restricted language/runtime with a narrow capability API, or remote disposable execution. Do not equate a JavaScript engine, npm lifecycle filter, Android app sandbox, or iOS app container with an OS-level boundary between mutually untrusted programs. The process-isolation options above are architecture paths for further review, not capabilities implemented by this prototype.
