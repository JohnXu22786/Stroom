import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// A short, app-local confirmation shown in the top island surface.
///
/// Use [show] for a widget or [showText] for plain text. Capture an
/// [IslandFeedbackScope] before awaiting work or popping a route. Feedback is
/// attached to that scope's root Navigator and does not depend on a
/// Scaffold, ProviderScope, or [NotificationFlowOverlay].
class IslandFeedback {
  IslandFeedback._();

  static final Expando<_FeedbackHost> _hosts = Expando<_FeedbackHost>();

  /// Captures the root navigation scope for feedback shown after asynchronous
  /// work or route dismissal. Keep this object, not a [BuildContext].
  static IslandFeedbackScope capture(BuildContext context) =>
      IslandFeedbackScope._(Navigator.maybeOf(context, rootNavigator: true));

  /// Connects feedback to the app's existing island overlay.
  static void attach(NavigatorState navigator, void Function(bool) onChanged) {
    final overlay = navigator.overlay;
    if (overlay == null) return;
    final host = _hosts[navigator] ??= _FeedbackHost(navigator, overlay);
    host.attach(onChanged);
  }

  /// Detaches an overlay listener, restoring the standalone Overlay fallback.
  static void detach(NavigatorState navigator, void Function(bool) onChanged) {
    _hosts[navigator]?.detach(onChanged);
  }

  /// Rechecks deferred feedback after the host overlay becomes available.
  static void refresh(NavigatorState navigator) {
    _hosts[navigator]?.refresh();
  }

  /// Protects queued items while their attached overlay is temporarily busy.
  static void setDeferred(NavigatorState navigator, bool deferred) {
    _hosts[navigator]?.setDeferred(deferred);
  }

  static bool isShowing(NavigatorState? navigator) =>
      navigator != null && _hosts[navigator]?.current != null;

  /// Island content for a [NotificationFlowOverlay] attached to this scope.
  static Widget layer(NavigatorState navigator) {
    final host = _hosts[navigator];
    return host == null
        ? const SizedBox.shrink()
        : _FeedbackPresentation(
            host: host,
            key: const ValueKey('island-feedback-layer'),
          );
  }

