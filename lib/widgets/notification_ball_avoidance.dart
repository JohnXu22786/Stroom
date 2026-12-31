import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';

/// Measured placement for the app's persistent notification ball.
class NotificationBallPlacement {
  const NotificationBallPlacement({
    required this.left,
    required this.top,
    required this.isFallback,
  });

  final bool left;
  final double top;
  final bool isFallback;

  static NotificationBallPlacement resolve({
    required Rect viewport,
    required EdgeInsets safeInsets,
    required double keyboardInset,
    required double ballSize,
    required double breathingRoom,
    required bool preferredLeft,
    required double preferredTop,
    required List<Rect> obstacles,
  }) {
    final minTop = viewport.top + safeInsets.top + 8;
    final bottomObstruction =
        keyboardInset > safeInsets.bottom ? keyboardInset : safeInsets.bottom;
    final maxTop = (viewport.bottom - bottomObstruction - ballSize - 8)
        .clamp(minTop, double.infinity)
        .toDouble();
    final top = preferredTop.clamp(minTop, maxTop).toDouble();

    List<double> candidates(bool onLeft) {
      final x = onLeft
          ? viewport.left + safeInsets.left + 16
          : viewport.right - safeInsets.right - 16 - ballSize;
      final xRange = Rect.fromLTWH(x, minTop, ballSize, ballSize);
      final blocked = <(double, double)>[];
      for (final obstacle in obstacles) {
        final expanded = obstacle.inflate(breathingRoom);
        if (xRange.left < expanded.right && xRange.right > expanded.left) {
          blocked.add((expanded.top - ballSize, expanded.bottom));
        }
      }
      blocked.sort((a, b) => a.$1.compareTo(b.$1));
      var intervals = <(double, double)>[(minTop, maxTop)];
      for (final block in blocked) {
        final next = <(double, double)>[];
        for (final interval in intervals) {
          if (block.$2 <= interval.$1 || block.$1 >= interval.$2) {
            next.add(interval);
            continue;
          }
          if (block.$1 > interval.$1) next.add((interval.$1, block.$1));
          if (block.$2 < interval.$2) next.add((block.$2, interval.$2));
        }
        intervals = next;
      }
      return intervals
          .where((interval) => interval.$2 >= interval.$1)
          .map((interval) => top.clamp(interval.$1, interval.$2).toDouble())
          .toList();
    }

    final preferred = candidates(preferredLeft);
    if (preferred.isNotEmpty) {
      return NotificationBallPlacement(
        left: preferredLeft,
        top: _nearest(preferred, top),
        isFallback: false,
      );
    }
    final other = candidates(!preferredLeft);
    if (other.isNotEmpty) {
      return NotificationBallPlacement(
        left: !preferredLeft,
        top: _nearest(other, top),
        isFallback: false,
      );
    }
    return NotificationBallPlacement(
      left: preferredLeft,
      top: top,
      isFallback: true,
    );
  }

  static double _nearest(List<double> candidates, double preferred) =>
      candidates.reduce(
        (a, b) => (a - preferred).abs() <= (b - preferred).abs() ? a : b,
      );
}

/// Registry of visible, measured regions that the floating notification ball
/// should avoid. Callers wrap only currently visible controls.
class NotificationAvoidanceRegistry extends ChangeNotifier {
  NotificationAvoidanceRegistry._();
  static final instance = NotificationAvoidanceRegistry._();

  final Map<Object, Rect> _obstacles = {};
  bool _notificationScheduled = false;
  List<Rect> get obstacles => List.unmodifiable(_obstacles.values);

  void _scheduleNotification() {
    if (_notificationScheduled) return;
    _notificationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notificationScheduled = false;
      notifyListeners();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void report(Object key, Rect? rect) {
    if (rect == null) {
      if (_obstacles.remove(key) != null) _scheduleNotification();
    } else if (_obstacles[key] != rect) {
      _obstacles[key] = rect;
      _scheduleNotification();
    }
  }
}

/// Registers this widget's visible bounds with [NotificationAvoidanceRegistry].
class NotificationAvoidanceObstacle extends StatefulWidget {
  const NotificationAvoidanceObstacle({super.key, required this.child});
  final Widget child;

  @override
  State<NotificationAvoidanceObstacle> createState() => _ObstacleState();
}

class _ObstacleState extends State<NotificationAvoidanceObstacle> {
  final Object _registration = Object();

  @override
  void dispose() {
    NotificationAvoidanceRegistry.instance.report(_registration, null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ObstacleRender(
        registration: _registration,
        enabled: TickerMode.of(context) &&
            (ModalRoute.of(context)?.isCurrent ?? true),
        child: widget.child,
      );
}

class _ObstacleRender extends SingleChildRenderObjectWidget {
  const _ObstacleRender({
    required this.registration,
    required this.enabled,
    required super.child,
  });

  final Object registration;
  final bool enabled;

  @override
  _RenderObstacle createRenderObject(BuildContext context) =>
      _RenderObstacle(registration, enabled);

  @override
  void updateRenderObject(BuildContext context, _RenderObstacle renderObject) {
    renderObject
      ..registration = registration
      ..enabled = enabled;
  }
}

class _RenderObstacle extends RenderProxyBox {
  _RenderObstacle(this.registration, this._enabled);

  Object registration;
  bool _enabled;
  bool _reportScheduled = false;

  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    if (!value)
      NotificationAvoidanceRegistry.instance.report(registration, null);
    markNeedsPaint();
  }

  void _reportAfterFrame() {
    if (_reportScheduled) return;
    _reportScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reportScheduled = false;
      if (!attached || !_enabled || !hasSize) {
        NotificationAvoidanceRegistry.instance.report(registration, null);
        return;
      }
      RenderObject? ancestor = parent;
      while (ancestor != null) {
        if (ancestor is RenderOffstage && ancestor.offstage) {
          NotificationAvoidanceRegistry.instance.report(registration, null);
          return;
        }
        ancestor = ancestor.parent;
      }
      NotificationAvoidanceRegistry.instance.report(
        registration,
        localToGlobal(Offset.zero) & size,
      );
    });
  }

  @override
  void performLayout() {
    super.performLayout();
    _reportAfterFrame();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    _reportAfterFrame();
  }
}
