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
    final output = Directory('docs/qa/notification_flow')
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
  expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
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

    expect(Directory('docs/qa/notification_flow').existsSync(), isTrue);
  });
}
