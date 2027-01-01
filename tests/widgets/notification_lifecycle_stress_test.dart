import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/widgets/notification_flow_overlay.dart';

NotificationPayload _payload(int index) => NotificationPayload(
      eventId: 'lifecycle-stress:$index',
      taskId: 'lifecycle-stress:$index',
      type: NotificationType.taskCompleted,
      title: 'Lifecycle result $index',
      typeLabel: 'Task',
      createdAt: DateTime.utc(2026, 2, 1).add(Duration(seconds: index)),
    );

Future<ProviderContainer> _mountOverlay(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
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
        home: const Scaffold(body: Center(child: Text('Lifecycle test'))),
      ),
    ),
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _announce(
  WidgetTester tester,
  ProviderContainer container,
  NotificationPayload payload,
) async {
  await container.read(notificationInboxProvider.notifier).add(payload);
  container.read(notificationAnnouncementProvider.notifier).state++;
  await tester.pump();
}

void main() {
  testWidgets('drains a 100-event burst and tears down cleanly',
      (tester) async {
    final container = await _mountOverlay(tester);
    final inbox = container.read(notificationInboxProvider.notifier);

    for (var index = 0; index < 100; index++) {
      await inbox.add(_payload(index));
    }
    container.read(notificationAnnouncementProvider.notifier).state++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    expect(container.read(notificationInboxProvider), hasLength(100));
    expect(find.text('100'), findsOneWidget);
    expect(tester.takeException(), isNull);

    container.read(notificationBannerRequestProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsOneWidget,
    );
    expect(find.text('Lifecycle result 99'), findsOneWidget);
    expect(container.read(notificationInboxProvider), hasLength(100));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('repeated background cycles do not expire the island', (
    tester,
  ) async {
    final container = await _mountOverlay(tester);
    await _announce(tester, container, _payload(1));
    await tester.pump(const Duration(milliseconds: 700));

    for (var cycle = 0; cycle < 12; cycle++) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Lifecycle result 1'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Lifecycle result 1'), findsOneWidget);
    }

    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Lifecycle result 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
