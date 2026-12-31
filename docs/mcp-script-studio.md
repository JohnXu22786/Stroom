# Custom MCP script studio

Open the MCP configuration page and choose the code icon to create or edit a
custom server. Scripts are saved under Stroom's app-private support directory
in `mcp-packages/.stroom-scripts/<generated-id>/`; the reserved directory name cannot be represented by the app-supported npm package specs. Stroom stores only a generated ID in
MCP configuration. The studio rejects symlinked storage directories and script files. JavaScript uses `.mjs`. TypeScript uses Node's erasable
syntax support and does not run a package installation or transpiler. Remove
unsupported TypeScript syntax if the selected Node runtime reports a syntax
error.

The studio creates a disabled `Custom scripts` group. Save does not start the
server or enable its tools. Enable the group only after reviewing the source.
The explicit Test action runs the current unsaved source through the existing
MCP client, asks for initialization and `tools/list`, and lets the user select a
discovered tool and enter JSON arguments before making a bounded test call. It
applies a 20 second connection, 10 second listing, and 30 second tool-call
bound, then disposes the client and removes the temporary candidate file. Node is required on desktop. Android and iOS use
the app's bundled Node runtime when it is available. Local stdio is unavailable
on Web; use a remote MCP server there.

Scripts execute with the app user's permissions and can access resources that
the app process can access. The studio does not provide a shell command field,
package installer, filesystem browser, or runtime isolation. Review code before
enabling it.

AI assist is optional and requires an enabled configured LLM. Before sending,
the user sees the request and confirms. Only that request and the current source
are sent to the configured endpoint; chat history, tool definitions, keys, and
other files are not added to the prompt. The returned suggestion is shown for
review and must be applied explicitly. It is never run or saved automatically.
