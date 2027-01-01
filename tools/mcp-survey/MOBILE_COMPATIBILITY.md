# Mobile MCP compatibility checks

The `mobile_node_runtime_test.dart` integration probe exercises the embedded
Node Mobile runtime through Stroom's production npm install, provider enable,
MCP discovery, tool routing, calls, disable, and package removal paths. It
installs these exact public npm releases in the app support directory:

| Package | MCP behavior exercised |
| --- | --- |
| `@modelcontextprotocol/server-everything@2.5.0` | Discover and call `echo` with Unicode text |
| `@modelcontextprotocol/server-sequential-thinking@2.2.2` | Discover and call `sequentialthinking`, then verify its response |
| `@modelcontextprotocol/server-memory@2.2.4` | Create an ephemeral knowledge-graph entity and find it with `search_nodes` |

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

Package installation requires access to the public npm registry. All package
versions are exact and should be changed only alongside refreshed compatibility
evidence.
