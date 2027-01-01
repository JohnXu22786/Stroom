// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:stroom/services/task_references.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/directory_cutover_migration.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/startup_preferences.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/web_file_store.dart';
import 'package:stroom/utils/startup_migration_lock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('unified Web backup rebinds only restored task outputs', () async {
    SharedPreferences.setMockInitialValues({});
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open = (root) =>
        DirectoryStore.web(root, databaseName: 'unified_web_task_restore');
    const key = 'background/tasks.json';
    addTearDown(() async {
      DirectoryMode.unified = false;
      DirectoryMode.enabled = false;
      DirectoryMode.open = null;
      StartupPreferences.debugUseLegacyPreferencesForTesting = false;
      await WebFileStore.delete(key);
    });
    final store = await DirectoryMode.store('files');
    await store.write('clip.mov', Uint8List.fromList([1]), exact: true);
    await store.createFolder('files', exact: true);
    await store.write('files/clip.mov', Uint8List.fromList([1, 2, 3]),
        exact: true);
    await store.write('local.txt', Uint8List.fromList([2]), exact: true);
    await WebTaskSnapshots.save(
      key,
      jsonEncode([
        for (final name in ['clip.mov', 'local.txt', 'absent.mov'])
          {
            'id': name,
            'type': 'ocr',
            'title': 'files/title',
            'status': 'completed',
            'createdAt': DateTime(2026).toIso8601String(),
            'steps': [],
            'downloadedFilePath': 'files/$name',
            'outputVersion': 'old',
            'manifestType': 'video',
            'manifestStoragePath': 'files/$name',
            'fileVersion': 'old',
            'inputManifestType': 'video',
            'inputManifestStoragePath': 'files/$name',
            'inputFileVersion': 'old',
          },
      ]),
    );
    const selection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      texts: false,
      ankiData: false,
      browserCookies: false,
    );
    final bytes = await BackupService.buildBackupBytesForTest(
      selection: selection,
    );
    final zip = ZipDecoder().decodeBytes(bytes);
    final task =
        (jsonDecode(utf8.decode(zip.findFile(key)!.content)) as List).first;
    expect(task['downloadedFilePath'], 'stroom-app-data:/files/clip.mov');
    expect(task['title'], 'files/title');
    await store.delete('clip.mov');
    await WebTaskSnapshots.save(key, '[]');
    // Simulate a second tab entering startup after the rollback journal is
    // durable but before the first tab publishes the restored files.
    late Future<bool> recoverySawJournal;
    await BackupService.restoreFromBytesForTest(
      bytes,
      onProgress: (progress) {
        if (progress == 0.55) {
          recoverySawJournal = StartupMigrationLock.withLock(
            BackupService.hasInterruptedWebRestore,
            hasPendingWork: () async => true,
          );
        }
      },
      selection: selection,
      skipPostRestoreMigration: true,
    );
    expect(await recoverySawJournal, isFalse);
    final tasks = jsonDecode((await WebTaskSnapshots.load(key))!) as List;
    expect(tasks.first['downloadedFilePath'], 'files/clip.mov');
    expect(tasks.first['outputVersion'], await store.version('clip.mov'));
    final nestedVersion = await store.version('files/clip.mov');
    expect(tasks.first['fileVersion'], nestedVersion);
    expect(tasks.first['inputFileVersion'], nestedVersion);
    expect(tasks[1]['fileVersion'], 'old');
    expect(tasks[1]['inputFileVersion'], 'old');
    expect(tasks[1]['outputVersion'], 'old');
    expect(tasks[2]['outputVersion'], 'old');

    // A rollback republishes the selected snapshot before restoring raw task
    // rows from the journal. Only the clip should receive its new version.
    await store.write('clip.mov', Uint8List.fromList([3, 4]), replace: true);
    BackupService.beforeRestoreBinaryPublishForTesting =
        (_) => throw StateError('interrupted');
    try {
      await expectLater(
        BackupService.restoreFromBytesForTest(
          bytes,
          selection: selection,
          skipPostRestoreMigration: true,
        ),
        throwsStateError,
      );
    } finally {
      BackupService.beforeRestoreBinaryPublishForTesting = null;
    }
    final recovered = jsonDecode((await WebTaskSnapshots.load(key))!) as List;
    expect(await store.read('clip.mov'), [3, 4]);
    expect(recovered.first['outputVersion'], await store.version('clip.mov'));
    expect(recovered[1]['outputVersion'], 'old');
  });

  test('browser cutover publishes a staged ordinary directory tree', () async {
    final plan = DirectoryMigrationPlan.build(
      root: 'pictures',
      files: [
        LegacyDirectoryFile(
          id: 'old-picture',
          folder: 'album',
          fileName: 'photo.jpg',
          legacyStoragePath: 'pictures/old-hash.jpg',
          bytes: Uint8List.fromList([3, 2, 1]),
        ),
      ],
      folders: const {'empty'},
    );
    await DirectoryCutoverCoordinator.migrateWeb(
      plans: {'pictures': plan},
      rewriteReferences: (_, _) async {},
    );
    expect(await DirectoryCutoverCoordinator.completed(), isTrue);
    final staging = DirectoryStore.web(
      'pictures',
      databaseName: 'stroom_directories_migration',
    );
    expect(await staging.scanFiles(), isEmpty);
    final pictures = await DirectoryMode.store('pictures');
    expect(await pictures.read('album/photo.jpg'), [3, 2, 1]);
    expect(
      (await pictures.list(''))
          .any((entry) => entry.path == 'empty' && entry.isFolder),
      isTrue,
    );
  });

  test(
    'directory mode Web backup restores ordinary tree paths and empty folders',
    () async {
      const databaseName = 'stroom_directory_backup_roundtrip_test';
      SharedPreferences.setMockInitialValues({});
      StartupPreferences.debugUseLegacyPreferencesForTesting = true;
      DirectoryMode.enabled = true;
      DirectoryMode.open =
          (root) => DirectoryStore.web(root, databaseName: databaseName);
      addTearDown(() {
        DirectoryMode.enabled = false;
        DirectoryMode.open = null;
        StartupPreferences.debugUseLegacyPreferencesForTesting = false;
      });

      final pictures = await DirectoryMode.store('pictures');
      await pictures.createFolder('nested', exact: true);
      await pictures.createFolder('nested/empty', exact: true);
      await pictures.write(
        'nested/photo.jpg',
        Uint8List.fromList([1, 2, 3]),
        exact: true,
      );
      final audio = await DirectoryMode.store('tts_audio');
      await audio.write('voice.wav', Uint8List.fromList([4, 5]), exact: true);
      await audio.write(
        'voice.wav.txt',
        Uint8List.fromList(utf8.encode('spoken')),
        exact: true,
      );
      final attachments = await DirectoryMode.store('attachments');
      await attachments.createFolder('chat', exact: true);
      await attachments.write(
        'chat/file.bin',
        Uint8List.fromList([6, 7]),
        exact: true,
      );

      final bytes = await BackupService.buildBackupBytesForTest();
      final archive = ZipDecoder().decodeBytes(bytes);
      expect(
        archive.files.any((file) => file.name == 'stroom_manifest.json'),
        isFalse,
      );
      expect(
        archive.files.any((file) => file.name == 'directory_manifest.json'),
        isTrue,
      );
      expect(
        archive.files.any((file) => file.name == 'pictures/nested/photo.jpg'),
        isTrue,
      );
      expect(
        archive.files.any((file) => file.name == 'tts_audio/voice.wav.txt'),
        isTrue,
      );
      expect(
        archive.files.any((file) => file.name == 'attachments/chat/file.bin'),
        isTrue,
      );
      final directoryMetadata = jsonDecode(
        utf8.decode(
          archive.files
              .singleWhere((file) => file.name == 'directory_manifest.json')
              .content as List<int>,
        ),
      ) as Map<String, dynamic>;
      final pictureFolders = (directoryMetadata['folders']
          as Map<String, dynamic>)['pictures'] as List;
      expect(pictureFolders, contains('nested/empty'));
      expect(pictureFolders, isNot(contains('nested')));

      const selected = BackupSelection(
        chatRecordsAndAttachments: true,
        settings: true,
        pictures: true,
        audio: true,
        videos: true,
        texts: true,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      await BackupService.restoreFromBytesForTest(
        bytes,
        selection: selected,
        skipPostRestoreMigration: true,
      );
      expect(await pictures.read('nested/photo.jpg'), [1, 2, 3]);
      expect(await audio.read('voice.wav.txt'), utf8.encode('spoken'));
      expect(await attachments.read('chat/file.bin'), [6, 7]);
      expect(
        (await pictures.list('nested'))
            .any((entry) => entry.path == 'nested/empty' && entry.isFolder),
        isTrue,
      );

      final text = await DirectoryMode.store('texts');
      await text.createFolder('nested', exact: true);
      await text.write(
        'nested/result.txt',
        Uint8List.fromList([9]),
        exact: true,
      );
      await WebFileStore.write(
        'background/tasks.json',
        Uint8List.fromList(
          utf8.encode(
            jsonEncode([
              {
                'downloadedFilePath':
                    'stroom-app-data:/texts/nested/result.txt',
                'outputVersion': '1:0',
                'items': [
                  {
                    'fileReference': 'texts/nested/result.txt',
                    'fileVersion': '1:0',
                  },
                  {
                    'fileReference': 'pictures/nested/photo.jpg',
                    'fileVersion': '3:0',
                  },
                ],
              },
            ]),
          ),
        ),
      );
      await BackupService.reconcileRestoredTaskOutputVersionsForTest(
        const BackupSelection(
          chatRecordsAndAttachments: false,
          settings: false,
          pictures: false,
          audio: false,
          videos: false,
          texts: true,
          tasks: true,
          ankiData: false,
          browserCookies: false,
        ),
      );
      final taskBytes = await WebFileStore.read('background/tasks.json');
      final tasks = jsonDecode(utf8.decode(taskBytes!)) as List;
      expect(
        tasks.single['items'][0]['fileVersion'],
        await text.version('nested/result.txt'),
      );
      expect(tasks.single['items'][1]['fileVersion'], '3:0');
      expect(
        tasks.single['outputVersion'],
        await text.version('nested/result.txt'),
      );

      const taskSelection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: false,
        audio: false,
        videos: false,
        texts: true,
        tasks: true,
        ankiData: false,
        browserCookies: false,
      );
      const key = 'background/tasks.json';
      addTearDown(() => WebFileStore.delete(key));
      await WebTaskSnapshots.save(
        key,
        jsonEncode([
          {
            'id': 'job',
            'type': 'ocr',
            'title': 'texts/ordinary title',
            'status': 'completed',
            'createdAt': DateTime.now().toIso8601String(),
            'steps': [],
            'downloadedFilePath': 'texts/nested/result.txt',
            'outputVersion': await text.version('nested/result.txt'),
          },
        ]),
      );
      await attachments.write(
        'chat/task.bin',
        Uint8List.fromList([6, 7]),
        exact: true,
      );
      const executionKey = 'task_flows/executions.json';
      addTearDown(() => WebFileStore.delete(executionKey));
      await WebTaskSnapshots.save(
        executionKey,
        jsonEncode([
          {
            'id': 'flow-run',
            'inputStoragePath': 'attachments/chat/task.bin',
            'inputFileVersion': 'old',
            'initialInputs': [
              {
                'ownedStoragePath': 'attachments/chat/task.bin',
                'fileVersion': 'old',
                'text': 'attachments/chat/task.bin',
              },
            ],
          },
        ]),
      );
      final taskArchive = await BackupService.buildBackupBytesForTest(
        selection: taskSelection,
      );
      final payload = ZipDecoder()
          .decodeBytes(taskArchive)
          .findFile('background/tasks.json')!;
      final archivedTask =
          (jsonDecode(utf8.decode(payload.content)) as List).single;
      expect(archivedTask['title'], 'texts/ordinary title');
      expect(
        archivedTask['downloadedFilePath'],
        'stroom-app-data:/texts/nested/result.txt',
      );
      await WebTaskSnapshots.save(executionKey, '[]');
      await attachments.delete('chat/task.bin');
      await WebTaskSnapshots.save(key, '[]');
      await text.delete('nested');
      await BackupService.restoreFromBytesForTest(
        taskArchive,
        selection: taskSelection,
        skipPostRestoreMigration: true,
      );
      final restored =
          (jsonDecode((await WebTaskSnapshots.load(key))!) as List).single;
      expect(restored['downloadedFilePath'], 'texts/nested/result.txt');
      expect(
        restored['outputVersion'],
        await text.version('nested/result.txt'),
      );
      expect(await text.read('nested/result.txt'), [9]);

      final run = (jsonDecode(
        (await WebTaskSnapshots.load(executionKey))!,
      ) as List)
          .single;
      expect(await attachments.read('chat/task.bin'), [6, 7]);
      expect(run['inputStoragePath'], 'attachments/chat/task.bin');
      expect(
        run['inputFileVersion'],
        await attachments.version('chat/task.bin'),
      );
      expect(run['initialInputs'][0]['fileVersion'], run['inputFileVersion']);

      await pictures.write('latest.jpg', Uint8List.fromList([9]), exact: true);
      await pictures.createFolder('latest-empty', exact: true);
      BackupService.skipRestoreRollbackForTesting = true;
      BackupService.beforeRestoreBinaryPublishForTesting =
          (_) => throw StateError('interrupted');
      try {
        await expectLater(
          BackupService.restoreFromBytesForTest(
            bytes,
            selection: selected,
            skipPostRestoreMigration: true,
          ),
          throwsStateError,
        );
      } finally {
        BackupService.skipRestoreRollbackForTesting = false;
        BackupService.beforeRestoreBinaryPublishForTesting = null;
      }
      expect(await pictures.scanFiles(), isNot(contains('latest.jpg')));
      // Another already-open tab must not commit over an interrupted import.
      await expectLater(
        BackupService.restoreFromBytesForTest(
          bytes,
          selection: selected,
          skipPostRestoreMigration: true,
        ),
        throwsA(isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('interrupted restore'),
        )),
      );
      await BackupService.recoverInterruptedRestores();
      expect(await pictures.read('latest.jpg'), [9]);
      expect(await attachments.read('chat/task.bin'), [6, 7]);
      expect(await attachments.read('chat/file.bin'), [6, 7]);
      expect(
        (await pictures.list()).any(
          (entry) => entry.isFolder && entry.path == 'latest-empty',
        ),
        isTrue,
      );
    },
  );
}
