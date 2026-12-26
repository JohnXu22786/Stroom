import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/text_manifest.dart';

import '../support/directory_fixtures.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/manifest_database.dart';

void main() {
  useTestDirectories(widgets: true);
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });
  group('ManifestDatabase text records', () {
    testWidgets('empty initially', (WidgetTester t) async {
      final records = await ManifestDatabase.getAllTextRecords();
      expect(records, isEmpty);
    });

    testWidgets('insert and retrieve', (WidgetTester t) async {
      await ManifestDatabase.insertTextRecord({
        'id': 'txt_1',
        'name': 'test_text',
        'hash': 'abc123',
        'format': 'txt',
        'createdAt': DateTime.now().toIso8601String(),
        'size': 100,
        'folder': '',
        'textLength': 100,
      });
      final records = await ManifestDatabase.getAllTextRecords();
      expect(records.length, equals(1));
      expect(records[0]['id'], equals('txt_1'));
    });

    testWidgets('update existing record', (WidgetTester t) async {
      await ManifestDatabase.insertTextRecord({
        'id': 'txt_2',
        'name': 'original',
        'hash': 'def456',
        'format': 'txt',
        'createdAt': DateTime.now().toIso8601String(),
        'size': 200,
        'folder': '',
        'textLength': 200,
      });
      await ManifestDatabase.updateTextRecord('txt_2', {
        'name': 'renamed',
        'size': 400,
      });
      final records = await ManifestDatabase.getAllTextRecords();
      expect(records[0]['name'], equals('renamed'));
      expect(records[0]['size'], equals(400));
    });

    testWidgets('delete record', (WidgetTester t) async {
      await ManifestDatabase.insertTextRecord({
        'id': 'txt_3',
        'name': 'to_delete',
        'hash': 'ghi789',
        'format': 'txt',
        'createdAt': DateTime.now().toIso8601String(),
        'size': 50,
        'folder': '',
        'textLength': 50,
      });
      await ManifestDatabase.deleteTextRecord('txt_3');
      final records = await ManifestDatabase.getAllTextRecords();
      expect(records, isEmpty);
    });

    testWidgets('batch delete', (WidgetTester t) async {
      for (var i = 0; i < 3; i++) {
        await ManifestDatabase.insertTextRecord({
          'id': 'txt_batch_$i',
          'name': 'batch_$i',
          'hash': 'hash_$i',
          'format': 'txt',
          'createdAt': DateTime.now().toIso8601String(),
          'size': 100,
          'folder': '',
          'textLength': 100,
        });
      }
      await ManifestDatabase.deleteTextRecords(['txt_batch_0', 'txt_batch_2']);
      final records = await ManifestDatabase.getAllTextRecords();
      expect(records.length, equals(1));
      expect(records[0]['id'], equals('txt_batch_1'));
    });
  });

  for (final format in ['txt', 'srt', 'vtt']) {
    test('empty and UTF-8 text use visible .$format paths', () async {
      final record = await TextManifest.library.save(
        '',
        '文档',
        format,
        Uint8List(0),
      );
      expect(record.id, '文档.$format');
      expect(await TextManifest.readText(record.id), '');
      await TextManifest.updateTextRecord(record, '✓');
      expect(await TextManifest.readText(record.id), '✓');
      expect(
        await TextManifest.saveTextRecordIfUnique(record, 'other'),
        isFalse,
      );
      expect(await TextManifest.readText(record.id), '✓');
      await TextManifest.deleteRecord(record.id);
      expect(await TextManifest.readText(record.id), isNull);
    });
  }
}
