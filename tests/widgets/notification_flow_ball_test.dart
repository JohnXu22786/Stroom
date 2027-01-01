import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/widgets/notification_ball_avoidance.dart';
import 'package:stroom/widgets/notification_flow_overlay.dart';

NotificationPayload _payload() => NotificationPayload(
      eventId: 'avoidance-test:1',
      taskId: 'avoidance-test',
      type: NotificationType.taskCompleted,
      title: 'Completed',
      typeLabel: 'OCR',
      createdAt: DateTime.utc(2026, 2, 1),
    );

NotificationPayload _failurePayload() => NotificationPayload(
      eventId: 'avoidance-test:failure',
      taskId: 'avoidance-test',
      type: NotificationType.taskFailed,
      title: 'Failed',
      typeLabel: 'OCR',
      createdAt: DateTime.utc(2026, 2, 1),
    );

Color _ballShellColor(WidgetTester tester) {
  final shell = tester.widget<AnimatedContainer>(
    find.byKey(const ValueKey('notification-ball-shell')),
  );
  return (shell.decoration as BoxDecoration).color!;
}

Future<ProviderContainer> _pumpOverlay(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    'in_app_notification_ball_left': false,
    'in_app_notification_ball_y': .72,
  });
  NotificationService().resetNotificationSettingQueueForTesting();
  final container = ProviderContainer();
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [
            child ?? const SizedBox.shrink(),
            NotificationFlowOverlay(navigatorKey: navigatorKey),
          ],
        ),
        home: const Scaffold(body: Center(child: Text('Screen'))),
      ),
    ),
  );
  addTearDown(container.dispose);
  return container;
}

class _AnchorHarness extends StatefulWidget {
  const _AnchorHarness();

  @override
  State<_AnchorHarness> createState() => _AnchorHarnessState();
}

class _AnchorHarnessState extends State<_AnchorHarness> {
  double keyboardInset = 0;

  @override
  Widget build(BuildContext context) {
    const viewport = Size(400, 800);
    final placement = NotificationBallPlacement.resolve(
      viewport: Offset.zero & viewport,
      safeInsets: const EdgeInsets.only(bottom: 16),
      keyboardInset: keyboardInset,
      ballSize: 56,
      breathingRoom: 12,
      preferredLeft: false,
      preferredTop: 600,
      obstacles: const [],
    );
    return Stack(children: [
      Positioned(
        key: const ValueKey('ball-anchor'),
        top: placement.top,
        right: 16,
        width: 56,
        height: 56,
        child: const ColoredBox(color: Colors.blue),
      ),
      Positioned(
        left: 8,
        top: 8,
        child: TextButton(
          onPressed: () => setState(
            () => keyboardInset = keyboardInset == 0 ? 300 : 0,
          ),
          child: const Text('toggle keyboard'),
        ),
      ),
    ]);
  }
}

void main() {
  test('docking preserves safe margins on both sides', () {
    const viewport = Size(400, 800);
    const safeInsets =
        EdgeInsets.only(left: 24, right: 32, top: 20, bottom: 16);
    for (final dockLeft in [true, false]) {
      final placement = NotificationBallPlacement.resolve(
        viewport: Offset.zero & viewport,
        safeInsets: safeInsets,
        keyboardInset: 0,
        ballSize: 56,
        breathingRoom: 12,
        preferredLeft: dockLeft,
        preferredTop: 620,
        obstacles: const [],
      );
      expect(placement.left, dockLeft);
      final left = placement.left
          ? safeInsets.left + 16
          : viewport.width - safeInsets.right - 16 - 56;
      expect(left, greaterThanOrEqualTo(safeInsets.left));
      expect(left + 56, lessThanOrEqualTo(viewport.width - safeInsets.right));
      expect(placement.top, greaterThanOrEqualTo(safeInsets.top + 8));
      expect(
        placement.top + 56,
        lessThanOrEqualTo(viewport.height - safeInsets.bottom - 8),
      );
    }
  });

  testWidgets('measures and removes a registered floating action button',
      (tester) async {
    final registry = NotificationAvoidanceRegistry.instance;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          floatingActionButton: const NotificationAvoidanceObstacle(
            child: FloatingActionButton(onPressed: null),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(registry.obstacles, hasLength(1));
    expect(
      registry.obstacles.single,
      tester.getRect(find.byType(FloatingActionButton)),
    );
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();
    expect(registry.obstacles, isEmpty);
  });

  testWidgets('keyboard clamping restores the saved vertical anchor',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: _AnchorHarness()));
    final anchor = find.byKey(const ValueKey('ball-anchor'));
    expect(tester.getTopLeft(anchor).dy, 600);
    await tester.tap(find.text('toggle keyboard'));
    await tester.pump();
    expect(tester.getTopLeft(anchor).dy, 436);
    await tester.tap(find.text('toggle keyboard'));
    await tester.pump();
    expect(tester.getTopLeft(anchor).dy, 600);
  });

  testWidgets('avoidance drag without user movement preserves saved anchor',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await container.read(notificationInboxProvider.notifier).add(_payload());
    container.read(notificationAnnouncementProvider.notifier).state++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));

    final ball = find.byKey(const ValueKey('notification-ball-reception'));
    expect(ball, findsOneWidget);
    final originalRect = tester.getRect(ball);
    final obstacleKey = Object();
    NotificationAvoidanceRegistry.instance.report(obstacleKey, originalRect);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final avoidedRect = tester.getRect(ball);
    expect(avoidedRect.top, isNot(originalRect.top));

    final gesture = await tester.startGesture(tester.getCenter(ball));
    await gesture.cancel();
    await tester.pump(const Duration(milliseconds: 300));
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getDouble('in_app_notification_ball_y'), .72);
    NotificationAvoidanceRegistry.instance.report(obstacleKey, null);
    await tester.pump();
  });

  testWidgets('ball softens after idle and wakes on pointer interaction',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await container.read(notificationInboxProvider.notifier).add(_payload());
    await tester.pump();

    final normalColor = _ballShellColor(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 250));
    expect(_ballShellColor(tester), isNot(normalColor));

    final ball = find.byKey(const ValueKey('notification-ball-reception'));
    final gesture = await tester.startGesture(tester.getCenter(ball));
    await tester.pump();
    expect(_ballShellColor(tester), normalColor);
    await gesture.cancel();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 250));
    expect(_ballShellColor(tester), isNot(normalColor));
  });

  testWidgets('error notification does not soften while idle', (tester) async {
    final container = await _pumpOverlay(tester);
    await container
        .read(notificationInboxProvider.notifier)
        .add(_failurePayload());
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));

    final colorScheme =
        Theme.of(tester.element(find.byType(MaterialApp))).colorScheme;
    expect(_ballShellColor(tester), colorScheme.primaryContainer);
  });

  testWidgets('re-enabled notifications resume the idle timer', (tester) async {
    final container = await _pumpOverlay(tester);
    container.read(inAppNotificationsEnabledProvider.notifier).state = true;
    await tester.pump();
    await container.read(notificationInboxProvider.notifier).add(_payload());
    await tester.pump();
    container.read(inAppNotificationsEnabledProvider.notifier).state = false;
    await tester.pump();
    expect(find.byKey(const ValueKey('notification-ball-shell')), findsNothing);

    container.read(inAppNotificationsEnabledProvider.notifier).state = true;
    await tester.pump();
    expect(
        find.byKey(const ValueKey('notification-ball-shell')), findsOneWidget);
    final awakeColor = _ballShellColor(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 250));
    expect(_ballShellColor(tester), isNot(awakeColor));
  });

  testWidgets('focus and hover wake the ball, then release after reopen',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await container.read(notificationInboxProvider.notifier).add(_payload());
    await tester.pump();
    final focusable = tester.widget<Focus>(
      find.byKey(const ValueKey('notification-ball-focus')),
    );
    focusable.focusNode!.requestFocus();
    await tester.pump();
    expect(focusable.focusNode!.hasFocus, isTrue);
    final focusedShell = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('notification-ball-shell')),
    );
    final focusedBorder =
        (focusedShell.decoration as BoxDecoration).border! as Border;
    expect(focusedBorder.top.width, 2);
    final normalColor = _ballShellColor(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(_ballShellColor(tester), normalColor);

    final ball = find.byKey(const ValueKey('notification-ball-reception'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(ball));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsOneWidget,
    );
    await mouse.moveTo(Offset.zero);
    await mouse.removePointer();
    await tester.pump();
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(
        find.byKey(const ValueKey('notification-ball-shell')), findsOneWidget);
    final awakeColor = _ballShellColor(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 250));
    expect(_ballShellColor(tester), isNot(awakeColor));

    final reopenedFocus = tester.widget<Focus>(
      find.byKey(const ValueKey('notification-ball-focus')),
    );
    reopenedFocus.focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsOneWidget,
    );
  });
}
