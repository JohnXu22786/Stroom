import 'dart:async';
import 'dart:io' show exit;

import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_background_service_platform_interface/flutter_background_service_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/background_optimization_page.dart';
import 'package:stroom/services/background_service.dart';
import 'package:stroom/services/desktop_app_service.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/services/ios_continued_task_service.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:tray_manager/legacy.dart' show Menu, TrayListener;

class _TestDesktopTrayAdapter implements DesktopTrayAdapter {
  _TestDesktopTrayAdapter({this.onSetContextMenu});

  final Future<void> Function(Menu menu)? onSetContextMenu;

  @override
  Future<void> setIcon(String iconPath) async {}

  @override
  Future<void> setToolTip(String toolTip) async {}

  @override
  Future<void> setContextMenu(Menu menu) async => onSetContextMenu?.call(menu);

  @override
  Future<void> popUpContextMenu() async {}

  @override
  Future<void> destroy() async {}

  @override
  void addListener(TrayListener listener) {}

  @override
  void removeListener(TrayListener listener) {}
}

class _TestDesktopWindowManagerAdapter implements DesktopWindowManagerAdapter {
  final calls = <MethodCall>[];
  final listeners = <DesktopWindowListener>[];

  void reset() {
    calls.clear();
    listeners.clear();
  }

  void _record(String method, [Object? arguments]) {
    calls.add(MethodCall(method, arguments));
  }

  @override
  Future<void> ensureInitialized() async => _record('ensureInitialized');

  @override
  Future<void> setPreventClose(bool isPreventClose) async =>
      _record('setPreventClose', {'isPreventClose': isPreventClose});

  @override
  Future<void> close() async => _record('close');

  @override
  Future<void> hide() async => _record('hide');

  @override
  Future<void> show() async => _record('show');

  @override
  Future<void> focus() async => _record('focus');

  @override
  Future<void> destroy() async => _record('destroy');

  @override
  void addListener(DesktopWindowListener listener) {
    listeners.add(listener);
    _record('addListener');
  }

  @override
  void removeListener(DesktopWindowListener listener) {
    listeners.remove(listener);
    _record('removeListener');
  }
}

final _testDesktopWindowManagerAdapter = _TestDesktopWindowManagerAdapter();

void _resetDesktopAppServiceForTest() {
  final service = DesktopAppService.instance;
  service.resetForTesting();
  _testDesktopWindowManagerAdapter.reset();
  service.setWindowManagerAdapterForTesting(_testDesktopWindowManagerAdapter);
  service.setTrayAdapterForTesting(_TestDesktopTrayAdapter());
}

/// Builds the test app wrapping BackgroundOptimizationPage.
/// Optionally overrides [backgroundTasksProvider] with a pre-seeded notifier
/// (e.g. to simulate running tasks for the quit-confirmation flow).
Widget _buildTestApp({
  BackgroundTaskNotifier? taskNotifier,
  Locale locale = const Locale('zh', 'CN'),
  bool disableAnimations = false,
}) {
  return ProviderScope(
    overrides: taskNotifier == null
        ? []
        : [backgroundTasksProvider.overrideWith((ref) => taskNotifier)],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: BackgroundOptimizationPage(),
    ),
  );
}

/// A mock implementation of FlutterBackgroundServicePlatform for testing.
class MockBackgroundServicePlatform extends FlutterBackgroundServicePlatform {
  bool _isRunning = false;
  bool _configureResult = true;
  bool _startResult = true;
  bool _throwOnStart = false;
  bool _throwOnCheck = false;
  Completer<bool>? _serviceStatusCompleter;
  int startCallCount = 0;

  void setServiceRunning(bool running) {
    _isRunning = running;
  }

  void setConfigureResult(bool result) {
    _configureResult = result;
  }

  void setStartResult(bool result) {
    _startResult = result;
  }

  void setThrowOnStart(bool shouldThrow) {
    _throwOnStart = shouldThrow;
  }

  void setThrowOnCheck(bool shouldThrow) {
    _throwOnCheck = shouldThrow;
  }

  void setServiceStatusCompleter(Completer<bool> completer) {
    _serviceStatusCompleter = completer;
  }

  @override
  Future<bool> configure({
    required IosConfiguration iosConfiguration,
    required AndroidConfiguration androidConfiguration,
  }) async {
    return _configureResult;
  }

  @override
  Future<bool> start() async {
    startCallCount++;
    if (_throwOnStart) {
      throw 'Simulated start error';
    }
    _isRunning = _startResult;
    return _startResult;
  }

  @override
  Future<bool> isServiceRunning() async {
    if (_throwOnCheck) {
      throw 'Simulated check error';
    }
    final serviceStatusCompleter = _serviceStatusCompleter;
    if (serviceStatusCompleter != null) {
      return serviceStatusCompleter.future;
    }
    return _isRunning;
  }

  @override
  void invoke(String method, [Map<String, dynamic>? args]) {
    if (method == 'stopService') {
      _isRunning = false;
    }
  }

  @override
  Stream<Map<String, dynamic>?> on(String method) {
    return const Stream.empty();
  }
}

class _FailingDesktopCloseMinimizePreferenceStore
    extends InMemorySharedPreferencesStore {
  _FailingDesktopCloseMinimizePreferenceStore(Map<String, Object> data)
      : super.withData(data);

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (valueType == 'Bool' && key == 'flutter.desktop_close_minimize') {
      return Future<bool>.value(false);
    }
    return super.setValue(valueType, key, value);
  }
}

class _FailingRecoveryPreferenceStore extends InMemorySharedPreferencesStore {
  _FailingRecoveryPreferenceStore(
    Map<String, Object> data, {
    required Set<String> failedKeys,
  })  : _failedKeys = failedKeys,
        super.withData(data);

  final Set<String> _failedKeys;

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (valueType == 'Bool' && _failedKeys.contains(key)) {
      return Future<bool>.value(false);
    }
    return super.setValue(valueType, key, value);
  }
}

