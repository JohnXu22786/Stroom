// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stroom/anki/apkg/apkg_exporter.dart';

class _DocumentsPathProvider extends PathProviderPlatform {
  _DocumentsPathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;
  });

  test(
    'exports a valid snapshot including WAL commits during database activity',
    () async {
      final directory = await Directory.systemTemp.createTemp('apkg_snapshot_');
      final originalPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(directory.path);
      addTearDown(() async {
        PathProviderPlatform.instance = originalPathProvider;
        await directory.delete(recursive: true);
      });

      final dbPath = '${directory.path}/active.anki2';
      final writer = await sqflite.openDatabase(
        dbPath,
        version: 42,
        singleInstance: false,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE snapshot_events (value TEXT NOT NULL)',
          );
          await db.execute('''
            CREATE TABLE snapshot_state (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              value TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX snapshot_state_value ON snapshot_state(value)',
          );
          await db.execute('''
            CREATE TRIGGER snapshot_state_insert AFTER INSERT ON snapshot_state
            BEGIN
              INSERT INTO snapshot_events(value) VALUES (NEW.value);
            END
          ''');
          await db.execute('''
            CREATE VIEW snapshot_state_view AS
            SELECT id, value FROM snapshot_state
          ''');
          await db.execute('''
            CREATE TABLE graves (
              usn INTEGER NOT NULL,
              oid INTEGER NOT NULL,
              type INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE snapshot_without_rowid (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            ) WITHOUT /* comment between keywords */ ROWID
          ''');
          await db.execute('''
            CREATE TABLE snapshot_shadowed_rowid (
              rowid TEXT NOT NULL,
              value TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE snapshot_rowid_alias_collision (
              stroom_snapshot_rowid INTEGER NOT NULL,
              value TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE snapshot_desc_primary_key (
              id INTEGER PRIMARY KEY /* comment between keywords */ DESC,
              value TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE snapshot_generated (
              source_value INTEGER NOT NULL,
              stroom_snapshot_rowid INTEGER GENERATED ALWAYS AS (source_value * 2) STORED
            )
          ''');
          await db.execute('PRAGMA user_version = 42');
          await db.insert('snapshot_state', {'id': 1, 'value': 'one'});
          await db.rawInsert(
            'INSERT INTO graves (rowid, usn, oid, type) VALUES (?, ?, ?, ?)',
            [7, 1, 4, 0],
          );
          await db.rawInsert(
            'INSERT INTO graves (rowid, usn, oid, type) VALUES (?, ?, ?, ?)',
            [19, 2, 8, 1],
          );
          await db.insert('snapshot_without_rowid', {
            'key': 'alpha',
            'value': 'retained',
          });
          await db.insert('snapshot_shadowed_rowid', {
            'rowid': 'shadowed',
            'value': 'retained',
          });
          await db.insert('snapshot_rowid_alias_collision', {
            'stroom_snapshot_rowid': 73,
            'value': 'retained',
          });
          await db.rawInsert(
            'INSERT INTO snapshot_desc_primary_key (rowid, id, value) VALUES (?, ?, ?)',
            [23, 5, 'retained'],
          );
          await db.insert('snapshot_generated', {'source_value': 6});
        },
      );
      addTearDown(writer.close);

      await writer.execute('PRAGMA journal_mode=WAL');
      await writer.insert('snapshot_state', {'id': 10, 'value': 'deleted'});
      await writer.delete('snapshot_state', where: 'id = ?', whereArgs: [10]);
      await writer.insert('snapshot_state', {'id': 2, 'value': 'two'});
      final transactionStarted = Completer<void>();
      final releaseTransaction = Completer<void>();
      final transaction = writer.transaction((txn) async {
        await txn.insert('snapshot_state', {'id': 3, 'value': 'three'});
        transactionStarted.complete();
        await releaseTransaction.future;
        await txn.insert('snapshot_state', {'id': 4, 'value': 'four'});
      });
      await transactionStarted.future;

      final snapshotStarted = Completer<void>();
      final export = AnkiApkgExporter.export(
        dbPath: dbPath,
        vacuumInto: (db, path) {
          snapshotStarted.complete();
          return db.execute('VACUUM INTO ?', [path]);
        },
      );
      await snapshotStarted.future;
      releaseTransaction.complete();
      final packagePath = await export;
      await transaction;
      final fallbackPackagePath = await AnkiApkgExporter.export(
        dbPath: dbPath,
        vacuumInto: (_, _) async {
          throw UnsupportedError('Simulate SQLite without VACUUM INTO');
        },
        tableXInfo: (txn, tableName) {
          if (tableName.contains('snapshot_generated')) {
            return txn.rawQuery('PRAGMA table_xinfo($tableName)');
          }
          return Future.value(<Map<String, Object?>>[]);
        },
      );

      await _expectConsistentExport(packagePath, directory.path, 0);
      await _expectConsistentExport(fallbackPackagePath, directory.path, 1);

      expect(await writer.query('snapshot_state', orderBy: 'id'), [
        {'id': 1, 'value': 'one'},
        {'id': 2, 'value': 'two'},
        {'id': 3, 'value': 'three'},
        {'id': 4, 'value': 'four'},
      ]);
    },
  );
}

Future<void> _expectConsistentExport(
  String packagePath,
  String directory,
  int index,
) async {
  final archive = ZipDecoder().decodeBytes(
    await File(packagePath).readAsBytes(),
  );
  final collection = archive.findFile('collection.anki2')!;
  final extractedPath = '$directory/exported_$index.anki2';
  await File(extractedPath).writeAsBytes(collection.content as List<int>);
  final exportedDb = await sqflite.openDatabase(extractedPath);
  try {
    expect(await exportedDb.rawQuery('PRAGMA integrity_check'), [
      {'integrity_check': 'ok'},
    ]);
    expect(
      (await exportedDb.rawQuery('PRAGMA user_version')).single['user_version'],
      42,
    );
    final exportedIds = (await exportedDb.query(
      'snapshot_state',
      orderBy: 'id',
    ))
        .map((row) => row['id'])
        .toList();
    expect(
      exportedIds,
      anyOf([
        equals([1, 2]),
        equals([1, 2, 3, 4]),
      ]),
    );
    expect(
      (await exportedDb.query(
        'snapshot_state_view',
        orderBy: 'id',
      ))
          .map((row) => row['id'])
          .toList(),
      exportedIds,
    );
    expect(
      await exportedDb.rawQuery(
        'SELECT rowid, usn, oid, type FROM graves ORDER BY rowid',
      ),
      [
        {'rowid': 7, 'usn': 1, 'oid': 4, 'type': 0},
        {'rowid': 19, 'usn': 2, 'oid': 8, 'type': 1},
      ],
    );
    expect(await exportedDb.query('snapshot_without_rowid'), [
      {'key': 'alpha', 'value': 'retained'},
    ]);
    expect(
      await exportedDb.rawQuery(
        'SELECT _rowid_ AS hidden_row_id, rowid, value FROM snapshot_shadowed_rowid',
      ),
      [
        {'hidden_row_id': 1, 'rowid': 'shadowed', 'value': 'retained'},
      ],
    );
    expect(await exportedDb.query('snapshot_rowid_alias_collision'), [
      {'stroom_snapshot_rowid': 73, 'value': 'retained'},
    ]);
    expect(
      await exportedDb.rawQuery(
        'SELECT rowid, id, value FROM snapshot_desc_primary_key',
      ),
      [
        {'rowid': 23, 'id': 5, 'value': 'retained'},
      ],
    );
    expect(await exportedDb.query('snapshot_generated'), [
      {'source_value': 6, 'stroom_snapshot_rowid': 12},
    ]);
    expect(
      (await exportedDb.rawQuery('PRAGMA index_list(snapshot_state)'))
          .any((index) => index['name'] == 'snapshot_state_value'),
      isTrue,
    );
    expect(
      await exportedDb.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'trigger' AND name = 'snapshot_state_insert'",
      ),
      isNotEmpty,
    );
    expect(
      (await exportedDb.rawQuery(
        "SELECT seq FROM sqlite_sequence WHERE name = 'snapshot_state'",
      ))
          .single['seq'],
      10,
    );

    final insertedId = await exportedDb.insert('snapshot_state', {
      'value': 'after-export',
    });
    expect(insertedId, 11);
    expect(
      (await exportedDb.query(
        'snapshot_events',
        where: 'value = ?',
        whereArgs: ['after-export'],
      )),
      isNotEmpty,
    );
  } finally {
    await exportedDb.close();
  }
}
