# v0.7 persisted data upgrade evidence

This evidence covers legacy persisted data entering the current v0.7 loaders and migration path. Fixtures are representative synthetic records; they contain no user data.

| Data | Legacy fixture / store | Upgrade and persistence path | Evidence |
| --- | --- | --- | --- |
| Chat history | `tests/fixtures/legacy_upgrade/conversations_v0.json` | Run chat v0→v1 and v1→v2 migrations, load with `Conversation.fromMap`, save with `toMap`, and reload. | Message text and unified blocks remain available after reload. |
| Provider and model settings | `tests/fixtures/legacy_upgrade/chat_configs_v0.json` | Migrate legacy `chat_configs` through settings v0→v1 and v1→v2, load with `ProviderEntry.fromMap`, save, and reload. | Provider endpoint, provider name, model ID, and assigned stable IDs survive. |
| Workflows | `tests/fixtures/legacy_upgrade/flows_v0.json` | Run the task v0→v1 and v1→v2 startup migrations against a temporary persisted `flows.json`, then restore and persist through `TaskFlowNotifier`. | A legacy model index becomes an explicit reselection marker; unrelated block parameters and the user's study note remain intact after reload. A second migration pass leaves the saved file unchanged. |
| Study materials | `tests/fixtures/legacy_upgrade/anki_note_schema11.json` | Seed a schema 11 `collection.anki2` with the legacy Anki note row, load and update through `NoteDao`, close the database, reopen it, and reload the note. | Note fields, tags, and identity survive application load/save and a real on-disk reopen. |
| Interrupted chat upgrade | Malformed conversation JSON with chat version 0 | Attempt migration, replace the interrupted payload with a valid legacy fixture, and retry. | The failed attempt preserves the original bytes and leaves chat at v0; the later valid retry completes. |

Run the focused evidence suite with:

```sh
flutter test tests/services/legacy_data_upgrade_test.dart
```

The suite uses temporary preference and document stores. It does not launch the application or require a physical device. Anki uses schema 11 in the current application, so the legacy Anki evidence verifies row compatibility and persistence rather than a schema migration.
