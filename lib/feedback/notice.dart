/// Stable, typed destinations used by portable notification requests.
enum NoticeSource {
  backgroundTask,
  synthesis,
  catCatch,
  taskFlow,
  conversation,
  appUpdate,
}

class NoticeTarget {
  final NoticeSource source;
  final String id;
  final String? resultId;

  const NoticeTarget({required this.source, required this.id, this.resultId});
}

enum NoticeKind {
  taskCompleted,
  taskFailed,
  updateReady,
  updateFailed,
  updateVerificationFailed,
}

enum NoticeActionKind { openTarget, openResult, retry, share }

/// Declarative allowlisted action metadata. Buttons are presented leading-first.
class NoticeAction {
  final NoticeActionKind kind;

  const NoticeAction(this.kind);

  const NoticeAction.openTarget() : kind = NoticeActionKind.openTarget;
  const NoticeAction.openResult() : kind = NoticeActionKind.openResult;
  const NoticeAction.retry() : kind = NoticeActionKind.retry;
  const NoticeAction.share() : kind = NoticeActionKind.share;
}

/// Portable description of a durable event. Body is for in-app presentation;
/// callers should use a safe title and type label for persisted/system copy.
class NoticeRequest {
  final String id;
  final String title;
  final String typeLabel;
  final String? body;
  final NoticeTarget target;
  final NoticeKind kind;
  final bool success;
  final String? error;
  final NoticeTaskKind? taskKind;
  final List<NoticeAction>? actions;
  final String? motionId;
  final DateTime? occurredAt;
  final int? completedCount;
  final int? failedCount;
  final bool silent;
  final bool allowSystemNotification;
  final bool Function()? isEventCurrent;

  NoticeRequest({
    required this.id,
    required this.title,
    required this.typeLabel,
    this.body,
    required this.target,
    required this.kind,
    required this.success,
    this.error,
    this.taskKind,
    List<NoticeAction>? actions,
    this.motionId,
    this.occurredAt,
    this.completedCount,
    this.failedCount,
    this.silent = false,
    this.allowSystemNotification = true,
    this.isEventCurrent,
  }) : actions = actions == null ? null : List.unmodifiable(actions) {
    if (actions != null && actions.length > 2) {
      throw ArgumentError.value(
          actions.length, 'actions', 'At most two actions are supported');
    }
    final kindSuccess = switch (kind) {
      NoticeKind.taskCompleted || NoticeKind.updateReady => true,
      NoticeKind.taskFailed ||
      NoticeKind.updateFailed ||
      NoticeKind.updateVerificationFailed =>
        false,
    };
    if (success != kindSuccess) {
      throw ArgumentError.value(success, 'success', 'Must match notice kind');
    }
  }
}

/// Typed task category, independent from the notification service enum.
enum NoticeTaskKind {
  ocr,
  asr,
  audioSeparation,
  chat,
  synthesis,
  taskFlow,
  catCatch,
  conversation,
}
