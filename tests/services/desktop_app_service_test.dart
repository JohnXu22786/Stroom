import 'dart:async';
import 'dart:io' show exit;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/background_service.dart' as background_service;
import 'package:stroom/services/desktop_app_service.dart';
import 'package:tray_manager/legacy.dart' show Menu, TrayListener;

/// Records window-manager calls without loading native FFI code.
class RecordingChannelMock implements DesktopWindowManagerAdapter {
  final List<MethodCall> calls = [];
  final List<DesktopWindowListener> listeners = [];
  Object? throwError;
  String? throwOnMethod;
  bool hasListeners = false;

  void _record(String method, [Object? arguments]) {
    calls.add(MethodCall(method, arguments));
    if (throwError != null &&
        (throwOnMethod == null || throwOnMethod == method)) {
      throw throwError!;
    }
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

class _RecordingTrayAdapter implements DesktopTrayAdapter {
  _RecordingTrayAdapter(this.mock);

  final RecordingChannelMock mock;

  void _record(String method, [Object? arguments]) {
    mock.calls.add(MethodCall(method, arguments));
    if (mock.throwError != null &&
        (mock.throwOnMethod == null || mock.throwOnMethod == method)) {
      throw mock.throwError!;
    }
  }

  @override
  Future<void> setIcon(String iconPath) async =>
      _record('setIcon', {'iconPath': iconPath});

  @override
  Future<void> setToolTip(String toolTip) async =>
      _record('setToolTip', {'toolTip': toolTip});

  @override
  Future<void> setContextMenu(Menu menu) async =>
      _record('setContextMenu', {'menu': menu.toJson()});

  @override
  Future<void> popUpContextMenu() async => _record('popUpContextMenu');

  @override
  Future<void> destroy() async => _record('destroy');

  @override
  void addListener(TrayListener listener) {
    mock.hasListeners = true;
    _record('addListener');
  }

  @override
  void removeListener(TrayListener listener) {
    mock.hasListeners = false;
    // Listener cleanup must not replay a tray failure deliberately injected
    // into operational calls by an error-path test.
    mock.calls.add(const MethodCall('removeListener'));
  }
}

class _PendingFailedDesktopCloseMinimizePreferenceStore
    extends InMemorySharedPreferencesStore {
  _PendingFailedDesktopCloseMinimizePreferenceStore(Map<String, Object> data)
      : super.withData(data);

  final writeStarted = Completer<void>();
  final writeResult = Completer<bool>();

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (valueType == 'Bool' &&
        key == 'flutter.desktop_close_minimize' &&
        value == false) {
      if (!writeStarted.isCompleted) writeStarted.complete();
      return writeResult.future;
    }
    return super.setValue(valueType, key, value);
  }
}

/// Registers recording adapters for window_manager and tray_manager.
Map<String, RecordingChannelMock> registerChannelMocks() {
  final mocks = <String, RecordingChannelMock>{
    'window_manager': RecordingChannelMock(),
    'tray_manager': RecordingChannelMock(),
  };
  DesktopAppService.instance.setWindowManagerAdapterForTesting(
    mocks['window_manager']!,
  );
  DesktopAppService.instance.setTrayAdapterForTesting(
    _RecordingTrayAdapter(mocks['tray_manager']!),
  );
  return mocks;
}

/// Runs [body] with the desktop platform override active.
Future<void> withDesktopPlatform(
  TargetPlatform platform,
  Future<void> Function() body,
) async {
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

bool _calledWith(List<MethodCall> calls, String method) {
  return calls.any((c) => c.method == method);
}

Future<void> _emitWindowClose(RecordingChannelMock windowManager) async {
  for (final listener in windowManager.listeners.toList()) {
    listener.onWindowClose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Restore the default exit function between tests.
    DesktopAppService.exitApp = exit;
    DesktopAppService.instance.resetForTesting();
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('DesktopAppService - platform gating', () {
    test('isDesktopPlatform is false on non-desktop platforms', () {
      // Test environment default is Android — desktop service must not run.
      expect(DesktopAppService.isDesktopPlatform, isFalse);
    });

    test('isDesktopPlatform is true for Windows, macOS and Linux', () {
      for (final platform in [
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          DesktopAppService.isDesktopPlatform,
          isTrue,
          reason: '$platform should be a desktop platform',
        );
      }
      debugDefaultTargetPlatformOverride = null;
    });

    test('initialize() is a no-op on non-desktop platforms', () async {
      final mocks = registerChannelMocks();
      await DesktopAppService.instance.initialize();
      expect(mocks['window_manager']!.calls, isEmpty);
    });
  });

  group('DesktopAppService - initialization', () {
    test(
      'initialize() calls window_manager ensureInitialized on Windows',
      () async {
        final mocks = registerChannelMocks();
        await withDesktopPlatform(TargetPlatform.windows, () async {
          await DesktopAppService.instance.initialize();
        });
        expect(
          _calledWith(mocks['window_manager']!.calls, 'ensureInitialized'),
          isTrue,
        );
      },
    );

    test('initialize() is idempotent', () async {
      final mocks = registerChannelMocks();
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.initialize();
        await DesktopAppService.instance.initialize();
      });
      final ensureCount = mocks['window_manager']!
          .calls
          .where((c) => c.method == 'ensureInitialized')
          .length;
      expect(ensureCount, 1);
    });

    test(
      'initialize intercepts close before tray setup during startup',
      () async {
        SharedPreferences.setMockInitialValues({
          'desktop_close_minimize': true,
        });
        final mocks = registerChannelMocks();
        final exitCodes = <int>[];
        DesktopAppService.exitApp = exitCodes.add;

        await withDesktopPlatform(TargetPlatform.windows, () async {
          // main() awaits initialize() before runApp(), while tray setup is
          // deferred until Application's first post-frame callback.
          await DesktopAppService.instance.initialize();

          final windowCalls = mocks['window_manager']!.calls;
          expect(
            windowCalls.any(
              (call) =>
                  call.method == 'setPreventClose' &&
                  (call.arguments as Map)['isPreventClose'] == true,
            ),
            isTrue,
            reason:
                'the native close guard must be armed before the first frame',
          );
          expect(
            mocks['window_manager']!.listeners.contains(
                  DesktopAppService.instance,
                ),
            isTrue,
          );
          expect(
            mocks['tray_manager']!.calls,
            isEmpty,
            reason: 'tray setup has not started before the first frame',
          );

          // A native close in this interval is intercepted but must leave the
          // startup window visible until a tray is available.
          await _emitWindowClose(mocks['window_manager']!);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(
            windowCalls.where((call) => call.method == 'hide'),
            isEmpty,
            reason: 'the startup window cannot hide before a tray is ready',
          );
          expect(exitCodes, isEmpty);

          // Once the tray is ready, the saved minimize preference applies to
          // the close request received during startup.
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        expect(
          mocks['window_manager']!.calls.where((call) => call.method == 'hide'),
          hasLength(1),
        );
        expect(exitCodes, isEmpty);
      },
    );
  });

  group('DesktopAppService - tray setup', () {
    test('tray tooltip and menu labels follow the selected locale', () async {
      final service = DesktopAppService.instance;
      final mocks = registerChannelMocks();
      await withDesktopPlatform(TargetPlatform.windows, () async {
        service.updateLocaleOverride(const Locale('en', 'US'));
        await service.setupTrayAndCloseBehavior();
      });

      var tooltipCall = mocks['tray_manager']!.calls.firstWhere(
            (call) => call.method == 'setToolTip',
          );
      expect(
        (tooltipCall.arguments as Map)['toolTip'],
        'Stroom is running in the background',
      );
      var menuCall = mocks['tray_manager']!.calls.firstWhere(
            (call) => call.method == 'setContextMenu',
          );
      var menuItems =
          ((menuCall.arguments as Map)['menu'] as Map)['items'] as List;
      expect(menuItems.map((item) => (item as Map)['label']), [
        'Show Main Window',
        '',
        'Quit Stroom',
      ]);

      service.updateLocaleOverride(const Locale('zh', 'CN'));
      await Future<void>.delayed(Duration.zero);
      tooltipCall = mocks['tray_manager']!
          .calls
          .where((call) => call.method == 'setToolTip')
          .last;
      expect((tooltipCall.arguments as Map)['toolTip'], 'Stroom 正在后台运行');
      menuCall = mocks['tray_manager']!
          .calls
          .where((call) => call.method == 'setContextMenu')
          .last;
      menuItems = ((menuCall.arguments as Map)['menu'] as Map)['items'] as List;
      expect(menuItems.map((item) => (item as Map)['label']), [
        '显示主窗口',
        '',
        '退出 Stroom',
      ]);
    });

    test(
      'setupTrayAndCloseBehavior prevents close and registers tray',
      () async {
        DesktopAppService.instance.updateLocaleOverride(
          const Locale('zh', 'CN'),
        );
        final mocks = registerChannelMocks();
        await withDesktopPlatform(TargetPlatform.windows, () async {
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
        });

        final windowCalls = mocks['window_manager']!.calls;
        final trayCalls = mocks['tray_manager']!.calls;

        // Close interception must be enabled.
        expect(
          windowCalls.any(
            (c) =>
                c.method == 'setPreventClose' &&
                (c.arguments as Map)['isPreventClose'] == true,
          ),
          isTrue,
        );

        // Windows tray icon must be the .ico asset.
        final setIcon = trayCalls.where((c) => c.method == 'setIcon').toList();
        expect(setIcon, hasLength(1));
        final iconArg = (setIcon.single.arguments as Map)['iconPath'] as String;
        expect(iconArg, contains('tray_icon.ico'));

        // Tooltip + menu must be registered.
        expect(_calledWith(trayCalls, 'setToolTip'), isTrue);
        final menuCall = trayCalls.firstWhere(
          (c) => c.method == 'setContextMenu',
        );
        final menuJson = (menuCall.arguments as Map)['menu'] as Map;
        final labels = (menuJson['items'] as List)
            .map((e) => (e as Map)['label'] as String)
            .toList();
        expect(labels, contains('显示主窗口'));
        expect(labels, contains('退出 Stroom'));
      },
    );

    test('macOS keeps close interception when tray setup succeeds', () async {
      SharedPreferences.setMockInitialValues({'desktop_close_minimize': true});
      final mocks = registerChannelMocks();
      final exitCodes = <int>[];
      DesktopAppService.exitApp = exitCodes.add;
      await withDesktopPlatform(TargetPlatform.macOS, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        DesktopAppService.instance.onWindowClose();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });

      expect(DesktopAppService.instance.isTrayReady, isTrue);
      expect(
        mocks['window_manager']!.calls.any(
              (call) =>
                  call.method == 'setPreventClose' &&
                  (call.arguments as Map)['isPreventClose'] == true,
            ),
        isTrue,
        reason:
            'closing the window must still be intercepted while the tray is ready',
      );
      expect(
        mocks['window_manager']!.listeners.contains(DesktopAppService.instance),
        isTrue,
      );
      expect(_calledWith(mocks['window_manager']!.calls, 'hide'), isTrue);
      expect(exitCodes, isEmpty);
    });

    test('macOS tray failure allows closing the last window to exit', () async {
      final mocks = registerChannelMocks();
      mocks['tray_manager']!.throwError = 'tray unavailable';
      await withDesktopPlatform(TargetPlatform.macOS, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
      });

      expect(
        mocks['window_manager']!.calls.any(
              (call) =>
                  call.method == 'setPreventClose' &&
                  (call.arguments as Map)['isPreventClose'] == false,
            ),
        isTrue,
        reason:
            'without a tray, macOS must be allowed to close the last window',
      );
      expect(
        mocks['window_manager']!.listeners.contains(DesktopAppService.instance),
        isFalse,
      );
    });

    test('setupTrayAndCloseBehavior is idempotent', () async {
      final mocks = registerChannelMocks();
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
      });
      final setIconCount = mocks['tray_manager']!
          .calls
          .where((c) => c.method == 'setIcon')
          .length;
      expect(setIconCount, 1);
    });

    test('macOS and Linux use the .png tray icon', () async {
      for (final platform in [TargetPlatform.macOS, TargetPlatform.linux]) {
        DesktopAppService.instance.resetForTesting();
        final mocks = registerChannelMocks();
        await withDesktopPlatform(platform, () async {
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
        });
        final setIcon = mocks['tray_manager']!
            .calls
            .where((c) => c.method == 'setIcon')
            .toList();
        expect(setIcon, hasLength(1), reason: '$platform should set an icon');
        final iconArg = (setIcon.single.arguments as Map)['iconPath'] as String;
        expect(iconArg, contains('tray_icon.png'));
      }
    });

    test(
      'setupTrayAndCloseBehavior survives plugin errors gracefully',
      () async {
        final mocks = registerChannelMocks();
        mocks['tray_manager']!.throwError = 'tray unavailable';
        await withDesktopPlatform(TargetPlatform.windows, () async {
          // Must not throw — tray failure must not crash the app.
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
        });
        // preventClose must still have been attempted...
        expect(
          _calledWith(mocks['window_manager']!.calls, 'setPreventClose'),
          isTrue,
        );
        // ...but the failure must roll the close-guard back so the window
        // still closes for real (no unreachable hidden window), and the
        // listeners must be detached.
        expect(
          mocks['window_manager']!.calls.any(
                (c) =>
                    c.method == 'setPreventClose' &&
                    (c.arguments as Map)['isPreventClose'] == false,
              ),
          isTrue,
          reason: 'tray failure must re-enable close-to-quit as fallback',
        );
        expect(
          mocks['window_manager']!.listeners.contains(
                DesktopAppService.instance,
              ),
          isFalse,
        );
        expect(mocks['tray_manager']!.hasListeners, isFalse);
      },
    );

    test('pending close is replayed when tray setup fails', () async {
      final mocks = registerChannelMocks();
      await withDesktopPlatform(TargetPlatform.windows, () async {
        // Initialization intercepts close requests before the first-frame
        // tray setup. The first click must still be honored if setup fails.
        await DesktopAppService.instance.initialize();
        await _emitWindowClose(mocks['window_manager']!);

        mocks['tray_manager']!.throwError = 'tray unavailable';
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
      });

      final windowCalls = mocks['window_manager']!.calls;
      final guardDisabledIndex = windowCalls.indexWhere(
        (call) =>
            call.method == 'setPreventClose' &&
            (call.arguments as Map)['isPreventClose'] == false,
      );
      final closeIndex = windowCalls.indexWhere(
        (call) => call.method == 'close',
      );

      expect(guardDisabledIndex, greaterThanOrEqualTo(0));
      expect(
        closeIndex,
        greaterThan(guardDisabledIndex),
        reason: 'the saved close must be replayed after native interception is '
            'disabled',
      );
      expect(
        windowCalls.where((call) => call.method == 'hide'),
        isEmpty,
        reason: 'tray failure must use native close instead of hiding without '
            'a tray',
      );
      expect(
        mocks['window_manager']!.listeners.contains(DesktopAppService.instance),
        isFalse,
      );
    });

    test(
      'close remains handled when tray rollback cannot clear interception',
      () async {
        final mocks = registerChannelMocks();
        final exitCodes = <int>[];
        var confirmationCalls = 0;
        DesktopAppService.exitApp = exitCodes.add;
        DesktopAppService.instance.onQuitConfirmation = () async {
          confirmationCalls++;
          return true;
        };

        await withDesktopPlatform(TargetPlatform.windows, () async {
          await DesktopAppService.instance.initialize();
          mocks['tray_manager']!.throwError = 'tray unavailable';
          mocks['window_manager']!
            ..throwOnMethod = 'setPreventClose'
            ..throwError = 'close interception could not be cleared';

          await DesktopAppService.instance.setupTrayAndCloseBehavior();

          expect(
            mocks['window_manager']!.listeners.contains(
                  DesktopAppService.instance,
                ),
            isTrue,
            reason: 'the listener must stay registered while native close '
                'interception may still be active',
          );

          await _emitWindowClose(mocks['window_manager']!);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        final windowCalls = mocks['window_manager']!.calls;
        expect(
          windowCalls.any(
            (call) =>
                call.method == 'setPreventClose' &&
                (call.arguments as Map)['isPreventClose'] == false,
          ),
          isTrue,
        );
        expect(
          confirmationCalls,
          1,
          reason: 'a later close must use the configured confirmation',
        );
        expect(exitCodes, [0]);
        expect(
          _calledWith(windowCalls, 'hide'),
          isFalse,
          reason: 'a missing tray cannot be used as a minimize destination',
        );
        expect(
          _calledWith(windowCalls, 'close'),
          isFalse,
          reason: 'native close must not be replayed while interception may '
              'still be active',
        );
        expect(_calledWith(windowCalls, 'destroy'), isTrue);
      },
    );

    test(
      'pending close is honored when tray rollback cannot clear interception',
      () async {
        final mocks = registerChannelMocks();
        final exitCodes = <int>[];
        var confirmationCalls = 0;
        DesktopAppService.exitApp = exitCodes.add;
        DesktopAppService.instance.onQuitConfirmation = () async {
          confirmationCalls++;
          return false;
        };

        await withDesktopPlatform(TargetPlatform.windows, () async {
          await DesktopAppService.instance.initialize();
          await _emitWindowClose(mocks['window_manager']!);

          mocks['tray_manager']!.throwError = 'tray unavailable';
          mocks['window_manager']!
            ..throwOnMethod = 'setPreventClose'
            ..throwError = 'close interception could not be cleared';
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
        });

        final windowCalls = mocks['window_manager']!.calls;
        expect(
          confirmationCalls,
          1,
          reason: 'the captured close must use the configured confirmation',
        );
        expect(
          exitCodes,
          isEmpty,
          reason: 'cancelling the captured close must keep the app alive',
        );
        expect(
          _calledWith(windowCalls, 'close'),
          isFalse,
          reason: 'native close must not be replayed while interception may '
              'still be active',
        );
        expect(_calledWith(windowCalls, 'hide'), isFalse);
        expect(
          mocks['window_manager']!.listeners.contains(
                DesktopAppService.instance,
              ),
          isTrue,
          reason: 'failed native reset must not remove the only close listener',
        );
      },
    );

    test(
      'setupTrayAndCloseBehavior is a no-op on non-desktop platforms',
      () async {
        final mocks = registerChannelMocks();
        // Default test platform is Android — nothing may be called.
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        expect(mocks['window_manager']!.calls, isEmpty);
        expect(mocks['tray_manager']!.calls, isEmpty);
      },
    );
  });

  group('DesktopAppService - window/tray behavior', () {
    test('closing the window hides it instead of quitting', () async {
      final mocks = registerChannelMocks();
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        DesktopAppService.instance.onWindowClose();
        // The close handler is fire-and-forget — let it complete.
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      expect(_calledWith(mocks['window_manager']!.calls, 'hide'), isTrue);
    });

    test(
        'close during a pending failed minimize-pref write honors the saved value',
        () async {
      SharedPreferences.setMockInitialValues({'desktop_close_minimize': true});
      final prefs = await SharedPreferences.getInstance();
      final originalStore = SharedPreferencesStorePlatform.instance;
      final store = _PendingFailedDesktopCloseMinimizePreferenceStore({
        'flutter.desktop_close_minimize': true,
      });
      SharedPreferencesStorePlatform.instance = store;
      await prefs.reload();

      final mocks = registerChannelMocks();
      final exitCodes = <int>[];
      DesktopAppService.exitApp = exitCodes.add;
      var confirmationCalls = 0;

      try {
        await withDesktopPlatform(TargetPlatform.windows, () async {
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
          DesktopAppService.instance.onQuitConfirmation = () async {
            confirmationCalls++;
            return false;
          };

          final save = background_service.setDesktopCloseMinimizeEnabled(false);
          await store.writeStarted.future;
          expect(
            prefs.getBool('desktop_close_minimize'),
            isFalse,
            reason: 'SharedPreferences exposes the pending value in its cache',
          );

          DesktopAppService.instance.onWindowClose();
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(
            confirmationCalls,
            0,
            reason: 'close must wait for the pending write outcome',
          );
          expect(
            mocks['window_manager']!.calls.where((c) => c.method == 'hide'),
            isEmpty,
          );

          store.writeResult.complete(false);
          expect(await save, isFalse);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });

        expect(
          mocks['window_manager']!.calls.where((c) => c.method == 'hide'),
          hasLength(1),
        );
        expect(
          mocks['window_manager']!.calls.where((c) => c.method == 'destroy'),
          isEmpty,
        );
        expect(confirmationCalls, 0);
        expect(exitCodes, isEmpty);
        expect(prefs.getBool('desktop_close_minimize'), isTrue);
      } finally {
        if (!store.writeResult.isCompleted) store.writeResult.complete(false);
        SharedPreferencesStorePlatform.instance = originalStore;
        DesktopAppService.instance.onQuitConfirmation = null;
      }
    });

    test('clicking the tray icon restores and focuses the window', () async {
      final mocks = registerChannelMocks();
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        DesktopAppService.instance.onTrayIconMouseDown();
        // The click handler is fire-and-forget — let it complete.
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      final calls = mocks['window_manager']!.calls;
      expect(_calledWith(calls, 'show'), isTrue);
      expect(_calledWith(calls, 'focus'), isTrue);
    });

    test('right-clicking the tray icon pops up the context menu', () async {
      final mocks = registerChannelMocks();
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        DesktopAppService.instance.onTrayIconRightMouseDown();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      expect(
        _calledWith(mocks['tray_manager']!.calls, 'popUpContextMenu'),
        isTrue,
      );
    });

    test('menu item "show" restores the window', () async {
      final mocks = registerChannelMocks();
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        final menu = DesktopAppService.instance.trayMenuForTesting!;
        final showItem = menu.getMenuItem('show')!;
        DesktopAppService.instance.onTrayMenuItemClick(showItem);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      final calls = mocks['window_manager']!.calls;
      expect(_calledWith(calls, 'show'), isTrue);
    });

    test('menu item "quit" destroys tray + window and exits', () async {
      final mocks = registerChannelMocks();
      final exitCodes = <int>[];
      DesktopAppService.exitApp = exitCodes.add;
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        final menu = DesktopAppService.instance.trayMenuForTesting!;
        final quitItem = menu.getMenuItem('quit')!;
        DesktopAppService.instance.onTrayMenuItemClick(quitItem);
        // Let the fire-and-forget quit sequence complete.
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      expect(_calledWith(mocks['tray_manager']!.calls, 'destroy'), isTrue);
      expect(_calledWith(mocks['window_manager']!.calls, 'destroy'), isTrue);
      expect(exitCodes, [0]);
    });

    test('tray menu quit respects the injected quit confirmation', () async {
      final mocks = registerChannelMocks();
      final exitCodes = <int>[];
      DesktopAppService.exitApp = exitCodes.add;
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        final menu = DesktopAppService.instance.trayMenuForTesting!;
        final quitItem = menu.getMenuItem('quit')!;

        // User cancels the confirmation → nothing is destroyed, no exit.
        DesktopAppService.instance.onQuitConfirmation = () async => false;
        DesktopAppService.instance.onTrayMenuItemClick(quitItem);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(
          mocks['window_manager']!.calls.where((c) => c.method == 'destroy'),
          isEmpty,
        );
        expect(exitCodes, isEmpty);

        // User confirms → destroys tray + window and exits.
        DesktopAppService.instance.onQuitConfirmation = () async => true;
        DesktopAppService.instance.onTrayMenuItemClick(quitItem);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(_calledWith(mocks['tray_manager']!.calls, 'destroy'), isTrue);
        expect(_calledWith(mocks['window_manager']!.calls, 'destroy'), isTrue);
        expect(exitCodes, [0]);
      });
      DesktopAppService.instance.onQuitConfirmation = null;
    });

    test('tray menu quit restores the window before confirming', () async {
      // 回归：关闭即最小化模式下窗口已隐藏到托盘，托盘「退出 Stroom」
      // 必须先恢复窗口，否则确认对话框显示在隐藏窗口上（不可见），
      // 且 _quitConfirmInProgress 会锁死后续所有退出尝试。
      final mocks = registerChannelMocks();
      final exitCodes = <int>[];
      DesktopAppService.exitApp = exitCodes.add;
      // 精确断言顺序：确认回调执行时，show（恢复窗口）必须已经发出。
      final order = <String>[];
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        // 模拟窗口已隐藏到托盘。
        DesktopAppService.instance.onWindowClose();
        await Future<void>.delayed(const Duration(milliseconds: 20));

        DesktopAppService.instance.onQuitConfirmation = () async {
          final showAlreadyCalled = mocks['window_manager']!.calls.any(
                (c) => c.method == 'show',
              );
          order.add(
            showAlreadyCalled ? 'confirm-after-show' : 'confirm-no-show',
          );
          return false; // 取消退出
        };

        final menu = DesktopAppService.instance.trayMenuForTesting!;
        final quitItem = menu.getMenuItem('quit')!;
        DesktopAppService.instance.onTrayMenuItemClick(quitItem);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(
          order,
          contains('confirm-after-show'),
          reason: 'show（恢复窗口）必须发生在确认回调之前，'
              '否则对话框显示在隐藏窗口上',
        );
        // 用户取消 → 不退出。
        expect(exitCodes, isEmpty);
      });
      DesktopAppService.instance.onQuitConfirmation = null;
    });

    test(
        'close event racing the minimize-pref read cannot hide the window '
        'once a quit flow started', () async {
      // 回归：_handleWindowClose 在 await 读取最小化偏好期间，
      // 用户可能已发起确认流程 —— 重新检查守卫，不得隐藏窗口。
      // （quitWithConfirmation 在任何 await 之前同步置位
      // _confirmInProgress，而偏好读取是异步的，因此该交错可复现。）
      SharedPreferences.setMockInitialValues({'desktop_close_minimize': true});
      final mocks = registerChannelMocks();
      final exitCodes = <int>[];
      DesktopAppService.exitApp = exitCodes.add;
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();

        // 先触发关闭事件（进入偏好读取的 await），再立即发起确认流程。
        DesktopAppService.instance.onWindowClose();
        final completer = Completer<bool>();
        DesktopAppService.instance.onQuitConfirmation = () => completer.future;
        final quitFuture = DesktopAppService.instance.quitWithConfirmation();
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // 偏好读取完成后，_handleWindowClose 必须发现确认已在进行中，
        // 不能隐藏窗口。
        expect(
          mocks['window_manager']!.calls.where((c) => c.method == 'hide'),
          isEmpty,
          reason: '确认流程已启动时关闭事件不得隐藏窗口',
        );

        completer.complete(false);
        await quitFuture;
        expect(exitCodes, isEmpty);
      });
      DesktopAppService.instance.onQuitConfirmation = null;
    });

    test(
      'close event during an in-flight confirmation does not hide the window',
      () async {
        // 回归：确认对话框打开期间，最小化模式的关闭事件不得隐藏窗口
        // （否则窗口和对话框一起消失，_confirmInProgress 一直锁死）。
        final mocks = registerChannelMocks();
        final exitCodes = <int>[];
        DesktopAppService.exitApp = exitCodes.add;
        final completer = Completer<bool>();
        await withDesktopPlatform(TargetPlatform.windows, () async {
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
          DesktopAppService.instance.onQuitConfirmation =
              () => completer.future;

          final quitFuture = DesktopAppService.instance.quitWithConfirmation();
          await Future<void>.delayed(const Duration(milliseconds: 20));

          // 确认仍在进行中 → 关闭事件必须被忽略（不隐藏窗口）。
          DesktopAppService.instance.onWindowClose();
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(
            mocks['window_manager']!.calls.where((c) => c.method == 'hide'),
            isEmpty,
            reason: '确认进行中隐藏窗口会把对话框一起藏起来',
          );

          // 用户取消 → 无销毁、无退出，守卫释放。
          completer.complete(false);
          await quitFuture;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(
            mocks['window_manager']!.calls.where((c) => c.method == 'destroy'),
            isEmpty,
          );
          expect(exitCodes, isEmpty);
        });
      },
    );

    test('close hides to tray when the minimize pref read fails', () async {
      // isDesktopCloseMinimizeEnabled 读取失败时必须默认最小化，
      // 绝不因设置异常而意外退出应用。
      final mocks = registerChannelMocks();
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        // 不 mock SharedPreferences → 读取抛异常 → 默认最小化。
        DesktopAppService.instance.onWindowClose();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      expect(_calledWith(mocks['window_manager']!.calls, 'hide'), isTrue);
      expect(_calledWith(mocks['window_manager']!.calls, 'destroy'), isFalse);
    });

    test(
      'quitWithConfirmation falls through when the callback throws',
      () async {
        final mocks = registerChannelMocks();
        final exitCodes = <int>[];
        DesktopAppService.exitApp = exitCodes.add;
        await withDesktopPlatform(TargetPlatform.windows, () async {
          await DesktopAppService.instance.setupTrayAndCloseBehavior();
          // 确认回调抛异常：放行退出，绝不阻塞用户关闭窗口。
          DesktopAppService.instance.onQuitConfirmation = () async {
            throw StateError('provider unavailable');
          };
          await DesktopAppService.instance.quitWithConfirmation();
        });
        expect(_calledWith(mocks['window_manager']!.calls, 'destroy'), isTrue);
        expect(exitCodes, [0]);
      },
    );

    test('after quit, further tray setup is a no-op', () async {
      final mocks = registerChannelMocks();
      DesktopAppService.exitApp = (_) {};
      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        DesktopAppService.instance.quitApplication();
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
      });
      final setIconCount = mocks['tray_manager']!
          .calls
          .where((c) => c.method == 'setIcon')
          .length;
      expect(setIconCount, 1);
    });

    test('drains buffered logs before destroying the window on quit', () async {
      SharedPreferences.setMockInitialValues({});
      AppLogService.reset();
      AppLogService.enableFileLogging();
      final events = <String>[];
      AppLogService.debugFlushEntriesWriter = (_) async {
        events.add('flush');
        return true;
      };
      await AppLogService.info('DesktopTest', 'Quit drain');
      final mocks = registerChannelMocks();
      DesktopAppService.exitApp = (_) => events.add('exit');

      await withDesktopPlatform(TargetPlatform.windows, () async {
        await DesktopAppService.instance.setupTrayAndCloseBehavior();
        await DesktopAppService.instance.quitApplication();
      });

      final destroyIndex = mocks['window_manager']!
          .calls
          .indexWhere((call) => call.method == 'destroy');
      expect(events, ['flush', 'exit']);
      expect(destroyIndex, greaterThanOrEqualTo(0));
    });
  });
}
