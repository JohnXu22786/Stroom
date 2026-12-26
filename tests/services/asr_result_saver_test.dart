import '../support/directory_fixtures.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/task_provider.dart';
import 'package:stroom/services/asr_result_saver.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/text_manifest.dart';

void main() {
  useTestDirectories();
  late Directory directory;
  late BackgroundTaskNotifier notifier;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    directory = await Directory.systemTemp.createTemp('asr_result_saver_');
    BackgroundTaskNotifier.debugStorageDirectoryOverride = directory.path;
    notifier = BackgroundTaskNotifier();
    await TextManifest.addFolder('captured-folder');
  });

  tearDown(() async {
    if (notifier.mounted) notifier.dispose();
    await notifier.pendingPersistence;
    BackgroundTaskNotifier.debugStorageDirectoryOverride = null;
    await directory.delete(recursive: true);
  });

  test(
    'saving the same ASR output twice creates two independent files',
    () async {
      final firstTaskId = notifier.addTask(
        type: BackgroundTaskType.asr,
        title: 'first retry',
      );
      await AsrResultSaver(
        taskId: firstTaskId,
        notifier: notifier,
        title: 'same transcript',
        folder: 'captured-folder',
        cancelToken: CancelToken(),
        onSaved: () {},
      ).saveResult('same transcript', format: 'txt');

      final secondTaskId = notifier.addTask(
        type: BackgroundTaskType.asr,
        title: 'second retry',
      );
      await AsrResultSaver(
        taskId: secondTaskId,
        notifier: notifier,
        title: 'same transcript',
        folder: 'captured-folder',
        cancelToken: CancelToken(),
        onSaved: () {},
      ).saveResult('same transcript', format: 'txt');

      expect(await TextManifest.loadRecords(), hasLength(2));
      expect(notifier.taskById(secondTaskId)!.status, TaskStatus.completed);
    },
  );

  test('saving the same ASR output preserves external changes', () async {
    const transcript = 'repairable transcript';
    final firstTaskId = notifier.addTask(
      type: BackgroundTaskType.asr,
      title: 'first retry',
    );
    final path = await AsrResultSaver(
      taskId: firstTaskId,
      notifier: notifier,
      title: transcript,
      folder: 'captured-folder',
      cancelToken: CancelToken(),
      onSaved: () {},
    ).saveResult(transcript, format: 'txt');
    final record = (await TextManifest.loadRecords()).single;
    await putText(
      TextManifest.library,
      record.storageFileName,
      'stale file contents',
    );

    final secondTaskId = notifier.addTask(
      type: BackgroundTaskType.asr,
      title: 'second retry',
    );
    final repairedPath = await AsrResultSaver(
      taskId: secondTaskId,
      notifier: notifier,
      title: transcript,
      folder: 'captured-folder',
      cancelToken: CancelToken(),
      onSaved: () {},
    ).saveResult(transcript, format: 'txt');

    expect(repairedPath, isNot(path));
    expect(
      await TextManifest.readText(record.storageFileName),
      'stale file contents',
    );
    expect(await File(repairedPath).readAsString(), transcript);
    expect(await TextManifest.loadRecords(), hasLength(2));
    expect(notifier.taskById(secondTaskId)!.status, TaskStatus.completed);
  });

  test('saving the same ASR output preserves an invalid UTF-8 file', () async {
    const transcript = 'repair invalid UTF-8 before publishing';
    final firstTaskId = notifier.addTask(
      type: BackgroundTaskType.asr,
      title: 'first retry',
    );
    final path = await AsrResultSaver(
      taskId: firstTaskId,
      notifier: notifier,
      title: transcript,
      folder: 'captured-folder',
      cancelToken: CancelToken(),
      onSaved: () {},
    ).saveResult(transcript, format: 'txt');
    final record = (await TextManifest.loadRecords()).single;
    await putBytes(
      TextManifest.library,
      record.storageFileName,
      Uint8List.fromList([0xC3, 0x28]),
    );

    final secondTaskId = notifier.addTask(
      type: BackgroundTaskType.asr,
      title: 'second retry',
    );
    final repairedPath = await AsrResultSaver(
      taskId: secondTaskId,
      notifier: notifier,
      title: transcript,
      folder: 'captured-folder',
      cancelToken: CancelToken(),
      onSaved: () {},
    ).saveResult(transcript, format: 'txt');

    expect(repairedPath, isNot(path));
    expect(await TextManifest.readFile(record.id), [0xC3, 0x28]);
    expect(await File(repairedPath).readAsString(), transcript);
    expect(await TextManifest.loadRecords(), hasLength(2));
    expect(notifier.taskById(secondTaskId)!.status, TaskStatus.completed);
  });

  test(
    'identical output with a different title keeps the second name',
    () async {
      const transcript = 'shared transcript text';
      for (final title in ['First recording', 'Second recording']) {
        final taskId = notifier.addTask(
          type: BackgroundTaskType.asr,
          title: title,
        );
        await AsrResultSaver(
          taskId: taskId,
          notifier: notifier,
          title: title,
          folder: 'captured-folder',
          cancelToken: CancelToken(),
          onSaved: () {},
        ).saveResult(transcript, format: 'txt');
      }

      final records = await TextManifest.loadRecords();
      expect(records, hasLength(2));
      expect(records.map((record) => record.name).toSet(), {
        'First recording',
        'Second recording',
      });
    },
  );

  test('rollback leaves another format with identical bytes intact', () async {
    const transcript = 'shared content';
    final subtitle = await TextManifest.library.save(
      'captured-folder',
      'retry',
      'srt',
      Uint8List.fromList(transcript.codeUnits),
    );
    final taskId = notifier.addTask(
      type: BackgroundTaskType.asr,
      title: 'retry',
    );
    final saver = AsrResultSaver(
      taskId: taskId,
      notifier: notifier,
      title: 'retry',
      folder: 'captured-folder',
      cancelToken: CancelToken(),
      onSaved: () {},
    );
    readTextBytes = (path) async => throw StateError('verification failed');
    await expectLater(
      saver.saveResult(transcript, format: 'txt'),
      throwsStateError,
    );
    readTextBytes = null;
    expect((await TextManifest.loadRecords()).single.id, subtitle.id);
    expect(await TextManifest.readText(subtitle.id), transcript);
  });
}
