import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/application.dart';
import 'package:stroom/providers/locale_provider.dart';
import 'package:stroom/providers/update_provider.dart';
import 'package:stroom/providers/theme_provider.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/home_page.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/services/notification_service.dart';

class _OfflineUpdateNotifier extends UpdateNotifier {
  _OfflineUpdateNotifier() : super();

  @override
  Future<void> checkForUpdate({bool silent = false, bool manual = true}) async {
    state = silent ? const UpdateState() : const UpdateState(error: 'offline');
  }
}

class _ReadyRestoreUpdateNotifier extends UpdateNotifier {
  bool restoreCalled = false;

  @override
  Future<void> checkForUpdate({bool silent = false, bool manual = true}) async {
    state = const UpdateState(
      updateAvailable: true,
      latestVersion: '0.2.15',
    );
  }

  @override
  Future<void> cleanupStaleInstallerFiles({
    Map<String, String> resumableAttempts = const {},
  }) async {}

  @override
  Future<bool> restoreCompletedUpdateAttempt({
    required String attemptId,
    required String version,
  }) async {
    restoreCalled = true;
    state = UpdateState(
      updateAvailable: true,
      latestVersion: version,
      downloadComplete: true,
      downloadedFilePath: '/tmp/staged-update.zip',
      updateAttemptId: attemptId,
    );
    return true;
  }
}

/// Advances the test binding through the valid lifecycle state machine to
/// [AppLifecycleState.resumed]. Direct resumed transitions from paused/hidden
/// trip the assertions in Flutter's [AppLifecycleListener] observers.
void _resumeAppLifecycle(WidgetTester tester) {
  final binding = tester.binding;
  switch (binding.lifecycleState) {
    case AppLifecycleState.resumed:
      return;
    case AppLifecycleState.inactive:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    case AppLifecycleState.hidden:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    case AppLifecycleState.paused:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    case AppLifecycleState.detached:
    case null:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }
}

/// Advances the test binding through the valid lifecycle state machine to
/// [AppLifecycleState.paused].
void _pauseAppLifecycle(WidgetTester tester) {
  final binding = tester.binding;
  switch (binding.lifecycleState) {
    case AppLifecycleState.paused:
      return;
    case AppLifecycleState.hidden:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    case AppLifecycleState.inactive:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    case AppLifecycleState.resumed:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    case AppLifecycleState.detached:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    case null:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  }
}

/// Leaves the resumed state so process-wide resume-only maintenance timers are
/// cancelled before the widget tree is torn down.
void _leaveResumedLifecycle(WidgetTester tester) {
  final binding = tester.binding;
  switch (binding.lifecycleState) {
    case AppLifecycleState.resumed:
    case AppLifecycleState.hidden:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    case AppLifecycleState.paused:
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    case AppLifecycleState.inactive:
    case AppLifecycleState.detached:
    case null:
      break;
  }
}

/// Creates a mock [Dio] that returns the given [jsonResponse] wrapped in
/// a list (matching the [/releases] array response from the unified endpoint).
Dio _createMockDio(String jsonResponse, {int statusCode = 200}) {
  final dio = Dio(BaseOptions());
  dio.interceptors.add(InterceptorsWrapper(
    onRequest: (options, handler) {
      handler.resolve(
        Response(
          requestOptions: options,
          statusCode: statusCode,
          data: statusCode == 200
              ? jsonDecode('[$jsonResponse]') as List<dynamic>
              : jsonResponse,
        ),
      );
    },
  ));
  return dio;
}

/// Build a GitHub releases API response for the given tag.
String _githubRelease(String tagName,
    {String body = '',
    String? htmlUrl,
    List<Map<String, String>>? assets,
    String publishedAt = '2024-01-15T10:00:00Z'}) {
  htmlUrl ??= 'https://github.com/JohnXu22786/Stroom/releases/tag/$tagName';
  final assetsJson = assets != null
      ? ',\n  "assets": [${assets.map((a) => '{\n      "name": "${a['name']}",\n      "browser_download_url": "${a['browser_download_url']}"\n    }').join(',\n    ')}]'
      : '';
  return '''
{
  "tag_name": "$tagName",
  "published_at": "$publishedAt",
  "body": "$body",
  "html_url": "$htmlUrl"$assetsJson
}
''';
}

