import 'package:flutter/material.dart';
import 'package:stroom/feedback/motion.dart';
import 'package:stroom/widgets/island_feedback.dart';

/// Status vocabulary used by the portable feedback facade.
typedef FeedbackKind = IslandFeedbackKind;

/// A labeled callback offered with brief status feedback.
class StatusAction {
  const StatusAction(this.label, this.onPressed);

  final String label;
  final VoidCallback onPressed;
}

/// Entry point for transient status feedback.
class StroomStatus {
  StroomStatus._();

  static StroomStatusScope capture(BuildContext context) =>
      StroomStatusScope._(IslandFeedback.capture(context));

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
      capture(context).status(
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
}

/// A root-Navigator-bound status API safe to retain across awaits.
class StroomStatusScope {
  const StroomStatusScope._(this._scope);

  final IslandFeedbackScope _scope;

  /// Compatibility adapter for mechanical producer migrations. New callers
  /// should prefer [status] and [StatusAction].
  IslandFeedbackHandle show({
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
      _scope.show(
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

  IslandFeedbackHandle showText(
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
      _scope.showText(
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

  StroomStatusHandle status({
    String? message,
    Widget? content,
    FeedbackKind kind = FeedbackKind.success,
    StatusAction? action,
    FeedbackMotion motion = FeedbackMotion.check,
    String? mergeKey,
    int? batchCount,
    String Function(int count)? batchMessageBuilder,
    Duration? duration,
  }) {
    if ((message == null) == (content == null)) {
      throw ArgumentError('Provide exactly one of message or content.');
    }
    final handle = _scope.show(
      content: content ?? Text(message!),
      kind: kind,
      mergeKey: mergeKey,
      batchCount: batchCount,
      batchMessageBuilder: batchMessageBuilder,
      actionLabel: action?.label,
      onAction: action?.onPressed,
      motion: motion,
      duration: duration,
    );
    return StroomStatusHandle._(handle);
  }
}

/// Controls one status item. Calls are inert once its island item is gone.
class StroomStatusHandle {
  const StroomStatusHandle._(this._handle);

  final IslandFeedbackHandle _handle;

  void dismiss() => _handle.dismiss();

  void update({
    String? message,
    Widget? content,
    required FeedbackKind kind,
    StatusAction? action,
    FeedbackMotion motion = FeedbackMotion.check,
    Duration? duration,
  }) {
    if ((message == null) == (content == null)) {
      throw ArgumentError('Provide exactly one of message or content.');
    }
    _handle.update(
      content: content ?? Text(message!),
      kind: kind,
      actionLabel: action?.label,
      onAction: action?.onPressed,
      motion: motion,
      duration: duration,
    );
  }

  void success(String message,
          {FeedbackMotion motion = FeedbackMotion.check}) =>
      update(message: message, kind: FeedbackKind.success, motion: motion);

  void error(String message, {FeedbackMotion motion = FeedbackMotion.check}) =>
      update(message: message, kind: FeedbackKind.error, motion: motion);
}
