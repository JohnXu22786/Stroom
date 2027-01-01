# Mobile Node recovery evidence

This note records bounded host and protocol simulations for the mobile Node runtime. It describes test evidence, not physical-device results.

## Checks

- `node --test --test-name-pattern='starts a Node MCP worker' tests/mobile_node_broker.test.cjs` runs the broker with a real Node worker, sends 512 line-oriented echo messages, measures broker RSS and heap before, during, and after the workload, checks that the worker count returns to zero after stop, then crashes another worker and starts a healthy worker successfully on the same broker.
- `node --test --test-name-pattern='network failures preserve|corrupt installed manifest|recovers an interrupted package replacement' tests/mobile_node_packages.test.cjs` injects a transient registry network failure, retries successfully, replaces a malformed installed manifest, and restores only the matching interrupted package backup.
- `flutter test tests/services/mobile_node_protocol_test.dart --plain-name='simulates background disconnect and foreground recovery'` simulates a background transport disconnect and foreground reconnect using the protocol fake.

## Sample host measurements

On Node v24.19.0 in the Linux CI-style host environment, one 512-message worker soak reported: RSS 61,440,000 bytes before, 80,285,696 bytes during, and 74,846,208 bytes after; heap used 8,806,608 bytes before, 7,953,520 bytes during, and 7,998,128 bytes after. The broker reported zero active workers after stop. These are one-run process-level readings, not a memory budget or a claim that all native memory was reclaimed.

The worker test also verifies that a crashed worker emits an exit event and does not prevent a later worker from starting and responding. The generated TypeScript lifecycle checks preserve a pre-existing similarly named file and remove the unique transpiled temporary entry after worker exit.

## Limits

The network failure uses a deterministic mocked registry fetch. Foreground/background behavior uses a fake broker reconnect, not OS lifecycle APIs. Worker crash and soak checks run on the host Node runtime, not embedded ARM64 Node Mobile. No physical devices were used. These bounded checks do not establish long-duration stability, OS-specific suspend behavior, or production memory limits.
