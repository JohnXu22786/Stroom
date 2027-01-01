import 'package:flutter/material.dart';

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

enum NoticeActionKind { openTarget, openResult, retry, share, custom }

/// Declarative allowlisted action metadata. Buttons are presented leading-first.
class NoticeAction {
  final NoticeActionKind kind;
  final String? customId;

  const NoticeAction(this.kind) : customId = null;

  const NoticeAction.custom(String id)
      : kind = NoticeActionKind.custom,
        customId = id;

  const NoticeAction.openTarget()
      : kind = NoticeActionKind.openTarget,
        customId = null;
  const NoticeAction.openResult()
      : kind = NoticeActionKind.openResult,
        customId = null;
  const NoticeAction.retry()
      : kind = NoticeActionKind.retry,
        customId = null;
  const NoticeAction.share()
      : kind = NoticeActionKind.share,
        customId = null;
}

/// A host action which can be safely restored by its stable ID. Call
/// [NoticeActionRegistry.register] during app setup, before notices are shown.
class NoticeActionRegistration {
  final String id;
  final Set<NoticeSource> sources;
  final String Function(BuildContext context) labelBuilder;
  final bool Function(NoticeTarget target) canHandle;
  final Future<bool> Function(NoticeTarget target) handler;

  const NoticeActionRegistration({
    required this.id,
    required this.sources,
    required this.labelBuilder,
    required this.canHandle,
    required this.handler,
  });
}

/// Process-local registry for app supplied notification actions.
class NoticeActionRegistry {
  NoticeActionRegistry._();

  static final Map<String, NoticeActionRegistration> _registrations = {};
  static final Set<String> _running = {};
  static final _idPattern = RegExp(r'^[a-z][a-z0-9_-]*:[a-z][a-z0-9_.-]*$');

  static bool isValidId(String id) =>
      _idPattern.hasMatch(id) && !id.startsWith('builtin:');

  static void register(NoticeActionRegistration registration) {
    if (!isValidId(registration.id) || registration.sources.isEmpty) {
      throw ArgumentError.value(registration.id, 'id', 'Invalid action ID');
    }
    if (_registrations.containsKey(registration.id)) {
      throw ArgumentError.value(registration.id, 'id', 'Already registered');
    }
    _registrations[registration.id] = NoticeActionRegistration(
      id: registration.id,
      sources: Set.unmodifiable(registration.sources),
      labelBuilder: registration.labelBuilder,
      canHandle: registration.canHandle,
      handler: registration.handler,
    );
  }

  static NoticeActionRegistration? lookup(String id) => _registrations[id];

  static bool isEligible(String id, NoticeTarget target) {
    final registration = _registrations[id];
    if (target.id.trim().isEmpty ||
        registration == null ||
        !registration.sources.contains(target.source)) {
      return false;
    }
    try {
      return registration.canHandle(target);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> invoke(
    String id,
    NoticeTarget target,
    String eventId,
  ) async {
    final registration = _registrations[id];
    if (registration == null ||
        !isEligible(id, target) ||
        !_running.add(eventId)) {
      return false;
    }
    try {
      return await registration.handler(target);
    } catch (_) {
      return false;
    } finally {
      _running.remove(eventId);
    }
  }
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
    for (final action in actions ?? const <NoticeAction>[]) {
      if (action.kind == NoticeActionKind.custom &&
          !NoticeActionRegistry.isValidId(action.customId ?? '')) {
        throw ArgumentError.value(
            action.customId, 'actions', 'Invalid action ID');
      }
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
