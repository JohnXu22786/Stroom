# Portable feedback API

`package:stroom/feedback/stroom_feedback.dart` is the public entry point for brief status feedback and durable in-app notices. Import it once in a producer; it re-exports the feedback enums, typed targets, actions, and motion API used below.

```dart
import 'package:stroom/feedback/stroom_feedback.dart';
```

## Brief status

Use status for brief local feedback such as saved, copied, or failed. It is transient UI, not an inbox record. Provide exactly one of `message` or `content`.

```dart
final undoStatus = StroomFeedback.status(
  context,
  message: 'File saved',
  kind: FeedbackKind.success,
  action: StatusAction('Undo', undoSave),
);
```

For a separate asynchronous save operation, capture the root-Navigator-bound scope before awaiting and update that operation's own handle:

```dart
final feedback = StroomFeedback.capture(context);
final status = feedback.status(
  message: 'Saving file',
  kind: FeedbackKind.progress,
  duration: const Duration(minutes: 2),
);

try {
  await saveFile();
  status.success('File saved');
} catch (_) {
  status.error('File could not be saved');
}
```

A `StroomStatusHandle` can update or dismiss its item; calls become inert after the item leaves the overlay. Keep messages concise. Use progress only for an operation whose duration merits a visible ongoing state, and set a suitable duration. Status is not durable task history or a replacement for long-running task progress UI.

### Optional custom motion

The built-in `FeedbackMotion.check` is the default for success and error status. A host may register an optional renderer once under a stable key and select it through `FeedbackMotion.custom`. If a status renderer is missing, the status kind keeps its normal indicator: check or error mark for success/error, info or warning icon for those kinds, and a spinner for progress.

```dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

FeedbackMotion.register('files.star', (
  context,
  progress,
  size,
  color,
  reducedMotion,
) {
  final amount = reducedMotion ? 1.0 : progress;
  return Transform.rotate(
    angle: reducedMotion ? 0 : amount * math.pi * 2,
    child: Transform.scale(
      scale: reducedMotion ? 1 : .7 + .3 * amount,
      child: Icon(Icons.star, size: size, color: color),
    ),
  );
});

StroomFeedback.status(
  context,
  message: 'Added to favorites',
  motion: FeedbackMotion.custom('files.star'),
);
```

Renderer keys are stable identifiers, not serialized widget configuration. Register during host/app setup, before feedback using that key is displayed. Keys cannot be replaced after registration. The example rotates and scales with the status animation progress, and becomes still when reduced motion is enabled. A durable notice can carry the same optional motion ID. The shared notification flow uses the existing entrance progress to render registered custom motion on the island, floating ball reception, and inbox row. Unknown or unregistered IDs fall back to the standard success or failure mark, and an invalid optional stored ID does not discard the notice. The shared transition carries the current representative notice through island flight without swapping to a generic glyph. A displayed row continues to use its existing entrance progress across rebuilds.

## Durable notices

Use `notify` for a completed or failed event intended for the in-app notification inbox and, when allowed, the host's configured system-notification adapter. Inbox retention depends on the in-app notification preference: when it is disabled, the service does not store an inbox item, though an eligible event may still be delivered through the system-notification channel. Use typed event identity and a stable destination. Give each operation attempt a unique `id`; use `isEventCurrent` when late async results could arrive after a newer attempt.

```dart
await StroomFeedback.notify(
  id: 'synthesis-42',
  title: 'Audio synthesis finished',
  typeLabel: 'Synthesis',
  target: const NoticeTarget(
    source: NoticeSource.synthesis,
    id: 'synthesis-task-42',
  ),
  kind: NoticeKind.taskCompleted,
  actions: const [
    NoticeAction.openResult(),
    NoticeAction.openTarget(),
  ],
  motion: FeedbackMotion.check,
  isEventCurrent: () => currentRunId == 'run-7',
);
```

`NoticeKind` determines success or failure; the facade derives the corresponding success flag. Supported kinds are task completion/failure and update ready/failure/verification failure. `target.source` and `target.id` identify the owning feature and stable destination; `resultId` identifies a particular result when relevant. `body` is transient in-memory display text: it is not persisted in the inbox or included in system notifications, and it is absent after a cold-start restore. Do not rely on it as durable history. Keep titles and type labels safe for storage and delivery, and avoid secrets or sensitive content in any notification text.

### Actions and placement

