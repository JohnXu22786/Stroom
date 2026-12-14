<!-- Write the PR description in English. Summarize the complete PR across all commits, not only the latest commit. Omit sections that do not apply. CI enforces the required sections and English-language prose. -->

## What this PR does

### Before this PR:

<!-- Describe the behavior or state before these changes. -->

### After this PR:

<!-- Describe the resulting behavior or state. Add `Fixes #123` here only when this PR closes an issue. -->

### Type of change

<!-- Enter the applicable type, such as Bug fix, Feature, Documentation, Refactor, Performance, Test, CI/build, or Chore. -->

[type]

### Breaking changes (if any)

<!-- Describe backwards-incompatible changes, or write `None`. -->

## UI consistency (when UI is affected)

- [ ] Screens/components affected:
- [ ] Searched shared widgets and all `lib/` / `packages/streaming_markdown/` call sites; updated affected callers.
- [ ] Checked relevant validation and light/dark or responsive/layout state:
- [ ] Added a representative screenshot/state when practical; preserved intentional feature accents and the external math ownership boundary.

## Data migration (when persisted data is affected)

- [ ] Affected module and persisted format change:
- [ ] Added an adjacent migration step and retained the historical chain; forward repair for already-migrated users when needed:
- [ ] Validated migration output before recording the new version; retry and failure behavior checked:
- [ ] Startup and affected backup/selective-restore paths checked:
- [ ] Focused migration/restore tests and results:
- [ ] Inapplicable checks marked N/A with a reason:
