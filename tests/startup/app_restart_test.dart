import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/startup/app_restart.dart';
import 'package:stroom/utils/web_file_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WebFileStore.enableTestMode();
    AppLogService.reset();
    AppLogService.enableFileLogging();
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    AppLogService.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets('flushes before the mobile restart pops', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final events = <String>[];
    final popped = Completer<void>();
    AppLogService.debugFlushEntriesWriter = (_) async {
      events.add('flush');
      return true;
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') {
        events.add('pop');
        popped.complete();
      }
      return null;
    });
    unawaited(AppLogService.info('RestartTest', 'before restart'));

    restartApp();
    await tester.runAsync(() => popped.future.timeout(
          const Duration(seconds: 3),
        ));
    debugDefaultTargetPlatformOverride = null;

    expect(events, ['flush', 'pop']);
  });

  testWidgets('flush failure does not prevent the mobile restart pop', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final events = <String>[];
    final popped = Completer<void>();
    AppLogService.debugFlushEntriesWriter = (_) async {
      events.add('flush');
      return false;
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') {
        events.add('pop');
        popped.complete();
      }
      return null;
    });
    unawaited(AppLogService.info('RestartTest', 'before restart'));

    restartApp();
    await tester.runAsync(() => popped.future.timeout(
          const Duration(seconds: 3),
        ));
    debugDefaultTargetPlatformOverride = null;

    expect(events, ['flush', 'pop']);
  });
}