Future<SharedPreferencesStorePlatform> _failRecoveryPreferenceWrites(
  SharedPreferences preferences, {
  required Map<String, Object> data,
  required Set<String> failedKeys,
}) async {
  final originalStore = SharedPreferencesStorePlatform.instance;
  SharedPreferencesStorePlatform.instance = _FailingRecoveryPreferenceStore(
    data,
    failedKeys: failedKeys,
  );
  await preferences.reload();
  return originalStore;
}

/// Records method calls made on the keep-alive method channel.
final List<MethodCall> keepAliveCalls = [];

/// Registers a mock background service platform for testing.
/// Returns the mock so tests can control its behavior.
MockBackgroundServicePlatform registerMockPlatform() {
  resetBackgroundServiceLifecycleStateForTesting();
  keepAliveCalls.clear();
  SharedPreferences.setMockInitialValues({});
  // Set up a mock MethodChannel handler for the keep-alive channel
  // so that fire-and-forget invokeMethod calls don't create pending
  // platform channel calls that fail the test after completion.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('com.johntsui.stroom/keepalive'),
    (MethodCall methodCall) async {
      keepAliveCalls.add(methodCall);
      return true;
    },
  );
  // Mock the notification permission channel: without a handler the
  // status check future never completes in widget tests, forcing the
  // production 8s timeout to elapse in fake time for every start flow.
  // statusByValue(1) == PermissionStatus.granted.
  // Permission.notification has index 17 in permission_handler.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('flutter.baseflow.com/permissions/methods'),
    (MethodCall call) async {
      if (call.method == 'checkPermissionStatus') return 1;
      if (call.method == 'requestPermissions') {
        return <int, int>{17: 1}; // notification permission -> granted
      }
      return true;
    },
  );
  final mock = MockBackgroundServicePlatform();
  FlutterBackgroundServicePlatform.instance = mock;
  return mock;
}

