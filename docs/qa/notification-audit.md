# Notification flow audit

## Scope and outcome

Reviewed the in-app notification overlay, inbox provider, system notification service, existing provider/service/widget tests, and the app's notification UI guidance. The core flow already has coverage for stable event identity and deduplication, system permission responses, persistence, read/mark-all-read behavior, typed navigation acceptance, cold-start tap retry, notification restart IDs, and interrupted open/close morphs when settings change or the inbox clears. No new permission or backend behavior is needed.

The overlay uses `MediaQuery` for safe areas, keyboard insets, reduced motion, and text scale. It uses directional alignment for row content and explicit LTR/RTL branches for the morph header. The notification settings preview remains isolated from persisted inbox state. No concrete RTL or localization defect was established by source review; Arabic visual rendering still needs a device or screenshot check.

A 20-event foreground burst is now covered by `tests/widgets/notification_flow_overlay_test.dart`: all events remain in the inbox, the count is visible, the latest event is reachable in the banner, and the frame has no widget exception. Existing tests continue to cover action callback execution and event read semantics.

## Accepted presentation and lifecycle targets

These are the accepted behavior targets for the current notification work. The
targets below are separate from the test evidence recorded afterward.

- Grouping changes presentation only. Distinct successful events remain
  individually readable, and failures can interrupt routine success feedback.
- Formal local history is bounded to 100 records. Reading an event removes only
  that event; the read-all action removes the inbox snapshot.
- The notification island has a 3-second foreground dwell. Hidden app time does
  not consume its remaining dwell. The persistent ball becomes idle after
  5 seconds and softens its shell background and shadow over 220 ms.
- Typed long-task progress appears only after 2 seconds, only after the source
  UI is no longer active, and at no more than 5 updates per second. A progress
  update belongs to the existing event rather than becoming duplicate history.
- Reduced motion skips notification motion while preserving the same readable
  state and actions.

## Regression evidence and reproduction

`tests/widgets/notification_lifecycle_stress_test.dart` adds two focused
regressions. The 100-event test adds a burst before a frame, opens the formal
banner, checks that all records and the newest result remain available, then
removes the navigator tree and advances time to expose post-disposal callbacks.
The lifecycle test repeats 12 five-second paused intervals, checks that the
island remains visible each time, and then lets foreground time elapse and checks that the island drains.

Reproduce both checks with:

```sh
flutter test --no-pub tests/widgets/notification_lifecycle_stress_test.dart
```

These widget tests exercise deterministic lifecycle and event-count behavior;
they do not establish real-device performance or screenshot fidelity. The
existing light/dark capture suite remains documented in
`docs/qa/notification_flow/README.md`. Narrow layouts, large text, RTL, modal
routes, reduced motion, and feedback action hit testing are covered by the
existing focused widget tests rather than claimed by this stress file.

## Error text findings

Gallery camera, import, and export failure feedback interpolated arbitrary exception `toString()` output into localized strings. The camera path can throw an internal `FormatException` for an empty image, which surfaced as a Dart implementation detail. Anki deck loading, review answer failure, and retry-load failure also showed raw exception strings. These transient paths now use localized operation guidance instead of plugin or implementation exception text. The persistent Anki deck and initial card-load error states keep their diagnostic text and remain scrollable, because their test and recovery flows depend on those details. An answer failure that locks the rating controls now uses a neutral localized failure message; it does not suggest retrying an unavailable control.

Other raw exception interpolation remains in several separate first-party flows, including TTS, ASR, text storage, file manager, Mermaid, media picking, and audio player pages. This pass did not expand to a localization rewrite across those flows. Their errors need case-by-case triage because some providers already normalize errors or expose meaningful user-facing details, and some diagnostics are intentionally developer-facing.

## Verification record

- Static call-site review: `lib/widgets/notification_flow_overlay.dart`, `lib/providers/notification_provider.dart`, and `lib/services/notification_service.dart`.
- Existing targeted coverage inspected: `tests/widgets/notification_flow_overlay_test.dart`, `tests/providers/notification_provider_test.dart`, and `tests/services/notification_service_test.dart`.
- Added burst regression coverage: `tests/widgets/notification_flow_overlay_test.dart`.
- Manual visual validation: not run in this environment. Existing light/dark captures are documented in `docs/qa/notification_flow/README.md`; Arabic, long localized text, and a real platform permission prompt were not visually exercised in this pass.

