import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/directory_cutover_migration.dart';
import 'package:stroom/utils/directory_store.dart';

void main() {
  void nativeTest(String description, FutureOr<void> Function() body) {
    test(
      description,
      body,
      skip: kIsWeb ? 'requires native filesystem' : false,
    );
  }

  test(
      'directory cutover allocates stable paths for duplicates and keeps mappings',
      () {
    // Regression: equal display names and shared legacy bytes must become
    // independent ordinary files, while task IDs keep an exact target mapping.
    final plan = DirectoryMigrationPlan.build(
      root: 'pictures',
      files: [
        LegacyDirectoryFile(
          id: 'image-one',
          folder: 'Album',
          fileName: 'photo.jpg',
          legacyStoragePath: 'pictures/abc.jpg',
          bytes: Uint8List.fromList([1]),
          companionBytes: Uint8List.fromList([9]),
        ),
        LegacyDirectoryFile(
          id: 'image-two',
          folder: 'Album',
          fileName: 'photo.jpg',
          legacyStoragePath: 'pictures/abc.jpg',
          bytes: Uint8List.fromList([1]),
        ),
      ],
      folders: const {'Empty'},
    );

    expect(plan.files.map((file) => file.path).toList(), [
      'Album/photo.jpg',
      'Album/photo (2).jpg',
    ]);
    expect(plan.folders, contains('Empty'));
    expect(plan.recordTargets, {
      'image-one': 'Album/photo.jpg',
      'image-two': 'Album/photo (2).jpg',
    });
    expect(plan.storageTargets['pictures/abc.jpg'], [
      'Album/photo.jpg',
      'Album/photo (2).jpg',
    ]);
    expect(plan.targetForReference('image-two'), 'Album/photo (2).jpg');
    expect(plan.targetForReference('pictures/abc.jpg'), 'Album/photo.jpg');
  });

  test('audio companions follow each independently allocated duplicate', () {
    final plan = DirectoryMigrationPlan.build(
      root: 'tts_audio',
      files: [
        LegacyDirectoryFile(
          id: 'audio',
          folder: '',
          fileName: 'spoken.wav',
          legacyStoragePath: 'tts_audio/shared.wav',
          bytes: Uint8List.fromList([1]),
          companionBytes: Uint8List.fromList([2]),
        ),
        LegacyDirectoryFile(
          id: 'text',
          folder: '',
          fileName: 'spoken.wav',
          legacyStoragePath: 'tts_audio/shared.wav',
          bytes: Uint8List.fromList([3]),
          companionBytes: Uint8List.fromList([4]),
        ),
      ],
    );

    expect(plan.files.map((file) => file.path), [
      'spoken.wav',
      'spoken (2).wav',
    ]);
    expect(plan.files.first.companionPath, 'spoken.wav.txt');
    expect(plan.files.last.companionPath, 'spoken (2).wav.txt');
  });

  test('shared target reservations avoid file and folder ancestor conflicts',
      () {
    final plan = DirectoryMigrationPlan.build(
      root: 'texts',
      files: [
        LegacyDirectoryFile(
          id: 'nested-note',
          folder: 'voice.wav.txt',
          fileName: 'note.txt',
          legacyStoragePath: 'texts/note.txt',
          bytes: Uint8List.fromList([1]),
        ),
      ],
      reservedFileTargets: const {'voice.wav.txt'},
    );

    expect(plan.files.single.path, 'voice.wav.txt (2)/note.txt');
  });

  test('shared target reservations normalize Unicode before allocation', () {
    final plan = DirectoryMigrationPlan.build(
      root: 'texts',
      files: [
        LegacyDirectoryFile(
          id: 'decomposed-name',
          folder: '',
          fileName: 'cafe\u0301.txt',
          legacyStoragePath: 'texts/legacy.txt',
          bytes: Uint8List.fromList([1]),
        ),
      ],
      reservedFileTargets: const {'café.txt'},
    );

    expect(plan.files.single.path, 'cafe\u0301 (2).txt');
  });

  test('audio roots preserve ordinary unindexed text files', () {
    final plan = DirectoryMigrationPlan.build(
      root: 'tts_audio',
      files: [
        LegacyDirectoryFile(
          id: 'orphan-note',
          folder: '',
          fileName: 'unindexed.txt',
          legacyStoragePath: 'tts_audio/unindexed.txt',
          bytes: Uint8List.fromList([7]),
        ),
        LegacyDirectoryFile(
          id: 'audio-without-sidecar',
          folder: '',
          fileName: 'speech.wav',
          legacyStoragePath: 'tts_audio/speech.wav',
          bytes: Uint8List.fromList([8]),
          companionAvailable: false,
        ),
      ],
    );

    expect(plan.files.map((file) => file.path), [
      'speech.wav',
      'unindexed.txt',
    ]);
    expect(plan.files.first.companionPath, isNull);
  });

  test('directory cutover rejects unsafe names before writing anything', () {
    expect(
      () => DirectoryMigrationPlan.build(
        root: 'texts',
        files: [
          LegacyDirectoryFile(
            id: 'bad',
            folder: '../outside',
            fileName: 'bad.txt',
            legacyStoragePath: 'texts/hash.txt',
            bytes: Uint8List(0),
          ),
        ],
      ),
      throwsArgumentError,
    );
  });

  nativeTest(
    'staging verifies files, preserves empty folders, and resumes safely',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final plan = DirectoryMigrationPlan.build(
        root: 'texts',
        folders: const {'empty/nested'},
        files: [
          LegacyDirectoryFile(
            id: 'record',
            folder: 'notes',
            fileName: 'memo.txt',
            legacyStoragePath: 'texts/hash.txt',
            bytes: Uint8List.fromList([1, 2, 3]),
          ),
        ],
      );
      final staging = DirectoryStore.nativeStaging(
        'texts',
        documentsPath: documents.path,
        stagingName: '.stroom-tmp-migration-test',
      );

      await DirectoryMigrationStager.stage(plan, staging);
      await DirectoryMigrationStager.stage(plan, staging);

      expect(await staging.read('notes/memo.txt'), [1, 2, 3]);
      final entries = await staging.list('empty');
      expect(entries.single, (path: 'empty/nested', isFolder: true));
    },
  );

  nativeTest(
    'migration plans defer payload reads until one file is staged',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      var reads = 0;
      final plan = DirectoryMigrationPlan.build(
        root: 'videos',
        files: [
          LegacyDirectoryFile(
            id: 'video',
            folder: '',
            fileName: 'clip.mp4',
            legacyStoragePath: 'videos/hash.mp4',
            byteLength: 5,
            loadBytes: () async {
              reads++;
              return Uint8List.fromList([1, 2, 3, 4, 5]);
            },
          ),
        ],
      );
      expect(reads, 0);

      await DirectoryMigrationStager.stage(
        plan,
        DirectoryStore.nativeStaging(
          'videos',
          documentsPath: documents.path,
          stagingName: '.stroom-tmp-migration-lazy',
        ),
      );

      expect(reads, 1);
    },
  );

  nativeTest(
    'native publication retains the old tree in recovery storage',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final live = Directory('${documents.path}/texts')..createSync();
      File('${live.path}/old-hash.txt').writeAsStringSync('old');
      final plan = DirectoryMigrationPlan.build(
        root: 'texts',
        files: [
          LegacyDirectoryFile(
            id: 'record',
            folder: 'notes',
            fileName: 'memo.txt',
            legacyStoragePath: 'texts/old-hash.txt',
            bytes: Uint8List.fromList([1, 2]),
          ),
        ],
      );

      await DirectoryCutoverCoordinator.migrateNative(
        documentsPath: documents.path,
        plans: {'texts': plan},
        rewriteReferences: (_, recoveryPath) async {},
      );

      expect(
        await File('${documents.path}/texts/notes/memo.txt').readAsBytes(),
        [1, 2],
      );
      final recovery = documents.listSync().whereType<Directory>().singleWhere(
            (entry) =>
                entry.path.contains('.stroom-recovery-directory-cutover-v1'),
          );
      expect(
        await File('${recovery.path}/texts/old-hash.txt').readAsString(),
        'old',
      );
      expect(
        await DirectoryCutoverCoordinator.completed(
          documentsPath: documents.path,
        ),
        isTrue,
      );
    },
  );

  nativeTest(
    'interrupted native publication restores the legacy tree',
    () async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'conversations': '[{"new":true}]',
      });
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final recovery = Directory(
        '${documents.path}/.stroom-recovery-directory-cutover-v1-123/texts',
      )..createSync(recursive: true);
      File('${recovery.path}/old-hash.txt').writeAsStringSync('old');
      final references = Directory('${recovery.parent.path}/references')
        ..createSync(recursive: true);
      final referenceBackup = Directory('${references.path}/synthesis')
        ..createSync(recursive: true);
      File('${referenceBackup.path}/tasks.json')
          .writeAsStringSync('[{"old":true}]');
      File('${references.path}/conversations.json')
          .writeAsStringSync('[{"old":true}]');
      final taskFile = File('${documents.path}/synthesis/tasks.json')
        ..parent.createSync(recursive: true);
      taskFile.writeAsStringSync('[{"new":true}]');
      final live = Directory('${documents.path}/texts')..createSync();
      File('${live.path}/memo.txt').writeAsStringSync('new');
      File('${live.path}/.stroom-migration-stage-owner-v1')
          .writeAsStringSync('texts\n.stroom-tmp-migration-v1-123-texts');
      File('${documents.path}/.stroom-directory-cutover-journal.json')
          .writeAsStringSync(
        jsonEncode({
          'recovery': '.stroom-recovery-directory-cutover-v1-123',
          'staging': {'texts': '.stroom-tmp-migration-v1-123-texts'},
          'roots': {'texts': true},
          'phase': 'publishing',
        }),
      );

      await DirectoryCutoverCoordinator.recoverInterruptedNative(
        documents.path,
      );

      expect(
        await File('${documents.path}/texts/old-hash.txt').readAsString(),
        'old',
      );
      expect(await File('${documents.path}/texts/memo.txt').exists(), isFalse);
      expect(await taskFile.readAsString(), '[{"old":true}]');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('conversations'), '[{"old":true}]');
    },
  );

  nativeTest(
    'interrupted native staging cleans only journal-owned staging',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final original = Directory('${documents.path}/pictures');
      await original.create();
      final legacy = File('${original.path}/legacy.jpg');
      await legacy.writeAsBytes([1]);
      final unrelated = Directory(
        '${documents.path}/.stroom-tmp-migration-v1-user-pictures',
      );
      await unrelated.create();
      final plan = DirectoryMigrationPlan.build(
        root: 'pictures',
        files: [
          LegacyDirectoryFile(
            id: 'broken',
            folder: '',
            fileName: 'broken.jpg',
            legacyStoragePath: 'pictures/legacy.jpg',
            loadBytes: () async => throw StateError('read interrupted'),
          ),
        ],
      );

      await expectLater(
        DirectoryCutoverCoordinator.migrateNative(
          documentsPath: documents.path,
          plans: {'pictures': plan},
          rewriteReferences: (_, _) async {},
        ),
        throwsStateError,
      );
      await DirectoryCutoverCoordinator.recoverInterruptedNative(
        documents.path,
      );

      expect(await legacy.readAsBytes(), [1]);
      expect(await unrelated.exists(), isTrue);
      expect(
        await File('${documents.path}/.stroom-directory-cutover-journal.json')
            .exists(),
        isFalse,
      );
    },
  );

  nativeTest(
    'interrupted recovery preserves an unowned live directory',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final recovery = Directory(
        '${documents.path}/.stroom-recovery-directory-cutover-v1-456/texts',
      )..createSync(recursive: true);
      File('${recovery.path}/old.txt').writeAsStringSync('legacy');
      final live = Directory('${documents.path}/texts')..createSync();
      final unrelated = File('${live.path}/user-file.txt')
        ..writeAsStringSync('user data');
      File('${documents.path}/.stroom-directory-cutover-journal.json')
          .writeAsStringSync(
        jsonEncode({
          'recovery': '.stroom-recovery-directory-cutover-v1-456',
          'staging': {'texts': '.stroom-tmp-migration-v1-789-texts'},
          'roots': {'texts': true},
          'phase': 'publishing',
        }),
      );

      await expectLater(
        DirectoryCutoverCoordinator.recoverInterruptedNative(documents.path),
        throwsStateError,
      );
      expect(await unrelated.readAsString(), 'user data');
      expect(await File('${live.path}/old.txt').exists(), isFalse);
    },
  );

  nativeTest('recovery clears an empty journaled staging directory', () async {
    final documents = await Directory.systemTemp.createTemp();
    addTearDown(() => documents.delete(recursive: true));
    const stagingName = '.stroom-tmp-migration-v1-654-texts';
    await Directory('${documents.path}/$stagingName').create();
    await File('${documents.path}/.stroom-directory-cutover-journal.json')
        .writeAsString(
      jsonEncode({
        'recovery': '.stroom-recovery-directory-cutover-v1-654',
        'staging': {'texts': stagingName},
        'roots': {'texts': false},
        'phase': 'rewriting_references',
      }),
    );

    await DirectoryCutoverCoordinator.recoverInterruptedNative(documents.path);

    expect(await Directory('${documents.path}/$stagingName').exists(), isFalse);
  });

  nativeTest(
    'recovery rejects a traversal recovery name before touching outside data',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final outside = File('${documents.parent.path}/outside-recovery.txt')
        ..writeAsStringSync('keep');
      addTearDown(() async {
        if (await outside.exists()) await outside.delete();
      });
      await File('${documents.path}/.stroom-directory-cutover-journal.json')
          .writeAsString(
        jsonEncode({
          'recovery': '../escape',
          'staging': <String, String>{},
          'roots': <String, bool>{},
          'phase': 'rewriting_references',
        }),
      );

      await expectLater(
        DirectoryCutoverCoordinator.recoverInterruptedNative(documents.path),
        throwsFormatException,
      );
      expect(await outside.readAsString(), 'keep');
    },
  );

  nativeTest(
    'persisted task and conversation references use exact path fields',
    () async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([
          {
            'messages': [
              {
                'content': 'texts/hash.txt is just prose',
                'attachments': [
                  {'storagePath': 'attachments/old.png', 'fileName': 'old.png'},
                ],
              },
            ],
            'draftAttachments': [],
          },
        ]),
      });
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final tasks = File('${documents.path}/synthesis/tasks.json')
        ..parent.createSync(recursive: true);
      tasks.writeAsStringSync(
        jsonEncode([
          {
            'replaceRecordId': 'old-record',
            'downloadedFilePath': '${documents.path}/tts_audio/old-hash.mp3',
            'folder': 'old-folder',
            'customParams': {'saveFolder': 'old-folder'},
          },
        ]),
      );
      final plan = DirectoryMigrationPlan.build(
        root: 'tts_audio',
        files: [
          LegacyDirectoryFile(
            id: 'old-record',
            folder: 'old-folder',
            fileName: 'song.mp3',
            legacyStoragePath: 'tts_audio/old-hash.mp3',
            bytes: Uint8List.fromList([1]),
          ),
          LegacyDirectoryFile(
            id: 'second-record',
            folder: '',
            fileName: 'different.mp3',
            legacyStoragePath: 'tts_audio/old-folder (2)/song.mp3',
            bytes: Uint8List.fromList([3]),
          ),
        ],
        folders: const {'old-folder', 'Old-folder'},
      );
      final attachments = DirectoryMigrationPlan.build(
        root: 'attachments',
        files: [
          LegacyDirectoryFile(
            id: 'attachments/old.png',
            folder: '',
            fileName: 'photo.png',
            legacyStoragePath: 'attachments/old.png',
            bytes: Uint8List.fromList([2]),
          ),
        ],
      );

      await DirectoryReferenceMigration.rewriteAll(
        {'tts_audio': plan, 'attachments': attachments},
        documentsPath: documents.path,
        recoveryPath: '${documents.path}/recovery',
      );

      final migrated = jsonDecode(await tasks.readAsString()) as List;
      expect(migrated.single['replaceRecordId'], 'old-folder (2)/song (2).mp3');
      expect(
        migrated.single['downloadedFilePath'],
        '${documents.path}/tts_audio/old-folder (2)/song (2).mp3',
      );
      expect(migrated.single['customParams']['saveFolder'], 'old-folder (2)');
      final prefs = await SharedPreferences.getInstance();
      final conversations =
          jsonDecode(prefs.getString('conversations')!) as List;
      final message = conversations.single['messages'].single as Map;
      expect(message['content'], 'texts/hash.txt is just prose');
      expect(
        message['attachments'].single['storagePath'],
        'attachments/photo.png',
      );
    },
  );
}