/// Build a list of release assets for all platforms.
List<Map<String, String>> _allPlatformAssets(String tagName) {
  final version = tagName.replaceAll(RegExp(r'^v'), '');
  return [
    {
      'name': 'stroom-android-release-v$version.apk',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-android-release-v$version.apk'
    },
    {
      'name': 'stroom-windows-x64-installer-v$version.exe',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-windows-x64-installer-v$version.exe'
    },
    {
      'name': 'stroom-macos-arm64-release-v$version.zip',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-macos-arm64-release-v$version.zip'
    },
    {
      'name': 'stroom-linux-x64-release-v$version.zip',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-linux-x64-release-v$version.zip'
    },
    {
      'name': 'stroom-web-release-v$version.zip',
      'browser_download_url':
          'https://github.com/JohnXu22786/Stroom/releases/download/$tagName/stroom-web-release-v$version.zip'
    },
  ];
}

/// Builds the test app matching the real app structure:
/// ProviderScope > Application (no outer MaterialApp wrapper).
///
/// In the real app, [Application] IS the root widget that returns
/// a [MaterialApp] from its build() method. The startup update check
/// runs in [Application.initState]. showDialog must use the
/// MaterialApp's navigatorKey.currentContext (not the outer context)
/// because the Application widget lives ABOVE the Navigator.
Widget _buildTestApp({Dio? dio, UpdateNotifier? updateNotifier}) {
  return ProviderScope(
    overrides: [
      themeProvider.overrideWith((ref) => ThemeNotifier()),
      updateProvider.overrideWith(
        (ref) => updateNotifier ?? UpdateNotifier(dio: dio),
      ),
    ],
    child: const Application(),
  );
}