void main() {
  testWidgets('long German desktop status stays bounded on a narrow screen', (
    tester,
  ) async {
    registerMockPlatform();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    try {
      await tester.pumpWidget(_buildTestApp(locale: const Locale('de', 'DE')));
      await tester.pumpAndSettle();

      final status = find.byWidgetPredicate(
        (widget) =>
            widget is ConstrainedText &&
            widget.data.contains('Systemleiste auf dem Desktop'),
      );
      expect(status, findsOneWidget);
      expect(tester.widget<ConstrainedText>(status).maxLines, 1);
      expect(tester.takeException(), isNull);
      expect(tester.getSemantics(status).label, contains('Beim Schließen'));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('background optimization title follows the selected locale', (
    tester,
  ) async {
    registerMockPlatform();
    await tester.pumpWidget(_buildTestApp(locale: const Locale('en', 'US')));
    await tester.pumpAndSettle();
    expect(find.text('Background Optimization'), findsOneWidget);
  });

  setUp(_resetDesktopAppServiceForTest);

  tearDown(() {
    // 清理跨测试泄漏的 mock 通道处理器与平台覆盖。
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.johntsui.stroom/keepalive'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      null,
    );
    IosContinuedTaskService.debugForceSupported = false;
  });
  group('BackgroundOptimizationPage - rendering', () {
    testWidgets('shows system environment detection section', (tester) async {
      registerMockPlatform();
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      // Section header 系统环境检测 should be visible
      expect(find.text('系统环境检测'), findsOneWidget);
      // Platform name should be displayed (Android in test env)
      expect(find.text('Android'), findsAtLeast(1));
    });
  });

  group('BackgroundOptimizationPage - navigation', () {
    testWidgets(
      'tapping Android tutorial card navigates to PlatformTutorialPage',
      (tester) async {
        registerMockPlatform();
        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pump();

        await tester.tap(find.text('查看各个平台的后台运行优化教程'));
        await tester.pumpAndSettle();
        expect(find.text('平台教程'), findsOneWidget);
        expect(find.text('Android 后台运行优化教程'), findsOneWidget);

        await tester.tap(find.text('Android 后台运行优化教程'));
        await tester.pumpAndSettle();
        expect(find.text('Android 后台运行教程'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping Windows tutorial card navigates to PlatformTutorialPage',
      (tester) async {
        registerMockPlatform();
        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pump();

        await tester.tap(find.text('查看各个平台的后台运行优化教程'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Windows 后台运行优化教程'));
        await tester.pumpAndSettle();
        expect(find.text('Windows 后台运行教程'), findsOneWidget);
      },
    );
  });

  group('BackgroundOptimizationPage - service controls', () {
    testWidgets(
      'vertical_background_service_buttons keeps localized service labels to one line',
      (tester) async {
        registerMockPlatform();
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _buildTestApp(
            locale: const Locale('fr', 'FR'),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();
        debugDefaultTargetPlatformOverride = null;
        await tester.drag(find.byType(ListView).first, const Offset(0, -500));
        await tester.pumpAndSettle();

        final startLabel = find.byWidgetPredicate(
          (widget) =>
              widget is ConstrainedText && widget.data == 'Démarrer le service',
        );
        expect(startLabel, findsOneWidget);
        expect(tester.widget<ConstrainedText>(startLabel).maxLines, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'vertical_background_service_buttons keeps the running service label to one line',
      (tester) async {
        registerMockPlatform().setServiceRunning(true);
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _buildTestApp(
            locale: const Locale('fr', 'FR'),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();
        debugDefaultTargetPlatformOverride = null;
        await tester.drag(find.byType(ListView).first, const Offset(0, -500));
        await tester.pumpAndSettle();

        final stopLabel = find.byWidgetPredicate(
          (widget) =>
              widget is ConstrainedText && widget.data == 'Arrêter le service',
        );
        expect(stopLabel, findsOneWidget);
        expect(tester.widget<ConstrainedText>(stopLabel).maxLines, 1);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(stopLabel);
        await tester.pumpAndSettle();
      },
    );

    testWidgets('shows loading indicator while checking service', (
      tester,
    ) async {
      registerMockPlatform();
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      // Don't pump — the first pump triggers _checkBackgroundService
      // which is async. Before it completes, we should see loading.

      // The page starts checking on initState, so loading indicator should appear
      expect(find.text('正在检测...'), findsOneWidget);
    });

    testWidgets('shows start service button when service is not running', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(false);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Should show "启动服务" (Start Service) button
      expect(find.text('启动服务'), findsOneWidget);
      // Should show "重新检测" (Re-detect) button
      expect(find.text('重新检测'), findsOneWidget);
      // Should NOT show "停止服务" (Stop Service) button
      expect(find.text('停止服务'), findsNothing);
    });

    testWidgets('shows stop service button when service is running', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(true);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Should show "停止服务" (Stop Service) button
      expect(find.text('停止服务'), findsOneWidget);
      // Should show "重新检测" (Re-detect) button
      expect(find.text('重新检测'), findsOneWidget);
      // Should NOT show "启动服务" (Start Service) button
      expect(find.text('启动服务'), findsNothing);
    });

    testWidgets(
      'tapping start service button starts service and updates status',
      (tester) async {
        final mock = registerMockPlatform();
        mock.setServiceRunning(false);
        mock.setStartResult(true);

        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // Service is not running initially
        expect(find.text('启动服务'), findsOneWidget);

        // Tap start service button
        await tester.tap(find.text('启动服务'));
        await tester.pumpAndSettle();

        // After starting, service should be running — "停止服务" button should appear
        expect(find.text('停止服务'), findsOneWidget);
        expect(find.text('启动服务'), findsNothing);
      },
    );

    testWidgets('tapping stop service button stops service and updates status',
        (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(true);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Service is running initially
      expect(find.text('停止服务'), findsOneWidget);

      // Tap stop service button
      await tester.tap(find.text('停止服务'));
      await tester.pumpAndSettle();

      // After stopping, service should be stopped — "启动服务" button should appear
      expect(find.text('启动服务'), findsOneWidget);
      expect(find.text('停止服务'), findsNothing);
    });

    testWidgets('tapping re-detect button re-checks service status', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(false);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Service not running — start button visible
      expect(find.text('启动服务'), findsOneWidget);

      // Change mock to indicate service is now running
      mock.setServiceRunning(true);

      // Tap re-detect
      await tester.tap(find.text('重新检测'));
      await tester.pumpAndSettle();

      // After re-detect, service status should be updated — stop button visible
      expect(find.text('停止服务'), findsOneWidget);
      expect(find.text('启动服务'), findsNothing);
    });

    testWidgets('shows restart service button when service is running', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(true);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Should show "重新启动服务" button
      expect(find.text('重新启动服务'), findsOneWidget);
    });

    testWidgets('tapping restart service button restarts service', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(true);
      mock.setStartResult(true);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Service running — should see restart button
      expect(find.text('重新启动服务'), findsOneWidget);

      // Tap restart
      await tester.tap(find.text('重新启动服务'));
      await tester.pumpAndSettle();

      // After restart, service should still be running
      expect(find.text('停止服务'), findsOneWidget);
      expect(find.text('重新启动服务'), findsOneWidget);
    });
  });

  group('BackgroundOptimizationPage - error handling', () {
    testWidgets('handles service check error gracefully', (tester) async {
      final mock = registerMockPlatform();
      mock.setThrowOnCheck(true);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Should show error status
      expect(find.text('无法检测后台服务状态'), findsOneWidget);
      expect(find.text('后台服务状态未知，请重新检测以确认服务是否运行。'), findsOneWidget);
      // Should still show re-detect button
      expect(find.text('重新检测'), findsOneWidget);
      // Should show start button since service is not running
      expect(find.text('启动服务'), findsOneWidget);
    });

    testWidgets('start service handles platform error gracefully', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setThrowOnCheck(true);
      mock.setThrowOnStart(true);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Should show error status initially
      expect(find.text('无法检测后台服务状态'), findsOneWidget);

      // Tap start — should not crash
      await tester.tap(find.text('启动服务'));
      await tester.pumpAndSettle();

      // startBackgroundService 内部捕获异常并返回 false，
      // 页面应显示真实的失败状态（而非静默忽略）。
      expect(find.text('启动服务失败'), findsOneWidget);
      // UI should still be intact
      expect(find.text('启动服务'), findsOneWidget);
    });
  });

  group('BackgroundOptimizationPage - service status display', () {
    testWidgets('shows running status when service is running', (tester) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(true);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Should show running status
      expect(find.text('后台服务运行中'), findsOneWidget);
    });

    testWidgets('shows not running status when service is not running', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(false);

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Should show not running status
      expect(find.text('后台服务未启动'), findsOneWidget);
    });
  });

  group('BackgroundOptimizationPage - platform specific messaging', () {
    /// Puts the desktop tray service into the ready state so the page
    /// renders the tray-resident copy (matching a real desktop session).
    Future<void> makeTrayReady() async {
      await DesktopAppService.instance.setupTrayAndCloseBehavior();
    }

    for (final closeMinimize in [true, false]) {
      for (final disposeBeforeReady in [false, true]) {
        testWidgets(
          'async tray readiness refreshes status (minimize: $closeMinimize, disposed: $disposeBeforeReady)',
          (tester) async {
            registerMockPlatform();
            SharedPreferences.setMockInitialValues({
              'desktop_close_minimize': closeMinimize,
            });
            debugDefaultTargetPlatformOverride = TargetPlatform.windows;
            final service = DesktopAppService.instance;
            _resetDesktopAppServiceForTest();
            final menuReady = Completer<void>();
            service.setTrayAdapterForTesting(
              _TestDesktopTrayAdapter(
                onSetContextMenu: (_) => menuReady.future,
              ),
            );
            tester.view.physicalSize = const Size(1080, 4000);
            tester.view.devicePixelRatio = 1.0;
            try {
              final setup = service.setupTrayAndCloseBehavior();
              await tester.pumpWidget(_buildTestApp());
              await tester.pumpAndSettle();
              expect(service.isTrayReady, isFalse);
              expect(find.text('桌面端托盘暂不可用，关闭窗口将直接退出'), findsOneWidget);

              if (disposeBeforeReady) {
                await tester.pumpWidget(const SizedBox.shrink());
              }
              menuReady.complete();
              await tester.pumpAndSettle();
              await setup;
              expect(service.isTrayReady, isTrue);
              expect(tester.takeException(), isNull);
              if (!disposeBeforeReady) {
                expect(find.text('桌面端托盘暂不可用，关闭窗口将直接退出'), findsNothing);
                expect(
                  find.text(closeMinimize ? '桌面端使用托盘驻留保活' : '桌面端关闭窗口时退出应用'),
                  findsOneWidget,
                );
              }
            } finally {
              if (!menuReady.isCompleted) menuReady.complete();
              await tester.pumpWidget(const SizedBox.shrink());
              _resetDesktopAppServiceForTest();
              debugDefaultTargetPlatformOverride = null;
              tester.view.resetPhysicalSize();
              tester.view.resetDevicePixelRatio();
            }
          },
        );
      }
    }

    testWidgets('desktop platforms explain tray-resident close behavior', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(false);

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await makeTrayReady();

        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // The desktop description must mention the tray-resident behavior
        // (also present in the close-minimize toggle's detail text).
        expect(find.text('桌面端使用托盘驻留保活'), findsOneWidget);
        expect(find.textContaining('桌面平台已启用托盘驻留'), findsOneWidget);
        expect(find.textContaining('系统托盘'), findsWidgets);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        _resetDesktopAppServiceForTest();
      }
    });

    testWidgets(
      'desktop platforms explain close-to-quit with a ready tray when close-minimize is disabled',
      (tester) async {
        registerMockPlatform();
        SharedPreferences.setMockInitialValues({
          'desktop_close_minimize': false,
        });
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          await makeTrayReady();
          expect(DesktopAppService.instance.isTrayReady, isTrue);

          tester.view.physicalSize = const Size(1080, 4000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(_buildTestApp());
          await tester.pumpAndSettle();

          expect(find.text('桌面端关闭窗口时退出应用'), findsOneWidget);
          expect(find.textContaining('关闭窗口后应用会按现有退出确认流程处理并退出'), findsOneWidget);
          expect(find.textContaining('桌面平台已启用托盘驻留'), findsNothing);
        } finally {
          debugDefaultTargetPlatformOverride = null;
          _resetDesktopAppServiceForTest();
        }
      },
    );

    testWidgets('linux explains restore via the tray menu', (tester) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(false);

      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await makeTrayReady();

        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // On Linux, restore happens via the tray menu, not icon click.
        expect(find.textContaining('托盘菜单选择「显示主窗口」'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        _resetDesktopAppServiceForTest();
      }
    });

    testWidgets('desktop platforms warn honestly when tray is unavailable', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(false);

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        // No tray setup performed — the service is not tray-ready.
        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // 状态行与描述卡片都会如实说明托盘不可用（不再显示
        // 「使用托盘驻留保活」的误导性文案）。
        expect(find.textContaining('托盘暂不可用'), findsWidgets);
        expect(find.textContaining('使用托盘驻留保活'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('android shows battery optimization card', (tester) async {
      registerMockPlatform();

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Default test platform is Android — the battery card must render its
      // status row (mock reports the app already ignores battery optimization).
      expect(find.text('已忽略电池优化'), findsOneWidget);
    });

    testWidgets('android shows exact-alarm button when permission is missing', (
      tester,
    ) async {
      registerMockPlatform();
      // Mock reports exact alarms are NOT permitted (Android 14+ default).
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.johntsui.stroom/keepalive'),
        (MethodCall methodCall) async =>
            methodCall.method == 'canScheduleExactAlarms' ? false : true,
      );

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('允许精确闹钟（保活更可靠）'), findsOneWidget);
    });

    testWidgets('exact-alarm status is re-checked when the app resumes', (
      tester,
    ) async {
      // 回归：精确闹钟权限只可能在系统设置中变更（撤销时系统不发
      // 广播），回到前台必须重新检测，否则按钮状态永远是旧的。
      var exactAlarmsAllowed = false;
      registerMockPlatform();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('com.johntsui.stroom/keepalive'),
        (MethodCall methodCall) async =>
            methodCall.method == 'canScheduleExactAlarms'
                ? exactAlarmsAllowed
                : true,
      );

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // 初始：权限缺失 → 显示授权按钮。
      expect(find.text('允许精确闹钟（保活更可靠）'), findsOneWidget);

      // 用户在系统设置中授予权限 → 回到前台 → 按钮必须消失。
      exactAlarmsAllowed = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(
        find.text('允许精确闹钟（保活更可靠）'),
        findsNothing,
        reason: 'resume 后必须重新检测精确闹钟权限',
      );
    });
  });

  group('BackgroundOptimizationPage - keep-alive strategy toggles (watchdog)',
      () {
    testWidgets('turning the watchdog off disarms the native alarm', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(false);
      SharedPreferences.setMockInitialValues({
        'background_service_watchdog': true,
      });

      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('AlarmManager 看门狗'));
      await tester.pumpAndSettle();

      expect(
        keepAliveCalls.any((c) => c.method == 'stopKeepAlive'),
        isTrue,
        reason:
            'disabling the watchdog must cancel the native keep-alive alarm',
      );
    });

    testWidgets(
      'turning the watchdog on for a temporary running service preserves temporary intent',
      (tester) async {
        final mock = registerMockPlatform();
        mock.setServiceRunning(true);

        // Watchdog starts disabled so the toggle can be turned on.
        SharedPreferences.setMockInitialValues({
          'background_service_watchdog': false,
          'background_service_enabled': false,
          'background_service_cold_start_restore': false,
        });
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('AlarmManager 看门狗'));
        await tester.pumpAndSettle();

        expect(prefs.getBool('background_service_watchdog'), isTrue);
        expect(prefs.getBool('background_service_enabled'), isFalse);
        expect(
          await stopBackgroundServiceIfNotUserEnabled(),
          isTrue,
          reason: 'CatCatch idle cleanup must still be allowed to stop a '
              'temporary service after the watchdog is enabled',
        );
        expect(mock._isRunning, isFalse);
      },
    );

    testWidgets(
      'turning the watchdog on for a persistent running service retains recovery',
      (tester) async {
        final mock = registerMockPlatform()..setServiceRunning(true);

        // Watchdog starts disabled so the toggle can be turned on.
        SharedPreferences.setMockInitialValues({
          'background_service_watchdog': false,
          'background_service_enabled': true,
          'background_service_cold_start_restore': false,
        });
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('AlarmManager 看门狗'));
        await tester.pumpAndSettle();

        expect(prefs.getBool('background_service_watchdog'), isTrue);
        expect(prefs.getBool('background_service_enabled'), isTrue);
        expect(
          keepAliveCalls.map((call) => call.method),
          contains('rearmKeepAlive'),
          reason: 'enabling the watchdog must retain recovery for a running '
              'service with persistent user intent',
        );
      },
    );

    testWidgets(
      're-arms the watchdog for a stopped service with enabled persistent intent',
      (tester) async {
        final mock = registerMockPlatform()..setServiceRunning(false);
        SharedPreferences.setMockInitialValues({
          'background_service_watchdog': false,
          'background_service_enabled': true,
          'background_service_cold_start_restore': false,
        });
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        final toggle = find.ancestor(
          of: find.text('AlarmManager 看门狗'),
          matching: find.byType(SwitchListTile),
        );
        expect(find.text('后台服务未启动'), findsOneWidget);
        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
        expect(prefs.getBool('background_service_watchdog'), isTrue);
        expect(prefs.getBool('background_service_enabled'), isTrue);
        expect(mock.startCallCount, 0);
        expect(
          keepAliveCalls.map((call) => call.method),
          contains('rearmKeepAlive'),
          reason: 'a stopped but persistently enabled service must regain its '
              'native recovery schedule when the watchdog is enabled',
        );
      },
    );

    testWidgets(
      're-arms the watchdog for a running service when persisted intent cannot be read',
      (tester) async {
        final mock = registerMockPlatform()..setServiceRunning(true);
        SharedPreferences.setMockInitialValues({
          'background_service_watchdog': false,
          'background_service_enabled': 'unreadable',
          'background_service_cold_start_restore': false,
        });
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        final toggle = find.ancestor(
          of: find.text('AlarmManager 看门狗'),
          matching: find.byType(SwitchListTile),
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(prefs.getBool('background_service_watchdog'), isTrue);
        expect(prefs.get('background_service_enabled'), 'unreadable');
        expect(mock.startCallCount, 0);
        expect(
          keepAliveCalls.map((call) => call.method),
          contains('rearmKeepAlive'),
          reason: 'an unreadable persisted intent must retain recovery instead '
              'of reporting success without scheduling the watchdog',
        );
      },
    );

    testWidgets(
      'reports watchdog re-arm failure for an enabled stopped service',
      (tester) async {
        final mock = registerMockPlatform()..setServiceRunning(false);
        SharedPreferences.setMockInitialValues({
          'background_service_watchdog': false,
          'background_service_enabled': true,
          'background_service_cold_start_restore': false,
        });
        final prefs = await SharedPreferences.getInstance();

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.johntsui.stroom/keepalive'),
          (MethodCall call) async {
            keepAliveCalls.add(call);
            return call.method != 'rearmKeepAlive';
          },
        );

        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        final toggle = find.ancestor(
          of: find.text('AlarmManager 看门狗'),
          matching: find.byType(SwitchListTile),
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(find.text('看门狗激活失败，后台服务保活状态未确认'), findsOneWidget);
        expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
        expect(prefs.getBool('background_service_watchdog'), isTrue);
        expect(prefs.getBool('background_service_enabled'), isTrue);
        expect(mock.startCallCount, 0);
        expect(
          keepAliveCalls.map((call) => call.method),
          contains('rearmKeepAlive'),
        );
      },
    );

    testWidgets(
      're-arms the watchdog while the initial service status check is pending',
      (tester) async {
        final status = Completer<bool>();
        final mock = registerMockPlatform()
          ..setServiceRunning(false)
          ..setServiceStatusCompleter(status);
        SharedPreferences.setMockInitialValues({
          'background_service_watchdog': false,
          'background_service_enabled': true,
          'background_service_cold_start_restore': false,
        });
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pump();
        await tester.pump();
        expect(find.text('正在检测...'), findsOneWidget);

        final toggle = find.ancestor(
          of: find.text('AlarmManager 看门狗'),
          matching: find.byType(SwitchListTile),
        );
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
        await tester.tap(toggle);
        await tester.pump();

        expect(prefs.getBool('background_service_watchdog'), isTrue);
        expect(prefs.getBool('background_service_enabled'), isTrue);
        expect(mock.startCallCount, 0);
        expect(
          keepAliveCalls.map((call) => call.method),
          contains('rearmKeepAlive'),
          reason: 'the pending first check must not leave persisted recovery '
              'intent without a native alarm',
        );

        status.complete(false);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'does not start or re-arm a stopped service with disabled persistent intent',
      (tester) async {
        final mock = registerMockPlatform()..setServiceRunning(false);
        SharedPreferences.setMockInitialValues({
          'background_service_watchdog': false,
          'background_service_enabled': false,
          'background_service_cold_start_restore': false,
        });
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        final toggle = find.ancestor(
          of: find.text('AlarmManager 看门狗'),
          matching: find.byType(SwitchListTile),
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(prefs.getBool('background_service_watchdog'), isTrue);
        expect(prefs.getBool('background_service_enabled'), isFalse);
        expect(mock.startCallCount, 0);
        expect(
          keepAliveCalls.map((call) => call.method),
          isNot(contains('rearmKeepAlive')),
          reason: 'watchdog preference changes must preserve an explicit stop',
        );
        expect(
          keepAliveCalls.map((call) => call.method),
          isNot(contains('startKeepAlive')),
        );
      },
    );

    testWidgets('re-arms the watchdog when service status cannot be checked', (
      tester,
    ) async {
      final mock = registerMockPlatform()
        ..setServiceRunning(true)
        ..setThrowOnCheck(true);
      SharedPreferences.setMockInitialValues({
        'background_service_watchdog': false,
        'background_service_enabled': true,
        'background_service_cold_start_restore': false,
      });
      final prefs = await SharedPreferences.getInstance();

      tester.view.physicalSize = const Size(1080, 5000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      final toggle = find.ancestor(
        of: find.text('AlarmManager 看门狗'),
        matching: find.byType(SwitchListTile),
      );
      expect(find.text('无法检测后台服务状态'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(prefs.getBool('background_service_watchdog'), isTrue);
      expect(prefs.getBool('background_service_enabled'), isTrue);
      expect(mock._isRunning, isTrue);
      expect(mock.startCallCount, 0);
      expect(
        keepAliveCalls.map((call) => call.method),
        contains('rearmKeepAlive'),
        reason: 'enabling the watchdog after an unknown status must attempt '
            'to restore the native recovery schedule',
      );
    });

    testWidgets(
      'reports watchdog re-arm failure while retaining enabled intent',
      (tester) async {
        final mock = registerMockPlatform()..setServiceRunning(true);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('background_service_watchdog', false);
        await prefs.setBool('background_service_enabled', true);
        await prefs.setBool('background_service_cold_start_restore', false);

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.johntsui.stroom/keepalive'),
          (MethodCall call) async {
            keepAliveCalls.add(call);
            return call.method != 'rearmKeepAlive';
          },
        );

        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        final toggle = find.ancestor(
          of: find.text('AlarmManager 看门狗'),
          matching: find.byType(SwitchListTile),
        );
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(find.text('看门狗激活失败，后台服务保活状态未确认'), findsOneWidget);
        expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
        expect(prefs.getBool('background_service_watchdog'), isTrue);
        expect(prefs.getBool('background_service_enabled'), isTrue);
        expect(mock._isRunning, isTrue);
        expect(
          keepAliveCalls.map((call) => call.method),
          contains('rearmKeepAlive'),
        );
      },
    );

    testWidgets('watchdog remains off when enabling its preference fails', (
      tester,
    ) async {
      final mock = registerMockPlatform()..setServiceRunning(true);
      final prefs = await SharedPreferences.getInstance();
      final originalStore = await _failRecoveryPreferenceWrites(
        prefs,
        data: const {
          'flutter.background_service_watchdog': false,
          'flutter.background_service_cold_start_restore': false,
        },
        failedKeys: const {'flutter.background_service_watchdog'},
      );
      addTearDown(() {
        SharedPreferencesStorePlatform.instance = originalStore;
      });

      tester.view.physicalSize = const Size(1080, 5000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      final toggle = find.ancestor(
        of: find.text('AlarmManager 看门狗'),
        matching: find.byType(SwitchListTile),
      );
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(prefs.getBool('background_service_watchdog'), isFalse);
      expect(
        keepAliveCalls.any((call) => call.method == 'startKeepAlive'),
        isFalse,
        reason: 'a rejected enable must not act on an unsaved watchdog choice',
      );
      expect(mock._isRunning, isTrue);
    });

    testWidgets(
      'cold-start restore remains off when enabling its preference fails',
      (tester) async {
        registerMockPlatform();
        final prefs = await SharedPreferences.getInstance();
        final originalStore = await _failRecoveryPreferenceWrites(
          prefs,
          data: const {
            'flutter.background_service_watchdog': false,
            'flutter.background_service_cold_start_restore': false,
          },
          failedKeys: const {'flutter.background_service_cold_start_restore'},
        );
        addTearDown(() {
          SharedPreferencesStorePlatform.instance = originalStore;
        });

        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        final toggle = find.ancestor(
          of: find.text('冷启动自动恢复'),
          matching: find.byType(SwitchListTile),
        );
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
        expect(prefs.getBool('background_service_cold_start_restore'), isFalse);
      },
    );
  });
  group('BackgroundOptimizationPage - keep-alive strategy toggles', () {
    testWidgets('strategy details wrap below the switch row at phone width', (
      tester,
    ) async {
      registerMockPlatform();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        debugDefaultTargetPlatformOverride = null;
      });

      await tester.pumpWidget(_buildTestApp(locale: const Locale('de', 'DE')));
      await tester.pumpAndSettle();

      final strings = AppLocalizations.of(
        tester.element(find.byType(BackgroundOptimizationPage)),
      )!;
      final watchdogDetail = find.textContaining(
        strings.backgroundOptimizationWatchdogDetail.split('\n').first,
      );
      final coldStartDetail = find.textContaining(
        strings.backgroundOptimizationColdStartDetail.split('\n').first,
      );
      expect(watchdogDetail, findsOneWidget);
      expect(coldStartDetail, findsOneWidget);
      expect(tester.getSize(watchdogDetail).width, greaterThan(240));
      expect(tester.getSize(coldStartDetail).width, greaterThan(240));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Android shows all three strategy toggles', (tester) async {
      registerMockPlatform();
      tester.view.physicalSize = const Size(1080, 5000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('AlarmManager 看门狗'), findsOneWidget);
      expect(find.text('冷启动自动恢复'), findsOneWidget);
      expect(find.text('电池优化提醒'), findsOneWidget);
      // Desktop-only card must NOT be shown on Android
      expect(find.text('关闭窗口时最小化'), findsNothing);
    });

    testWidgets(
      'toggling watchdog off persists the pref and disables the alarm',
      (tester) async {
        registerMockPlatform();
        SharedPreferences.setMockInitialValues({
          'background_service_watchdog': true,
        });
        // Record keep-alive channel calls.
        final keepAliveCalls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('com.johntsui.stroom/keepalive'),
          (MethodCall call) async {
            keepAliveCalls.add(call.method);
            return true;
          },
        );

        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // Tap the watchdog switch (SwitchListTile) to turn it off.
        await tester.tap(find.byType(SwitchListTile).first);
        await tester.pumpAndSettle();

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('background_service_watchdog'), isFalse);
        expect(keepAliveCalls, contains('stopKeepAlive'));
      },
    );

    testWidgets('disabling battery reminder hides the battery card', (
      tester,
    ) async {
      registerMockPlatform();
      tester.view.physicalSize = const Size(1080, 5000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Battery card is initially visible (Android + reminder enabled).
      expect(find.text('已忽略电池优化'), findsOneWidget);

      // The battery reminder toggle is the last SwitchListTile.
      await tester.tap(find.byType(SwitchListTile).last);
      await tester.pumpAndSettle();

      // Battery card disappears after the reminder is disabled.
      expect(find.text('已忽略电池优化'), findsNothing);
    });

    testWidgets('iOS shows only the cold-start toggle', (tester) async {
      registerMockPlatform();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('冷启动自动恢复'), findsOneWidget);
        // Android-only toggles must not appear on iOS
        expect(find.text('AlarmManager 看门狗'), findsNothing);
        expect(find.text('电池优化提醒'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('desktop shows close-minimize card instead of mobile toggles', (
      tester,
    ) async {
      registerMockPlatform();
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // Desktop keep-alive card with minimize-on-close toggle + quit button
        expect(find.text('关闭窗口时最小化'), findsOneWidget);
        expect(find.text('完全退出应用'), findsOneWidget);
        // Mobile strategy toggles must not appear on desktop
        expect(find.text('AlarmManager 看门狗'), findsNothing);
        expect(find.text('冷启动自动恢复'), findsNothing);
        // iOS-only background note card must not appear on desktop
        expect(find.text('iOS 后台任务提示'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets(
      'toggling desktop close-minimize off persists the pref but keeps the close interception',
      (tester) async {
        registerMockPlatform();
        // Record calls through the injected window-manager adapter.
        final windowCalls = _testDesktopWindowManagerAdapter.calls;
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
          expect(DesktopAppService.instance.isTrayReady, isTrue);

          tester.view.physicalSize = const Size(1080, 5000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(_buildTestApp());
          await tester.pumpAndSettle();

          expect(find.text('桌面端使用托盘驻留保活'), findsOneWidget);

          // The desktop card has exactly one SwitchListTile.
          await tester.tap(find.byType(SwitchListTile).first);
          await tester.pumpAndSettle();

          // The preference is persisted...
          final prefs = await SharedPreferences.getInstance();
          expect(prefs.getBool('desktop_close_minimize'), isFalse);
          expect(
            tester
                .widget<SwitchListTile>(find.byType(SwitchListTile).first)
                .value,
            isFalse,
          );
          expect(find.text('桌面端关闭窗口时退出应用'), findsOneWidget);
          expect(find.textContaining('关闭窗口后应用会按现有退出确认流程处理并退出'), findsOneWidget);
          // ...but the close interception must NEVER be released:
          // releasing it would let the native layer destroy the window
          // before the quit confirmation can run.
          final preventCloseCalls =
              windowCalls.where((c) => c.method == 'setPreventClose').toList();
          expect(preventCloseCalls, isNotEmpty);
          expect(
            preventCloseCalls.every(
              (c) => (c.arguments as Map)['isPreventClose'] == true,
            ),
            isTrue,
            reason: 'setPreventClose(false) 会释放拦截，导致退出确认失效',
          );
        } finally {
          debugDefaultTargetPlatformOverride = null;
          _resetDesktopAppServiceForTest();
        }
      },
    );

    testWidgets(
      'keeps saved close behavior when the desktop preference write fails',
      (tester) async {
        registerMockPlatform();
        _resetDesktopAppServiceForTest();
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        final originalExitApp = DesktopAppService.exitApp;
        final exitCodes = <int>[];
        DesktopAppService.exitApp = exitCodes.add;
        try {
          final prefs = await SharedPreferences.getInstance();
          final originalStore = SharedPreferencesStorePlatform.instance;
          SharedPreferencesStorePlatform.instance =
              _FailingDesktopCloseMinimizePreferenceStore({
            'flutter.desktop_close_minimize': true,
          });
          await prefs.reload();
          addTearDown(() {
            SharedPreferencesStorePlatform.instance = originalStore;
          });

          tester.view.physicalSize = const Size(1080, 5000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final windowCalls = _testDesktopWindowManagerAdapter.calls;
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
          expect(DesktopAppService.instance.isTrayReady, isTrue);

          await tester.pumpWidget(_buildTestApp());
          await tester.pumpAndSettle();

          final toggle = find.byType(SwitchListTile).first;
          expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
          await tester.tap(toggle);
          await tester.pumpAndSettle();

          expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

          // A close must use the same live SharedPreferences cache as the
          // failed write; reloading here would mask a stale cached false value.
          DesktopAppService.instance.onWindowClose();
          await tester.pump(const Duration(milliseconds: 20));

          expect(
            windowCalls.where((call) => call.method == 'hide'),
            hasLength(1),
          );
          expect(
            windowCalls.where((call) => call.method == 'destroy'),
            isEmpty,
          );
          expect(exitCodes, isEmpty);
          expect(prefs.getBool('desktop_close_minimize'), isTrue);
        } finally {
          DesktopAppService.exitApp = originalExitApp;
          debugDefaultTargetPlatformOverride = null;
          _resetDesktopAppServiceForTest();
        }
      },
    );

    testWidgets(
      'does not re-arm close interception when the tray is unavailable',
      (tester) async {
        // 托盘注册失败（未 mock tray 通道）→ DesktopAppService 已回滚为
        // 「关闭即退出」。页面此时绝不能只恢复 setPreventClose 而不恢复
        // 事件监听 —— 否则窗口将无法关闭。
        registerMockPlatform();
        final windowCalls = _testDesktopWindowManagerAdapter.calls;
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          expect(DesktopAppService.instance.isTrayReady, isFalse);

          tester.view.physicalSize = const Size(1080, 5000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(_buildTestApp());
          await tester.pumpAndSettle();

          await tester.tap(find.byType(SwitchListTile).first);
          await tester.pumpAndSettle();

          // 页面加载与切换开关都不应武装关闭拦截。
          final preventCloseCalls =
              windowCalls.where((c) => c.method == 'setPreventClose').toList();
          expect(preventCloseCalls, isEmpty, reason: '托盘不可用时重新武装拦截会制造无法关闭的窗口');
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets('re-checks service status when app resumes from background', (
      tester,
    ) async {
      final mock = registerMockPlatform();
      mock.setServiceRunning(false);

      tester.view.physicalSize = const Size(1080, 5000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();
      expect(find.text('后台服务未启动'), findsOneWidget);

      // The service was started elsewhere while the app was in background.
      mock.setServiceRunning(true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('后台服务运行中'), findsOneWidget);
    });

    testWidgets('quit button exits directly when no tasks are running', (
      tester,
    ) async {
      registerMockPlatform();
      // Record calls through the injected window-manager adapter.
      final windowCalls = _testDesktopWindowManagerAdapter.calls;
      // Record the process exit instead of actually exiting.
      final exitCodes = <int>[];
      DesktopAppService.exitApp = exitCodes.add;
      try {
        _resetDesktopAppServiceForTest();
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // No quit-confirmation callback injected — quit proceeds directly.
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('完全退出应用'));
        await tester.pumpAndSettle();

        // Quits immediately without a confirmation dialog,
        // destroying the window and exiting the process.
        expect(find.text('退出应用？'), findsNothing);
        expect(windowCalls.where((c) => c.method == 'destroy'), hasLength(1));
        expect(exitCodes, [0]);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        DesktopAppService.exitApp = exit;
        _resetDesktopAppServiceForTest();
      }
    });
    testWidgets('quit button respects the injected quit confirmation', (
      tester,
    ) async {
      registerMockPlatform();
      final windowCalls = _testDesktopWindowManagerAdapter.calls;
      final exitCodes = <int>[];
      DesktopAppService.exitApp = exitCodes.add;
      try {
        _resetDesktopAppServiceForTest();
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // User cancels the confirmation -> nothing is destroyed, no exit.
        DesktopAppService.instance.onQuitConfirmation = () async => false;
        await tester.tap(find.text('完全退出应用'));
        await tester.pumpAndSettle();
        expect(windowCalls.where((c) => c.method == 'destroy'), isEmpty);
        expect(exitCodes, isEmpty);

        // User confirms -> window destroyed and process exits.
        DesktopAppService.instance.onQuitConfirmation = () async => true;
        await tester.tap(find.text('完全退出应用'));
        await tester.pumpAndSettle();
        expect(windowCalls.where((c) => c.method == 'destroy'), hasLength(1));
        expect(exitCodes, [0]);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        DesktopAppService.exitApp = exit;
        DesktopAppService.instance.onQuitConfirmation = null;
        _resetDesktopAppServiceForTest();
      }
    });
  });

  group('BackgroundOptimizationPage - iOS background note card', () {
    testWidgets(
      'no carrier shows unsupported notice',
      (tester) async {
        registerMockPlatform();
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          tester.view.physicalSize = const Size(1080, 5000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(_buildTestApp());
          await tester.pumpAndSettle();

          // 原生载体未实现，iOS 卡片显示不支持提示。
          expect(find.text('iOS 后台任务提示'), findsOneWidget);
          expect(
            find.textContaining('当前应用版本尚未提供任务常驻后台功能'),
            findsOneWidget,
          );
          expect(find.textContaining('每隔几分钟返回一次'), findsOneWidget);
          // 通用警示：勿在 App 切换器中划掉。
          expect(find.textContaining('请勿在 App 切换器中划掉'), findsOneWidget);
          // 桌面端卡片不显示。
          expect(find.text('关闭窗口时最小化'), findsNothing);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets('test override shows supported notice', (tester) async {
      registerMockPlatform();
      IosContinuedTaskService.debugForceSupported = true;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        tester.view.physicalSize = const Size(1080, 5000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('iOS 后台任务提示'), findsOneWidget);
        expect(find.textContaining('支持任务常驻后台'), findsOneWidget);
        expect(find.textContaining('低于 iOS 26'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('BackgroundOptimizationPage - platform tutorial cards', () {
    testWidgets('tutorial entry is below system environment detection', (
      tester,
    ) async {
      registerMockPlatform();
      tester.view.physicalSize = const Size(1080, 5000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      final detectionCard = find
          .ancestor(of: find.text('Android'), matching: find.byType(Card))
          .first;
      final tutorialCard = find.ancestor(
        of: find.text('查看各个平台的后台运行优化教程'),
        matching: find.byType(Card),
      );
      expect(
        tester.getTopLeft(tutorialCard).dy,
        greaterThan(tester.getBottomLeft(detectionCard).dy),
      );
      expect(find.text('Android 后台运行优化教程'), findsNothing);
    });

    testWidgets('platform tutorial page lists supported platforms', (
      tester,
    ) async {
      registerMockPlatform();
      tester.view.physicalSize = const Size(1080, 5000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看各个平台的后台运行优化教程'));
      await tester.pumpAndSettle();

      expect(find.text('Android 后台运行优化教程'), findsOneWidget);
      expect(find.text('iOS 后台运行优化教程'), findsOneWidget);
      expect(find.text('Windows 后台运行优化教程'), findsOneWidget);
      expect(find.text('macOS 后台运行优化教程'), findsOneWidget);
      expect(find.text('Linux 后台运行优化教程'), findsOneWidget);
      expect(find.text('Web 后台运行优化教程'), findsOneWidget);
    });
  });
}
