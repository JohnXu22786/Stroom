import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/providers/long_running_progress_provider.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/widgets/notification_flow_overlay.dart';

Future<ProviderContainer> _pumpProgressOverlay(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  bool notificationsEnabled = true,
  bool progressBeforeMount = false,
}) async {
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({});
  // ignore: invalid_use_of_visible_for_testing_member
  NotificationService().resetNotificationSettingQueueForTesting();
  final container = ProviderContainer();
  if (progressBeforeMount) {
    await container
        .read(inAppNotificationsEnabledProvider.notifier)
        .setEnabled(notificationsEnabled);
    container.read(longRunningProgressNotifierProvider.notifier).startAsr(
          'transcription',
          startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
        );
  }
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: brightness,
          ),
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child ?? const SizedBox.shrink(),
              NotificationFlowOverlay(navigatorKey: navigatorKey),
            ],
          ),
        ),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    ),
  );
  if (!progressBeforeMount) {
    await container
        .read(inAppNotificationsEnabledProvider.notifier)
        .setEnabled(notificationsEnabled);
  }
  await tester.pump();
  addTearDown(container.dispose);
  return container;
}

void main() {
  testWidgets('progress alone uses a ring and exits when the operation ends', (
    tester,
  ) async {
    final container = await _pumpProgressOverlay(tester);
    final notifier =
        container.read(longRunningProgressNotifierProvider.notifier);
    notifier.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    notifier.setPhase('transcription', LongRunningOperationPhase.uploading,
        progress: .4);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey('notification-ball-reception')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('notification-ball-badge')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('notification-ball-shell')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-banner-panel')),
        findsOneWidget);
    expect(find.textContaining('Audio Transcription'), findsOneWidget);
    expect(find.byIcon(Icons.mic_none), findsOneWidget);
    expect(find.textContaining('40%'), findsOneWidget);
    expect(find.text('Mark all read'), findsNothing);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('notification-banner-panel')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('notification-ball-shell')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-banner-panel')),
        findsOneWidget);
    notifier.finish('transcription');
    await tester.pump();
    expect(find.byKey(const ValueKey('notification-banner-panel')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('notification-progress-transcription')),
        findsOneWidget);
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('notification-banner-panel')), findsNothing);
    expect(
        find.byKey(const ValueKey('notification-banner-panel')), findsNothing);
    expect(find.byKey(const ValueKey('notification-ball-reception')),
        findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('active progress coexists with the unread count', (tester) async {
    final container = await _pumpProgressOverlay(tester);
    final notifier =
        container.read(longRunningProgressNotifierProvider.notifier);
    notifier.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    notifier.setPhase('transcription', LongRunningOperationPhase.processing,
        progress: .2);
    notifier.startAsr(
      'transcription-2',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    notifier.setPhase('transcription-2', LongRunningOperationPhase.receiving,
        progress: .8);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 250));
    await container.read(notificationInboxProvider.notifier).add(
          NotificationPayload(
            eventId: 'task:1',
            taskId: 'task',
            type: NotificationType.taskCompleted,
            title: 'Task result',
            typeLabel: 'OCR',
            createdAt: DateTime.utc(2026),
          ),
        );
    await tester.pump();

    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    final ringPaint = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byKey(const ValueKey('notification-ball-progress-ring')),
        matching: find.byType(CustomPaint),
      ),
    );
    expect((ringPaint.painter as dynamic).progress, .8);
    expect(
        find.byKey(const ValueKey('notification-ball-badge')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('notification-ball-shell')));
    await tester.pumpAndSettle();
    expect(find.text('Task result'), findsOneWidget);
    expect(find.textContaining('20%'), findsOneWidget);
    expect(find.textContaining('80%'), findsOneWidget);
    await container.read(notificationInboxProvider.notifier).markAllRead();
    await tester.pump();
    expect(find.text('Task result'), findsNothing);
    expect(find.textContaining('20%'), findsOneWidget);
    expect(find.textContaining('80%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unread badge animates independently over a progress ring', (
    tester,
  ) async {
    final container = await _pumpProgressOverlay(tester);
    final progress =
        container.read(longRunningProgressNotifierProvider.notifier);
    progress.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    progress.setPhase(
      'transcription',
      LongRunningOperationPhase.processing,
      progress: .4,
    );
    await tester.pump(const Duration(milliseconds: 250));
    await container.read(notificationInboxProvider.notifier).add(
          NotificationPayload(
            eventId: 'task:badge-animation',
            taskId: 'task',
            type: NotificationType.taskCompleted,
            title: 'Task result',
            typeLabel: 'OCR',
            createdAt: DateTime.utc(2026),
          ),
        );
    await tester.pump();

    final badge = find.byKey(const ValueKey('notification-ball-badge'));
    final badgeScale = tester.widget<Transform>(
      find.byKey(const ValueKey('notification-ball-badge-scale')),
    );
    expect(badgeScale.transform.storage[0], lessThan(1));
    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    await tester.pump(const Duration(milliseconds: 220));
    expect(
      tester
          .widget<Transform>(
            find.byKey(const ValueKey('notification-ball-badge-scale')),
          )
          .transform
          .storage[0],
      closeTo(1, .0001),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('formal notification reception keeps the live progress ring',
      (tester) async {
    final container = await _pumpProgressOverlay(tester);
    final progress =
        container.read(longRunningProgressNotifierProvider.notifier);
    progress.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    progress.startAsr(
      'transcription-2',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await container.read(notificationInboxProvider.notifier).add(
          NotificationPayload(
            eventId: 'task:1',
            taskId: 'task',
            type: NotificationType.taskCompleted,
            title: 'Task result',
            typeLabel: 'OCR',
            createdAt: DateTime.utc(2026),
          ),
        );
    container.read(notificationAnnouncementProvider.notifier).state++;
    await tester.pump();

    expect(find.byKey(const ValueKey('notification-island-surface')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    final ring = find.byKey(
      const ValueKey('notification-ball-progress-ring'),
    );
    final paint = find.descendant(of: ring, matching: find.byType(CustomPaint));
    void expectVisibleRing() {
      expect(tester.getSize(paint).shortestSide, greaterThanOrEqualTo(48));
      expect(tester.getRect(paint), tester.getRect(ring));
    }

    expectVisibleRing();
    final ringRect = tester.getRect(ring);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 350));

    final anticipationShell = tester.widget<Transform>(
      find.byKey(
        const ValueKey('notification-ball-anticipation-shell'),
      ),
    );
    expect(anticipationShell.transform.getMaxScaleOnAxis(), greaterThan(1));
    expect(tester.getRect(ring), ringRect);
    expectVisibleRing();
    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('notification-flight-shell-opacity')),
          )
          .opacity,
      0,
      reason: 'The arriving glyph must not obscure the task icon and ring.',
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('notification-flight-shell-opacity')),
          )
          .opacity,
      lessThan(.5),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(ring, findsOneWidget);
    expectVisibleRing();
    expect(find.byKey(const ValueKey('notification-ball-reception')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('notification-ball-task-count')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('notification-ball-badge')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('progress handoff restores the latest task icon after status', (
    tester,
  ) async {
    final container = await _pumpProgressOverlay(tester);
    final progress =
        container.read(longRunningProgressNotifierProvider.notifier);
    progress.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    progress.setPhase(
      'transcription',
      LongRunningOperationPhase.processing,
      progress: .4,
    );
    await tester.pump(const Duration(milliseconds: 250));
    await container.read(notificationInboxProvider.notifier).add(
          NotificationPayload(
            eventId: 'task:restore-progress-icon',
            taskId: 'task',
            type: NotificationType.taskCompleted,
            title: 'Task result',
            typeLabel: 'OCR',
            createdAt: DateTime.utc(2026),
          ),
        );
    container.read(notificationAnnouncementProvider.notifier).state++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 1050));
    expect(
        find.byKey(const ValueKey('notification-ball-status')), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active), findsNothing);
    expect(find.byIcon(Icons.mic_none), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byIcon(Icons.mic_none), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('changing progress task fades from its visible ring value', (
    tester,
  ) async {
    final container = await _pumpProgressOverlay(tester);
    final progress =
        container.read(longRunningProgressNotifierProvider.notifier);
    progress.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    progress.setPhase(
      'transcription',
      LongRunningOperationPhase.processing,
      progress: .85,
    );
    await tester.pump(const Duration(milliseconds: 250));

    progress.finish('transcription');
    progress.startAsr(
      'transcription-next',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    progress.setPhase(
      'transcription-next',
      LongRunningOperationPhase.processing,
      progress: .3,
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 30));

    final ring = find.byKey(
      const ValueKey('notification-ball-progress-ring'),
    );
    final painters = tester.widgetList<CustomPaint>(
      find.descendant(of: ring, matching: find.byType(CustomPaint)),
    );
    final values = painters
        .map((paint) => (paint.painter as dynamic).progress as double?)
        .toList();
    expect(values, contains(.3));
    expect(values, contains(.85));
    await tester.pump(const Duration(milliseconds: 150));
    final settled = tester.widgetList<CustomPaint>(
      find.descendant(of: ring, matching: find.byType(CustomPaint)),
    );
    expect((settled.single.painter as dynamic).progress, .3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown progress keeps a static ring in dark reduced motion', (
    tester,
  ) async {
    final container = await _pumpProgressOverlay(
      tester,
      brightness: Brightness.dark,
      disableAnimations: true,
    );
    final notifier =
        container.read(longRunningProgressNotifierProvider.notifier);
    notifier.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    notifier.setPhase('transcription', LongRunningOperationPhase.processing);
    await tester.pump(const Duration(milliseconds: 250));

    final ring = find.byKey(const ValueKey('notification-ball-progress-ring'));
    expect(ring, findsOneWidget);
    final customPaint = tester.widget<CustomPaint>(
      find.descendant(of: ring, matching: find.byType(CustomPaint)),
    );
    expect((customPaint.painter as dynamic).progress, isNull);
    expect((customPaint.painter as dynamic).color,
        Theme.of(tester.element(ring)).colorScheme.onPrimaryContainer);
    expect(find.textContaining('%'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'disabled notifications hide progress and restore it when enabled',
      (tester) async {
    final container = await _pumpProgressOverlay(
      tester,
      notificationsEnabled: false,
    );
    final notifier =
        container.read(longRunningProgressNotifierProvider.notifier);
    notifier.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsNothing);

    await container
        .read(inAppNotificationsEnabledProvider.notifier)
        .setEnabled(true);
    await tester.pump();
    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an active operation before overlay mount restores the ball',
      (tester) async {
    await _pumpProgressOverlay(tester, progressBeforeMount: true);
    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing preview returns to active progress', (tester) async {
    final container = await _pumpProgressOverlay(tester);
    container.read(longRunningProgressNotifierProvider.notifier).startAsr(
          'transcription',
          startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
        );
    await tester.pump(const Duration(milliseconds: 250));
    container.read(notificationPreviewProvider.notifier).state = true;
    await tester.pump();
    container.read(notificationPreviewProvider.notifier).state = false;
    await tester.pump();

    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('progress-only banner collapse honors reduced motion',
      (tester) async {
    final container = await _pumpProgressOverlay(
      tester,
      disableAnimations: true,
    );
    container.read(longRunningProgressNotifierProvider.notifier).startAsr(
          'transcription',
          startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
        );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('notification-ball-shell')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('notification-banner-panel')), findsNothing);
    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('progress-only ball exit fades the complete shell',
      (tester) async {
    final container = await _pumpProgressOverlay(tester);
    final notifier =
        container.read(longRunningProgressNotifierProvider.notifier);
    notifier.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 250));
    notifier.finish('transcription');
    await tester.pump();

    final shell = find.byKey(const ValueKey('notification-ball-shell'));
    expect(shell, findsOneWidget);
    final opacity = tester.widget<AnimatedOpacity>(
      find.ancestor(of: shell, matching: find.byType(AnimatedOpacity)).first,
    );
    expect(opacity.opacity, 0);
    await tester.pumpAndSettle();
    expect(shell, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new progress update during exit keeps the live ball',
      (tester) async {
    final container = await _pumpProgressOverlay(tester);
    final notifier =
        container.read(longRunningProgressNotifierProvider.notifier);
    notifier.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 250));

    notifier.finish('transcription');
    await tester.pump(const Duration(milliseconds: 100));
    notifier.startAsr(
      'transcription-next',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    notifier.setPhase(
      'transcription-next',
      LongRunningOperationPhase.processing,
      progress: .4,
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(
        find.byKey(const ValueKey('notification-ball-shell')), findsOneWidget);
    expect(find.byKey(const ValueKey('notification-ball-progress-ring')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('multiple active tasks show a separate bounded task count',
      (tester) async {
    final container = await _pumpProgressOverlay(tester);
    final notifier =
        container.read(longRunningProgressNotifierProvider.notifier);
    for (var index = 0; index < 102; index++) {
      notifier.startAsr(
        'transcription-$index',
        startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
      );
    }
    await tester.pump(const Duration(milliseconds: 250));

    final semantics = tester.ensureSemantics();
    expect(find.byKey(const ValueKey('notification-ball-task-count')),
        findsOneWidget);
    expect(find.text('99+'), findsOneWidget);
    expect(
      tester
          .getSemantics(
            find.byKey(const ValueKey('notification-ball-task-count')),
          )
          .label,
      '102 active tasks',
    );
    expect(find.byKey(const ValueKey('notification-ball-badge')), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('active task count rolls to the newest task total',
      (tester) async {
    final container = await _pumpProgressOverlay(tester);
    final progress =
        container.read(longRunningProgressNotifierProvider.notifier);
    final startedAt = DateTime.now().subtract(const Duration(seconds: 3));
    progress.startAsr('first', startedAt: startedAt);
    progress.startAsr('second', startedAt: startedAt);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('2'), findsOneWidget);

    progress.startAsr('third', startedAt: startedAt);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('2'), findsNothing);
    expect(find.text('3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new progress interrupts the progress-only banner collapse',
      (tester) async {
    final container = await _pumpProgressOverlay(tester);
    final notifier =
        container.read(longRunningProgressNotifierProvider.notifier);
    notifier.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('notification-ball-shell')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pump(const Duration(milliseconds: 100));

    notifier.startAsr(
      'transcription-2',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('notification-banner-panel')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('notification-progress-transcription-2')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('progress samples do not cancel a progress-only banner collapse',
      (tester) async {
    final container = await _pumpProgressOverlay(tester);
    final notifier =
        container.read(longRunningProgressNotifierProvider.notifier);
    notifier.startAsr(
      'transcription',
      startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('notification-ball-shell')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));

    for (var sample = 0; sample < 7; sample++) {
      notifier.setPhase(
        'transcription',
        LongRunningOperationPhase.uploading,
        progress: .3 + sample * .05,
      );
      await tester.pump(const Duration(milliseconds: 233));
    }

    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('notification-ball-progress-ring')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('notification handoff in $brightness leaves no idle timer',
        (tester) async {
      final container =
          await _pumpProgressOverlay(tester, brightness: brightness);
      final notifier =
          container.read(longRunningProgressNotifierProvider.notifier);
      notifier.startAsr(
        'demo',
        startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
      );
      await tester.pump(const Duration(milliseconds: 250));
      notifier.finish('demo');
      final adding = container.read(notificationInboxProvider.notifier).add(
            NotificationPayload(
              eventId: 'demo:success',
              taskId: 'demo',
              type: NotificationType.taskCompleted,
              title: 'Transcription complete',
              typeLabel: 'ASR',
              createdAt: DateTime.utc(2026),
            ),
          );
      container.read(notificationAnnouncementProvider.notifier).state++;
      await adding;
      await tester.pump();
      expect(container.read(notificationInboxProvider), hasLength(1));
      await tester.pump(const Duration(milliseconds: 5100));
      expect(find.byKey(const ValueKey('notification-ball-badge')),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
}
