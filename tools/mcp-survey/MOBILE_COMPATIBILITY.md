# Mobile MCP compatibility checks

The `mobile_node_runtime_test.dart` integration probe exercises the embedded
Node Mobile runtime through Stroom's production npm install, provider enable,
MCP discovery, tool routing, calls, disable, and package removal paths. It
installs these exact public npm releases in the app support directory:

| Package | MCP behavior exercised |
| --- | --- |
| `@modelcontextprotocol/server-everything@2025.12.18` | Discover and call `echo` with Unicode text |
| `@modelcontextprotocol/server-sequential-thinking@2025.12.18` | Discover and call `sequentialthinking`, then verify its response |
| `@modelcontextprotocol/server-memory@2025.9.25` | Create an ephemeral knowledge-graph entity and find it with `search_nodes` |

The probe uses synthetic content and no API keys, personal data, paid services,
or external search service. `search_nodes` exercises the real package's local
knowledge-graph search. The memory fixture is stored under the app-private Node
runtime directory and deleted after its server is stopped. CI runs the
probe on the Android emulator and iOS Simulator; this is compatibility evidence
for these package versions and simulator environments, not a security boundary
or a claim that arbitrary npm packages work on mobile.

Run the probe on a configured mobile simulator with:

```sh
flutter test -d <simulator-id> integration_test/mobile/mobile_node_runtime_test.dart \
  --dart-define=STROOM_NODE_MOBILE=true --reporter expanded
```

Package installation requires access to the public npm registry. Only the
top-level server releases are pinned. The installer resolves transitive ranges
at install time, so a new dependency release can change the result.

The embedded Node build lacks ICU support for Unicode property escapes in
regular expressions. Everything 2.5.0 loads a bundled AJV provider containing
such an expression during startup. The existing worker workaround applies only
to the standalone fast-uri module. The releases above passed a Linux stdio
probe using the production installer and a module hook to reject unsupported
expressions on the exercised paths. This simulation does not cover other tools,
HTTP transports, or every ICU difference. Recheck both mobile CI jobs after
changing a pin.
