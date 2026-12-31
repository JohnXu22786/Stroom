# Notification flow audit

## Scope and outcome

Reviewed the in-app notification overlay, inbox provider, system notification service, existing provider/service/widget tests, and the app's notification UI guidance. The core flow already has coverage for stable event identity and deduplication, system permission responses, persistence, read/mark-all-read behavior, typed navigation acceptance, cold-start tap retry, notification restart IDs, and interrupted open/close morphs when settings change or the inbox clears. No new permission or backend behavior is needed.

The overlay uses `MediaQuery` for safe areas, keyboard insets, reduced motion, and text scale. It uses directional alignment for row content and explicit LTR/RTL branches for the morph header. The notification settings preview remains isolated from persisted inbox state. No concrete RTL or localization defect was established by source review; Arabic visual rendering still needs a device or screenshot check.

A 20-event foreground burst is now covered by `tests/widgets/notification_flow_overlay_test.dart`: all events remain in the inbox, the count is visible, the latest event is reachable in the banner, and the frame has no widget exception. Existing tests continue to cover action callback execution and event read semantics.

## Error text findings

Gallery camera, import, and export failure feedback interpolated arbitrary exception `toString()` output into localized strings. The camera path can throw an internal `FormatException` for an empty image, which surfaced as a Dart implementation detail. Anki deck loading, review answer failure, and retry-load failure also showed raw exception strings. These transient paths now use localized operation guidance instead of plugin or implementation exception text. The persistent Anki deck and initial card-load error states keep their diagnostic text and remain scrollable, because their test and recovery flows depend on those details. An answer failure that locks the rating controls now uses a neutral localized failure message; it does not suggest retrying an unavailable control.

Other raw exception interpolation remains in several separate first-party flows, including TTS, ASR, text storage, file manager, Mermaid, media picking, and audio player pages. This pass did not expand to a localization rewrite across those flows. Their errors need case-by-case triage because some providers already normalize errors or expose meaningful user-facing details, and some diagnostics are intentionally developer-facing.

## Verification record

- Static call-site review: `lib/widgets/notification_flow_overlay.dart`, `lib/providers/notification_provider.dart`, and `lib/services/notification_service.dart`.
- Existing targeted coverage inspected: `tests/widgets/notification_flow_overlay_test.dart`, `tests/providers/notification_provider_test.dart`, and `tests/services/notification_service_test.dart`.
- Added burst regression coverage: `tests/widgets/notification_flow_overlay_test.dart`.
- Manual visual validation: not run in this environment. Existing light/dark captures are documented in `docs/qa/notification_flow/README.md`; Arabic, long localized text, and a real platform permission prompt were not visually exercised in this pass.
