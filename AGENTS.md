# Repository guidance for coding agents

Before changing first-party Flutter UI, read the [Stroom UI guidelines](docs/ui-guidelines.md) and search both `lib/` and `packages/streaming_markdown/` for existing shared widgets, theme roles, and every affected call site. Reuse the established component where it fits, update all affected callers, and preserve documented intentional exceptions. The externally maintained math component is out of scope.

For a shared component or theme change, verify repository-wide callers rather than fixing only the screen that exposed the issue. Check light and dark themes and the relevant responsive/layout state, including text scaling or keyboard/overlay behavior when affected. Follow repository test and contribution instructions, and summarize the screens, call-site search, validation, and UI state checked in the pull request.

## Data format migrations

When a persisted data format changes, follow [Data format migration rules](docs/data-migration.md). Keep permanent per-module migrations append-only and adjacent (N→N+1), preflight the complete chain before executing it, and leave the module version unchanged when its persisted format has not changed. Repair data from an already released migration with a new forward step. Validate before committing version markers and test startup, retry, and affected restore paths.
