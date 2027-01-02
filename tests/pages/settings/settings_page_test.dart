// Merged from:
//   tests/pages/settings_page_asr_test.dart
//   tests/pages/settings_page_background_optimization_test.dart
//   tests/pages/settings_page_camera_test.dart
//   tests/pages/settings_page_license_test.dart
//   tests/pages/settings_page_ocr_test.dart
//   tests/pages/settings_page_update_test.dart
//   tests/pages/notification_settings_page_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/notification_settings_page.dart';
import 'package:stroom/pages/settings_page.dart';
import 'package:stroom/providers/context_management_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/theme_provider.dart';
import 'package:stroom/providers/update_provider.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/widgets/constrained_text.dart';

import '../../qa/round14_qa_font_loader.dart';
import '../provider_test_store.dart';

/// Builds the SettingsPage test app without notification override.
/// Used by ASR / OCR / license groups.
Widget _buildSettingsTestApp({
  Locale locale = const Locale('zh', 'CN'),
  UpdateNotifier? updateNotifier,
}) {
  return ProviderScope(
    overrides: [
      themeProvider.overrideWith((ref) => ThemeNotifier()),
      providerEntriesProvider.overrideWith((ref) {
        final notifier =
            ProviderEntriesNotifier(credentialStore: ProviderTestStore());
        // load() is normally called in the provider factory, so we call it here too.
        notifier.load();
        return notifier;
      }),
      updateProvider.overrideWith((ref) => updateNotifier ?? UpdateNotifier()),
    ],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const SettingsPage(),
    ),
  );
}

Future<void> _scrollSettingsToEnd(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).first, const Offset(0, -10000));
  await tester.pumpAndSettle();
}

// Indeterminate update progress indicators never settle, so scrolling tests
// that render one must pump a bounded duration instead of pumpAndSettle.
Future<void> _scrollSettingsToEndWithoutSettling(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).first, const Offset(0, -10000));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _openSettingsDestination(WidgetTester tester, String title) async {
  final destination = find.text(title).first;
  await tester.ensureVisible(destination);
  await tester.pump();
  await tester.tap(destination);
  await tester.pump(const Duration(milliseconds: 300));
}

class _FixedErrorUpdateNotifier extends UpdateNotifier {
  _FixedErrorUpdateNotifier(String error) {
    state = UpdateState(error: error);
  }

  @override
  Future<void> checkForUpdate(
      {bool silent = false, bool manual = true}) async {}
}

class _BlockingInitialPrefsReadStore extends InMemorySharedPreferencesStore {
  // ignore: use_super_parameters
  _BlockingInitialPrefsReadStore(
    Map<String, Object> values, {
    this.failNotificationWrites = false,
    this.blockNotificationWrites = false,
  }) : super.withData(values);

  final bool failNotificationWrites;
  final bool blockNotificationWrites;

  final initialReadStarted = Completer<void>();
  final releaseInitialRead = Completer<void>();
  final notificationWriteStarted = Completer<void>();
  final releaseNotificationWrite = Completer<void>();

  @override
  Future<Map<String, Object>> getAll() async {
    if (!initialReadStarted.isCompleted) {
      initialReadStarted.complete();
      await releaseInitialRead.future;
    }
    return super.getAll();
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failNotificationWrites && key == 'flutter.notifications_enabled') {
      return false;
    }
    if (blockNotificationWrites && key == 'flutter.notifications_enabled') {
      notificationWriteStarted.complete();
      await releaseNotificationWrite.future;
    }
    return super.setValue(valueType, key, value);
  }
}

/// 构建只包含 TTS、LLM 和 OCR 的已保存数据（模拟旧版本用户升级，无 ASR）
String _savedDataWithoutAsr() {
  final entries = [
    {
      'id': 'builtin_tts',
      'type': 'tts',
      'name': 'TTS供应商',
      'configs': <Map<String, dynamic>>[],
    },
    {
      'id': 'builtin_llm',
      'type': 'llm',
      'name': 'LLM供应商',
      'configs': <Map<String, dynamic>>[],
    },
    {
      'id': 'builtin_ocr',
      'type': 'ocr',
      'name': 'OCR供应商',
      'configs': <Map<String, dynamic>>[],
    },
  ];
  return jsonEncode(entries);
}

/// 构建只包含 TTS 和 LLM 的已保存数据（模拟旧版本用户升级）
String _savedDataWithoutOcr() {
  final entries = [
    {
      'id': 'builtin_tts',
      'type': 'tts',
      'name': 'TTS供应商',
      'configs': <Map<String, dynamic>>[],
    },
    {
      'id': 'builtin_llm',
      'type': 'llm',
      'name': 'LLM供应商',
      'configs': <Map<String, dynamic>>[],
    },
  ];
  return jsonEncode(entries);
}

