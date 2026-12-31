import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/widgets/notification_ball_avoidance.dart';

void main() {
  test('prefers the saved side and nearest clear vertical interval', () {
    final result = NotificationBallPlacement.resolve(
      viewport: const Rect.fromLTWH(0, 0, 400, 800),
      safeInsets: const EdgeInsets.fromLTRB(0, 24, 0, 24),
      keyboardInset: 0,
      ballSize: 56,
      breathingRoom: 12,
      preferredLeft: false,
      preferredTop: 400,
      obstacles: const [Rect.fromLTWH(320, 340, 64, 120)],
    );

    expect(result.left, false);
    expect(result.top, closeTo(472, 0.01));
  });

  test('switches side only when preferred side has no free interval', () {
    final result = NotificationBallPlacement.resolve(
      viewport: const Rect.fromLTWH(0, 0, 400, 300),
      safeInsets: EdgeInsets.zero,
      keyboardInset: 0,
      ballSize: 56,
      breathingRoom: 8,
      preferredLeft: false,
      preferredTop: 120,
      obstacles: const [
        Rect.fromLTWH(320, 0, 80, 300),
        Rect.fromLTWH(0, 0, 80, 300),
      ],
    );

    expect(result.left, false);
    expect(result.top, 120);
    expect(result.isFallback, isTrue);
  });

  test('keyboard inset bounds the available placement area', () {
    final result = NotificationBallPlacement.resolve(
      viewport: const Rect.fromLTWH(0, 0, 400, 800),
      safeInsets: const EdgeInsets.only(top: 20, bottom: 16),
      keyboardInset: 300,
      ballSize: 56,
      breathingRoom: 8,
      preferredLeft: true,
      preferredTop: 700,
      obstacles: const [],
    );

    expect(result.top, 436);
  });

  testWidgets('unmounted obstacle is removed from the live registry',
      (tester) async {
    final registry = NotificationAvoidanceRegistry.instance;
    await tester.pumpWidget(
      const MaterialApp(
        home: NotificationAvoidanceObstacle(
          child: SizedBox(width: 80, height: 40),
        ),
      ),
    );
    await tester.pump();
    expect(registry.obstacles, hasLength(1));

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();
    expect(registry.obstacles, isEmpty);
  });
}
