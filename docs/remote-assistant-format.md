# Stroom remote assistant format

Stroom assistant files have one versioned schema with three encodings:

- `stroom-json-v1`: JSON object.
- `stroom-yaml-v1`: YAML object.
- `stroom-markdown-yaml-v1`: YAML front matter followed by the prompt body.

The field names and types are identical across encodings. Stroom does not map
aliases from other agent formats. Unknown core fields are rejected. Optional
namespaced extension data belongs under `extensions`; Stroom preserves it but
does not activate unsupported extensions.

## Assistant fields

Required: `schemaVersion` (currently `1`), `id`, `name`, `version`, and
`prompt`. Optional fields are `description`, `emoji`, `settings`,
`defaultModelName`, `defaultModelId`, `defaultProviderName`,
`defaultToolNames`, `extensions`, and the optional plain-text publisher fields
`author`, `homepage`, `license`, `language`, and `changelog`.
`skills` is an optional array of portable, assistant-scoped instruction
records. Each record requires `id`, `name`, and non-empty `body`; `description`
is optional. IDs and names must be unique within one assistant.
Skills contain text only: tool definitions, scripts, permissions, and remote
execution settings are not accepted. Imported skills stay inside that
assistant and do not enter the shared skill library.

For backward compatibility, Stroom parses and validates the legacy
`settings`, model, and default-tool fields, but does not apply them when a
remote assistant is installed or updated. Device-local inference settings,
model selection, and tool defaults remain under the user's control. Publisher
metadata fields are stored with the remote assistant and follow its update and
rollback history.

The `settings` keys match the assistant editor UI and persisted model:

| Key | Type / accepted value |
| --- | --- |
| `temperature` | Number from 0 to 2 |
| `enableTemperature` | Boolean |
| `topP` | Number from 0 to 1 |
| `enableTopP` | Boolean |
| `maxTokens` | Integer from 256 to 32768 |
| `enableMaxTokens` | Boolean |
| `maxToolCalls` | Positive integer; runtime execution is capped at 100 rounds |
| `enableMaxToolCalls` | Boolean; false means unlimited |
| `maxToolOutputChars` | Integer from 100 to 100000 characters |
| `enableMaxToolOutputChars` | Boolean |
| `streamOutput` | Boolean |
| `enableWebSearch` | Boolean |
| `frequencyPenalty` | Number from -2 to 2 |
| `enableFrequencyPenalty` | Boolean |
| `presencePenalty` | Number from -2 to 2 |
| `enablePresencePenalty` | Boolean |
| `seed` | Integer |
| `enableSeed` | Boolean |
| `customParameters` | List of `{ "name", "type", "value" }`; types are `string`, `number`, `boolean`, or `json` |

`defaultModelName`, `defaultModelId`, `defaultProviderName`, and
`defaultToolNames` remain accepted for older files but are ignored by local
assistant install and update operations.

## JSON example

```json
{
  "schemaVersion": 1,
  "id": "stroom.homework-tutor",
  "name": "作业辅导老师",
  "description": "引导学生理解题目并逐步解答",
  "emoji": "📚",
  "version": "1.2.0",
  "settings": {
    "temperature": 0.4,
    "enableTemperature": true,
    "maxTokens": 4096,
    "enableMaxTokens": true,
    "customParameters": []
  },
  "defaultToolNames": [],
  "author": "Stroom",
  "skills": [
    {
      "id": "explain-steps",
      "name": "Explain each step",
      "description": "Use when teaching a multi-step solution.",
      "body": "Explain the reasoning behind each step in plain language."
    }
  ],
  "extensions": {},
  "prompt": "你是一位耐心的作业辅导老师。先帮助学生理解题目，再循序渐进地引导解题。"
}
```

## YAML example

```yaml
schemaVersion: 1
id: stroom.homework-tutor
name: 作业辅导老师
description: 引导学生理解题目并逐步解答
emoji: 📚
version: 1.2.0
settings:
  temperature: 0.4
  enableTemperature: true
  maxTokens: 4096
  enableMaxTokens: true
  customParameters: []
defaultToolNames: []
extensions: {}
prompt: >-
  你是一位耐心的作业辅导老师。先帮助学生理解题目，再循序渐进地引导解题。
```

## Markdown example

```markdown
---
schemaVersion: 1
id: stroom.homework-tutor
name: 作业辅导老师
description: 引导学生理解题目并逐步解答
emoji: 📚
version: 1.2.0
settings:
  temperature: 0.4
  enableTemperature: true
  maxTokens: 4096
  enableMaxTokens: true
  customParameters: []
defaultToolNames: []
extensions: {}
---
你是一位耐心的作业辅导老师。先帮助学生理解题目，再循序渐进地引导解题。
```

For Markdown, the body after the closing `---` is the schema's `prompt` value.

## Catalog manifest

A catalog is a JSON or YAML object. Its required fields are `schemaVersion`,
`catalogId`, and `assistants`. Optional catalog fields are `updatedAt` (omitted
when no update time is supplied) and `extensions` (defaults to an empty object).
Each assistant entry requires `id`, `name`, `version`, `file`, and `format`.
Optional entry fields are `description` (defaults to an empty string),
`emoji` (defaults to `🤖`), `requiresCapabilities` (defaults to an empty list),
and `extensions` (defaults to an empty object). Currently recognized required
capabilities are `stroom.assistant.v1`, `stroom.settings.v1`, and
`stroom.defaultTools.v1`; unknown required capabilities are rejected. Extension
data is preserved but is not executed. The listing metadata (`id`, `name`,
`description`, `emoji`, and `version`) must match the downloaded assistant
file. `file` is a relative path on the catalog's HTTPS origin. Legacy catalogs
may include a `sha256` field; Stroom ignores it.

The app's catalog URL is supplied through the compile-time
`STROOM_ASSISTANT_CATALOG_URL` value; user-added catalog URLs are entered in the
assistant market. Update policy and safety-review preference are stored locally
and are not controlled by a remote assistant definition.
