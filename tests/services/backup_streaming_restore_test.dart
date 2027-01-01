// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/backup_service_shared.dart';
import 'package:stroom/services/browser_profile_service.dart';
import 'package:stroom/services/data_migration_service.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/startup_data_validation_unavailable.dart';
import 'package:stroom/services/startup_preferences.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:stroom/task_flow/services/flow_temporary_artifact_storage.dart';
import 'package:stroom/utils/web_file_store.dart';
import 'package:stroom/utils/directory_store.dart';

class _RestoreTestPathProvider extends PathProviderPlatform {
  _RestoreTestPathProvider(this.root);

  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => root;

  @override
  Future<String> getTemporaryPath() async => root;
}

/// 流式恢复（restoreBackup）回归测试。
///
/// 背景：手动导入恢复走 restoreBackup，旧实现 `File(zipPath).readAsBytes()`
/// 把整个备份包读进内存后再解压到 fileMap —— 含大视频的备份（数百 MB）
/// 会直接 OOM。新实现流式读取：只解析中央目录 + 按条目分块解压落盘，
/// 峰值内存 O(块大小)，与旧自动备份的流式创建对称。
///
/// 这里直接以真实文件为输入验证 restoreBackup（dart:io 文件读写），
/// 写入侧走 WebFileStore 测试模式（与 _restoreFromBytes 测试一致）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String workDir;
  late PathProviderPlatform previousPathProvider;

  setUp(() async {
    AppLogService.disableFileLogging();
    WebFileStore.disableTestMode();
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    await ManifestDatabase.clearAllData();
    workDir =
        (await Directory.systemTemp.createTemp('backup_stream_restore_')).path;
    previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _RestoreTestPathProvider(workDir);
    AppStorage.resetCache();
  });

  tearDown(() async {
    DirectoryMode.unified = false;
    DirectoryMode.enabled = false;
    BackupService.debugLegacyRestoreSnapshotForTesting = null;
    PathProviderPlatform.instance = previousPathProvider;
    AppStorage.resetCache();
    final dir = Directory(workDir);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  });

  Future<Uint8List?> readBackupFile(String subDir, String fileName) async {
    final path = subDir.isEmpty
        ? p.join(workDir, fileName)
        : p.join(workDir, subDir, fileName);
    final file = File(path);
    if (await file.exists()) return file.readAsBytes();
    return WebFileStore.read('$subDir/$fileName');
  }

  Future<void> writeBackupFile(
    String subDir,
    String fileName,
    Uint8List bytes,
  ) async {
    final path = subDir.isEmpty
        ? p.join(workDir, fileName)
        : p.join(workDir, subDir, fileName);
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  test('rollback cookie restoration replaces the selected snapshot exactly',
      () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final snapshotCookies = [
      {
        'domain': 'snapshot.example',
        'name': 'session',
        'value': 'before-restore',
        'path': '/',
      },
    ];
    await WebFileStore.write(
      '/browser_cookies.json',
      Uint8List.fromList(utf8.encode('{malformed cookie data')),
    );
    final snapshot =
        Uint8List.fromList(utf8.encode(jsonEncode(snapshotCookies)));

    await BackupService.restoreBrowserCookiesSnapshotForTest(
      snapshot,
      replaceExisting: true,
    );

    final restored = jsonDecode(
      utf8.decode((await WebFileStore.read('/browser_cookies.json'))!),
    ) as List;
    expect(restored, snapshotCookies);
  });

  /// 把一个内存 Archive 编码为磁盘上的 zip 文件，返回其路径。
  Future<String> writeArchive(Archive archive, String name) async {
    final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final path = '$workDir/$name';
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  /// 构造 v2 格式的最小合法备份归档（manifest + stroom_manifest）。
  Archive buildV2Archive({
    List<Map<String, dynamic>> imageRecords = const [],
    List<Map<String, dynamic>> audioRecords = const [],
    List<Map<String, dynamic>> videoRecords = const [],
    List<Map<String, dynamic>> textRecords = const [],
    List<String> imageFolders = const [],
    List<String> audioFolders = const [],
    List<String> videoFolders = const [],
    List<String> textFolders = const [],
    Map<String, Uint8List> files = const {},
    List<String>? dataParts,
    Map<String, dynamic> manifestOverrides = const {},
    int version = 2,
  }) {
    final archive = Archive();
    final manifestData = <String, dynamic>{
      'version': version,
      'createdAt': DateTime.now().toIso8601String(),
      'appVersion': 'test',
    };
    if (dataParts != null) manifestData['dataParts'] = dataParts;
    manifestData.addAll(manifestOverrides);
    final manifest = utf8.encode(jsonEncode(manifestData));
    archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
    final dbData = {
      'image_records': imageRecords,
      'audio_records': audioRecords,
      'video_records': videoRecords,
      'text_records': textRecords,
      'folders': <String>[],
      ManifestTables.textFolders: textFolders,
      ManifestTables.audioFolders: audioFolders,
      ManifestTables.imageFolders: imageFolders,
      ManifestTables.videoFolders: videoFolders,
    };
    final databaseManifest = utf8.encode(jsonEncode(dbData));
    archive.addFile(
      ArchiveFile(
        'stroom_manifest.json',
        databaseManifest.length,
        databaseManifest,
      ),
    );
    for (final entry in files.entries) {
      archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    return archive;
  }

  test('unreadable Anki database fails backup and cannot overwrite live data',
      () async {
    WebFileStore.disableTestMode();
    final previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _RestoreTestPathProvider(workDir);
    AppStorage.resetCache();
    addTearDown(() {
      PathProviderPlatform.instance = previousPathProvider;
      AppStorage.resetCache();
    });
    final database = File('$workDir/collection.anki2');
    await database.writeAsBytes([1, 2, 3]);
    if (Platform.isWindows) {
      await database.delete();
    } else {
      final chmod = await Process.run('chmod', ['000', database.path]);
      expect(chmod.exitCode, 0);
      addTearDown(() => Process.run('chmod', ['600', database.path]));
    }
    final archive = Archive();
    const ankiOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: true,
      browserCookies: false,
    );
    await expectLater(
      addTaskFileToArchive(
        archive,
        'anki/collection.anki2',
        database.path,
        required: true,
      ),
      throwsA(isA<FileSystemException>()),
    );
    if (!Platform.isWindows) {
      await expectLater(
        BackupService.buildBackupBytesForTest(selection: ankiOnly),
        throwsA(isA<FileSystemException>()),
      );
    }
    expect(
      archive.files.where((file) => file.name == 'anki/collection.anki2'),
      isEmpty,
    );

    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final testModeArchive = Archive();
    await expectLater(
      addTaskFileToArchive(
        testModeArchive,
        'anki/collection.anki2',
        database.path,
        required: true,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(testModeArchive.files, isEmpty);

    final existingDatabase = Uint8List.fromList([9, 8, 7]);
    await WebFileStore.write('/collection.anki2', existingDatabase);
    final backupWithoutAnki = Uint8List.fromList(
      ZipEncoder().encode(buildV2Archive(dataParts: [])),
    );
    await expectLater(
      BackupService.restoreFromBytesForTest(
        backupWithoutAnki,
        selection: ankiOnly,
      ),
      throwsA(isA<BackupValidationException>()),
    );
    expect(await WebFileStore.read('/collection.anki2'), existingDatabase);
  });

  test(
    'no-media restore removes unavailable task-flow file references',
    () async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: true,
        ankiData: false,
        browserCookies: false,
        includeMediaFiles: false,
      );
      final execution = {
        'id': 'missing-media-execution',
        'flowId': 'flow',
        'flowName': 'Flow',
        'status': 'paused',
        'createdAt': DateTime(2026).toIso8601String(),
        'inputText': 'stroom-app-data:/attachments/input.wav',
        'inputStoragePath': 'stroom-app-data:/attachments/input.wav',
        'subTasks': [
          {
            'blockTypeKey': 'audio',
            'blockLabel': 'Audio',
            'subTaskId': 'audio-step',
            'subTaskType': 'audio',
            'result': {
              'type': 'audio',
              'text': '',
              'fileReference':
                  'stroom-app-data:/task_flow_temporary/execution/block/output.wav',
              'temporaryArtifact': {
                'executionId': 'missing-media-execution',
                'blockId': 'block',
                'reference':
                    'stroom-app-data:/task_flow_temporary/execution/block/output.wav',
              },
            },
          },
        ],
      };
      final files = {
        'synthesis/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'catcatch/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'background/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/flows.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/executions.json':
            Uint8List.fromList(utf8.encode(jsonEncode([execution]))),
      };
      final archive = buildV2Archive(
        dataParts: [DataParts.tasks],
        files: files,
        manifestOverrides: {
          'fileInventoryVersion': 1,
          'includeMediaFiles': false,
          'fileInventories': {DataParts.tasks: <Map<String, dynamic>>[]},
        },
      );
      final zipPath =
          await writeArchive(archive, 'task_flow_without_media.zip');

      await BackupService.restoreBackup(zipPath, selection: selection);

      final restored = jsonDecode(
        utf8.decode((await WebFileStore.read('task_flows/executions.json'))!),
      ) as List;
      final restoredExecution = restored.single as Map;
      expect(restoredExecution['inputStoragePath'], isNull);
      expect(restoredExecution['inputText'], isNull);
      final result =
          (restoredExecution['subTasks'] as List).single['result'] as Map;
      expect(result['fileReference'], isNull);
      expect(result['temporaryArtifact'], isNull);
    },
  );

  test(
    'restore removes artifacts for replaced executions before restoring archived outputs',
    () async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      const selection = BackupSelection(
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
      const executionId = 'replaced-execution';
      final staleArtifact = await FlowTemporaryArtifactStorage.writeBytes(
        executionId: executionId,
        blockId: 'old-block',
        fileName: 'stale.wav',
        bytes: Uint8List.fromList([1]),
      );
      final restoredArtifact = await FlowTemporaryArtifactStorage.writeBytes(
        executionId: executionId,
        blockId: 'restored-block',
        fileName: 'restored.wav',
        bytes: Uint8List.fromList([2]),
      );
      await FlowTemporaryArtifactStorage.deleteExecution(executionId);
      await FlowTemporaryArtifactStorage.writeBytes(
        executionId: executionId,
        blockId: 'old-block',
        fileName: 'stale.wav',
        bytes: Uint8List.fromList([1]),
      );
      await WebFileStore.write(
        'task_flows/executions.json',
        Uint8List.fromList(
          utf8.encode(
            jsonEncode([
              {
                'id': executionId,
                'flowId': 'old-flow',
                'flowName': 'Old flow',
                'status': 'completed',
                'createdAt': DateTime(2026).toIso8601String(),
              },
            ]),
          ),
        ),
      );

      final files = {
        'synthesis/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'catcatch/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'background/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/flows.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/executions.json': Uint8List.fromList(
          utf8.encode(
            jsonEncode([
              {
                'id': executionId,
                'flowId': 'restored-flow',
                'flowName': 'Restored flow',
                'status': 'completed',
                'createdAt': DateTime(2026).toIso8601String(),
              },
            ]),
          ),
        ),
        restoredArtifact: Uint8List.fromList([2]),
      };
      final archive = buildV2Archive(
        dataParts: [DataParts.tasks],
        files: files,
        manifestOverrides: {
          'fileInventoryVersion': 1,
          'includeMediaFiles': true,
          'fileInventories': {
            DataParts.tasks: [
              for (final entry in files.entries)
                if (entry.key.startsWith('task_flow_temporary/'))
                  {'path': entry.key, 'size': entry.value.length},
            ],
          },
        },
      );
      final zipPath = await writeArchive(
        archive,
        'replace_task_flow_inventory.zip',
      );

      await BackupService.restoreBackup(zipPath, selection: selection);

      expect(await WebFileStore.read(staleArtifact), isNull);
      expect(await WebFileStore.read(restoredArtifact), [2]);
    },
  );

  test(
    'restore preserves temporary artifacts when the execution inventory is untouched',
    () async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      const selection = BackupSelection(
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
      const executionId = 'untouched-execution';
      final artifact = await FlowTemporaryArtifactStorage.writeBytes(
        executionId: executionId,
        blockId: 'block',
        fileName: 'voice.wav',
        bytes: Uint8List.fromList([9]),
      );
      await WebFileStore.write(
        'task_flows/executions.json',
        Uint8List.fromList(
          utf8.encode(
            jsonEncode([
              {
                'id': executionId,
                'flowId': 'existing-flow',
                'flowName': 'Existing flow',
                'status': 'completed',
                'createdAt': DateTime(2026).toIso8601String(),
              },
            ]),
          ),
        ),
      );

      final archive = buildV2Archive(
        files: {
          'task_flows/flows.json': Uint8List.fromList(
            utf8.encode(
              jsonEncode([
                {
                  'id': 'restored-flow',
                  'name': 'Restored flow',
                  'description': '',
                  'inputType': 'text',
                  'blocks': <Object>[],
                  'createdAt': DateTime(2026).toIso8601String(),
                  'updatedAt': DateTime(2026).toIso8601String(),
                },
              ]),
            ),
          ),
        },
      );
      final zipPath = await writeArchive(
        archive,
        'replace_task_flow_definitions.zip',
      );

      await BackupService.restoreBackup(
        zipPath,
        selection: selection,
        skipMissingCategories: true,
      );

      expect(await WebFileStore.read(artifact), [9]);
      expect(await WebFileStore.read('task_flows/executions.json'), isNotNull);
    },
  );

  test(
    'restore cleans replaced execution artifacts when media files are excluded',
    () async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);

      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: true,
        ankiData: false,
        browserCookies: false,
        includeMediaFiles: false,
      );
      const executionId = 'replaced-without-media';
      final artifact = await FlowTemporaryArtifactStorage.writeBytes(
        executionId: executionId,
        blockId: 'block',
        fileName: 'voice.wav',
        bytes: Uint8List.fromList([9]),
      );
      await WebFileStore.write(
        'task_flows/executions.json',
        Uint8List.fromList(
          utf8.encode(
            jsonEncode([
              {
                'id': executionId,
                'flowId': 'old-flow',
                'flowName': 'Old flow',
                'status': 'completed',
                'createdAt': DateTime(2026).toIso8601String(),
              },
            ]),
          ),
        ),
      );

      final files = {
        'synthesis/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'catcatch/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'background/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/flows.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/executions.json': Uint8List.fromList(utf8.encode('[]')),
      };
      final archive = buildV2Archive(
        dataParts: [DataParts.tasks],
        files: files,
        manifestOverrides: {
          'fileInventoryVersion': 1,
          'includeMediaFiles': false,
          'fileInventories': {DataParts.tasks: <Map<String, dynamic>>[]},
        },
      );
      final zipPath = await writeArchive(
        archive,
        'replace_task_flow_inventory_without_media.zip',
      );

      await BackupService.restoreBackup(zipPath, selection: selection);

      expect(await WebFileStore.read(artifact), isNull);
    },
  );

  test(
    'failed restore without media preserves artifacts from the old execution inventory',
    () async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);
      addTearDown(() {
        BackupService.beforeRestoreBinaryPublishForTesting = null;
      });

      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: true,
        ankiData: false,
        browserCookies: false,
        includeMediaFiles: false,
      );
      const executionId = 'rolled-back-execution';
      final artifact = await FlowTemporaryArtifactStorage.writeBytes(
        executionId: executionId,
        blockId: 'block',
        fileName: 'voice.wav',
        bytes: Uint8List.fromList([7]),
      );
      final oldExecution = {
        'id': executionId,
        'flowId': 'old-flow',
        'flowName': 'Old flow',
        'status': 'completed',
        'createdAt': DateTime(2026).toIso8601String(),
      };
      await WebFileStore.write(
        'task_flows/executions.json',
        Uint8List.fromList(
          utf8.encode(jsonEncode([oldExecution])),
        ),
      );

      final files = {
        'synthesis/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'catcatch/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'background/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/flows.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/executions.json': Uint8List.fromList(
          utf8.encode(jsonEncode([oldExecution])),
        ),
        'task_state/task_list_last_read.json':
            Uint8List.fromList(utf8.encode('{}')),
      };
      final archive = buildV2Archive(
        dataParts: [DataParts.tasks],
        files: files,
        manifestOverrides: {
          'fileInventoryVersion': 1,
          'includeMediaFiles': false,
          'fileInventories': {
            DataParts.tasks: [
              {
                'path': 'task_state/task_list_last_read.json',
                'size': files['task_state/task_list_last_read.json']!.length,
              },
            ],
          },
        },
      );
      final zipPath = await writeArchive(
        archive,
        'failed_task_flow_inventory_without_media.zip',
      );
      BackupService.beforeRestoreBinaryPublishForTesting = (index) {
        if (index == files.length - 1) {
          BackupService.beforeRestoreBinaryPublishForTesting = null;
          throw StateError('injected restore publish failure');
        }
      };

      await expectLater(
        BackupService.restoreBackup(zipPath, selection: selection),
        throwsA(isA<StateError>()),
      );

      expect(await WebFileStore.read(artifact), [7]);
      final restoredExecutions = jsonDecode(
        utf8.decode((await WebFileStore.read('task_flows/executions.json'))!),
      ) as List;
      expect(restoredExecutions.single['id'], executionId);
    },
  );

  test(
    'no-media restore reports a failure to clean replaced temporary artifacts',
    () async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);
      addTearDown(() {
        FlowTemporaryArtifactStorage.beforeDeleteExecutionForTesting = null;
      });

      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: true,
        ankiData: false,
        browserCookies: false,
        includeMediaFiles: false,
      );
      const oldExecutionId = 'cleanup-failure-old-execution';
      final oldArtifact = await FlowTemporaryArtifactStorage.writeBytes(
        executionId: oldExecutionId,
        blockId: 'block',
        fileName: 'voice.wav',
        bytes: Uint8List.fromList([9]),
      );
      await WebFileStore.write(
        'task_flows/executions.json',
        Uint8List.fromList(
          utf8.encode(
            jsonEncode([
              {
                'id': oldExecutionId,
                'flowId': 'old-flow',
                'flowName': 'Old flow',
                'status': 'completed',
                'createdAt': DateTime(2026).toIso8601String(),
              },
            ]),
          ),
        ),
      );

      final files = {
        'synthesis/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'catcatch/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'background/tasks.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/flows.json': Uint8List.fromList(utf8.encode('[]')),
        'task_flows/executions.json': Uint8List.fromList(
          utf8.encode(
            jsonEncode([
              {
                'id': 'replacement-execution',
                'flowId': 'new-flow',
                'flowName': 'New flow',
                'status': 'completed',
                'createdAt': DateTime(2026).toIso8601String(),
              },
            ]),
          ),
        ),
      };
      final archive = buildV2Archive(
        dataParts: [DataParts.tasks],
        files: files,
        manifestOverrides: {
          'fileInventoryVersion': 1,
          'includeMediaFiles': false,
          'fileInventories': {DataParts.tasks: <Map<String, dynamic>>[]},
        },
      );
      final zipPath = await writeArchive(
        archive,
        'task_flow_cleanup_failure_without_media.zip',
      );
      FlowTemporaryArtifactStorage.beforeDeleteExecutionForTesting =
          (_) async => throw StateError('injected artifact cleanup failure');

      await expectLater(
        BackupService.restoreBackup(zipPath, selection: selection),
        throwsA(isA<StateError>()),
      );

      expect(await WebFileStore.read(oldArtifact), [9]);
      final restoredExecutions = jsonDecode(
        utf8.decode((await WebFileStore.read('task_flows/executions.json'))!),
      ) as List;
      expect(restoredExecutions.single['id'], 'replacement-execution');
    },
  );

  // ==================================================================
  // store 模式大文件：流式恢复逐字节一致（主回归）
  // ==================================================================

  test(
    'restoreBackup roundtrips a large store-mode backup byte-identical',
    () async {
      final rng = Random(42);
      final largeSize = 12 * 1024 * 1024; // 覆盖 64KB 分块与多块累积
      final largeData = Uint8List(largeSize);
      for (var i = 0; i < largeSize; i++) {
        largeData[i] = rng.nextInt(256);
      }
      final srcPath = '$workDir/video.mp4';
      await File(srcPath).writeAsBytes(largeData, flush: true);
      final textPath = '$workDir/note.txt';
      await File(textPath).writeAsBytes(utf8.encode('hello 中文'), flush: true);

      final zipPath = '$workDir/backup.zip';
      BackupService.createBackupStreamingSyncForTest(
        jsonFiles: {
          'manifest.json': '{"version":2}',
          'settings.json': '{"darkMode":true}',
        },
        memoryFiles: {
          // 注意：conversations 在应用内以 JSON 字符串形式存储
          'chat_data.json': Uint8List.fromList(
            utf8.encode('{"conversations":"[]"}'),
          ),
        },
        diskFiles: [
          ['videos/big.mp4', srcPath],
          ['texts/note.txt', textPath],
        ],
        outputPath: zipPath,
      );

      // 恢复（勾选全量）
      final progress = <double>[];
      await BackupService.restoreBackup(zipPath, onProgress: progress.add);

      // 进度：0.0 开始、1.0 结束
      expect(progress.first, equals(0.0));
      expect(progress.last, equals(1.0));

      // 大视频逐字节一致（store 模式流式恢复损坏回归）
      expect(await File('$workDir/videos/big.mp4').exists(), isTrue);
      expect(await AppStorage.directory, workDir);
      final restored = await readBackupFile('videos', 'big.mp4');
      expect(restored, isNotNull, reason: '大文件必须被恢复出来');
      expect(restored!.length, equals(largeSize));
      expect(restored, equals(largeData), reason: '流式恢复必须逐字节还原大文件');

      // 文本文件
      final restoredText = await readBackupFile('texts', 'note.txt');
      expect(utf8.decode(restoredText!), equals('hello 中文'));

      // 设置类 preferences 从 settings.json 恢复
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool('darkMode'),
        isTrue,
        reason: 'settings.json 必须在流式恢复中合并进 SharedPreferences',
      );
    },
  );

  test(
    'restoreBackup keeps selected data unchanged when a later binary entry write fails',
    () async {
      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: true,
        pictures: true,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      final originalFile = Uint8List.fromList(utf8.encode('existing image'));
      await writeBackupFile('pictures', 'existing.jpg', originalFile);
      await ManifestDatabase.insertImageRecord({
        'id': 'existing',
        'name': 'existing',
        'hash': 'existing',
        'format': 'jpg',
        'created_at': DateTime(2026).millisecondsSinceEpoch,
        'size': originalFile.length,
        'folder': '',
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('darkMode', true);

      final archive = buildV2Archive(
        files: {
          'pictures/first.jpg': Uint8List.fromList([1]),
          'pictures/later.jpg': Uint8List.fromList([2]),
        },
      );
      final settings = utf8.encode(jsonEncode({'darkMode': false}));
      archive.addFile(ArchiveFile('settings.json', settings.length, settings));
      final zipPath = await writeArchive(archive, 'write_failure.zip');

      BackupService.beforeRestoreBinaryPublishForTesting = (entryIndex) {
        if (entryIndex == 1) {
          throw StateError('injected restore publish failure');
        }
      };
      addTearDown(() {
        BackupService.beforeRestoreBinaryPublishForTesting = null;
      });

      await expectLater(
        BackupService.restoreBackup(zipPath, selection: selection),
        throwsA(isA<StateError>()),
      );

      expect(await readBackupFile('pictures', 'existing.jpg'), originalFile);
      expect(await readBackupFile('pictures', 'first.jpg'), isNull);
      expect(await readBackupFile('pictures', 'later.jpg'), isNull);
      final records = await ManifestDatabase.getAllImageRecords();
      expect(records, hasLength(1));
      expect(records.single['id'], 'existing');
      expect(prefs.getBool('darkMode'), isTrue);
    },
  );

  test(
    'restoreBackup bounds a failed rollback and retains its recovery archive',
    () async {
      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: true,
        pictures: true,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      await writeBackupFile(
        'pictures',
        'existing.jpg',
        Uint8List.fromList(utf8.encode('existing image')),
      );

      final archive = buildV2Archive(
        files: {
          'pictures/incoming.jpg': Uint8List.fromList([1])
        },
      );
      final settings = utf8.encode(jsonEncode({'darkMode': false}));
      archive.addFile(ArchiveFile('settings.json', settings.length, settings));
      final zipPath = await writeArchive(archive, 'rollback_failure.zip');

      String? retainedArchivePath;
      addTearDown(() async {
        final path = retainedArchivePath;
        if (path != null) {
          final separator = path.lastIndexOf(Platform.pathSeparator);
          if (separator >= 0) {
            final rollbackDirectory = Directory(path.substring(0, separator));
            if (await rollbackDirectory.exists()) {
              await rollbackDirectory.delete(recursive: true);
            }
          }
        }
      });

      var publishAttempts = 0;
      BackupService.beforeRestoreBinaryPublishForTesting = (_) {
        publishAttempts++;
        throw StateError(
          publishAttempts == 1
              ? 'injected primary restore failure'
              : 'injected recovery restore failure',
        );
      };
      addTearDown(() {
        BackupService.beforeRestoreBinaryPublishForTesting = null;
      });

      late StateError failure;
      try {
        await BackupService.restoreBackup(zipPath, selection: selection);
        fail('restoreBackup should report the failed restore and rollback');
      } on StateError catch (error) {
        failure = error;
      }

      expect(
        publishAttempts,
        2,
        reason: 'only one rollback restore is allowed',
      );
      expect(failure.message, contains('injected primary restore failure'));
      expect(failure.message, contains('injected recovery restore failure'));
      final archivePath = RegExp(
        r'The recovery archive is retained at (.+)\.',
      ).firstMatch(failure.message)?.group(1);
      expect(archivePath, isNotNull);
      retainedArchivePath = archivePath!;
      expect(await File(retainedArchivePath).exists(), isTrue);
    },
  );

  test('startup restores an interrupted file restore from its durable snapshot',
      () async {
    final previousLegacyStartupPreferenceMode =
        StartupPreferences.debugUseLegacyPreferencesForTesting;
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    addTearDown(() {
      StartupPreferences.debugUseLegacyPreferencesForTesting =
          previousLegacyStartupPreferenceMode;
    });
    WebFileStore.disableTestMode();
    final previousPathProvider = PathProviderPlatform.instance;
    final appDir = '$workDir/restore_app_data';
    PathProviderPlatform.instance = _RestoreTestPathProvider(appDir);
    AppStorage.resetCache();
    addTearDown(() {
      PathProviderPlatform.instance = previousPathProvider;
      AppStorage.resetCache();
    });
    await Directory(appDir).create(recursive: true);
    await Directory('$appDir/pictures').create(recursive: true);
    await File('$appDir/pictures/old.jpg').writeAsBytes([1, 2, 3]);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('darkMode', true);

    const selection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: true,
      pictures: true,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: true,
      browserCookies: false,
    );
    final snapshotPath = '$workDir/pre-restore.zip';
    await BackupService.createBackup(
      outputPath: snapshotPath,
      selection: selection,
      useStartupPreferenceAdapter: true,
    );
    final recoveryDirectory = Directory(
      '$appDir/.stroom-restore-rollback-test',
    );
    await recoveryDirectory.create();
    await File(snapshotPath).copy('${recoveryDirectory.path}/pre-restore.zip');
    final marker = File('${recoveryDirectory.path}/restore-in-progress');
    final validMarker = {
      'version': 2,
      'useStartupPreferenceAdapter': true,
      'selection': {
        'chatRecordsAndAttachments': false,
        'settings': true,
        'pictures': true,
        'audio': false,
        'videos': false,
        'texts': false,
        'tasks': false,
        'ankiData': true,
        'browserCookies': false,
        'includeMediaFiles': true,
      },
      'snapshotSelection': {
        'chatRecordsAndAttachments': false,
        'settings': true,
        'pictures': true,
        'audio': false,
        'videos': false,
        'texts': false,
        'tasks': false,
        'ankiData': false,
        'browserCookies': false,
        'includeMediaFiles': true,
      },
    };
    await marker.writeAsString(
      jsonEncode({...validMarker, 'unexpected': true}),
      flush: true,
    );
    await File('$appDir/pictures/old.jpg').writeAsBytes([9]);
    await File('$appDir/pictures/new.jpg').writeAsBytes([8]);
    await File('$appDir/collection.anki2').writeAsBytes([12]);
    await prefs.setBool('darkMode', false);

    await expectLater(
      BackupService.recoverInterruptedRestores(),
      throwsA(isA<FormatException>()),
    );
    await marker.writeAsString('{"version":1}', flush: true);
    await expectLater(
      BackupService.recoverInterruptedRestores(),
      throwsA(isA<FormatException>()),
    );
    expect(await File('$appDir/pictures/old.jpg').readAsBytes(), [9]);
    expect(await File('$appDir/pictures/new.jpg').readAsBytes(), [8]);
    expect(await File('$appDir/collection.anki2').exists(), isTrue);
    expect(await recoveryDirectory.exists(), isTrue);

    await marker.writeAsString(jsonEncode(validMarker), flush: true);
    await BackupService.recoverInterruptedRestores();

    expect(await File('$appDir/pictures/old.jpg').readAsBytes(), [1, 2, 3]);
    expect(await File('$appDir/pictures/new.jpg').exists(), isFalse);
    expect(await File('$appDir/collection.anki2').exists(), isFalse);
    expect(prefs.getBool('darkMode'), isTrue);
    expect(await recoveryDirectory.exists(), isFalse);

    final legacyRecoveryDirectory = Directory(
      '$appDir/.stroom-restore-rollback-legacy',
    );
    await legacyRecoveryDirectory.create();
    await File(snapshotPath).copy(
      '${legacyRecoveryDirectory.path}/pre-restore.zip',
    );
    await File('${legacyRecoveryDirectory.path}/restore-in-progress')
        .writeAsString('startup-preferences', flush: true);
    await File('$appDir/pictures/old.jpg').writeAsBytes([10]);
    await File('$appDir/pictures/new.jpg').writeAsBytes([11]);
    await prefs.setBool('darkMode', false);

    await BackupService.recoverInterruptedRestores();

    expect(await File('$appDir/pictures/old.jpg').readAsBytes(), [1, 2, 3]);
    expect(await File('$appDir/pictures/new.jpg').exists(), isFalse);
    expect(prefs.getBool('darkMode'), isTrue);
    expect(await legacyRecoveryDirectory.exists(), isFalse);

    final missingPreferenceSnapshot = await writeArchive(
      buildV2Archive(dataParts: [DataParts.settings]),
      'missing-startup-preferences.zip',
    );
    final missingPreferenceRecoveryDirectory = Directory(
      '$appDir/.stroom-restore-rollback-missing-preferences',
    );
    await missingPreferenceRecoveryDirectory.create();
    await File(missingPreferenceSnapshot).copy(
      '${missingPreferenceRecoveryDirectory.path}/pre-restore.zip',
    );
    await File(
      '${missingPreferenceRecoveryDirectory.path}/restore-in-progress',
    ).writeAsString(
      jsonEncode({
        'version': 2,
        'useStartupPreferenceAdapter': true,
        'selection': {
          'chatRecordsAndAttachments': false,
          'settings': true,
          'pictures': false,
          'audio': false,
          'videos': false,
          'texts': false,
          'tasks': false,
          'ankiData': false,
          'browserCookies': false,
          'includeMediaFiles': true,
        },
        'snapshotSelection': {
          'chatRecordsAndAttachments': false,
          'settings': true,
          'pictures': false,
          'audio': false,
          'videos': false,
          'texts': false,
          'tasks': false,
          'ankiData': false,
          'browserCookies': false,
          'includeMediaFiles': true,
        },
      }),
      flush: true,
    );
    await prefs.setBool('darkMode', false);

    await BackupService.recoverInterruptedRestores();

    expect(prefs.getBool('darkMode'), isNull);
    expect(await missingPreferenceRecoveryDirectory.exists(), isFalse);

    final structuredOnlySnapshot = await writeArchive(
      buildV2Archive(
        imageRecords: [
          {
            'id': 'structured-only-image',
            'name': 'structured-only-image',
            'hash': 'structured-only-image',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
        ],
        dataParts: [DataParts.pictures],
        manifestOverrides: const {'includeMediaFiles': false},
      ),
      'structured-only-media.zip',
    );
    final structuredOnlyRecoveryDirectory = Directory(
      '$appDir/.stroom-restore-rollback-structured-only',
    );
    await structuredOnlyRecoveryDirectory.create();
    await File(structuredOnlySnapshot).copy(
      '${structuredOnlyRecoveryDirectory.path}/pre-restore.zip',
    );
    await File(
      '${structuredOnlyRecoveryDirectory.path}/restore-in-progress',
    ).writeAsString(
      jsonEncode({
        'version': 2,
        'useStartupPreferenceAdapter': false,
        'selection': {
          'chatRecordsAndAttachments': false,
          'settings': false,
          'pictures': true,
          'audio': false,
          'videos': false,
          'texts': false,
          'tasks': false,
          'ankiData': false,
          'browserCookies': false,
          'includeMediaFiles': false,
        },
        'snapshotSelection': {
          'chatRecordsAndAttachments': false,
          'settings': false,
          'pictures': true,
          'audio': false,
          'videos': false,
          'texts': false,
          'tasks': false,
          'ankiData': false,
          'browserCookies': false,
          'includeMediaFiles': false,
        },
      }),
      flush: true,
    );

    await BackupService.recoverInterruptedRestores();

    expect(await ManifestDatabase.getAllImageRecords(), isEmpty,
        reason:
            'Directory restore snapshots do not restore retired media indexes');
    expect(await structuredOnlyRecoveryDirectory.exists(), isFalse);
  });

  test(
    'restoreFromBytes keeps selected data unchanged when a later binary write fails',
    () async {
      WebFileStore.enableTestMode();
      addTearDown(WebFileStore.disableTestMode);
      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: true,
        pictures: true,
        audio: false,
        videos: false,
        texts: false,
        tasks: true,
        ankiData: false,
        browserCookies: false,
      );
      final originalFile = Uint8List.fromList(utf8.encode('existing image'));
      final originalTaskMedia =
          Uint8List.fromList(utf8.encode('existing task media'));
      await writeBackupFile('pictures', 'existing.jpg', originalFile);
      await writeBackupFile(
        'catcatch/completed',
        'existing.wav',
        originalTaskMedia,
      );
      final originalTaskState =
          Uint8List.fromList(utf8.encode('original state'));
      await writeBackupFile('', 'task_list_last_read.json', originalTaskState);
      await ManifestDatabase.insertImageRecord({
        'id': 'existing',
        'name': 'existing',
        'hash': 'existing',
        'format': 'jpg',
        'created_at': DateTime(2026).millisecondsSinceEpoch,
        'size': originalFile.length,
        'folder': '',
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('darkMode', true);

      final archive = buildV2Archive(
        dataParts: ['pictures', 'settings', 'tasks'],
        manifestOverrides: {
          'fileInventoryVersion': 1,
          'includeMediaFiles': true,
          'fileInventories': {
            'pictures': [
              {'path': 'pictures/first.jpg', 'size': 1},
              {'path': 'pictures/later.jpg', 'size': 1},
            ],
            'tasks': [
              {'path': 'catcatch/completed/incoming.wav', 'size': 1},
              {
                'path': 'task_state/task_list_last_read.json',
                'size': utf8.encode('imported state').length,
              },
            ],
          },
        },
        files: {
          'pictures/first.jpg': Uint8List.fromList([1]),
          'task_state/task_list_last_read.json':
              Uint8List.fromList(utf8.encode('imported state')),
          'pictures/later.jpg': Uint8List.fromList([2]),
          'synthesis/tasks.json': Uint8List.fromList(utf8.encode('[]')),
          'catcatch/tasks.json': Uint8List.fromList(utf8.encode('[]')),
          'background/tasks.json': Uint8List.fromList(utf8.encode('[]')),
          'task_flows/flows.json': Uint8List.fromList(utf8.encode('[]')),
          'task_flows/executions.json': Uint8List.fromList(utf8.encode('[]')),
          'catcatch/completed/incoming.wav': Uint8List.fromList([3]),
        },
      );
      final settings = utf8.encode(jsonEncode({'darkMode': false}));
      archive.addFile(ArchiveFile('settings.json', settings.length, settings));

      var injected = false;
      BackupService.beforeRestoreBinaryPublishForTesting = (entryIndex) {
        if (entryIndex == 2 && !injected) {
          injected = true;
          throw StateError('injected restore publish failure');
        }
      };
      addTearDown(() {
        BackupService.beforeRestoreBinaryPublishForTesting = null;
      });

      await expectLater(
        BackupService.restoreFromBytesForTest(
          Uint8List.fromList(ZipEncoder().encode(archive)),
          selection: selection,
        ),
        throwsA(isA<StateError>()),
      );

      expect(injected, isTrue);
      expect(await readBackupFile('pictures', 'existing.jpg'), originalFile);
      expect(
        await readBackupFile('catcatch/completed', 'existing.wav'),
        originalTaskMedia,
      );
      expect(
        await readBackupFile('', 'task_list_last_read.json'),
        originalTaskState,
      );
      expect(await readBackupFile('pictures', 'first.jpg'), isNull);
      expect(await readBackupFile('pictures', 'later.jpg'), isNull);
      final records = await ManifestDatabase.getAllImageRecords();
      expect(records, hasLength(1));
      expect(records.single['id'], 'existing');
      expect(prefs.getBool('darkMode'), isTrue);
    },
  );

  // ==================================================================
  // deflate 压缩条目（旧备份默认压缩格式）
  // ==================================================================

  test('restoreBackup decompresses deflate-compressed entries', () async {
    final videoBytes = Uint8List.fromList(
      List<int>.generate(256 * 1024, (i) => i % 251),
    ); // 不易压缩的伪随机
    final archive = buildV2Archive(
      videoRecords: [
        {
          'id': 'v_deflate',
          'name': 'v_deflate',
          'hash': 'v_deflate',
          'format': 'mp4',
          'createdAt': DateTime.now().toIso8601String(),
          'size': videoBytes.length,
          'folder': '',
        },
      ],
      files: {'videos/v_deflate.mp4': videoBytes},
    );
    // 显式 deflate（archive 默认即 deflate，这里明确声明）
    for (final f in archive.files) {
      f.compression = CompressionType.deflate;
    }
    final zipPath = await writeArchive(archive, 'deflate.zip');

    await BackupService.restoreBackup(zipPath, skipMissingCategories: true);

    final restored = await readBackupFile('videos', 'v_deflate.mp4');
    expect(restored, isNotNull);
    expect(restored, equals(videoBytes), reason: 'deflate 条目流式解压必须还原原始字节');

    final records = await ManifestDatabase.getAllVideoRecords();
    expect(records, isEmpty,
        reason: 'Directory restores do not restore retired media indexes');
  });

  test(
      'case-only media destination collisions fail before selected files are cleared',
      () async {
    const selection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: true,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: true,
      browserCookies: false,
    );
    const picturesOnlySelection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: true,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    const picturesVideosAndAttachmentsSelection = BackupSelection(
      chatRecordsAndAttachments: true,
      settings: false,
      pictures: true,
      audio: false,
      videos: true,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    const attachmentsOnlySelection = BackupSelection(
      chatRecordsAndAttachments: true,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    const browserAndPicturesSelection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: true,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: true,
    );
    const attachmentsAndTasksSelection = BackupSelection(
      chatRecordsAndAttachments: true,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: false,
      tasks: true,
      ankiData: false,
      browserCookies: false,
    );
    const tasksOnlySelection = BackupSelection(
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
    Archive buildSharedTaskAttachmentArchive({required bool sameContent}) {
      final archive = Archive();
      void addJson(String name, Object value) {
        final bytes = Uint8List.fromList(utf8.encode(jsonEncode(value)));
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }

      addJson('manifest.json', {
        'version': 2,
        'createdAt': DateTime.now().toIso8601String(),
        'appVersion': 'test',
        'dataParts': [DataParts.chat, DataParts.tasks],
      });
      addJson('stroom_manifest.json', {
        'image_records': <Map<String, dynamic>>[],
        'audio_records': <Map<String, dynamic>>[],
        'video_records': <Map<String, dynamic>>[],
        'text_records': <Map<String, dynamic>>[],
        'folders': <String>[],
        ManifestTables.textFolders: <String>[],
        ManifestTables.audioFolders: <String>[],
        ManifestTables.imageFolders: <String>[],
        ManifestTables.videoFolders: <String>[],
      });
      addJson('chat_data.json', {'conversations': '[]'});
      addJson('synthesis/tasks.json', []);
      addJson('catcatch/tasks.json', []);
      addJson('background/tasks.json', []);
      addJson('task_flows/flows.json', []);
      addJson('task_flows/executions.json', []);
      final attachmentBytes = Uint8List.fromList([32, 33]);
      final taskAttachmentBytes =
          sameContent ? attachmentBytes : Uint8List.fromList([34, 35]);
      archive.addFile(
        ArchiveFile(
          'attachments/shared.txt',
          attachmentBytes.length,
          attachmentBytes,
        ),
      );
      archive.addFile(
        ArchiveFile(
          'task_flow_attachments/shared.txt',
          taskAttachmentBytes.length,
          taskAttachmentBytes,
        ),
      );
      return archive;
    }

    Archive buildTaskAttachmentArchive(String relativePath) {
      final archive = Archive();
      void addJson(String name, Object value) {
        final bytes = Uint8List.fromList(utf8.encode(jsonEncode(value)));
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }

      addJson('manifest.json', {
        'version': 2,
        'createdAt': DateTime.now().toIso8601String(),
        'appVersion': 'test',
        'dataParts': [DataParts.tasks],
      });
      addJson('stroom_manifest.json', {
        'image_records': <Map<String, dynamic>>[],
        'audio_records': <Map<String, dynamic>>[],
        'video_records': <Map<String, dynamic>>[],
        'text_records': <Map<String, dynamic>>[],
        'folders': <String>[],
        ManifestTables.textFolders: <String>[],
        ManifestTables.audioFolders: <String>[],
        ManifestTables.imageFolders: <String>[],
        ManifestTables.videoFolders: <String>[],
      });
      addJson('synthesis/tasks.json', []);
      addJson('catcatch/tasks.json', []);
      addJson('background/tasks.json', []);
      addJson('task_flows/flows.json', []);
      addJson('task_flows/executions.json', []);
      final bytes = Uint8List.fromList([40, 41]);
      archive.addFile(
        ArchiveFile('task_flow_attachments/$relativePath', bytes.length, bytes),
      );
      return archive;
    }

    const ankiDbOnlySelection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: true,
      browserCookies: false,
      includeMediaFiles: false,
    );
    final original = Uint8List.fromList(utf8.encode('keep existing image'));
    final originalAttachment = Uint8List.fromList(
      utf8.encode('keep existing attachment'),
    );
    WebFileStore.enableTestMode();
    await writeBackupFile('pictures', 'existing.jpg', original);
    await writeBackupFile('attachments', 'existing.jpg', originalAttachment);
    BackupService.restorePathsCaseInsensitiveForTesting = true;
    try {
      final archive = buildV2Archive(
        imageRecords: [
          {
            'id': 'ab',
            'name': 'ab',
            'hash': 'ab',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
          {
            'id': 'AB',
            'name': 'AB',
            'hash': 'AB',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
          {
            'id': 'cafe-nfc',
            'name': 'café',
            'hash': 'café',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
          {
            'id': 'cafe-nfd',
            'name': 'cafe\u0301',
            'hash': 'cafe\u0301',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
          {
            'id': 'greek-sigma',
            'name': 'Σ',
            'hash': 'Σ',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
          {
            'id': 'greek-final-sigma',
            'name': 'ς',
            'hash': 'ς',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
          {
            'id': 'sharp-s',
            'name': 'ß',
            'hash': 'ß',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
          {
            'id': 'double-s',
            'name': 'SS',
            'hash': 'SS',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
        ],
        files: {
          'pictures/ab.jpg': Uint8List.fromList([1]),
          'pictures/AB.jpg': Uint8List.fromList([2]),
          'pictures/café.jpg': Uint8List.fromList([6]),
          'pictures/cafe\u0301.jpg': Uint8List.fromList([7]),
          'pictures/Σ.jpg': Uint8List.fromList([8]),
          'pictures/ς.jpg': Uint8List.fromList([9]),
          'pictures/ß.jpg': Uint8List.fromList([10]),
          'pictures/SS.jpg': Uint8List.fromList([11]),
          'attachments/café.jpg': Uint8List.fromList([12]),
          'attachments/cafe\u0301.jpg': Uint8List.fromList([13]),
          'chat_data.json': Uint8List.fromList(
            utf8.encode('{"conversations":"[]"}'),
          ),
          'anki/collection.anki2': Uint8List.fromList([3]),
          'anki/collection.media/a.jpg': Uint8List.fromList([4]),
          'anki/collection.media/A.jpg': Uint8List.fromList([5]),
        },
      );
      final zipPath = await writeArchive(archive, 'case_collision.zip');

      await expectLater(
        BackupService.restoreBackup(zipPath, selection: selection),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
        reason: 'collision preflight must run before selected media is cleared',
      );

      var browserRestorePreparationEntered = false;
      BrowserProfileService.onPrepareForRestoreForTesting =
          () => browserRestorePreparationEntered = true;
      final browserCollisionZip = await writeArchive(
        buildV2Archive(
          files: {
            'pictures/ab.jpg': Uint8List.fromList([30]),
            'pictures/AB.jpg': Uint8List.fromList([31]),
            'browser_cookies.json': Uint8List.fromList(utf8.encode('[]')),
          },
        ),
        'browser_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          browserCollisionZip,
          selection: browserAndPicturesSelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        browserRestorePreparationEntered,
        isFalse,
        reason:
            'collision preflight must preserve an existing browser restore staging directory',
      );
      BrowserProfileService.onPrepareForRestoreForTesting = null;
      await BackupService.restoreBackup(
        zipPath,
        selection: ankiDbOnlySelection,
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
        reason:
            'database-only Anki restore must ignore unselected media collisions',
      );

      final prefixCollisionZip = await writeArchive(
        buildV2Archive(
          files: {
            'pictures/Foo': Uint8List.fromList([14]),
            'pictures/foo/bar.jpg': Uint8List.fromList([15]),
          },
        ),
        'prefix_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          prefixCollisionZip,
          selection: picturesOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
        reason:
            'file/directory prefix collisions must fail before clearing media',
      );

      final symlinkAppDirectory = '$workDir/restore_root_aliases';
      final sharedMediaDirectory = '$symlinkAppDirectory/shared';
      final videoMediaDirectory = '$symlinkAppDirectory/video';
      await Directory(sharedMediaDirectory).create(recursive: true);
      await Directory(videoMediaDirectory).create(recursive: true);
      await Link('$symlinkAppDirectory/pictures').create(sharedMediaDirectory);
      await Link('$symlinkAppDirectory/attachments').create(
        sharedMediaDirectory,
      );
      await Link('$symlinkAppDirectory/videos').create(videoMediaDirectory);
      await Link('$sharedMediaDirectory/alias').create(videoMediaDirectory);
      BackupService.restoreAppDirectoryForTesting = symlinkAppDirectory;
      final categoryRootSymlinkCollisionZip = await writeArchive(
        buildV2Archive(
          imageRecords: [
            {
              'id': 'shared-picture',
              'name': 'shared-picture',
              'hash': 'shared',
              'format': 'bin',
              'createdAt': '2026-01-01T00:00:00.000',
              'size': 1,
              'folder': '',
            },
          ],
          videoRecords: [
            {
              'id': 'root-video',
              'name': 'root-video',
              'hash': 'root-video',
              'format': 'bin',
              'createdAt': '2026-01-01T00:00:00.000',
              'size': 1,
              'folder': '',
            },
          ],
          dataParts: [DataParts.chat, DataParts.pictures, DataParts.videos],
          files: {
            'chat_data.json': Uint8List.fromList(
              utf8.encode('{"conversations":"[]"}'),
            ),
            'pictures/shared.bin': Uint8List.fromList([45]),
            'attachments/shared.bin': Uint8List.fromList([46]),
            'videos/root-video.bin': Uint8List.fromList([50]),
          },
        ),
        'category_root_symlink_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          categoryRootSymlinkCollisionZip,
          selection: picturesVideosAndAttachmentsSelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
        reason:
            'category roots that resolve to the same directory must collide before clearing',
      );

      final nestedSymlinkCollisionZip = await writeArchive(
        buildV2Archive(
          imageRecords: [
            {
              'id': 'shared-picture',
              'name': 'shared-picture',
              'hash': 'shared',
              'format': 'bin',
              'createdAt': '2026-01-01T00:00:00.000',
              'size': 1,
              'folder': '',
            },
          ],
          videoRecords: [
            {
              'id': 'nested-video',
              'name': 'nested-video',
              'hash': 'nested',
              'format': 'bin',
              'createdAt': '2026-01-01T00:00:00.000',
              'size': 1,
              'folder': '',
            },
          ],
          dataParts: [DataParts.chat, DataParts.pictures, DataParts.videos],
          files: {
            'chat_data.json': Uint8List.fromList(
              utf8.encode('{"conversations":"[]"}'),
            ),
            'pictures/shared.bin': Uint8List.fromList([47]),
            'pictures/alias/nested.bin': Uint8List.fromList([48]),
            'videos/nested.bin': Uint8List.fromList([49]),
          },
        ),
        'nested_symlink_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          nestedSymlinkCollisionZip,
          selection: picturesVideosAndAttachmentsSelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
        reason:
            'nested symlink destinations must collide before selected files are cleared',
      );
      BackupService.restoreAppDirectoryForTesting = null;

      final expansionPrefixZip = await writeArchive(
        buildV2Archive(
          files: {
            'pictures/ß': Uint8List.fromList([16]),
            'pictures/SS/child.jpg': Uint8List.fromList([17]),
          },
        ),
        'case_expansion_prefix_collision.zip',
      );
      BackupService.restorePathsCaseExpansionInsensitiveForTesting = true;
      await expectLater(
        BackupService.restoreBackup(
          expansionPrefixZip,
          selection: picturesOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
        reason: 'expansion prefix collisions must fail before clearing media',
      );

      BackupService.restorePathsCaseExpansionInsensitiveForTesting = false;
      await BackupService.restoreBackup(
        expansionPrefixZip,
        selection: picturesOnlySelection,
      );
      expect(await readBackupFile('pictures', 'ß'), equals([16]));
      expect(await readBackupFile('pictures', 'SS/child.jpg'), equals([17]));
      await writeBackupFile('pictures', 'existing.jpg', original);

      BackupService.restorePathsWindowsNameNormalizationInsensitiveForTesting =
          true;
      BackupService.restorePathsWindowsSeparatorsForTesting = true;
      final windowsNameCollisionZip = await writeArchive(
        buildV2Archive(
          files: {
            'pictures/Foo': Uint8List.fromList([18]),
            'pictures/foo.': Uint8List.fromList([19]),
          },
        ),
        'windows_name_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          windowsNameCollisionZip,
          selection: picturesOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
      );

      final windowsSpaceCollisionZip = await writeArchive(
        buildV2Archive(
          files: {
            'pictures/Name': Uint8List.fromList([24]),
            'pictures/name ': Uint8List.fromList([25]),
          },
        ),
        'windows_space_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          windowsSpaceCollisionZip,
          selection: picturesOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
      );

      final windowsPrefixCollisionZip = await writeArchive(
        buildV2Archive(
          files: {
            'pictures/Folder.': Uint8List.fromList([20]),
            'pictures/folder /child.jpg': Uint8List.fromList([21]),
          },
        ),
        'windows_prefix_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          windowsPrefixCollisionZip,
          selection: picturesOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
      );

      final windowsAttachmentCollisionZip = await writeArchive(
        buildV2Archive(
          files: {
            'attachments/Folder.': Uint8List.fromList([22]),
            'attachments/folder /child.jpg': Uint8List.fromList([23]),
          },
        ),
        'windows_attachment_prefix_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          windowsAttachmentCollisionZip,
          selection: attachmentsOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('attachments', 'existing.jpg'),
        equals(originalAttachment),
      );

      final matchingTaskAttachmentAliasZip = await writeArchive(
        buildSharedTaskAttachmentArchive(sameContent: true),
        'matching_task_attachment_alias.zip',
      );
      await BackupService.restoreBackup(
        matchingTaskAttachmentAliasZip,
        selection: attachmentsAndTasksSelection,
      );
      expect(
        await readBackupFile('attachments', 'shared.txt'),
        equals([32, 33]),
      );
      await BackupService.restoreFromBytesForTest(
        await File(matchingTaskAttachmentAliasZip).readAsBytes(),
        selection: attachmentsAndTasksSelection,
      );
      expect(
        await readBackupFile('attachments', 'shared.txt'),
        equals([32, 33]),
        reason: 'byte-based import must collapse the same staged alias pair',
      );

      await writeBackupFile('attachments', 'existing.jpg', originalAttachment);
      final mismatchedTaskAttachmentAliasZip = await writeArchive(
        buildSharedTaskAttachmentArchive(sameContent: false),
        'mismatched_task_attachment_alias.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          mismatchedTaskAttachmentAliasZip,
          selection: attachmentsAndTasksSelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('attachments', 'existing.jpg'),
        equals(originalAttachment),
        reason:
            'different-content shared attachment aliases must fail before clearing files',
      );

      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([
          {
            'messages': [
              {
                'attachments': [
                  {'storagePath': 'attachments/foo.'},
                ],
              },
            ],
          },
        ]),
      });
      final protectedAttachmentBytes = Uint8List.fromList([42]);
      await writeBackupFile('attachments', 'foo.', protectedAttachmentBytes);
      final protectedAttachmentCollisionZip = await writeArchive(
        buildTaskAttachmentArchive('Foo'),
        'protected_attachment_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          protectedAttachmentCollisionZip,
          selection: tasksOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('attachments', 'foo.'),
        equals(protectedAttachmentBytes),
        reason:
            'Windows-equivalent unselected chat attachment references must be preserved',
      );
      SharedPreferences.setMockInitialValues({});

      final windowsAttachmentFileCollisionZip = await writeArchive(
        buildV2Archive(
          files: {
            'attachments/Name': Uint8List.fromList([26]),
            'attachments/name.': Uint8List.fromList([27]),
          },
        ),
        'windows_attachment_file_collision.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          windowsAttachmentFileCollisionZip,
          selection: attachmentsOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('attachments', 'existing.jpg'),
        equals(originalAttachment),
      );

      BackupService.restorePathsCaseInsensitiveForTesting = false;
      final caseSensitiveWindowsZip = await writeArchive(
        buildV2Archive(
          files: {
            'pictures/Foo': Uint8List.fromList([28]),
            'pictures/foo': Uint8List.fromList([29]),
          },
        ),
        'case_sensitive_windows_names.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          caseSensitiveWindowsZip,
          selection: picturesOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );

      final caseSensitiveAttachmentZip = await writeArchive(
        buildV2Archive(
          files: {
            'chat_data.json': Uint8List.fromList(
              utf8.encode('{"conversations":"[]"}'),
            ),
            'attachments/Foo': Uint8List.fromList([43]),
            'attachments/foo': Uint8List.fromList([44]),
          },
        ),
        'case_sensitive_windows_attachments.zip',
      );
      await expectLater(
        BackupService.restoreBackup(
          caseSensitiveAttachmentZip,
          selection: attachmentsOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );

      const unifiedPicturesAndVideosSelection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: true,
        audio: false,
        videos: true,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      DirectoryMode.enabled = true;
      DirectoryMode.unified = true;
      DirectoryMode.open =
          (root) => DirectoryStore.native(root, documentsPath: workDir);
      final unifiedFiles = await DirectoryMode.store('files');
      await unifiedFiles.write(
        'existing.bin',
        Uint8List.fromList([90]),
        exact: true,
      );
      final unifiedCollisionZip = await writeArchive(
        buildV2Archive(
          files: {
            'pictures/Foo.jpg': Uint8List.fromList([46]),
            'videos/foo.jpg': Uint8List.fromList([47]),
          },
        ),
        'unified_cross_library_collision.zip',
      );
      final previousCaseInsensitiveOverride =
          BackupService.restorePathsCaseInsensitiveForTesting;
      BackupService.restorePathsCaseInsensitiveForTesting = null;
      try {
        await expectLater(
          BackupService.restoreBackup(
            unifiedCollisionZip,
            selection: unifiedPicturesAndVideosSelection,
          ),
          throwsA(isA<DataManagementPreflightException>()),
        );
        expect(await unifiedFiles.read('existing.bin'), [90]);
      } finally {
        BackupService.restorePathsCaseInsensitiveForTesting =
            previousCaseInsensitiveOverride;
        DirectoryMode.enabled = false;
        DirectoryMode.unified = false;
        DirectoryMode.open = null;
      }
      await writeBackupFile('pictures', 'existing.jpg', original);
      await writeBackupFile('attachments', 'existing.jpg', originalAttachment);

      BackupService.restorePathsNormalizationInsensitiveForTesting = true;
      await expectLater(
        BackupService.restoreBackup(zipPath, selection: picturesOnlySelection),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('pictures', 'existing.jpg'),
        equals(original),
        reason:
            'normalization collision must also fail before selected files are cleared',
      );
      await expectLater(
        BackupService.restoreBackup(
          zipPath,
          selection: const BackupSelection(
            chatRecordsAndAttachments: true,
            settings: false,
            pictures: false,
            audio: false,
            videos: false,
            texts: false,
            tasks: false,
            ankiData: false,
            browserCookies: false,
          ),
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
        await readBackupFile('attachments', 'existing.jpg'),
        equals(originalAttachment),
        reason:
            'attachment collisions must fail before selected files are cleared',
      );

      BackupService.restorePathsNormalizationInsensitiveForTesting = false;
      await expectLater(
        BackupService.restoreBackup(
          zipPath,
          selection: picturesOnlySelection,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(
          await readBackupFile('pictures', 'existing.jpg'), equals(original));

      BackupService.restorePathsCaseInsensitiveForTesting = true;
      final expansionArchive = buildV2Archive(
        imageRecords: [
          {
            'id': 'sharp-s',
            'name': 'ß',
            'hash': 'ß',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
          {
            'id': 'double-s',
            'name': 'SS',
            'hash': 'SS',
            'format': 'jpg',
            'createdAt': '2026-01-01T00:00:00.000',
            'size': 1,
            'folder': '',
          },
        ],
        files: {
          'pictures/ß.jpg': Uint8List.fromList([10]),
          'pictures/SS.jpg': Uint8List.fromList([11]),
        },
      );
      final expansionZip = await writeArchive(
        expansionArchive,
        'case_expansion.zip',
      );
      await BackupService.restoreBackup(
        expansionZip,
        selection: picturesOnlySelection,
      );
      expect(await readBackupFile('pictures', 'ß.jpg'), equals([10]));
      expect(await readBackupFile('pictures', 'SS.jpg'), equals([11]));
    } finally {
      BrowserProfileService.onPrepareForRestoreForTesting = null;
      BackupService.restorePathsCaseInsensitiveForTesting = null;
      BackupService.restorePathsNormalizationInsensitiveForTesting = null;
      BackupService.restorePathsCaseExpansionInsensitiveForTesting = null;
      BackupService.restorePathsWindowsNameNormalizationInsensitiveForTesting =
          null;
      BackupService.restoreAppDirectoryForTesting = null;
      BackupService.restorePathsWindowsSeparatorsForTesting = false;
      WebFileStore.disableTestMode();
    }
  });

  test(
    'restoreBackup validates malformed task JSON before mutating restored data',
    () async {
      WebFileStore.disableTestMode();
      final previousPathProvider = PathProviderPlatform.instance;
      final appDir = '$workDir/restore_app_data';
      PathProviderPlatform.instance = _RestoreTestPathProvider(appDir);
      AppStorage.resetCache();
      addTearDown(() {
        PathProviderPlatform.instance = previousPathProvider;
        AppStorage.resetCache();
      });
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode(DataParts.currentVersions),
        'existing_pref': 'keep',
      });
      await Directory(appDir).create(recursive: true);
      expect(await AppStorage.directory, appDir);
      final existingTaskBytes = Uint8List.fromList(utf8.encode('[]'));
      final existingTextBytes = Uint8List.fromList(utf8.encode('keep'));
      final existingTaskFile = File('$appDir/synthesis/tasks.json');
      await existingTaskFile.parent.create(recursive: true);
      await existingTaskFile.writeAsBytes(existingTaskBytes);
      final existingTextFile = File('$appDir/texts/keep.txt');
      await existingTextFile.parent.create(recursive: true);
      await existingTextFile.writeAsBytes(existingTextBytes);
      final incomingTextFile = File('$appDir/texts/new.txt');
      if (await incomingTextFile.exists()) await incomingTextFile.delete();
      addTearDown(() async {
        for (final path in [
          '$appDir/synthesis/tasks.json',
          '$appDir/texts/keep.txt',
          '$appDir/texts/new.txt',
        ]) {
          final file = File(path);
          if (await file.exists()) await file.delete();
        }
      });
      await ManifestDatabase.insertVideoRecord({
        'id': 'existing_video',
        'name': 'existing_video',
        'hash': 'existing_video',
        'format': 'mp4',
        'createdAt': DateTime.now().toIso8601String(),
        'size': 1,
        'folder': '',
      });
      final archive = buildV2Archive(
        videoRecords: [
          {
            'id': 'incoming_video',
            'name': 'incoming_video',
            'hash': 'incoming_video',
            'format': 'mp4',
            'createdAt': DateTime.now().toIso8601String(),
            'size': 1,
            'folder': '',
          },
        ],
        files: {
          'synthesis/tasks.json': Uint8List.fromList(utf8.encode('{broken')),
          'settings.json': Uint8List.fromList(
            utf8.encode('{"existing_pref":"backup"}'),
          ),
          'texts/new.txt': Uint8List.fromList(utf8.encode('new')),
        },
      );
      final zipPath = await writeArchive(archive, 'malformed_task_json.zip');

      await expectLater(
        BackupService.restoreBackup(zipPath),
        throwsA(isA<BackupValidationException>()),
      );

      expect(
        (await ManifestDatabase.getAllVideoRecords()).map((r) => r['id']),
        ['existing_video'],
      );
      expect(
        await File('$appDir/synthesis/tasks.json').readAsBytes(),
        existingTaskBytes,
      );
      expect(
        await File('$appDir/texts/keep.txt').readAsBytes(),
        existingTextBytes,
      );
      expect(await File('$appDir/texts/new.txt').exists(), isFalse);
      expect(
        (await SharedPreferences.getInstance()).getString('existing_pref'),
        'keep',
      );
    },
  );

  // ==================================================================
  // 旧版 v1 布局：files/ 前缀、tasks/*.json、preferences.json
  // ==================================================================

  test(
    'restoreBackup maps legacy v1 layout (files/, tasks/, preferences.json)',
    () async {
      final archive = Archive()
        // 带非空 EOCD 注释：覆盖尾部搜索的注释长度边界检查
        ..comment = 'stroom backup with a non-empty comment 中文';
      final manifest = utf8.encode(
        jsonEncode({
          'version': 1,
          'createdAt': DateTime.now().toIso8601String(),
        }),
      );
      archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
      // v1：聊天+设置合并在一个 preferences.json
      // （conversations 在应用内以 JSON 字符串形式存储）
      archive.addFile(
        ArchiveFile(
          'preferences.json',
          utf8
              .encode(
                jsonEncode({
                  'conversations': '[]',
                  'active_conversation_id': 'conv_1',
                  'theme': 'dark',
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'conversations': '[]',
              'active_conversation_id': 'conv_1',
              'theme': 'dark',
            }),
          ),
        ),
      );
      // v1 二进制：files/ 前缀
      final jpg = Uint8List.fromList(List<int>.generate(4096, (i) => i % 256));
      archive.addFile(
        ArchiveFile('files/pictures/hash_legacy.jpg', jpg.length, jpg),
      );
      // v1 任务：tasks/synthesis_tasks.json
      final tasks = utf8.encode('{"jobs":[]}');
      archive.addFile(
        ArchiveFile('tasks/synthesis_tasks.json', tasks.length, tasks),
      );

      final zipPath = await writeArchive(archive, 'legacy_v1.zip');

      await BackupService.restoreBackup(zipPath);

      // preferences.json → 聊天键 + 设置键分别恢复
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('active_conversation_id'), equals('conv_1'));
      expect(prefs.getString('theme'), equals('dark'));

      // files/pictures/ → pictures/
      final restoredJpg = await readBackupFile('pictures', 'hash_legacy.jpg');
      expect(restoredJpg, equals(jpg));

      // tasks/synthesis_tasks.json → synthesis/tasks.json
      final restoredTasks = await readBackupFile('synthesis', 'tasks.json');
      expect(utf8.decode(restoredTasks!), equals('{"jobs":[]}'));
    },
  );

  test('large attachment preflight checks protected ancestors and descendants',
      () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final entries = [
      for (var i = 0; i < 10000; i++) 'attachments/group/$i.png'
    ];
    final protected = {
      for (var i = 0; i < 10000; i++) 'attachments/local/$i.png'
    };
    await BackupService.validateAttachmentRestoreTargetsForTest(
        entries, protected);
    for (final conflict in [
      'attachments/group',
      'attachments/group/9999.png/nested'
    ]) {
      await expectLater(
        BackupService.validateAttachmentRestoreTargetsForTest(
            entries, {conflict}),
        throwsA(isA<DataManagementPreflightException>()),
      );
    }
  });

  for (final stream in [false, true]) {
    Future<void> restore(Archive archive, BackupSelection selection) async {
      if (stream) {
        await BackupService.restoreBackup(
          await writeArchive(archive, 'legacy.zip'),
          selection: selection,
          skipMissingCategories: true,
        );
      } else {
        await BackupService.restoreFromBytesForTest(
          Uint8List.fromList(ZipEncoder().encode(archive)),
          selection: selection,
          skipMissingCategories: true,
          skipPostRestoreMigration: true,
        );
      }
    }

    test(
      'converted attachment protects existing task (stream=$stream)',
      () async {
        DirectoryMode.enabled = true;
        WebFileStore.disableTestMode();
        await writeBackupFile(
          'task_flows',
          'executions.json',
          utf8.encode('[{"inputStoragePath":"attachments/report.pdf"}]'),
        );
        await writeBackupFile(
          'attachments',
          'report.pdf',
          Uint8List.fromList([9]),
        );
        final archive = buildV2Archive(
          dataParts: [DataParts.chat],
          files: {
            'chat_data.json': utf8.encode(
              jsonEncode({
                'conversations': jsonEncode([
                  {
                    'id': 'chat',
                    'messages': [],
                    'draftAttachments': [
                      {
                        'fileName': 'report.pdf',
                        'storagePath': 'attachments/hash.pdf',
                      },
                    ],
                  },
                ]),
              }),
            ),
            'attachments/hash.pdf': Uint8List.fromList([1]),
          },
        );
        await expectLater(
          restore(archive, const BackupSelection(tasks: false)),
          throwsA(
            isA<DataManagementPreflightException>().having(
              (e) => e.toString(),
              'reason',
              contains('未选中的聊天或任务附件'),
            ),
          ),
        );
        expect(await readBackupFile('attachments', 'report.pdf'), [9]);
      },
    );

    test('legacy missing paths stay vacant (stream=$stream)', () async {
      DirectoryMode.enabled = true;
      final archive = buildV2Archive(
        dataParts: [DataParts.chat],
        files: {
          'chat_data.json': utf8.encode(jsonEncode({
            'conversations': jsonEncode([
              {
                'id': 'chat',
                'messages': [
                  {
                    'attachments': [
                      {
                        'storagePath': r'attachments\photo.png',
                        'missingOriginal': true,
                        'thumbnailPath': 'attachments/hash-thumb.png',
                      },
                    ],
                  }
                ],
                'draftAttachments': [
                  {
                    'storagePath': 'attachments/edit.png',
                    'missingOriginal': true
                  },
                  for (final name in ['photo', 'edit'])
                    {
                      'storagePath': name == 'edit'
                          ? 'temp_edited/hash-edit.png'
                          : 'attachments/hash-$name.png',
                      'fileName': '$name.png'
                    },
                ],
              },
            ]),
          })),
          'attachments/hash-thumb.png': Uint8List.fromList([2]),
          for (final name in ['photo', 'edit'])
            'attachments/hash-$name.png': Uint8List.fromList([1]),
        },
      );
      await restore(archive, BackupSelection.all);
      final prefs = await SharedPreferences.getInstance();
      final drafts = (jsonDecode(prefs.getString('conversations')!) as List)
          .single['draftAttachments'];
      for (final name in ['photo', 'edit']) {
        expect(await readBackupFile('attachments', '$name.png'), isNull);
      }
      for (final draft in drafts.skip(1)) {
        expect(await File(p.join(workDir, draft['storagePath'])).readAsBytes(),
            [1]);
      }
    });

    test('legacy aliases preserve nested task and chat paths (stream=$stream)',
        () async {
      DirectoryMode.enabled = true;
      WebFileStore.disableTestMode();
      const nested = 'attachments/temp_edited/hash.pdf';
      final archive = buildV2Archive(
        dataParts: [DataParts.chat, DataParts.tasks],
        files: {
          'chat_data.json': utf8.encode(jsonEncode({
            'conversations': jsonEncode([
              {
                'id': 'chat',
                'messages': [],
                'draftAttachments': [
                  {
                    'fileName': 'flat.pdf',
                    'storagePath': 'temp_edited/sub/hash.pdf'
                  },
                  {'fileName': 'nested.pdf', 'storagePath': nested},
                ],
              },
            ]),
          })),
          'attachments/hash.pdf': Uint8List.fromList([1]),
          'attachments/temp_edited/hash.pdf': Uint8List.fromList([2]),
          'task_flow_attachments/temp_edited/hash.pdf': Uint8List.fromList([2]),
          'background/tasks.json': utf8.encode(jsonEncode([
            {
              'id': 'job',
              'type': 'ocr',
              'title': 'title',
              'status': 'completed',
              'createdAt': DateTime(2026).toIso8601String(),
              'steps': [],
              'downloadedFilePath': 'stroom-app-data:/$nested',
            },
          ])),
          for (final key in [
            'catcatch/tasks.json',
            'synthesis/tasks.json',
            'task_flows/flows.json',
            'task_flows/executions.json',
          ])
            key: utf8.encode('[]'),
        },
      );
      await restore(archive, BackupSelection.all);
      final task = (jsonDecode(
        utf8.decode((await readBackupFile('background', 'tasks.json'))!),
      ) as List)
          .single;
      const target = 'attachments/temp_edited/nested.pdf';
      expect(task['downloadedFilePath'], p.join(workDir, target));
      final prefs = await SharedPreferences.getInstance();
      final drafts = (jsonDecode(prefs.getString('conversations')!) as List)
          .single['draftAttachments'];
      expect(drafts[0]['storagePath'], 'attachments/flat.pdf');
      expect(drafts[1]['storagePath'], target);
      expect(await File(p.join(workDir, target)).readAsBytes(), [2]);
      expect(await readBackupFile('attachments', 'flat.pdf'), [1]);
    });

    for (final unified in [false, true]) {
      test(
        'portable legacy task follows renamed text (stream=$stream, unified=$unified)',
        () async {
          DirectoryMode.enabled = true;
          WebFileStore.disableTestMode();
          DirectoryMode.unified = unified;
          final archive = buildV2Archive(
            dataParts: [DataParts.texts, DataParts.audio, DataParts.tasks],
            textFolders: ['hash/sub'],
            textRecords: [
              for (final (hash, name) in [('hash', 'note'), ('note', 'other')])
                {
                  'id': hash,
                  'name': name,
                  'hash': hash,
                  'format': 'txt',
                  'createdAt': DateTime(2026).toIso8601String(),
                  'size': 1,
                  'folder': '',
                  'textLength': 1,
                },
            ],
            audioFolders: ['hash/sub'],
            audioRecords: [
              {
                'id': 'hash',
                'name': 'hash',
                'hash': 'hash',
                'format': 'wav',
                'createdAt': DateTime(2026).toIso8601String(),
                'size': 1,
                'folder': '',
              },
            ],
            files: {
              'tts_audio/hash.wav': Uint8List.fromList([4]),
              'texts/note.txt': Uint8List.fromList([3]),
              'texts/hash.txt': Uint8List.fromList([2]),
              'synthesis/tasks.json': utf8.encode(jsonEncode([
                {
                  'id': 'synthesis',
                  'type': 'tts',
                  'title': 'title',
                  'text': 'source text',
                  'status': 'completed',
                  'createdAt': DateTime(2026).toIso8601String(),
                  'providerConfig': ProviderConfigItem(
                    providerName: 'Example',
                  ).toMap(),
                  'modelConfig': ModelConfig(
                    name: 'Example',
                    modelId: 'example-model',
                  ).toMap(),
                  'folder': 'hash/sub',
                  'replaceRecordId': 'hash',
                  'downloadedFilePath': 'stroom-app-data:/tts_audio/hash.wav',
                },
              ])),
              'background/tasks.json': utf8.encode(
                jsonEncode([
                  {
                    'id': 'job',
                    'type': 'ocr',
                    'title': 'title',
                    // The record ID 'hash' also matches the folder's parent.
                    'resultFolder': 'hash/sub',
                    'status': 'completed',
                    'createdAt': DateTime(2026).toIso8601String(),
                    'steps': [],
                    'downloadedFilePath': 'stroom-app-data:/texts/hash.txt',
                    'outputVersion': 'old',
                  },
                ]),
              ),
              for (final key in [
                'catcatch/tasks.json',
                'task_flows/flows.json',
                'task_flows/executions.json',
              ])
                key: utf8.encode('[]'),
            },
          );
          await restore(archive, BackupSelection.all);
          final task = (jsonDecode(
            utf8.decode((await readBackupFile('background', 'tasks.json'))!),
          ) as List)
              .single;
          expect(task['resultFolder'], 'hash/sub');
          expect(
            task['downloadedFilePath'],
            p.join(workDir, unified ? 'files' : 'texts', 'note (2).txt'),
          );
          expect(
            task['outputVersion'],
            await (await DirectoryMode.store('texts')).version('note (2).txt'),
          );
          final synthesis = (jsonDecode(utf8.decode(
            (await readBackupFile('synthesis', 'tasks.json'))!,
          )) as List)
              .single;
          expect(synthesis['folder'], 'hash/sub');
          expect(synthesis['replaceRecordId'], 'hash.wav');
          expect(
            synthesis['downloadedFilePath'],
            p.join(workDir, unified ? 'files' : 'tts_audio', 'hash.wav'),
          );
        },
      );
    }
  }

  test(
    'unclassified publish uses configured unified directory store',
    () async {
      DirectoryMode.enabled = true;
      WebFileStore.disableTestMode();
      DirectoryMode.unified = true;
      await Directory('$workDir/isolated').create();
      DirectoryMode.open = (root) =>
          DirectoryStore.native(root, documentsPath: '$workDir/isolated');
      addTearDown(() => DirectoryMode.open = null);
      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      final store = await DirectoryMode.store('files');
      await store.write('unknown.bin', Uint8List.fromList([3]), exact: true);
      final bytes = await BackupService.buildBackupBytesForTest(
        selection: selection,
      );
      final zip = await File('$workDir/full.zip').writeAsBytes(bytes);
      await store.delete('unknown.bin');
      await BackupService.restoreBackup(zip.path, selection: selection);
      expect(await store.read('unknown.bin'), [3]);
    },
  );

  test('unified streaming legacy conversion allocates shared targets safely',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      audioRecords: [
        {
          'id': 'audio-id',
          'name': 'voice',
          'hash': 'audiohash',
          'format': 'wav',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'sourceText': 'audio source',
        },
      ],
      textRecords: [
        {
          'id': 'text-id',
          'name': 'voice.wav',
          'hash': 'texthash',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'textLength': 1,
        },
      ],
      files: {
        'tts_audio/audiohash.wav': Uint8List.fromList([1]),
        'texts/texthash.txt': Uint8List.fromList([2]),
      },
    );
    final zipPath = await writeArchive(archive, 'unified_legacy_collision.zip');

    await BackupService.restoreBackup(zipPath);
    expect(await File('$workDir/files/voice.wav.txt').readAsBytes(), [2]);
    expect(await File('$workDir/files/voice (2).wav').readAsBytes(), [1]);
    expect(
      await File('$workDir/files/voice (2).wav.txt').readAsString(),
      'audio source',
    );
  });

  test('legacy audio import matches mixed-case source suffix', () async {
    final archive = buildV2Archive(
      audioRecords: [
        {
          'id': 'audio-id',
          'name': 'voice',
          'hash': 'audiohash',
          'format': 'wav',
          'directoryPath': 'audiohash.wav',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
        },
      ],
      files: {
        'tts_audio/audiohash.wav': Uint8List.fromList([1]),
        'tts_audio/audiohash.wav.TXT': Uint8List.fromList([65]),
      },
    );

    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(archive)),
      skipMissingCategories: true,
    );

    expect(await File('$workDir/tts_audio/voice.wav').readAsBytes(), [1]);
    expect(await File('$workDir/tts_audio/voice.wav.txt').readAsBytes(), [65]);
  });

  test('legacy audio restore reads camel and snake case source text fields',
      () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    for (final (index, sourceField) in [
      (0, 'sourceText'),
      (1, 'source_text'),
    ]) {
      final sourceText = 'legacy source $index';
      final actualSidecar = 'short';
      final archive = buildV2Archive(
        audioRecords: [
          {
            'id': 'audio-id-$index',
            'name': 'voice-$index',
            'hash': 'audiohash-$index',
            'format': 'wav',
            'directoryPath': 'audiohash-$index.wav',
            'createdAt': DateTime(2026).toIso8601String(),
            'size': 1,
            sourceField: sourceText,
            'textLength': sourceText.length,
          },
        ],
        files: {
          'tts_audio/audiohash-$index.wav': Uint8List.fromList([index + 1]),
          if (index == 0)
            'tts_audio/audiohash-$index.wav.txt':
                Uint8List.fromList(utf8.encode(actualSidecar)),
        },
      );
      final expectedText = index == 0 ? actualSidecar : sourceText;
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
      await BackupService.restoreFromBytesForTest(
        bytes,
        skipMissingCategories: true,
      );
      expect(
        await File('$workDir/tts_audio/voice-$index.wav.txt').readAsString(),
        expectedText,
      );

      final zipPath = await writeArchive(archive, 'source_text_$index.zip');
      await BackupService.restoreBackup(zipPath, skipMissingCategories: true);
      expect(
        await File('$workDir/tts_audio/voice-$index.wav.txt').readAsString(),
        expectedText,
      );
    }
  });

  test('legacy import does not attach hash-named independent text', () async {
    final archive = buildV2Archive(
      audioRecords: [
        {
          'id': 'audio-id',
          'name': 'voice',
          'hash': 'audiohash',
          'format': 'wav',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'sourceText': '',
        },
      ],
      files: {
        'tts_audio/audiohash.wav': Uint8List.fromList([1]),
        'tts_audio/audiohash.TXT': Uint8List.fromList([66]),
      },
    );

    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(archive)),
      skipMissingCategories: true,
    );

    expect(await File('$workDir/tts_audio/voice.wav').readAsBytes(), [1]);
    expect(await File('$workDir/tts_audio/voice.wav.txt').exists(), isFalse);
  });

  test('buffered and streaming legacy audio restore uses hash.txt companion',
      () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final archive = buildV2Archive(
      audioRecords: [
        {
          'id': 'audio-id',
          'name': 'voice',
          'hash': 'audio-hash',
          'format': 'wav',
          'created_at': DateTime(2026).toIso8601String(),
          'size': 1,
        },
      ],
      files: {
        'tts_audio/audio-hash.wav': Uint8List.fromList([11]),
        'tts_audio/audio-hash.txt': Uint8List.fromList([12]),
        'tts_audio/audio-hash.wav.txt': Uint8List.fromList([14]),
        'tts_audio/unrelated.TXT': Uint8List.fromList([13]),
      },
      dataParts: [DataParts.audio],
    );
    const audioOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: true,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final bytes = Uint8List.fromList(ZipEncoder().encode(archive));

    await BackupService.restoreFromBytesForTest(
      bytes,
      selection: audioOnly,
      skipMissingCategories: true,
    );
    expect(await File('$workDir/tts_audio/voice.wav').readAsBytes(), [11]);
    expect(await File('$workDir/tts_audio/voice.wav.txt').readAsBytes(), [12]);
    expect(await File('$workDir/tts_audio/audio-hash.wav.txt').readAsBytes(),
        [14]);
    expect(await File('$workDir/tts_audio/unrelated.TXT').readAsBytes(), [13]);

    final zipPath =
        await writeArchive(archive, 'legacy_audio_hash_restore.zip');
    await BackupService.restoreBackup(
      zipPath,
      selection: audioOnly,
      skipMissingCategories: true,
    );
    expect(await File('$workDir/tts_audio/voice.wav').readAsBytes(), [11]);
    expect(await File('$workDir/tts_audio/voice.wav.txt').readAsBytes(), [12]);
    expect(await File('$workDir/tts_audio/audio-hash.wav.txt').readAsBytes(),
        [14]);
    expect(await File('$workDir/tts_audio/unrelated.TXT').readAsBytes(), [13]);
  });

  test('legacy audio restore safely rejects ambiguous mixed-case companions',
      () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    const audioOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: true,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final archive = buildV2Archive(
      audioRecords: [
        {
          'id': 'audio-id',
          'name': 'voice',
          'hash': 'audio-hash',
          'format': 'wav',
          'created_at': DateTime(2026).toIso8601String(),
          'size': 1,
          'source_text': '',
          'directoryPath': 'audio-hash.wav',
        },
      ],
      files: {
        'tts_audio/audio-hash.wav': Uint8List.fromList([1]),
        'tts_audio/audio-hash.wav.txt': Uint8List.fromList([2]),
        'tts_audio/audio-hash.wav.TXT': Uint8List.fromList([3]),
      },
      dataParts: [DataParts.audio],
    );
    final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final existing = File('$workDir/tts_audio/keep.wav');
    await existing.parent.create(recursive: true);
    await existing.writeAsBytes([9]);

    await expectLater(
      BackupService.restoreFromBytesForTest(
        bytes,
        selection: audioOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await existing.readAsBytes(), [9]);
    expect(await File('$workDir/tts_audio/voice.wav').exists(), isFalse);

    final zipPath = await writeArchive(archive, 'ambiguous_audio_text.zip');
    await expectLater(
      BackupService.restoreBackup(
        zipPath,
        selection: audioOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await existing.readAsBytes(), [9]);
    expect(await File('$workDir/tts_audio/voice.wav').exists(), isFalse);
  });

  test('buffered unified legacy conversion allocates shared targets safely',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      audioRecords: [
        {
          'id': 'audio-id',
          'name': 'voice',
          'hash': 'audiohash',
          'format': 'wav',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'sourceText': 'audio source',
        },
      ],
      textRecords: [
        {
          'id': 'text-id',
          'name': 'voice.wav',
          'hash': 'texthash',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'textLength': 1,
        },
      ],
      files: {
        'tts_audio/audiohash.wav': Uint8List.fromList([1]),
        'texts/texthash.txt': Uint8List.fromList([2]),
      },
    );

    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(archive)),
      skipMissingCategories: true,
    );
    expect(await File('$workDir/files/voice.wav.txt').readAsBytes(), [2]);
    expect(await File('$workDir/files/voice (2).wav').readAsBytes(), [1]);
    expect(
      await File('$workDir/files/voice (2).wav.txt').readAsString(),
      'audio source',
    );
  });

  test('streaming legacy restore does not reserve an empty audio sidecar',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      audioRecords: [
        {
          'id': 'audio-id',
          'name': 'voice',
          'hash': 'audiohash',
          'format': 'wav',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'sourceText': '',
        },
      ],
      textRecords: [
        {
          'id': 'text-id',
          'name': 'voice.wav',
          'hash': 'texthash',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'textLength': 1,
        },
      ],
      files: {
        'tts_audio/audiohash.wav': Uint8List.fromList([1]),
        'texts/texthash.txt': Uint8List.fromList([2]),
      },
    );
    final zipPath = await writeArchive(archive, 'empty_audio_source_text.zip');

    await BackupService.restoreBackup(zipPath, skipMissingCategories: true);

    expect(await File('$workDir/files/voice.wav').readAsBytes(), [1]);
    expect(await File('$workDir/files/voice.wav.txt').readAsBytes(), [2]);
    expect(await File('$workDir/files/voice (2).wav').exists(), isFalse);
  });

  test('buffered legacy restore does not reserve an empty audio sidecar',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      audioRecords: [
        {
          'id': 'audio-id',
          'name': 'voice',
          'hash': 'audiohash',
          'format': 'wav',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'sourceText': '',
        },
      ],
      textRecords: [
        {
          'id': 'text-id',
          'name': 'voice.wav',
          'hash': 'texthash',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'textLength': 1,
        },
      ],
      files: {
        'tts_audio/audiohash.wav': Uint8List.fromList([1]),
        'texts/texthash.txt': Uint8List.fromList([2]),
      },
    );

    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(archive)),
      skipMissingCategories: true,
    );

    expect(await File('$workDir/files/voice.wav').readAsBytes(), [1]);
    expect(await File('$workDir/files/voice.wav.txt').readAsBytes(), [2]);
    expect(await File('$workDir/files/voice (2).wav').exists(), isFalse);
  });

  test('streaming legacy restore keeps planner-renamed unindexed files',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      imageRecords: [
        {
          'id': 'unindexed:picture-id',
          'name': 'voice',
          'hash': 'picturehash',
          'format': 'wav',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
        },
      ],
      dataParts: [DataParts.pictures, DataParts.videos, DataParts.texts],
      files: {
        'pictures/picturehash.wav': Uint8List.fromList([1]),
        'videos/voice.wav': Uint8List.fromList([2]),
        'texts/voice (2).wav': Uint8List.fromList([3]),
      },
    );
    final zipPath =
        await writeArchive(archive, 'unindexed_video_collision.zip');

    await BackupService.restoreBackup(zipPath, skipMissingCategories: true);

    expect(await File('$workDir/files/voice.wav').readAsBytes(), [1]);
    expect(await File('$workDir/files/voice (2).wav').readAsBytes(), [2]);
    expect(await File('$workDir/files/voice (2) (2).wav').readAsBytes(), [3]);
  });

  test('buffered legacy restore keeps planner-renamed unindexed files',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      imageRecords: [
        {
          'id': 'unindexed:picture-id',
          'name': 'voice',
          'hash': 'picturehash',
          'format': 'wav',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
        },
      ],
      dataParts: [DataParts.pictures, DataParts.videos, DataParts.texts],
      files: {
        'pictures/picturehash.wav': Uint8List.fromList([1]),
        'videos/voice.wav': Uint8List.fromList([2]),
        'texts/voice (2).wav': Uint8List.fromList([3]),
      },
    );

    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(archive)),
      skipMissingCategories: true,
    );

    expect(await File('$workDir/files/voice.wav').readAsBytes(), [1]);
    expect(await File('$workDir/files/voice (2).wav').readAsBytes(), [2]);
    expect(await File('$workDir/files/voice (2) (2).wav').readAsBytes(), [3]);
  });

  test('legacy conversion preserves a colliding unselected live audio file',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final existingAudio = File('$workDir/files/voice.wav.txt');
    await existingAudio.parent.create(recursive: true);
    await existingAudio.writeAsBytes([7]);
    await File('$workDir/files/voice.wav').writeAsBytes([8]);
    final archive = buildV2Archive(
      textRecords: [
        {
          'id': 'text-id',
          'name': 'voice.wav',
          'hash': 'texthash',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'textLength': 1,
        },
      ],
      files: {
        'texts/texthash.txt': Uint8List.fromList([2])
      },
    );
    final zipPath =
        await writeArchive(archive, 'unselected_live_collision.zip');
    const textOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: true,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );

    await expectLater(
      BackupService.restoreBackup(zipPath, selection: textOnly),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await existingAudio.readAsBytes(), [7]);
  });

  for (final streaming in [false, true]) {
    test(
        'unified audio replacement respects live companions (streaming: $streaming)',
        () async {
      DirectoryMode.unified = true;
      DirectoryMode.enabled = true;
      const audioOnly = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: false,
        audio: true,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      final files = await DirectoryMode.store('files');
      final avi =
          await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
      await files.write('clip.avi', avi, exact: true);
      await files.write('solo.wav', Uint8List.fromList([6]), exact: true);
      await files.write('voice.wav', Uint8List.fromList([1]), exact: true);
      await files.write('voice.wav.txt', Uint8List.fromList([2]), exact: true);
      final bytes =
          await BackupService.buildBackupBytesForTest(selection: audioOnly);

      await files.write('solo.wav.txt', Uint8List.fromList([7]), exact: true);
      await files.write('clip.avi.TXT', Uint8List.fromList([3]), exact: true);
      await files.write('voice.wav.txt.txt', Uint8List.fromList([4]),
          exact: true);
      await files.write('voice.wav.txt', Uint8List.fromList([5]),
          replace: true);
      if (streaming) {
        final zip = await File('$workDir/audio.zip').writeAsBytes(bytes);
        await BackupService.restoreBackup(zip.path, selection: audioOnly);
      } else {
        await BackupService.restoreFromBytesForTest(bytes,
            selection: audioOnly);
      }
      expect(await files.read('clip.avi'), avi);
      final restored = await files.scanFiles();
      expect(restored.keys, isNot(contains('clip.avi.TXT')));
      expect(restored.keys, isNot(contains('solo.wav.txt')));
      expect(await files.read('solo.wav'), [6]);
      expect(await files.read('voice.wav.txt'), [2]);
      expect(await files.read('voice.wav.txt.txt'), [4]);
    });
  }

  test('unified selective restore rejects new audio and text pair collisions',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final audioPath = File('$workDir/files/Lesson.wav');
    final textPath = File('$workDir/files/orphan.wav.txt');
    await audioPath.parent.create(recursive: true);
    await audioPath.writeAsBytes([7]);
    await textPath.writeAsBytes([8]);
    final audioOnlySharedPath = File('$workDir/files/clip.avi');
    await audioOnlySharedPath.writeAsBytes(
      await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes(),
    );
    final retainedSharedText = File('$workDir/files/incoming.avi.txt');
    await retainedSharedText.writeAsBytes([9]);

    const textOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: true,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final textArchive = buildV2Archive(
      textRecords: [
        {
          'id': 'text-id',
          'name': 'Lesson.wav',
          'hash': 'lesson-text',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'textLength': 1,
        },
      ],
      dataParts: [DataParts.texts],
      files: {
        'texts/lesson-text.txt': Uint8List.fromList([1])
      },
    );
    final textBytes = Uint8List.fromList(ZipEncoder().encode(textArchive));
    final textZip = await writeArchive(textArchive, 'pair_text_collision.zip');
    final sharedAudioTextArchive = buildV2Archive(
      textRecords: [
        {
          'id': 'shared-text-id',
          'name': 'clip.avi',
          'hash': 'shared-text',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'textLength': 1,
        },
      ],
      dataParts: [DataParts.texts],
      files: {
        'texts/shared-text.txt': Uint8List.fromList([3])
      },
    );
    final sharedAudioTextBytes =
        Uint8List.fromList(ZipEncoder().encode(sharedAudioTextArchive));
    final sharedAudioTextZip =
        await writeArchive(sharedAudioTextArchive, 'shared_audio_pair.zip');

    const audioOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: true,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final audioArchive = buildV2Archive(
      audioRecords: [
        {
          'id': 'audio-id',
          'name': 'orphan',
          'hash': 'orphan-audio',
          'format': 'wav',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
        },
      ],
      dataParts: [DataParts.audio],
      files: {
        'tts_audio/orphan-audio.wav': Uint8List.fromList([2])
      },
    );
    final audioBytes = Uint8List.fromList(ZipEncoder().encode(audioArchive));
    final audioZip =
        await writeArchive(audioArchive, 'pair_audio_collision.zip');
    final incomingSharedAudio =
        await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
    final incomingSharedAudioArchive = buildV2Archive(
      videoRecords: [
        {
          'id': 'video-id',
          'name': 'incoming',
          'hash': 'incoming-audio-only',
          'format': 'avi',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': incomingSharedAudio.length,
          'folder': '',
        },
      ],
      dataParts: [DataParts.videos],
      files: {
        'videos/incoming-audio-only.avi':
            Uint8List.fromList(incomingSharedAudio),
      },
    );
    final incomingSharedAudioBytes =
        Uint8List.fromList(ZipEncoder().encode(incomingSharedAudioArchive));
    final incomingSharedAudioZip = await writeArchive(
      incomingSharedAudioArchive,
      'incoming_audio_only_pair.zip',
    );

    for (final restore in [
      () => BackupService.restoreFromBytesForTest(
            textBytes,
            selection: textOnly,
            skipMissingCategories: true,
          ),
      () => BackupService.restoreBackup(
            textZip,
            selection: textOnly,
            skipMissingCategories: true,
          ),
    ]) {
      await expectLater(
        restore(),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(await audioPath.readAsBytes(), [7]);
    }
    for (final restore in [
      () => BackupService.restoreFromBytesForTest(
            sharedAudioTextBytes,
            selection: textOnly,
            skipMissingCategories: true,
          ),
      () => BackupService.restoreBackup(
            sharedAudioTextZip,
            selection: textOnly,
            skipMissingCategories: true,
          ),
    ]) {
      await expectLater(
        restore(),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(await audioOnlySharedPath.exists(), isTrue);
    }
    for (final restore in [
      () => BackupService.restoreFromBytesForTest(
            audioBytes,
            selection: audioOnly,
            skipMissingCategories: true,
          ),
      () => BackupService.restoreBackup(
            audioZip,
            selection: audioOnly,
            skipMissingCategories: true,
          ),
    ]) {
      await expectLater(
        restore(),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(await textPath.readAsBytes(), [8]);
    }
    const videoOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: true,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    for (final restore in [
      () => BackupService.restoreFromBytesForTest(
            incomingSharedAudioBytes,
            selection: videoOnly,
            skipMissingCategories: true,
          ),
      () => BackupService.restoreBackup(
            incomingSharedAudioZip,
            selection: videoOnly,
            skipMissingCategories: true,
          ),
    ]) {
      await expectLater(
        restore(),
        throwsA(isA<DataManagementPreflightException>()),
      );
      expect(await retainedSharedText.readAsBytes(), [9]);
    }
  });

  test('distinct case primary spelling does not pair a retained audio file',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final retainedAudio = File('$workDir/files/Lesson.wav');
    await retainedAudio.parent.create(recursive: true);
    await retainedAudio.writeAsBytes([7]);
    const textOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: true,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final archive = buildV2Archive(
      textRecords: [
        {
          'id': 'text-id',
          'name': 'lesson.wav',
          'hash': 'case-distinct-text',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'textLength': 1,
        },
      ],
      dataParts: [DataParts.texts],
      files: {
        'texts/case-distinct-text.txt': Uint8List.fromList([2])
      },
    );
    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(archive)),
      selection: textOnly,
      skipMissingCategories: true,
    );
    expect(await retainedAudio.readAsBytes(), [7]);
    expect(await File('$workDir/files/lesson.wav.txt').readAsBytes(), [2]);
  });

  test('legacy preflight protects audio-only AVI from a video restore target',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final fixture =
        await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
    final liveAudio = File('$workDir/files/clip.avi');
    final liveCompanion = File('$workDir/files/clip.avi.txt');
    await liveAudio.parent.create(recursive: true);
    await liveAudio.writeAsBytes(fixture);
    await liveCompanion.writeAsBytes([7]);
    const videoOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: true,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );

    await expectLater(
      BackupService.validateLegacySharedNamespaceTargetsForTesting(
        [(subDir: 'videos', fileName: 'clip.avi')],
        videoOnly,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await liveAudio.readAsBytes(), fixture);
    expect(await liveCompanion.readAsBytes(), [7]);
  });

  test('legacy selective video restore protects an audio-only AVI', () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final fixture =
        await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
    final liveAudio = File('$workDir/files/clip.avi');
    final liveCompanion = File('$workDir/files/clip.avi.txt');
    await liveAudio.parent.create(recursive: true);
    await liveAudio.writeAsBytes(fixture);
    await liveCompanion.writeAsBytes([7]);
    final archive = buildV2Archive(
      videoRecords: [
        {
          'id': 'video-id',
          'name': 'clip',
          'hash': 'videohash',
          'format': 'avi',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
        },
      ],
      dataParts: [DataParts.videos],
      files: {
        'videos/videohash.avi': Uint8List.fromList([2])
      },
    );
    final zipPath =
        await writeArchive(archive, 'unselected_audio_only_avi.zip');
    const videoOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: true,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );

    await expectLater(
      BackupService.restoreBackup(
        zipPath,
        selection: videoOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await liveAudio.readAsBytes(), fixture);
    expect(await liveCompanion.readAsBytes(), [7]);

    await expectLater(
      BackupService.restoreFromBytesForTest(
        await File(zipPath).readAsBytes(),
        selection: videoOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await liveAudio.readAsBytes(), fixture);
    expect(await liveCompanion.readAsBytes(), [7]);
  });

  test('legacy conversion detects unselected live file ancestor conflicts',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final existingAudio = File('$workDir/files/voice.wav');
    await existingAudio.parent.create(recursive: true);
    await existingAudio.writeAsBytes([7]);
    final archive = buildV2Archive(
      textRecords: [
        {
          'id': 'nested-text-id',
          'name': 'note',
          'hash': 'texthash',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': 'voice.wav',
          'textLength': 1,
        },
      ],
      files: {
        'texts/texthash.txt': Uint8List.fromList([2])
      },
    );
    final zipPath = await writeArchive(archive, 'unselected_live_ancestor.zip');
    const textOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: true,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );

    await expectLater(
      BackupService.restoreBackup(zipPath, selection: textOnly),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await existingAudio.readAsBytes(), [7]);
  });

  test('legacy target set rejects passthrough file ancestors', () {
    DirectoryMode.unified = true;

    expect(
      () => BackupService.validateLegacyRestoreTargetsForTesting([
        (subDir: 'files', fileName: 'pic.jpg'),
        (subDir: 'texts', fileName: 'pic.jpg/note.txt'),
      ]),
      throwsA(isA<DataManagementPreflightException>()),
    );
  });

  test('legacy live storage scan failures stay retryable', () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    BackupService.debugLegacyRestoreSnapshotForTesting = () async {
      throw FileSystemException('Injected directory scan failure');
    };
    final archive = buildV2Archive(
      textRecords: [
        {
          'id': 'text-id',
          'name': 'voice',
          'hash': 'texthash',
          'format': 'txt',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
          'textLength': 1,
        },
      ],
      files: {
        'texts/texthash.txt': Uint8List.fromList([2])
      },
    );
    final zipPath =
        await writeArchive(archive, 'unreadable_unified_restore.zip');

    await expectLater(
      BackupService.restoreBackup(zipPath),
      throwsA(isA<StartupDataValidationUnavailable>()),
    );
  });

  test('structured-only legacy restore skips unified media scan', () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    BackupService.debugLegacyRestoreSnapshotForTesting = () async {
      throw FileSystemException('Media storage should not be scanned');
    };
    final archive = buildV2Archive(
      imageFolders: ['drafts'],
      dataParts: [DataParts.pictures, DataParts.settings],
      files: {
        'settings.json': Uint8List.fromList(utf8.encode('{}')),
      },
    );
    final zipPath = await writeArchive(archive, 'structured_only_legacy.zip');

    await BackupService.restoreBackup(
      zipPath,
      selection: BackupSelection.structuredOnly,
      skipMissingCategories: true,
    );
    expect(await Directory('$workDir/files/drafts').exists(), isFalse);
  });

  test('buffered legacy restore remaps empty folders around shared files',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      imageRecords: [
        {
          'id': 'image-id',
          'name': 'cover',
          'hash': 'imagehash',
          'format': 'jpg',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
        },
      ],
      audioFolders: ['cover.jpg'],
      files: {
        'pictures/imagehash.jpg': Uint8List.fromList([1])
      },
    );

    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(archive)),
      skipMissingCategories: true,
    );

    expect(await File('$workDir/files/cover.jpg').readAsBytes(), [1]);
    expect(await Directory('$workDir/files/cover.jpg (2)').exists(), isTrue);
    expect(await Directory('$workDir/files/cover.jpg').exists(), isFalse);
  });

  test('streaming legacy restore remaps empty folders around shared files',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      imageRecords: [
        {
          'id': 'image-id',
          'name': 'cover',
          'hash': 'imagehash',
          'format': 'jpg',
          'createdAt': DateTime(2026).toIso8601String(),
          'size': 1,
          'folder': '',
        },
      ],
      audioFolders: ['cover.jpg'],
      files: {
        'pictures/imagehash.jpg': Uint8List.fromList([1])
      },
    );
    final zipPath = await writeArchive(archive, 'shared_folder_target.zip');

    await BackupService.restoreBackup(zipPath, skipMissingCategories: true);

    expect(await File('$workDir/files/cover.jpg').readAsBytes(), [1]);
    expect(await Directory('$workDir/files/cover.jpg (2)').exists(), isTrue);
    expect(await Directory('$workDir/files/cover.jpg').exists(), isFalse);
  });

  test('legacy empty folder target cannot replace an unselected live file',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final protectedFile = File('$workDir/files/cover.jpg');
    await protectedFile.parent.create(recursive: true);
    await protectedFile.writeAsBytes([9]);
    final archive = buildV2Archive(
      audioFolders: ['cover.jpg'],
      files: const {},
    );
    final zipPath = await writeArchive(archive, 'unselected_folder_target.zip');
    const audioOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: true,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );

    await expectLater(
      BackupService.restoreBackup(
        zipPath,
        selection: audioOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await protectedFile.readAsBytes(), [9]);
  });

  test('buffered legacy restore preserves same shared folder across types',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      imageFolders: ['Drafts'],
      textFolders: ['drafts'],
      dataParts: [DataParts.pictures, DataParts.texts],
    );

    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(archive)),
      skipMissingCategories: true,
    );

    expect(await Directory('$workDir/files/Drafts').exists(), isTrue);
    expect(await Directory('$workDir/files/drafts').exists(), isFalse);
  });

  test('streaming legacy restore preserves same shared folder across types',
      () async {
    DirectoryMode.unified = true;
    DirectoryMode.enabled = true;
    final archive = buildV2Archive(
      imageFolders: ['Drafts'],
      textFolders: ['drafts'],
      dataParts: [DataParts.pictures, DataParts.texts],
    );
    final zipPath = await writeArchive(archive, 'shared_folder_dedup.zip');

    await BackupService.restoreBackup(zipPath, skipMissingCategories: true);

    expect(await Directory('$workDir/files/Drafts').exists(), isTrue);
    expect(await Directory('$workDir/files/drafts').exists(), isFalse);
  });

  // ==================================================================
  // 选择性恢复：未勾选类别保持原样
  // ==================================================================

  test('restoreBackup with selection skips unselected categories', () async {
    final videoBytes = Uint8List.fromList([1, 2, 3, 4]);
    final textBytes = Uint8List.fromList(utf8.encode('selected text'));
    final archive = buildV2Archive(
      videoRecords: [
        {
          'id': 'v_skip',
          'name': 'v_skip',
          'hash': 'v_skip',
          'format': 'mp4',
          'createdAt': DateTime.now().toIso8601String(),
          'size': videoBytes.length,
          'folder': '',
        },
      ],
      textRecords: [
        {
          'id': 't_keep',
          'name': 't_keep',
          'hash': 't_keep',
          'format': 'txt',
          'createdAt': DateTime.now().toIso8601String(),
          'size': textBytes.length,
          'folder': '',
          'textLength': textBytes.length,
        },
      ],
      files: {'videos/v_skip.mp4': videoBytes, 'texts/t_keep.txt': textBytes},
    );
    final zipPath = await writeArchive(archive, 'selective.zip');

    // 只勾选文本
    const selection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: true,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    await BackupService.restoreBackup(zipPath, selection: selection);

    // 未选中的视频：文件与记录都不应出现
    expect(
      await readBackupFile('videos', 'v_skip.mp4'),
      isNull,
      reason: '未勾选的视频类别不得恢复文件',
    );
    expect(
      await ManifestDatabase.getAllVideoRecords(),
      isEmpty,
      reason: '未勾选的视频类别不得恢复记录',
    );

    // 选中的文本：文件与记录都恢复
    final restoredText = await readBackupFile('texts', 't_keep.txt');
    expect(restoredText, equals(textBytes));
    final textRecords = await ManifestDatabase.getAllTextRecords();
    expect(textRecords, isEmpty,
        reason: 'Directory restores do not restore retired media indexes');
  });

  // ==================================================================
  // 校验失败（验证先于删除）：不碰已有数据
  // ==================================================================

  test(
    'invalid backup throws BackupValidationException and keeps data intact',
    () async {
      // 已有数据（文件 + 偏好设置）
      await writeBackupFile(
        'texts',
        'keep.txt',
        Uint8List.fromList(utf8.encode('KEEP')),
      );
      SharedPreferences.setMockInitialValues({'theme': 'light'});

      final garbagePath = '$workDir/garbage.zip';
      await File(
        garbagePath,
      ).writeAsBytes(Uint8List.fromList(List.generate(1024, (i) => i % 256)));

      await expectLater(
        BackupService.restoreBackup(garbagePath),
        throwsA(isA<BackupValidationException>()),
      );

      // 校验失败发生在删除之前：已有数据必须原样保留
      final kept = await readBackupFile('texts', 'keep.txt');
      expect(utf8.decode(kept!), equals('KEEP'), reason: '校验失败的备份不得删除任何已有数据');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('theme'), equals('light'));
    },
  );

  test('restoreBackup rejects a zip without manifest.json', () async {
    final archive = Archive();
    archive.addFile(ArchiveFile('stroom_manifest.json', 2, utf8.encode('{}')));
    final zipPath = await writeArchive(archive, 'no_manifest.zip');

    await expectLater(
      BackupService.restoreBackup(zipPath),
      throwsA(isA<BackupValidationException>()),
    );
  });

  // ==================================================================
  // ZIP64 目录（>4GB 备份的大文件格式）：合成 zip64 EOCD + zip64 extra
  // ==================================================================

  test('restoreBackup parses zip64 end-of-central-directory', () async {
    // 手工合成：1 个普通条目（manifest.json）+ 1 个 zip64 条目
    // （local/central 尺寸与偏移字段全部置 0xFFFFFFFF，值放入 zip64 extra）。
    final manifestContent = utf8.encode(
      '{"version":2,"createdAt":"2026-01-01T00:00:00","appVersion":"test"}',
    );
    final binContent = Uint8List.fromList('ZIP64-CONTENT'.codeUnits);

    final b = BytesBuilder(copy: false);

    // ---- 条目 1：manifest.json（普通 store 条目）----
    final mName = utf8.encode('manifest.json');
    writeLocalHeader(
      b,
      mName,
      manifestContent.length,
      crc32: _zipCrc32(manifestContent),
    );
    b.add(manifestContent);

    // ---- 条目 2：pictures/zip64.bin（zip64 尺寸/偏移）----
    final zName = utf8.encode('pictures/zip64.bin');
    final binOffset = b.length;
    writeLocalHeader(
      b,
      zName,
      binContent.length,
      zip64Sizes: true,
      crc32: _zipCrc32(binContent),
    );
    b.add(binContent);

    // ---- 中央目录（zip64 条目在前，普通条目在后）----
    final cdOffset = b.length;
    writeCfh(
      b,
      'pictures/zip64.bin',
      binContent.length,
      binContent.length,
      binOffset,
      zip64Fields: true,
      crc32: _zipCrc32(binContent),
    );
    writeCfh(
      b,
      'manifest.json',
      manifestContent.length,
      manifestContent.length,
      0,
      crc32: _zipCrc32(manifestContent),
    );

    final cdSize = b.length - cdOffset;
    final zip64EocdOffset = b.length;

    // ---- zip64 EOCD（56 字节）----
    b.add(_le32(0x06064b50));
    b.add(_le64(44)); // size of remainder
    b.add(_le16(45));
    b.add(_le16(45));
    b.add(_le32(0));
    b.add(_le32(0));
    b.add(_le64(2)); // entries on disk
    b.add(_le64(2)); // total entries
    b.add(_le64(cdSize));
    b.add(_le64(cdOffset));

    // ---- zip64 EOCD locator（20 字节）----
    b.add(_le32(0x07064b50));
    b.add(_le32(0));
    b.add(_le64(zip64EocdOffset));
    b.add(_le32(1));

    // ---- 普通 EOCD（字段全部 maxed，强制走 zip64 分支）----
    writeEocd(b, entryCount: 0xFFFF, cdSize: 0xFFFFFFFF, cdOffset: 0xFFFFFFFF);

    final zipPath = '$workDir/zip64.zip';
    await File(zipPath).writeAsBytes(b.takeBytes(), flush: true);

    await BackupService.restoreBackup(zipPath);

    final restored = await readBackupFile('pictures', 'zip64.bin');
    expect(restored, equals(binContent), reason: 'zip64 中央目录条目必须被正确解析与流式恢复');
  });

  // ==================================================================
  // 恢复前的条目校验：损坏的条目不得导致已选类别被提前删除。
  // ==================================================================

  test('corrupt binary entry is rejected before restore mutation', () async {
    // manifest 和 stroom_manifest 合法；视频条目是合法但尺寸不符的
    // deflate 流。预检必须在删除现有数据前将其作为无效备份拒绝。
    final manifestContent = utf8.encode(
      '{"version":2,"createdAt":"2026-01-01T00:00:00","appVersion":"test"}',
    );
    final dbContent = utf8.encode(
      jsonEncode({
        'image_records': <Map<String, dynamic>>[],
        'audio_records': <Map<String, dynamic>>[],
        'video_records': <Map<String, dynamic>>[],
        'text_records': <Map<String, dynamic>>[],
        'folders': <String>[],
      }),
    );
    // 一个合法但内容极短的 raw deflate 流（解压后 5 字节）
    final shortContent = utf8.encode('SHORT');
    final shortDeflate = Uint8List.fromList(
      ZLibCodec(raw: true).encode(shortContent),
    );

    final b = BytesBuilder(copy: false);
    final mName = utf8.encode('manifest.json');
    writeLocalHeader(
      b,
      mName,
      manifestContent.length,
      crc32: _zipCrc32(manifestContent),
    );
    b.add(manifestContent);
    final dbName = utf8.encode('stroom_manifest.json');
    writeLocalHeader(b, dbName, dbContent.length, crc32: _zipCrc32(dbContent));
    b.add(dbContent);
    final vName = utf8.encode('videos/corrupt.mp4');
    final videoOffset = b.length;
    writeLocalHeader(
      b,
      vName,
      shortDeflate.length,
      crc32: _zipCrc32(shortContent),
      method: 8,
    );
    b.add(shortDeflate);

    final cdOffset = b.length;
    writeCfh(
      b,
      'manifest.json',
      manifestContent.length,
      manifestContent.length,
      0,
      crc32: _zipCrc32(manifestContent),
    );
    writeCfh(
      b,
      'stroom_manifest.json',
      dbContent.length,
      dbContent.length,
      mName.length + 30 + manifestContent.length,
      crc32: _zipCrc32(dbContent),
    );
    writeCfh(
      b,
      'videos/corrupt.mp4',
      shortDeflate.length,
      1000000,
      videoOffset,
      method: 8,
      crc32: _zipCrc32(shortContent),
    );
    final cdSize = b.length - cdOffset;
    writeEocd(b, entryCount: 3, cdSize: cdSize, cdOffset: cdOffset);

    final zipPath = '$workDir/corrupt_binary.zip';
    await File(zipPath).writeAsBytes(b.takeBytes(), flush: true);

    await expectLater(
      BackupService.restoreBackup(zipPath),
      throwsA(isA<BackupValidationException>()),
    );
  });

  test(
    'truncated deflate stream is rejected instead of silent partial restore',
    () async {
      // 截断的 deflate 流：dart:io zlib 不会报错，只输出已解压的部分 ——
      // 解压字节数与中央目录声明不符时必须失败，禁止静默恢复半个文件。
      final fullData = Uint8List.fromList(
        List<int>.generate(128 * 1024, (i) => i % 251),
      );
      final fullDeflate = Uint8List.fromList(
        ZLibCodec(raw: true).encode(fullData),
      );
      // 截掉一半压缩数据
      final truncated = Uint8List.fromList(
        fullDeflate.sublist(0, fullDeflate.length ~/ 2),
      );

      final manifestContent = utf8.encode(
        '{"version":2,"createdAt":"2026-01-01T00:00:00","appVersion":"test"}',
      );
      final dbContent = utf8.encode(
        jsonEncode({
          'image_records': <Map<String, dynamic>>[],
          'audio_records': <Map<String, dynamic>>[],
          'video_records': <Map<String, dynamic>>[],
          'text_records': <Map<String, dynamic>>[],
          'folders': <String>[],
        }),
      );

      final b = BytesBuilder(copy: false);
      final mName = utf8.encode('manifest.json');
      writeLocalHeader(
        b,
        mName,
        manifestContent.length,
        crc32: _zipCrc32(manifestContent),
      );
      b.add(manifestContent);
      final dbName = utf8.encode('stroom_manifest.json');
      writeLocalHeader(
        b,
        dbName,
        dbContent.length,
        crc32: _zipCrc32(dbContent),
      );
      b.add(dbContent);
      final vName = utf8.encode('videos/truncated.mp4');
      final videoOffset = b.length;
      writeLocalHeader(
        b,
        vName,
        truncated.length,
        crc32: _zipCrc32(fullData),
        method: 8,
      );
      b.add(truncated);

      final cdOffset = b.length;
      writeCfh(
        b,
        'manifest.json',
        manifestContent.length,
        manifestContent.length,
        0,
        crc32: _zipCrc32(manifestContent),
      );
      writeCfh(
        b,
        'stroom_manifest.json',
        dbContent.length,
        dbContent.length,
        mName.length + 30 + manifestContent.length,
        crc32: _zipCrc32(dbContent),
      );
      writeCfh(
        b,
        'videos/truncated.mp4',
        truncated.length,
        fullData.length,
        videoOffset,
        method: 8,
        crc32: _zipCrc32(fullData),
      );
      final cdSize = b.length - cdOffset;
      writeEocd(b, entryCount: 3, cdSize: cdSize, cdOffset: cdOffset);

      final zipPath = '$workDir/truncated_deflate.zip';
      await File(zipPath).writeAsBytes(b.takeBytes(), flush: true);

      await expectLater(
        BackupService.restoreBackup(zipPath),
        throwsA(isA<BackupValidationException>()),
      );
      // 绝不允许出现半个文件
      expect(await readBackupFile('videos', 'truncated.mp4'), isNull);
    },
  );

  // ==================================================================
  // zip-slip 防护：含 `..` 路径段的条目名不得逃逸出应用数据目录
  // ==================================================================

  test(
    'restoreBackup skips entries with unsafe path segments (zip-slip guard)',
    () async {
      final archive = buildV2Archive(
        files: {
          'attachments/../../evil.txt': Uint8List.fromList(utf8.encode('EVIL')),
          // 绝对/根路径段：p.join 会把它当作路径重置（Windows 上逃逸）
          'pictures/C:/evil.txt': Uint8List.fromList(utf8.encode('EVIL2')),
          r'videos/\evil.txt': Uint8List.fromList(utf8.encode('EVIL3')),
        },
      );
      final zipPath = await writeArchive(archive, 'zip_slip.zip');

      // 不崩溃、正常完成，且恶意条目都被跳过
      await BackupService.restoreBackup(zipPath);

      expect(
        await readBackupFile('attachments', '../../evil.txt'),
        isNull,
        reason: '含 .. 路径段的条目必须被跳过',
      );
      expect(
        await readBackupFile('pictures', 'C:/evil.txt'),
        isNull,
        reason: '绝对路径条目必须被跳过',
      );
      expect(
        await readBackupFile('videos', r'\evil.txt'),
        isNull,
        reason: '根路径条目必须被跳过',
      );
    },
  );

  // ==================================================================
  // 物理截断的文件（数据区被砍）：解析阶段必须校验失败
  // ==================================================================

  test('restoreBackup rejects a physically truncated zip', () async {
    final archive = buildV2Archive(
      videoRecords: [
        {
          'id': 'v_trunc',
          'name': 'v_trunc',
          'hash': 'v_trunc',
          'format': 'mp4',
          'createdAt': DateTime.now().toIso8601String(),
          'size': 4096,
          'folder': '',
        },
      ],
      files: {
        'videos/v_trunc.mp4': Uint8List.fromList(
          List<int>.generate(4096, (i) => i % 256),
        ),
      },
    );
    final zipPath = await writeArchive(archive, 'truncated_file.zip');
    final full = await File(zipPath).readAsBytes();
    // 整体截断到一半：中央目录偏移超出文件范围，解析阶段必须失败
    await File(zipPath)
        .writeAsBytes(Uint8List.fromList(full.sublist(0, full.length ~/ 2)));

    await expectLater(
      BackupService.restoreBackup(zipPath),
      throwsA(isA<BackupValidationException>()),
    );
  });

  // ==================================================================
  // 恰好 65535 个条目的非 ZIP64 归档：EOCD 满值应回退到 32 位字段
  // ==================================================================

  test(
    'restoreBackup falls back to 32-bit EOCD for exactly 65535 entries',
    () async {
      // 手工合成：1 个真实 manifest 条目 + 65534 个只存在于中央目录的
      // 占位条目（不会匹配已知目录，恢复时被跳过）。EOCD 条目数恰好
      // 是 0xFFFF —— 这是合法值而非 ZIP64 溢出，定位器缺失时应回退。
      final manifestContent = utf8.encode(
        '{"version":2,"createdAt":"2026-01-01T00:00:00","appVersion":"test"}',
      );

      final b = BytesBuilder(copy: false);
      final mName = utf8.encode('manifest.json');
      writeLocalHeader(
        b,
        mName,
        manifestContent.length,
        crc32: _zipCrc32(manifestContent),
      );
      b.add(manifestContent);

      final cdOffset = b.length;
      writeCfh(
        b,
        'manifest.json',
        manifestContent.length,
        manifestContent.length,
        0,
        crc32: _zipCrc32(manifestContent),
      );
      for (var i = 0; i < 65534; i++) {
        final name = 'f${i.toString().padLeft(5, '0')}';
        final nameB = utf8.encode(name);
        b.add(_le32(0x02014b50));
        b.add(_le16(0x0314));
        b.add(_le16(20));
        b.add(_le16(0));
        b.add(_le16(0));
        b.add(_le16(0));
        b.add(_le16(0));
        b.add(_le32(0));
        b.add(_le32(1));
        b.add(_le32(1));
        b.add(_le16(nameB.length));
        b.add(_le16(0));
        b.add(_le16(0));
        b.add(_le16(0));
        b.add(_le16(0));
        b.add(_le32(0));
        b.add(_le32(0));
        b.add(nameB);
      }
      final cdSize = b.length - cdOffset;
      writeEocd(b, entryCount: 65535, cdSize: cdSize, cdOffset: cdOffset);

      final zipPath = '$workDir/65535_entries.zip';
      await File(zipPath).writeAsBytes(b.takeBytes(), flush: true);

      // 能解析（回退 32 位字段）、manifest 校验通过、占位条目被跳过
      await BackupService.restoreBackup(zipPath);
    },
  );

  // ==================================================================
  // 真实生产路径（关闭测试模式）：分块 dart:io 落盘
  // ==================================================================

  test(
    'restoreBackup works on the production path (chunked dart:io writes)',
    () async {
      // 生成大文件备份（生产流式创建）
      final rng = Random(2024);
      final size = 6 * 1024 * 1024;
      final data = Uint8List(size);
      for (var i = 0; i < size; i++) {
        data[i] = rng.nextInt(256);
      }
      // 带当前数据格式版本号：备份中包含后，恢复后的迁移为 no-op，
      // 避免在无插件测试环境触发数据安全检查（与生产一致：备份自带版本记录）。
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode(DataParts.currentVersions),
      });
      // Keep production writes and rollback away from other suites' videos.
      final previousPathProvider = PathProviderPlatform.instance;
      final appDir = '$workDir/production_app_data';
      PathProviderPlatform.instance = _RestoreTestPathProvider(appDir);
      AppStorage.resetCache();
      addTearDown(() {
        PathProviderPlatform.instance = previousPathProvider;
        AppStorage.resetCache();
      });
      await Directory('$appDir/videos').create(recursive: true);
      expect(await AppStorage.directory, appDir);
      final videoPath = '$appDir/videos/prod_big.mp4';
      await File(videoPath).writeAsBytes(data, flush: true);

      await ManifestDatabase.clearAllData();
      await ManifestDatabase.insertVideoRecord({
        'id': 'prod_big',
        'name': 'prod_big',
        'hash': 'prod_big',
        'format': 'mp4',
        'createdAt': DateTime.now().toIso8601String(),
        'size': size,
        'folder': '',
      });

      // 关闭测试模式 → 走真实生产路径（磁盘文件进备份计划 + 后台 isolate）
      WebFileStore.disableTestMode();
      addTearDown(() {
        ManifestDatabase.enableTestMode();
      });

      final zipPath = '$workDir/prod_backup.zip';
      await BackupService.createBackup(outputPath: zipPath);

      // 先清掉目标文件，再走真实生产恢复路径（分块 dart:io 落盘）
      if (await File(videoPath).exists()) {
        await File(videoPath).delete();
      }

      // A stale manifest record can refer to a file that was already absent.
      // A failed restore must keep that absent-file state when rolling back.
      BackupService.beforeRestoreBinaryPublishForTesting = (_) {
        BackupService.beforeRestoreBinaryPublishForTesting = null;
        throw StateError('injected production restore publish failure');
      };
      addTearDown(() {
        BackupService.beforeRestoreBinaryPublishForTesting = null;
      });
      await expectLater(
        BackupService.restoreBackup(zipPath, skipMissingCategories: true),
        throwsA(isA<StateError>()),
      );
      expect(
        await File(videoPath).exists(),
        isFalse,
        reason: 'rollback must preserve the previously absent media file',
      );
      final recordsAfterRollback = await ManifestDatabase.getAllVideoRecords();
      expect(recordsAfterRollback, hasLength(1));
      expect(recordsAfterRollback.single['id'], 'prod_big');

      await BackupService.restoreBackup(zipPath, skipMissingCategories: true);

      final restoredFile = File(videoPath);
      expect(
        await restoredFile.exists(),
        isTrue,
        reason: '生产路径恢复必须把大文件写回应用数据目录',
      );
      final restoredBytes = await restoredFile.readAsBytes();
      expect(restoredBytes, equals(data), reason: '生产路径（分块 dart:io 落盘）不得损坏大文件');
    },
  );
}

