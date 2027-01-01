import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/catcatch/models/catcatch_task.dart' as catcatch;
import 'package:stroom/catcatch/providers/catcatch_provider.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/task_provider.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/feedback/motion.dart';
import 'package:stroom/feedback/notice.dart';
import 'package:stroom/widgets/notification_flow_overlay.dart';
import 'package:stroom/widgets/island_feedback.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';

NotificationPayload _payload(String eventId, String title,
        {NotificationType type = NotificationType.taskCompleted,
        NotificationSource source = NotificationSource.backgroundTask,
        String typeLabel = 'OCR',
        NotificationTaskKind? taskKind = NotificationTaskKind.ocr,
        List<NotificationActionMetadata>? actions,
        String? body,
        String? motionId}) =>
    NotificationPayload(
      eventId: eventId,
      source: source,
      taskKind: taskKind,
      taskId: eventId.split(':').first,
      type: type,
      title: title,
      body: body,
      actions: actions,
      motionId: motionId,
      typeLabel: typeLabel,
      createdAt: DateTime.utc(2026, 2, 1),
    );

class _TrackingCatCatchNotifier extends CatCatchNotifier {
  _TrackingCatCatchNotifier(super.ref);

  String? retriedGroupId;

  @override
  void retryFailedGroupTasks(String parentId) {
    retriedGroupId = parentId;
  }
}

double _ballStatusProgress(WidgetTester tester) {
  final painter = tester
      .widget<CustomPaint>(
          find.byKey(const ValueKey('notification-ball-status')))
      .painter as dynamic;
  return painter.progress as double;
}

Future<ProviderContainer> _pumpOverlay(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  Size? viewport,
  double textScale = 1,
  bool disableAnimations = false,
  bool withAppBar = false,
  double safeTop = 0,
  TextDirection textDirection = TextDirection.ltr,
  VoidCallback? onBackgroundTap,
  ProviderContainer? providerContainer,
  bool ballOnLeft = false,
  Future<bool> Function(NotificationPayload payload)? onShareNotification,
}) async {
  if (viewport != null) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = viewport;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  NotificationService().resetNotificationSettingQueueForTesting();
  SharedPreferences.setMockInitialValues({
    'in_app_notification_ball_left': ballOnLeft,
  });
  final container = providerContainer ?? ProviderContainer();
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
            padding: EdgeInsets.only(top: safeTop),
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: Directionality(
            textDirection: textDirection,
            child: Stack(
              fit: StackFit.expand,
              children: [
                child ?? const SizedBox.shrink(),
                NotificationFlowOverlay(
                  navigatorKey: navigatorKey,
                  onShareNotification: onShareNotification,
                ),
              ],
            ),
          ),
        ),
        home: Scaffold(
          appBar: withAppBar ? AppBar(title: const Text('Task list')) : null,
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onBackgroundTap,
            child: const Center(child: Text('Task list')),
          ),
        ),
      ),
    ),
  );
  addTearDown(container.dispose);
  return container;
}

class _FixedCompletedTaskNotifier extends BackgroundTaskNotifier {
  _FixedCompletedTaskNotifier({
    required String taskId,
    required String outputPath,
  }) {
    state = [
      BackgroundTask(
        id: taskId,
        type: BackgroundTaskType.ocr,
        title: 'OCR output',
        status: TaskStatus.completed,
        downloadedFilePath: outputPath,
      ),
    ];
  }
}

Future<void> _announce(
  WidgetTester tester,
  ProviderContainer container,
  NotificationPayload payload, {
  DateTime? receivedAt,
}) async {
  await container.read(notificationInboxProvider.notifier).add(payload);
  container.read(notificationAnnouncementPayloadProvider.notifier).state =
      NotificationAnnouncement(
    payload: payload,
    receivedAt: receivedAt ?? DateTime.now(),
  );
  container.read(notificationAnnouncementProvider.notifier).state++;
  await tester.pump();
}

