import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/widgets/notification_flow_overlay.dart';

NotificationPayload _payload(String eventId, String title) =>
    NotificationPayload(
      eventId: eventId,
      taskId: eventId.split(':').first,
      type: NotificationType.taskCompleted,
      title: title,
      typeLabel: 'OCR',
      createdAt: DateTime.utc(2026, 2, 1),
    );

Future<ProviderContainer> _pumpOverlay(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  Size? viewport,
  double textScale = 1,
  ProviderContainer? providerContainer,
}) async {
  if (viewport != null) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = viewport;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  SharedPreferences.setMockInitialValues({});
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
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child ?? const SizedBox.shrink(),
              NotificationFlowOverlay(navigatorKey: navigatorKey),
            ],
          ),
        ),
        home: const Scaffold(body: Center(child: Text('Task list'))),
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
  NotificationPayload payload,
) async {
  await container.read(notificationInboxProvider.notifier).add(payload);
  container.read(notificationAnnouncementProvider.notifier).state++;
  await tester.pump();
}

void main() {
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
    expect(find.text('OCR ready'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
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

  testWidgets('dragging the island to the ball skips its dwell', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester);
    await _announce(
      tester,
      container,
      _payload('task-2:success:2', 'ASR ready'),
    );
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
    await tester.pump(const Duration(seconds: 1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('TTS ready'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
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
    await tester.tap(find.text('First task ready'));
    await tester.pumpAndSettle();

    await container
        .read(notificationInboxProvider.notifier)
        .add(_payload('task-5:failure:5', 'Second task failed'));
    container.read(notificationAnnouncementProvider.notifier).state++;
    await tester.pump();

    expect(find.textContaining('Unread notifications'), findsOneWidget);
    expect(find.text('First task ready'), findsOneWidget);
    expect(find.text('Second task failed'), findsOneWidget);
    expect(find.text('New notifications'), findsOneWidget);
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
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview follows the same flow without creating inbox entries', (
    tester,
  ) async {
    final container = await _pumpOverlay(tester, brightness: Brightness.dark);
    container.read(notificationPreviewProvider.notifier).state = true;
    await tester.pump();
    await tester.pump();
    expect(find.text('Task completed: ASR'), findsOneWidget);
    expect(container.read(notificationInboxProvider), isEmpty);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byIcon(Icons.notifications_active));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.keyboard_arrow_up), findsOneWidget);
    expect(container.read(notificationInboxProvider), isEmpty);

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
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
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
    await tester.tap(find.text('Finished'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Read')).dx,
        greaterThan(tester.getCenter(find.text('Open task')).dx));
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2900));
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 110));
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
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read').first);
    await tester.pumpAndSettle();
    expect(find.text('Mark all read'), findsNothing);
    expect(container.read(notificationInboxProvider), hasLength(1));
    await tester.tapAt(const Offset(2, 2));
    await tester.pump();
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
  });
}
