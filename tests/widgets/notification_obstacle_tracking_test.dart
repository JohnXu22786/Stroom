import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/widgets/notification_ball_avoidance.dart';

void main() {
  testWidgets('tracks child size changes without rebuilding obstacle wrapper',
      (tester) async {
    final height = ValueNotifier<double>(48);
    addTearDown(height.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: NotificationAvoidanceObstacle(
              child: ValueListenableBuilder<double>(
                valueListenable: height,
                builder: (context, value, _) =>
                    SizedBox(width: 300, height: value),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(NotificationAvoidanceRegistry.instance.obstacles.single.height, 48);

    height.value = 178;
    await tester.pumpAndSettle();
    expect(NotificationAvoidanceRegistry.instance.obstacles.single.height, 178);
  });

  testWidgets('tracks animated movement without requiring child rebuilds',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              AnimatedPositioned(
                key: const ValueKey('moving-obstacle'),
                duration: const Duration(milliseconds: 400),
                left: 20,
                top: 20,
                width: 80,
                height: 48,
                child: const NotificationAvoidanceObstacle(
                  child: ColoredBox(color: Colors.blue),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final before = NotificationAvoidanceRegistry.instance.obstacles.single;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              AnimatedPositioned(
                key: ValueKey('moving-obstacle'),
                duration: Duration(milliseconds: 400),
                left: 220,
                top: 20,
                width: 80,
                height: 48,
                child: NotificationAvoidanceObstacle(
                  child: ColoredBox(color: Colors.blue),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    final during = NotificationAvoidanceRegistry.instance.obstacles.single;
    expect(during.left, greaterThan(before.left));
    await tester.pumpAndSettle();
    final after = NotificationAvoidanceRegistry.instance.obstacles.single;
    expect(after.left, 220);
  });
}
