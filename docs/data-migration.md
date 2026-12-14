# Data format migrations

Data format versions belong to independent data modules. A module's version describes its persisted representation, not the application release or code version. Increment only the module whose stored format changed.

## Migration chain

Keep migrations as a permanent, append-only chain of adjacent transitions. For a module at version 0 that needs a newer format, register `0 → 1`, then `1 → 2`, and so on. Do not replace those steps with a conversion directly from every old version to the latest version. Startup starts from each module's stored version and runs its pending transitions in order, one step at a time; unrelated modules are not migrated. Record the new module version only after the migration and required integrity checks succeed.

Keep every released transition in the registry. Never delete or rewrite an earlier step to repair a migration that has already shipped: users who completed that step still need an explicit forward repair. Add a new adjacent transition and raise that module's current version. For example, a correction to settings v2 is a new `settings v2 → v3` migration; settings v0 users run v0→v1→v2→v3, while settings v2 users run only v2→v3.

The current settings chain in `DataMigrationService` is a registration example:

```dart
// In DataParts.currentVersions:
static const Map<String, int> currentVersions = {
  settings: 2,
  // Other modules keep their own current versions.
};

// Entries from DataMigrationService._migrationSteps:
static final List<_MigrationStep> _migrationSteps = [
  _MigrationStep(DataParts.settings, 0, _migrateSettingsV0ToV1),
  _MigrationStep(DataParts.settings, 1, _deferSettingsV1Migration),
];
```

The production registry also includes other modules; the excerpt shows its settings v0→v1 and v1→v2 transitions. When adding settings v2→v3, preserve both existing entries, add `_MigrationStep(DataParts.settings, 2, migrateSettingsV2ToV3)`, and change the settings current version to 3.

Before executing any migration, validate the complete registry against every module's current version. Reject unknown modules, duplicate or out-of-order steps, missing transitions, gaps, invalid shared-step registrations, and steps at or beyond the current version before any migration action starts. A module with no format change keeps its version unchanged.

## Migration behavior and safety

- Make each step safe to retry after interruption. Prefer idempotent operations or a transaction with a clear commit boundary. Leave the old version recorded if a step fails; a later startup must be able to retry without duplicating or losing data.
- Preserve source data until the destination has been written and verified. Remove legacy data only when every module that depends on shared legacy data has advanced. If multiple modules share one physical conversion, register the transition for each affected module and run the shared conversion once for the selected outdated modules.
- Validate migrated data before committing version markers. Keep startup migration and backup restore on the same per-module chain, including selective restore: run only the selected modules that are behind, and preserve deferred version-commit behavior when restored data needs validation first.
- Validate restored or otherwise untrusted input before using it to write persisted state. Treat malformed values and unavailable validation as failures, preserve recoverable source data, and do not log credentials or other secret values. If a migration changes secure credentials or references, include those writes in the existing secure-storage transaction, rollback, or restore-snapshot handling.
- Follow the application's existing backup and recovery behavior. A failed migration must leave version markers low enough for a safe retry and must not start using a representation that was not successfully validated.

## Developer and reviewer checklist

For every persisted-format change, the author should:

1. Identify the affected data module and explain why its persisted representation changed. Do not bump a version for code-only changes.
2. Add one adjacent migration and retain the entire historical chain. If the change repairs data produced by an already released migration, add a new forward step for those already-migrated users.
3. Register the step, update only the affected module's current version, and ensure full-registry preflight still succeeds before side effects.
4. Cover the migration with focused tests, including the source version and resulting data, retry/interruption behavior, validation/error behavior, and any source retention or cleanup rules that apply.
5. Verify startup and backup restore use the same chain. Cover selective restore and module interactions when affected; explicitly mark a case N/A with a reason when it does not apply.
6. Run focused migration and restore regressions. Record commands and results in the PR, and update the PR's data-migration checklist.

Reviewers should verify that the change is append-only, advances one adjacent version at a time, bumps only the affected module, preserves and repairs already-migrated user data where needed, validates before committing version markers, safely retries after failure, and exercises the relevant startup and restore paths. Confirm that tests cover each applicable item; an N/A needs a specific reason. Do not approve a migration that replaces historical steps with a latest-version-only conversion.

## Test coverage

Tests for a registry or migration change should cover applicable cases from this list:

- A contiguous chain advances an old fixture through each adjacent step and leaves the expected current representation.
- A current fixture does not rerun old migrations, and a forward repair applies to users already at the previously released version.
- Duplicate, missing, gapped, out-of-order, unknown-module, and future-version registrations are rejected before any migration action runs.
- An interrupted or failed step can be retried without losing source data or applying a transition twice; validation failure does not commit the new version.
- Startup and backup restore follow the same steps. Selective restore advances only selected outdated modules and retains deferred commit until restored data passes validation.
- Shared legacy data is converted once and retained until all dependent modules have advanced.
- Secure credential changes, when relevant, are restored or rolled back consistently on failure, and secret values do not appear in migration logs.

Run only the focused migration, restore, and integrity tests affected by the change. Cases that do not apply may be marked N/A with a short reason in the PR checklist.
