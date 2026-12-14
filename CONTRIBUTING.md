# Contributing to Stroom

Stroom is a Flutter application. Before changing its interface, read the [UI guidelines](docs/ui-guidelines.md). Search `lib/` and `packages/streaming_markdown/` for the existing component and all call sites, reuse shared theme/widgets where appropriate, and update every affected screen. Keep the external math component outside the change scope.

Check the affected light/dark and responsive states, run the relevant project checks, and describe the impacted screens, reuse/search, validation, and representative state in your pull request. Add a genuine screenshot when it helps reviewers understand the change. See the [popup/dropdown inventory](docs/ui-popup-dropdown-inventory.md) for current menu call sites.

## Persisted data format changes

For persisted data changes, follow the [data migration rules](docs/data-migration.md). Add a permanent adjacent step to the affected module's migration chain; retain earlier steps and add a new forward repair when already-migrated users need correction. Validate before recording the new version. Test the old and current formats, retry and failure behavior, startup, and affected backup or selective-restore paths. In the pull request, explain the affected module and version, list focused checks and results, and complete the data-migration checklist, marking inapplicable cases N/A with a reason.
