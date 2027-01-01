import 'package:flutter/material.dart';
import 'package:stroom/feedback/motion.dart';
import 'package:stroom/feedback/notice.dart';
import 'package:stroom/feedback/status.dart';
import 'package:stroom/services/notification_service.dart' show StroomNotice;
import 'package:stroom/widgets/island_feedback.dart';

export 'motion.dart';
export 'notice.dart';
export 'status.dart';
export '../widgets/island_feedback.dart'
    show IslandFeedbackHandle, IslandFeedbackKind;

/// Single public entry point for portable transient status and durable notices.
class StroomFeedback {
  StroomFeedback._();

  static StroomStatusScope capture(BuildContext context) =>
      StroomStatus.capture(context);

  static StroomStatusHandle status(
    BuildContext context, {
    String? message,
    Widget? content,
    FeedbackKind kind = FeedbackKind.success,
    StatusAction? action,
    FeedbackMotion motion = FeedbackMotion.check,
    String? mergeKey,
    int? batchCount,
    String Function(int count)? batchMessageBuilder,
    Duration? duration,
  }) =>
      StroomStatus.status(
        context,
        message: message,
        content: content,
        kind: kind,
        action: action,
        motion: motion,
        mergeKey: mergeKey,
        batchCount: batchCount,
        batchMessageBuilder: batchMessageBuilder,
        duration: duration,
      );

  /// Compatibility adapter for mechanical migrations. New code should use
  /// [status] with [StatusAction].
  static IslandFeedbackHandle show(
    BuildContext context, {
    required Widget content,
    FeedbackKind kind = FeedbackKind.success,
    String? mergeKey,
    int? batchCount,
    String Function(int count)? batchMessageBuilder,
    String? actionLabel,
    VoidCallback? onAction,
    FeedbackMotion motion = FeedbackMotion.check,
    Duration? duration,
  }) =>
      IslandFeedback.show(
        context,
        content: content,
        kind: kind,
        mergeKey: mergeKey,
        batchCount: batchCount,
        batchMessageBuilder: batchMessageBuilder,
        actionLabel: actionLabel,
        onAction: onAction,
        motion: motion,
        duration: duration,
      );

  /// Compatibility adapter for plain text producer migrations.
  static IslandFeedbackHandle showText(
    BuildContext context,
    String message, {
    FeedbackKind kind = FeedbackKind.success,
    String? mergeKey,
    int? batchCount,
    String Function(int count)? batchMessageBuilder,
    String? actionLabel,
    VoidCallback? onAction,
    FeedbackMotion motion = FeedbackMotion.check,
    Duration? duration,
  }) =>
      IslandFeedback.showText(
        context,
        message,
        kind: kind,
        mergeKey: mergeKey,
        batchCount: batchCount,
        batchMessageBuilder: batchMessageBuilder,
        actionLabel: actionLabel,
        onAction: onAction,
        motion: motion,
        duration: duration,
      );

  static Future<void> notify({
    required String id,
    required String title,
    required NoticeTarget target,
    required NoticeKind kind,
    String? body,
    String typeLabel = 'Notification',
    String? error,
    NoticeTaskKind? taskKind,
    List<NoticeAction>? actions,
    FeedbackMotion? motion,
    DateTime? occurredAt,
    int? completedCount,
    int? failedCount,
    bool silent = false,
    bool allowSystemNotification = true,
    bool Function()? isEventCurrent,
  }) =>
      StroomNotice.notify(NoticeRequest(
        id: id,
        title: title,
        typeLabel: typeLabel,
        body: body,
        target: target,
        kind: kind,
        success: switch (kind) {
          NoticeKind.taskCompleted || NoticeKind.updateReady => true,
          NoticeKind.taskFailed ||
          NoticeKind.updateFailed ||
          NoticeKind.updateVerificationFailed =>
            false,
        },
        error: error,
        taskKind: taskKind,
        actions: actions,
        motionId: motion?.id,
        occurredAt: occurredAt,
        completedCount: completedCount,
        failedCount: failedCount,
        silent: silent,
        allowSystemNotification: allowSystemNotification,
        isEventCurrent: isEventCurrent,
      ));
}