## Follow-up interaction and lifecycle audit

This follow-up checked the current notification behavior against the interaction
and lifecycle risks called out for the audit. No new severity-rated defect was
reproduced in the covered paths.

| Risk | Evidence inspected or exercised | Result |
| --- | --- | --- |
| Actionable transient feedback competing with formal notices | `tests/widgets/notification_flow_overlay_test.dart` cases for feedback replacement, expanded-banner deferral, deferred actions, feedback during flight, and clearing the inbox | Formal notification state keeps precedence; deferred feedback resumes with remaining dwell and retains its callback. |
| Stale or removed targets | `tests/providers/notification_provider_test.dart` source-scoped target pruning and archive pruning; `tests/widgets/notification_flow_overlay_test.dart` typed-target, failed-navigation, and stale-share cases | Removed targets are pruned or rejected at dispatch. Failed navigation leaves the event unread. |
| Moved-result path refresh | The current share action re-reads the task’s result-path metadata at dispatch and rejects a null path; it does not verify that the file exists. The selected regression removes the task but does not change its path | A moved or replaced file path was not exercised directly. |
| Duplicate events and action attempts | Provider identity/deduplication tests and service retry/deduplication tests; overlay action guard around asynchronous dispatch | Duplicate event IDs are collapsed by source identity. Concurrent typed actions are guarded while one navigation is pending; the new double-tap regression confirms only one resolver call. |
| Interrupted or reversed animation | Overlay tests for entry tap, drag during entry, reduced motion, inbox clear, settings disable, and opening/closing interruption | The covered transitions settle or cancel without a stale completion reopening the surface. |
| App lifecycle and replay | `notification_lifecycle_stress_test.dart` repeated paused/resumed intervals; overlay dwell pause test; service tests for foreground persistence and deferred app-update announcements | Foreground dwell is paused while hidden. Resume surfaces pending app-update results once and does not directly open the banner. |
| Read, clear, open, and async persistence races | Provider tests for queued arrivals during read-all, journal recovery, failed writes, and clear; widget tests for clearing during a morph and failed target dispatch | Inbox mutations serialize and failed actions do not mark records read. Clearing cancels the active morph. |

### Severity and caveats

- **Critical:** none reproduced.
- **High:** none reproduced.
- **Medium:** none reproduced.
- **Low:** none reproduced.

This is deterministic Flutter test and source evidence. The focused test commands
include only the named cases; they do not execute all service-side target or
background batch tests mentioned above. The suite does not verify a changed file
path during a pending action, OS notification cancellation after mark-all-read,
notification shade behavior, process death at every persistence write boundary,
real device frame timing, or platform-specific navigator/permission behavior.

The overlay regression `a second typed action tap is ignored while navigation waits` was added to `tests/widgets/notification_flow_overlay_test.dart`; it holds the navigation resolver open and verifies a second action callback is ignored.

Commands run successfully:

```sh
flutter test --no-pub tests/widgets/notification_lifecycle_stress_test.dart tests/providers/notification_provider_test.dart tests/widgets/island_feedback_test.dart
flutter test --no-pub tests/widgets/notification_flow_overlay_test.dart --name 'typed inbox actions|clearing the formal inbox|disabling notifications|island dwell pauses|failed typed task navigation|accepted task navigation'
flutter test --no-pub tests/widgets/notification_flow_overlay_test.dart --name 'a second typed action tap is ignored while navigation waits'
flutter test --no-pub tests/widgets/notification_flow_overlay_test.dart tests/providers/notification_provider_test.dart tests/services/notification_service_test.dart --name 'deferred errors and actions survive routine expiry|reopening after collapse starts at the island bounds|share action rechecks the current task result at dispatch|queued arrival after mark-all-read remains unread|reading an in-app event cancels its linked system notification|clearing the formal inbox releases deferred feedback'
```

The first command passed all three targeted files. The second passed the six
selected overlay cases. The added double-tap regression passed individually, and the final filter
passed six cases covering actionable undo deferral, reopening, stale share
results, queued arrivals during read-all, and OS notification cancellation after
reading; both exact commands are listed above. No broad suite or device run was used as evidence.