  /// Shows [content] and returns a handle that can dismiss this item.
  static IslandFeedbackHandle show(
    BuildContext context, {
    required Widget content,
    IslandFeedbackKind kind = IslandFeedbackKind.success,
    String? mergeKey,
    int? batchCount,
    String Function(int count)? batchMessageBuilder,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    return capture(context).show(
      content: content,
      kind: kind,
      mergeKey: mergeKey,
      batchCount: batchCount,
      batchMessageBuilder: batchMessageBuilder,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
  }

  /// Shows a plain text confirmation.
  static IslandFeedbackHandle showText(
    BuildContext context,
    String message, {
    IslandFeedbackKind kind = IslandFeedbackKind.success,
    String? mergeKey,
    int? batchCount,
    String Function(int count)? batchMessageBuilder,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) =>
      capture(context).showText(
        message,
        kind: kind,
        mergeKey: mergeKey,
        batchCount: batchCount,
        batchMessageBuilder: batchMessageBuilder,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      );
}

/// A root-Navigator-bound feedback API safe to retain across async work.
class IslandFeedbackScope {
  const IslandFeedbackScope._(this._navigator);
  final NavigatorState? _navigator;

  IslandFeedbackHandle show({
    required Widget content,
    IslandFeedbackKind kind = IslandFeedbackKind.success,
    String? mergeKey,
    int? batchCount,
    String Function(int count)? batchMessageBuilder,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    final navigator = _navigator;
    final overlay = navigator?.overlay;
    if (navigator == null || !navigator.mounted || overlay == null) {
      return const IslandFeedbackHandle._(null, 0, null);
    }
    final host = IslandFeedback._hosts[navigator] ??
        (IslandFeedback._hosts[navigator] = _FeedbackHost(navigator, overlay));
    return host.show(
      _FeedbackItem(
        content: content,
        kind: kind,
        mergeKey: mergeKey,
        batchCount: batchCount,
        batchMessageBuilder: batchMessageBuilder,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      ),
    );
  }

  IslandFeedbackHandle showText(
    String message, {
    IslandFeedbackKind kind = IslandFeedbackKind.success,
    String? mergeKey,
    int? batchCount,
    String Function(int count)? batchMessageBuilder,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) =>
      show(
        content: Text(message),
        kind: kind,
        mergeKey: mergeKey,
        batchCount: batchCount,
        batchMessageBuilder: batchMessageBuilder,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      );
}

enum IslandFeedbackKind { success, info, progress, warning, error }

/// The returned handle dismisses only the feedback created by that call.
class IslandFeedbackHandle {
  const IslandFeedbackHandle._(this._host, this._id, this._operationToken);
  final _FeedbackHost? _host;
  final int _id;
  final Object? _operationToken;

  void dismiss() => _host?.dismiss(_id, token: _operationToken);

  /// Updates this operation in place, keeping its queue position and identity.
  /// This is useful for progress, completion, and retry states that belong to
  /// one asynchronous operation.
  void update({
    required Widget content,
    required IslandFeedbackKind kind,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) =>
      _host?.update(
        _id,
        operationToken: _operationToken,
        content: content,
        kind: kind,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      );

  void updateText(
    String message, {
    required IslandFeedbackKind kind,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) =>
      update(
        content: Text(message),
        kind: kind,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      );
}

class _FeedbackItem {
  _FeedbackItem({
    required this.content,
    required this.kind,
    required this.mergeKey,
    required this.batchCount,
    required this.batchMessageBuilder,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
  });

  Widget content;
  IslandFeedbackKind kind;
  final String? mergeKey;
  int? batchCount;
  String Function(int count)? batchMessageBuilder;
  String? actionLabel;
  VoidCallback? onAction;
  Duration? duration;
  int id = 0;
  Object operationToken = Object();
  int revision = 0;
  int transitionRevision = 0;
  int sizeEpoch = 0;
  bool wasPresented = false;
  bool mergeWindowOpen = false;
  bool expired = false;
  Timer? staleTimer;
  Timer? burstTimer;
  Duration? pausedRemaining;
}

class _FeedbackHost {
  _FeedbackHost(this.navigator, this.overlay);
  final NavigatorState navigator;
  final OverlayState overlay;
  final List<_FeedbackItem> _queue = [];
  OverlayEntry? _entry;
  int _nextId = 0;
  final bool _disposed = false;
  void Function(bool)? _onChanged;
  void Function(bool)? _pausePresentation;
  void Function(int, VoidCallback)? _exitPresentation;
  int? _exitingId;
  bool _deferred = false;

  static const _routineMaxAge = Duration(seconds: 5);

  void attach(void Function(bool) onChanged) {
    _onChanged = onChanged;
    if (_entry != null) {
      _entry!.remove();
      _entry!.dispose();
      _entry = null;
    }
    if (_queue.isNotEmpty) onChanged(true);
  }

  void detach(void Function(bool) onChanged) {
    if (!identical(_onChanged, onChanged)) return;
    _onChanged = null;
    if (_queue.isNotEmpty && navigator.mounted && overlay.mounted) {
      _ensureEntry();
    }
  }

  void refresh() {
    if (_queue.isEmpty) return;
    _expireUnseenRoutineFeedback();
    if (_queue.isEmpty) {
      _refresh();
      return;
    }
    if (_onChanged != null) {
      _onChanged!(true);
    } else {
      _entry?.markNeedsBuild();
    }
  }

  void setDeferred(bool deferred) {
    if (_deferred == deferred) return;
    if (!deferred) _expireUnseenRoutineFeedback();
    _deferred = deferred;
    _pausePresentation?.call(deferred);
    if (!deferred) _refresh();
  }

  void registerPresentationPause(void Function(bool) listener) {
    _pausePresentation = listener;
    listener(_deferred);
  }

  void registerPresentationExit(void Function(int, VoidCallback) listener) {
    _exitPresentation = listener;
  }

  void unregisterPresentationExit(void Function(int, VoidCallback) listener) {
    if (identical(_exitPresentation, listener)) _exitPresentation = null;
  }

  void unregisterPresentationPause(void Function(bool) listener) {
    if (identical(_pausePresentation, listener)) _pausePresentation = null;
  }

  void presentationDisposed() {
    _exitingId = null;
    for (final item in _queue) {
      item.burstTimer?.cancel();
      item.burstTimer = null;
      item.mergeWindowOpen = false;
      // A formal host owns deferred presentation and still needs queued items
      // to age out. A detached standalone presentation has no such owner.
      if (_onChanged == null && !_deferred) {
        item.staleTimer?.cancel();
        item.staleTimer = null;
      }
    }
  }

  void pauseDwell(int id, int revision, Duration remaining) {
    final item = current;
    if (item?.id == id && item?.revision == revision) {
      item!.pausedRemaining = remaining;
    }
  }

  IslandFeedbackHandle show(_FeedbackItem item) {
    if (_disposed || !navigator.mounted) {
      return const IslandFeedbackHandle._(null, 0, null);
    }
    _expireUnseenRoutineFeedback();
    item.id = ++_nextId;
    final compatible = item.mergeKey == null
        ? null
        : _queue
            .where(
              (queued) =>
                  queued.mergeKey == item.mergeKey &&
                  _isRoutine(queued) &&
                  _isRoutine(item) &&
                  queued.kind == item.kind &&
                  queued.mergeWindowOpen,
            )
            .firstOrNull;
    if (compatible != null) {
      _replace(compatible, item, countCompatibleBatch: true);
      item.id = compatible.id;
      item.operationToken = compatible.operationToken;
    } else if (item.mergeKey == null && _isCoalescibleRoutine(item)) {
      final unkeyed = _queue
          .where(
            (queued) =>
                queued.mergeKey == null &&
                _isCoalescibleRoutine(queued) &&
                queued.mergeWindowOpen,
          )
          .lastOrNull;
      if (unkeyed == null) {
        _queue.add(item);
        _scheduleRoutineTimers(item);
      } else if (identical(unkeyed, current) &&
          !_hasSameRoutineMessage(unkeyed, item)) {
        _queue.add(item);
        _scheduleRoutineTimers(item);
        _requestExit(unkeyed.id);
      } else {
        _replace(unkeyed, item);
        item.id = unkeyed.id;
      }
    } else {
      final previous = current;
      if (item.kind == IslandFeedbackKind.error) {
        _removeRoutineFeedback(preserveCurrent: true);
      }
      if (item.kind == IslandFeedbackKind.error || item.onAction != null) {
        final firstOrdinary = _queue.indexWhere(_isRoutine);
        final keepCurrent = previous != null && _isRoutine(previous);
        final laterOrdinary = keepCurrent
            ? _queue.indexWhere(
                (queued) => _isRoutine(queued) && !identical(queued, previous),
              )
            : firstOrdinary;
        final insertAt = laterOrdinary < 0 ? _queue.length : laterOrdinary;
        _queue.insert(insertAt, item);
      } else {
        _queue.add(item);
        if (_isRoutine(item)) _scheduleRoutineTimers(item);
      }
      if (previous != null &&
          previous != item &&
          _isRoutine(previous) &&
          (item.kind == IslandFeedbackKind.error || item.onAction != null)) {
        _requestExit(previous.id);
      }
    }
    if (item.batchMessageBuilder != null && item.batchCount != null) {
      item.batchCount = math.max(1, item.batchCount!);
    }
    _ensureEntry();
    _entry?.markNeedsBuild();
    return IslandFeedbackHandle._(this, item.id, item.operationToken);
  }

  bool _isRoutine(_FeedbackItem item) =>
      item.kind != IslandFeedbackKind.error && item.onAction == null;

  bool _isCoalescibleRoutine(_FeedbackItem item) =>
      item.onAction == null &&
      (item.kind == IslandFeedbackKind.success ||
          item.kind == IslandFeedbackKind.info);

  void _replace(
    _FeedbackItem existing,
    _FeedbackItem incoming, {
    bool countCompatibleBatch = false,
  }) {
    final preservePriorityExit = existing.id == _exitingId &&
        _queue.indexWhere((queued) => identical(queued, existing)) == 0 &&
        _queue.skip(1).any((queued) => !_isRoutine(queued));
    final canCount = countCompatibleBatch &&
        existing.batchMessageBuilder != null &&
        incoming.batchMessageBuilder != null;
    existing.content = incoming.content;
    existing.kind = incoming.kind;
    existing.duration = incoming.duration;
    existing.actionLabel = incoming.actionLabel;
    existing.onAction = incoming.onAction;
    existing.batchMessageBuilder = incoming.batchMessageBuilder;
    if (!countCompatibleBatch) {
      existing.operationToken = incoming.operationToken;
    }
    if (canCount) {
      existing.batchCount =
          (existing.batchCount ?? 1) + math.max(1, incoming.batchCount ?? 1);
    } else {
      existing.batchCount =
          incoming.batchMessageBuilder == null ? null : incoming.batchCount;
    }
    if (!preservePriorityExit) existing.revision++;
    existing.sizeEpoch++;
    existing.pausedRemaining = null;
    if (_exitingId == existing.id && !preservePriorityExit) _exitingId = null;
    _scheduleRoutineTimers(existing);
  }

  bool _hasSameRoutineMessage(_FeedbackItem left, _FeedbackItem right) {
    if (left.kind != right.kind) return false;
    final leftContent = left.content;
    final rightContent = right.content;
    if (leftContent is Text && rightContent is Text) {
      return leftContent.data == rightContent.data &&
          leftContent.style == rightContent.style &&
          leftContent.textAlign == rightContent.textAlign;
    }
    return identical(leftContent, rightContent);
  }

  void _requestExit(int id) {
    final item = current;
    if (item == null || item.id != id || _exitingId == id) return;
    _exitingId = id;
    final revision = item.revision;
    void startExit() {
      if (_exitingId != id || current?.id != id) return;
      final exit = _exitPresentation;
      if (exit == null) {
        complete(id, revision);
      } else {
        exit(id, () => complete(id, revision));
      }
    }

    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => startExit());
    } else {
      startExit();
    }
  }

  void _scheduleRoutineTimers(_FeedbackItem item) {
    item.mergeWindowOpen = _isRoutine(item);
    if (item.mergeWindowOpen && item.burstTimer == null) {
      item.burstTimer = Timer(_routineMaxAge, () {
        item.mergeWindowOpen = false;
        item.burstTimer = null;
      });
    }
    item.staleTimer?.cancel();
    item.staleTimer = null;
    item.expired = false;
    if (!_isRoutine(item) || item.wasPresented) return;
    item.staleTimer = Timer(_routineMaxAge, () {
      item.staleTimer = null;
      if (!_queue.contains(item) || !_isRoutine(item) || item.wasPresented) {
        return;
      }
      item.expired = true;
      _queue.remove(item);
      _cancelItemTimers(item);
      _refresh();
    });
  }

  void _cancelItemTimers(_FeedbackItem item) {
    item.staleTimer?.cancel();
    item.staleTimer = null;
    item.burstTimer?.cancel();
    item.burstTimer = null;
    item.mergeWindowOpen = false;
  }

  void _removeRoutineFeedback({bool preserveCurrent = false}) {
    for (final item in _queue.where(_isRoutine).toList()) {
      if (preserveCurrent && identical(item, current)) continue;
      _queue.remove(item);
      _cancelItemTimers(item);
    }
  }

  void _expireUnseenRoutineFeedback() {
    _queue.removeWhere(
      (item) => _isRoutine(item) && !item.wasPresented && item.expired,
    );
  }

  void dismiss(int id, {Object? token}) {
    if (token != null &&
        !_queue.any(
            (item) => item.id == id && identical(item.operationToken, token))) {
      return;
    }
    final removed = _queue.where((item) => item.id == id).toList();
    for (final item in removed) {
      if (identical(item, current)) {
        _requestExit(id);
        continue;
      }
      _queue.remove(item);
      _cancelItemTimers(item);
    }
  }

  void _ensureEntry() {
    if (_onChanged != null) {
      _onChanged!(true);
      return;
    }
    if (_entry != null || _disposed) return;
    _entry = OverlayEntry(builder: (_) => _FeedbackPresentation(host: this));
    overlay.insert(_entry!);
  }

  void _refresh() {
    if (_queue.isEmpty) {
      _entry?.remove();
      _entry?.dispose();
      _entry = null;
      _onChanged?.call(false);
    } else {
      if (_onChanged != null) {
        _onChanged!(true);
      } else {
        _entry?.markNeedsBuild();
      }
    }
  }

  _FeedbackItem? get current => _queue.firstOrNull;

  void action(int id) {
    final item = current;
    if (item == null || item.id != id || _exitingId == id) return;
    final callback = item.onAction;
    final revision = item.revision;
    try {
      callback?.call();
    } catch (_) {
      _requestExit(id);
      rethrow;
    }
    if (current?.id == id && current?.revision == revision) {
      _requestExit(id);
    }
  }

  void update(
    int id, {
    required Object? operationToken,
    required Widget content,
    required IslandFeedbackKind kind,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    final item = _queue.where((queued) => queued.id == id).firstOrNull;
    if (item == null ||
        item.expired ||
        !identical(item.operationToken, operationToken) ||
        _exitingId == id) {
      return;
    }
    item.batchCount = null;
    item.batchMessageBuilder = null;
    item.content = content;
    item.kind = kind;
    item.actionLabel = actionLabel;
    item.onAction = onAction;
    item.duration = duration;
    item.revision++;
    item.transitionRevision++;
    item.pausedRemaining = null;
    _scheduleRoutineTimers(item);
    _refresh();
  }

  void complete(int id, int revision) {
    if (current?.id == id && current?.revision == revision) {
      _exitingId = null;
      final item = _queue.removeAt(0);
      _cancelItemTimers(item);
      _expireUnseenRoutineFeedback();
      _refresh();
    }
  }
}

class _FeedbackPresentation extends StatefulWidget {
  const _FeedbackPresentation({super.key, required this.host});
  final _FeedbackHost host;

  @override
  State<_FeedbackPresentation> createState() => _FeedbackPresentationState();
}

class _FeedbackPresentationState extends State<_FeedbackPresentation>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _animation;
  late final AnimationController _fade;
  Timer? _timer;
  Timer? _fadeStartTimer;
  int? _shownId;
  int _shownRevision = -1;
  Duration? _remaining;
  DateTime? _deadline;
  bool _appPaused = false;
  bool _hostPaused = false;
  bool _fadePending = false;
  int _exitGeneration = 0;
  Duration _entryDuration = const Duration(milliseconds: 320);
  late final void Function(bool) _pauseListener = _setHostPaused;
  late final void Function(int, VoidCallback) _exitListener = _runExit;
  VoidCallback? _finishExit;
  int? _presentationExitingId;
  int? _pendingExitId;
  VoidCallback? _pendingExitCompletion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 240),
    );
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 180),
    );
    widget.host.registerPresentationPause(_pauseListener);
    widget.host.registerPresentationExit(_exitListener);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.host.unregisterPresentationPause(_pauseListener);
    widget.host.unregisterPresentationExit(_exitListener);
    _finishExit = null;
    _exitGeneration++;
    _timer?.cancel();
    _fadeStartTimer?.cancel();
    widget.host.presentationDisposed();
    final item = widget.host.current;
    if (item != null &&
        item.id == _shownId &&
        item.revision == _shownRevision) {
      final remaining = _remaining ?? _deadline?.difference(DateTime.now());
      if (remaining != null && remaining >= Duration.zero) {
        widget.host.pauseDwell(item.id, item.revision, remaining);
      }
    }
    _animation.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _appPaused = false;
      final item = widget.host.current;
      if (!_hostPaused &&
          item != null &&
          _shownId == item.id &&
          _remaining != null) {
        _scheduleDwell(item, _remaining!);
      }
      if (!_hostPaused) _resumePendingFade();
      _resumePendingExit();
    } else if (!_appPaused) {
      _appPaused = true;
      if (_deadline != null) {
        _remaining = _deadline!.difference(DateTime.now());
        if (_remaining!.isNegative) _remaining = Duration.zero;
      }
      _timer?.cancel();
      _cancelExitForPause();
    }
  }

  void _setHostPaused(bool paused) {
    _hostPaused = paused;
    final item = widget.host.current;
    if (paused) {
      if (_deadline != null) {
        _remaining = _deadline!.difference(DateTime.now());
        if (_remaining!.isNegative) _remaining = Duration.zero;
      }
      _timer?.cancel();
      _cancelExitForPause();
    } else if (!_appPaused &&
        item != null &&
        _shownId == item.id &&
        _remaining != null) {
      _scheduleDwell(item, _remaining!);
    }
    if (!paused && !_appPaused) _resumePendingFade();
    if (!paused) _resumePendingExit();
  }

  void _startEntrance() {
    _animation.forward(from: 0);
    _fadeStartTimer?.cancel();
    _fade.stop();
    _fade.value = 0;
    _fadePending = _entryDuration != Duration.zero;
    if (_entryDuration == Duration.zero) {
      _fade.forward();
    } else {
      _fadeStartTimer = Timer(const Duration(milliseconds: 140), () {
        _fadeStartTimer = null;
        if (mounted && !_hostPaused && !_appPaused) _resumePendingFade();
      });
    }
  }

  void _resumePendingFade() {
    if (!_fadePending || _hostPaused || _appPaused) return;
    _fadePending = false;
    _fade.forward();
  }

  void _cancelExitForPause() {
    if (_animation.status != AnimationStatus.reverse) return;
    _pendingExitId = _presentationExitingId;
    _pendingExitCompletion = _finishExit;
    _exitGeneration++;
    _animation.stop();
    _fade.stop();
    _remaining = Duration.zero;
  }

  void _resumePendingExit() {
    if (_appPaused || _hostPaused) return;
    final id = _pendingExitId;
    final callback = _pendingExitCompletion;
    if (id == null || callback == null) return;
    _pendingExitId = null;
    _pendingExitCompletion = null;
    _presentationExitingId = null;
    _finishExit = null;
    _runExit(id, callback);
  }

  Future<void> _runExit(int id, VoidCallback onComplete) async {
    if (!mounted || widget.host.current?.id != id) {
      onComplete();
      return;
    }
    if (_presentationExitingId == id) return;
    if (_appPaused || _hostPaused) {
      _pendingExitId = id;
      _pendingExitCompletion = onComplete;
      _presentationExitingId = id;
      _finishExit = onComplete;
      return;
    }
    _presentationExitingId = id;
    _finishExit = onComplete;
    final generation = ++_exitGeneration;
    _timer?.cancel();
    _fadeStartTimer?.cancel();
    _fadePending = false;
    _animation.stop();
    _fade.stop();
    final reduceMotion = _animation.reverseDuration == Duration.zero &&
        _fade.reverseDuration == Duration.zero;
    if (reduceMotion) {
      _animation.value = 0;
      _fade.value = 0;
      _presentationExitingId = null;
      _finishExit = null;
      onComplete();
      return;
    }
    final exits = <Future<void>>[];
    if (_fade.value > 0) {
      exits.add(
        _fade.animateBack(
          0,
          duration: _fade.reverseDuration,
        ),
      );
    }
    if (_animation.value > 0) {
      exits.add(
        _animation.animateBack(
          0,
          duration: _animation.reverseDuration,
        ),
      );
    }
    if (exits.isNotEmpty) await Future.wait<void>(exits);
    if (!mounted ||
        generation != _exitGeneration ||
        _presentationExitingId != id) {
      return;
    }
    _presentationExitingId = null;
    _finishExit = null;
    onComplete();
  }

  Duration _dwell(_FeedbackItem item) {
    if (item.duration != null) return item.duration!;
    switch (item.kind) {
      case IslandFeedbackKind.success:
        return const Duration(milliseconds: 1600);
      case IslandFeedbackKind.info:
        return const Duration(milliseconds: 2000);
      case IslandFeedbackKind.progress:
        return const Duration(seconds: 30);
      case IslandFeedbackKind.warning:
        return const Duration(milliseconds: 2500);
      case IslandFeedbackKind.error:
        return const Duration(milliseconds: 3000);
    }
  }

  void _startDwell(_FeedbackItem item) {
    if (_shownId == item.id && _shownRevision == item.revision) return;
    item.wasPresented = true;
    item.staleTimer?.cancel();
    item.staleTimer = null;
    item.expired = false;
    final previousId = _shownId;
    final sameItem = previousId == item.id;
    final reversing = _animation.status == AnimationStatus.reverse;
    _shownId = item.id;
    _shownRevision = item.revision;
    _timer?.cancel();
    final restartedEntrance = !sameItem;
    if (sameItem && reversing) {
      _exitGeneration++;
      _presentationExitingId = null;
      _finishExit = null;
      _animation.stop();
      _fade.stop();
      _fadeStartTimer?.cancel();
      _fadeStartTimer = null;
      _fadePending = false;
      _animation.value = 1;
      _fade.value = 1;
    } else if (sameItem && _presentationExitingId == item.id) {
      _exitGeneration++;
      _pendingExitId = null;
      _pendingExitCompletion = null;
      _presentationExitingId = null;
      _finishExit = null;
      _timer?.cancel();
      _fadeStartTimer?.cancel();
      _fadePending = false;
      _animation.stop();
      _fade.stop();
      _animation.value = 1;
      _fade.value = 1;
    } else if (restartedEntrance) {
      _startEntrance();
    }
    final dwell = item.actionLabel == null
        ? _dwell(item)
        : (_dwell(item) < const Duration(seconds: 5)
            ? const Duration(seconds: 5)
            : _dwell(item));
    final accessibleDwell = MediaQuery.accessibleNavigationOf(context)
        ? (dwell < const Duration(seconds: 10)
            ? const Duration(seconds: 10)
            : dwell)
        : dwell;
    final remaining = item.pausedRemaining;
    item.pausedRemaining = null;
    _scheduleDwell(
      item,
      remaining == null
          ? accessibleDwell +
              (restartedEntrance ? _entryDuration : Duration.zero)
          : remaining + (restartedEntrance ? _entryDuration : Duration.zero),
    );
  }

  void _scheduleDwell(_FeedbackItem item, Duration duration) {
    if (_appPaused || _hostPaused) {
      _remaining = duration;
      return;
    }
    _remaining = null;
    _deadline = DateTime.now().add(duration);
    _timer?.cancel();
    final exitGeneration = ++_exitGeneration;
    final revision = item.revision;
    _timer = Timer(duration, () {
      if (exitGeneration != _exitGeneration) return;
      if (widget.host.current?.revision == revision) {
        widget.host._requestExit(item.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.host.current;
    if (item == null) return const SizedBox.shrink();
    final media = MediaQuery.of(context);
    if (media.disableAnimations) {
      _entryDuration = Duration.zero;
      _animation.duration = Duration.zero;
      _animation.reverseDuration = Duration.zero;
      _fade.duration = Duration.zero;
      _fade.reverseDuration = Duration.zero;
      _animation.value = 1;
      _fade.value = 1;
    } else {
      _entryDuration = const Duration(milliseconds: 320);
      _animation.duration = const Duration(milliseconds: 320);
      _animation.reverseDuration = const Duration(milliseconds: 240);
      _fade.duration = const Duration(milliseconds: 180);
      _fade.reverseDuration = const Duration(milliseconds: 180);
    }
    _startDwell(item);
    final scheme = Theme.of(context).colorScheme;
    final status = switch (item.kind) {
      IslandFeedbackKind.success => (true, scheme.primary),
      IslandFeedbackKind.info => (false, scheme.primary),
      IslandFeedbackKind.progress => (false, scheme.primary),
      IslandFeedbackKind.warning => (false, scheme.tertiary),
      IslandFeedbackKind.error => (false, scheme.error),
    };
    final count = item.batchCount;
    final text = count != null && count > 1 && item.batchMessageBuilder != null
        ? item.batchMessageBuilder!(count)
        : null;
    final actionLabel = item.actionLabel;
    final hasAction = actionLabel != null && item.onAction != null;
    final availableWidth = math.max(
      0.0,
      media.size.width - media.padding.horizontal - 24,
    );
    final maximumWidth = media.size.width >= 600
        ? math.min(440.0, availableWidth)
        : availableWidth;
    if (maximumWidth < 128) return const SizedBox.shrink();
    final availableHeight = math.max(
      0.0,
      media.size.height - media.padding.vertical - 4,
    );
    if (availableHeight < 48) return const SizedBox.shrink();
    final maximumHeight = math.min(320.0, availableHeight);
    final verticalPadding = hasAction && maximumHeight >= 108 ? 4.0 : 0.0;
    return Positioned(
      top: media.padding.top + 4,
      left: 12,
      right: 12,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Semantics(
          liveRegion: true,
          child: Center(
            child: FadeTransition(
              opacity: _fade,
              child: AnimatedBuilder(
                animation: _animation,
                builder: (context, child) => Material(
                  key: const ValueKey('island-feedback-surface'),
                  clipBehavior: Clip.antiAlias,
                  color: scheme.surfaceContainerHigh,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  elevation: 6,
                  child: Align(
                    alignment: Alignment.center,
                    widthFactor: Curves.easeInOutCubic.transform(
                      _animation.value,
                    ),
                    child: child,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: 48,
                    maxWidth: maximumWidth,
                    maxHeight: maximumHeight,
                  ),
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: 12,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final largeText = media.textScaler.scale(1) >= 1.25;
                        final narrow = constraints.maxWidth < 300 || largeText;
                        final stackedAction = hasAction && narrow;
                        final verticalGap =
                            stackedAction && constraints.maxHeight >= 100
                                ? 4.0
                                : 0.0;
                        final actionMaxHeight = stackedAction
                            ? math.min(
                                108.0,
                                math.max(
                                  48.0,
                                  constraints.maxHeight - 48 - verticalGap,
                                ),
                              )
                            : constraints.maxHeight;
                        final messageMaxHeight = stackedAction
                            ? math.max(
                                48.0,
                                constraints.maxHeight -
                                    actionMaxHeight -
                                    verticalGap,
                              )
                            : constraints.maxHeight;
                        final transitionRevision = item.transitionRevision;
                        final message = ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: math.max(
                                  0, messageMaxHeight - verticalPadding * 2),
                            ),
                            child: SingleChildScrollView(
                              primary: false,
                              padding: const EdgeInsets.symmetric(
                                vertical: 6,
                              ),
                              child: DefaultTextStyle(
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium!
                                    .copyWith(color: scheme.onSurface),
                                child: text == null ? item.content : Text(text),
                              ),
                            ));
                        final indicator = item.kind ==
                                IslandFeedbackKind.progress
                            ? SizedBox.square(
                                dimension: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: status.$2,
                                ),
                              )
                            : item.kind == IslandFeedbackKind.success ||
                                    item.kind == IslandFeedbackKind.error
                                ? TweenAnimationBuilder<double>(
                                    key: ValueKey((item.kind, item.revision)),
                                    duration: media.disableAnimations
                                        ? Duration.zero
                                        : const Duration(milliseconds: 420),
                                    tween: Tween(begin: 0, end: 1),
                                    builder: (context, progress, _) =>
                                        CustomPaint(
                                      size: const Size.square(22),
                                      painter: _FeedbackStatusPainter(
                                        color: status.$2,
                                        success: item.kind ==
                                            IslandFeedbackKind.success,
                                        progress: progress,
                                      ),
                                    ),
                                  )
                                : Icon(
                                    item.kind == IslandFeedbackKind.info
                                        ? Icons.info_outline
                                        : Icons.warning_amber_rounded,
                                    color: status.$2,
                                    size: 22,
                                  );
                        final close = Semantics(
                          button: true,
                          label: MaterialLocalizations.of(context)
                              .closeButtonTooltip,
                          child: InkWell(
                            key: const ValueKey('island-feedback-close'),
                            customBorder: const CircleBorder(),
                            onTap: () => widget.host.dismiss(item.id),
                            child: const SizedBox.square(
                              dimension: 48,
                              child: Center(child: Icon(Icons.close)),
                            ),
                          ),
                        );
                        final action = hasAction
                            ? ConstrainedBox(
                                constraints: BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                  maxHeight: math.max(48,
                                      actionMaxHeight - verticalPadding * 2),
                                  maxWidth: stackedAction
                                      ? math.max(48, constraints.maxWidth - 48)
                                      : 128,
                                ),
                                child: SingleChildScrollView(
                                  primary: false,
                                  child: TextButton(
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(48, 48),
                                      alignment: AlignmentDirectional.centerEnd,
                                      padding: EdgeInsetsDirectional.only(
                                        top: 8,
                                        bottom: 8,
                                        start: Directionality.of(context) ==
                                                TextDirection.ltr
                                            ? 14
                                            : 17,
                                      ),
                                    ).copyWith(
                                      splashFactory: NoSplash.splashFactory,
                                      overlayColor:
                                          const WidgetStatePropertyAll(
                                        Colors.transparent,
                                      ),
                                      textStyle:
                                          WidgetStateProperty.resolveWith((
                                        states,
                                      ) {
                                        final active = states.contains(
                                              WidgetState.pressed,
                                            ) ||
                                            states.contains(
                                              WidgetState.hovered,
                                            ) ||
                                            states.contains(
                                              WidgetState.focused,
                                            );
                                        return Theme.of(context)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(
                                              decoration: active
                                                  ? TextDecoration.underline
                                                  : TextDecoration.none,
                                            );
                                      }),
                                    ),
                                    onPressed: () =>
                                        widget.host.action(item.id),
                                    child: Text(
                                      actionLabel,
                                      textAlign: TextAlign.end,
                                    ),
                                  ),
                                ),
                              )
                            : null;
                        // Keep this element mounted from the first frame. Creating it
                        // only at the first update loses the previous measured width.
                        final content = AnimatedSwitcher(
                          duration: media.disableAnimations
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          switchInCurve:
                              const Interval(.5, 1, curve: Curves.easeOut),
                          switchOutCurve:
                              const Interval(.5, 1, curve: Curves.easeIn),
                          layoutBuilder: (current, outgoing) => Stack(
                            alignment: Alignment.center,
                            children: [
                              for (final old in outgoing)
                                Positioned.fill(
                                    child: IgnorePointer(
                                        child: ExcludeFocus(
                                            child: ExcludeSemantics(
                                                child: OverflowBox(
                                                    maxWidth: math.max(
                                                        0,
                                                        constraints.maxWidth -
                                                            30 -
                                                            (stackedAction
                                                                ? 0
                                                                : 48)),
                                                    minWidth: 0,
                                                    child: old))))),
                              if (current != null) current,
                            ],
                          ),
                          child: Padding(
                            key: ValueKey((item.id, transitionRevision)),
                            padding:
                                EdgeInsets.symmetric(vertical: verticalPadding),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Flexible(child: message),
                              if (action != null && !stackedAction) action,
                            ]),
                          ),
                        );
                        Widget resize(Widget child) => media.disableAnimations
                            ? child
                            : AnimatedSize(
                                key: ValueKey((
                                  item.id,
                                  item.sizeEpoch,
                                  constraints.maxWidth,
                                  largeText
                                )),
                                alignment: Alignment.center,
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeInOutCubic,
                                child: child,
                              );
                        final body = narrow ? content : resize(content);
                        final messageRow = SizedBox(
                          width: stackedAction ? constraints.maxWidth : null,
                          child: Row(
                            mainAxisSize: stackedAction
                                ? MainAxisSize.max
                                : MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              indicator,
                              const SizedBox(width: 8),
                              Flexible(child: body),
                              if (!stackedAction) close,
                            ],
                          ),
                        );
                        if (!stackedAction)
                          return narrow ? resize(messageRow) : messageRow;
                        final stackedContent = Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            messageRow,
                            if (verticalGap > 0) SizedBox(height: verticalGap),
                            SizedBox(
                              width: constraints.maxWidth,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [action!, close],
                              ),
                            ),
                          ],
                        );
                        if (constraints.maxHeight < 96) {
                          return resize(SingleChildScrollView(
                            primary: false,
                            child: stackedContent,
                          ));
                        }
                        return resize(stackedContent);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeedbackStatusPainter extends CustomPainter {
  const _FeedbackStatusPainter({
    required this.color,
    required this.success,
    required this.progress,
  });

  final Color color;
  final bool success;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final pen = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawArc(
      const Rect.fromLTWH(1.5, 1.5, 21, 21),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      pen,
    );
    final path = success
        ? (Path()
          ..moveTo(7, 12)
          ..lineTo(10.5, 15.5)
          ..lineTo(17, 8.5))
        : (Path()
          ..moveTo(12, 7)
          ..lineTo(12, 13));
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(
        0,
        metric.length * ((progress - .35) * 2.4).clamp(0, 1),
      ),
      pen,
    );
    if (!success && progress > .7) {
      canvas.drawCircle(const Offset(12, 17), 1.2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_FeedbackStatusPainter oldDelegate) =>
      color != oldDelegate.color ||
      success != oldDelegate.success ||
      progress != oldDelegate.progress;
}
