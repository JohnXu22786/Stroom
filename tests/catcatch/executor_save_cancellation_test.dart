// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/catcatch/engine/executor_save.dart';
import 'package:stroom/catcatch/engine/task_executor.dart';
import 'package:stroom/catcatch/models/catcatch_task.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/task_flow/services/block_executors/catcatch_output_registrator.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/video_manifest.dart';

class _Documents extends PathProviderPlatform {
  _Documents(this.path);
  final String path;
  Completer<void>? entered;
  Completer<void>? release;

  @override
  Future<String> getApplicationDocumentsPath() async {
    final pending = release;
    if (pending != null) {
      release = null;
      entered?.complete();
      await pending.future;
    }
    return path;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late PathProviderPlatform previous;
  late _Documents documents;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    ManifestDatabase.beforeWebDataReadForTesting = null;
    ManifestDatabase.beforeWebDataSaveForTesting = null;
    directory = await Directory.systemTemp.createTemp('catcatch_save_cancel_');
    previous = PathProviderPlatform.instance;
    documents = _Documents(directory.path);
    PathProviderPlatform.instance = documents;
    AppStorage.resetCache();
  });

  tearDown(() async {
    ManifestDatabase.beforeWebDataReadForTesting = null;
    ManifestDatabase.beforeWebDataSaveForTesting = null;
    PathProviderPlatform.instance = previous;
    AppStorage.resetCache();
    await directory.delete(recursive: true);
  });

  test('cancel while save resolves storage leaves no completed copy', () async {
    final source =
        await File(p.join(directory.path, 'source.bin')).writeAsBytes(
      await File('tests/fixtures/catcatch/video_only.mp4').readAsBytes(),
    );
    final task = CatCatchTask(
      id: 'cancel-during-save',
      url: 'https://example.invalid/source',
      expectedDurationSec: 0,
      createdAt: DateTime.now(),
      downloadedFilePath: source.path,
      steps: [
        for (final type in StepType.values)
          type == StepType.saving
              ? StepStatus.pending(type)
              : StepStatus.done(type),
      ],
    );
    final token = CancelToken();
    final entered = Completer<void>();
    final release = Completer<void>();
    documents.entered = entered;
    documents.release = release;

    final run = TaskExecutor.retryFromStep(
      task: task,
      fromStep: StepType.saving,
      onUpdate: (_) {},
      cancelToken: token,
    );
    await entered.future.timeout(const Duration(seconds: 5));
    token.cancel();
    release.complete();

    expect(await run, isNull);
    expect(await source.exists(), isTrue);
    expect(
      await File(p.join(directory.path, 'catcatch', 'completed', 'source.bin'))
          .exists(),
      isFalse,
    );
  });

  CatCatchTask taskFor(String id, String path) => CatCatchTask(
        id: id,
        url: 'https://example.invalid/source',
        expectedDurationSec: 3,
        createdAt: DateTime.now(),
        downloadedFilePath: path,
        steps: [for (final type in StepType.values) StepStatus.pending(type)],
      );

  Future<String> save(
    CatCatchTask task, {
    CancelToken? token,
    Future<void> Function()? afterRecordAdded,
  }) =>
      executeSave(
        task: task,
        steps: List<StepStatus>.from(task.steps),
        sourcePath: task.downloadedFilePath,
        onUpdate: (_) {},
        cancelToken: token,
        afterRecordAdded: afterRecordAdded,
      );

  Future<List<int>> videoBytes(int tag) async {
    final fixture = await File(
      p.join('tests', 'fixtures', 'catcatch', 'video_only.mp4'),
    ).readAsBytes();
    // A valid trailing ISO free box gives each scenario a distinct hash.
    return [...fixture, 0, 0, 0, 9, ...'free'.codeUnits, tag];
  }

  Future<List<int>> audioOggBytes() =>
      File(p.join('tests', 'fixtures', 'catcatch', 'audio_only.ogg'))
          .readAsBytes();

  test(
    'cancel after video insertion rolls back record and completed copy',
    () async {
      final bytes = await videoBytes(1);
      final source =
          await File(p.join(directory.path, 'clip.mp4')).writeAsBytes(bytes);
      final token = CancelToken();
      final entered = Completer<void>();
      final release = Completer<void>();
      final pending = save(
        taskFor('video', source.path),
        token: token,
        afterRecordAdded: () async {
          entered.complete();
          await release.future;
        },
      );

      await entered.future.timeout(const Duration(seconds: 5));
      expect(await VideoManifest.loadRecords(), hasLength(1));
      token.cancel();
      release.complete();
      await expectLater(pending, throwsA(isA<Exception>()));

      expect(await VideoManifest.loadRecords(), isEmpty);
      expect(
        await File(p.join(directory.path, 'catcatch', 'completed', 'clip.mp4'))
            .exists(),
        isFalse,
      );
      expect(await source.readAsBytes(), bytes);
    },
  );

  test(
    'cancelled duplicate keeps the existing gallery owner and blob',
    () async {
      final bytes = await videoBytes(2);
      final original = await VideoManifest.library.save(
        '',
        'Original',
        'mp4',
        Uint8List.fromList(bytes),
      );
      final source = await File(p.join(directory.path, 'duplicate.mp4'))
          .writeAsBytes(bytes);
      final token = CancelToken();
      final entered = Completer<void>();
      final release = Completer<void>();
      final pending = save(
        taskFor('duplicate', source.path),
        token: token,
        afterRecordAdded: () async {
          entered.complete();
          await release.future;
        },
      );

      await entered.future.timeout(const Duration(seconds: 5));
      expect(await VideoManifest.loadRecords(), hasLength(2));
      token.cancel();
      release.complete();
      await expectLater(pending, throwsA(isA<Exception>()));

      final records = await VideoManifest.loadRecords();
      expect(records.map((record) => record.id), [original.id]);
      expect(await VideoManifest.readFile(original.id), bytes);
    },
  );

  test(
    'cancel in save progress callback rolls back the committed video',
    () async {
      final bytes = await videoBytes(3);
      final source = await File(p.join(directory.path, 'callback.mp4'))
          .writeAsBytes(bytes);
      final task = taskFor('callback', source.path);
      final token = CancelToken();

      await expectLater(
        executeSave(
          task: task,
          steps: List<StepStatus>.from(task.steps),
          sourcePath: source.path,
          onUpdate: (_) => token.cancel(),
          cancelToken: token,
        ),
        throwsA(isA<Exception>()),
      );

      expect(await VideoManifest.loadRecords(), isEmpty);
      expect(
        await File(
          p.join(directory.path, 'catcatch', 'completed', 'callback.mp4'),
        ).exists(),
        isFalse,
      );
    },
  );

  test(
    'cancel after Ogg audio insertion rolls back its gallery record',
    () async {
      final bytes = await audioOggBytes();
      final source =
          await File(p.join(directory.path, 'audio.ogg')).writeAsBytes(bytes);
      final token = CancelToken();
      final entered = Completer<void>();
      final release = Completer<void>();
      final pending = save(
        taskFor('audio', source.path),
        token: token,
        afterRecordAdded: () async {
          entered.complete();
          await release.future;
        },
      );

      await entered.future.timeout(const Duration(seconds: 5));
      expect(await VideoManifest.loadRecords(), isEmpty);
      expect(await FileManifest.loadRecords(), hasLength(1));
      token.cancel();
      release.complete();
      await expectLater(pending, throwsA(isA<Exception>()));

      expect(await VideoManifest.loadRecords(), isEmpty);
      expect(await FileManifest.loadRecords(), isEmpty);
    },
  );

  test(
    'flow fallback rolls back a record when its execution is cancelled',
    () async {
      final bytes = await videoBytes(10);
      final source =
          await File(p.join(directory.path, 'flow.mp4')).writeAsBytes(bytes);
      final task = taskFor('flow', source.path);
      final entered = Completer<void>();
      final release = Completer<void>();
      var current = true;
      final pending = registerFlowCatCatchOutput(
        source.path,
        task,
        isCurrent: () => current,
        afterRecordAdded: () async {
          entered.complete();
          await release.future;
        },
      );

      await entered.future.timeout(const Duration(seconds: 5));
      expect(await VideoManifest.loadRecords(), hasLength(1));
      current = false;
      release.complete();
      await expectLater(pending, throwsA(isA<Exception>()));

      expect(await VideoManifest.loadRecords(), isEmpty);
    },
  );
}
