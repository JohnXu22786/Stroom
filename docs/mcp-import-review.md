# MCP import review

## Scope

The import screen accepts standard `mcpServers` JSON and can ask a configured chat model to review a sanitized configuration summary. Review is on by default and requires the user to approve sending that summary. Turning review off imports without a model call. Imported servers stay in a disabled group until the user enables them.

The management view records whether the import was reviewed or skipped, when it happened, and the provider/model used. It also stores the bounded report. Editing the MCP configuration marks the previous review as invalidated while retaining its provenance for context.

Import, review and saved-record copy follows the device platform locale: English for English locales, with Chinese as the fallback.

## Redaction and limits

Before a summary is sent, configuration values, non-package command arguments, URL routes and queries are removed. Before a model report is shown or saved, the app redacts imported environment and header values, hidden command arguments, endpoint routes, common credential-shaped text, and short whole-token secret values. Saved reports are limited to 4,000 characters. The import flow does not install or execute imported commands.

This is best-effort text redaction. It cannot guarantee removal of a private value that the model invents or transforms. The model provider may process the approved summary outside the app. Review suggestions are advisory and do not establish that a server is safe or trustworthy.

Package source and transitive dependency review is not implemented. This flow does not download packages, upload local source, or execute code for that review.
