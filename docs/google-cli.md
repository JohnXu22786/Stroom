# Gemini accounts in Stroom desktop

Choose a route under **Accounts → Google**. Existing Gemini API and project
OAuth routes keep their own credentials and billing. These local routes use
the official CLI's current Google login in a dedicated profile. Each route
shares one login across Stroom entries. Use only trusted installations and
devices. Start from a clean profile with no keys, extensions, MCP, hooks,
custom settings or project files. Managed device policies still apply.

## Personal Google accounts and Google AI Pro / Ultra

Install the [official Antigravity CLI](https://antigravity.google/docs/install/)
at `~/.local/bin/agy`. In **Gemini · Antigravity CLI**, select **Sign in with browser**.
Stroom starts the official CLI in a dedicated profile and checks its status
after the browser flow. To use another browser, open a terminal outside a project and run

```sh
mkdir -p "$HOME/.stroom-agy"
HOME="$HOME/.stroom-agy" "$HOME/.local/bin/agy" login --no-browser
```

Open the CLI link in your preferred browser and complete sign-in in the
terminal. Use the same profile with `login --status` or `logout`. Choose
**Gemini · Antigravity CLI**. The local test checks login status.

## Code Assist Standard / Enterprise

Install Node 24 at `~/.local/bin/node` (a symlink to the trusted executable
also works). With Node and npm available, run

```sh
npm install --prefix "$HOME/.stroom-gemini" @google/gemini-cli@0.74.0
HOME="$HOME/.stroom-gemini" NO_BROWSER=true "$HOME/.local/bin/node" "$HOME/.stroom-gemini/node_modules/@google/gemini-cli/bundle/gemini.js"
```

After installation, **Copy login command** in the account editor copies the
launch command for a fresh PowerShell window on Windows or a POSIX shell
on Linux and macOS. Stroom never runs the copied command.

Choose **Login with Google** in the CLI. Follow the CLI browser instructions.
Use the same command with `/auth` in the interactive session to reconnect or
sign out. Set `GOOGLE_CLOUD_PROJECT` for both the CLI and Stroom if required
by your organization. Choose **Gemini CLI · Code Assist**. The local test
checks Google sign-in configuration and model listing. Only a real prompt
confirms access. See [Google’s account guidance](https://github.com/google-gemini/gemini-cli#readme).

On Windows use the same paths relative to the original user profile, with
`agy.exe` or `node.exe`. In a fresh PowerShell window, install first, save
`$root = $env:USERPROFILE`, then set `$env:USERPROFILE` and `$env:HOME` to
`"$root\.stroom-agy"` or `"$root\.stroom-gemini"` for sign-in. Use the
absolute CLI paths under `$root`. Close this window before starting Stroom.

## Verification and limits

Save, reopen and test the account. Add a listed model to a group and send a
short prompt from Chat or a Task Flow. Availability and quota depend on Google.
Remove the entry to stop routing through it. Sign out separately in the CLI.
Stroom's browser setting does not control these terminal sign-ins.

Stroom sends JSON text history on stdin to one process per request. Stream
clients receive one completed reply. No attachments, tool calls, action
approval, sampling overrides, API key fallback or session resume. The CLIs
may retain local history and logs. Antigravity uses a dedicated text agent,
sandbox and deny rules. Code Assist uses a deny-all admin policy and disabled
extensions. These controls are CLI policies, not OS isolation of the CLI itself.

Checked Antigravity 1.5.31 agent discovery, login status and headless flags
and Gemini CLI 0.74.0 model listing and headless flags in unsigned profiles.
Fixture processes exercise Chat and Task Flow. Live account inference,
Windows and macOS remain unverified.
