# Cookie credentials for custom inference APIs

On native platforms, check the gateway provider's `supportedAuthTypes` for
`cookie` and offer it only for a manually configured `openai-compatibility`
account. Hide it on Web and whenever a named preset is selected. The user
supplies a Cookie header value directly in a masked field. Never open a
website, read a cookie jar, or capture browser state for this mode.

Pass the value as `saveAccount(secret: ...)` only. Accept up to 8192 ASCII
characters with distinct names and nonempty unquoted values, for example
`sid=abc; tenant=123`. Omit the header name and Set-Cookie attributes.
Send null for an unchanged secret. Changing the HTTPS origin (including
port) requires a new credential. The stored reference is opaque. Keep the
value out of account metadata, model config, diagnostics and exports.

Set `endpointConfig.baseUrl` to the explicit HTTPS API root including its
version. An optional `modelsUrl` must use that same origin. Neither URL can
contain credentials, a query or a fragment. No custom headers or preset
metadata are supported. Set `apiProtocol` or a model's `apiProtocolOverride`
to `openai.chat_completions`, `openai.responses` or `anthropic.messages` as
supported by the endpoint. Chat Completions is the default. Discovery and
inference reject redirects. There is no API key fallback or session renewal.
