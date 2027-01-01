# Portable feedback API

`package:stroom/feedback/stroom_feedback.dart` is the public entry point for brief status feedback and durable in-app notices. Import it once in a producer; it re-exports the feedback enums, typed targets, actions, and motion API used below.

```dart
import 'package:stroom/feedback/stroom_feedback.dart';
```

## Brief status

Use status for a short result near the current app surface: saved, copied, failed, or a short-lived progress state. It is transient UI and does not create an inbox record. Give exactly one of `message` or `content`.

```dart
final status = StroomFeedback.status(
  context,
  message: 'File saved',
  kind: FeedbackKind.success,
  action: StatusAction('Undo', undoSave),
);

// A longer operation can update the same item and end with a result.
status.update(
  message: 'Uploading',
  kind: FeedbackKind.progress,
  duration: const Duration(minutes: 2),
);
// Later:
status.success('Upload complete');
// Or:
status.error('Upload failed');
```

For work that crosses an `await`, capture a root-Navigator-bound scope while the context is available, then use the scope to create the status after the async boundary:

```dart
final feedback = StroomFeedback.capture(context);
final result = await saveFile();
feedback.status(
  message: result ? 'Saved' : 'Could not save',
  kind: result ? FeedbackKind.success : FeedbackKind.error,
);
```

A `StroomStatusHandle` can update or dismiss its item; calls become inert after the item leaves the overlay. Keep the message concise. Use progress only for an operation whose duration merits a visible ongoing state, and set a suitable duration. Status is not a durable task history or a replacement for long-running task progress UI.

### Optional custom motion

The built-in `FeedbackMotion.check` is the default. A host may register an optional renderer once under a stable key and select it through `FeedbackMotion.custom`. If that renderer is not registered (for example, after restoring an event on a host without the extension), the built-in check renderer is used.

```dart
import 'package:flutter/material.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

FeedbackMotion.register(
  'files.star',
  (context, progress, size, color, reducedMotion) => Icon(
    Icons.star,
    size: size,
    color: color,
  ),
);

StroomFeedback.status(
  context,
  message: 'Added to favorites',
  motion: FeedbackMotion.custom('files.star'),
);
```

Renderer keys are stable identifiers, not serialized widget configuration. Register during host/app setup, before feedback using that key is displayed. Keys cannot be replaced after registration. A missing key falls back safely. The example uses Flutter's star icon; a host can provide another lightweight icon or animation renderer.

## Durable notices

Use `notify` for a completed or failed event intended for the in-app notification inbox and, when allowed, the host's configured system-notification adapter. Inbox retention depends on the in-app notification preference: when it is disabled, the service does not store an inbox item, though an eligible event may still be delivered through the system-notification channel. Use typed event identity and a stable destination. Give each operation attempt a unique `id`; use `isEventCurrent` when late async results could arrive after a newer attempt.

```dart
await StroomFeedback.notify(
  id: 'flow-42:run-7',
  title: 'Task flow finished',
  typeLabel: 'Task flow',
  body: 'All steps completed',
  target: const NoticeTarget(
    source: NoticeSource.taskFlow,
    id: 'flow-42',
    resultId: 'run-7',
  ),
  kind: NoticeKind.taskCompleted,
  actions: const [NoticeAction.openResult()],
  motion: FeedbackMotion.check,
  isEventCurrent: () => currentRunId == 'run-7',
);
```

`NoticeKind` determines success or failure; the facade derives the corresponding success flag. Supported kinds are task completion/failure and update ready/failure/verification failure. `target.source` and `target.id` identify the owning feature and stable destination; `resultId` identifies a particular result when relevant. Keep persisted titles, type labels, and bodies safe for the configured delivery channels. Avoid putting secrets or sensitive content in notification text.

### Actions and placement

Actions are allowlisted metadata resolved by the existing notification host. The UI places them leading-first (left-to-right in the usual LTR layout); the trailing “read” affordance remains owned by the shared notification UI. The portable API does not accept arbitrary button widgets or layout coordinates.

- `openTarget` opens the stable target when that source has a registered resolver.
- `openResult` opens a result when the source supports it and `resultId` is present.
- `retry` and `share` are source-specific and only work where the existing host resolver supports that action.

Omit `actions` (`null`) to receive the host's default actions for the event. Pass an empty list to offer no leading actions. Supply at most two actions; `NoticeRequest` rejects more. The host validates a target and its supported actions when handling a tap, so do not treat a notice as proof that a target still exists.

### Delivery and lifecycle

Notices are persisted by the shared `NotificationService` and presented by the shared notification flow. The app shell owns initialization, inbox storage, presentation, tap resolution, settings, and platform adapters. Feature code should not draw its own banner, island, floating ball, or second notification queue. Configure the source-specific target resolver in the host; if a source is not registered or a target is missing, navigation is unavailable and the notice must not invent a destination.

The in-app notification preference controls inbox persistence and delivery. When that preference is off, no inbox record is retained; an eligible event can still go through the system channel. `allowSystemNotification` (default `true`) only allows the configured system adapter to deliver; it does not enable that channel or override its settings/permissions. Use `silent: true` for a background result that should be stored without announcing while the app is not visible. A persisted event can be restored on cold start by the notification host, which validates its target and routes supported actions. Keep event IDs stable for deduplication, and use a new attempt ID for a new operation attempt.

Use this API for terminal task results and durable events. Do not emit a durable notification for every progress tick: long work should use its existing progress surface, or the host's typed progress path when that feature is supported. That path delays progress until work is long-running and updates one event in place. Transient status remains appropriate for brief local feedback. These APIs describe portable event intent; host adapters determine platform UI, persistence, permissions, and which source-specific actions can be executed. They do not create new OS UI or change settings/backend behavior by themselves.