Actions are allowlisted metadata for the shared notification flow, ordered leading-first (left-to-right in the usual LTR layout). The leading actions appear at the lower left of each inbox row; the trailing “read” control remains reserved at the lower right. They use localized Material text buttons and wrap or stack when width or text scale requires it. No widget, coordinate, callback, or file path is persisted.

- `openTarget` opens the stable target when the source and current task state have a registered resolver.
- `openResult` opens a completed local result only after the host resolves it from current task state. The action never trusts a path stored in the notice. For synthesis and local task results, `target.id` can identify the task without `resultId`; use `resultId` when a source needs a distinct result key.
- `retry` is shown only for a current source state with a retry handler.
- `share` is optional. A host can pass `onShareNotification` to `NotificationFlowOverlay`; that adapter receives the typed payload, must resolve current safe result data itself, and returns whether sharing succeeded. The control is hidden unless the host supplies the adapter and a completed result is available. The built-in app does not currently configure a share adapter.

Hosts can add a source-specific action by registering it once during app setup. IDs use a stable namespace (`owner:action-name`), and labels are built with the active locale when the row is rendered. Eligibility is checked both for display and again before the handler runs. Return `true` only after the operation succeeds; false or a thrown error keeps the event unread.

Here the host supplies a live `synthesisResults` map keyed by task ID and an `openSynthesisResult` function returning `Future<bool>`. Register once, then emit the notice for the corresponding task attempt.

```dart
NoticeActionRegistry.register(NoticeActionRegistration(
  id: 'synthesis:open-result',
  sources: const {NoticeSource.synthesis},
  labelBuilder: (context) =>
      AppLocalizations.of(context)!.notificationInboxOpenResult,
  canHandle: (target) =>
      target.id.isNotEmpty && synthesisResults.containsKey(target.id),
  handler: (target) async {
    final result = synthesisResults[target.id];
    if (result == null) return false;
    return await openSynthesisResult(result);
  },
));

await StroomFeedback.notify(
  id: 'synthesis-42',
  title: 'Audio synthesis finished',
  target: const NoticeTarget(source: NoticeSource.synthesis, id: 'run-42'),
  kind: NoticeKind.taskCompleted,
  actions: const [NoticeAction.custom('synthesis:open-result')],
);
```

Registration rejects malformed IDs, reserved built-in IDs, empty source sets, and duplicate IDs. Persisted notices contain only the custom action ID, never the callback or target-derived data. After a cold restore, an unknown or currently ineligible ID is hidden until a matching registration and target are available. A per-event guard prevents concurrent double invocation.

Omit `actions` (`null`) to retain the legacy source-derived primary action. Pass an empty list to show no leading action. An explicit list is de-duplicated and limited to two eligible actions; unavailable actions are hidden. Restored metadata is de-duplicated, then filtered and capped at two eligible buttons by the shared UI. `NoticeRequest` rejects more than two actions. The shared UI owns the trailing read control and validates current target, result, and retry eligibility both when it renders and when a tap is dispatched. A failed or stale action leaves the event unread. Successful result, retry, and share actions mark only that event read. Target navigation follows the typed resolver: task routes retain their established read behavior while the destination is queued, and immediately accepted non-task destinations mark only their event read.

### Delivery and lifecycle

Eligible notices are persisted by the shared `NotificationService` and presented by the shared notification flow when in-app notifications are enabled. The app shell owns initialization, inbox storage, presentation, tap resolution, settings, and platform adapters. Feature code should not draw its own banner, island, floating ball, or second notification queue. Configure the source-specific target resolver in the host; if a source is not registered or a target is missing, navigation is unavailable and the notice must not invent a destination.

The in-app notification preference controls inbox persistence and delivery. When that preference is off, no inbox record is retained; an eligible event can still go through the system channel. `allowSystemNotification` (default `true`) only allows the configured system adapter to deliver; it does not enable that channel or override its settings/permissions. Use `silent: true` for a background result that should be stored without announcing while the app is not visible and in-app notifications are enabled. A persisted event can be restored on cold start by the notification host, which validates its target and routes supported actions. Keep event IDs stable for deduplication, and use a new attempt ID for a new operation attempt.

Use this API for terminal task results and durable events. Do not emit a durable notification for every progress tick: long work should use its existing progress surface, or the host's typed progress path when that feature is supported. That path delays progress until work is long-running and updates one event in place. Transient status remains appropriate for brief local feedback. These APIs describe portable event intent; host adapters determine platform UI, persistence, permissions, and which source-specific actions can be executed. They do not create new OS UI or change settings/backend behavior by themselves.
