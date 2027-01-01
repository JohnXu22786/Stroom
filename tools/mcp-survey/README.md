# Static MCP project survey

This survey records 30 public MCP server projects as candidates for a student-focused compatibility review. It prioritizes learning references, study and flashcard workflows, research, notes, documents, and study utilities. It includes general-purpose support servers where students may use them, such as file access, Git, databases, search, and browser research. A separate [mobile compatibility probe](MOBILE_COMPATIBILITY.md) now documents real pinned npm package coverage in the production mobile install and MCP call path.

## What the matrix means

The inventory is a static source review, not an installation or compatibility certification. Each record includes a user-facing purpose, language, stated transport, launch entrypoint, source commit, package version when declared, dependencies, build/install hooks, permissions, blockers, and pinned evidence links. Unknown values are intentionally called out. The recorded commit pins the inspected source snapshot; confirm that it is still the desired release and inspect its lockfile, tool schemas, and permission effects before selecting a package.

Stroom's existing MCP client supports remote Streamable HTTP and legacy SSE on all app platforms, and stdio on desktop platforms. A listed remote service is only a candidate when it exposes a supported HTTP transport and its authentication can be configured safely. A stdio server is a desktop-only candidate in Stroom and requires a local runtime and executable. The survey does not establish arbitrary npm/Python package support on mobile, process isolation, a security boundary, or authorization to execute an entrypoint. Native modules, browser binaries, shell helpers, local files, credentials, outbound network access, and install hooks can each block a candidate.

## Supported-scope summary

- Thirteen projects explicitly document an HTTP-capable mode compatible in transport family with Stroom's client: StudyToolMCP, OpenAlex, Notion, Filesystem, Memory, Sequential Thinking, the Everything fixture server, arXiv, Fetch, Git, Time, Playwright (SSE), and AnkiMCP (Streamable HTTP by default, `--stdio` explicit). The Learning Suite defaults to unauthenticated HTTP on `0.0.0.0:8000/mcp`; its stdio path also fails with pinned FastMCP 2.11.1. It is not a supported Stroom candidate as configured; use its individual stdio server packages instead. This is a candidate list, not a successful handshake result. The Local Wikipedia source also mounts `mcp.sse_app()` at `/`, making it a legacy SSE candidate, but its README's URL and endpoint handshake were not verified; pinned code binds to `0.0.0.0`, so it must not be exposed without a network/auth boundary. OpenEdu's README describes HTTP/SSE behavior, but its source uses a FastMCP decorator signature not supported by the standard MCP SDK v1.x and may fail at import, so no transport is established.
- The remaining entries use stdio or have no verified remote transport. Stroom can launch stdio only on desktop; the presence of a Node or Python package does not add that runtime to Stroom. AnkiMCP's add-on HTTP endpoint is a separate deployment from its surveyed package.
- Stroom's current MCP client sends `initialize` with protocol version `2024-11-05`. Some Python reference servers also advertise a newer protocol era. A matching transport label does not prove protocol-version, authentication, session, or tool-schema compatibility. All candidates need a protocol check before product support is claimed.
- Several candidates can edit Anki collections, files, databases, Git repositories, Slack messages, or browser state. Others can persist OAuth credentials locally or disclose environment/card/document content to external providers. Those effects need tool-level permission review and explicit user controls before enabling them.
- Some HTTP servers reject non-localhost browser origins and send no CORS headers. Stroom Web cannot directly call those endpoints; a proxy or alternate deployment must be reviewed before use. Exposing Filesystem, Memory, Sequential Thinking, or Git HTTP ports can grant access to files, shared mutable state, or repositories to clients that can reach the port, so use an explicit network and authentication boundary.

## Reproduce

From the repository root:

```sh
python3 tools/mcp-survey/render_matrix.py
python3 tools/mcp-survey/validate.py
python3 tools/mcp-survey/validate.py --check-source
```

The first command regenerates [`MATRIX.md`](MATRIX.md) from [`projects.json`](projects.json). The second validates local record shape, uniqueness, completeness, pinned commit references, and HTTPS evidence links without network access. The optional source check makes two read-only GitHub API requests for each distinct repository/commit pair: one confirms the full commit SHA and obtains its root tree SHA; the second recursively checks that tree and verifies every pinned file and directory path/type. It fails on truncated trees. It does not install dependencies, launch a server, or contact MCP endpoints.

## Limits and next validation

- Manifests, README files, and one representative entrypoint per project were inspected read-only at the pinned commits. The survey does not exhaustively review every implementation path or transitive lockfile.
- Versions, dependencies, and build/install hooks are recorded where manifests expose them; absent metadata and tool-level permission uncertainties remain explicitly marked.
- The static survey remains a source/permission inventory; the mobile probe validates only three explicitly pinned package versions and synthetic calls. It does not certify the other surveyed candidates or replace package-level source, lifecycle, platform, and side-effect review.
- The survey does not recommend auto-installing any package. Student-visible selection and permission declaration/consent/revocation remain separate product requirements.