// ---- 手工合成 ZIP 的小端字节工具 ----

/// 写 ZIP 本地文件头（store 或 deflate，可选 zip64 满值尺寸）。
void writeLocalHeader(
  BytesBuilder b,
  Uint8List name,
  int dataLen, {
  required int crc32,
  bool zip64Sizes = false,
  int method = 0,
}) {
  b.add(_le32(0x04034b50));
  b.add(_le16(20)); // version needed
  b.add(_le16(0)); // flags
  b.add(_le16(method));
  b.add(_le16(0));
  b.add(_le16(0));
  b.add(_le32(crc32));
  if (zip64Sizes) {
    b.add(_le32(0xFFFFFFFF));
    b.add(_le32(0xFFFFFFFF));
  } else {
    b.add(_le32(dataLen));
    b.add(_le32(dataLen));
  }
  b.add(_le16(name.length));
  b.add(_le16(0)); // extra
  b.add(name);
}

/// 写 ZIP 中央目录条目（store 或 deflate，可选 zip64 extra）。
void writeCfh(
  BytesBuilder b,
  String name,
  int comp,
  int uncomp,
  int offset, {
  required int crc32,
  bool zip64Fields = false,
  int method = 0,
}) {
  final nameB = utf8.encode(name);
  b.add(_le32(0x02014b50));
  b.add(_le16(0x0314)); // version made by
  b.add(_le16(20));
  b.add(_le16(0)); // flags
  b.add(_le16(method));
  b.add(_le16(0));
  b.add(_le16(0));
  b.add(_le32(crc32));
  if (zip64Fields) {
    b.add(_le32(0xFFFFFFFF));
    b.add(_le32(0xFFFFFFFF));
  } else {
    b.add(_le32(comp));
    b.add(_le32(uncomp));
  }
  b.add(_le16(nameB.length));
  b.add(_le16(zip64Fields ? 28 : 0)); // extra len
  b.add(_le16(0)); // comment len
  b.add(_le16(0)); // disk
  b.add(_le16(0)); // internal attrs
  b.add(_le32(0)); // external attrs
  b.add(_le32(zip64Fields ? 0xFFFFFFFF : offset)); // local header offset
  b.add(nameB);
  if (zip64Fields) {
    b.add(_le16(0x0001)); // zip64 extra id
    b.add(_le16(24)); // data size
    b.add(_le64(uncomp));
    b.add(_le64(comp));
    b.add(_le64(offset));
  }
}

