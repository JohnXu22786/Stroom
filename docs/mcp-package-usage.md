# Managing imported MCP packages

Importing an MCP JSON configuration saves its servers in a disabled group. The import preview identifies each server's transport from its `url` or `command` field, reports whether that transport is available in the current app build, and flags empty or obvious placeholder values without showing their contents. It shows a server purpose only when the config supplies a description; tool input requirements are available only after connecting to a server that provides tools. Import does not download or run commands. Review is optional: leave AI review enabled to request an advisory review, or turn it off to import without making a model call.

For local `npx` servers on supported mobile platforms, open the saved server and use the package controls to check, install, update, or remove its npm package. Installation downloads the package and dependencies but does not enable the MCP group. Enable the group only after checking that the package is suitable for your device and that you trust its source. Some packages and native dependencies may not support every device.

If a package operation fails, use Retry after checking the connection, available storage, and package version. For compatibility failures, check the package's platform requirements or choose a supported version. If npm rejects a request, check the package name and access; if npm is rate limiting requests, wait before retrying. If the package is in use, disable its MCP group before removing it. Error messages do not expose local paths or registry request details.

Keep API keys and other credentials in the app's protected configuration fields. Do not paste secrets into descriptions, package names, screenshots, or support reports.
