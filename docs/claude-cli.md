# Claude Code in Stroom desktop

1. Install the official native Claude Code CLI for the current OS user at
   `~/.local/bin/claude` (Windows uses `%USERPROFILE%\.local\bin\claude.exe`).
   Use a version that supports safe mode and restricted print mode. The flags
   were checked against 2.1.348. Use only a trusted installation and computer.
2. Choose Anthropic → Claude Code CLI in Accounts and select **Sign in with browser**.
   Alternatively run `claude auth login` in a terminal. Complete the official sign-in in the
   browser. The CLI controls the browser and stores the login. Stroom's browser
   preference does not apply.
3. Check the login, name the account and save.
   Reopen the account details to check the login. Add a model to a group and
   select it in Chat or a Task Flow. Try a short text prompt to verify inference.
   The login check alone does not confirm model entitlement or remaining quota.
4. To reconnect, select **Sign in with browser** again. All entries use the current
   desktop CLI user, including after a change of login. Delete the Stroom entry
   to remove that route. Run `claude auth logout` to sign out of the CLI.

Each turn sends text history as JSON to an independent print process. The
CLI handles network access and model defaults. Availability, billing and usage
limits depend on your account and provider terms. Model aliases are Sonnet,
Opus and Haiku. No attachments, tools, MCP servers, shell actions, session
resume, per-request sampling controls or CLI API-key login are supported.
Use Anthropic API Key separately for API access or on mobile and web.

The process runs in a temporary directory with a restricted environment,
empty settings sources, safe mode, disabled hooks and commands, empty tools,
strict MCP configuration and no session persistence. As with the official
CLI, administrator-managed policies can still apply. Do not use this route
on a device with untrusted managed configuration. Stroom never requests a
Claude setup token or copies CLI login files.
