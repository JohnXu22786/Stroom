# Mobile Node.js, npm, TypeScript, and MCP feasibility prototype

This prototype is tracked in the `v0.7` line as an isolated feasibility harness. It exercises the upstream `nodejs-mobile` v18.20.4 Android and iOS Simulator libraries in their sample hosts. It does **not** embed the runtime in Stroom or make npm packages available to the Stroom app.

The Android and iOS Simulator CI workflows check:

1. Node runtime version and raw UTF-8 behavior. Android requires the known unmodified Node Mobile module-loading failure (RangeError: Index out of range). iOS checks a Unicode Buffer round-trip and records either the exact decoded bytes or that specific RangeError; any other result fails. Simulator behavior is therefore measured rather than assumed to match across platforms.
2. A separately loaded, committed UTF-8 compatibility shim, followed by a clean `npm ci` into an app-private fixture directory from the checked-in manifest and lockfile. The manifest uses a real npm `overrides` entry pinning transitive `fast-uri` to 3.1.0.
3. Runtime verification of the installed override, TypeScript-to-JavaScript transpilation with Sucrase, and execution of the result.
4. MCP `initialize`, `tools/list`, and `tools/call` using the SDK's linked in-memory client/server transport.

The MCP test runs both endpoints in the same embedded Node process. It does **not** test a separately spawned MCP server or Stroom's host transport.

The Android workflow downloads the official Node Mobile v18.20.4 release, verifies its published archive SHA-256, and packages the x86_64 library only for emulator testing. Its upstream Gradle 6.7.1 sample wrapper uses the official `downloads.gradle.org` distribution and verifies the pinned SHA-256 because the default URL redirects to GitHub Releases. The iOS workflow downloads the official v18.20.4 iOS framework, verifies its published SHA-256, and runs the upstream sample in an iOS Simulator. Both workflows download npm 10.8.2, verify its published SHA-512 integrity, and bundle it only into the sample app. The npm package is Artistic-2.0 licensed; its license file is included in the test app. These are not Stroom release artifacts or release-size estimates.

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

Store-policy constraints need product review before any code-loading feature ships. Apple's [App Review Guidelines, section 2.5.2](https://developer.apple.com/app-store/review/guidelines/#software-requirements) restrict downloading and executing code that introduces or changes app functionality, with a narrow education exception for code that is completely viewable and editable by the user. Google's [Google Play Device and Network Abuse policy](https://support.google.com/googleplay/android-developer/answer/9888379) restricts downloading executable code outside Google Play, and Android's [security guidance on dynamic code loading](https://developer.android.com/privacy-and-security/risks/dynamic-code-loading) describes its integrity risks. These policies do not establish approval for this prototype; seek current platform-policy review for a concrete product design.

The existing simulator CI measures the upstream sample, not a Stroom-integrated application, installed release size, peak memory during real workloads, multi-process concurrency, cleanup after OS termination, physical-device performance, or store acceptance. Those remain release gates for any future integration. No production runtime or code-execution path is changed by this POC.
