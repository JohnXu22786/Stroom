# Claude and Gemini through a gateway

On Android, iOS, Web, macOS, Linux and Windows, use a trusted gateway
that already has your account connected. No CLI is needed on the device.
Stroom sends prompts to that server, which controls routing and billing.
Check the account mapping and disable paid fallback there before use.
A model listing alone cannot confirm subscription access or remaining quota.

1. Open Accounts and add an account. Under **Anthropic** choose **Claude
   subscription gateway** or under **Google** choose **Gemini subscription
   gateway**. Search also accepts OmniRoute and CLIProxyAPI.
2. Enter the server URL, for example `https://gateway.example/v1`, and
   the gateway API key. Never enter website cookies or upstream tokens.
   Localhost refers to this device. On Web, allow the Stroom origin,
   GET, POST, Authorization and Content-Type via CORS. Avoid redirects.
3. Save, test the connection and refresh models. Select a matching model
   in a model group for Chat or Task Flow. Use only gateway members in
   the group to avoid routing to a separately configured paid account.
   When editing the server origin, enter a new gateway key, refresh models and recreate the desired group membership.

## Inference contracts

The adapter follows the [pinned v0.6 references](roadmap/v0.6-connector-matrix-and-callsite-audit.md)
for [OmniRoute](https://github.com/diegosouzapw/OmniRoute/tree/d1ba82234c260e2cf6b0f3ac307a75240d5bbdc5)
and [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI/tree/ad8bdd3f20bef44f0684b8a6096a216b2c76040d).
This is an independent Dart implementation of their HTTP contracts.
Stroom reads `GET /v1/models` and sends the original ID to
`POST /v1/chat/completions`, including SSE streams.

- OmniRoute Claude prefixes are `claude/`, `cc/`, `claude-web/` and `cw/`.
- Gemini uses Gemini models under `antigravity/` or `agy/`, plus
  `gemini-web/` and `gweb/`. Other Web Cookie providers remain under
  **OmniRoute Web Cookie**. Manage those sessions only on the gateway.
- CLIProxyAPI can expose bare `claude-*` and `gemini-*` IDs. These names
  do not identify the billing route. Restrict the server catalog and
  credentials to the intended upstream.