/// 写 ZIP End Of Central Directory（22 字节 + 可选注释）。
void writeEocd(
  BytesBuilder b, {
  required int entryCount,
  required int cdSize,
  required int cdOffset,
}) {
  b.add(_le32(0x06054b50));
  b.add(_le16(0));
  b.add(_le16(0));
  b.add(_le16(entryCount));
  b.add(_le16(entryCount));
  b.add(_le32(cdSize));
  b.add(_le32(cdOffset));
  b.add(_le16(0)); // comment len
}

Uint8List _le16(int v) => Uint8List.fromList([v & 0xff, (v >> 8) & 0xff]);

int _zipCrc32(List<int> bytes) {
  var checksum = 0xffffffff;
  for (final byte in bytes) {
    checksum ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      checksum =
          (checksum & 1) != 0 ? (checksum >> 1) ^ 0xedb88320 : checksum >> 1;
    }
  }
  return (checksum ^ 0xffffffff) & 0xffffffff;
}

Uint8List _le32(int v) => Uint8List.fromList([
      v & 0xff,
      (v >> 8) & 0xff,
      (v >> 16) & 0xff,
      (v >> 24) & 0xff,
    ]);

Uint8List _le64(int v) {
  final b = Uint8List(8);
  for (var i = 0; i < 8; i++) {
    b[i] = (v >> (8 * i)) & 0xff;
  }
  return b;
}
