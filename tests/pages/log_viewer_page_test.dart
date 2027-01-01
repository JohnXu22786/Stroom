import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/log_viewer_page.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/backup_location_manager.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/web_file_store.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/notification_flow_overlay.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition,
) async {
  for (var attempt = 0; attempt < 300 && !condition(); attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(
    condition(),
    isTrue,
    reason: 'Timed out waiting for the log viewer to reach the expected state.',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    WebFileStore.enableTestMode();
    AppLogService.enableFileLogging();
  });

  MaterialApp localizationTestApp({Locale? locale, required Widget home}) =>
      MaterialApp(
        locale: locale ?? const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: home,
      );

  group('LogViewerPage buffered drain', () {
    for (final brightness in Brightness.values) {
      testWidgets('drains on open and refresh in $brightness', (tester) async {
        SharedPreferences.setMockInitialValues({});
        WebFileStore.enableTestMode();
        AppLogService.reset();
        AppLogService.enableFileLogging();
        addTearDown(AppLogService.reset);
        final writes = <String>[];
        AppLogService.debugFlushEntriesWriter = (lines) async {
          writes.addAll(lines);
          return true;
        };

        unawaited(AppLogService.info('test', 'before open'));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            locale: const Locale('en', 'US'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const LogViewerPage(),
          ),
        );
        await tester.pump();
        expect(writes.single, contains('before open'));

        unawaited(AppLogService.info('test', 'before refresh'));
        await tester.tap(find.byTooltip('Refresh'));
        await tester.pump();
        expect(writes, hasLength(2));
        expect(writes.last, contains('before refresh'));
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('LogViewerPage localization', () {
    testWidgets('shows current-hour log content in the viewer', (
      tester,
    ) async {
      const fileName = 'app_2026-04-12-09.log';
      const content =
          '[2026-04-12 09:00:00.000000] [INFO] [ViewerTest] Visible log entry\n';

      await tester.pumpWidget(
        localizationTestApp(
          home: const LogContentPage(fileName: fileName, content: content),
        ),
      );
      expect(find.textContaining('Visible log entry'), findsOneWidget);
    });

    testWidgets('constrains localized log settings and filter field labels', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        localizationTestApp(
          locale: const Locale('en', 'US'),
          home: const LogContentPage(
            fileName: 'app_2026-11-20-12.log',
            content: 'INFO: log entry',
          ),
        ),
      );
      await tester.tap(find.byTooltip('Filter log entries'));
      await tester.pumpAndSettle();

      final filterLabels = tester
          .widgetList<ConstrainedText>(find.byType(ConstrainedText))
          .map((label) => label.data)
          .toSet();
      expect(filterLabels, containsAll(['Keyword', 'Source', 'Level']));

      await tester.pumpWidget(
        localizationTestApp(
          locale: const Locale('en', 'US'),
          home: const LogViewerPage(),
        ),
      );
      await tester.tap(find.byTooltip('Log settings'));
      await _pumpUntil(
        tester,
        () => tester.any(find.text('Application log settings')),
      );

      final settingsLabels = tester
          .widgetList<ConstrainedText>(find.byType(ConstrainedText))
          .map((label) => label.data)
          .toSet();
      expect(
        settingsLabels,
        containsAll([
          'Keep logs for',
          'Minimum detail level',
          'Maximum log storage',
        ]),
      );
    });

    testWidgets('log content app bar keeps full labels at narrow widths', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const fileName = 'application_log_with_a_long_filename_2026-11-20-12.log';
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            locale: const Locale('en', 'US'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.8),
              ),
              child: child!,
            ),
            home: const LogContentPage(
              fileName: fileName,
              content: 'INFO: log entry',
            ),
          ),
        );
        await tester.pump();

        final constrainedLabels = tester.widgetList<ConstrainedText>(
          find.byType(ConstrainedText),
        );
        expect(
          constrainedLabels.map((label) => label.data),
          contains(fileName),
        );
        expect(
          constrainedLabels.map((label) => label.data),
          contains('1 line'),
        );
        expect(find.byType(FittedBox), findsNothing);
        expect(
          tester.widget<AppBar>(find.byType(AppBar)).toolbarHeight,
          greaterThan(kToolbarHeight),
        );
        expect(find.byTooltip('Filter log entries'), findsOneWidget);
        expect(find.byTooltip('Copy all'), findsOneWidget);
        expect(find.byTooltip('Raw view'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('localizes log viewer page chrome in English and Chinese', (
      tester,
    ) async {
      for (final locale in [
        const Locale('en', 'US'),
        const Locale('zh', 'CN'),
      ]) {
        await tester.pumpWidget(
          localizationTestApp(locale: locale, home: const LogViewerPage()),
        );

        final isEnglish = locale.languageCode == 'en';
        expect(
          find.text(isEnglish ? 'Application logs' : '应用日志'),
          findsOneWidget,
        );
        expect(find.byTooltip(isEnglish ? 'Refresh' : '刷新'), findsOneWidget);
        expect(
          find.byTooltip(isEnglish ? 'Clean up old logs' : '清理旧日志'),
          findsOneWidget,
        );
        expect(
          find.text(
            isEnglish
                ? 'Log retention: Only the most recent 15 days are kept. Logs older than 15 days are cleaned automatically.'
                : '日志保留期限：只保留最近 15 天的日志，超过 15 天会自动清理。',
          ),
          findsOneWidget,
        );
        final appLocalizations = AppLocalizations.of(
          tester.element(find.byType(LogViewerPage)),
        )!;
        expect(
          appLocalizations.appLogAutoRefresh(1),
          isEnglish
              ? 'Refreshing automatically (attempt 1)...'
              : '正在自动刷新（第 1 次）...',
        );
        expect(
          appLocalizations.appLogAutoRefresh(2),
          isEnglish
              ? 'Refreshing automatically (attempts 2)...'
              : '正在自动刷新（第 2 次）...',
        );
      }
    });

    testWidgets('deletes visible SAF fallback logs from app storage', (
      tester,
    ) async {
      const fileName = 'app_2026-01-01-10.log';
      const safChannel = MethodChannel('com.johntsui.stroom/saf');
      final logRoot = Directory.systemTemp.createTempSync('log_viewer_');
      final fallbackLog = File('${logRoot.path}/$fileName');
      fallbackLog.writeAsStringSync('fallback log');
      final remainingLog = File('${logRoot.path}/app_2026-01-01-11.log');
      remainingLog.writeAsStringSync('remaining log');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'backup_saf_uri',
        'content://provider/tree/documents',
      );
      BackupLocationManager.debugIsAndroidOverride = true;
      BackupLocationManager.debugAppLocalLogsRootPath = logRoot.path;
      BackupLocationManager.debugPendingLogRootPath = logRoot.path;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        safChannel,
        (call) async {
          if (call.method == 'listLogs') return <String>[];
          if (call.method == 'listLogMetadata') return <Map<String, Object>>[];
          if (call.method == 'deleteLog') return true;
          throw MissingPluginException('Unexpected SAF method: ${call.method}');
        },
      );
      addTearDown(() async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          safChannel,
          null,
        );
        BackupLocationManager.debugIsAndroidOverride = null;
        BackupLocationManager.debugAppLocalLogsRootPath = null;
        BackupLocationManager.debugPendingLogRootPath = null;
        logRoot.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        localizationTestApp(
          locale: const Locale('en', 'US'),
          home: const LogViewerPage(),
        ),
      );
      await _pumpUntil(tester, () => tester.any(find.text(fileName)));
      expect(find.text(fileName), findsOneWidget);

      final deleteAction = find.descendant(
        of: find.ancestor(
          of: find.text(fileName),
          matching: find.byType(ListTile),
        ),
        matching: find.byTooltip('Delete'),
      );
      await tester.tap(deleteAction);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await _pumpUntil(
        tester,
        () =>
            !tester.any(find.text(fileName)) &&
            tester.any(find.text('app_2026-01-01-11.log')),
      );

      expect(fallbackLog.existsSync(), isFalse);
      expect(remainingLog.existsSync(), isTrue);
      expect(find.text(fileName), findsNothing);
    });

    testWidgets('localizes and refreshes after an unconfirmed deletion', (
      tester,
    ) async {
      const fileName = 'app_2026-01-01-10.log';
      const safChannel = MethodChannel('com.johntsui.stroom/saf');
      final logRoot = Directory.systemTemp.createTempSync('log_viewer_');
      final fallbackLog = File('${logRoot.path}/$fileName');
      fallbackLog.writeAsStringSync('fallback log');
      final remainingLog = File('${logRoot.path}/app_2026-01-01-11.log');
      remainingLog.writeAsStringSync('remaining log');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'backup_saf_uri',
        'content://provider/tree/documents',
      );
      BackupLocationManager.debugIsAndroidOverride = true;
      BackupLocationManager.debugAppLocalLogsRootPath = logRoot.path;
      BackupLocationManager.debugPendingLogRootPath = logRoot.path;
      var listCalls = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        safChannel,
        (call) async {
          if (call.method == 'listLogs') {
            listCalls++;
            if (listCalls == 1) return <String>[];
            if (listCalls == 2) throw PlatformException(code: 'list_failed');
            return <String>[];
          }
          if (call.method == 'listLogMetadata') return <Map<String, Object>>[];
          if (call.method == 'deleteLog') return false;
          throw MissingPluginException('Unexpected SAF method: ${call.method}');
        },
      );
      addTearDown(() async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          safChannel,
          null,
        );
        BackupLocationManager.debugIsAndroidOverride = null;
        BackupLocationManager.debugAppLocalLogsRootPath = null;
        BackupLocationManager.debugPendingLogRootPath = null;
        logRoot.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        localizationTestApp(
          locale: const Locale('zh', 'CN'),
          home: const LogViewerPage(),
        ),
      );
      await _pumpUntil(tester, () => tester.any(find.text(fileName)));
      expect(find.text(fileName), findsOneWidget);

      final deleteAction = find.descendant(
        of: find.ancestor(
          of: find.text(fileName),
          matching: find.byType(ListTile),
        ),
        matching: find.byTooltip('删除'),
      );
      await tester.tap(deleteAction);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await _pumpUntil(
        tester,
        () =>
            tester.any(find.text('无法确认删除结果。')) &&
            !tester.any(find.text(fileName)),
      );

      expect(fallbackLog.existsSync(), isFalse);
      expect(remainingLog.existsSync(), isTrue);
      expect(find.text(fileName), findsNothing);
      expect(find.text('无法确认删除结果。'), findsOneWidget);
    });

    testWidgets('does not refresh from feedback after its page is popped', (
      tester,
    ) async {
      const fileName = 'app_2026-01-01-10.log';
      const safChannel = MethodChannel('com.johntsui.stroom/saf');
      final navigatorKey = GlobalKey<NavigatorState>();
      final logRoot = Directory.systemTemp.createTempSync('log_viewer_');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'backup_saf_uri',
        'content://provider/tree/documents',
      );
      BackupLocationManager.debugIsAndroidOverride = true;
      BackupLocationManager.debugAppLocalLogsRootPath = logRoot.path;
      BackupLocationManager.debugPendingLogRootPath = logRoot.path;
      var listCalls = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        safChannel,
        (call) async {
          if (call.method == 'listLogs') {
            listCalls++;
            return [fileName];
          }
          if (call.method == 'listLogMetadata') {
            return <Map<String, Object>>[];
          }
          if (call.method == 'readLog') return null;
          throw MissingPluginException('Unexpected SAF method: ${call.method}');
        },
      );
      addTearDown(() async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          safChannel,
          null,
        );
        BackupLocationManager.debugIsAndroidOverride = null;
        BackupLocationManager.debugAppLocalLogsRootPath = null;
        BackupLocationManager.debugPendingLogRootPath = null;
        logRoot.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            navigatorKey: navigatorKey,
            locale: const Locale('en', 'US'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (context, child) => Stack(
              fit: StackFit.expand,
              children: [
                child ?? const SizedBox.shrink(),
                NotificationFlowOverlay(navigatorKey: navigatorKey),
              ],
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const LogViewerPage(),
                      ),
                    ),
                    child: const Text('Open logs'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open logs'));
      await _pumpUntil(tester, () => tester.any(find.text(fileName)));
      await tester.tap(find.text(fileName));
      await _pumpUntil(tester, () => tester.any(find.text('Refresh')));
      await tester.pump(const Duration(milliseconds: 500));

      expect(navigatorKey.currentState!.canPop(), isTrue);
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(find.text('Open logs'), findsOneWidget);
      expect(find.byType(LogViewerPage), findsNothing);
      expect(find.text('Refresh'), findsOneWidget);
      final listCallsBeforeFeedbackAction = listCalls;

      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(find.text('Refresh'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(listCalls, listCallsBeforeFeedbackAction);
    });

    testWidgets('does not refresh after the page is disposed during deletion', (
      tester,
    ) async {
      const fileName = 'app_2026-01-01-10.log';
      const safChannel = MethodChannel('com.johntsui.stroom/saf');
      final deleteCompleter = Completer<bool>();
      var deleteStarted = false;
      final logRoot = Directory.systemTemp.createTempSync('log_viewer_');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'backup_saf_uri',
        'content://provider/tree/documents',
      );
      BackupLocationManager.debugIsAndroidOverride = true;
      BackupLocationManager.debugAppLocalLogsRootPath = logRoot.path;
      BackupLocationManager.debugPendingLogRootPath = logRoot.path;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        safChannel,
        (call) async {
          if (call.method == 'listLogs') return [fileName];
          if (call.method == 'listLogMetadata') {
            return <Map<String, Object>>[];
          }
          if (call.method == 'deleteLog') {
            deleteStarted = true;
            return deleteCompleter.future;
          }
          throw MissingPluginException('Unexpected SAF method: ${call.method}');
        },
      );
      addTearDown(() async {
        if (!deleteCompleter.isCompleted) deleteCompleter.complete(false);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          safChannel,
          null,
        );
        BackupLocationManager.debugIsAndroidOverride = null;
        BackupLocationManager.debugAppLocalLogsRootPath = null;
        BackupLocationManager.debugPendingLogRootPath = null;
        logRoot.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        localizationTestApp(
          locale: const Locale('en', 'US'),
          home: const LogViewerPage(),
        ),
      );
      await _pumpUntil(tester, () => tester.any(find.text(fileName)));
      expect(find.text(fileName), findsOneWidget);
      await tester.tap(find.byTooltip('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      for (var attempt = 0; attempt < 5 && !deleteStarted; attempt++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(deleteStarted, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      deleteCompleter.complete(false);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'localizes log content actions and status without changing filename or raw content',
      (tester) async {
        const fileName = 'user-provided.log';
        const rawContent = '[ERROR] Keep this exact user log content: 原样保留';
        final platformCalls = <MethodCall>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            platformCalls.add(call);
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        for (final locale in [
          const Locale('en', 'US'),
          const Locale('zh', 'CN'),
        ]) {
          await tester.pumpWidget(
            localizationTestApp(
              locale: locale,
              home: LogContentPage(
                key: ValueKey(locale.languageCode),
                fileName: fileName,
                content: rawContent,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final isEnglish = locale.languageCode == 'en';
          expect(find.text(fileName), findsOneWidget);
          expect(find.text(isEnglish ? '1 line' : '共 1 行'), findsOneWidget);
          expect(
            find.byTooltip(isEnglish ? 'Raw view' : '原始视图'),
            findsOneWidget,
          );
          await tester.tap(find.byTooltip(isEnglish ? 'Raw view' : '原始视图'));
          await tester.pumpAndSettle();
          expect(find.text(rawContent), findsOneWidget);

          await tester.tap(find.byTooltip(isEnglish ? 'Copy all' : '复制全文'));
          await tester.pumpAndSettle();
          final copyCall = platformCalls
              .where((call) => call.method == 'Clipboard.setData')
              .lastOrNull;
          expect(copyCall, isNotNull);
          expect((copyCall!.arguments as Map)['text'], rawContent);
          expect(
            find.text(isEnglish ? 'Copied all log content' : '已复制全部日志内容'),
            findsOneWidget,
          );
        }
      },
    );
  });

  // ==================================================================
  // LogContentPage — auto-scroll behavior
  // ==================================================================
  //
  // Requirement: the page scrolls to the bottom exactly once when it
  // is entered (so the newest log lines at the end of the file are
  // visible). Switching between the rendered (structured) and plain
  // text (raw) views must NOT re-scroll to the bottom — that would
  // yank the reader away from the lines they were reading.

  /// Build a log file body with [lineCount] well-formed log lines
  /// (each ending with a newline, as the log writer produces).
  String buildLogContent(int lineCount) {
    final buffer = StringBuffer();
    for (var i = 0; i < lineCount; i++) {
      buffer.writeln('[2024-01-01 00:00:00] [INFO] [TestSource] line $i');
    }
    return buffer.toString();
  }

  /// The scroll position of the page's own scrollable (the ListView or
  /// SingleChildScrollView). SelectableText lines contain inner scrollables,
  /// so the outermost one (first in tree order) is the page scrollable.
  ScrollPosition currentPosition(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;

  /// A point inside the view's left padding strip, where a drag reliably
  /// reaches the scrollable — dragging on a SelectableText row would hand
  /// the gesture to the text's own recognizer instead of the scrollable.
  /// The x is derived from the view's actual padding so the drag keeps
  /// working if the padding changes.
  Offset paddingStripPoint(WidgetTester tester, Finder viewFinder) {
    final Widget view = tester.widget(viewFinder);
    final EdgeInsetsGeometry? padding = switch (view) {
      ListView listView => listView.padding,
      SingleChildScrollView scrollView => scrollView.padding,
      _ => null,
    };
    final double padLeft = padding?.resolve(TextDirection.ltr).left ?? 0;
    return tester.getTopLeft(viewFinder) + Offset(padLeft / 2, 200);
  }

  group('LogContentPage — auto-scroll behavior', () {
    testWidgets('structured view scrolls to bottom on entry', (tester) async {
      await tester.pumpWidget(
        localizationTestApp(
          home: LogContentPage(
            fileName: 'app_2024-01-01-00.log',
            content: buildLogContent(500),
          ),
        ),
      );

      final position = currentPosition(tester);
      expect(
        position.maxScrollExtent,
        greaterThan(0),
        reason: '500 lines must overflow the viewport',
      );
      expect(
        position.pixels,
        greaterThanOrEqualTo(position.maxScrollExtent - 2),
        reason: 'After entering the page, the view must be scrolled '
            'to the bottom (latest log lines)',
      );
    });

    testWidgets('first toggle to raw view keeps the reading position', (
      tester,
    ) async {
      await tester.pumpWidget(
        localizationTestApp(
          home: LogContentPage(
            fileName: 'app_2024-01-01-00.log',
            content: buildLogContent(500),
          ),
        ),
      );
      // Entry auto-scroll: structured view is at the bottom.
      final bottomOffset = currentPosition(tester).pixels;

      // Scroll the structured view up to the middle so the reading
      // position is far from the bottom. (Drag DOWN = positive dy.)
      await tester.dragFrom(
        paddingStripPoint(tester, find.byType(ListView)),
        const Offset(0, 4000),
      );
      await tester.pump();
      final structuredOffset = currentPosition(tester).pixels;
      expect(
        structuredOffset,
        lessThan(bottomOffset - 3000),
        reason: 'the drag must move the reading position away from '
            'the bottom',
      );

      await tester.tap(find.byTooltip('原始视图'));
      await tester.pump();

      final position = currentPosition(tester);
      expect(
        position.maxScrollExtent,
        greaterThan(0),
        reason: 'raw content must overflow the viewport for this test',
      );
      // The raw view was never shown before: it maps proportionally to
      // the structured reading position — it must not be yanked to the
      // top of the file nor to the bottom (latest logs).
      expect(
        position.pixels,
        greaterThan(0),
        reason: 'switching modes must not jump to the top of the file',
      );
      expect(
        position.pixels,
        lessThan(position.maxScrollExtent - 2000),
        reason: 'switching modes must not scroll to the bottom — only '
            'the initial page entry may auto-scroll',
      );
      final expectedProportional =
          structuredOffset / bottomOffset * position.maxScrollExtent;
      expect(
        (position.pixels - expectedProportional).abs(),
        lessThan(300),
        reason: 'a never-shown view should open at the same log region '
            'the user was reading',
      );
    });

    testWidgets('toggling back to structured view keeps its scroll position', (
      tester,
    ) async {
      await tester.pumpWidget(
        localizationTestApp(
          home: LogContentPage(
            fileName: 'app_2024-01-01-00.log',
            content: buildLogContent(500),
          ),
        ),
      );
      // Entry auto-scrolled to the bottom.
      final bottomOffset = currentPosition(tester).pixels;

      // Scroll well away from the bottom so that a buggy "re-scroll to
      // bottom" on mode switch is clearly detectable. (Lazy lists refine
      // their maxScrollExtent as items build, so keep assertions to a
      // generous tolerance.) Note: dragging DOWN (positive dy) scrolls
      // toward the top.
      await tester.dragFrom(
        paddingStripPoint(tester, find.byType(ListView)),
        const Offset(0, 4000),
      );
      await tester.pump();
      final draggedOffset = currentPosition(tester).pixels;
      expect(
        draggedOffset,
        lessThan(bottomOffset - 3000),
        reason: 'the drag must move the view well away from the bottom',
      );

      await tester.tap(find.byTooltip('原始视图'));
      await tester.pump();
      await tester.tap(find.byTooltip('结构化视图'));
      await tester.pump();

      final restoredOffset = currentPosition(tester).pixels;
      expect(
        (restoredOffset - draggedOffset).abs(),
        lessThan(100),
        reason: 'Mode switches must never move the scroll position',
      );
      expect(
        restoredOffset,
        lessThan(bottomOffset - 3000),
        reason: 'after toggling back, the view must still be far from '
            'the bottom — it must not be yanked to the latest logs',
      );
    });

    testWidgets('raw view restores its scroll position after toggling back', (
      tester,
    ) async {
      await tester.pumpWidget(
        localizationTestApp(
          home: LogContentPage(
            fileName: 'app_2024-01-01-00.log',
            content: buildLogContent(500),
          ),
        ),
      );
      // Entry auto-scroll happened in the structured view; the first raw
      // toggle maps proportionally to it (the bottom of the file).
      await tester.tap(find.byTooltip('原始视图'));
      await tester.pump();
      final rawBottom = currentPosition(tester).pixels;
      expect(
        rawBottom,
        greaterThan(0),
        reason: 'first raw view must open at the structured position',
      );

      // Scroll the raw view up to the middle. (Drag DOWN = positive dy
      // scrolls toward the top.)
      await tester.dragFrom(
        paddingStripPoint(tester, find.byType(SingleChildScrollView)),
        const Offset(0, 4000),
      );
      await tester.pump();
      final rawOffset = currentPosition(tester).pixels;
      expect(
        rawOffset,
        lessThan(rawBottom - 3000),
        reason: 'the drag must move the raw view away from the bottom',
      );

      await tester.tap(find.byTooltip('结构化视图'));
      await tester.pump();
      await tester.tap(find.byTooltip('原始视图'));
      await tester.pump();

      final restoredRawOffset = currentPosition(tester).pixels;
      expect(
        (restoredRawOffset - rawOffset).abs(),
        lessThan(100),
        reason: 'the raw view must be restored to the position the user '
            'was reading, not to the top or the bottom',
      );
    });
  });

  // ==================================================================
  // LogContentPage — layout
  // ==================================================================

  group('LogContentPage — layout', () {
    testWidgets('structured view renders level icons for a large mixed log', (
      tester,
    ) async {
      final buffer = StringBuffer();
      for (var i = 0; i < 5000; i++) {
        switch (i % 4) {
          case 0:
            buffer.writeln('[2024-01-01 00:00:00] [ERROR] [S] boom $i');
          case 1:
            buffer.writeln('[2024-01-01 00:00:01] [WARN] [S] warn $i');
          case 2:
            buffer.writeln('[2024-01-01 00:00:02] [INFO] [S] info $i');
          default:
            buffer.writeln('[2024-01-01 00:00:03] [DEBUG] [S] debug $i');
        }
      }
      // A stack-trace style line with no level marker.
      buffer.writeln('   at package:stroom/src.dart line 42');
      // A blank line (must be skipped without error).
      buffer.writeln();

      await tester.pumpWidget(
        localizationTestApp(
          home: LogContentPage(
            fileName: 'app_2024-01-01-00.log',
            content: buffer.toString(),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.error_outline), findsWidgets);
      expect(find.byIcon(Icons.warning_amber_rounded), findsWidgets);
      expect(find.byIcon(Icons.info_outline), findsWidgets);
      expect(find.byIcon(Icons.bug_report_outlined), findsWidgets);
      // Level colors are mapped by the parser — assert on whichever
      // ERROR/WARN lines happen to be visible after the entry auto-scroll.
      SelectableText firstVisibleLevelLine(String level) => tester.widget(
            find
                .byWidgetPredicate(
                  (w) =>
                      w is SelectableText &&
                      w.data?.contains('[$level]') == true,
                )
                .first,
          );
      expect(firstVisibleLevelLine('ERROR').style?.color, Colors.red);
      expect(firstVisibleLevelLine('WARN').style?.color, Colors.orange);
    });
  });

  // ==================================================================
  // LogContentPage — actions
  // ==================================================================

  group('LogContentPage — actions', () {
    testWidgets('source filters parse fractional log timestamps', (
      tester,
    ) async {
      const content =
          '[2024-01-01 00:00:00.000001] [INFO] [PreciseSource] fractional entry\n'
          '[2024-01-01 00:00:01] [ERROR] [OtherSource] other entry';
      await tester.pumpWidget(
        localizationTestApp(
          locale: const Locale('en', 'US'),
          home: const LogContentPage(
            fileName: 'app_2024-01-01-00.log',
            content: content,
          ),
        ),
      );

      await tester.tap(find.byTooltip('Filter log entries'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), 'PreciseSource');
      await tester.pumpAndSettle();

      expect(find.textContaining('fractional entry'), findsOneWidget);
      expect(find.textContaining('other entry'), findsNothing);
      expect(find.text('1 of 2 lines'), findsOneWidget);
    });

    testWidgets('shows line count in the AppBar', (tester) async {
      await tester.pumpWidget(
        localizationTestApp(
          home: LogContentPage(
            fileName: 'app_2024-01-01-00.log',
            content: buildLogContent(500),
          ),
        ),
      );
      // 500 written lines + trailing newline must report exactly 500.
      expect(find.text('共 500 行'), findsOneWidget);
    });

    testWidgets(
        'line count handles empty content and missing trailing '
        'newline', (tester) async {
      // Empty content: 0 lines.
      await tester.pumpWidget(
        localizationTestApp(
          home: LogContentPage(fileName: 'f.log', content: ''),
        ),
      );
      expect(find.text('共 0 行'), findsOneWidget);
    });

    testWidgets('line count without trailing newline is exact', (tester) async {
      // No trailing newline: 'a\nb' is exactly 2 lines.
      await tester.pumpWidget(
        localizationTestApp(
          home: LogContentPage(fileName: 'f.log', content: 'a\nb'),
        ),
      );
      expect(find.text('共 2 行'), findsOneWidget);
    });

    testWidgets('copy action copies the full content to the clipboard', (
      tester,
    ) async {
      final content = buildLogContent(3);
      final platformCalls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          platformCalls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.pumpWidget(
        localizationTestApp(
          home: LogContentPage(
            fileName: 'app_2024-01-01-00.log',
            content: content,
          ),
        ),
      );

      await tester.tap(find.byTooltip('复制全文'));
      await tester.pump();

      final copyCall = platformCalls
          .where((c) => c.method == 'Clipboard.setData')
          .lastOrNull;
      expect(
        copyCall,
        isNotNull,
        reason: 'copy button must write to the clipboard',
      );
      expect((copyCall!.arguments as Map)['text'], content);
      expect(find.text('已复制全部日志内容'), findsOneWidget);
    });
  });
}
