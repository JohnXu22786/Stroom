import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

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
      return const IslandFeedbackHandle._(null, 0);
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

enum IslandFeedbackKind { success, info, warning, error }

/// The returned handle dismisses only the feedback created by that call.
class IslandFeedbackHandle {
  const IslandFeedbackHandle._(this._host, this._id);
  final _FeedbackHost? _host;
  final int _id;

  void dismiss() => _host?.dismiss(_id);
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
  final String Function(int count)? batchMessageBuilder;
  String? actionLabel;
  VoidCallback? onAction;
  Duration? duration;
  int id = 0;
  int revision = 0;
  DateTime? createdAt;
  bool wasDeferred = false;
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
  bool _deferred = false;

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
    if (_onChanged != null) {
      _onChanged!(true);
    } else {
      _entry?.markNeedsBuild();
    }
  }

  void setDeferred(bool deferred) {
    if (_deferred == deferred) return;
    _deferred = deferred;
    _pausePresentation?.call(deferred);
    if (deferred) {
      for (final item in _queue) {
        item.wasDeferred = true;
      }
    }
  }

  void registerPresentationPause(void Function(bool) listener) {
    _pausePresentation = listener;
    listener(_deferred);
  }

  void unregisterPresentationPause(void Function(bool) listener) {
    if (identical(_pausePresentation, listener)) _pausePresentation = null;
  }

  void pauseDwell(int id, int revision, Duration remaining) {
    final item = current;
    if (item?.id == id && item?.revision == revision) {
      item!.pausedRemaining = remaining;
    }
  }

  IslandFeedbackHandle show(_FeedbackItem item) {
    if (_disposed || !navigator.mounted) {
      return const IslandFeedbackHandle._(null, 0);
    }
    item.id = ++_nextId;
    item.createdAt = DateTime.now();
    item.wasDeferred = _deferred;
    final compatible = item.mergeKey == null
        ? null
        : _queue
            .where((queued) => queued.mergeKey == item.mergeKey)
            .firstOrNull;
    if (compatible != null) {
      compatible.content = item.content;
      compatible.kind = item.kind;
      compatible.batchCount =
          (compatible.batchCount ?? 1) + (item.batchCount ?? 1);
      compatible.actionLabel = item.actionLabel;
      compatible.onAction = item.onAction;
      compatible.duration = item.duration;
      compatible.createdAt = DateTime.now();
      compatible.revision++;
      compatible.pausedRemaining = null;
      item.id = compatible.id;
    } else {
      if (item.kind == IslandFeedbackKind.error || item.onAction != null) {
        final firstOrdinary = _queue.indexWhere(
          (queued) =>
              queued.kind != IslandFeedbackKind.error &&
              queued.onAction == null,
        );
        _queue.insert(firstOrdinary < 0 ? _queue.length : firstOrdinary, item);
      } else {
        _queue.add(item);
      }
    }
    _ensureEntry();
    _entry?.markNeedsBuild();
    return IslandFeedbackHandle._(this, item.id);
  }

  void dismiss(int id) {
    _queue.removeWhere((item) => item.id == id);
    _refresh();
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
    if (item == null || item.id != id) return;
    final callback = item.onAction;
    dismiss(id);
    callback?.call();
  }

  void complete(int id, int revision) {
    if (current?.id == id && current?.revision == revision) {
      _queue.removeAt(0);
      final now = DateTime.now();
      _queue.removeWhere(
        (item) =>
            item.kind != IslandFeedbackKind.error &&
            item.onAction == null &&
            !item.wasDeferred &&
            item.createdAt != null &&
            now.difference(item.createdAt!) > const Duration(seconds: 5),
      );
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
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.host.unregisterPresentationPause(_pauseListener);
    _exitGeneration++;
    _timer?.cancel();
    _fadeStartTimer?.cancel();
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
    _exitGeneration++;
    _animation.stop();
    _fade.stop();
    _animation.value = 1;
    _fade.value = 1;
    _remaining = Duration.zero;
  }

  Duration _dwell(_FeedbackItem item) {
    if (item.duration != null) return item.duration!;
    switch (item.kind) {
      case IslandFeedbackKind.success:
        return const Duration(milliseconds: 1600);
      case IslandFeedbackKind.info:
        return const Duration(milliseconds: 2000);
      case IslandFeedbackKind.warning:
        return const Duration(milliseconds: 2500);
      case IslandFeedbackKind.error:
        return const Duration(milliseconds: 3000);
    }
  }

  void _startDwell(_FeedbackItem item) {
    if (_shownId == item.id && _shownRevision == item.revision) return;
    final previousId = _shownId;
    final sameItem = previousId == item.id;
    _shownId = item.id;
    _shownRevision = item.revision;
    _timer?.cancel();
    final restartedEntrance =
        !sameItem || _animation.status == AnimationStatus.reverse;
    if (restartedEntrance) {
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
    _timer = Timer(duration, () async {
      _fade.reverse();
      await _animation.reverse();
      if (!mounted ||
          _hostPaused ||
          _appPaused ||
          exitGeneration != _exitGeneration) {
        return;
      }
      widget.host.complete(item.id, revision);
      if (mounted && widget.host.current != null) {
        _shownId = null;
        _startEntrance();
        setState(() {});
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
      IslandFeedbackKind.warning => (false, scheme.tertiary),
      IslandFeedbackKind.error => (false, scheme.error),
    };
    final count = item.batchCount;
    final text = count != null && count > 1 && item.batchMessageBuilder != null
        ? item.batchMessageBuilder!(count)
        : null;
    return Positioned(
      top: media.padding.top + 4,
      left: media.padding.left + 12,
      right: media.padding.right + 12,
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
                  shape: const StadiumBorder(),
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
                    maxWidth: media.size.width - media.padding.horizontal - 24,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.kind == IslandFeedbackKind.success ||
                            item.kind == IslandFeedbackKind.error)
                          TweenAnimationBuilder<double>(
                            key: ValueKey(item.kind),
                            duration: media.disableAnimations
                                ? Duration.zero
                                : const Duration(milliseconds: 420),
                            tween: Tween(begin: 0, end: 1),
                            builder: (context, progress, _) => CustomPaint(
                              size: const Size.square(22),
                              painter: _FeedbackStatusPainter(
                                color: status.$2,
                                success:
                                    item.kind == IslandFeedbackKind.success,
                                progress: progress,
                              ),
                            ),
                          )
                        else
                          Icon(
                            item.kind == IslandFeedbackKind.info
                                ? Icons.info_outline
                                : Icons.warning_amber_rounded,
                            color: status.$2,
                            size: 22,
                          ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: DefaultTextStyle(
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium!
                                .copyWith(color: scheme.onSurface),
                            child: text == null ? item.content : Text(text),
                          ),
                        ),
                        if (item.actionLabel != null && item.onAction != null)
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: 128,
                            ),
                            child: TextButton(
                              onPressed: () => widget.host.action(item.id),
                              child: Text(item.actionLabel!),
                            ),
                          ),
                        Semantics(
                          button: true,
                          label: MaterialLocalizations.of(context)
                              .closeButtonTooltip,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => widget.host.dismiss(item.id),
                            child: const SizedBox.square(
                              dimension: 48,
                              child: Icon(Icons.close),
                            ),
                          ),
                        ),
                      ],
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
