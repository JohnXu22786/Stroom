import '../support/directory_fixtures.dart';

import 'package:stroom/utils/image_manifest.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/web_file_store.dart';

Uint8List _pendingTemporaryArtifactBackup({
  required String artifactExecutionId,
  String artifactBlockId = 'block',
  String snapshotBlockId = 'block',
  bool successorHasResult = true,
  bool successorResultIsMap = true,
  String cleanupStatus = 'pending',
  String successorOutcome = 'succeeded',
  bool includeTemporaryFile = false,
  bool includeTaskListLastRead = false,
}) {
  const executionId = 'execution';
  final reference =
      'stroom-app-data:/task_flow_temporary/'
      '${sha256.convert(utf8.encode(executionId))}/'
      '${sha256.convert(utf8.encode(artifactBlockId))}/speech.wav';
  final archive = Archive();
  if (includeTemporaryFile) {
    final relative = reference.substring('stroom-app-data:/'.length);
    archive.addFile(ArchiveFile('files/$relative', 3, [1, 2, 3]));
  }
  void addJson(String name, Object value) {
    final bytes = utf8.encode(jsonEncode(value));
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  addJson('manifest.json', {
    'version': 2,
    'createdAt': DateTime(2026).toIso8601String(),
    'appVersion': 'test',
    'dataParts': ['tasks'],
  });
  addJson('synthesis/tasks.json', []);
  addJson('catcatch/tasks.json', []);
  addJson('background/tasks.json', []);
  addJson('task_flows/flows.json', []);
  addJson('task_flows/executions.json', [
    {
      'id': executionId,
      'flowId': 'flow',
      'flowName': 'Flow',
      'status': 'paused',
      'createdAt': DateTime(2026).toIso8601String(),
      'inputText': 'input',
      'snapshot': {
        'flow': {
          'id': 'flow',
          'name': 'Flow',
          'description': '',
          'inputType': 'text',
          'blocks': [
            {'id': snapshotBlockId, 'typeKey': 'tts', 'params': {}},
            {'id': 'successor-block', 'typeKey': 'asr', 'params': {}},
          ],
          'createdAt': DateTime(2026).toIso8601String(),
          'updatedAt': DateTime(2026).toIso8601String(),
        },
        'models': [],
        'configs': [],
        'assistants': [],
        'chatModels': [],
      },
      'subTasks': [
        {
          'id': 'temporary-step',
          'blockTypeKey': 'tts',
          'blockLabel': 'TTS',
          'subTaskId': 'synthesis-task',
          'subTaskType': 'synthesis',
          'status': 'completed',
          'outcome': 'succeeded',
          'artifactCleanupStatus': cleanupStatus,
          'result': {
            'type': 'audio',
            'fileReference': reference,
            'temporaryArtifact': {
              'executionId': artifactExecutionId,
              'blockId': artifactBlockId,
              'reference': reference,
            },
          },
        },
        {
          'id': 'successor-step',
          'blockTypeKey': 'asr',
          'blockLabel': 'ASR',
          'subTaskId': 'recognition-task',
          'subTaskType': 'background',
          'status': 'completed',
          'outcome': successorOutcome,
          if (successorHasResult)
            'result': successorResultIsMap
                ? {'type': 'text', 'text': 'recognized'}
                : 'not-a-flow-payload',
        },
      ],
    },
  ]);
  if (includeTaskListLastRead) {
    addJson('task_state/task_list_last_read.json', {
      'lastRead': DateTime(2026).toIso8601String(),
    });
  }

  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Uint8List _archiveFileBytes(Uint8List bytes, String fileName) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final file = archive.files.singleWhere(
    (entry) => entry.isFile && entry.name == fileName,
  );
  return Uint8List.fromList(file.content as List<int>);
}

const _taskOnlyBackupSelection = BackupSelection(
  chatRecordsAndAttachments: false,
  settings: false,
  pictures: false,
  audio: false,
  videos: false,
  texts: false,
  tasks: true,
  ankiData: false,
  browserCookies: false,
);

void main() {
  useTestDirectories(widgets: true);
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'directory-mode media records validate their archived ordinary paths',
    () {
      expect(
        BackupService.hasAllMediaFilesForTest(
          dbData: {
            'image_records': [
              {
                'hash': 'directory_compatibility_hash',
                'format': 'jpg',
                'directoryPath': 'Album/photo.jpg',
              },
            ],
          },
          archiveEntries: {'pictures/Album/photo.jpg'},
          recordsKey: 'image_records',
          directory: 'pictures',
          defaultExtension: 'jpg',
        ),
        isTrue,
      );
      expect(
        BackupService.hasAllMediaFilesForTest(
          dbData: {
            'text_records': [
              {
                'hash': 'directory_compatibility_hash',
                'format': 'srt',
                'directory_path': 'Subtitles/clip.srt',
              },
            ],
          },
          archiveEntries: {'texts/Subtitles/clip.srt'},
          recordsKey: 'text_records',
          directory: 'texts',
          defaultExtension: 'txt',
        ),
        isTrue,
      );
    },
  );

  setUp(() async {
    // Disable file logging for testWidgets (FakeAsync zone doesn't support file I/O)
    AppLogService.disableFileLogging();
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });

  group('Web restore rollback journal', () {
    setUp(() {
      WebFileStore.enableTestMode();
      BackupService.beforeRestoreBinaryPublishForTesting = null;
      BackupService.skipRestoreRollbackForTesting = false;
    });

    tearDown(() {
      BackupService.beforeRestoreBinaryPublishForTesting = null;
      BackupService.skipRestoreRollbackForTesting = false;
      WebFileStore.disableTestMode();
    });

    testWidgets(
      'publication failure restores selected files and keeps other categories',
      (WidgetTester t) async {
        await WebFileStore.write(
          'task_flows/executions.json',
          Uint8List.fromList(utf8.encode('[]')),
        );
        await WebFileStore.write(
          'synthesis/tasks.json',
          Uint8List.fromList(utf8.encode('[]')),
        );
        await WebFileStore.write(
          'task_state/task_list_last_read.json',
          Uint8List.fromList(
            utf8.encode('{"lastRead":"2025-01-01T00:00:00.000"}'),
          ),
        );
        await putBytes(
          ImageManifest.library,
          'keep.jpg',
          Uint8List.fromList([7, 8, 9]),
        );
        final backupBytes = _pendingTemporaryArtifactBackup(
          artifactExecutionId: 'execution',
          includeTaskListLastRead: true,
        );
        var reachedPublicationFailure = false;
        BackupService.beforeRestoreBinaryPublishForTesting = (index) {
          if (index == 5) {
            reachedPublicationFailure = true;
            throw StateError('injected publication failure');
          }
        };

        await expectLater(
          BackupService.restoreFromBytesForTest(
            backupBytes,
            selection: _taskOnlyBackupSelection,
          ),
          throwsStateError,
        );
        expect(reachedPublicationFailure, isTrue);

        expect(
          await WebFileStore.read('task_flows/executions.json'),
          utf8.encode('[]'),
        );
        expect(
          await WebFileStore.read('synthesis/tasks.json'),
          utf8.encode('[]'),
        );
        expect(
          await WebFileStore.read('task_state/task_list_last_read.json'),
          utf8.encode('{"lastRead":"2025-01-01T00:00:00.000"}'),
        );
        expect(await WebFileStore.read('pictures/keep.jpg'), [7, 8, 9]);
        expect(
          await WebFileStore.keysWithPrefix('.stroom-restore-rollback-web-'),
          isEmpty,
        );
      },
    );

    testWidgets(
      'startup replays an interrupted journal repeatedly and preserves unselected files',
      (WidgetTester t) async {
        await WebFileStore.write(
          'task_flows/executions.json',
          Uint8List.fromList(utf8.encode('[]')),
        );
        await WebFileStore.write(
          'synthesis/tasks.json',
          Uint8List.fromList(utf8.encode('[]')),
        );
        await WebFileStore.write(
          'task_state/task_list_last_read.json',
          Uint8List.fromList(
            utf8.encode('{"lastRead":"2025-01-01T00:00:00.000"}'),
          ),
        );
        await putBytes(
          ImageManifest.library,
          'keep.jpg',
          Uint8List.fromList([7, 8, 9]),
        );
        final backupBytes = _pendingTemporaryArtifactBackup(
          artifactExecutionId: 'execution',
          includeTaskListLastRead: true,
        );
        final archivedExecutions = _archiveFileBytes(
          backupBytes,
          'task_flows/executions.json',
        );
        var reachedPublicationFailure = false;
        BackupService.skipRestoreRollbackForTesting = true;
        BackupService.beforeRestoreBinaryPublishForTesting = (index) {
          if (index == 5) {
            reachedPublicationFailure = true;
            throw StateError('simulated process interruption');
          }
        };

        await expectLater(
          BackupService.restoreFromBytesForTest(
            backupBytes,
            selection: _taskOnlyBackupSelection,
          ),
          throwsStateError,
        );
        expect(reachedPublicationFailure, isTrue);
        expect(
          await WebFileStore.read('task_flows/executions.json'),
          archivedExecutions,
        );
        expect(
          await WebFileStore.keysWithPrefix('.stroom-restore-rollback-web-'),
          isNotEmpty,
        );

        BackupService.skipRestoreRollbackForTesting = false;
        await BackupService.recoverInterruptedRestores();
        await BackupService.recoverInterruptedRestores();

        expect(
          await WebFileStore.read('task_flows/executions.json'),
          utf8.encode('[]'),
        );
        expect(
          await WebFileStore.read('synthesis/tasks.json'),
          utf8.encode('[]'),
        );
        expect(
          await WebFileStore.read('task_state/task_list_last_read.json'),
          utf8.encode('{"lastRead":"2025-01-01T00:00:00.000"}'),
        );
        expect(await WebFileStore.read('pictures/keep.jpg'), [7, 8, 9]);
        expect(
          await WebFileStore.keysWithPrefix('.stroom-restore-rollback-web-'),
          isEmpty,
        );
      },
    );
  });

  testWidgets(
    'pending temporary artifact after its successor succeeds is optional in backups',
    (WidgetTester t) async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      await BackupService.restoreFromBytesForTest(
        _pendingTemporaryArtifactBackup(artifactExecutionId: 'execution'),
        selection: _taskOnlyBackupSelection,
      );

      expect(await WebFileStore.read('task_flows/executions.json'), isNotNull);
    },
  );

  testWidgets(
    'pending temporary artifact with mismatched owner is still required in backups',
    (WidgetTester t) async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      await expectLater(
        BackupService.restoreFromBytesForTest(
          _pendingTemporaryArtifactBackup(
            artifactExecutionId: 'foreign-execution',
            includeTemporaryFile: true,
          ),
          selection: _taskOnlyBackupSelection,
        ),
        throwsA(isA<BackupValidationException>()),
      );
    },
  );

  testWidgets(
    'temporary artifact block ID must match the execution snapshot step',
    (WidgetTester t) async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      await expectLater(
        BackupService.restoreFromBytesForTest(
          _pendingTemporaryArtifactBackup(
            artifactExecutionId: 'execution',
            snapshotBlockId: 'different-block',
            includeTemporaryFile: true,
          ),
          selection: _taskOnlyBackupSelection,
        ),
        throwsA(isA<BackupValidationException>()),
      );
    },
  );

  testWidgets(
    'temporary artifact cannot be skipped for a malformed successor result',
    (WidgetTester t) async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      await expectLater(
        BackupService.restoreFromBytesForTest(
          _pendingTemporaryArtifactBackup(
            artifactExecutionId: 'execution',
            successorResultIsMap: false,
          ),
          selection: _taskOnlyBackupSelection,
        ),
        throwsA(isA<BackupValidationException>()),
      );
    },
  );

  testWidgets(
    'pending temporary artifact is required when successor result is missing',
    (WidgetTester t) async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      await expectLater(
        BackupService.restoreFromBytesForTest(
          _pendingTemporaryArtifactBackup(
            artifactExecutionId: 'execution',
            successorHasResult: false,
          ),
          selection: _taskOnlyBackupSelection,
        ),
        throwsA(isA<BackupValidationException>()),
      );
    },
  );

  testWidgets(
    'cleaned temporary artifact requires a persisted successful successor',
    (WidgetTester t) async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      await expectLater(
        BackupService.restoreFromBytesForTest(
          _pendingTemporaryArtifactBackup(
            artifactExecutionId: 'execution',
            cleanupStatus: 'cleaned',
            successorHasResult: false,
          ),
          selection: _taskOnlyBackupSelection,
        ),
        throwsA(isA<BackupValidationException>()),
      );
    },
  );

  testWidgets(
    'cleaned temporary artifact is optional after its successor is persisted',
    (WidgetTester t) async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      await BackupService.restoreFromBytesForTest(
        _pendingTemporaryArtifactBackup(
          artifactExecutionId: 'execution',
          cleanupStatus: 'cleaned',
        ),
        selection: _taskOnlyBackupSelection,
      );

      expect(await WebFileStore.read('task_flows/executions.json'), isNotNull);
    },
  );

  // ==================================================================
  // Backup creation: onProgress callback
  // ==================================================================

  group('Backup creation with onProgress callback', () {
    testWidgets('buildBackupBytesForTest calls onProgress with 0.0 and 1.0', (
      WidgetTester t,
    ) async {
      final progressValues = <double>[];
      await BackupService.buildBackupBytesForTest(
        onProgress: (p) => progressValues.add(p),
      );

      // First call should be 0.0
      expect(progressValues.first, equals(0.0));
      // Last call should be 1.0
      expect(progressValues.last, equals(1.0));
      // Should have multiple progress updates
      expect(progressValues.length, greaterThanOrEqualTo(2));
    });

    testWidgets(
      'buildBackupBytesForTest reports intermediate progress values',
      (WidgetTester t) async {
        final progressValues = <double>[];
        await BackupService.buildBackupBytesForTest(
          onProgress: (p) => progressValues.add(p),
        );

        // Should have reported progress at multiple stages
        expect(progressValues, contains(0.0));
        expect(progressValues, contains(1.0));
        // Check for intermediate values
        expect(
          progressValues.any((p) => p > 0.0 && p < 1.0),
          isTrue,
          reason: 'Should report intermediate progress values between 0 and 1',
        );
      },
    );
  });

  // ==================================================================
  // Backup creation: verify text records and text files are included
  // ==================================================================

  group('Backup creation includes text records', () {
    testWidgets('directory backup lists folders without a text index', (
      t,
    ) async {
      await TextManifest.addFolder('empty');
      final zip = ZipDecoder().decodeBytes(
        await BackupService.buildBackupBytesForTest(),
      );
      expect(zip.findFile('stroom_manifest.json'), isNull);
      final metadata = jsonDecode(
        utf8.decode(zip.findFile('directory_manifest.json')!.content),
      );
      expect(metadata['folders']['texts'], contains('empty'));
      expect(metadata, isNot(contains('text_records')));
    });

    testWidgets('text files are included in the backup archive', (
      WidgetTester t,
    ) async {
      const testContent = 'Hello, this is text file content for backup test!';
      const storageFileName = 'my file.txt';
      await putText(TextManifest.library, storageFileName, testContent);

      // Build backup bytes
      final bytes = await BackupService.buildBackupBytesForTest();
      final archive = ZipDecoder().decodeBytes(bytes);

      // Look for the text file in the texts/ directory
      String? foundFileKey;
      for (final f in archive) {
        if (f.isFile && f.name == 'texts/$storageFileName') {
          foundFileKey = f.name;
          break;
        }
      }
      expect(
        foundFileKey,
        isNotNull,
        reason:
            'Backup archive must contain texts/$storageFileName (bug: text files were excluded)',
      );
    });
  });

  // ==================================================================
  // Backup restore: verify text records and files are restored
  // ==================================================================

  group('Backup restore includes text records', () {
    testWidgets('legacy metadata alone cannot create phantom text files', (
      WidgetTester t,
    ) async {
      // Build a JSON string as it would appear in a backup
      final testJson = jsonEncode({
        'image_records': <Map<String, dynamic>>[],
        'audio_records': <Map<String, dynamic>>[],
        'video_records': <Map<String, dynamic>>[],
        'text_records': [
          {
            'id': 'txt_restore_1',
            'name': 'restored_text',
            'hash': 'restored_hash',
            'format': 'txt',
            'createdAt': DateTime.now().toIso8601String(),
            'size': 200,
            'folder': 'subfolder',
            'textLength': 200,
          },
          {
            'id': 'txt_restore_2',
            'name': 'restored_text_2',
            'hash': 'restored_hash_2',
            'format': 'txt',
            'createdAt': DateTime.now().toIso8601String(),
            'size': 300,
            'folder': '',
            'textLength': 300,
          },
        ],
        'folders': <String>['subfolder'],
      });

      // First clear the database (simulates restore starting fresh)
      await ManifestDatabase.clearAllData();

      // Restore from JSON
      await BackupService.restoreDatabaseFromJsonForTest(testJson);

      expect(await TextManifest.loadRecords(), isEmpty);
      expect(await ManifestDatabase.getAllTextRecords(), isEmpty);
    });

    testWidgets('text files are restored from texts/ directory', (
      WidgetTester t,
    ) async {
      // Build a minimal backup archive that includes a text file
      const testContent = 'Restored text content! 你好世界';
      final archive = Archive();

      // Add manifest.json
      final manifest = {
        'version': 1,
        'createdAt': DateTime.now().toIso8601String(),
        'appVersion': 'test',
      };
      archive.addFile(
        ArchiveFile(
          'manifest.json',
          utf8.encode(jsonEncode(manifest)).length,
          utf8.encode(jsonEncode(manifest)),
        ),
      );

      // Add stroom_manifest.json with a text record
      final dbData = {
        'image_records': <Map<String, dynamic>>[],
        'audio_records': <Map<String, dynamic>>[],
        'video_records': <Map<String, dynamic>>[],
        'text_records': [
          {
            'id': 'txt_restore_file',
            'name': 'restored_file',
            'hash': 'restored_hash_file',
            'format': 'txt',
            'createdAt': DateTime.now().toIso8601String(),
            'size': utf8.encode(testContent).length,
            'folder': '',
            'textLength': testContent.length,
          },
        ],
        'folders': <String>[],
      };
      archive.addFile(
        ArchiveFile(
          'stroom_manifest.json',
          utf8.encode(jsonEncode(dbData)).length,
          utf8.encode(jsonEncode(dbData)),
        ),
      );

      // Add the text file in texts/ directory
      final textFileContent = utf8.encode(testContent);
      archive.addFile(
        ArchiveFile(
          'texts/restored_hash_file.txt',
          textFileContent.length,
          textFileContent,
        ),
      );

      // Encode to bytes
      final encoded = ZipEncoder().encode(archive);
      final backupBytes = Uint8List.fromList(encoded);

      // Clear database and file store
      await ManifestDatabase.clearAllData();

      // Restore from bytes
      await BackupService.restoreFromBytesForTest(
        backupBytes,
        skipMissingCategories: true,
      );

      final textRecords = await TextManifest.loadRecords();
      expect(textRecords.single.id, 'restored_file.txt');
      expect(await TextManifest.readText('restored_hash_file.txt'), isNull);
      final restoredContent = await TextManifest.readText('restored_file.txt');
      expect(
        restoredContent,
        isNotNull,
        reason: 'Text file should be readable after restore (bug: texts/ was missing from knownDirs)',
      );
      expect(restoredContent, equals(testContent));
    });
  });

  // ==================================================================
  // Full roundtrip: backup → clear → restore → verify
  // ==================================================================

  group('Full directory backup/restore', () {
    for (final files in [
      {'my note.txt': 'hello'},
      {'中文一.txt': '第一行\n第二行', '中文二.md': '# 标题', '空白.txt': ''},
    ]) {
      testWidgets('restores exact names and contents for ${files.keys}', (
        t,
      ) async {
        for (final entry in files.entries) {
          await putText(TextManifest.library, entry.key, entry.value);
        }
        final bytes = await BackupService.buildBackupBytesForTest();
        for (final path in files.keys) {
          await TextManifest.library.delete(path);
        }
        expect(await TextManifest.loadRecords(), isEmpty);
        await BackupService.restoreFromBytesForTest(
          bytes,
          skipMissingCategories: true,
          skipPostRestoreMigration: true,
        );
        expect(
          (await TextManifest.loadRecords()).map((e) => e.id),
          unorderedEquals(files.keys),
        );
        for (final entry in files.entries) {
          expect(await TextManifest.readText(entry.key), entry.value);
        }
      });
    }
    testWidgets('empty trees have no synthetic media entries', (t) async {
      final zip = ZipDecoder().decodeBytes(
        await BackupService.buildBackupBytesForTest(),
      );
      expect(zip.findFile('directory_manifest.json'), isNotNull);
      expect(zip.files.where((f) => f.name.startsWith('texts/')), isEmpty);
    });

    testWidgets('restore with no text records in backup does not crash', (
      WidgetTester t,
    ) async {
      // Build a minimal backup with empty text_records
      final testJson = jsonEncode({
        'image_records': <Map<String, dynamic>>[],
        'audio_records': <Map<String, dynamic>>[],
        'video_records': <Map<String, dynamic>>[],
        'text_records': <Map<String, dynamic>>[],
        'folders': <String>[],
      });

      await ManifestDatabase.clearAllData();
      await BackupService.restoreDatabaseFromJsonForTest(testJson);

      final records = await ManifestDatabase.getAllTextRecords();
      expect(
        records,
        isEmpty,
        reason: 'Restoring empty text_records must not crash',
      );
    });
  });

  // ==================================================================
  // Background archive encoding (anti-freeze fix)
  // ==================================================================

  group('Backup service progress reporting and ZIP validity', () {
    testWidgets(
      'buildBackupBytesForTest calls onProgress with proper progression',
      (WidgetTester t) async {
        await putBytes(ImageManifest.library, 'test.jpg', Uint8List(100));
        await putText(TextManifest.library, 'test.txt', 'text');
        final progressValues = <double>[];
        await BackupService.buildBackupBytesForTest(
          onProgress: (p) => progressValues.add(p),
        );

        // Verify progress is reported in order
        expect(progressValues.first, equals(0.0));
        expect(progressValues.last, equals(1.0));
        // Should have at least the expected milestone progress calls
        expect(progressValues.length, greaterThanOrEqualTo(2));

        // Verify values are monotonically non-decreasing
        for (var i = 1; i < progressValues.length; i++) {
          expect(
            progressValues[i],
            greaterThanOrEqualTo(progressValues[i - 1]),
            reason: 'Progress values must be monotonically non-decreasing',
          );
        }
      },
    );

    testWidgets('background encoding produces valid zip archive', (
      WidgetTester t,
    ) async {
      final bytes = await BackupService.buildBackupBytesForTest();
      expect(bytes, isNotNull);
      expect(bytes.length, greaterThan(0));

      // Decode and verify it's a valid zip
      final archive = ZipDecoder().decodeBytes(bytes);
      expect(archive, isNotNull);

      // Should contain both archive and directory metadata
      final fileNames = archive.files
          .where((f) => f.isFile)
          .map((f) => f.name)
          .toSet();
      expect(fileNames, contains('manifest.json'));
      expect(fileNames, contains('directory_manifest.json'));

      // Verify manifest.json content
      Uint8List? manifestData;
      for (final f in archive) {
        if (f.isFile && f.name == 'manifest.json') {
          manifestData = Uint8List.fromList(f.content as List<int>);
          break;
        }
      }
      expect(manifestData, isNotNull);

      final manifest = jsonDecode(utf8.decode(manifestData!));
      expect(manifest, isA<Map<String, dynamic>>());
      expect((manifest as Map<String, dynamic>)['version'], equals(3));
    });
  });
}