/// Pumps the test app through the full startup flow.
///
/// Sets initial preferences with [dataFormatVersion] (default 2 = current)
/// so migration is skipped, allowing the test to focus on update check behavior.
///
/// [extraPrefs] allows setting additional SharedPreferences keys.
Future<void> _pumpThroughStartup(WidgetTester tester,
    {required Dio dio,
    UpdateNotifier? updateNotifier,
    int dataFormatVersion = 2,
    Map<String, Object>? extraPrefs,
    Future<void> Function(ProviderContainer)? beforeStartupReady}) async {
  final prefs = <String, Object>{
    'data_format_version': dataFormatVersion,
    localePreferenceKey: 'zh_CN',
  };
  if (extraPrefs != null) {
    prefs.addAll(extraPrefs);
  }
  SharedPreferences.setMockInitialValues(prefs);
  final expectedLocale = localeFromCode(prefs[localePreferenceKey] as String);

  // Let Application load its saved locale before startup dialogs are allowed
  // to run, so their labels are deterministic in tests.
  startupReadyNotifier.value = false;
  await tester.pumpWidget(
    _buildTestApp(dio: dio, updateNotifier: updateNotifier),
  );
  var localeLoaded = false;
  for (int i = 0; i < 20 && !localeLoaded; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
    localeLoaded =
        tester.widget<MaterialApp>(find.byType(MaterialApp)).locale ==
            expectedLocale;
  }
  expect(localeLoaded, isTrue, reason: 'saved app locale should load');

  if (beforeStartupReady != null) {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await beforeStartupReady(container);
  }

  startupReadyNotifier.value = true;
  await tester.pump();
  // Process post-frame callback → _performStartupChecks starts
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();

  // Update dialog should appear if new version available
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // 启动后任务标记是进程级的（错误边界重试不重复执行），
    // 每个测试用例需要复位以获得完整的启动后流程。
    resetPostStartupTasksFlag();
    startupReadyNotifier.value = false;
    setPendingRestartInMemory(false);
    UpdateNotifier.debugAppVersionOverride = '0.2.13';
  });

  tearDown(() {
    UpdateNotifier.debugAppVersionOverride = null;
  });

  group('Application - Startup Update Check', () {
    testWidgets(
        'startup restores a ready package even when a newer release exists',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      _resumeAppLifecycle(tester);
      final notifier = _ReadyRestoreUpdateNotifier();
      await _pumpThroughStartup(
        tester,
        dio: _createMockDio(_githubRelease('v0.2.14')),
        updateNotifier: notifier,
        beforeStartupReady: (container) =>
            container.read(notificationInboxProvider.notifier).add(
                  NotificationPayload(
                    eventId: 'persisted-ready:updateReady',
                    targetId: 'app-update',
                    source: NotificationSource.appUpdate,
                    type: NotificationType.updateReady,
                    title: '更新已就绪',
                    typeLabel: 'v0.2.14',
                    createdAt: DateTime.now(),
                  ),
                ),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      expect(notifier.restoreCalled, isTrue);
      expect(container.read(updateProvider).downloadComplete, isTrue);
      expect(find.text('打开安装包'), findsOneWidget);
      expect(
        container.read(notificationInboxProvider).single.eventId,
        'persisted-ready:updateReady',
      );
    });

    testWidgets(
        'background update becomes an actionable island notice on resume',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      _resumeAppLifecycle(tester);
      await _pumpThroughStartup(
        tester,
        dio: _createMockDio(_githubRelease('v0.2.13')),
        extraPrefs: {
          'in_app_notifications_enabled': true,
          'notifications_enabled': true,
        },
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      container.read(taskNotificationTargetsReadyProvider.notifier).state =
          true;
      const attemptId = 'background-attempt';
      container.read(updateProvider.notifier).state = const UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadComplete: true,
        updateAttemptId: attemptId,
      );
      _pauseAppLifecycle(tester);
      await NotificationService().updateReady(
        attemptId: attemptId,
        version: '0.2.14',
        isAttemptCurrent: () =>
            container.read(updateProvider).updateAttemptId == attemptId,
      );
      await tester.pump();
      expect(container.read(notificationInboxProvider), hasLength(1));
      expect(container.read(notificationAnnouncementProvider), 0);

      _resumeAppLifecycle(tester);
      await tester.pump(const Duration(milliseconds: 700));
      final payload = container.read(notificationInboxProvider).single;
      expect(find.text('更新已就绪'), findsAtLeastNWidgets(1));
      final opening = NotificationService().resolveNotificationTarget(
        NotificationTapTarget(
          source: NotificationSource.appUpdate,
          targetId: payload.targetId,
          eventId: payload.eventId,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(await opening, isTrue);
      await tester.pump();
      expect(find.text('更新已就绪'), findsAtLeastNWidgets(1));
      expect(find.text('打开安装包'), findsOneWidget);
      _leaveResumedLifecycle(tester);
    });

    testWidgets('persisted update failure remains actionable after cold start',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      _resumeAppLifecycle(tester);
      await _pumpThroughStartup(
        tester,
        dio: _createMockDio(_githubRelease('v0.2.13')),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      container.read(taskNotificationTargetsReadyProvider.notifier).state =
          true;
      container.read(updateProvider.notifier).state = const UpdateState(
        updateAvailable: true,
        latestVersion: '0.2.14',
        downloadUrl: 'https://example.com/v0.2.14/update.zip',
      );
      final payload = NotificationPayload(
        eventId: 'cold-attempt:updateFailed',
        targetId: 'app-update',
        source: NotificationSource.appUpdate,
        type: NotificationType.updateFailed,
        title: '更新下载失败',
        typeLabel: 'v0.2.14',
        createdAt: DateTime.now(),
      );
      await container.read(notificationInboxProvider.notifier).add(payload);
      await tester.pump();

      final opening = NotificationService().resolveNotificationTarget(
        NotificationTapTarget(
          source: payload.source,
          targetId: payload.targetId,
          eventId: payload.eventId,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(await opening, isTrue);
      expect(container.read(updateProvider).updateAttemptId, 'cold-attempt');
      expect(container.read(updateProvider).downloadError, isNotNull);
      await tester.pump();
      expect(find.text('更新失败'), findsAtLeastNWidgets(1));
      expect(find.text('重试下载'), findsOneWidget);
    });

    testWidgets(
        'persisted update failure restores after the startup check was offline',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      _resumeAppLifecycle(tester);
      await _pumpThroughStartup(
        tester,
        dio: _createMockDio(_githubRelease('v0.2.13')),
        updateNotifier: _OfflineUpdateNotifier(),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      container.read(updateProvider.notifier).state = const UpdateState();
      container.read(taskNotificationTargetsReadyProvider.notifier).state =
          true;
      final payload = NotificationPayload(
        eventId: 'offline-attempt:updateFailed',
        targetId: 'app-update',
        source: NotificationSource.appUpdate,
        type: NotificationType.updateFailed,
        title: 'Update download failed',
        typeLabel: 'v0.2.14',
        createdAt: DateTime.now(),
      );
      await container.read(notificationInboxProvider.notifier).add(payload);

      final opening = NotificationService().resolveNotificationTarget(
        NotificationTapTarget(
          source: payload.source,
          targetId: payload.targetId,
          eventId: payload.eventId,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(await opening, isTrue);
      expect(container.read(updateProvider).updateAttemptId, 'offline-attempt');
      expect(container.read(updateProvider).downloadError, isNotNull);
      expect(find.text('更新失败'), findsAtLeastNWidgets(1));
      expect(find.text('重试下载'), findsOneWidget);
    });

    testWidgets('conversation notification opens and tracks the matching chat',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      _resumeAppLifecycle(tester);
      SharedPreferences.setMockInitialValues({'data_format_version': 2});
      final dio = _createMockDio(_githubRelease('v0.2.13'));
      final container = ProviderContainer(overrides: [
        themeProvider.overrideWith((ref) => ThemeNotifier()),
        updateProvider.overrideWith((ref) => UpdateNotifier(dio: dio)),
        conversationsProvider.overrideWith((ref) {
          final notifier = ConversationsNotifier(ref);
          notifier.state = [
            Conversation(id: 'tap-chat', title: 'Chat'),
            Conversation(id: 'next-chat', title: 'Next chat'),
          ];
          return notifier;
        }),
        taskNotificationTargetsReadyProvider.overrideWith((ref) => true),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const Application(),
      ));
      await tester.pump();

      final navigation = NotificationService().resolveNotificationTarget(
        const NotificationTapTarget(
          source: NotificationSource.conversation,
          targetId: 'tap-chat',
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      final accepted = await navigation;
      await tester.pump(const Duration(seconds: 1));

      expect(accepted, isTrue);
      expect(find.byType(ChatPage), findsOneWidget);
      expect(find.text('Chat'), findsWidgets);
      expect(
        container.read(visibleChatConversationIdsProvider),
        contains('tap-chat'),
      );

      final notificationPrefs = await SharedPreferences.getInstance();
      await notificationPrefs.setString(
        'system_notification_event_ids_v1',
        jsonEncode({
          'conversation:os-only-reply': 9042,
          '@target:conversation:tap-chat': 9042,
        }),
      );
      await container.read(notificationInboxProvider.notifier).add(
            const NotificationPayload(
              source: NotificationSource.conversation,
              targetId: 'tap-chat',
              eventId: 'late-reply',
              type: NotificationType.taskCompleted,
              title: 'Reply',
              typeLabel: 'Chat',
            ),
          );
      final repeat = NotificationService().resolveNotificationTarget(
        const NotificationTapTarget(
            source: NotificationSource.conversation,
            targetId: 'tap-chat',
            eventId: 'late-reply'),
      );
      await tester.pump();
      await tester.pump();
      expect(await repeat, isTrue);
      expect(container.read(notificationInboxProvider), isEmpty);
      expect(
        notificationPrefs.getString('system_notification_event_ids_v1'),
        isNull,
      );
      expect(find.byType(ChatPage), findsOneWidget);

      container.read(activeConversationIdProvider.notifier).state = 'next-chat';
      expect(
        container.read(visibleChatConversationIdsProvider),
        contains('next-chat'),
      );
      expect(
        container.read(visibleChatConversationIdsProvider),
        isNot(contains('tap-chat')),
      );

      container.read(selectedPageProvider.notifier).state = AppPage.files;
      await tester.pumpAndSettle();
      expect(
        container.read(visibleChatConversationIdsProvider),
        isNot(contains('next-chat')),
      );
      expect(
        NotificationService().isTaskResultVisible?.call(
              NotificationSource.conversation,
              'next-chat',
            ),
        isFalse,
      );
      _leaveResumedLifecycle(tester);
    });

    testWidgets('post-update restart dialog follows the saved app locale',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      addTearDown(() {
        setPendingRestartInMemory(false);
        startupReadyNotifier.value = false;
      });

      final dio = _createMockDio(_githubRelease('v0.2.13'));

      await _pumpThroughStartup(tester, dio: dio, extraPrefs: {
        localePreferenceKey: 'en_US',
      });

      // Set the installer marker after Application is mounted so an earlier
      // lifecycle notification cannot consume the warm-resume state.
      setPendingRestartInMemory(true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(pendingUpdateRestartKey, true);
      expect(isPendingRestartInMemory, isTrue);
      expect(await hasPendingUpdateRestart(), isTrue);

      // The test binding starts in the resumed state; transition through
      // paused so the resumed observer callback is delivered.
      _pauseAppLifecycle(tester);
      _resumeAppLifecycle(tester);

      var dialogShown = false;
      for (int i = 0; i < 20 && !dialogShown; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        dialogShown = tester.any(find.text('App updated'));
      }

      expect(
        dialogShown,
        isTrue,
        reason: 'warm resume should show restart dialog',
      );
      expect(find.text('App updated'), findsOneWidget);
      expect(
        find.text(
          'The app has been updated. Restart the app to ensure stability.',
        ),
        findsOneWidget,
      );
      expect(find.text('Restart Later'), findsOneWidget);
      expect(find.text('Restart Now'), findsOneWidget);
      _leaveResumedLifecycle(tester);
    });

    testWidgets('shows update dialog on startup when new version available',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      final dio = _createMockDio(
        _githubRelease('v0.2.14',
            body: 'New features', assets: _allPlatformAssets('v0.2.14')),
      );

      await _pumpThroughStartup(tester, dio: dio);

      // The update dialog should appear
      expect(find.text('发现新版本'), findsAtLeastNWidgets(1));
      expect(find.text('v0.5.7 → v0.2.14'), findsOneWidget);
      expect(find.text('下载更新'), findsOneWidget);
      expect(find.text('跳过此版本'), findsOneWidget);
      expect(find.text('稍后提醒'), findsOneWidget);
    });

    testWidgets(
        'shows no dialog on startup when current version matches latest',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      final dio = _createMockDio(
        _githubRelease('v0.2.13'), // Same as the installed test version.
      );

      await _pumpThroughStartup(tester, dio: dio);

      // No dialog should appear
      expect(find.text('发现新版本'), findsNothing);
    });

    testWidgets('shows no dialog on startup when version was skipped',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      final dio = _createMockDio(
        _githubRelease('v0.2.14'),
      );

      await _pumpThroughStartup(tester, dio: dio, extraPrefs: {
        'update_skipped_version': '0.2.14',
      });

      // No dialog should appear (version was skipped)
      expect(find.text('发现新版本'), findsNothing);
    });

    testWidgets('shows no dialog on startup when API call fails',
        (tester) async {
      NotificationService().resetNotificationSettingQueueForTesting();
      final dio = _createMockDio(
        _githubRelease('v0.2.14'),
        statusCode: 500,
      );

      await _pumpThroughStartup(tester, dio: dio);

      // No dialog should appear (silent error)
      expect(find.text('发现新版本'), findsNothing);
    });
  });
}
