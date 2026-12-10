import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stroom/anki/apkg/apkg_importer.dart';
import 'package:stroom/anki/apkg/apkg_result.dart';
import 'package:stroom/anki/database/anki_database.dart';
import 'package:stroom/anki/sync/anki_incremental_sync.dart';
import 'package:stroom/anki/sync/anki_sync_destination_state.dart';
import 'package:stroom/anki/sync/anki_sync_protocol_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;
  });

  test('reports a missing package with its path', () async {
    final directory = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_import_test_',
    );
    final missingPath = '${directory.path}/missing.apkg';

    try {
      await expectLater(
        AnkiApkgImporter.import(missingPath),
        throwsA(
          isA<AnkiApkgException>()
              .having(
                (error) => error.code,
                'code',
                AnkiApkgErrorCode.fileNotFound,
              )
              .having((error) => error.path, 'path', missingPath),
        ),
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('classifies package read failures as local file failures', () async {
    final directory = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_read_error_test_',
    );
    final unreadablePath = '${directory.path}/package.apkg';
    await File(unreadablePath).writeAsBytes([0]);

    try {
      await expectLater(
        AnkiApkgImporter.import(
          unreadablePath,
          readPackageBytes: (_) =>
              throw const FileSystemException('Permission denied'),
        ),
        throwsA(
          isA<AnkiApkgException>().having(
            (error) => error.code,
            'code',
            AnkiApkgErrorCode.localFileFailure,
          ),
        ),
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('classifies a valid archive without a collection database', () async {
    final directory = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_collection_missing_test_',
    );
    final archive = Archive()
      ..addFile(ArchiveFile('README.txt', 5, [104, 101, 108, 108, 111]));
    final packagePath = '${directory.path}/no-collection.apkg';
    await File(packagePath).writeAsBytes(ZipEncoder().encode(archive));

    try {
      await expectLater(
        AnkiApkgImporter.import(packagePath),
        throwsA(
          isA<AnkiApkgException>().having(
            (error) => error.code,
            'code',
            AnkiApkgErrorCode.collectionMissing,
          ),
        ),
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('classifies malformed package archives', () async {
    final directory = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_archive_error_test_',
    );
    final packagePath = '${directory.path}/broken.apkg';
    await File(packagePath).writeAsBytes([0x50, 0x4b, 0x03]);

    try {
      await expectLater(
        AnkiApkgImporter.import(packagePath),
        throwsA(
          isA<AnkiApkgException>().having(
            (error) => error.code,
            'code',
            AnkiApkgErrorCode.invalidArchive,
          ),
        ),
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('rejects oversized packages before reading their bytes', () async {
    final directory = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_package_size_test_',
    );
    final packagePath = '${directory.path}/oversized.apkg';
    final handle = await File(packagePath).open(mode: FileMode.write);
    await handle.setPosition(128 * 1024 * 1024 + 1);
    await handle.writeByte(0);
    await handle.close();
    var bytesRead = false;

    try {
      await expectLater(
        AnkiApkgImporter.import(
          packagePath,
          readPackageBytes: (_) {
            bytesRead = true;
            return [];
          },
        ),
        throwsA(
          isA<AnkiApkgException>().having(
            (error) => error.code,
            'code',
            AnkiApkgErrorCode.invalidArchive,
          ),
        ),
      );
      expect(bytesRead, isFalse);
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('rejects a collection entry above the expanded size limit', () async {
    final directory = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_expanded_size_test_',
    );
    final archive = Archive()..addFile(ArchiveFile('collection.anki2', 1, [0]));
    final packagePath = '${directory.path}/oversized-entry.apkg';
    final bytes = ZipEncoder().encode(archive);
    _setZipEntryExpandedSize(bytes, 'collection.anki2', 128 * 1024 * 1024 + 1);
    await File(packagePath).writeAsBytes(bytes);

    try {
      await expectLater(
        AnkiApkgImporter.import(packagePath),
        throwsA(
          isA<AnkiApkgException>().having(
            (error) => error.code,
            'code',
            AnkiApkgErrorCode.invalidArchive,
          ),
        ),
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('rejects data descriptor sizes above the expanded limit', () async {
    final directory = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_descriptor_size_test_',
    );
    final archive = Archive()..addFile(ArchiveFile('collection.anki2', 1, [0]));
    final packagePath = '${directory.path}/oversized-descriptor.apkg';
    final bytes = List<int>.from(ZipEncoder().encode(archive));
    _setZipDataDescriptorExpandedSize(
      bytes,
      'collection.anki2',
      128 * 1024 * 1024 + 1,
    );
    await File(packagePath).writeAsBytes(bytes);

    try {
      await expectLater(
        AnkiApkgImporter.import(packagePath),
        throwsA(
          isA<AnkiApkgException>().having(
            (error) => error.code,
            'code',
            AnkiApkgErrorCode.invalidArchive,
          ),
        ),
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('rejects package streams that cross the input size limit', () async {
    expect(
      await AnkiApkgImporter.readPackageStreamWithLimit(
        Stream<List<int>>.fromIterable([
          [1, 2, 3],
          [4],
        ]),
        maxSizeBytes: 4,
      ),
      [1, 2, 3, 4],
    );
    await expectLater(
      AnkiApkgImporter.readPackageStreamWithLimit(
        Stream<List<int>>.fromIterable([
          [1, 2, 3],
          [4, 5],
        ]),
        maxSizeBytes: 4,
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('keeps the open Anki collection usable after APKG import', () async {
    final documents = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_open_collection_test_',
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
    final sourcePath = '${documents.path}/source.anki2';
    final collection = AnkiDatabase(basePath: documents.path);

    try {
      await collection.open();
      await _createCollection(sourcePath, includeNote: true, includeCard: true);
      final packagePath = await _packageCollection(documents, sourcePath);

      await AnkiApkgImporter.import(packagePath);

      final rows = await collection.db.rawQuery(
        'SELECT id FROM col WHERE id = 1',
      );
      expect(rows, hasLength(1));
      expect(await collection.db.query('notes'), hasLength(1));
    } finally {
      await collection.close();
      PathProviderPlatform.instance = previous;
      await documents.delete(recursive: true);
    }
  });

  test(
    'stores APKG collection modification time in sync epoch seconds',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_mod_seconds_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final collection = AnkiDatabase(basePath: documents.path);
      final httpClient = _SingleResponseHttpClient();
      final syncClient = AnkiSyncProtocolClient.ankiWeb(
        client: httpClient,
        hostKey: 'test-host-key',
      );

      try {
        await collection.open();
        await _createCollection(sourcePath);
        final packagePath = await _packageCollection(documents, sourcePath);

        final importStartedAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        await AnkiApkgImporter.import(packagePath);
        final importFinishedAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;

        final col = (await collection.db.query('col')).single;
        final modified = col['mod'] as int;
        expect(modified, inInclusiveRange(importStartedAt, importFinishedAt));
        final nowSeconds = importFinishedAt;

        for (final field in ['models', 'decks']) {
          final values =
              jsonDecode(col[field] as String) as Map<String, dynamic>;
          for (final value in values.values) {
            if (value is Map) value['usn'] = 0;
          }
          await collection.db.update('col', {field: jsonEncode(values)});
        }
        await collection.db.update('deck_config', {'usn': 0});

        await AnkiSyncDestinationState.mark(
          collection.db,
          syncClient.destinationIdentity,
        );
        httpClient.response = http.Response(
          jsonEncode({
            'mod': modified,
            'scm': col['scm'],
            'usn': col['usn'],
            'ts': nowSeconds,
            'msg': '',
            'cont': true,
            'hostNum': 1,
            'empty': false,
            'media_usn': 0,
          }),
          HttpStatus.ok,
        );

        final result = await AnkiIncrementalSync.sync(collection, syncClient);

        expect(result.collectionChanged, isFalse);
        expect(httpClient.requests, hasLength(1));
      } finally {
        syncClient.close();
        await collection.close();
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test('links imported cards to newly imported notes', () async {
    final documents = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_import_note_card_link_test_',
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
    final sourcePath = '${documents.path}/source.anki2';
    final targetPath = '${documents.path}/collection.anki2';

    try {
      await _createCollection(sourcePath, includeNote: true, includeCard: true);
      await _createCollection(targetPath);
      final packagePath = await _packageCollection(documents, sourcePath);

      await AnkiApkgImporter.import(packagePath);

      final target = await sqflite.openDatabase(targetPath, readOnly: true);
      try {
        final notes = await target.query('notes');
        final cards = await target.query('cards');
        expect(notes, hasLength(1));
        expect(cards, hasLength(1));
        expect(cards.single['nid'], notes.single['id']);
        expect(notes.single['id'], isNot(42));
      } finally {
        await target.close();
      }
    } finally {
      PathProviderPlatform.instance = previous;
      await documents.delete(recursive: true);
    }
  });

  test(
    'restores imported filtered cards to their mapped home scheduling',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_filtered_card_state_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final collection = AnkiDatabase(basePath: documents.path);
      final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final sourceCreated = (nowSeconds ~/ 86400 - 20) * 86400;
      final targetCreated = sourceCreated + 2 * 86400;

      try {
        await collection.open();
        await collection.col.load();
        await collection.db.update(
          'col',
          {'crt': targetCreated},
          where: 'id = ?',
          whereArgs: [1],
        );
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          collectionCreated: sourceCreated,
          decks: {
            '1': {'id': 1, 'name': 'Default', 'dyn': 0, 'conf': 1},
            '2': {'id': 2, 'name': 'Imported filtered', 'dyn': 1, 'conf': 1},
          },
        );
        final source = await sqflite.openDatabase(sourcePath);
        try {
          await source.update(
            'cards',
            {
              'did': 2,
              'queue': 2,
              'due': -10,
              'odue': 42,
              'odid': 1,
              'type': 2,
            },
            where: 'id = ?',
            whereArgs: [43],
          );
          await source.insert('cards', {
            'id': 44,
            'nid': 42,
            'did': 2,
            'ord': 1,
            'mod': 0,
            'usn': 0,
            'type': 1,
            'queue': 1,
            'due': sourceCreated + 60,
            'ivl': 12,
            'factor': 2500,
            'reps': 1,
            'lapses': 0,
            'left': 0,
            'odue': 45,
            'odid': 1,
            'flags': 0,
            'data': '',
          });
          await source.insert('cards', {
            'id': 45,
            'nid': 42,
            'did': 2,
            'ord': 2,
            'mod': 0,
            'usn': 0,
            'type': 2,
            'queue': 2,
            'due': -12,
            'ivl': 1,
            'factor': 2500,
            'reps': 1,
            'lapses': 0,
            'left': 0,
            'odue': 0,
            'odid': 1,
            'flags': 0,
            'data': '',
          });
          await source.insert('cards', {
            'id': 46,
            'nid': 42,
            'did': 1,
            'ord': 3,
            'mod': 0,
            'usn': 0,
            'type': 2,
            'queue': 2,
            'due': 50,
            'ivl': 12,
            'factor': 2500,
            'reps': 1,
            'lapses': 0,
            'left': 0,
            'odue': 0,
            'odid': 0,
            'flags': 0,
            'data': '',
          });
        } finally {
          await source.close();
        }
        final packagePath = await _packageCollection(documents, sourcePath);

        await AnkiApkgImporter.import(packagePath);

        await collection.col.reload();
        final importedCards = await collection.db.query(
          'cards',
          orderBy: 'ord',
        );
        final reviewCard = importedCards.singleWhere(
          (card) => card['ord'] == 0,
        );
        final learningCard = importedCards.singleWhere(
          (card) => card['ord'] == 1,
        );
        final zeroDueCard = importedCards.singleWhere(
          (card) => card['ord'] == 2,
        );
        final regularCard = importedCards.singleWhere(
          (card) => card['ord'] == 3,
        );
        final decks = collection.col.deckList;
        final homeDeck = decks.singleWhere((deck) => deck.name == 'Default');
        final filteredDeck = decks.singleWhere(
          (deck) => deck.name == 'Imported filtered',
        );
        final dueDayOffset = (nowSeconds - targetCreated) ~/ 86400 -
            (nowSeconds - sourceCreated) ~/ 86400;
        final expectedOriginalDue = 42 + dueDayOffset;

        expect(dueDayOffset, -2);
        expect(reviewCard['did'], filteredDeck.id);
        expect(reviewCard['odid'], homeDeck.id);
        expect(reviewCard['odue'], expectedOriginalDue);
        expect(learningCard['did'], filteredDeck.id);
        expect(learningCard['odid'], homeDeck.id);
        expect(learningCard['odue'], expectedOriginalDue + 3);
        expect(zeroDueCard['odid'], homeDeck.id);
        expect(zeroDueCard['odue'], dueDayOffset);
        expect(regularCard['did'], homeDeck.id);
        expect(regularCard['odid'], 0);
        expect(regularCard['odue'], 0);
        expect(regularCard['due'], 50 + dueDayOffset);

        await collection.col.removeDeck(filteredDeck.id);

        final restoredCards = await collection.db.query(
          'cards',
          orderBy: 'ord',
        );
        final restoredReviewCard = restoredCards.singleWhere(
          (card) => card['ord'] == 0,
        );
        final restoredLearningCard = restoredCards.singleWhere(
          (card) => card['ord'] == 1,
        );
        final restoredZeroDueCard = restoredCards.singleWhere(
          (card) => card['ord'] == 2,
        );
        final restoredRegularCard = restoredCards.singleWhere(
          (card) => card['ord'] == 3,
        );
        expect(restoredReviewCard['did'], homeDeck.id);
        expect(restoredReviewCard['due'], expectedOriginalDue);
        expect(restoredReviewCard['odid'], 0);
        expect(restoredReviewCard['odue'], 0);
        expect(restoredLearningCard['did'], homeDeck.id);
        expect(restoredLearningCard['due'], expectedOriginalDue + 3);
        expect(restoredLearningCard['queue'], 3);
        expect(restoredLearningCard['odid'], 0);
        expect(restoredLearningCard['odue'], 0);
        expect(restoredZeroDueCard['did'], homeDeck.id);
        expect(restoredZeroDueCard['due'], dueDayOffset);
        expect(restoredZeroDueCard['odid'], 0);
        expect(restoredZeroDueCard['odue'], 0);
        expect(restoredRegularCard['did'], homeDeck.id);
        expect(restoredRegularCard['due'], 50 + dueDayOffset);
        expect(restoredRegularCard['odid'], 0);
        expect(restoredRegularCard['odue'], 0);
      } finally {
        await collection.close();
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test('imports review history for newly imported cards', () async {
    final documents = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_import_revlog_new_card_test_',
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
    final sourcePath = '${documents.path}/source.anki2';
    final targetPath = '${documents.path}/collection.anki2';

    try {
      await _createCollection(
        sourcePath,
        includeNote: true,
        includeCard: true,
        revlogs: [_revlogEntry(id: 123456, cardId: 43)],
      );
      await _createCollection(targetPath);
      final packagePath = await _packageCollection(documents, sourcePath);

      await AnkiApkgImporter.import(packagePath);
      await AnkiApkgImporter.import(packagePath);

      final target = await sqflite.openDatabase(targetPath, readOnly: true);
      try {
        final card = (await target.query('cards')).single;
        final revlog = (await target.query('revlog')).single;
        expect(revlog['id'], 123456000);
        expect(revlog['cid'], card['id']);
        expect(revlog['cid'], isNot(43));
        expect(revlog['ease'], 3);
        expect(revlog['ivl'], 7);
        expect(revlog['usn'], -1);
      } finally {
        await target.close();
      }
    } finally {
      PathProviderPlatform.instance = previous;
      await documents.delete(recursive: true);
    }
  });

  test('normalizes imported review IDs around local reviews', () async {
    final documents = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_import_revlog_time_unit_test_',
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
    final sourcePath = '${documents.path}/source.anki2';
    final targetPath = '${documents.path}/collection.anki2';
    const firstSourceReviewId = 1700000000000;
    const collidingSourceReviewId = firstSourceReviewId + 1;
    const lastSourceReviewId = firstSourceReviewId + 2;
    const localReviewId = collidingSourceReviewId * 1000;

    try {
      await _createCollection(
        sourcePath,
        includeNote: true,
        includeCard: true,
        revlogs: [
          _revlogEntry(id: firstSourceReviewId, cardId: 43),
          _revlogEntry(id: collidingSourceReviewId, cardId: 43),
          _revlogEntry(id: lastSourceReviewId, cardId: 43),
        ],
      );
      await _createCollection(
        targetPath,
        revlogs: [_revlogEntry(id: localReviewId, cardId: 999)],
      );
      final packagePath = await _packageCollection(documents, sourcePath);

      await AnkiApkgImporter.import(packagePath);
      await AnkiApkgImporter.import(packagePath);

      final target = await sqflite.openDatabase(targetPath, readOnly: true);
      try {
        final revlogs = await target.query('revlog', orderBy: 'id');
        expect(revlogs, hasLength(4));
        expect(revlogs.map((row) => row['id']).toList(), [
          firstSourceReviewId * 1000,
          localReviewId,
          localReviewId + 1,
          lastSourceReviewId * 1000,
        ]);
        expect(revlogs.map((row) => row['id']).toSet(), hasLength(4));
        expect(revlogs.map((row) => row['cid']).toSet(), hasLength(2));
      } finally {
        await target.close();
      }
    } finally {
      PathProviderPlatform.instance = previous;
      await documents.delete(recursive: true);
    }
  });

  test(
    'normalizes IDs from reviews already imported by older versions',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_existing_revlog_time_unit_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';
      const sourceReviewId = 1700000000001;
      const normalizedReviewId = sourceReviewId * 1000;
      const localReviewId = normalizedReviewId + 500;

      try {
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          revlogs: [_revlogEntry(id: sourceReviewId, cardId: 43)],
        );
        await _createCollection(
          targetPath,
          revlogs: [_revlogEntry(id: localReviewId, cardId: 999)],
        );
        final packagePath = await _packageCollection(documents, sourcePath);
        await AnkiApkgImporter.import(packagePath);

        final target = await sqflite.openDatabase(targetPath);
        try {
          final mapping = (await target.query('apkg_revlog_imports')).single;
          await target.update(
            'revlog',
            {'id': sourceReviewId},
            where: 'id = ?',
            whereArgs: [normalizedReviewId],
          );
          await target.update(
            'apkg_revlog_imports',
            {'target_revlog_id': sourceReviewId},
            where:
                'source_collection_key = ? AND source_card_id = ? AND source_revlog_id = ?',
            whereArgs: [
              mapping['source_collection_key'],
              mapping['source_card_id'],
              mapping['source_revlog_id'],
            ],
          );
        } finally {
          await target.close();
        }

        await AnkiApkgImporter.import(packagePath);

        final verifiedTarget = await sqflite.openDatabase(
          targetPath,
          readOnly: true,
        );
        try {
          final revlogs = await verifiedTarget.query('revlog', orderBy: 'id');
          expect(revlogs.map((row) => row['id']).toList(), [
            normalizedReviewId,
            localReviewId,
          ]);
          final mapping =
              (await verifiedTarget.query('apkg_revlog_imports')).single;
          expect(mapping['target_revlog_id'], normalizedReviewId);
        } finally {
          await verifiedTarget.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'does not reimport review events from updated source snapshots',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_updated_snapshot_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final firstSourcePath = '${documents.path}/first.anki2';
      final updatedSourcePath = '${documents.path}/updated.anki2';
      final targetPath = '${documents.path}/collection.anki2';

      try {
        await _createCollection(
          firstSourcePath,
          includeNote: true,
          includeCard: true,
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _addSourceReview(
          firstSourcePath,
          noteId: 44,
          cardId: 44,
          noteGuid: 'initial-reviewed-note',
          reviewId: 123457,
        );
        final firstSource = await sqflite.openDatabase(firstSourcePath);
        try {
          await firstSource.insert('notes', {
            'id': 10,
            'guid': 'unrelated-anchor-note',
            'mid': 1,
            'mod': 0,
            'usn': 0,
            'tags': '',
            'flds': 'unrelated\u001fnote',
            'sfld': 'unrelated',
            'csum': 0,
            'flags': 0,
            'data': '',
          });
        } finally {
          await firstSource.close();
        }
        await File(firstSourcePath).copy(updatedSourcePath);
        final updatedSource = await sqflite.openDatabase(updatedSourcePath);
        try {
          await updatedSource.delete('notes', where: 'id = ?', whereArgs: [10]);
          await updatedSource.update(
              'col',
              {
                'mod': 2,
                'decks': jsonEncode({
                  '2': {'id': 2, 'name': 'Updated deck'},
                }),
                'models': jsonEncode({'1': _modelJson(1, 'Edited model')}),
              },
              where: 'id = 1');
        } finally {
          await updatedSource.close();
        }
        await _addSourceReview(
          updatedSourcePath,
          noteId: 45,
          cardId: 45,
          noteGuid: 'new-reviewed-note',
          reviewId: 123458,
        );
        expect(
          await File(firstSourcePath).readAsBytes(),
          isNot(await File(updatedSourcePath).readAsBytes()),
        );
        await _createCollection(targetPath);
        final firstPackage = await _packageCollection(
          documents,
          firstSourcePath,
        );
        final retainedFirstPackage = '${documents.path}/first.apkg';
        await File(firstPackage).copy(retainedFirstPackage);
        final updatedPackage = await _packageCollection(
          documents,
          updatedSourcePath,
        );

        await AnkiApkgImporter.import(retainedFirstPackage);
        await AnkiApkgImporter.import(updatedPackage);
        await AnkiApkgImporter.import(updatedPackage);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final revlogs = await target.query('revlog');
          expect(revlogs, hasLength(3));
          expect(revlogs.map((row) => row['id']).toSet(), {
            123456000,
            123457000,
            123458000,
          });
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'maps review history to duplicate cards and avoids reimport duplicates',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_revlog_duplicate_card_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';

      try {
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _createCollection(
          targetPath,
          includeNote: true,
          includeCard: true,
          noteId: 900,
          cardId: 901,
        );
        final packagePath = await _packageCollection(documents, sourcePath);

        await AnkiApkgImporter.import(packagePath);
        await AnkiApkgImporter.import(packagePath);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final cards = await target.query('cards');
          final revlogs = await target.query('revlog');
          expect(cards, hasLength(1));
          expect(cards.single['id'], 901);
          expect(revlogs, hasLength(1));
          expect(revlogs.single['id'], 123456000);
          expect(revlogs.single['cid'], 901);
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'allocates a new ID when review history ID collides with target history',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_revlog_id_collision_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';
      const collidingId = 123456;
      const normalizedCollidingId = collidingId * 1000;
      const remappedCandidateId = normalizedCollidingId + 1;

      try {
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          revlogs: [_revlogEntry(id: collidingId, cardId: 43)],
        );
        await _createCollection(
          targetPath,
          includeNote: true,
          includeCard: true,
          noteId: 900,
          cardId: 901,
          revlogs: [
            _revlogEntry(id: normalizedCollidingId, cardId: 999)..['ease'] = 1,
            _revlogEntry(id: remappedCandidateId, cardId: 901),
          ],
        );
        final packagePath = await _packageCollection(documents, sourcePath);

        await AnkiApkgImporter.import(packagePath);
        await AnkiApkgImporter.import(packagePath);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final revlogs = await target.query('revlog', orderBy: 'id');
          expect(revlogs, hasLength(3));
          final imported = revlogs.singleWhere(
            (row) => row['cid'] == 901 && row['id'] != remappedCandidateId,
          );
          expect(imported['id'], normalizedCollidingId + 2);
          expect(imported['ease'], 3);
          expect(imported['usn'], -1);
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test('preserves a different row that reuses a mapped review ID', () async {
    final documents = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_import_reused_revlog_id_test_',
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
    final sourcePath = '${documents.path}/source.anki2';
    final targetPath = '${documents.path}/collection.anki2';
    const sourceReviewId = 123456;

    try {
      await _createCollection(
        sourcePath,
        includeNote: true,
        includeCard: true,
        revlogs: [_revlogEntry(id: sourceReviewId, cardId: 43)],
      );
      await _createCollection(
        targetPath,
        includeNote: true,
        includeCard: true,
        noteId: 900,
        cardId: 901,
        revlogs: [_revlogEntry(id: sourceReviewId, cardId: 999)],
      );
      final packagePath = await _packageCollection(documents, sourcePath);

      await AnkiApkgImporter.import(packagePath);
      final target = await sqflite.openDatabase(targetPath);
      int mappedReviewId;
      try {
        final importedRows = await target.query(
          'revlog',
          where: 'cid = ?',
          whereArgs: [901],
        );
        mappedReviewId = importedRows.single['id'] as int;
        await target.delete(
          'revlog',
          where: 'id = ?',
          whereArgs: [mappedReviewId],
        );
        final reusedReview = _revlogEntry(id: mappedReviewId, cardId: 999)
          ..['ease'] = 2;
        await target.insert('revlog', reusedReview);
      } finally {
        await target.close();
      }

      await AnkiApkgImporter.import(packagePath);
      await AnkiApkgImporter.import(packagePath);

      final verifiedTarget = await sqflite.openDatabase(
        targetPath,
        readOnly: true,
      );
      try {
        final revlogs = await verifiedTarget.query('revlog');
        expect(revlogs, hasLength(3));
        expect(
          revlogs.singleWhere((row) => row['id'] == mappedReviewId)['ease'],
          2,
        );
        final imported = revlogs.singleWhere((row) => row['cid'] == 901);
        expect(imported['ease'], 3);
        expect(imported['id'], isNot(mappedReviewId));
      } finally {
        await verifiedTarget.close();
      }
    } finally {
      PathProviderPlatform.instance = previous;
      await documents.delete(recursive: true);
    }
  });

  test(
    'retains distinct equal-valued reviews despite target history',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_similar_revlogs_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';

      try {
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          revlogs: [
            _revlogEntry(id: 123456, cardId: 43),
            _revlogEntry(id: 123457, cardId: 43),
          ],
        );
        await _createCollection(
          targetPath,
          includeNote: true,
          includeCard: true,
          noteId: 900,
          cardId: 901,
          revlogs: [_revlogEntry(id: 123455, cardId: 901)],
        );
        final packagePath = await _packageCollection(documents, sourcePath);

        await AnkiApkgImporter.import(packagePath);
        await AnkiApkgImporter.import(packagePath);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final revlogs = await target.query('revlog');
          expect(revlogs, hasLength(3));
          expect(revlogs.map((row) => row['id']).toSet(), {
            123455,
            123456000,
            123457000,
          });
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'tracks review provenance separately for different source collections',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_separate_sources_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final firstSourcePath = '${documents.path}/first.anki2';
      final secondSourcePath = '${documents.path}/second.anki2';
      final targetPath = '${documents.path}/collection.anki2';

      try {
        await _createCollection(
          firstSourcePath,
          includeNote: true,
          includeCard: true,
          collectionCreated: 100,
          noteGuid: 'first-source-note',
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _createCollection(
          secondSourcePath,
          includeNote: true,
          includeCard: true,
          collectionCreated: 100,
          noteGuid: 'second-source-note',
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _createCollection(targetPath);
        final firstPackage = await _packageCollection(
          documents,
          firstSourcePath,
        );
        final retainedFirstPackage = '${documents.path}/first.apkg';
        await File(firstPackage).copy(retainedFirstPackage);
        final secondPackage = await _packageCollection(
          documents,
          secondSourcePath,
        );

        await AnkiApkgImporter.import(retainedFirstPackage);
        await AnkiApkgImporter.import(secondPackage);
        await AnkiApkgImporter.import(retainedFirstPackage);
        await AnkiApkgImporter.import(secondPackage);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final revlogs = await target.query('revlog');
          expect(revlogs, hasLength(2));
          expect(revlogs.map((row) => row['cid']).toSet(), hasLength(2));
          expect(revlogs.map((row) => row['id']).toSet(), hasLength(2));
          expect(revlogs.map((row) => row['usn']).toSet(), {-1});
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'keeps review provenance separate when sources share note GUIDs',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_shared_note_guid_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final firstSourcePath = '${documents.path}/first.anki2';
      final secondSourcePath = '${documents.path}/second.anki2';
      final ambiguousSourcePath = '${documents.path}/ambiguous.anki2';
      final targetPath = '${documents.path}/collection.anki2';

      try {
        await _createCollection(
          firstSourcePath,
          includeNote: true,
          includeCard: true,
          collectionCreated: 100,
          noteGuid: 'shared-note-guid',
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _addSourceReview(
          firstSourcePath,
          noteId: 44,
          cardId: 44,
          noteGuid: 'first-source-note',
          reviewId: 123457,
        );
        await _createCollection(
          secondSourcePath,
          includeNote: true,
          includeCard: true,
          collectionCreated: 100,
          noteGuid: 'shared-note-guid',
          models: {'1': _modelJson(1, 'Different model')},
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _addSourceReview(
          secondSourcePath,
          noteId: 44,
          cardId: 44,
          noteGuid: 'second-source-note',
          reviewId: 123458,
        );
        await _createCollection(
          ambiguousSourcePath,
          includeNote: true,
          includeCard: true,
          collectionCreated: 100,
          noteGuid: 'shared-note-guid',
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _addSourceReview(
          ambiguousSourcePath,
          noteId: 44,
          cardId: 44,
          noteGuid: 'first-source-note',
          reviewId: 123459,
        );
        await _addSourceReview(
          ambiguousSourcePath,
          noteId: 45,
          cardId: 45,
          noteGuid: 'second-source-note',
          reviewId: 123460,
        );
        await _createCollection(targetPath);
        final firstPackage = await _packageCollection(
          documents,
          firstSourcePath,
        );
        final retainedFirstPackage = '${documents.path}/first.apkg';
        await File(firstPackage).copy(retainedFirstPackage);
        final secondPackage = await _packageCollection(
          documents,
          secondSourcePath,
        );
        final retainedSecondPackage = '${documents.path}/second.apkg';
        await File(secondPackage).copy(retainedSecondPackage);
        final ambiguousPackage = await _packageCollection(
          documents,
          ambiguousSourcePath,
        );

        await AnkiApkgImporter.import(retainedFirstPackage);
        await AnkiApkgImporter.import(retainedSecondPackage);

        // Model two previously distinct sources whose surviving note aliases
        // now tie exactly against this snapshot. Repeated imports must reuse
        // the identity assigned to the ambiguous snapshot itself.
        final targetForAliases = await sqflite.openDatabase(targetPath);
        try {
          final sources = await targetForAliases.query(
            'apkg_revlog_source_collections',
            where: 'collection_created = ?',
            whereArgs: [100],
          );
          expect(sources, hasLength(2));
          for (final source in sources) {
            for (final noteGuid in [
              'shared-note-guid',
              'first-source-note',
              'second-source-note',
            ]) {
              await targetForAliases.insert(
                  'apkg_revlog_source_note_aliases',
                  {
                    'source_collection_key': source['source_collection_key'],
                    'note_guid': noteGuid,
                  },
                  conflictAlgorithm: sqflite.ConflictAlgorithm.ignore);
            }
          }
        } finally {
          await targetForAliases.close();
        }

        await AnkiApkgImporter.import(ambiguousPackage);
        await AnkiApkgImporter.import(ambiguousPackage);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final revlogs = await target.query('revlog');
          expect(revlogs, hasLength(7));
          expect(revlogs.map((row) => row['id']).toSet(), hasLength(7));
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'adopts legacy review mappings when source identity is upgraded',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_legacy_provenance_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final secondSourcePath = '${documents.path}/second_source.anki2';
      final targetPath = '${documents.path}/collection.anki2';
      const firstLegacyCollectionKey = 'legacy-first-collection-hash';
      const secondLegacyCollectionKey = 'legacy-second-collection-hash';

      try {
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          noteGuid: 'first-legacy-note',
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _createCollection(
          secondSourcePath,
          includeNote: true,
          includeCard: true,
          noteGuid: 'second-legacy-note',
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _createCollection(
          targetPath,
          includeNote: true,
          includeCard: true,
          noteGuid: 'first-legacy-note',
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _addSourceReview(
          targetPath,
          noteId: 902,
          cardId: 902,
          noteGuid: 'second-legacy-note',
          reviewId: 123457,
        );
        final target = await sqflite.openDatabase(targetPath);
        try {
          await target.execute('''
          CREATE TABLE apkg_revlog_imports (
            source_collection_key TEXT NOT NULL,
            source_card_id INTEGER NOT NULL,
            source_revlog_id INTEGER NOT NULL,
            target_card_id INTEGER NOT NULL,
            target_revlog_id INTEGER NOT NULL,
            PRIMARY KEY (source_collection_key, source_card_id, source_revlog_id)
          )
        ''');
          await target.insert('apkg_revlog_imports', {
            'source_collection_key': firstLegacyCollectionKey,
            'source_card_id': 43,
            'source_revlog_id': 123456,
            'target_card_id': 43,
            'target_revlog_id': 123456,
          });
          await target.insert('apkg_revlog_imports', {
            'source_collection_key': secondLegacyCollectionKey,
            'source_card_id': 43,
            'source_revlog_id': 123456,
            'target_card_id': 902,
            'target_revlog_id': 123457,
          });
        } finally {
          await target.close();
        }
        final packagePath = await _packageCollection(documents, sourcePath);
        final retainedPackage = '${documents.path}/first.apkg';
        await File(packagePath).copy(retainedPackage);
        final secondPackage = await _packageCollection(
          documents,
          secondSourcePath,
        );

        await AnkiApkgImporter.import(retainedPackage);
        await AnkiApkgImporter.import(secondPackage);
        await AnkiApkgImporter.import(secondPackage);

        final verifiedTarget = await sqflite.openDatabase(
          targetPath,
          readOnly: true,
        );
        try {
          expect(await verifiedTarget.query('revlog'), hasLength(2));
          final mappings = await verifiedTarget.query('apkg_revlog_imports');
          expect(mappings, hasLength(2));
          expect(
            mappings.map((mapping) => mapping['source_collection_key']).toSet(),
            hasLength(2),
          );
          expect(
            mappings.map((mapping) => mapping['source_collection_key']),
            isNot(contains(firstLegacyCollectionKey)),
          );
          expect(
            mappings.map((mapping) => mapping['source_collection_key']),
            isNot(contains(secondLegacyCollectionKey)),
          );
        } finally {
          await verifiedTarget.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test('imports large review histories with distinct source events', () async {
    const existingReviewCount = 512;
    const importedReviewCount = 512;
    final documents = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_import_large_revlogs_test_',
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
    final sourcePath = '${documents.path}/source.anki2';
    final targetPath = '${documents.path}/collection.anki2';

    try {
      await _createCollection(
        sourcePath,
        includeNote: true,
        includeCard: true,
        revlogs: [
          ...List.generate(
            existingReviewCount,
            (index) => _revlogEntry(
              id: 100000 + index,
              cardId: 43,
              time: 12000 + index,
            ),
          ),
          ...List.generate(
            importedReviewCount,
            (index) => _revlogEntry(
              id: 101000 + index,
              cardId: 43,
              time: 50000 + index,
            ),
          ),
        ],
      );
      await _createCollection(
        targetPath,
        includeNote: true,
        includeCard: true,
        noteId: 900,
        cardId: 901,
        revlogs: List.generate(
          existingReviewCount,
          (index) => _revlogEntry(
            id: 200000 + index,
            cardId: 901,
            time: 12000 + index,
          ),
        ),
      );
      final packagePath = await _packageCollection(documents, sourcePath);

      await AnkiApkgImporter.import(packagePath);

      final target = await sqflite.openDatabase(targetPath, readOnly: true);
      try {
        final revlogs = await target.query('revlog');
        expect(
          revlogs,
          hasLength(
            existingReviewCount + existingReviewCount + importedReviewCount,
          ),
        );
        expect(
          revlogs.where((row) => row['usn'] == -1),
          hasLength(existingReviewCount + importedReviewCount),
        );
      } finally {
        await target.close();
      }
    } finally {
      PathProviderPlatform.instance = previous;
      await documents.delete(recursive: true);
    }
  });

  test(
    'maps review history independently for cards with distinct IDs',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_revlog_card_mapping_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';

      try {
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          cardId: 43,
          revlogs: [_revlogEntry(id: 123456, cardId: 43)],
        );
        await _createCollection(
          targetPath,
          includeNote: true,
          includeCard: true,
          noteId: 900,
          cardId: 901,
        );
        final packagePath = await _packageCollection(documents, sourcePath);

        await AnkiApkgImporter.import(packagePath);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final card = (await target.query('cards')).single;
          final revlog = (await target.query('revlog')).single;
          expect(card['nid'], 900);
          expect(card['id'], 901);
          expect(revlog['cid'], card['id']);
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'imports missing note type definitions and keeps notes mapped to them',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_note_type_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';

      try {
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          noteModelId: 200,
          models: {
            '100': _modelJson(
              100,
              'Existing target type',
              did: 2,
              templateDid: 2,
            ),
            '200': _modelJson(
              200,
              'Imported custom type',
              did: 2,
              templateDid: 2,
            ),
          },
          decks: {
            '2': {'id': 2, 'name': 'Imported deck'},
          },
        );
        await _createCollection(
          targetPath,
          models: {
            '100': Map.fromEntries(
              _modelJson(
                100,
                'Existing target type',
                did: 100,
                templateDid: 100,
              ).entries.toList().reversed,
            ),
          },
          decks: {
            '100': {'id': 100, 'name': 'Imported deck'},
          },
        );
        final packagePath = await _packageCollection(documents, sourcePath);

        await AnkiApkgImporter.import(packagePath);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final collection = (await target.query('col')).single;
          final models = Map<String, dynamic>.from(
            jsonDecode(collection['models'] as String) as Map,
          );
          final notes = await target.query('notes');
          final cards = await target.query('cards');
          expect(models, contains('200'));
          expect(models, hasLength(2));
          expect(models['200']['name'], 'Imported custom type');
          expect(models['200']['did'], 100);
          expect(models['200']['tmpls'].single['did'], 100);
          expect(notes.single['mid'], 200);
          expect(
            models.containsKey((notes.single['mid'] as int).toString()),
            isTrue,
          );
          expect(cards.single['nid'], notes.single['id']);
          expect(cards.single['ord'], 0);
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'imports the configuration preset referenced by an imported deck',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_deck_config_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';
      const sourceConfigId = 7;

      try {
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          noteModelId: 200,
          models: {'200': _modelJson(200, 'Imported type')},
          decks: {
            '2': {'id': 2, 'name': 'Configured deck', 'conf': sourceConfigId},
            '3': {'id': 3, 'name': 'Conflicting configured deck', 'conf': 1},
          },
          dconf: {
            '1': {
              'id': 1,
              'name': 'Source default preset',
              'new': {'perDay': 91},
            },
            '$sourceConfigId': {
              'id': sourceConfigId,
              'name': 'Imported preset',
              'new': {'perDay': 37},
              'rev': {'perDay': 123},
            },
          },
        );
        await _createCollection(
          targetPath,
          dconf: {
            '1': {
              'id': 1,
              'name': 'Target default preset',
              'new': {'perDay': 20},
            },
          },
        );
        final packagePath = await _packageCollection(documents, sourcePath);

        await AnkiApkgImporter.import(packagePath);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final collection = (await target.query('col')).single;
          final decks = jsonDecode(collection['decks'] as String) as Map;
          final deck = decks.values.singleWhere(
            (entry) => entry['name'] == 'Configured deck',
          );
          expect(deck['conf'], sourceConfigId);
          final collidingDeck = decks.values.singleWhere(
            (entry) => entry['name'] == 'Conflicting configured deck',
          );
          expect(collidingDeck['conf'], isNot(1));

          final deckConfigs = jsonDecode(collection['dconf'] as String) as Map;
          expect(deckConfigs['1']['name'], 'Target default preset');
          expect(deckConfigs['$sourceConfigId']['name'], 'Imported preset');
          expect(deckConfigs['$sourceConfigId']['new']['perDay'], 37);
          expect(deckConfigs['$sourceConfigId']['rev']['perDay'], 123);
          final remappedConfig = deckConfigs[collidingDeck['conf'].toString()];
          expect(remappedConfig['name'], 'Source default preset');
          expect(remappedConfig['new']['perDay'], 91);

          final normalizedConfig = (await target.query(
            'deck_config',
            where: 'id = ?',
            whereArgs: [sourceConfigId],
          ))
              .single;
          expect(normalizedConfig['name'], 'Imported preset');
          expect(
            jsonDecode(normalizedConfig['config'] as String)['new']['perDay'],
            37,
          );

          final models = jsonDecode(collection['models'] as String) as Map;
          expect(models, contains('200'));
          final note = (await target.query('notes')).single;
          final card = (await target.query('cards')).single;
          expect(note['mid'], 200);
          expect(card['nid'], note['id']);
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test('remaps imported notes when a note type ID collides', () async {
    final documents = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_import_note_type_collision_test_',
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
    final sourcePath = '${documents.path}/source.anki2';
    final targetPath = '${documents.path}/collection.anki2';

    try {
      await _createCollection(
        sourcePath,
        includeNote: true,
        includeCard: true,
        noteModelId: 200,
        models: {'200': _modelJson(200, 'Imported package type')},
      );
      await _createCollection(
        targetPath,
        models: {'200': _modelJson(200, 'Existing target type')},
      );
      final packagePath = await _packageCollection(documents, sourcePath);

      await AnkiApkgImporter.import(packagePath);

      final target = await sqflite.openDatabase(targetPath, readOnly: true);
      try {
        final collection = (await target.query('col')).single;
        final models = Map<String, dynamic>.from(
          jsonDecode(collection['models'] as String) as Map,
        );
        final note = (await target.query('notes')).single;
        final card = (await target.query('cards')).single;
        final mappedModelId = note['mid'] as int;
        expect(mappedModelId, isNot(200));
        expect(models['200']['name'], 'Existing target type');
        expect(
          models[mappedModelId.toString()]['name'],
          'Imported package type',
        );
        expect(card['nid'], note['id']);
        expect(card['ord'], 0);
      } finally {
        await target.close();
      }
    } finally {
      PathProviderPlatform.instance = previous;
      await documents.delete(recursive: true);
    }
  });

  test('does not import a duplicate card for an existing note', () async {
    final documents = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_import_duplicate_note_card_link_test_',
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
    final sourcePath = '${documents.path}/source.anki2';
    final targetPath = '${documents.path}/collection.anki2';

    try {
      await _createCollection(sourcePath, includeNote: true, includeCard: true);
      await _createCollection(
        targetPath,
        includeNote: true,
        includeCard: true,
        noteId: 900,
      );
      final packagePath = await _packageCollection(documents, sourcePath);

      final summary = await AnkiApkgImporter.import(packagePath);

      final target = await sqflite.openDatabase(targetPath, readOnly: true);
      try {
        final notes = await target.query('notes');
        final cards = await target.query('cards');
        expect(notes, hasLength(1));
        expect(notes.single['id'], 900);
        expect(cards, hasLength(1));
        expect(cards.single['nid'], 900);
        expect(summary.cardsImported, 0);
      } finally {
        await target.close();
      }
    } finally {
      PathProviderPlatform.instance = previous;
      await documents.delete(recursive: true);
    }
  });

  test('imports a missing card ordinal for an existing note', () async {
    final documents = await Directory.systemTemp.createTemp(
      'stroom_anki_apkg_import_missing_duplicate_note_card_test_',
    );
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
    final sourcePath = '${documents.path}/source.anki2';
    final targetPath = '${documents.path}/collection.anki2';

    try {
      await _createCollection(sourcePath, includeNote: true, includeCard: true);
      await _createCollection(targetPath, includeNote: true, noteId: 900);
      final packagePath = await _packageCollection(documents, sourcePath);

      final summary = await AnkiApkgImporter.import(packagePath);

      final target = await sqflite.openDatabase(targetPath, readOnly: true);
      try {
        final notes = await target.query('notes');
        final cards = await target.query('cards');
        expect(notes, hasLength(1));
        expect(notes.single['id'], 900);
        expect(cards, hasLength(1));
        expect(cards.single['nid'], 900);
        expect(summary.cardsImported, 1);
      } finally {
        await target.close();
      }
    } finally {
      PathProviderPlatform.instance = previous;
      await documents.delete(recursive: true);
    }
  });

  test(
    'translates review day ordinals between collection creation dates',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_due_day_translation_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';
      const secondsPerDay = 24 * 60 * 60;
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final sourceCreated = (nowSec ~/ secondsPerDay - 20) * secondsPerDay;
      final targetCreated = sourceCreated + 2 * secondsPerDay;

      try {
        await _createCollection(
          sourcePath,
          includeNote: true,
          includeCard: true,
          collectionCreated: sourceCreated,
        );
        await _createCollection(targetPath, collectionCreated: targetCreated);
        final source = await sqflite.openDatabase(sourcePath);
        try {
          await source.update(
            'cards',
            {'queue': 0, 'due': 7},
            where: 'id = ?',
            whereArgs: [43],
          );
          for (final card in [
            {'id': 44, 'ord': 1, 'queue': 1, 'due': nowSec + 3600},
            {'id': 45, 'ord': 2, 'queue': 2, 'due': 28},
            {'id': 46, 'ord': 3, 'queue': 3, 'due': 29},
          ]) {
            await source.insert('cards', {
              'nid': 42,
              'did': 1,
              'mod': 0,
              'usn': 0,
              'type': card['queue'],
              'ivl': 1,
              'factor': 2500,
              'reps': 0,
              'lapses': 0,
              'left': 0,
              'odue': 0,
              'odid': 0,
              'flags': 0,
              'data': '',
              ...card,
            });
          }
        } finally {
          await source.close();
        }
        final packagePath = await _packageCollection(documents, sourcePath);

        await AnkiApkgImporter.import(packagePath);

        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final cards = await target.query('cards', orderBy: 'ord');
          expect(cards.map((card) => (card['queue'], card['due'])).toList(), [
            (0, 7),
            (1, nowSec + 3600),
            (2, 26),
            (3, 27),
          ]);
        } finally {
          await target.close();
        }
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'maps invalid SQLite package data and removes the extracted temp file',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_invalid_db_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final collectionPath = '${documents.path}/collection.anki2';
      await File(collectionPath).writeAsBytes([1, 2, 3]);

      final invalidDatabase = [1, 2, 3, 4, 5];
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'collection.anki2',
            invalidDatabase.length,
            invalidDatabase,
          ),
        );
      final encoded = ZipEncoder().encode(archive);
      final packagePath = '${documents.path}/invalid.anki2.apkg';
      await File(packagePath).writeAsBytes(encoded);

      try {
        await expectLater(
          AnkiApkgImporter.import(packagePath),
          throwsA(
            isA<AnkiApkgException>().having(
              (error) => error.code,
              'code',
              AnkiApkgErrorCode.databaseCorrupt,
            ),
          ),
        );
        expect(
          documents.listSync().where(
                (entry) =>
                    entry.uri.pathSegments.last.startsWith('tmp_import_'),
              ),
          isEmpty,
        );
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'maps missing imported tables and removes the extracted temp file',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_missing_table_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';

      Future<void> createCollectionWithoutNotesOrCards(
        String path, {
        String decks = '{}',
      }) async {
        final db = await sqflite.openDatabase(
          path,
          version: 1,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE col (id INTEGER PRIMARY KEY, decks TEXT, models TEXT, mod INTEGER, dty INTEGER)',
            );
            await db.insert('col', {
              'id': 1,
              'decks': decks,
              'models': '{}',
              'mod': 10,
              'dty': 0,
            });
          },
        );
        await db.close();
      }

      try {
        await createCollectionWithoutNotesOrCards(
          sourcePath,
          decks: '{"2":{"name":"Imported deck"}}',
        );
        await createCollectionWithoutNotesOrCards(targetPath);
        final archive = Archive()
          ..addFile(
            ArchiveFile(
              'collection.anki2',
              await File(sourcePath).length(),
              await File(sourcePath).readAsBytes(),
            ),
          );
        final packagePath = '${documents.path}/missing-tables.apkg';
        await File(packagePath).writeAsBytes(ZipEncoder().encode(archive));

        await expectLater(
          AnkiApkgImporter.import(packagePath),
          throwsA(
            isA<AnkiApkgException>().having(
              (error) => error.code,
              'code',
              AnkiApkgErrorCode.unexpectedError,
            ),
          ),
        );
        final target = await sqflite.openDatabase(targetPath, readOnly: true);
        try {
          final collection = (await target.query('col')).single;
          expect(collection['decks'], '{}');
          expect(collection['mod'], 10);
          expect(collection['dty'], 0);
        } finally {
          await target.close();
        }
        expect(
          documents.listSync().where(
                (entry) =>
                    entry.uri.pathSegments.last.startsWith('tmp_import_'),
              ),
          isEmpty,
        );
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );

  test(
    'maps missing destination tables and removes the extracted temp file',
    () async {
      final documents = await Directory.systemTemp.createTemp(
        'stroom_anki_apkg_import_missing_destination_table_test_',
      );
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _DocumentsPathProvider(documents.path);
      final sourcePath = '${documents.path}/source.anki2';
      final targetPath = '${documents.path}/collection.anki2';

      Future<void> createCollection(
        String path, {
        bool includeNote = false,
      }) async {
        final db = await sqflite.openDatabase(
          path,
          version: 1,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE col (id INTEGER PRIMARY KEY, decks TEXT, models TEXT, mod INTEGER, dty INTEGER)',
            );
            await db.insert('col', {
              'id': 1,
              'decks': '{}',
              'models': jsonEncode(
                includeNote ? {'1': _modelJson(1, 'Basic')} : {},
              ),
            });
            if (includeNote) {
              await db.execute(
                'CREATE TABLE notes (id INTEGER, guid TEXT, mid INTEGER, tags TEXT, flds TEXT, sfld TEXT, csum INTEGER, flags INTEGER, data TEXT)',
              );
              await db.insert('notes', {
                'id': 1,
                'guid': 'test-note-guid',
                'mid': 1,
                'tags': '',
                'flds': 'test',
                'sfld': 'test',
                'csum': 0,
                'flags': 0,
                'data': '',
              });
            }
          },
        );
        await db.close();
      }

      try {
        await createCollection(sourcePath, includeNote: true);
        await createCollection(targetPath);
        final sourceFile = File(sourcePath);
        final archive = Archive()
          ..addFile(
            ArchiveFile(
              'collection.anki2',
              await sourceFile.length(),
              await sourceFile.readAsBytes(),
            ),
          );
        final packagePath = '${documents.path}/missing-destination-table.apkg';
        await File(packagePath).writeAsBytes(ZipEncoder().encode(archive));

        await expectLater(
          AnkiApkgImporter.import(packagePath),
          throwsA(
            isA<AnkiApkgException>().having(
              (error) => error.code,
              'code',
              AnkiApkgErrorCode.unexpectedError,
            ),
          ),
        );
        expect(
          documents.listSync().where(
                (entry) =>
                    entry.uri.pathSegments.last.startsWith('tmp_import_'),
              ),
          isEmpty,
        );
      } finally {
        PathProviderPlatform.instance = previous;
        await documents.delete(recursive: true);
      }
    },
  );
}

Future<void> _createCollection(
  String path, {
  bool includeNote = false,
  bool includeCard = false,
  int noteId = 42,
  int cardId = 43,
  int collectionCreated = 1,
  String noteGuid = 'note-guid',
  int noteModelId = 1,
  Map<String, dynamic>? models,
  Map<String, dynamic> decks = const {},
  Map<String, dynamic> dconf = const {},
  List<Map<String, Object?>> revlogs = const [],
}) async {
  final collectionModels = models ?? {'1': _modelJson(1, 'Basic')};
  final db = await sqflite.openDatabase(
    path,
    version: 1,
    onCreate: (db, _) async {
      await db.execute(
        'CREATE TABLE col (id INTEGER PRIMARY KEY, crt INTEGER, decks TEXT, models TEXT, dconf TEXT, mod INTEGER, dty INTEGER)',
      );
      await db.execute('''
        CREATE TABLE deck_config (
          id INTEGER PRIMARY KEY,
          name TEXT NOT NULL,
          mtime_secs INTEGER NOT NULL,
          usn INTEGER NOT NULL,
          config TEXT NOT NULL
        )
      ''');
      await db.insert('col', {
        'id': 1,
        'crt': collectionCreated,
        'decks': jsonEncode(decks),
        'models': jsonEncode(collectionModels),
        'dconf': jsonEncode(dconf),
      });
      for (final entry in dconf.entries) {
        final config = Map<String, dynamic>.from(entry.value as Map)
          ..remove('id')
          ..remove('name');
        await db.insert('deck_config', {
          'id': int.parse(entry.key),
          'name': (entry.value as Map)['name'] as String? ?? 'Default',
          'mtime_secs': 0,
          'usn': 0,
          'config': jsonEncode(config),
        });
      }
      await db.execute(
        'CREATE TABLE notes (id INTEGER, guid TEXT, mid INTEGER, mod INTEGER, usn INTEGER, tags TEXT, flds TEXT, sfld TEXT, csum INTEGER, flags INTEGER, data TEXT)',
      );
      await db.execute(
        'CREATE TABLE cards (id INTEGER, nid INTEGER, did INTEGER, ord INTEGER, mod INTEGER, usn INTEGER, type INTEGER, queue INTEGER, due INTEGER, ivl INTEGER, factor INTEGER, reps INTEGER, lapses INTEGER, left INTEGER, odue INTEGER, odid INTEGER, flags INTEGER, data TEXT)',
      );
      await db.execute(
        'CREATE TABLE revlog (id INTEGER PRIMARY KEY, cid INTEGER, usn INTEGER, ease INTEGER, ivl INTEGER, lastIvl INTEGER, factor INTEGER, time INTEGER, type INTEGER)',
      );
      if (includeNote) {
        await db.insert('notes', {
          'id': noteId,
          'guid': noteGuid,
          'mid': noteModelId,
          'mod': 0,
          'usn': 0,
          'tags': '',
          'flds': 'front\u001fback',
          'sfld': 'front',
          'csum': 0,
          'flags': 0,
          'data': '',
        });
      }
      if (includeCard) {
        await db.insert('cards', {
          'id': cardId,
          'nid': noteId,
          'did': 1,
          'ord': 0,
          'mod': 0,
          'usn': 0,
          'type': 0,
          'queue': 0,
          'due': 0,
          'ivl': 0,
          'factor': 2500,
          'reps': 0,
          'lapses': 0,
          'left': 0,
          'odue': 0,
          'odid': 0,
          'flags': 0,
          'data': '',
        });
      }
      for (final revlog in revlogs) {
        await db.insert('revlog', revlog);
      }
    },
  );
  await db.close();
}

Future<void> _addSourceReview(
  String path, {
  required int noteId,
  required int cardId,
  required String noteGuid,
  required int reviewId,
}) async {
  final db = await sqflite.openDatabase(path);
  try {
    await db.insert('notes', {
      'id': noteId,
      'guid': noteGuid,
      'mid': 1,
      'mod': 0,
      'usn': 0,
      'tags': '',
      'flds': 'front\u001fback',
      'sfld': 'front',
      'csum': 0,
      'flags': 0,
      'data': '',
    });
    await db.insert('cards', {
      'id': cardId,
      'nid': noteId,
      'did': 1,
      'ord': 0,
      'mod': 0,
      'usn': 0,
      'type': 0,
      'queue': 0,
      'due': 0,
      'ivl': 0,
      'factor': 2500,
      'reps': 0,
      'lapses': 0,
      'left': 0,
      'odue': 0,
      'odid': 0,
      'flags': 0,
      'data': '',
    });
    await db.insert('revlog', _revlogEntry(id: reviewId, cardId: cardId));
  } finally {
    await db.close();
  }
}

Map<String, Object?> _revlogEntry({
  required int id,
  required int cardId,
  int time = 12000,
}) =>
    {
      'id': id,
      'cid': cardId,
      'usn': 0,
      'ease': 3,
      'ivl': 7,
      'lastIvl': 3,
      'factor': 2500,
      'time': time,
      'type': 1,
    };

Future<String> _packageCollection(
  Directory directory,
  String sourcePath,
) async {
  final source = File(sourcePath);
  final archive = Archive()
    ..addFile(
      ArchiveFile(
        'collection.anki2',
        await source.length(),
        await source.readAsBytes(),
      ),
    );
  final packagePath = '${directory.path}/package.apkg';
  await File(packagePath).writeAsBytes(ZipEncoder().encode(archive));
  return packagePath;
}

void _setZipEntryExpandedSize(List<int> bytes, String name, int size) {
  _setZipUint32(
    bytes,
    _findZipCentralEntry(bytes, utf8.encode(name)) + 24,
    size,
  );
}

void _setZipDataDescriptorExpandedSize(
  List<int> bytes,
  String name,
  int expandedSize,
) {
  final nameBytes = utf8.encode(name);
  final centralOffset = _findZipCentralEntry(bytes, nameBytes);
  final compressedSize = _readZipUint32(bytes, centralOffset + 20);
  final checksum = _readZipUint32(bytes, centralOffset + 16);
  final localOffset = _readZipUint32(bytes, centralOffset + 42);
  final localNameLength =
      bytes[localOffset + 26] | (bytes[localOffset + 27] << 8);
  final localExtraLength =
      bytes[localOffset + 28] | (bytes[localOffset + 29] << 8);
  final dataEnd =
      localOffset + 30 + localNameLength + localExtraLength + compressedSize;
  bytes.insertAll(dataEnd, [
    ..._zipUint32(checksum),
    ..._zipUint32(compressedSize),
    ..._zipUint32(expandedSize),
  ]);

  final shiftedCentralOffset = centralOffset + 12;
  _setZipUint16(
    bytes,
    localOffset + 6,
    _readZipUint16(bytes, localOffset + 6) | 0x0008,
  );
  _setZipUint16(
    bytes,
    shiftedCentralOffset + 8,
    _readZipUint16(bytes, shiftedCentralOffset + 8) | 0x0008,
  );
  _setZipUint32(bytes, localOffset + 14, 0);
  _setZipUint32(bytes, localOffset + 18, 0);
  _setZipUint32(bytes, localOffset + 22, 0);
  _setZipUint32(bytes, shiftedCentralOffset + 24, 0);
  final endRecordOffset = _findZipSignature(bytes, [0x50, 0x4b, 0x05, 0x06]);
  _setZipUint32(
    bytes,
    endRecordOffset + 16,
    _readZipUint32(bytes, endRecordOffset + 16) + 12,
  );
}

int _findZipCentralEntry(List<int> bytes, List<int> nameBytes) {
  for (var offset = 0;
      offset <= bytes.length - 46 - nameBytes.length;
      offset++) {
    if (!_hasZipSignatureAt(bytes, offset, [0x50, 0x4b, 0x01, 0x02])) continue;
    final nameLength = _readZipUint16(bytes, offset + 28);
    if (nameLength != nameBytes.length) continue;
    var matches = true;
    for (var index = 0; index < nameBytes.length; index++) {
      if (bytes[offset + 46 + index] != nameBytes[index]) {
        matches = false;
        break;
      }
    }
    if (matches) return offset;
  }
  throw StateError('ZIP central directory entry was not found');
}

int _findZipSignature(List<int> bytes, List<int> signature) {
  for (var offset = bytes.length - signature.length; offset >= 0; offset--) {
    if (_hasZipSignatureAt(bytes, offset, signature)) return offset;
  }
  throw StateError('ZIP signature was not found');
}

bool _hasZipSignatureAt(List<int> bytes, int offset, List<int> signature) {
  for (var index = 0; index < signature.length; index++) {
    if (bytes[offset + index] != signature[index]) return false;
  }
  return true;
}

int _readZipUint16(List<int> bytes, int offset) =>
    bytes[offset] | (bytes[offset + 1] << 8);

void _setZipUint16(List<int> bytes, int offset, int value) {
  bytes[offset] = value & 0xff;
  bytes[offset + 1] = (value >> 8) & 0xff;
}

int _readZipUint32(List<int> bytes, int offset) =>
    bytes[offset] |
    (bytes[offset + 1] << 8) |
    (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24);

List<int> _zipUint32(int value) => [
      value & 0xff,
      (value >> 8) & 0xff,
      (value >> 16) & 0xff,
      (value >> 24) & 0xff,
    ];

void _setZipUint32(List<int> bytes, int offset, int value) {
  final encoded = _zipUint32(value);
  for (var index = 0; index < encoded.length; index++) {
    bytes[offset + index] = encoded[index];
  }
}

class _DocumentsPathProvider extends PathProviderPlatform {
  _DocumentsPathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

class _SingleResponseHttpClient extends http.BaseClient {
  http.Response? response;
  final requests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final queuedResponse = response;
    if (queuedResponse == null) {
      throw StateError('No HTTP response was queued');
    }
    return http.StreamedResponse(
      Stream<List<int>>.value(queuedResponse.bodyBytes),
      queuedResponse.statusCode,
      headers: queuedResponse.headers,
      request: request,
    );
  }
}

Map<String, dynamic> _modelJson(
  int id,
  String name, {
  int did = 1,
  int? templateDid,
}) =>
    {
      'id': id,
      'name': name,
      'type': 0,
      'mod': 1,
      'usn': -1,
      'sortf': 0,
      'did': did,
      'flds': [
        {'name': 'Front', 'ord': 0},
        {'name': 'Back', 'ord': 1},
      ],
      'tmpls': [
        {
          'name': 'Card 1',
          'ord': 0,
          'qfmt': '{{Front}}',
          'afmt': '{{Back}}',
          // ignore: use_null_aware_elements
          if (templateDid != null) 'did': templateDid,
        },
      ],
      'css': '',
      'req': [],
      'tags': [],
      'latexPre': '',
      'latexPost': '',
      'latex': 'dvipng',
    };
