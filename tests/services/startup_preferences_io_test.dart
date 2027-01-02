// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/services/startup_preferences_io.dart' as preferences_io;
import 'package:stroom/services/startup_preferences_io_stub.dart' as web_stub;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory applicationSupportDirectory;

  setUp(() async {
    applicationSupportDirectory = await Directory.systemTemp.createTemp(
      'startup_preferences_io_',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => applicationSupportDirectory.path,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    await applicationSupportDirectory.delete(recursive: true);
  });

  for (final state in ['missing', 'empty']) {
    test('first write persists when the preferences file is $state', () async {
      final file = File(
        p.join(applicationSupportDirectory.path, 'shared_preferences.json'),
      );
      if (state == 'empty') await file.create();

      await preferences_io.writeValue('flutter.first', true);

      expect(jsonDecode(await file.readAsString()), {'flutter.first': true});
    });
  }

  test('web stub leaves the registered preferences backend intact', () {
    final previous = SharedPreferencesStorePlatform.instance;
    web_stub.installLinuxPreferencesStore();
    expect(SharedPreferencesStorePlatform.instance, same(previous));
  });

  group('Linux legacy preferences', () {
    late File file;

    setUp(() {
      file = File(
        p.join(applicationSupportDirectory.path, 'shared_preferences.json'),
      );
      final previous = SharedPreferencesStorePlatform.instance;
      addTearDown(() {
        SharedPreferences.resetStatic();
        SharedPreferencesStorePlatform.instance = previous;
      });
      SharedPreferences.resetStatic();
      preferences_io.installLinuxPreferencesStore();
    });

    test('legacy writes preserve startup migrations across restarts', () async {
      await file.writeAsString('{"flutter.startup_update_attempt":"old"}');
      final prefs = await SharedPreferences.getInstance();

      await preferences_io.writeValue(
          'flutter.data_format_versions', '{"v":1}');
      await prefs.remove('startup_update_attempt');
      await prefs.setBool('other', true);

      SharedPreferences.resetStatic();
      final restarted = await SharedPreferences.getInstance();
      expect(restarted.getString('data_format_versions'), '{"v":1}');
      expect(restarted.getBool('other'), isTrue);
      expect(restarted.containsKey('startup_update_attempt'), isFalse);
    });

    test('clear preserves keys outside the Flutter namespace', () async {
      await file.writeAsString('{"external":1,"flutter.old":true}');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {'old'});

      await prefs.clear();

      expect(jsonDecode(await file.readAsString()), {'external': 1});
    });

    test('legacy writes cannot overwrite malformed preferences', () async {
      final prefs = await SharedPreferences.getInstance();
      await file.writeAsString('{');

      await expectLater(prefs.setBool('other', true), throwsFormatException);
      expect(await file.readAsString(), '{');
    });
  });

  test(
    'concurrent mutations preserve independent preference updates',
    () async {
      final file = File(
        p.join(applicationSupportDirectory.path, 'shared_preferences.json'),
      );
      await file.writeAsString(jsonEncode({'flutter.remove': true}));

      await Future.wait([
        preferences_io.writeValue('flutter.first', 'one'),
        preferences_io.writeValue('flutter.second', 'two'),
        preferences_io.removeValue('flutter.remove'),
      ]);

      expect(jsonDecode(await file.readAsString()), {
        'flutter.first': 'one',
        'flutter.second': 'two',
      });
    },
  );

  test('a failed mutation leaves the existing preferences readable', () async {
    final file = File(
      p.join(applicationSupportDirectory.path, 'shared_preferences.json'),
    );
    const original = '{"flutter.existing":"preserved"}';
    await file.writeAsString(original);

    await expectLater(
      preferences_io.writeValue('flutter.invalid', Object()),
      throwsA(isA<JsonUnsupportedObjectError>()),
    );

    expect(await file.readAsString(), original);
    expect(await preferences_io.readValues({'flutter.existing'}), {
      'flutter.existing': 'preserved',
    });
  });
}
