import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/notification_feedback_lab_page.dart';
import 'package:stroom/pages/notification_settings_page.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/widgets/island_feedback.dart';
import 'package:stroom/widgets/notification_flow_overlay.dart';

Finder keyed(String name) => find.byKey(ValueKey(name));

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
  // Complete the measured banner morph without advancing past island dwell.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
  });
  testWidgets('formal burst and progress stay in the lab', (tester) async {
    final outer = ProviderContainer();
    addTearDown(outer.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: outer,
        child: const MaterialApp(home: NotificationFeedbackLabPage())));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    final lab = ProviderScope.containerOf(
        tester.element(find.byType(NotificationFlowOverlay)),
        listen: false);
    expect(lab, isNot(same(outer)));
    expect(keyed('notification-ball-progress-ring'), findsOneWidget);
    final ball = keyed('notification-ball-shell');
    await tap(tester, find.text('Narrow preview'));
    final drag = await tester.startGesture(tester.getCenter(ball));
    await drag.moveBy(const Offset(-24, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await drag.moveBy(const Offset(-190, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.getCenter(ball).dx,
        lessThan(tester.getCenter(find.byType(NotificationFlowOverlay)).dx));
    await tap(tester, find.text('Narrow preview'));
    await tester.pumpAndSettle();
    await tap(tester, ball);
    expect(find.textContaining('34%'), findsOneWidget);
    expect(find.textContaining('78%'), findsOneWidget);
    await tap(tester, find.byIcon(Icons.keyboard_arrow_up));
    await tap(tester, find.text('Two actions'));
    await tap(tester, find.text('Burst of 3'));
    await tap(tester, keyed('show-notification-overlay'));
    expect(lab.read(notificationInboxProvider), hasLength(3));
    expect(outer.read(notificationInboxProvider), isEmpty);
    expect(outer.read(notificationAnnouncementProvider), 0);
    expect(keyed('notification-island-surface'), findsOneWidget);
    expect(tester.getBottomLeft(keyed('notification-island-surface')).dy,
        lessThan(tester.getTopLeft(find.text('Notification lab')).dy));
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    await tap(tester, ball);
    expect(keyed('notification-banner-panel'), findsOneWidget);
    await tap(tester, find.text('Retry').first);
    expect(keyed('preview-action-result'), findsOneWidget);
    final id = lab.read(notificationInboxProvider).first.identityKey;
    await tap(tester, keyed('notification-read-$id'));
    expect(lab.read(notificationInboxProvider), hasLength(2));
    await tap(tester, find.byIcon(Icons.keyboard_arrow_up));
    await tap(tester, keyed('handoff-progress'));
    expect(lab.read(notificationInboxProvider), hasLength(3));
    await tap(tester, find.byTooltip('Reset controls'));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(outer.read(notificationInboxProvider), isEmpty);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  testWidgets('scaled RTL custom feedback never occupies the root navigator',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
        navigatorKey: root,
        home: const Directionality(
            textDirection: TextDirection.rtl,
            child: NotificationFeedbackLabPage())));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Large text'));
    await tap(tester, find.text('Narrow preview'));
    await tap(tester, find.text('Dark preview'));
    await tap(tester, find.text('Custom icon'));
    await tap(tester, find.text('Two actions'));
    await tap(tester, keyed('show-feedback'));
    expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
    expect(IslandFeedback.isShowing(root.currentState), isFalse);
    await tap(tester, find.text('Undo'));
    expect(keyed('preview-action-result'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(IslandFeedback.isShowing(root.currentState), isFalse);
  });

  testWidgets('notification settings expose the lab only in debug',
      (tester) async {
    final root = GlobalKey<NavigatorState>();
    final outer = ProviderContainer();
    addTearDown(outer.dispose);
    await outer.read(notificationInboxProvider.notifier).add(
        const NotificationPayload(
            eventId: 'outer',
            taskId: 'outer',
            title: 'Outside the lab',
            type: NotificationType.taskCompleted,
            typeLabel: 'ASR'));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: outer,
      child: MaterialApp(
        navigatorKey: root,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (_, child) => Stack(fit: StackFit.expand, children: [
          child!,
          NotificationFlowOverlay(navigatorKey: root),
        ]),
        home: const NotificationSettingsPage(),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final entry = keyed('notification-feedback-lab-entry');
    for (var i = 0; i < 20 && entry.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -180));
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(entry, kDebugMode ? findsOneWidget : findsNothing);
    if (!kDebugMode) return;
    final ball = keyed('notification-ball-shell');
    expect(ball, findsOneWidget);
    await tap(tester, entry);
    expect(ball, findsOneWidget);
    await tap(tester, ball);
    expect(find.textContaining('34%'), findsOneWidget);
    expect(find.text('Outside the lab'), findsNothing);
    await tap(tester, find.byIcon(Icons.keyboard_arrow_up));
    expect(find.byType(NotificationFeedbackLabPage), findsOneWidget);
    outer.read(notificationAnnouncementProvider.notifier).state++;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(keyed('notification-island-surface'), findsNothing);
    await tap(tester, find.byType(BackButton).last);
    expect(find.byType(NotificationFeedbackLabPage), findsNothing);
    expect(keyed('notification-island-surface'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(ball, findsOneWidget);
    expect(outer.read(notificationInboxProvider).single.eventId, 'outer');
  });
}