/// 带两个模型的 LLM 供应商数据（用于压缩触发设置面板的模型列表）。
String _llmEntryWithModels() {
  return jsonEncode([
    {
      'id': 'builtin_llm',
      'type': 'llm',
      'name': 'LLM供应商',
      'configs': [
        {
          'providerName': 'ProviderA',
          'host': 'https://api.a.com/v1',
          'key': 'key-a',
          'models': [
            {
              'name': 'Model A',
              'modelId': 'model-a',
              'typeConfig': {'context': 128000},
            },
            {
              'name': 'Model B',
              'modelId': 'model-b',
              'typeConfig': {'context': 64000},
            },
          ],
        },
      ],
    },
  ]);
}

void main() {
  testWidgets('settings responsive screenshots render in light and dark themes',
      (
    tester,
  ) async {
    await loadRound14QaFonts();
    final cjkFont = File(
      '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
    );
    if (cjkFont.existsSync()) {
      await (FontLoader('Noto')
            ..addFont(
              Future.value(ByteData.sublistView(cjkFont.readAsBytesSync())),
            ))
          .load();
    }
    for (final width in [390.0, 820.0, 1280.0]) {
      for (final dark in [false, true]) {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final captureKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: captureKey,
            child: ProviderScope(
              overrides: [
                themeProvider.overrideWith((ref) => ThemeNotifier()),
                providerEntriesProvider.overrideWith((ref) {
                  final notifier = ProviderEntriesNotifier();
                  notifier.load();
                  return notifier;
                }),
                updateProvider.overrideWith((ref) => UpdateNotifier()),
              ],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ThemeData(
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: Colors.blue,
                    brightness: dark ? Brightness.dark : Brightness.light,
                  ),
                ),
                locale: const Locale('en', 'US'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const SettingsPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('settings-search-field')), findsOneWidget);
        await tester.runAsync(() async {
          final boundary = captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File(
            '${Directory.systemTemp.path}/stroom-settings-${width.toInt()}-${dark ? 'dark' : 'light'}.png',
          );
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  });

  setUpAll(loadRound14QaFonts);
  testWidgets('notification guide step badges grow with text scaling', (
    tester,
  ) async {
    const permissionsChannel = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permissionsChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 0;
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionsChannel, null);
    });
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'notifications_enabled': false});

    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('round14-notification-badge-capture'),
        child: ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('de', 'DE'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const NotificationSettingsPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;
    final strings = AppLocalizations.of(
      tester.element(find.byType(NotificationSettingsPage)),
    )!;
    final pageScroll =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    pageScroll.jumpTo(pageScroll.maxScrollExtent);
    await tester.pump();
    final firstGuideTitle = find.text(
      strings.notificationSettingsAndroidEnableTitle,
    );
    while (firstGuideTitle.evaluate().isEmpty &&
        pageScroll.pixels < pageScroll.maxScrollExtent) {
      pageScroll.jumpTo(
        (pageScroll.pixels + 400).clamp(0, pageScroll.maxScrollExtent),
      );
      await tester.pump();
    }
    await tester.ensureVisible(firstGuideTitle);
    expect(firstGuideTitle, findsOneWidget);

    final guideRow =
        find.ancestor(of: firstGuideTitle, matching: find.byType(Row)).first;
    final badge = find.descendant(
      of: guideRow,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).shape == BoxShape.circle,
      ),
    );
    expect(tester.getSize(badge).height, greaterThan(32));
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings page headings follow the selected locale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      _buildSettingsTestApp(locale: const Locale('en', 'US')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('General'), findsOneWidget);
    expect(find.text('Models & Conversation'), findsOneWidget);
    expect(find.text('Data & App'), findsOneWidget);
    expect(find.text('Notifications & Background'), findsOneWidget);
    await _openSettingsDestination(tester, 'Notifications & Background');
    expect(
      find.descendant(
        of: find.byType(AppBar).last,
        matching: find.text('Notifications & Background'),
      ),
      findsOneWidget,
    );
    expect(find.text('System notifications'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      _buildSettingsTestApp(locale: const Locale('zh', 'CN')),
    );
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('通用'), findsOneWidget);
    expect(find.text('模型与对话'), findsOneWidget);
    expect(find.text('数据与应用'), findsOneWidget);
    expect(find.text('通知与后台'), findsOneWidget);
    await _openSettingsDestination(tester, '通知与后台');
    expect(
      find.descendant(
        of: find.byType(AppBar).last,
        matching: find.text('通知与后台'),
      ),
      findsOneWidget,
    );
    expect(find.text('系统通知'), findsOneWidget);
  });

  testWidgets('denied iOS notification request stays disabled', (tester) async {
    NotificationService().resetNotificationSettingQueueForTesting();
    const permissionsChannel = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permissionsChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 0;
      if (call.method == 'requestPermissions') {
        return <int, int>{17: 0};
      }
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionsChannel, null);
    });
    SharedPreferences.setMockInitialValues({'notifications_enabled': false});

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const NotificationSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(
      tester.element(find.byType(NotificationSettingsPage)),
    )!;
    await tester.tap(find.text(strings.notificationSettingsRequestPermission));
    await tester.pumpAndSettle();

    const systemToggle = ValueKey('system-notification-toggle');
    expect(find.byKey(systemToggle), findsOneWidget);
    expect(tester.widget<Switch>(find.byKey(systemToggle)).value, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('notifications_enabled'), isFalse);
    final notificationService = NotificationService();
    // ignore: invalid_use_of_visible_for_testing_member
    await notificationService.notificationSettingQueueForTesting;
    // ignore: invalid_use_of_visible_for_testing_member
    notificationService.resetNotificationSettingQueueForTesting();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'disposed notification settings page ignores pending permission request',
    (tester) async {
      const permissionsChannel = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      final permissionRequestStarted = Completer<void>();
      final permissionRequest = Completer<Map<int, int>>();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionsChannel, (call) async {
        if (call.method == 'checkPermissionStatus') return 0;
        if (call.method == 'requestPermissions') {
          permissionRequestStarted.complete();
          return permissionRequest.future;
        }
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(permissionsChannel, null);
      });
      SharedPreferences.setMockInitialValues({'notifications_enabled': false});

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('en', 'US'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const NotificationSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(NotificationSettingsPage)),
      )!;
      await tester.tap(
        find.text(strings.notificationSettingsRequestPermission),
      );
      await permissionRequestStarted.future;

      await tester.pumpWidget(const SizedBox.shrink());
      permissionRequest.complete(<int, int>{17: 1});
      await tester.pump();

      debugDefaultTargetPlatformOverride = null;
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('provisional iOS permission allows saving notification toggle', (
    tester,
  ) async {
    const permissionsChannel = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permissionsChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 5;
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionsChannel, null);
    });
    // The singleton may carry a completed queue from another fake-async zone.
    // ignore: invalid_use_of_visible_for_testing_member
    NotificationService().resetNotificationSettingQueueForTesting();
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'notifications_enabled': false});
    final prefsStore = _BlockingInitialPrefsReadStore({
      'flutter.notifications_enabled': false,
    });
    SharedPreferencesStorePlatform.instance = prefsStore;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const NotificationSettingsPage(),
        ),
      ),
    );
    await prefsStore.initialReadStarted.future;
    await tester.pump();

    const systemToggle = ValueKey('system-notification-toggle');
    final toggle = tester.widget<Switch>(find.byKey(systemToggle));
    expect(toggle.value, isFalse);
    expect(toggle.onChanged, isNotNull);

    await tester.tap(find.byKey(systemToggle));
    prefsStore.releaseInitialRead.complete();
    await tester.pumpAndSettle();

    expect(tester.widget<Switch>(find.byKey(systemToggle)).value, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('notifications_enabled'), isTrue);
    final notificationService = NotificationService();
    // ignore: invalid_use_of_visible_for_testing_member
    await notificationService.notificationSettingQueueForTesting;
    // ignore: invalid_use_of_visible_for_testing_member
    notificationService.resetNotificationSettingQueueForTesting();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'failed notification save does not block initial preference load',
    (tester) async {
      const permissionsChannel = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionsChannel, (call) async {
        if (call.method == 'checkPermissionStatus') return 5;
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(permissionsChannel, null);
      });
      // ignore: invalid_use_of_visible_for_testing_member
      NotificationService().resetNotificationSettingQueueForTesting();
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({'notifications_enabled': true});
      final prefsStore = _BlockingInitialPrefsReadStore({
        'flutter.notifications_enabled': true,
      }, failNotificationWrites: true);
      SharedPreferencesStorePlatform.instance = prefsStore;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('en', 'US'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const NotificationSettingsPage(),
          ),
        ),
      );
      await prefsStore.initialReadStarted.future;
      await tester.pump();

      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tester.tap(find.byType(Switch));
      prefsStore.releaseInitialRead.complete();
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'notifications_enabled',
        ),
        isTrue,
      );
      final notificationService = NotificationService();
      // ignore: invalid_use_of_visible_for_testing_member
      await notificationService.notificationSettingQueueForTesting;
      // ignore: invalid_use_of_visible_for_testing_member
      notificationService.resetNotificationSettingQueueForTesting();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('later toggle wins while initial load and save are pending', (
    tester,
  ) async {
    const permissionsChannel = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permissionsChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 5;
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionsChannel, null);
    });
    // ignore: invalid_use_of_visible_for_testing_member
    NotificationService().resetNotificationSettingQueueForTesting();
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'notifications_enabled': true});
    final prefsStore = _BlockingInitialPrefsReadStore({
      'flutter.notifications_enabled': true,
    }, blockNotificationWrites: true);
    addTearDown(() {
      if (!prefsStore.releaseInitialRead.isCompleted) {
        prefsStore.releaseInitialRead.complete();
      }
      if (!prefsStore.releaseNotificationWrite.isCompleted) {
        prefsStore.releaseNotificationWrite.complete();
      }
    });
    SharedPreferencesStorePlatform.instance = prefsStore;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const NotificationSettingsPage(),
        ),
      ),
    );
    await prefsStore.initialReadStarted.future;
    await tester.pump();

    const systemToggle = ValueKey('system-notification-toggle');
    final toggle = tester.widget<Switch>(find.byKey(systemToggle));
    expect(toggle.onChanged, isNotNull);
    // Hold the save while the initial read completes with the old value.
    toggle.onChanged!(false);
    prefsStore.releaseInitialRead.complete();
    await prefsStore.notificationWriteStarted.future;
    await tester.pump();

    expect(tester.widget<Switch>(find.byKey(systemToggle)).value, isFalse);

    prefsStore.releaseNotificationWrite.complete();
    // ignore: invalid_use_of_visible_for_testing_member
    await NotificationService().notificationSettingQueueForTesting;
    await tester.pump();

    expect(tester.widget<Switch>(find.byKey(systemToggle)).value, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('notifications_enabled'), isFalse);
    // ignore: invalid_use_of_visible_for_testing_member
    NotificationService().resetNotificationSettingQueueForTesting();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('notification settings page follows the selected locale', (
    tester,
  ) async {
    const permissionsChannel = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permissionsChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return 1;
      if (call.method == 'requestPermissions') {
        return <int, int>{17: 1};
      }
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionsChannel, null);
    });
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const NotificationSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(
      tester.element(find.byType(NotificationSettingsPage)),
    )!;
    expect(find.text(strings.notificationSettingsPageTitle), findsOneWidget);
    expect(find.text(strings.notificationSettingsEnvironment), findsOneWidget);
    final platformGuides =
        find.text(strings.notificationSettingsPlatformGuides);
    await tester.scrollUntilVisible(
      platformGuides,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(platformGuides, findsOneWidget);
  });

  testWidgets('notification action labels stay readable in narrow slots', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    SharedPreferences.setMockInitialValues({'notifications_enabled': false});
    var permissionCode = 0;
    const permissionsChannel = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permissionsChannel, (call) async {
      if (call.method == 'checkPermissionStatus') return permissionCode;
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionsChannel, null);
    });

    Future<void> renderPage() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('de', 'DE'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const NotificationSettingsPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    final semantics = tester.ensureSemantics();
    for (final code in [0, 4]) {
      permissionCode = code;
      await renderPage();
      final strings = AppLocalizations.of(
        tester.element(find.byType(NotificationSettingsPage)),
      )!;
      final label = code == 0
          ? strings.notificationSettingsRequestPermission
          : strings.notificationSettingsOpenSystemSettings;
      for (final text in [strings.notificationSettingsCheckAgain, label]) {
        final constrainedLabel = find.byWidgetPredicate(
          (widget) => widget is ConstrainedText && widget.data == text,
        );
        expect(constrainedLabel, findsOneWidget);
        await tester.ensureVisible(constrainedLabel);
        await tester.pump();
        final semanticLabel = tester.getSemantics(constrainedLabel).label;
        expect(semanticLabel.replaceAll(RegExp(r'\s+'), ' '), contains(text));
      }
    }
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('update check errors follow the selected locale', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    Future<void> verifyError(Locale locale, String expectedText) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        _buildSettingsTestApp(
          locale: locale,
          updateNotifier: _FixedErrorUpdateNotifier('网络错误: connection failed'),
        ),
      );
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      )!;
      await _openSettingsDestination(tester, strings.settingsDestinationAbout);
      await _scrollSettingsToEnd(tester);
      final checkForUpdates = find.text(
        locale.languageCode == 'en' ? 'Check for Updates' : '检查更新',
      );
      await tester.ensureVisible(checkForUpdates);
      await tester.pump();
      await tester.tap(checkForUpdates);
      await tester.pumpAndSettle();
      expect(find.text(expectedText), findsAtLeastNWidgets(1));
    }

    await verifyError(
      const Locale('en', 'US'),
      'The update check failed. Please try again.',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await verifyError(const Locale('zh', 'CN'), '检查更新失败，请重试。');
  });

  testWidgets('About update entry shows and reopens a background download', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final notifier = UpdateNotifier()
      ..state = const UpdateState(
        updateAvailable: true,
        latestVersion: '0.5.5',
        downloadUrl: 'https://example.com/latest.zip',
        isDownloading: true,
        downloadInBackground: true,
        downloadProgress: 0.42,
        downloadReceivedBytes: 1024,
      );
    await tester.pumpWidget(
      _buildSettingsTestApp(
        locale: const Locale('en', 'US'),
        updateNotifier: notifier,
      ),
    );
    await tester.pumpAndSettle();
    await _openSettingsDestination(tester, 'About Stroom');
    await _scrollSettingsToEndWithoutSettling(tester);

    expect(find.text('Downloading update… 1.0 KB'), findsOneWidget);
    notifier.state = notifier.state.copyWith(downloadTotalBytes: 2048);
    await tester.pump();
    expect(
      find.text('Downloading update… 1.0 KB / 2.0 KB (42%)'),
      findsOneWidget,
    );
    await tester.tap(find.text('Check for Updates'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Cancel download'), findsOneWidget);
    expect(find.text('Download in background'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('About update entry reopens a failed download for retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final notifier = UpdateNotifier()
      ..state = const UpdateState(
        updateAvailable: true,
        latestVersion: '0.5.5',
        downloadUrl: 'https://example.com/latest.zip',
        downloadError: 'Download failed: no network',
      );
    await tester.pumpWidget(
      _buildSettingsTestApp(
        locale: const Locale('en', 'US'),
        updateNotifier: notifier,
      ),
    );
    await tester.pumpAndSettle();
    await _openSettingsDestination(tester, 'About Stroom');
    await _scrollSettingsToEnd(tester);

    expect(find.text('Download failed: no network'), findsOneWidget);
    await tester.tap(find.text('Check for Updates'));
    await tester.pumpAndSettle();
    expect(find.text('Retry download'), findsOneWidget);
  });

  // ─────────────────────────────────────────────────────────────────────
  // From settings_page_asr_test.dart
  // ─────────────────────────────────────────────────────────────────────

  group('SettingsPage - ASR (音频转写) supplier display', () {
    testWidgets(
      'shows ASR supplier after migration from saved data without it',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({
          'provider_entries': _savedDataWithoutAsr(),
        });

        await tester.pumpWidget(_buildSettingsTestApp());
        await tester.pumpAndSettle();
        final strings = AppLocalizations.of(
          tester.element(find.byType(SettingsPage)),
        )!;
        await _openSettingsDestination(
          tester,
          strings.settingsDestinationProviderSettings,
        );

        // ASR should be migrated in and displayed
        expect(find.text('TTS（文本转语音）'), findsOneWidget);
        expect(find.text('LLM（大语言模型）'), findsOneWidget);
        expect(find.text('OCR（光学字符识别）'), findsOneWidget);
        expect(find.text('STT（语音转文本）'), findsOneWidget);
      },
    );
  });

  // ─────────────────────────────────────────────────────────────────────
  // From settings_page_ocr_test.dart
  // ─────────────────────────────────────────────────────────────────────

  group('SettingsPage - OCR supplier display', () {
    testWidgets(
      'shows OCR supplier after migration from saved data without it',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({
          'provider_entries': _savedDataWithoutOcr(),
        });

        await tester.pumpWidget(_buildSettingsTestApp());
        await tester.pumpAndSettle();
        final strings = AppLocalizations.of(
          tester.element(find.byType(SettingsPage)),
        )!;
        await _openSettingsDestination(
          tester,
          strings.settingsDestinationProviderSettings,
        );

        // OCR should be migrated in and displayed
        expect(find.text('TTS（文本转语音）'), findsOneWidget);
        expect(find.text('LLM（大语言模型）'), findsOneWidget);
        expect(find.text('OCR（光学字符识别）'), findsOneWidget);
      },
    );
  });

  // ─────────────────────────────────────────────────────────────────────
  // 上下文管理设置（压缩触发设置面板）
  // ─────────────────────────────────────────────────────────────────────

  group('SettingsPage - 压缩触发设置面板', () {
    Future<void> openCompactionPanel(WidgetTester tester) async {
      final strings = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      )!;
      await _openSettingsDestination(
        tester,
        strings.settingsDestinationSystemAssistantContext,
      );
      final title = strings.contextCompactionTriggerSettings;
      final tileFinder = find.text(title).first;
      await tester.ensureVisible(tileFinder);
      await tester.pump();
      await tester.tap(tileFinder);
      await tester.pumpAndSettle();
    }

    testWidgets('点击"压缩触发设置"进入面板，展示总开关/百分比/模型', (tester) async {
      tester.view.physicalSize = const Size(1080, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntryWithModels(),
      });

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();

      await openCompactionPanel(tester);

      // 面板内容
      expect(find.text('压缩触发设置'), findsOneWidget);
      expect(find.text('上下文自动压缩'), findsOneWidget);
      expect(find.text('全局触发百分比'), findsOneWidget);
      expect(find.text('按模型设置'), findsOneWidget);
      // 模型显示格式同对话页："模型名 | 供应商名"
      expect(find.text('Model A | ProviderA'), findsOneWidget);
      expect(find.text('Model B | ProviderA'), findsOneWidget);
      // 默认全局百分比 95
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('global-percent-field')),
            )
            .controller
            ?.text,
        '95',
      );
    });

    testWidgets(
      'field labels are constrained without changing native editing',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 8000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({
          'provider_entries': _llmEntryWithModels(),
        });

        await tester.pumpWidget(
          _buildSettingsTestApp(locale: const Locale('de', 'DE')),
        );
        await tester.pumpAndSettle();
        await openCompactionPanel(tester);
        tester.view.physicalSize = const Size(320, 640);
        await tester.pump(const Duration(milliseconds: 100));

        final strings = AppLocalizations.of(
          tester.element(find.byKey(const Key('compaction-settings-body'))),
        )!;
        final percentField = find.byKey(const Key('global-percent-field'));
        final percentDecoration = tester
            .widget<InputDecorator>(
              find.descendant(
                of: percentField,
                matching: find.byType(InputDecorator),
              ),
            )
            .decoration;
        final percentLabel = percentDecoration.label;
        expect(percentLabel, isA<ConstrainedText>());
        expect(
          (percentLabel! as ConstrainedText).data,
          strings.contextPercentField,
        );
        expect((percentLabel as ConstrainedText).maxLines, 1);

        final modelTile = find.widgetWithText(
          SwitchListTile,
          'Model A | ProviderA',
        );
        await tester.drag(find.byType(ListView).last, const Offset(0, -160));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(modelTile);
        await tester.pump(const Duration(milliseconds: 300));
        final modelKey = compactionModelKey(
          modelId: 'model-a',
          providerName: 'ProviderA',
        );
        final tokenField = find.descendant(
          of: find.byKey(ValueKey('model-token-$modelKey')),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(tokenField);
        await tester.pump(const Duration(milliseconds: 100));
        final tokenDecoration = tester
            .widget<InputDecorator>(
              find.descendant(
                of: tokenField,
                matching: find.byType(InputDecorator),
              ),
            )
            .decoration;
        expect(tokenDecoration.label, isA<ConstrainedText>());
        expect(
          (tokenDecoration.label! as ConstrainedText).data,
          strings.contextThresholdField,
        );
        expect((tokenDecoration.label! as ConstrainedText).maxLines, 1);

        await tester.tap(tokenField);
        await tester.enterText(tokenField, '48000');
        await tester.pump();
        final editableText = tester.widget<EditableText>(
          find.descendant(of: tokenField, matching: find.byType(EditableText)),
        );
        editableText.controller.selection = const TextSelection(
          baseOffset: 1,
          extentOffset: 3,
        );
        await tester.pump(const Duration(milliseconds: 1200));

        final currentEditableText = tester.widget<EditableText>(
          find.descendant(of: tokenField, matching: find.byType(EditableText)),
        );
        expect(currentEditableText.focusNode.hasFocus, isTrue);
        expect(currentEditableText.controller.text, '48000');
        expect(
          currentEditableText.controller.selection,
          const TextSelection(baseOffset: 1, extentOffset: 3),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('总开关关闭后下方设置全部置灰且不可操作', (tester) async {
      tester.view.physicalSize = const Size(1080, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntryWithModels(),
      });

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();
      await openCompactionPanel(tester);

      // 预置一个开启的模型独立设置（带可见的 token 输入框）
      final modelATile = find.widgetWithText(
        SwitchListTile,
        'Model A | ProviderA',
      );
      await tester.tap(modelATile);
      await tester.pumpAndSettle();
      final key = compactionModelKey(
        modelId: 'model-a',
        providerName: 'ProviderA',
      );
      final tokenField = find.byKey(ValueKey('model-token-$key'));
      expect(
        tokenField,
        findsOneWidget,
        reason: 'precondition: token field visible',
      );

      // 关闭总开关
      await tester.tap(find.text('上下文自动压缩'));
      await tester.pumpAndSettle();

      // 下方设置区整体置灰
      final body = tester.widget<Opacity>(
        find.byKey(const Key('compaction-settings-body')),
      );
      expect(body.opacity, lessThan(1));

      // 模型开关被禁用
      final modelSwitch = tester.widget<Switch>(
        find.descendant(of: modelATile, matching: find.byType(Switch)),
      );
      expect(modelSwitch.onChanged, isNull);

      // 全局百分比输入框与重置按钮被禁用
      final percentField = tester.widget<TextFormField>(
        find.byKey(const Key('global-percent-field')),
      );
      expect(percentField.enabled, isFalse);
      final resetIcon = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.refresh),
      );
      expect(resetIcon.onPressed, isNull);

      // 可见的模型 token 输入框同样被禁用
      final tokenTextFormField = tester.widget<TextFormField>(
        find.descendant(of: tokenField, matching: find.byType(TextFormField)),
      );
      expect(
        tokenTextFormField.enabled,
        isFalse,
        reason: '总开关关闭时可见的独立触发值输入框也必须置灰',
      );

      // 恢复总开关后模型开关可操作（值未被改动）
      await tester.tap(find.text('上下文自动压缩'));
      await tester.pumpAndSettle();
      final again = tester.widget<Switch>(
        find.descendant(of: modelATile, matching: find.byType(Switch)),
      );
      expect(again.onChanged, isNotNull);
      expect(
        tester
            .widget<TextFormField>(
              find.descendant(
                of: tokenField,
                matching: find.byType(TextFormField),
              ),
            )
            .enabled,
        isTrue,
        reason: '恢复总开关后输入框重新可用',
      );
    });

    testWidgets('修改全局百分比并一键重置回 95', (tester) async {
      tester.view.physicalSize = const Size(1080, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntryWithModels(),
      });

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();
      await openCompactionPanel(tester);

      final percentField = find.byKey(const Key('global-percent-field'));
      await tester.enterText(percentField, '80');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('context_compaction_global_percent'), 80);

      // 一键重置回 95（仅图标按钮）
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(prefs.getInt('context_compaction_global_percent'), 95);
      expect(tester.widget<TextFormField>(percentField).controller?.text, '95');
    });

    testWidgets('非法/越界的全局百分比失焦回退上次有效值', (tester) async {
      tester.view.physicalSize = const Size(1080, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();
      await openCompactionPanel(tester);

      final percentField = find.byKey(const Key('global-percent-field'));
      await tester.enterText(percentField, 'abc');
      await tester.pump();
      // 越界值 150 也不保存
      await tester.enterText(percentField, '150');
      await tester.pump();
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getInt('context_compaction_global_percent'),
        isNull,
        reason: '非法/越界输入不推给 provider（保持默认）',
      );

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(
        tester.widget<TextFormField>(percentField).controller?.text,
        '95',
        reason: '失焦时回退显示上次有效值',
      );
    });

    testWidgets('模型开关开启后填写独立触发值并持久化', (tester) async {
      tester.view.physicalSize = const Size(1080, 8000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({
        'provider_entries': _llmEntryWithModels(),
      });

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();
      await openCompactionPanel(tester);

      // 开启 Model A 的独立设置
      final modelATile = find.widgetWithText(
        SwitchListTile,
        'Model A | ProviderA',
      );
      await tester.tap(modelATile);
      await tester.pumpAndSettle();

      // 独立触发值输入框出现（具体 token 数，非百分比）
      final key = compactionModelKey(
        modelId: 'model-a',
        providerName: 'ProviderA',
      );
      final tokenField = find.byKey(ValueKey('model-token-$key'));
      expect(tokenField, findsOneWidget);
      await tester.enterText(tokenField, '30000');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      final perModel =
          jsonDecode(prefs.getString('context_compaction_per_model')!) as Map;
      expect((perModel[key] as Map)['enabled'], isTrue);
      expect((perModel[key] as Map)['threshold'], 30000);

      // Model B 未被配置（跟随全局）
      expect(
        perModel.containsKey(
          compactionModelKey(modelId: 'model-b', providerName: 'ProviderA'),
        ),
        isFalse,
      );

      // 清空输入 → 独立值置空（回退全局百分比），但开关保持开启
      await tester.enterText(tokenField, '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final afterClear =
          jsonDecode(prefs.getString('context_compaction_per_model')!) as Map;
      expect(
        (afterClear[key] as Map)['enabled'],
        isTrue,
        reason: '误清输入不应关闭模型的独立设置开关',
      );
      expect((afterClear[key] as Map)['threshold'], isNull);
      // 输入框仍在、开关仍为开启态
      expect(find.byKey(ValueKey('model-token-$key')), findsOneWidget);
      expect(
        tester
            .widget<Switch>(
              find.descendant(of: modelATile, matching: find.byType(Switch)),
            )
            .value,
        isTrue,
      );
    });
  });
  // ─────────────────────────────────────────────────────────────────────
  // From settings_page_about.dart — 版本信息面板
  // ─────────────────────────────────────────────────────────────────────

  group('SettingsPage - 版本信息面板', () {
    testWidgets('tapping the version card opens the version info dialog', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      )!;
      await _openSettingsDestination(tester, strings.settingsDestinationAbout);

      // The whole about header card is tappable — tapping the app name
      // text (not just the logo icon) must open the dialog.
      // Scroll the last section of the long ListView into view first.
      await _scrollSettingsToEnd(tester);
      await tester.ensureVisible(find.text('Stroom'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stroom'));
      await tester.pumpAndSettle();

      expect(find.text('版本信息'), findsOneWidget);
      expect(find.text('版本号'), findsOneWidget);
      expect(find.text('发布时间'), findsOneWidget);
      // Tests run without CD dart-defines → fallback text.
      expect(find.text('本地构建'), findsOneWidget);
      // No release notes baked into the test build → section hidden.
      expect(find.text('更新内容'), findsNothing);

      // The card keeps its compact #635 shape: the "点击查看版本信息"
      // hint row from #582 must NOT be re-added (no size regression).
      expect(find.text('点击查看版本信息'), findsNothing);
    });

    testWidgets('version info dialog labels follow the selected locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        _buildSettingsTestApp(locale: const Locale('en', 'US')),
      );
      await tester.pumpAndSettle();
      await _openSettingsDestination(tester, 'About Stroom');
      await _scrollSettingsToEnd(tester);
      await tester.ensureVisible(find.text('Stroom'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stroom'));
      await tester.pumpAndSettle();

      expect(find.text('Version information'), findsOneWidget);
      expect(find.text('Version'), findsOneWidget);
      expect(find.text('Release time'), findsOneWidget);
      expect(find.text('Local build'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('version info dialog closes via 关闭 button', (tester) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();

      final strings = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      )!;
      await _openSettingsDestination(tester, strings.settingsDestinationAbout);
      await tester.ensureVisible(find.byIcon(Icons.auto_awesome));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.auto_awesome));
      await tester.pumpAndSettle();
      expect(find.text('版本信息'), findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      expect(find.text('版本信息'), findsNothing);
    });
  });

  testWidgets(
    'About menu separates update controls from links and orders legal links',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(_buildSettingsTestApp());
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      )!;
      await _openSettingsDestination(tester, strings.settingsDestinationAbout);

      final updates = find.text('检查更新');
      final previewUpdates = find.text('接收预览版');
      final home = find.text('项目主页');
      final generalAndLegalLinks = [
        find.text('问题反馈'),
        find.text('隐私政策'),
        find.text('开源协议'),
        find.text('开源许可'),
      ];
      final updatesCard =
          find.ancestor(of: updates, matching: find.byType(Card)).first;
      final previewUpdatesCard =
          find.ancestor(of: previewUpdates, matching: find.byType(Card)).first;
      final linksCard =
          find.ancestor(of: home, matching: find.byType(Card)).first;
      List<String> titlesIn(Finder card) => find
          .descendant(of: card, matching: find.byType(ListTile))
          .evaluate()
          .map(
            (element) => (element.widget as ListTile).title as ConstrainedText,
          )
          .map((title) => title.data)
          .toList();

      expect(
        identical(
          tester.widget(updatesCard),
          tester.widget(previewUpdatesCard),
        ),
        isTrue,
      );
      expect(
        identical(tester.widget(updatesCard), tester.widget(linksCard)),
        isFalse,
      );
      expect(titlesIn(updatesCard), ['检查更新', '接收预览版']);
      expect(titlesIn(linksCard), ['项目主页', '问题反馈', '隐私政策', '开源协议', '开源许可']);
      for (final row in generalAndLegalLinks) {
        final legalCard =
            find.ancestor(of: row, matching: find.byType(Card)).first;
        expect(
          identical(tester.widget(linksCard), tester.widget(legalCard)),
          isTrue,
        );
      }

      final legalLabels = find
          .descendant(of: linksCard, matching: find.byType(Text))
          .evaluate()
          .map((element) => (element.widget as Text).data)
          .whereType<String>()
          .toList();
      expect(
        legalLabels.indexOf('项目主页'),
        lessThan(legalLabels.indexOf('问题反馈')),
      );
      expect(
        legalLabels.indexOf('问题反馈'),
        lessThan(legalLabels.indexOf('隐私政策')),
      );
      expect(
        legalLabels.indexOf('隐私政策'),
        lessThan(legalLabels.indexOf('开源协议')),
      );
      expect(
        legalLabels.indexOf('开源协议'),
        lessThan(legalLabels.indexOf('开源许可')),
      );
    },
  );
}
