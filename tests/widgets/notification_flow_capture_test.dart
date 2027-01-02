import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/widgets/notification_flow_overlay.dart';

import '../qa/round14_qa_font_loader.dart';

class _ExampleTasks extends BackgroundTaskNotifier {
  _ExampleTasks(String theme) {
    state = [
      BackgroundTask(
          id: '$theme-task-1',
          type: BackgroundTaskType.asr,
          title: 'Subtitle translation finished',
          status: TaskStatus.completed,
          downloadedFilePath: 'example.srt'),
      BackgroundTask(
          id: '$theme-task-2',
          type: BackgroundTaskType.audioSeparation,
          title: 'Audio separation stopped',
          status: TaskStatus.failed),
    ];
  }
}

const _captureKey = Key('notification-flow-capture');

Future<void> _writeCapture(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) throw StateError('Could not encode $name screenshot.');
    final output = Directory('/tmp/stroom-notification-captures')
      ..createSync(recursive: true);
    await File('${output.path}/$name.png').writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  });
}

Future<void> _captureTheme(WidgetTester tester, Brightness brightness) async {
  SharedPreferences.setMockInitialValues({});
  final themeName = brightness == Brightness.dark ? 'dark' : 'light';
  final container = ProviderContainer(overrides: [
    backgroundTasksProvider.overrideWith((ref) => _ExampleTasks(themeName))
  ]);
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: _captureKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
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
              padding: const EdgeInsets.only(top: 24, bottom: 24),
              viewPadding: const EdgeInsets.only(top: 24, bottom: 24),
            ),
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
    ),
  );

  await container.read(notificationInboxProvider.notifier).add(
        NotificationPayload(
          eventId: '$themeName-success-1',
          taskId: '$themeName-task-1',
          type: NotificationType.taskCompleted,
          title: 'Subtitle translation finished',
          typeLabel: 'ASR',
          createdAt: DateTime.utc(2026, 2, 1),
        ),
      );
  await container.read(notificationInboxProvider.notifier).add(
        NotificationPayload(
          eventId: '$themeName-failure-2',
          taskId: '$themeName-task-2',
          type: NotificationType.taskFailed,
          title: 'Audio separation stopped',
          typeLabel: 'Audio separation',
          createdAt: DateTime.utc(2026, 2, 2),
        ),
      );
  container.read(notificationAnnouncementProvider.notifier).state++;
  await tester.pump();
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('notification-island-surface')),
      findsOneWidget);
  await _writeCapture(tester, 'notification-flow-island-$themeName');

  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(milliseconds: 500));
  await _writeCapture(tester, 'notification-flow-ball-$themeName');

  await tester.tap(find.byIcon(Icons.notifications_active));
  await tester.pumpAndSettle();
  await _writeCapture(tester, 'notification-flow-banner-$themeName');
  expect(tester.takeException(), isNull);
  await tester.tap(find.text('Read').first);
  await tester.pumpAndSettle();
  expect(find.text('Open result'), findsOneWidget);
  await _writeCapture(tester, 'notification-flow-single-$themeName');
  await tester.pumpWidget(const SizedBox.shrink());
  container.dispose();
}

Future<void> _captureUpdate(
  WidgetTester tester,
  Brightness brightness,
  NotificationType type,
) async {
  SharedPreferences.setMockInitialValues({});
  final themeName = brightness == Brightness.dark ? 'dark' : 'light';
  final ready = type == NotificationType.updateReady;
  final container = ProviderContainer();
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: RepaintBoundary(
      key: _captureKey,
      child: MaterialApp(
        locale: const Locale('en'),
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: brightness,
          ),
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [
            child ?? const SizedBox.shrink(),
            NotificationFlowOverlay(navigatorKey: navigatorKey),
          ],
        ),
        home: const Scaffold(body: Text('Task list')),
      ),
    ),
  ));
  final strings = AppLocalizations.of(tester.element(find.text('Task list')))!;
  final title =
      ready ? strings.appUpdateReadyTitle : strings.appUpdateFailedTitle;
  await container.read(notificationInboxProvider.notifier).add(
        NotificationPayload(
          source: NotificationSource.appUpdate,
          targetId: 'app-update',
          eventId: 'capture-${themeName}-${type.name}',
          type: type,
          title: title,
          typeLabel: 'v0.5.8',
          error: ready ? null : 'Connection failed',
        ),
      );
  container.read(notificationAnnouncementProvider.notifier).state++;
  await tester.pump();
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('notification-island-surface')),
      findsOneWidget);
  expect(find.text(title), findsOneWidget);
  await _writeCapture(tester, 'update-$themeName-${type.name}-compact');
  await tester.tap(find.byKey(const ValueKey('notification-island-surface')));
  await tester.pumpAndSettle();
  expect(find.textContaining('v0.5.8'), findsOneWidget);
  expect(find.text(ready ? 'View update' : 'Retry download'), findsOneWidget);
  await _writeCapture(tester, 'update-$themeName-${type.name}-expanded');
  await tester.pumpWidget(const SizedBox.shrink());
  container.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capture light and dark notification flow states', (
    tester,
  ) async {
    await loadRound14QaFonts();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _captureTheme(tester, Brightness.light);
    await _captureTheme(tester, Brightness.dark);
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final type in [
        NotificationType.updateReady,
        NotificationType.updateFailed,
      ]) {
        await _captureUpdate(tester, brightness, type);
      }
    }

    expect(Directory('/tmp/stroom-notification-captures').existsSync(), isTrue);
  });
}
