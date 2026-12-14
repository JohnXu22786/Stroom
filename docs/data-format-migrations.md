# Data format migration rules

Data format versions belong to independent data modules. A module's version describes its persisted representation; do not increment it for code-only changes.

## Registering a format change

- Add a permanent, explicit migration step for each adjacent N→N+1 transition. Keep historical steps in the registry so an old installation advances one transition at a time; never replace the chain with a latest-version-only conversion.
- Raise only the version of the module whose on-disk representation changed. Startup runs every pending step in order and records the new version only after migration and the existing integrity checks succeed.
- Preflight the full registry before running migrations. Reject duplicate registrations, missing transitions, gaps, and steps beyond a module's current version before any migration action starts.
- Startup migration and backup restore must use the same module chains. Preserve existing deferred-commit behavior when a caller must validate restored data before recording versions.
- When several modules share a legacy physical structure, register their initial transition in each module but execute that shared conversion once for the selected outdated modules. Retain shared legacy data until every dependent module has advanced. Later transitions run independently per module.
- Preserve historical migration behavior and make steps safe to retry after interruption. Do not remove or rewrite prior steps when adding a newer transition.

Before release, cover normal contiguous chains and malformed registry plans, and run the migration and restore regressions affected by the change.
