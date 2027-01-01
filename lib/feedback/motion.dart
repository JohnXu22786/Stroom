import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Selects an animation for compact feedback indicators.
class FeedbackMotion {
  const FeedbackMotion._(this.id);

  /// The built in check and error mark animation.
  static const check = FeedbackMotion._('check');

  /// A persisted custom renderer key. Unknown keys use the built in check.
  factory FeedbackMotion.custom(String id) =>
      FeedbackMotion._(id.trim().isEmpty ? 'check' : id.trim());

  final String id;

  static final Map<String, FeedbackMotionRenderer> _renderers = {};

  /// Registers a renderer once. Reusing a key is rejected to avoid changing
  /// the meaning of an already persisted motion id.
  static void register(String id, FeedbackMotionRenderer renderer) {
    final key = id.trim();
    if (key.isEmpty || key == check.id) {
      throw ArgumentError.value(id, 'id', 'Must be a non-empty custom id');
    }
    if (_renderers.containsKey(key)) {
      throw StateError(
          'A feedback motion renderer is already registered: $key');
    }
    _renderers[key] = renderer;
  }

  /// Resolves a stored id without failing when an optional renderer is absent.
  static FeedbackMotion fromId(String? id) =>
      id == null || id.trim().isEmpty ? check : FeedbackMotion.custom(id);

  static FeedbackMotionRenderer? rendererFor(String? id) =>
      _renderers[id] ?? _renderers[id?.trim()];
}

/// Renders a registered custom feedback motion.
typedef FeedbackMotionRenderer = Widget Function(
  BuildContext context,
  double progress,
  double size,
  Color color,
  bool reducedMotion,
);

/// Public rendering seam for a persisted motion id and existing animation
/// progress. Rebuilding at a new progress value never starts an animation.
class FeedbackMotionIndicator extends StatelessWidget {
  const FeedbackMotionIndicator({
    super.key,
    required this.motionId,
    required this.progress,
    required this.size,
    required this.color,
    required this.reducedMotion,
    this.success = true,
  });

  final String? motionId;
  final double progress;
  final double size;
  final Color color;
  final bool reducedMotion;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final renderer = FeedbackMotion.rendererFor(motionId);
    if (renderer != null) {
      return renderer(
          context, progress.clamp(0, 1), size, color, reducedMotion);
    }
    return CustomPaint(
      size: Size.square(size),
      painter: _CheckMotionPainter(
        color: color,
        success: success,
        progress: progress.clamp(0, 1),
      ),
    );
  }
}

class _CheckMotionPainter extends CustomPainter {
  const _CheckMotionPainter({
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
          0, metric.length * ((progress - .35) * 2.4).clamp(0, 1)),
      pen,
    );
    if (!success && progress > .7) {
      canvas.drawCircle(const Offset(12, 17), 1.2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_CheckMotionPainter oldDelegate) =>
      color != oldDelegate.color ||
      success != oldDelegate.success ||
      progress != oldDelegate.progress;
}
