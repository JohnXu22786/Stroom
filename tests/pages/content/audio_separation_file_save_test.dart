import '../../support/directory_fixtures.dart';

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/pages/audio_separation_page.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/file_manifest.dart';

void main() {
  useTestDirectories();
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });

  test('rejects empty audio without publishing a file', () async {
    await expectLater(
      saveAudioSeparationFile(Uint8List(0), format: 'wav', saveFolder: ''),
      throwsException,
    );
    expect(await FileManifest.loadRecords(), isEmpty);
  });
  test('a missing destination never falls back to the root', () async {
    await expectLater(
      saveAudioSeparationFile(Uint8List(5), format: 'wav', saveFolder: 'gone'),
      throwsStateError,
    );
    expect(await FileManifest.loadRecords(), isEmpty);
  });
  test('returns the actual named file and its version', () async {
    final bytes = Uint8List.fromList([9, 10, 11, 12]);
    String? version;
    final path = await saveAudioSeparationFile(
      bytes,
      format: 'wav',
      displayName: 'separated audio',
      saveFolder: '',
      onVersion: (v) => version = v,
    );
    final record = (await FileManifest.loadRecords()).single;
    expect(record.id, 'separated audio.wav');
    expect(path, await FileManifest.readFilePath(record.id));
    expect(await FileManifest.readFile(record.id), bytes);
    expect(
      version,
      await (await FileManifest.library.store).version(record.id),
    );
  });
}
