import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:stroom/services/startup_preferences_io.dart' as preferences_io;

class _FixturePathProvider extends PathProviderPlatform {
  _FixturePathProvider(this.directory);

  final String directory;

  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory fixtureDirectory;
  late PathProviderPlatform originalPathProvider;

  setUp(() async {
    originalPathProvider = PathProviderPlatform.instance;
    fixtureDirectory = await Directory.systemTemp.createTemp(
      'stroom-startup-preferences-',
    );
    PathProviderPlatform.instance = _FixturePathProvider(fixtureDirectory.path);
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    await fixtureDirectory.delete(recursive: true);
  });

  test('writes a first preference when the file is missing', () async {
    expect(await preferences_io.readValues({'flutter.migrated_video_records'}),
        isEmpty);

    await preferences_io.writeValue('flutter.migrated_video_records', true);

    expect(
      await preferences_io.readValues({'flutter.migrated_video_records'}),
      {'flutter.migrated_video_records': true},
    );
  });

  test('writes a first preference when the file is empty', () async {
    final preferencesFile = File(
      '${fixtureDirectory.path}${Platform.pathSeparator}shared_preferences.json',
    );
    await preferencesFile.writeAsString('');

    await preferences_io.writeValue('flutter.migrated_video_records', true);

    expect(
      jsonDecode(await preferencesFile.readAsString()),
      {'flutter.migrated_video_records': true},
    );
  });

  test('keeps malformed preference files protected from writes', () async {
    final preferencesFile = File(
      '${fixtureDirectory.path}${Platform.pathSeparator}shared_preferences.json',
    );
    const malformedContents = '{invalid';
    await preferencesFile.writeAsString(malformedContents);

    await expectLater(
      preferences_io.readValues({'flutter.migrated_video_records'}),
      throwsFormatException,
    );
    await expectLater(
      preferences_io.writeValue('flutter.migrated_video_records', true),
      throwsFormatException,
    );
    expect(await preferencesFile.readAsString(), malformedContents);
  });

  test('rejects JSON values that are not preference objects', () async {
    final preferencesFile = File(
      '${fixtureDirectory.path}${Platform.pathSeparator}shared_preferences.json',
    );
    const nonObjectContents = '[]';
    await preferencesFile.writeAsString(nonObjectContents);

    await expectLater(
      preferences_io.readValues({'flutter.migrated_video_records'}),
      throwsFormatException,
    );
    await expectLater(
      preferences_io.writeValue('flutter.migrated_video_records', true),
      throwsFormatException,
    );
    expect(await preferencesFile.readAsString(), nonObjectContents);
  });
}
