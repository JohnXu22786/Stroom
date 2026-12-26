import '../../support/directory_fixtures.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/file_manifest.dart';

/// Sets up mock method channels for audio_waveforms and shared_preferences.
void _setupMocks() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  // Mock the audio_waveforms method channel for recording
  // The audio_waveforms package uses these channels internally.
  // We mock them to return basic defaults so the widget doesn't crash.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('audio_waveforms'), (
        MethodCall methodCall,
      ) async {
        switch (methodCall.method) {
          case 'hasPermission':
            return true;
          case 'checkPermission':
            return true;
          case 'startRecording':
            return true;
          case 'stopRecording':
            return 'test_recording_path.m4a';
          case 'pauseRecording':
            return true;
          case 'resumeRecording':
            return true;
          case 'getPlatformVersion':
            return 'android';
          case 'dispose':
            return true;
          case 'getAudioDuration':
            return 30000; // 30 seconds in ms
          case 'getDecibel':
            return -20.0;
          default:
            return null;
        }
      });
}

void main() {
  useTestDirectories();
  setUp(() async {
    _setupMocks();
    ManifestDatabase.enableTestMode();
  });

  test('identical recordings remain individually playable', () async {
    final bytes = Uint8List.fromList([0, 1, 2]);
    final first = await FileManifest.library.save(
      '',
      'recording',
      'm4a',
      bytes,
    );
    final next = await FileManifest.library.save('', 'recording', 'm4a', bytes);
    expect(next.id, isNot(first.id));
    expect(await FileManifest.readFilePath(first.id), endsWith(first.id));
    await FileManifest.deleteRecord(first.id);
    expect(await FileManifest.readFile(next.id), bytes);
  });
  group('AudioRecord m4a format handling', () {
    test(
      'audio record with m4a format round-trips through toMap/fromMap',
      () async {
        final original = AudioRecord(
          name: 'test_m4a',
          hash: 'm4a_hash_001',
          format: 'm4a',
          createdAt: DateTime(2024, 6, 15, 10, 30),
          size: 32000,
          folder: '',
          duration: 60,
        );

        final map = original.toMap();
        final restored = AudioRecord.fromMap(map);

        expect(restored.hash, equals(original.hash));
        expect(restored.format, equals('m4a'));
        expect(restored.duration, equals(60));
        expect(restored.name, equals('test_m4a'));
        expect(restored.size, equals(32000));
        expect(restored.createdAt, equals(original.createdAt));
      },
    );

    test('audio record with m4a format survives database round-trip', () async {
      final record = AudioRecord(
        name: 'db_test',
        hash: 'db_hash_002',
        format: 'm4a',
        createdAt: DateTime.now(),
        size: 64000,
        folder: '',
        duration: 120,
      );

      await ManifestDatabase.insertAudioRecord(record.toMap());

      final loaded = (await ManifestDatabase.getAllAudioRecords()).map(
        AudioRecord.fromMap,
      );
      final found = loaded.where((r) => r.hash == 'db_hash_002').firstOrNull;

      expect(found, isNotNull);
      expect(found!.format, equals('m4a'));
      expect(found.duration, equals(120));
      expect(found.size, equals(64000));
    });
  });

  group('legacyFixtureHash', () {
    test('produces consistent MD5 hash for same data', () {
      final data = Uint8List.fromList(List<int>.generate(100, (i) => i % 256));
      final hash1 = legacyFixtureHash(data);
      final hash2 = legacyFixtureHash(data);

      expect(hash1, equals(hash2));
      expect(hash1.length, greaterThan(0));
    });

    test('produces different hash for different data', () {
      final data1 = Uint8List.fromList([1, 2, 3, 4, 5]);
      final data2 = Uint8List.fromList([5, 4, 3, 2, 1]);

      final hash1 = legacyFixtureHash(data1);
      final hash2 = legacyFixtureHash(data2);

      expect(hash1, isNot(equals(hash2)));
    });

    test('handles empty data', () {
      final data = Uint8List.fromList([]);
      final hash = legacyFixtureHash(data);
      // MD5 of empty is d41d8cd98f00b204e9800998ecf8427e
      expect(hash, isNotEmpty);
      expect(hash, equals('d41d8cd98f00b204e9800998ecf8427e'));
    });
  });
}