Future<void> _waitForIsland(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _waitForBall(WidgetTester tester) async {
  await _waitForIsland(tester);
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

void main() {
  testWidgets('a burst of formal events remains readable and actionable', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester, disableAnimations: true);
    final inbox = container.read(notificationInboxProvider.notifier);
    for (var index = 0; index < 20; index++) {
      await inbox.add(_payload('burst-$index:1', 'Task result $index'));
    }
    container.read(notificationAnnouncementProvider.notifier).state++;
    await tester.pumpAndSettle();

    expect(container.read(notificationInboxProvider), hasLength(20));
    expect(find.text('20'), findsOneWidget);
    expect(tester.takeException(), isNull);

    container.read(notificationBannerRequestProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsOneWidget,
    );
    expect(find.text('Task result 19'), findsOneWidget);
    expect(find.text('Mark all read'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('local feedback replaces the formal island temporarily', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('feedback:1', 'Formal task completed'),
    );
    expect(
      find.byKey(const ValueKey('notification-island-surface')),
      findsOneWidget,
    );

    IslandFeedback.showText(
      tester.element(find.text('Task list')),
      'Image imported',
      duration: const Duration(milliseconds: 400),
    );
    await tester.pump();
    expect(find.text('Image imported'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notification-island-surface')),
      findsNothing,
    );
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('Formal task completed'), findsOneWidget);
  });

  testWidgets('feedback preserves the floating notification ball', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('feedback-ball:1', 'Formal task completed'),
    );
    await _waitForBall(tester);
    IslandFeedback.showText(
      tester.element(find.text('Task list')),
      'Local confirmation',
    );
    await tester.pump();
    expect(find.text('Local confirmation'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notification-ball-reception')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('notification-ball-reception')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsOneWidget,
    );
    expect(find.text('Local confirmation'), findsNothing);
  });

  testWidgets('dragging the ball defers feedback and preserves its dwell', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('feedback-drag-ball:1', 'Formal task completed'),
    );
    await _waitForBall(tester);
    IslandFeedback.showText(
      tester.element(find.text('Task list')),
      'Drag paused feedback',
      duration: const Duration(seconds: 2),
    );
    await tester.pump();
    expect(find.text('Drag paused feedback'), findsOneWidget);

    final ball = find.byKey(const ValueKey('notification-ball-reception'));
    final start = tester.getCenter(ball);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(25, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Drag paused feedback'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('Drag paused feedback'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Drag paused feedback'), findsOneWidget);
  });

  testWidgets('empty ball drags do not leave feedback deferred', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('feedback-empty-drag:1', 'Formal task completed'),
    );
    await _waitForBall(tester);

    final ball = find.byKey(const ValueKey('notification-ball-reception'));
    final gesture = await tester.startGesture(tester.getCenter(ball));
    await gesture.moveBy(const Offset(25, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();

    IslandFeedback.showText(
      tester.element(find.text('Task list')),
      'Feedback after empty drag',
    );
    await tester.pump();
    expect(find.text('Feedback after empty drag'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('attached feedback coalesces unkeyed routine messages', (
    tester,
  ) async {
    await _pumpOverlay(tester, disableAnimations: true);
    final context = tester.element(find.text('Task list'));
    IslandFeedback.showText(
      context,
      'First confirmation',
      duration: const Duration(milliseconds: 100),
    );
    IslandFeedback.showText(
      context,
      'Latest confirmation',
      duration: const Duration(seconds: 1),
    );
    await tester.pump();
    expect(find.text('Latest confirmation'), findsOneWidget);
    expect(find.text('First confirmation'), findsNothing);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Latest confirmation'), findsOneWidget);
  });

  testWidgets('errors remove interrupted routine feedback and preserve actions',
      (
    tester,
  ) async {
    await _pumpOverlay(tester, disableAnimations: true);
    final context = tester.element(find.text('Task list'));
    var actionCalls = 0;
    IslandFeedback.showText(
      context,
      'Routine confirmation',
      duration: const Duration(seconds: 10),
    );
    IslandFeedback.showText(
      context,
      'Import failed',
      kind: IslandFeedbackKind.error,
      duration: const Duration(milliseconds: 100),
    );
    IslandFeedback.showText(
      context,
      'Undo import',
      actionLabel: 'Undo',
      onAction: () => actionCalls++,
    );
    await tester.pump();
    expect(find.text('Import failed'), findsOneWidget);
    expect(find.text('Routine confirmation'), findsNothing);

    await tester.pump(const Duration(milliseconds: 101));
    expect(find.text('Undo import'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(actionCalls, 1);
    expect(find.text('Routine confirmation'), findsNothing);
  });

  testWidgets('feedback waits while the formal banner is expanded', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('feedback-banner:1', 'Formal task completed'),
    );
    await tester.tap(find.byKey(const ValueKey('notification-island-surface')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsOneWidget,
    );

    final context = tester.element(find.text('Task list'));
    IslandFeedback.showText(context, 'Wait for collapse');
    await tester.pump();
    expect(find.text('Wait for collapse'), findsNothing);
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Wait for collapse'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Wait for collapse'), findsNothing);
  });

  testWidgets('deferred errors and actions survive routine expiry', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester, disableAnimations: true);
    await _announce(
      tester,
      container,
      _payload('feedback-protected-deferred:1', 'Formal task completed'),
    );
    await tester.tap(find.byKey(const ValueKey('notification-island-surface')));
    await tester.pumpAndSettle();
    var actionCalls = 0;
    final context = tester.element(find.text('Task list'));
    IslandFeedback.showText(
      context,
      'Old routine result',
      duration: const Duration(milliseconds: 50),
    );
    final error = IslandFeedback.showText(
      context,
      'Deferred import error',
      kind: IslandFeedbackKind.error,
      duration: const Duration(seconds: 30),
    );
    IslandFeedback.showText(
      context,
      'Undo deferred import',
      actionLabel: 'Undo',
      onAction: () => actionCalls++,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Deferred import error'), findsOneWidget);
    expect(find.text('Old routine result'), findsNothing);

    error.dismiss();
    await tester.pump();
    expect(find.text('Undo deferred import'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(actionCalls, 1);
    expect(find.text('Old routine result'), findsNothing);
  });

  testWidgets('deferred feedback resumes with its remaining dwell', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester, disableAnimations: true);
    await _announce(
      tester,
      container,
      _payload('feedback-remaining:1', 'Formal task completed'),
    );
    await _waitForIsland(tester);
    IslandFeedback.showText(
      tester.element(find.text('Task list')),
      'Remaining dwell',
      duration: const Duration(milliseconds: 500),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Remaining dwell'), findsOneWidget);

    container.read(notificationBannerRequestProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pump();
    expect(find.text('Remaining dwell'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Remaining dwell'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Remaining dwell'), findsNothing);
  });

  testWidgets('formal banner request pauses active feedback for its morph', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('feedback-morph:1', 'Formal task completed'),
    );
    final context = tester.element(find.text('Task list'));
    IslandFeedback.showText(
      context,
      'Temporary confirmation',
      duration: const Duration(seconds: 5),
    );
    await tester.pump();
    expect(find.text('Temporary confirmation'), findsOneWidget);

    container.read(notificationBannerRequestProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsOneWidget,
    );
    expect(find.text('Temporary confirmation'), findsNothing);
  });

  testWidgets('feedback waits for a formal notification flight to arrive', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('feedback-flight:1', 'Formal task completed'),
    );
    await _waitForIsland(tester);
    final start = tester.getCenter(find.text('Formal task completed'));
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    final target = Offset(size.width - 44, size.height * .72 + 28);
    await tester.timedDragFrom(
      start,
      target - start,
      const Duration(milliseconds: 450),
    );
    await tester.pump();

    IslandFeedback.showText(
      tester.element(find.text('Task list')),
      'After flight arrival',
    );
    await tester.pump();
    expect(find.text('After flight arrival'), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('After flight arrival'), findsOneWidget);
  });

  testWidgets('clearing the formal inbox releases deferred feedback', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('feedback-clear:1', 'Formal task completed'),
    );
    await tester.tap(find.byKey(const ValueKey('notification-island-surface')));
    await tester.pumpAndSettle();
    IslandFeedback.showText(
      tester.element(find.text('Task list')),
      'Released after clear',
    );
    await tester.pump();
    expect(find.text('Released after clear'), findsNothing);

    container.read(notificationInboxProvider.notifier).state = const [];
    await tester.pumpAndSettle();
    expect(find.text('Released after clear'), findsOneWidget);
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('island becomes a ball, opens the unread banner, and reads one', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('task-1:success:1', 'OCR ready'),
    );
    await tester.pumpAndSettle();
    expect(find.text('OCR ready'), findsOneWidget);

    await _waitForIsland(tester);
    expect(find.text('OCR ready'), findsOneWidget);
    await _waitForBall(tester);
    expect(find.text('OCR ready'), findsNothing);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_up), findsOneWidget);
    expect(find.text('OCR ready'), findsOneWidget);

    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    expect(container.read(notificationInboxProvider), isEmpty);
    expect(find.text('OCR ready'), findsNothing);
  });

  testWidgets('fresh island expands over the app bar title without moving it',
      (tester) async {
    final container = await _pumpOverlay(
      tester,
      viewport: const Size(320, 640),
      withAppBar: true,
      safeTop: 24,
    );
    final title = find.descendant(
      of: find.byType(AppBar),
      matching: find.text('Task list'),
    );
    final semantics = tester.ensureSemantics();
    final titleBefore = tester.getRect(title);
    await _announce(tester, container, _payload('entry-1:1', 'New result'));

    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('New result'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('New result')).label,
      contains('New result'),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final partial = tester.getRect(
      find.byKey(const ValueKey('notification-island-surface')),
    );
    expect(partial.width, greaterThan(30));
    expect(partial.width, lessThan(224));
    expect(partial.center.dy, closeTo(titleBefore.center.dy, 1));
    expect(tester.getRect(title), titleBefore);
    expect(find.text('New result'), findsOneWidget);
    final earlyStatus = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byKey(const ValueKey('notification-island-status')),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter as dynamic;
    expect(earlyStatus.progress, lessThan(1 / 1.3));

    await _announce(tester, container, _payload('entry-2:1', 'Second result'));
    await tester.pump(const Duration(milliseconds: 362));
    final complete = tester.getRect(
      find.byKey(const ValueKey('notification-island-surface')),
    );
    expect(complete.width, closeTo(224, 1));
    expect(complete.height, closeTo(48, 1));
    expect(complete.center.dy, closeTo(titleBefore.center.dy, 1));
    expect(tester.getRect(title), titleBefore);
    final finishedStatus = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byKey(const ValueKey('notification-island-status')),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter as dynamic;
    expect(finishedStatus.progress, 1);
    expect(find.text('OCR × 2 completed'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('tapping during island entry opens without replaying entry',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('tap-entry:1', 'Tap result'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('notification-island-status')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-banner-panel')),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.byKey(const ValueKey('notification-banner-panel')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('groups foreground successes by source and type during island',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('group1:1', 'First result'));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('notification-island-surface')),
        matching: find.text('1'),
      ),
      findsNothing,
    );
    await tester.pump(const Duration(milliseconds: 700));
    await _announce(tester, container, _payload('group2:1', 'Second result'));
    expect(find.text('OCR × 2 completed'), findsOneWidget);
    expect(find.text('+1'), findsNothing);
    await _announce(
      tester,
      container,
      _payload('group2:1', 'Duplicate result'),
    );
    expect(find.text('OCR × 2 completed'), findsOneWidget);
    await _announce(tester, container, _payload('group2:2', 'Retried result'));
    expect(find.text('OCR × 2 completed'), findsOneWidget);

    await _announce(
      tester,
      container,
      _payload(
        'group3:1',
        'Other kind',
        typeLabel: 'ASR',
        taskKind: NotificationTaskKind.asr,
      ),
    );
    expect(find.text('OCR × 2 completed'), findsNothing);
    expect(find.text('Other kind'), findsOneWidget);

    await _announce(
      tester,
      container,
      _payload(
        'unknown:1',
        'Unknown source',
        source: NotificationSource.unknown,
      ),
    );
    expect(find.text('Other kind'), findsNothing);
    expect(find.text('Unknown source'), findsOneWidget);

    await _announce(
      tester,
      container,
      _payload(
        'unknown-kind:1',
        'Unknown kind',
        taskKind: null,
      ),
    );
    expect(find.text('Unknown source'), findsNothing);
    expect(find.text('Unknown kind'), findsOneWidget);

    await _announce(
      tester,
      container,
      _payload(
        'group4:1',
        'OCR failed',
        type: NotificationType.taskFailed,
      ),
    );
    expect(find.text('Unknown kind'), findsNothing);
    expect(find.text('Task failed'), findsOneWidget);
    await _announce(
      tester,
      container,
      _payload('recovered:1', 'Recovered result'),
    );
    expect(find.text('Task failed'), findsNothing);
    expect(find.text('Recovered result'), findsOneWidget);
    expect(find.textContaining('! 1'), findsOneWidget);

    await container
        .read(notificationInboxProvider.notifier)
        .markRead('group4:1');
    await tester.pump();
    expect(find.text('Recovered result'), findsOneWidget);
    expect(container.read(notificationInboxProvider), hasLength(6));
  });

  testWidgets(
      'freezes island content during a drag and releases queued content',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('drag1:1', 'First result'));
    await tester.pump(const Duration(milliseconds: 700));
    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(const ValueKey('notification-island-surface')),
      ),
    );
    await gesture.moveBy(const Offset(20, 0));
    await _announce(tester, container, _payload('drag2:1', 'Second result'));
    expect(find.text('First result'), findsOneWidget);
    expect(find.text('Second result'), findsNothing);

    await gesture.moveBy(const Offset(1, 0));
    await gesture.up();
    await tester.pump();
    expect(find.text('OCR × 2 completed'), findsOneWidget);

    final delayedGesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(const ValueKey('notification-island-surface')),
      ),
    );
    await delayedGesture.moveBy(const Offset(20, 0));
    await tester.pump(const Duration(seconds: 4));
    await _announce(
      tester,
      container,
      _payload('drag3:1', 'Third result'),
      receivedAt: DateTime.now().add(const Duration(seconds: 4)),
    );
    expect(find.text('OCR × 2 completed'), findsOneWidget);
    await delayedGesture.moveBy(const Offset(1, 0));
    await delayedGesture.up();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('OCR × 2 completed'), findsNothing);
    expect(find.text('Third result'), findsOneWidget);
  });

  testWidgets('latest success preserves the unread failure count',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('failure:1', 'Failure details',
          type: NotificationType.taskFailed),
    );
    await _announce(tester, container, _payload('success:1', 'Recovered'));

    expect(find.text('Recovered'), findsOneWidget);
    expect(find.text('+1 · ! 1'), findsOneWidget);
  });

  testWidgets('flinging during island entry follows the existing ball flight',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(
        tester, container, _payload('fling-entry:1', 'Fling result'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.fling(
      find.byKey(const ValueKey('notification-island-surface')),
      const Offset(180, 0),
      2000,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-ball-reception')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'foreground reminders open immediately and keep the first flight deadline',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('first:1', 'First result'));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const ValueKey('notification-island-status')),
        findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1900));
    await _announce(tester, container, _payload('second:1', 'Second result'));
    await tester.pump(const Duration(milliseconds: 1099));
    expect(find.byKey(const ValueKey('notification-island-status')),
        findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump();
    expect(find.byKey(const ValueKey('notification-ball-reception')),
        findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(container.read(notificationInboxProvider), hasLength(2));

    await _announce(
      tester,
      container,
      _payload('third:1', 'Third result', type: NotificationType.taskFailed),
    );
    expect(find.byKey(const ValueKey('notification-island-status')),
        findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('notification-island-surface')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-banner-panel')),
        findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
        find.byKey(const ValueKey('notification-banner-panel')), findsOneWidget,
        reason: 'opening the banner cancels any pending island reminder');
    expect(
        find.byKey(const ValueKey('notification-island-status')), findsNothing);
    expect(container.read(notificationInboxProvider), hasLength(3));
  });

  testWidgets('notification actions use aligned plain text controls',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(
        tester, container, _payload('plain-actions:1', 'Action title'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();

    final action = find.text('Open task');
    final read = find.text('Read');
    expect(action, findsOneWidget);
    expect(read, findsOneWidget);
    expect(find.ancestor(of: action, matching: find.byType(TextButton)),
        findsOneWidget);
    expect(find.byIcon(Icons.open_in_new), findsNothing);
    expect(find.byIcon(Icons.folder_open), findsNothing);

    final titleRect = tester.getRect(find.text('Action title'));
    final actionRect = tester.getRect(action);
    final readRect = tester.getRect(read);
    expect(actionRect.left, closeTo(titleRect.left, 1));
    expect(readRect.center.dy, closeTo(actionRect.center.dy, 1));
    expect(readRect.right, greaterThan(actionRect.right));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'explicit actions preserve order and empty actions hide leading controls',
      (tester) async {
    const taskId = 'explicit-actions-task';
    final container = await _pumpOverlay(
      tester,
      providerContainer: ProviderContainer(
        overrides: [
          backgroundTasksProvider.overrideWith(
            (ref) => _FixedCompletedTaskNotifier(
              taskId: taskId,
              outputPath: '/tmp/explicit-actions-output.txt',
            ),
          ),
        ],
      ),
    );
    final payload = _payload(
      '$taskId:1',
      'Explicit action title',
      source: NotificationSource.backgroundTask,
      actions: const [
        NotificationActionMetadata(action: NotificationActionId.openTarget),
        NotificationActionMetadata(action: NotificationActionId.openResult),
      ],
      body: 'Live result detail',
    );
    await _announce(tester, container, payload);
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(find.text('Live result detail'), findsOneWidget);
    expect(find.text('Open task'), findsOneWidget);
    expect(find.text('Open result'), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);
    final firstActionRect = tester.getRect(find.text('Open task'));
    final secondActionRect = tester.getRect(find.text('Open result'));
    expect(secondActionRect.left - firstActionRect.right,
        greaterThanOrEqualTo(16));

    final emptyContainer = await _pumpOverlay(tester);
    await _announce(
      tester,
      emptyContainer,
      _payload('empty-actions:1', 'No leading action', actions: const []),
    );
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(find.text('Open task'), findsNothing);
    expect(find.text('Read'), findsOneWidget);
  });

  testWidgets('task flow target action checks the execution id',
      (tester) async {
    final container = await _pumpOverlay(tester);
    container.read(taskFlowExecutionRestoreStatusProvider.notifier).state =
        FlowExecutionRestoreStatus.ready;
    container.read(taskFlowExecutionsProvider.notifier).state = [
      TaskFlowExecution(id: 'flow-target', flowId: 'flow', flowName: 'Flow'),
    ];
    await _announce(
      tester,
      container,
      _payload(
        'flow-target:1',
        'Flow finished',
        source: NotificationSource.taskFlow,
        taskKind: null,
        actions: const [
          NotificationActionMetadata(action: NotificationActionId.openTarget),
        ],
      ),
    );
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(find.text('Open task'), findsOneWidget);
  });

  testWidgets(
      'share action uses the injected host adapter and reads only its event',
      (tester) async {
    const taskId = 'share-actions-task';
    NotificationPayload? sharedPayload;
    final container = await _pumpOverlay(
      tester,
      providerContainer: ProviderContainer(
        overrides: [
          backgroundTasksProvider.overrideWith(
            (ref) => _FixedCompletedTaskNotifier(
              taskId: taskId,
              outputPath: '/tmp/share-actions-output.txt',
            ),
          ),
        ],
      ),
      onShareNotification: (payload) async {
        sharedPayload = payload;
        return true;
      },
    );
    final payload = _payload(
      '$taskId:1',
      'Share result',
      actions: const [
        NotificationActionMetadata(action: NotificationActionId.share),
      ],
    );
    await _announce(tester, container, payload);
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    final share = find.text('Share');
    expect(share, findsOneWidget);
    await tester.tap(share);
    await tester.pumpAndSettle();
    expect(sharedPayload?.eventId, payload.eventId);
    expect(container.read(notificationInboxProvider), isEmpty);
  });

  testWidgets('share action rechecks the current task result at dispatch',
      (tester) async {
    const taskId = 'stale-share-task';
    var shareInvoked = false;
    final container = await _pumpOverlay(
      tester,
      providerContainer: ProviderContainer(
        overrides: [
          backgroundTasksProvider.overrideWith(
            (ref) => _FixedCompletedTaskNotifier(
              taskId: taskId,
              outputPath: '/tmp/stale-share-output.txt',
            ),
          ),
        ],
      ),
      onShareNotification: (_) async {
        shareInvoked = true;
        return true;
      },
    );
    final payload = _payload(
      '$taskId:1',
      'Stale share result',
      actions: const [
        NotificationActionMetadata(action: NotificationActionId.share),
      ],
    );
    await _announce(tester, container, payload);
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    final shareButton = tester.widget<TextButton>(
      find
          .ancestor(of: find.text('Share'), matching: find.byType(TextButton))
          .first,
    );
    expect(shareButton.onPressed, isNotNull);
    container.read(backgroundTasksProvider.notifier).state = [];
    shareButton.onPressed!();
    await tester.pumpAndSettle();
    expect(shareInvoked, isFalse);
    expect(container.read(notificationInboxProvider), contains(payload));
  });

  test('registration rejects invalid, duplicate and reserved action IDs', () {
    void register(String id) => NoticeActionRegistry.register(
          NoticeActionRegistration(
            id: id,
            sources: const {NoticeSource.taskFlow},
            labelBuilder: (_) => 'Action',
            canHandle: (_) => true,
            handler: (_) async => true,
          ),
        );
    register('test:unique');
    for (final id in [
      'test:unique',
      'invalid',
      'builtin:read',
      'builtin:retry'
    ]) {
      expect(() => register(id), throwsArgumentError);
    }
  });

  testWidgets('custom actions recheck, serialize triggers, and read on success',
      (tester) async {
    var eligible = true;
    var label = 'Custom one';
    var firstCalls = 0;
    final firstGate = Completer<bool>();
    final allowedSources = {NoticeSource.taskFlow};
    NoticeActionRegistry.register(NoticeActionRegistration(
      id: 'test:custom-one',
      sources: allowedSources,
      labelBuilder: (_) => label,
      canHandle: (_) => eligible,
      handler: (_) {
        firstCalls++;
        return firstGate.future;
      },
    ));
    allowedSources.add(NoticeSource.conversation);
    expect(
      NoticeActionRegistry.isEligible(
        'test:custom-one',
        const NoticeTarget(source: NoticeSource.conversation, id: 'other'),
      ),
      isFalse,
    );
    var secondCalls = 0;
    final secondGate = Completer<bool>();
    NoticeActionRegistry.register(NoticeActionRegistration(
      id: 'test:custom-two',
      sources: const {NoticeSource.taskFlow},
      labelBuilder: (_) => 'Custom two',
      canHandle: (_) => true,
      handler: (_) async {
        secondCalls++;
        return secondGate.future;
      },
    ));
    NoticeActionRegistry.register(NoticeActionRegistration(
      id: 'test:custom-error',
      sources: const {NoticeSource.taskFlow},
      labelBuilder: (_) => 'Custom error',
      canHandle: (_) => true,
      handler: (_) async => throw StateError('action failed'),
    ));
    final container = await _pumpOverlay(tester);
    container.read(taskFlowExecutionRestoreStatusProvider.notifier).state =
        FlowExecutionRestoreStatus.ready;
    container.read(taskFlowExecutionsProvider.notifier).state = [
      TaskFlowExecution(id: 'custom-actions', flowId: 'flow', flowName: 'Flow'),
    ];
    final payload = _payload(
      'custom-actions:1',
      'Custom actions',
      source: NotificationSource.taskFlow,
      taskKind: null,
      actions: const [
        NotificationActionMetadata(action: NotificationActionId.openTarget),
        NotificationActionMetadata.custom('test:custom-one'),
        NotificationActionMetadata.custom('test:custom-two'),
      ],
    );
    await _announce(tester, container, payload);
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(find.text('Open task'), findsOneWidget);
    expect(find.text('Custom one'), findsOneWidget);
    expect(find.text('Custom two'), findsNothing);

    eligible = false;
    final custom = tester.widget<TextButton>(
      find.ancestor(
          of: find.text('Custom one'), matching: find.byType(TextButton)),
    );
    custom.onPressed!();
    await tester.pumpAndSettle();
    expect(firstCalls, 0);
    expect(container.read(notificationInboxProvider), contains(payload));

    eligible = true;
    // Add a fresh event so the first handler can be exercised with a delayed
    // completion; the registry blocks a second invocation for this event.
    final next = _payload(
      'custom-actions:2',
      'Custom actions again',
      source: NotificationSource.taskFlow,
      taskKind: null,
      actions: const [NotificationActionMetadata.custom('test:custom-one')],
    );
    await _announce(tester, container, next);
    await tester.pumpAndSettle();
    final nextButton = tester.widget<TextButton>(
      find.ancestor(
          of: find.text('Custom one'), matching: find.byType(TextButton)),
    );
    label = '';
    nextButton.onPressed!();
    expect(firstCalls, 0);
    label = 'Custom one';
    final flows = container.read(taskFlowExecutionsProvider);
    container.read(taskFlowExecutionsProvider.notifier).state = [];
    nextButton.onPressed!();
    await tester.pumpAndSettle();
    expect(firstCalls, 0);
    expect(find.text('Custom one'), findsNothing);
    container.read(taskFlowExecutionsProvider.notifier).state = flows;
    await tester.pumpAndSettle();
    custom.onPressed!(); // A callback from the superseded event.
    expect(firstCalls, 0);
    nextButton.onPressed!();
    nextButton.onPressed!();
    await tester.pump();
    expect(firstCalls, 1);
    firstGate.complete(true);
    await tester.pumpAndSettle();
    expect(container.read(notificationInboxProvider), isNot(contains(next)));
    expect(secondCalls, 0);

    final failed = _payload(
      'custom-actions:3',
      'Custom action error',
      source: NotificationSource.taskFlow,
      taskKind: null,
      actions: const [
        NotificationActionMetadata.custom('test:custom-error'),
        NotificationActionMetadata.custom('test:custom-two'),
      ],
    );
    await _announce(tester, container, failed);
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    final failedButton = tester.widget<TextButton>(
      find.ancestor(
        of: find.text('Custom error'),
        matching: find.byType(TextButton),
      ),
    );
    failedButton.onPressed!();
    await tester.pumpAndSettle();
    expect(container.read(notificationInboxProvider), contains(failed));

    await tester.tap(find.text('Custom two'));
    expect(secondCalls, 1);
    final replacement = _payload(
      'custom-actions:4',
      'Silent replacement',
      source: NotificationSource.taskFlow,
      taskKind: null,
      actions: const [NotificationActionMetadata.custom('test:custom-one')],
    );
    await container.read(notificationInboxProvider.notifier).add(replacement);
    await tester.pumpAndSettle();
    secondGate.complete(true);
    await tester.pumpAndSettle();
    expect(container.read(notificationInboxProvider), [replacement]);
    expect(find.text('Custom one'), findsOneWidget);
    expect(find.text('Custom two'), findsNothing);
  });

  testWidgets('cold restore shows registered actions and reads only its event',
      (tester) async {
    var handled = 0;
    NoticeActionRegistry.register(NoticeActionRegistration(
      id: 'test:cold-action',
      sources: const {NoticeSource.taskFlow},
      labelBuilder: (_) => 'Registered custom',
      canHandle: (target) => target.id == 'restore-flow',
      handler: (_) async {
        handled++;
        return true;
      },
    ));
    NoticeActionRegistry.register(NoticeActionRegistration(
      id: 'test:cold-action-two',
      sources: const {NoticeSource.taskFlow},
      labelBuilder: (_) => 'Registered custom two',
      canHandle: (target) => target.id == 'restore-flow',
      handler: (_) async => true,
    ));
    NoticeActionRegistry.register(NoticeActionRegistration(
      id: 'test:bad-label',
      sources: const {NoticeSource.taskFlow},
      labelBuilder: (_) => throw StateError('label failed'),
      canHandle: (_) => true,
      handler: (_) async => true,
    ));
    final registered = _payload(
      'restore-flow:1',
      'Restored registered action',
      source: NotificationSource.taskFlow,
      taskKind: null,
      actions: const [
        NotificationActionMetadata.custom('future:missing'),
        NotificationActionMetadata.custom('test:bad-label'),
        NotificationActionMetadata.custom('test:cold-action'),
        NotificationActionMetadata.custom('test:cold-action-two'),
      ],
    );
    final unknown = _payload(
      'restore-event-2',
      'Restored unknown action',
      source: NotificationSource.taskFlow,
      taskKind: null,
      actions: const [NotificationActionMetadata.custom('future:missing')],
    );
    final container = await _pumpOverlay(
      tester,
      brightness: Brightness.dark,
      viewport: const Size(360, 760),
      textDirection: TextDirection.rtl,
      textScale: 1.25,
    );
    final beforeRestart = ProviderContainer();
    final inbox = beforeRestart.read(notificationInboxProvider.notifier);
    await inbox.add(registered);
    await inbox.add(unknown);
    beforeRestart.dispose();
    container.read(taskFlowExecutionRestoreStatusProvider.notifier).state =
        FlowExecutionRestoreStatus.ready;
    container.read(taskFlowExecutionsProvider.notifier).state = [
      TaskFlowExecution(id: 'restore-flow', flowId: 'flow', flowName: 'Flow'),
      TaskFlowExecution(
          id: 'restore-event-2', flowId: 'flow', flowName: 'Flow'),
    ];
    await container.read(notificationInboxProvider.notifier).load();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(find.text('Registered custom'), findsOneWidget);
    expect(find.text('Registered custom two'), findsOneWidget);
    expect(find.text('future:missing'), findsNothing);
    await tester.ensureVisible(find.text('Registered custom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registered custom'));
    await tester.pumpAndSettle();
    expect(handled, 1);
    expect(
      container.read(notificationInboxProvider).map((item) => item.eventId),
      ['restore-event-2'],
    );
  });

  testWidgets('registered notice motion renders on island and banner',
      (tester) async {
    FeedbackMotion.register(
        'test.notice.star',
        (context, progress, size, color, reducedMotion) => SizedBox(
            key: const ValueKey('test-notice-motion'),
            width: size,
            height: size));
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('motion:1', 'Animated notice', motionId: 'test.notice.star'),
    );
    await _waitForIsland(tester);
    expect(find.byKey(const ValueKey('test-notice-motion')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('notification-island-surface')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('test-notice-motion')), findsOneWidget);
  });

  testWidgets('open banner appends new rows without moving existing rows',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('first:1', 'First result'));
    await _announce(tester, container, _payload('second:1', 'Second result'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();

    final secondBefore = tester.getTopLeft(find.text('Second result')).dy;
    final firstBefore = tester.getTopLeft(find.text('First result')).dy;
    expect(secondBefore, lessThan(firstBefore));

    await _announce(tester, container, _payload('third:1', 'Third result'));
    expect(find.text('New notifications'), findsOneWidget);
    await tester.tap(find.text('New notifications'));
    await tester.pumpAndSettle();

    final secondAfter = tester.getTopLeft(find.text('Second result')).dy;
    final firstAfter = tester.getTopLeft(find.text('First result')).dy;
    final thirdAfter = tester.getTopLeft(find.text('Third result')).dy;
    expect(secondAfter, lessThan(firstAfter));
    expect(firstAfter, lessThan(thirdAfter));
  });

  testWidgets('failed CatCatch group notification retries failed children',
      (tester) async {
    final gate = Completer<bool>();
    NoticeActionRegistry.register(NoticeActionRegistration(
      id: 'test:cat-async',
      sources: const {NoticeSource.catCatch},
      labelBuilder: (_) => 'Check group',
      canHandle: (_) => true,
      handler: (_) => gate.future,
    ));
    late _TrackingCatCatchNotifier catCatchNotifier;
    final group = catcatch.CatCatchTask(
      id: 'group-parent',
      url: 'https://example.com/group',
      expectedDurationSec: 0,
      title: 'Group parent',
      status: catcatch.TaskStatus.failed,
      createdAt: DateTime.utc(2026, 2, 1),
      metadata: {
        catcatch.CatCatchTask.groupTaskKey: 'true',
        catcatch.CatCatchTask.groupChildIdsKey: '["group-child"]',
      },
    );
    final child = catcatch.CatCatchTask(
      id: 'group-child',
      url: 'https://example.com/child',
      expectedDurationSec: 30,
      title: 'Group child',
      status: catcatch.TaskStatus.failed,
      createdAt: DateTime.utc(2026, 2, 1),
      metadata: {
        catcatch.CatCatchTask.groupParentIdKey: 'group-parent',
      },
    );
    final container = await _pumpOverlay(
      tester,
      providerContainer: ProviderContainer(overrides: [
        catcatchTasksProvider.overrideWith((ref) {
          catCatchNotifier = _TrackingCatCatchNotifier(ref)
            ..state = [group, child];
          return catCatchNotifier;
        }),
      ]),
    );
    await _announce(
      tester,
      container,
      NotificationPayload(
        eventId: 'group-parent:failed:1',
        source: NotificationSource.catCatch,
        targetId: 'group-parent',
        type: NotificationType.taskFailed,
        title: 'CatCatch group: one failed',
        actions: const [
          NotificationActionMetadata.custom('test:cat-async'),
          NotificationActionMetadata(action: NotificationActionId.retry),
        ],
        typeLabel: 'CatCatch',
      ),
    );
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check group'));
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(catCatchNotifier.retriedGroupId, isNull);
    gate.complete(false);
    await tester.pumpAndSettle();
    expect(container.read(notificationInboxProvider), hasLength(1));

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(catCatchNotifier.retriedGroupId, 'group-parent');
    expect(container.read(notificationInboxProvider), isEmpty);
  });

  testWidgets('same event IDs from different sources render distinct rows', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('shared-event', 'Background task'),
    );
    await _announce(
      tester,
      container,
      NotificationPayload(
        eventId: 'shared-event',
        source: NotificationSource.conversation,
        targetId: 'conversation-1',
        type: NotificationType.taskCompleted,
        title: 'Conversation result',
        typeLabel: 'Conversation',
        createdAt: DateTime.utc(2026, 2, 1).add(const Duration(seconds: 1)),
      ),
    );
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();

    expect(find.text('Background task'), findsOneWidget);
    expect(find.text('Conversation result'), findsOneWidget);
    expect(find.text('Read'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('typed inbox actions use the navigation resolver',
      (tester) async {
    final container = await _pumpOverlay(
      tester,
      providerContainer: ProviderContainer(overrides: [
        conversationsProvider.overrideWith((ref) {
          final notifier = ConversationsNotifier(ref);
          notifier.state = [Conversation(id: 'conversation-9', title: 'Chat')];
          return notifier;
        }),
      ]),
    );
    NotificationTapTarget? resolvedTarget;
    NotificationService().onNotificationTap = (target) async {
      resolvedTarget = target;
      return true;
    };
    addTearDown(() => NotificationService().onNotificationTap = null);
    await _announce(
      tester,
      container,
      NotificationPayload(
        eventId: 'conversation-open',
        source: NotificationSource.conversation,
        targetId: 'conversation-9',
        resultId: 'run-4',
        type: NotificationType.taskCompleted,
        title: 'Assistant replied',
        typeLabel: 'Conversation',
        createdAt: DateTime.utc(2026, 2, 1),
      ),
    );
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(find.text('Assistant replied'), findsOneWidget);
    expect(find.text('Chat'), findsOneWidget);
    await tester.tap(find.text('Open conversation'));
    await tester.pumpAndSettle();

    expect(resolvedTarget?.source, NotificationSource.conversation);
    expect(resolvedTarget?.targetId, 'conversation-9');
    expect(resolvedTarget?.resultId, 'run-4');
    expect(container.read(notificationInboxProvider), isEmpty);
  });

  testWidgets('a second typed action tap is ignored while navigation waits',
      (tester) async {
    final container = await _pumpOverlay(tester);
    final navigationStarted = Completer<void>();
    final finishNavigation = Completer<bool>();
    var resolverCalls = 0;
    NotificationService().onNotificationTap = (target) {
      resolverCalls++;
      navigationStarted.complete();
      return finishNavigation.future;
    };
    addTearDown(() => NotificationService().onNotificationTap = null);

    await _announce(
      tester,
      container,
      _payload(
        'double-action:1',
        'Double action result',
        source: NotificationSource.conversation,
        taskKind: null,
      ),
    );
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();

    final openButton = tester.widget<TextButton>(
      find
          .ancestor(
            of: find.text('Open conversation'),
            matching: find.byType(TextButton),
          )
          .first,
    );
    openButton.onPressed!();
    await navigationStarted.future;
    openButton.onPressed!();
    expect(resolverCalls, 1);

    finishNavigation.complete(true);
    await tester.pumpAndSettle();
    expect(container.read(notificationInboxProvider), isEmpty);
  });

  testWidgets('typed task rows show available result actions', (tester) async {
    final now = DateTime(2026, 2, 1);
    final container = ProviderContainer(overrides: [
      taskListProvider.overrideWith((ref) {
        final notifier = TaskListNotifier(ref);
        notifier.state = [
          SynthesisTask(
            id: 'tts-result',
            title: 'Speech result',
            status: TaskStatus.completed,
            text: 'Spoken text',
            providerConfig: ProviderConfigItem(
              providerName: 'Test',
              host: 'https://example.invalid',
              key: 'test',
            ),
            modelConfig: ModelConfig(name: 'Test', modelId: 'test'),
            createdAt: now,
            completedAt: now,
            downloadedFilePath: '/tmp/speech.wav',
          ),
          SynthesisTask(
            id: 'tts-retry',
            title: 'Failed speech',
            status: TaskStatus.failed,
            text: 'Retry text',
            providerConfig: ProviderConfigItem(
              providerName: 'Test',
              host: 'https://example.invalid',
              key: 'test',
            ),
            modelConfig: ModelConfig(name: 'Test', modelId: 'test'),
            createdAt: now,
            completedAt: now,
            error: 'Synthesis failed',
          ),
        ];
        return notifier;
      }),
      catcatchTasksProvider.overrideWith((ref) {
        final notifier = CatCatchNotifier(ref);
        notifier.state = [
          catcatch.CatCatchTask(
            id: 'download-result',
            url: 'https://example.com/video.mp4',
            expectedDurationSec: 30,
            title: 'Downloaded video',
            status: catcatch.TaskStatus.completed,
            createdAt: now,
            completedAt: now,
            downloadedFilePath: '/tmp/download.mp4',
          ),
        ];
        return notifier;
      }),
    ]);
    await _pumpOverlay(tester, providerContainer: container);
    await _announce(
      tester,
      container,
      NotificationPayload(
        eventId: 'tts-result:completed:1',
        source: NotificationSource.synthesis,
        targetId: 'tts-result',
        type: NotificationType.taskCompleted,
        title: 'Speech result',
        typeLabel: 'TTS',
        createdAt: now,
      ),
    );
    await _announce(
      tester,
      container,
      NotificationPayload(
        eventId: 'tts-retry:failed:1',
        source: NotificationSource.synthesis,
        targetId: 'tts-retry',
        type: NotificationType.taskFailed,
        title: 'Failed speech',
        typeLabel: 'TTS',
        createdAt: now.add(const Duration(seconds: 1)),
      ),
    );
    await _announce(
      tester,
      container,
      NotificationPayload(
        eventId: 'download-result:completed:1',
        source: NotificationSource.catCatch,
        targetId: 'download-result',
        type: NotificationType.taskCompleted,
        title: 'Downloaded video',
        typeLabel: 'CatCatch',
        createdAt: now.add(const Duration(seconds: 2)),
      ),
    );
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();

    expect(find.text('Play audio'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Open file'), findsOneWidget);
  });

  testWidgets('failed typed task navigation keeps its event unread',
      (tester) async {
    final container = await _pumpOverlay(tester);
    NotificationTapTarget? attemptedTarget;
    NotificationService().onNotificationTap = (target) async {
      attemptedTarget = target;
      return false;
    };
    addTearDown(() => NotificationService().onNotificationTap = null);
    const payload = NotificationPayload(
      eventId: 'missing-synthesis:completed:1',
      source: NotificationSource.synthesis,
      targetId: 'missing-synthesis',
      type: NotificationType.taskCompleted,
      title: 'Missing speech',
      typeLabel: 'TTS',
    );
    await _announce(tester, container, payload);
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open task'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(attemptedTarget?.source, NotificationSource.synthesis);
    expect(attemptedTarget?.targetId, 'missing-synthesis');
    expect(container.read(notificationInboxProvider), contains(payload));
    expect(find.text('Unknown error'), findsOneWidget);
  });

  testWidgets('accepted task navigation stays unread until its row is visible',
      (tester) async {
    final container = await _pumpOverlay(tester);
    NotificationTapTarget? attemptedTarget;
    NotificationService().onNotificationTap = (target) async {
      attemptedTarget = target;
      return true;
    };
    addTearDown(() => NotificationService().onNotificationTap = null);
    const payload = NotificationPayload(
      eventId: 'accepted-synthesis:completed:1',
      source: NotificationSource.synthesis,
      targetId: 'accepted-synthesis',
      type: NotificationType.taskCompleted,
      title: 'Accepted speech',
      typeLabel: 'TTS',
    );
    await _announce(tester, container, payload);
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open task'));
    await tester.pumpAndSettle();

    expect(attemptedTarget?.source, NotificationSource.synthesis);
    expect(attemptedTarget?.targetId, 'accepted-synthesis');
    expect(container.read(notificationInboxProvider), contains(payload));
  });

  testWidgets('ball draws arrival status then fades back to bell and badge', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('ball-success:1', 'Ready'));
    await _waitForBall(tester);

    final status = find.byKey(const ValueKey('notification-ball-status'));
    final bell = find.byIcon(Icons.notifications_active);
    expect(status, findsOneWidget);
    expect(bell, findsOneWidget);
    expect(_ballStatusProgress(tester), 0);
    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('notification-ball-bell')),
          )
          .opacity,
      0,
    );

    await tester.pump(const Duration(milliseconds: 250));
    expect(_ballStatusProgress(tester), greaterThan(0));
    expect(find.text('1'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(milliseconds: 1100));
    expect(status, findsOneWidget);
    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('notification-ball-status-opacity')),
          )
          .opacity,
      closeTo(0, .00001),
    );
    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('notification-ball-bell')),
          )
          .opacity,
      closeTo(1, .00001),
    );
    expect(bell, findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ball reception settles the shell without scaling its badge', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('ball-impact:1', 'Ready'));
    await _waitForIsland(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));

    final reception = find.byKey(
      const ValueKey('notification-ball-reception'),
    );
    expect(reception, findsOneWidget);
    expect(tester.widget<AnimatedBuilder>(reception), isNotNull);
    await tester.pump(const Duration(milliseconds: 250));
    final badge = find.byKey(const ValueKey('notification-ball-badge'));
    final badgeRect = tester.getRect(badge);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(badge), badgeRect);
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.getRect(badge), badgeRect);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restored ball starts at its settled reception scale', (
    tester,
  ) async {
    final container = ProviderContainer();
    container.read(notificationInboxProvider.notifier).state = [
      _payload('restored-ball:1', 'Restored result'),
    ];
    await _pumpOverlay(tester, providerContainer: container);
    await tester.pump();

    final reception = find.byKey(
      const ValueKey('notification-ball-reception'),
    );
    expect(reception, findsOneWidget);
    final transform = tester.widget<Transform>(
      find.descendant(of: reception, matching: find.byType(Transform)),
    );
    expect(transform.transform.getMaxScaleOnAxis(), closeTo(1, .00001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('flight shell holds through approach and fades at impact', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('flight-impact:1', 'Ready'));
    await _waitForIsland(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 380));

    double flightScale() => tester
        .widget<Transform>(
          find.byKey(const ValueKey('notification-flight-icon-scale')),
        )
        .transform
        .getMaxScaleOnAxis();

    final beforeBoundaryScale = flightScale();
    await tester.pump(const Duration(milliseconds: 16));
    expect((flightScale() - beforeBoundaryScale).abs(), lessThan(.03));

    final shell = find.byKey(const ValueKey('notification-flight-shell'));
    expect(shell, findsOneWidget);
    final lateApproachOpacity = tester
        .widget<Opacity>(
          find.byKey(const ValueKey('notification-flight-shell-opacity')),
        )
        .opacity;
    expect(lateApproachOpacity, greaterThan(.5));

    await tester.pump(const Duration(milliseconds: 80));
    final impactOpacity = tester
        .widget<Opacity>(
          find.byKey(const ValueKey('notification-flight-shell-opacity')),
        )
        .opacity;
    expect(impactOpacity, lessThan(lateApproachOpacity));
    expect(impactOpacity, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom notice motion persists through island flight',
      (tester) async {
    FeedbackMotion.register(
      'test.flight.star',
      (context, progress, size, color, reducedMotion) => Icon(
        Icons.star,
        key: const ValueKey('test-flight-star'),
        size: size,
        color: color,
      ),
    );
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('flight-star:1', 'Star result', motionId: 'test.flight.star'),
    );
    await _waitForIsland(tester);
    expect(find.byKey(const ValueKey('test-flight-star')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 380));
    expect(find.byKey(const ValueKey('notification-flight-shell')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('test-flight-star')), findsOneWidget);
  });

  testWidgets('failure arrival draws its error status in the ball', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('ball-failure:1', 'Failed', type: NotificationType.taskFailed),
    );
    await _waitForBall(tester);
    await tester.pump(const Duration(milliseconds: 250));

    final painter = tester
        .widget<CustomPaint>(
          find.byKey(const ValueKey('notification-ball-status')),
        )
        .painter as dynamic;
    expect(painter.success, isFalse);
    expect(painter.progress, greaterThan(0));
    expect(find.byIcon(Icons.notifications_active), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1100));
    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('notification-ball-bell')),
          )
          .opacity,
      closeTo(1, .00001),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('moving and opening during ball status stay responsive', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('ball-touch:1', 'Touch me'));
    await _waitForBall(tester);
    await tester.pump(const Duration(milliseconds: 120));

    final bell = find.byIcon(Icons.notifications_active);
    final gesture = await tester.startGesture(tester.getCenter(bell));
    await gesture.moveBy(const Offset(-10, 0));
    await tester.pump(const Duration(milliseconds: 90));
    final beforeMove = _ballStatusProgress(tester);
    await gesture.moveBy(const Offset(-10, 0));
    await tester.pump(const Duration(milliseconds: 90));
    final afterMove = _ballStatusProgress(tester);
    await gesture.up();
    await tester.pump();

    expect(afterMove, greaterThan(beforeMove));
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      find.byKey(const ValueKey('notification-surface-morph')),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    expect(find.text('Touch me'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ball badge remains outside the opening morph clip', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('badge-morph:1', 'Badge'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pump(const Duration(milliseconds: 100));

    final badge = find.byKey(const ValueKey('notification-ball-badge'));
    expect(badge, findsOneWidget);
    expect(
      find.ancestor(of: badge, matching: find.byType(ClipRRect)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('pending island keeps the arrival status visible in the ball', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('pending:1', 'First task'));
    await tester.pump(const Duration(seconds: 1));

    await _announce(
      tester,
      container,
      _payload('pending:2', 'Second task failed',
          type: NotificationType.taskFailed),
    );
    await _waitForIsland(tester);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 120));

    final painter = tester
        .widget<CustomPaint>(
          find.byKey(const ValueKey('notification-ball-status')),
        )
        .painter as dynamic;
    expect(painter.success, isFalse);
    expect(painter.progress, greaterThan(0));
    expect(find.byIcon(Icons.notifications_active), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ball expands directly into the banner and collapse animates', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('motion:1', 'Motion check'));
    await _waitForBall(tester);
    final ballRect = tester.getRect(find.byIcon(Icons.notifications_active));
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pump();
    // Tick the controller started by the post-frame callback before sampling.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    final openingRect = tester
        .getRect(find.byKey(const ValueKey('notification-surface-morph')));
    expect(openingRect.width, greaterThan(ballRect.width));
    expect(openingRect.width, lessThan(tester.view.physicalSize.width));
    expect(find.byIcon(Icons.notifications_active), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 250));
    final endingMorphRect = tester.getRect(
      find.byKey(const ValueKey('notification-surface-morph')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Motion check'), findsOneWidget);
    final bannerRect =
        tester.getRect(find.byKey(const ValueKey('notification-banner-panel')));
    expect(bannerRect.height, closeTo(endingMorphRect.height, 12));
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 175));
    final collapsingRect = tester
        .getRect(find.byKey(const ValueKey('notification-surface-morph')));
    expect(collapsingRect.width, lessThan(tester.view.physicalSize.width - 32));
    expect(find.byKey(const ValueKey('notification-surface-morph')),
        findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 320));
    expect(
        find.byKey(const ValueKey('notification-surface-morph')), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settled left and right balls morph from their rendered rect', (
    tester,
  ) async {
    for (final ballOnLeft in [true, false]) {
      final container = await _pumpOverlay(
        tester,
        viewport: const Size(420, 800),
        ballOnLeft: ballOnLeft,
      );
      await _announce(
        tester,
        container,
        _payload('settled-side:$ballOnLeft', 'Settled side'),
      );
      await _waitForBall(tester);

      final shell = find.byKey(const ValueKey('notification-ball-shell'));
      final sourceRect = tester.getRect(shell);
      expect(sourceRect.width, 56);
      expect(sourceRect.center.dx < 210, ballOnLeft);

      final tap = await tester.startGesture(tester.getCenter(shell));
      await tester.pump();
      await tap.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));

      final morph = find.byKey(const ValueKey('notification-surface-morph'));
      expect(morph, findsOneWidget);
      final firstRect = tester.getRect(morph);
      expect(firstRect.center.dx, closeTo(sourceRect.center.dx, 1));
      expect(firstRect.center.dy, closeTo(sourceRect.center.dy, 1));

      await tester.pump(const Duration(milliseconds: 16));
      final nextRect = tester.getRect(morph);
      final horizontalDelta = nextRect.center.dx - firstRect.center.dx;
      expect(horizontalDelta.abs(), lessThan(12));
      expect(ballOnLeft ? horizontalDelta : -horizontalDelta, greaterThan(0));
      expect((nextRect.center.dy - firstRect.center.dy).abs(), lessThan(12));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets(
      'banner collapse settles at the island anchor without a vertical jump',
      (tester) async {
    final container = await _pumpOverlay(
      tester,
      viewport: const Size(360, 720),
      withAppBar: true,
      safeTop: 24,
    );
    final title = find.descendant(
      of: find.byType(AppBar),
      matching: find.text('Task list'),
    );
    final titleBefore = tester.getRect(title);
    await _announce(tester, container, _payload('collapse-anchor:1', 'Ready'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('notification-island-surface')),
    );
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(4, 360));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 470));
    final nearFinal = tester.getRect(
      find.byKey(const ValueKey('notification-surface-morph')),
    );
    await tester.pumpAndSettle();

    final settled = tester.getRect(
      find.byKey(const ValueKey('notification-island-surface')),
    );
    expect(settled.top, closeTo(nearFinal.top, 1));
    expect(settled.top, closeTo(titleBefore.center.dy - 24, 1));
    expect(tester.getRect(title), titleBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('multi-message surface stays clipped through fine motion frames',
      (
    tester,
  ) async {
    final container =
        await _pumpOverlay(tester, viewport: const Size(360, 720));
    await _announce(tester, container, _payload('multi-1:1', 'First result'));
    await _announce(tester, container, _payload('multi-2:2', 'Second result'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    for (var frame = 0; frame < 22; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(find.text('Mark all read'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    for (var frame = 0; frame < 18; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('single and multi collapse keep a continuous header and shape',
      (tester) async {
    for (final multi in [false, true]) {
      final container = await _pumpOverlay(
        tester,
        viewport: const Size(360, 720),
      );
      await _announce(
        tester,
        container,
        _payload('continuity:1', 'Continuity title'),
      );
      if (multi) {
        await _announce(
          tester,
          container,
          _payload('continuity-2:2', 'Second continuity title'),
        );
      }
      await _waitForIsland(tester);
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
      await tester.pumpAndSettle();
      final sharedTitleText =
          container.read(notificationInboxProvider).first.title;
      await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
      await tester.pump();
      final sharedTitle = find.descendant(
        of: find.byKey(const ValueKey('notification-collapse-target')),
        matching: find.text(sharedTitleText),
      );
      expect(sharedTitle, findsOneWidget);
      var previousTitleCenter = tester.getCenter(sharedTitle);

      var previous = tester.getRect(
        find.byKey(const ValueKey('notification-surface-morph')),
      );
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
        final morph = find.byKey(const ValueKey('notification-surface-morph'));
        expect(morph, findsOneWidget);
        final rect = tester.getRect(morph);
        expect(rect.width, lessThan(previous.width + .1));
        expect(rect.height, lessThan(previous.height + .1));
        expect(previous.height - rect.height, lessThan(160));
        previous = rect;

        final sourceOpacity = tester
            .widget<Opacity>(
              find.byKey(const ValueKey('notification-collapse-source')),
            )
            .opacity;
        final targetOpacity = tester
            .widget<Opacity>(
              find.byKey(const ValueKey('notification-collapse-target')),
            )
            .opacity;
        expect(sourceOpacity, inInclusiveRange(0, 1));
        expect(targetOpacity, closeTo(1, .001));
        final titleCenter = tester.getCenter(sharedTitle);
        expect((titleCenter - previousTitleCenter).distance, lessThan(30));
        previousTitleCenter = titleCenter;
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    }
  });

  testWidgets('collapse anchors its header and fades secondary content out',
      (tester) async {
    for (final multi in [false, true]) {
      final container = await _pumpOverlay(
        tester,
        viewport: const Size(360, 720),
      );
      await _announce(
        tester,
        container,
        _payload('collapse-anchor:1', 'Continuity title'),
      );
      if (multi) {
        await _announce(
          tester,
          container,
          _payload('collapse-anchor-2:2', 'Second continuity title'),
        );
      }
      await _waitForIsland(tester);
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
      await tester.pumpAndSettle();

      final titleText = multi ? 'Second continuity title' : 'Continuity title';
      final sourceTitle = find.text(titleText).first;
      final sourceTitleLeft = tester.getRect(sourceTitle).left;
      final sourceTitleY = tester.getCenter(sourceTitle).dy;
      final sourceAction = find.byKey(
        ValueKey(
            'notification-read-backgroundTask:${multi ? 'collapse-anchor-2' : 'collapse-anchor'}:${multi ? 2 : 1}'),
      );
      final sourceActionY = tester.getCenter(sourceAction).dy;
      await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
      await tester.pump();

      final morph = find.byKey(const ValueKey('notification-surface-morph'));
      final sourceOpacity = tester
          .widget<Opacity>(
            find.byKey(const ValueKey('notification-collapse-source')),
          )
          .opacity;
      expect(sourceOpacity, greaterThan(.9));

      final title = find.text(titleText).last;
      expect(find.text(titleText), findsAtLeastNWidgets(1));
      expect((tester.getRect(title).left - sourceTitleLeft).abs(), lessThan(1));
      expect(tester.getCenter(title).dy, closeTo(sourceTitleY, 2));
      if (multi) {
        expect(
          (tester.getCenter(sourceAction).dy - sourceActionY).abs(),
          lessThan(4),
        );
      }

      var previousOpacity = 1.0;
      for (var frame = 0; frame < 24; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
        final rect = tester.getRect(morph);
        final status = tester.getRect(
          find.byKey(const ValueKey('notification-island-status')),
        );
        expect(status.left, greaterThanOrEqualTo(rect.left));
        expect(status.right, lessThanOrEqualTo(rect.right));
        final opacity = tester
            .widget<Opacity>(
              find.byKey(const ValueKey('notification-collapse-source')),
            )
            .opacity;
        expect(opacity, inInclusiveRange(0, 1));
        expect(opacity, lessThanOrEqualTo(previousOpacity + .001));
        previousOpacity = opacity;
        expect(tester.takeException(), isNull);
      }
      expect(previousOpacity, lessThan(.001));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    }
  });

  testWidgets('RTL collapse keeps the title anchored and status unclipped',
      (tester) async {
    final container = await _pumpOverlay(
      tester,
      viewport: const Size(360, 720),
      textDirection: TextDirection.rtl,
    );
    await _announce(tester, container, _payload('rtl-collapse:1', 'RTL title'));
    await _waitForIsland(tester);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();

    final sourceTitleRight = tester.getRect(find.text('RTL title').first).right;
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    final morph = find.byKey(const ValueKey('notification-surface-morph'));
    await tester.pump();
    final title = find.text('RTL title').last;
    expect((tester.getRect(title).right - sourceTitleRight).abs(), lessThan(8));
    for (var frame = 0; frame < 24; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
      final rect = tester.getRect(morph);
      final status = tester.getRect(
        find.byKey(const ValueKey('notification-island-status')),
      );
      expect(status.left, greaterThanOrEqualTo(rect.left));
      expect(status.right, lessThanOrEqualTo(rect.right));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
  });

  testWidgets('grouped collapse keeps the inbox heading anchored',
      (tester) async {
    final container = await _pumpOverlay(tester);
    for (var i = 0; i < 3; i++) {
      await _announce(
        tester,
        container,
        _payload('group-$i:$i', 'Item $i'),
      );
    }
    await _waitForIsland(tester);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    final heading = find.textContaining('Unread notifications');
    final before = tester.getRect(heading);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pump();
    final after = tester.getRect(find.descendant(
        of: find.byKey(const ValueKey('notification-collapse-target')),
        matching: find.textContaining('Unread notifications')));
    expect(after.left, closeTo(before.left, 2));
    expect(after.center.dy, closeTo(before.center.dy, 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a second arrival never overflows a narrow island',
      (tester) async {
    final container =
        await _pumpOverlay(tester, viewport: const Size(240, 480));
    await _announce(tester, container, _payload('narrow:1', 'First task'));
    await _waitForIsland(tester);
    await _announce(tester, container, _payload('narrow:2', 'Second task'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    final islandStatus =
        find.byKey(const ValueKey('notification-island-status'));
    final island = find
        .ancestor(
          of: islandStatus,
          matching: find.byKey(const ValueKey('notification-island-surface')),
        )
        .first;
    final islandRect = tester.getRect(island);
    await tester.tap(islandStatus);
    await tester.pump();
    final morphRect = tester.getRect(
      find.byKey(const ValueKey('notification-surface-morph')),
    );
    expect(morphRect.center.dx, closeTo(islandRect.center.dx, .1));
    expect(morphRect.center.dy, closeTo(islandRect.center.dy, .1));
    await tester.pumpAndSettle();
    expect(find.text('Second task'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reopening after collapse starts at the island bounds', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('reopen:1', 'Reopen check'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pumpAndSettle();

    final islandControl = find.byIcon(Icons.keyboard_arrow_down);
    expect(islandControl, findsOneWidget);
    await tester.tap(islandControl);
    await tester.pump();
    final openingRect = tester
        .getRect(find.byKey(const ValueKey('notification-surface-morph')));

    expect(openingRect.width, lessThan(300));
    expect(openingRect.width, greaterThan(150));
    await tester.pumpAndSettle();
    expect(find.text('Reopen check'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion completes both morph directions', (tester) async {
    final container = await _pumpOverlay(tester, disableAnimations: true);
    await _announce(tester, container, _payload('reduced:1', 'Reduced check'));
    await _waitForBall(tester);

    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('notification-surface-morph')), findsNothing);
    expect(find.text('Reduced check'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('notification-surface-morph')), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('morph blocks taps through to the page', (tester) async {
    var backgroundTaps = 0;
    final container = await _pumpOverlay(
      tester,
      onBackgroundTap: () => backgroundTaps++,
    );
    await _announce(tester, container, _payload('barrier:1', 'Barrier check'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pump();
    await tester.tapAt(const Offset(12, 300));
    expect(backgroundTaps, 0);
    await tester.pumpAndSettle();
    expect(find.text('Barrier check'), findsOneWidget);
  });

  testWidgets('disabling notifications cancels an opening morph',
      (tester) async {
    final container = await _pumpOverlay(tester);
    container.read(inAppNotificationsEnabledProvider.notifier).state = true;
    await tester.pump();
    await _announce(tester, container, _payload('disable:1', 'Disable check'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pump(const Duration(milliseconds: 100));

    container.read(inAppNotificationsEnabledProvider.notifier).state = false;
    await tester.pumpAndSettle();
    expect(find.text('Disable check'), findsNothing);
    expect(
        find.byKey(const ValueKey('notification-surface-morph')), findsNothing);
    container.read(notificationBannerRequestProvider.notifier).state++;
    await tester.pump();
    expect(find.text('Disable check'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('notification-surface-morph')), findsNothing);
  });

  testWidgets('clearing the inbox cancels an opening morph', (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('clear:1', 'Clear check'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pump(const Duration(milliseconds: 100));

    // Reload with no surviving tasks to empty the inbox without sharing the
    // system notification cancellation queue across fake async test zones.
    await container.read(notificationInboxProvider.notifier).load(
      validTaskIds: const <String>{},
    );
    expect(container.read(notificationInboxProvider), isEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Clear check'), findsNothing);
    expect(
        find.byKey(const ValueKey('notification-surface-morph')), findsNothing);
  });

  testWidgets('back during opening collapses without popping the page', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('back:1', 'Back check'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pump(const Duration(milliseconds: 100));

    final dynamic overlay = tester.state(find.byType(NotificationFlowOverlay));
    expect(await overlay.didPopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Task list'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    expect(
        find.byKey(const ValueKey('notification-surface-morph')), findsNothing);
  });

  testWidgets('back during closing morph can pop the page', (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('back-close:1', 'Back close'));
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pump(const Duration(milliseconds: 100));

    final dynamic overlay = tester.state(find.byType(NotificationFlowOverlay));
    expect(
      find.byKey(const ValueKey('notification-surface-morph')),
      findsOneWidget,
    );
    expect(await overlay.didPopRoute(), isFalse);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
  });

  testWidgets('dragging the island to the ball skips its dwell', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('task-2:success:2', 'ASR ready'),
    );
    await _waitForIsland(tester);
    final start = tester.getCenter(find.text('ASR ready'));
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    final target = Offset(size.width - 44, size.height * .72 + 28);

    await tester.timedDragFrom(
      start,
      target - start,
      const Duration(milliseconds: 450),
    );
    await tester.pumpAndSettle();

    expect(find.text('ASR ready'), findsNothing);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('island dwell pauses while the app is hidden', (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('task-3:success:3', 'TTS ready'),
    );
    await _waitForIsland(tester);
    await tester.pump(const Duration(seconds: 1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('TTS ready'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('notification-island-surface')),
      findsOneWidget,
      reason: 'resume presents the deferred event on the notification island',
    );
    expect(
      find.byKey(const ValueKey('notification-banner-panel')),
      findsNothing,
      reason: 'resume does not open a durable banner directly',
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('TTS ready'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('TTS ready'), findsNothing);
  });

  testWidgets('arrivals stay in the open banner and show a new-items marker', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('task-4:success:4', 'First task ready'),
    );
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey('notification-surface-morph')),
      findsOneWidget,
    );

    await container
        .read(notificationInboxProvider.notifier)
        .add(_payload('task-5:failure:5', 'Second task failed'));
    container.read(notificationAnnouncementProvider.notifier).state++;
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.textContaining('Unread notifications'), findsOneWidget);
    expect(find.text('First task ready'), findsOneWidget);
    expect(find.text('Second task failed'), findsOneWidget);
    expect(find.text('New notifications'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('multi-message banner fits narrow scaled layouts', (
    tester,
  ) async {
    final container = await _pumpOverlay(
      tester,
      viewport: const Size(320, 640),
      textScale: 2,
    );
    for (var index = 0; index < 3; index++) {
      await container.read(notificationInboxProvider.notifier).add(
            _payload(
              'task-$index:success:$index',
              'A long localized task name that can wrap on a narrow screen $index',
            ),
          );
    }
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();

    expect(find.textContaining('Unread notifications'), findsOneWidget);
    final header = find.byIcon(Icons.keyboard_arrow_up);
    final footer = find.text('Mark all read');
    final top = tester.getCenter(header);
    final bottom = tester.getCenter(footer);
    await tester.drag(find.byType(ListView), const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(tester.getCenter(header), top);
    expect(tester.getCenter(footer), bottom);
    await tester.tap(header);
    for (var frame = 0; frame < 24; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview follows the same flow without creating inbox entries', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester, brightness: Brightness.dark);
    container.read(notificationPreviewProvider.notifier).state = true;
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Task completed: ASR'), findsOneWidget);
    expect(container.read(notificationInboxProvider), isEmpty);

    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_up), findsOneWidget);
    expect(container.read(notificationInboxProvider), isEmpty);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('notification-surface-morph')),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_up), findsOneWidget);

    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    expect(container.read(notificationPreviewProvider), isFalse);
    expect(container.read(notificationInboxProvider), isEmpty);
  });

  testWidgets('a missing output keeps its notification unread', (tester) async {
    const taskId = 'missing-output-task';
    final container = await _pumpOverlay(
      tester,
      providerContainer: ProviderContainer(
        overrides: [
          backgroundTasksProvider.overrideWith(
            (ref) => _FixedCompletedTaskNotifier(
              taskId: taskId,
              outputPath: '/tmp/stroom-missing-notification-output.txt',
            ),
          ),
        ],
      ),
    );
    final payload = NotificationPayload(
      eventId: '$taskId:success:1',
      taskId: taskId,
      type: NotificationType.taskCompleted,
      title: 'OCR output',
      typeLabel: 'OCR',
      createdAt: DateTime.utc(2026, 2, 1),
    );
    await _announce(tester, container, payload);
    await _waitForBall(tester);
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open result'));
    await tester.pumpAndSettle();

    expect(container.read(notificationInboxProvider), contains(payload));
  });
  testWidgets(
      'collapse goes through island and a dragged ball retains its height',
      (tester) async {
    final container =
        await _pumpOverlay(tester, viewport: const Size(376, 700));
    await _announce(tester, container, _payload('a:1', 'Finished'));
    await _waitForIsland(tester);
    await tester.tap(find.text('Finished'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Read')).dx,
        greaterThan(tester.getCenter(find.text('Open task')).dx));
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2900));
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 110));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    final bell = find.byIcon(Icons.notifications_active);
    final before = tester.getCenter(bell);
    await tester.drag(bell, const Offset(-258, -160));
    await tester.pumpAndSettle();
    final after = tester.getCenter(bell);
    expect(after.dx, closeTo(44, 1));
    expect(after.dy, closeTo(before.dy - 160, 25));
    expect(container.read(notificationInboxProvider), hasLength(1));
  });

  testWidgets('multi read becomes single and collapse preserves the last event',
      (tester) async {
    final container = await _pumpOverlay(tester);
    await _announce(tester, container, _payload('a:1', 'A'));
    await _announce(tester, container, _payload('b:2', 'B'));
    await _waitForIsland(tester);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read').first);
    await tester.pumpAndSettle();
    expect(find.text('Mark all read'), findsNothing);
    expect(container.read(notificationInboxProvider), hasLength(1));
    await tester.tapAt(const Offset(2, 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('notification-surface-morph')),
      findsNothing,
    );
    expect(find.byIcon(Icons.keyboard_arrow_up), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
    expect(find.byIcon(Icons.notifications_active), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });
}
