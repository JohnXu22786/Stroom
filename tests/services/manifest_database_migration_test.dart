import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/web_file_store.dart';

class _MigrationDatabase extends Fake implements Database {
  final legacyPaths = ['audio/root', 'audio/child'];
  final perTypeFolders = <String, Set<String>>{};
  var hasLegacyFolders = true;
  var failAudioCopy = true;
  var legacyFoldersDropped = false;

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    if (sql == 'DROP TABLE IF EXISTS folders') {
      legacyFoldersDropped = true;
    }
  }

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final path = values['path']! as String;
    if (failAudioCopy &&
        table == ManifestTables.audioFolders &&
        path == 'audio/child') {
      failAudioCopy = false;
      throw StateError('injected audio folder copy failure');
    }
    final folders = perTypeFolders.putIfAbsent(table, () => <String>{});
    return folders.add(path) ? 1 : 0;
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    if (ManifestTables.allPerTypeFolderTables.contains(table)) {
      return [
        for (final path in perTypeFolders[table] ?? <String>{}) {'path': path}
      ];
    }
    expect(table, ManifestTables.folders);
    expect(hasLegacyFolders, isTrue);
    return [
      for (final path in legacyPaths) {'path': path},
    ];
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    expect(sql, "SELECT name FROM sqlite_master WHERE type='table' AND name=?");
    expect(arguments, [ManifestTables.folders]);
    return hasLegacyFolders
        ? [
            {'name': ManifestTables.folders},
          ]
        : [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'cutover reads shared and typed folders without changing the old database',
      () async {
    final db = _MigrationDatabase();
    db.perTypeFolders[ManifestTables.textFolders] = {'notes', 'audio/root'};
    Future<List<String>> read() => ManifestDatabase.readNativeCutoverFolders(
          db,
          ManifestTables.textRecords,
        );
    expect(await read(), unorderedEquals(['notes', ...db.legacyPaths]));
    expect(await read(), unorderedEquals(['notes', ...db.legacyPaths]));
    expect(db.legacyFoldersDropped, isFalse);
    expect(db.perTypeFolders, {
      ManifestTables.textFolders: {'notes', 'audio/root'}
    });
    db.hasLegacyFolders = false;
    expect(await read(), unorderedEquals(['notes', 'audio/root']));
  });

  test(
    'native v4 folder migration keeps legacy paths available after a copy failure and retries',
    () async {
      final database = _MigrationDatabase();

      await expectLater(
        ManifestDatabase.migrateLegacyFoldersV4ForTesting(database),
        throwsA(isA<StateError>()),
      );

      expect(
        database.legacyFoldersDropped,
        isFalse,
        reason: 'the only remaining copy must survive a failed migration',
      );
      expect(
        database.perTypeFolders[ManifestTables.audioFolders],
        equals({'audio/root'}),
        reason: 'the injected failure occurs after one audio path was copied',
      );

      await ManifestDatabase.migrateLegacyFoldersV4ForTesting(database);

      expect(
        database.legacyFoldersDropped,
        isTrue,
        reason: 'the legacy table may be dropped after every copy succeeds',
      );
      for (final table in ManifestTables.allPerTypeFolderTables) {
        expect(
          database.perTypeFolders[table],
          equals(database.legacyPaths.toSet()),
          reason: '$table must contain every legacy path after retry',
        );
      }
    },
  );

  test(
    'native v4 folder migration accepts a database without legacy folders',
    () async {
      final database = _MigrationDatabase()..hasLegacyFolders = false;

      await ManifestDatabase.migrateLegacyFoldersV4ForTesting(database);

      expect(database.legacyFoldersDropped, isFalse);
      expect(database.perTypeFolders, isEmpty);
    },
  );

  test(
    'JSON video migration moves legacy rows into an existing video list',
    () async {
      SharedPreferences.setMockInitialValues({'migrated_video_records': true});
      ManifestDatabase.enableTestMode();
      await WebFileStore.write(
        'manifest_database_data',
        Uint8List.fromList(utf8.encode(jsonEncode({
          'audio_records': [
            {'id': 'audio-1', 'name': 'voice', 'format': 'mp3'},
            {
              'id': 'duplicate-video',
              'name': 'migrated clip',
              'format': 'mp4',
              'createdAt': '2025-01-01T03:04:05.000Z',
              'modifiedAt': '2025-01-02T03:04:05.000Z',
            },
            {
              'id': 'legacy-video',
              'name': 'new clip',
              'format': 'mov',
              'createdAt': '2025-01-03T03:04:05.000Z',
              'modifiedAt': '2025-01-04T03:04:05.000Z',
            },
          ],
          'video_records': [
            {'id': 'existing-video', 'name': 'existing', 'format': 'mov'},
            {'id': 'duplicate-video', 'name': 'stale clip', 'format': 'avi'},
          ],
        }))),
      );

      final videos = await ManifestDatabase.getAllVideoRecords();
      final audios = await ManifestDatabase.getAllAudioRecords();

      expect(
        videos.map((record) => record['id']),
        ['existing-video', 'duplicate-video', 'legacy-video'],
      );
      expect(videos[1]['name'], 'migrated clip');
      expect(videos[1]['modifiedAt'], '2025-01-02T03:04:05.000Z');
      expect(videos[2]['modifiedAt'], '2025-01-04T03:04:05.000Z');
      expect(audios.map((record) => record['id']), ['audio-1']);
    },
  );
}
