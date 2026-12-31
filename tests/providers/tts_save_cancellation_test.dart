// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/task_references.dart';
import 'package:stroom/utils/file_record.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/locale_provider.dart';
import 'package:stroom/providers/tts_provider.dart';
import 'package:stroom/providers/task_provider.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/utils/audio_utils.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/file_manifest.dart';

class _ReplaceAudioAfterEdit extends DirectoryStore {
  _ReplaceAudioAfterEdit(
    String documentsPath, {
    required this.audioPath,
    this.replacement,
    this.companionBytes,
  }) : super.native('tts_audio', documentsPath: documentsPath);

  final String audioPath;
  final Uint8List? replacement;
  final Uint8List? companionBytes;
  bool audioEdited = false;
  bool replaced = false;
  bool companionCreated = false;
  String? publishedVersion;
  String? externalVersion;

  @override
  Future<String> edit(
    String path,
    Uint8List bytes, {
    required String source,
    required String before,
    required Future<void> Function(String) prepare,
    Uint8List? expectedBytes,
    String? expectedFingerprint,
    String? guardPath,
    String? guardVersion,
    Uint8List? guardBytes,
    String? guardFingerprint,
    Future<void> Function()? afterPrimaryGuardCheck,
  }) async {
    final result = await super.edit(
      path,
      bytes,
      source: source,
      before: before,
      prepare: prepare,
      expectedBytes: expectedBytes,
      expectedFingerprint: expectedFingerprint,
      guardPath: guardPath,
      guardVersion: guardVersion,
      guardBytes: guardBytes,
      guardFingerprint: guardFingerprint,
      afterPrimaryGuardCheck: afterPrimaryGuardCheck,
    );
    if (!audioEdited && path == audioPath) {
      audioEdited = true;
      publishedVersion = await version(path);
      final externalAudio = replacement;
      if (externalAudio != null) {
        replaced = true;
        final physicalPath = await nativePath(path);
        final file = File(physicalPath!);
        final modified = await file.lastModified();
        await file.writeAsBytes(externalAudio, flush: true);
        await file.setLastModified(modified);
        externalVersion = await version(path);
      }
      final externalCompanion = companionBytes;
      if (externalCompanion != null) {
        await write('$audioPath.txt', externalCompanion, exact: true);
        companionCreated = true;
      }
    }
    return result;
  }
}

class _Documents extends PathProviderPlatform {
  _Documents(this.path);

  final String path;

  @override
  Future<String> getApplicationDocumentsPath() async => path;
}

void main() {
  setUp(() => DirectoryMode.enabled = true);
  tearDown(() => DirectoryMode.enabled = false);
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late PathProviderPlatform previousDocuments;
  late ProviderContainer container;
  late TaskListNotifier notifier;
  late ProviderConfigItem providerConfig;
  final audio = pcmToWav(Uint8List.fromList([0, 0, 1, 0]));

  final modelConfig = ModelConfig(name: 'test', modelId: 'test');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    directory = await Directory.systemTemp.createTemp('tts_save_cancel_');
    previousDocuments = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Documents(directory.path);
    AppStorage.resetCache();

    providerConfig = ProviderConfigItem(
      providerName: 'test',
      host: 'https://example.invalid/speech',
      key: 'test-key',
    );
    container = ProviderContainer();
    notifier = container.read(taskListProvider.notifier);
    notifier.debugSynthesize = (_, __, ___) async => audio;
  });

  tearDown(() async {
    await DirectoryMode.settled;
    container.dispose();
    // Task persistence is launched without awaiting it by add/pause/remove.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    PathProviderPlatform.instance = previousDocuments;
    AppStorage.resetCache();
    await directory.delete(recursive: true);
  });

  Future<SynthesisTask> waitForStatus(String id, TaskStatus status) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (DateTime.now().isBefore(deadline)) {
      final task =
          container.read(taskListProvider).singleWhere((t) => t.id == id);
      if (task.status == status) return task;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('Task $id never reached $status');
  }

  Future<void> waitUntil(Future<bool> Function() predicate) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (DateTime.now().isBefore(deadline)) {
      if (await predicate()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('Save did not settle to the expected state');
  }

  test('task failure framing follows the selected app locale', () async {
    await container.read(localeProvider.notifier).setLocaleCode('zh_CN');
    notifier.debugSynthesize = (_, __, ___) async {
      throw DioException(
        requestOptions: RequestOptions(path: '/speech'),
        type: DioExceptionType.connectionTimeout,
      );
    };

    final timeoutId = notifier.addTask(
      title: 'Timeout speech',
      text: 'Synthesized user text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
    );
    final timeoutTask = await waitForStatus(timeoutId, TaskStatus.failed);
    expect(timeoutTask.error, '网络连接超时，请检查网络或 API 地址。');

    notifier.debugSynthesize = (_, __, ___) async {
      throw DioException(
        requestOptions: RequestOptions(path: '/speech'),
        type: DioExceptionType.connectionError,
        error: 'raw connection detail',
      );
    };
    final connectionId = notifier.addTask(
      title: 'Connection failure',
      text: 'Keep original text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
    );
    final connectionTask = await waitForStatus(connectionId, TaskStatus.failed);
    expect(connectionTask.error, '无法连接到服务器（raw connection detail）');

    notifier.debugSynthesize = (_, __, ___) async {
      throw DioException(
        requestOptions: RequestOptions(path: '/speech'),
        response: Response(
          requestOptions: RequestOptions(path: '/speech'),
          statusCode: 429,
          data: 'provider response body',
        ),
        type: DioExceptionType.badResponse,
        message: 'raw status diagnostic',
      );
    };
    final statusId = notifier.addTask(
      title: 'Rejected speech',
      text: 'Keep this user text unchanged',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
    );
    final statusTask = await waitForStatus(statusId, TaskStatus.failed);
    expect(
      statusTask.error,
      'API 返回错误 (HTTP 429: provider response body)\n'
      '原始错误：raw status diagnostic',
    );
    expect(statusTask.originalResponse, 'provider response body');

    await container.read(localeProvider.notifier).setLocaleCode('en_US');
    notifier.debugSynthesize = (_, __, ___) async {
      throw DioException(
        requestOptions: RequestOptions(path: '/speech'),
        type: DioExceptionType.connectionTimeout,
      );
    };
    final englishId = notifier.addTask(
      title: 'English timeout',
      text: 'English user text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
    );
    final englishTask = await waitForStatus(englishId, TaskStatus.failed);
    expect(
      englishTask.error,
      'Network connection timed out. Check your network or API address.',
    );
    notifier.debugSynthesize = (_, __, ___) async {
      throw SynthesisException(
        'TTS synthesis failed: raw provider failure',
        requestBody: 'original request payload',
        responseBody: 'raw provider response',
      );
    };
    final providerErrorId = notifier.addTask(
      title: 'Provider failure',
      text: 'Original synthesized text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
    );
    final providerFailure = await waitForStatus(
      providerErrorId,
      TaskStatus.failed,
    );
    expect(providerFailure.error, 'TTS synthesis failed: raw provider failure');
    expect(providerFailure.originalRequest, 'original request payload');
    expect(providerFailure.originalResponse, 'raw provider response');
  });

  test(
    'retry clears the previous completion timestamp while running',
    () async {
      final synthesisStarted = Completer<void>();
      final finishSynthesis = Completer<Uint8List>();
      notifier.debugSynthesize = (_, _, _) async {
        throw StateError('Initial synthesis failure');
      };
      final id = notifier.addTask(
        title: 'Failed speech',
        text: 'Retry this speech',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
      );
      final failedTask = await waitForStatus(id, TaskStatus.failed);
      expect(failedTask.completedAt, isNotNull);

      notifier.debugSynthesize = (_, _, _) {
        synthesisStarted.complete();
        return finishSynthesis.future;
      };

      notifier.retryTask(id);
      await synthesisStarted.future.timeout(const Duration(seconds: 5));

      final retriedTask = container.read(taskListProvider).single;
      expect(retriedTask.status, TaskStatus.running);
      expect(retriedTask.completedAt, isNull);

      finishSynthesis.complete(audio);
      await waitForStatus(id, TaskStatus.completed);
    },
  );

  test('TTS provider localizes cancellation failure framing', () async {
    final provider = CustomTTSProvider(
      baseUrl: 'https://example.invalid/speech',
      apiKey: 'test-key',
      locale: const Locale('zh', 'CN'),
    );
    final cancelToken = CancelToken()..cancel('raw cancellation detail');
    await expectLater(
      provider.synthesize('user text', cancelToken: cancelToken),
      throwsA(
        isA<SynthesisException>().having(
          (error) => error.message,
          'message',
          'TTS 合成失败：请求已取消\n原始错误：raw cancellation detail',
        ),
      ),
    );
  });

  test(
    'pausing during save removes audio, source text, and gallery record',
    () async {
      final enteredSave = Completer<void>();
      final releaseSave = Completer<void>();
      notifier.debugBeforeSaveCommit = () async {
        enteredSave.complete();
        await releaseSave.future;
      };

      final id = notifier.addTask(
        title: 'Canceled speech',
        text: 'Canceled source',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
      );
      await enteredSave.future.timeout(const Duration(seconds: 5));
      expect(await FileManifest.readFile('Canceled speech.wav'), isNotNull);
      expect(await FileManifest.readFile('Canceled speech.wav.txt'), isNotNull);
      expect(await FileManifest.loadRecords(), hasLength(1));

      notifier.pauseTask(id);
      releaseSave.complete();
      await waitForStatus(id, TaskStatus.paused);
      await waitUntil(
        () async =>
            (await FileManifest.loadRecords()).isEmpty &&
            await FileManifest.readFile('Canceled speech.wav') == null &&
            await FileManifest.readFile('Canceled speech.wav.txt') == null,
      );

      expect(await FileManifest.loadRecords(), isEmpty);
      expect(await FileManifest.readFile('Canceled speech.wav'), isNull);
      expect(await FileManifest.readFile('Canceled speech.wav.txt'), isNull);
      expect(container.read(taskListProvider).single.status, TaskStatus.paused);
    },
  );

  test(
    'lifecycle failure cancels active synthesis without saving output',
    () async {
      final synthesisStarted = Completer<CancelToken>();
      final finishSynthesis = Completer<Uint8List>();
      final synthesisFinished = Completer<void>();
      notifier.debugSynthesize = (_, _, cancelToken) async {
        synthesisStarted.complete(cancelToken);
        try {
          return await finishSynthesis.future;
        } finally {
          synthesisFinished.complete();
        }
      };

      final id = notifier.addTask(
        title: 'Interrupted speech',
        text: 'Interrupted source',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
      );
      final cancelToken = await synthesisStarted.future.timeout(
        const Duration(seconds: 5),
      );

      notifier.failAllRunningTasks(error: 'Application interrupted');

      expect(cancelToken.isCancelled, isTrue);
      expect(container.read(taskListProvider).single.status, TaskStatus.failed);
      finishSynthesis.complete(audio);
      await synthesisFinished.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(Duration.zero);

      final task = container.read(taskListProvider).single;
      expect(task.id, id);
      expect(task.status, TaskStatus.failed);
      expect(await FileManifest.loadRecords(), isEmpty);
      expect(await FileManifest.readFile('Canceled after insert.wav'), isNull);
      expect(
        await FileManifest.readFile('Canceled after insert.wav.txt'),
        isNull,
      );
    },
  );

  for (final persisted in [false, true]) {
    test(
      persisted
          ? 'persisted removal during gallery save rolls back its files'
          : 'removing a task after gallery insertion rolls back its files',
      () async {
        final enteredSave = Completer<void>();
        final releaseSave = Completer<void>();
        notifier.debugAfterSaveCommit = () async {
          enteredSave.complete();
          await releaseSave.future;
        };

        final id = notifier.addTask(
          title: 'Canceled after insert',
          text: 'Canceled source',
          providerConfig: providerConfig,
          modelConfig: modelConfig,
        );
        await enteredSave.future.timeout(const Duration(seconds: 5));
        expect(await FileManifest.loadRecords(), hasLength(1));

        if (persisted) {
          expect(await notifier.removeTasksPersisted([id]), isTrue);
        } else {
          notifier.removeTask(id);
        }
        releaseSave.complete();
        await waitUntil(
          () async =>
              (await FileManifest.loadRecords()).isEmpty &&
              await FileManifest.readFile('Canceled after insert.wav') ==
                  null &&
              await FileManifest.readFile('Canceled after insert.wav.txt') ==
                  null,
        );

        expect(container.read(taskListProvider), isEmpty);
      },
    );
  }

  test(
    'failed persisted removal keeps an ongoing gallery save intact',
    () async {
      final enteredSave = Completer<void>();
      final releaseSave = Completer<void>();
      notifier.debugAfterSaveCommit = () async {
        enteredSave.complete();
        await releaseSave.future;
      };
      final id = notifier.addTask(
        title: 'Kept speech',
        text: 'Kept source',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
      );
      await enteredSave.future.timeout(const Duration(seconds: 5));
      expect(await notifier.removeTasksPersisted(['absent']), isTrue);
      final file = File('${directory.path}/synthesis/tasks.json');
      final backup = File('${file.path}.bak');
      await file.rename(backup.path);
      await Directory(file.path).create();
      expect(await notifier.removeTasksPersisted([id]), isFalse);
      expect(container.read(taskListProvider).single.id, id);
      expect(
        (jsonDecode(await backup.readAsString()) as List).single['id'],
        id,
      );
      await Directory(file.path).delete();
      await backup.rename(file.path);
      releaseSave.complete();
      final task = await waitForStatus(id, TaskStatus.completed);
      expect(task.downloadedFilePath, isNotNull);
      expect(await FileManifest.readFile('Kept speech.wav'), audio);
      expect(await FileManifest.readFile('Kept speech.wav.txt'), isNotNull);
      expect(await FileManifest.loadRecords(), hasLength(1));
      expect(await notifier.removeTasksPersisted(['absent']), isTrue);
    },
  );

  test(
    'canceled duplicate save preserves an existing record and source',
    () async {
      final original = await FileManifest.library.save(
        '',
        'Original speech',
        'wav',
        audio,
        sourceText: utf8.encode('Original source'),
      );

      final enteredSave = Completer<void>();
      final releaseSave = Completer<void>();
      notifier.debugBeforeSaveCommit = () async {
        enteredSave.complete();
        await releaseSave.future;
      };
      final id = notifier.addTask(
        title: 'Canceled duplicate',
        text: 'Different source',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
      );
      await enteredSave.future.timeout(const Duration(seconds: 5));
      notifier.pauseTask(id);
      releaseSave.complete();
      await waitUntil(() async {
        final records = await FileManifest.loadRecords();
        final source = await FileManifest.readFile('Original speech.wav.txt');
        return records.length == 1 &&
            records.single.id == original.id &&
            source != null &&
            utf8.decode(source) == 'Original source';
      });

      expect(await FileManifest.readFile('Original speech.wav'), audio);
      expect(container.read(taskListProvider).single.status, TaskStatus.paused);
    },
  );

  test(
    'resumed save waits for canceled save cleanup of the same audio',
    () async {
      final firstEntered = Completer<void>();
      final secondEntered = Completer<void>();
      final secondSynthesized = Completer<void>();
      final releaseFirst = Completer<void>();
      final releaseSecond = Completer<void>();
      var synthesisCount = 0;
      var saveCount = 0;
      notifier.debugSynthesize = (_, __, ___) async {
        if (++synthesisCount == 2) secondSynthesized.complete();
        return audio;
      };
      notifier.debugBeforeSaveCommit = () async {
        if (++saveCount == 1) {
          firstEntered.complete();
          await releaseFirst.future;
        } else {
          secondEntered.complete();
          await releaseSecond.future;
        }
      };

      final id = notifier.addTask(
        title: 'Resumed speech',
        text: 'Resumed source',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
      );
      await firstEntered.future.timeout(const Duration(seconds: 5));
      notifier.pauseTask(id);
      notifier.resumeTask(id);
      await secondSynthesized.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final enteredBeforeCleanup = secondEntered.isCompleted;

      releaseFirst.complete();
      await secondEntered.future.timeout(const Duration(seconds: 5));
      releaseSecond.complete();
      await waitForStatus(id, TaskStatus.completed);
      expect(
        enteredBeforeCleanup,
        isFalse,
        reason: 'The resumed save must wait until the old save rolls back.',
      );
      expect(await FileManifest.readFile('Resumed speech.wav'), audio);
      expect(await FileManifest.readFile('Resumed speech.wav.txt'), isNotNull);
      expect(await FileManifest.loadRecords(), hasLength(1));
    },
  );

  test(
    'stale directory synthesis keeps replaced input bytes',
    () async {
      DirectoryMode.enabled = true;
      addTearDown(() => DirectoryMode.enabled = false);
      final old = await FileManifest.library.save('', 'old', 'wav', audio);
      final replacementVersion =
          await FileManifest.library.replacementVersion(old);
      final newer = Uint8List(20);
      await (await FileManifest.library.store).write(
        old.id,
        newer,
        replace: true,
      );
      final id = notifier.addTask(
        title: 'New/Speech',
        text: 'Hello',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
        replaceRecordId: old.id,
        replaceVersion: replacementVersion,
      );
      await waitForStatus(id, TaskStatus.failed);
      expect(await FileManifest.readFile('old.wav'), newer);
    },
  );

  test(
    'standalone task still saves a gallery record and source text',
    () async {
      await FileManifest.addFolder('Narration');
      final id = notifier.addTask(
        title: 'Saved speech',
        text: 'Saved source',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
        folder: 'Narration',
      );
      final task = await waitForStatus(id, TaskStatus.completed);

      expect(task.downloadedFilePath, isNotNull);
      expect(await FileManifest.readFile('Narration/Saved speech.wav'), audio);
      final records = await FileManifest.loadRecords();
      expect(records, hasLength(1));
      expect(records.single.name, 'Saved speech');
      expect(
        await FileManifest.readFile(records.single.textStoragePath),
        utf8.encode('Saved source'),
      );
      expect(records.single.folder, 'Narration');
      expect(
        await FileManifest.readFile('Narration/Saved speech.wav.txt'),
        isNotNull,
      );
    },
  );

  test(
    'cancelled regeneration keeps the original audio record and bytes',
    () async {
      final original = await FileManifest.library.save(
        '',
        'Original speech',
        'wav',
        audio,
        sourceText: utf8.encode('Original text'),
      );

      final synthesisStarted = Completer<void>();
      final finishSynthesis = Completer<Uint8List>();
      notifier.debugSynthesize = (_, __, ___) {
        synthesisStarted.complete();
        return finishSynthesis.future;
      };
      final taskId = notifier.addTask(
        title: original.name,
        text: 'Replacement text',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
        replaceRecordId: original.id,
        replaceVersion: await FileManifest.library.replacementVersion(original),
      );
      final task =
          container.read(taskListProvider).firstWhere((t) => t.id == taskId);
      expect(
        task.copyWith(status: TaskStatus.failed).replaceRecordId,
        original.id,
      );
      expect(SynthesisTask.fromMap(task.toMap()).replaceRecordId, original.id);
      await synthesisStarted.future;
      notifier.pauseTask(taskId);
      finishSynthesis.complete(pcmToWav(Uint8List.fromList([1, 2, 3, 4])));

      await waitForStatus(taskId, TaskStatus.paused);

      expect(
        (await FileManifest.loadRecords()).any(
          (record) => record.id == original.id,
        ),
        isTrue,
      );
      expect(await FileManifest.readFile(original.storageFileName), audio);
    },
  );

  test(
    'successful regeneration replaces audio and source at the original path',
    () async {
      final original = await FileManifest.library.save(
        '',
        'Original speech',
        'wav',
        audio,
        sourceText: utf8.encode('Original text'),
      );

      final replacementAudio = pcmToWav(Uint8List.fromList([1, 2, 3, 4]));
      final beforeCommit = Completer<void>();
      final allowCommit = Completer<void>();
      notifier.debugSynthesize = (_, __, ___) async => replacementAudio;
      notifier.debugBeforeSaveCommit = () async {
        beforeCommit.complete();
        await allowCommit.future;
      };

      final taskId = notifier.addTask(
        title: original.name,
        text: 'Replacement text',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
        replaceRecordId: original.id,
        replaceVersion: await FileManifest.library.replacementVersion(original),
      );
      await beforeCommit.future;

      expect(
        (await FileManifest.loadRecords()).any(
          (record) => record.id == original.id,
        ),
        isTrue,
      );
      expect(await FileManifest.readFile(original.storageFileName), audio);

      allowCommit.complete();
      final completed = await waitForStatus(taskId, TaskStatus.completed);
      final records = await FileManifest.loadRecords();
      expect(records, hasLength(1));
      expect(records.single.id, original.id);
      expect(records.single.name, original.name);
      expect(records.single.format, original.format);
      expect(records.single.folder, original.folder);
      expect(
        await FileManifest.readFile(original.storageFileName),
        replacementAudio,
      );
      expect(
        await FileManifest.readFile('${original.id}.txt'),
        utf8.encode('Replacement text'),
      );
      expect(completed.downloadedFilePath, endsWith(original.storageFileName));
      expect(completed.outputVersion, records.single.fileVersion);
    },
  );

  test('stale regeneration preserves a newer audio and source pair', () async {
    final original = await FileManifest.library.save(
      '',
      'Original speech',
      'wav',
      audio,
      sourceText: utf8.encode('Original text'),
    );
    final staleVersion =
        await FileManifest.library.replacementVersion(original);
    final externalAudio = pcmToWav(Uint8List.fromList([7, 8, 9, 10]));
    await FileManifest.library.saveSourceText(
      original.id,
      'Newer external source',
      expectedVersion: original.fileVersion,
      expectedSource: await FileManifest.library.sourceVersion(original.id),
    );
    await (await FileManifest.library.store).write(
      original.id,
      externalAudio,
      replace: true,
      exact: true,
    );

    notifier.debugSynthesize =
        (_, __, ___) async => pcmToWav(Uint8List.fromList([1, 2, 3, 4]));
    final taskId = notifier.addTask(
      title: original.name,
      text: 'Replacement text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
      folder: original.folder,
      replaceRecordId: original.id,
      replaceVersion: staleVersion,
    );
    await waitForStatus(taskId, TaskStatus.failed);

    expect(await FileManifest.readFile(original.id), externalAudio);
    expect(
      await FileManifest.readFile('${original.id}.txt'),
      utf8.encode('Newer external source'),
    );
  });

  test(
    'same-version external audio replacement keeps source and task references',
    () async {
      final original = await FileManifest.library.save(
        '',
        'Original speech',
        'wav',
        audio,
        sourceText: utf8.encode('Original text'),
      );
      final replaceVersion =
          await FileManifest.library.replacementVersion(original);
      final externalAudio = Uint8List.fromList(audio)..[audio.length - 1] = 7;
      final racingStore = _ReplaceAudioAfterEdit(
        directory.path,
        audioPath: original.id,
        replacement: externalAudio,
      );
      final previousOpen = DirectoryMode.open;
      DirectoryMode.open = (root) => root == 'tts_audio'
          ? racingStore
          : DirectoryStore.native(root, documentsPath: directory.path);
      addTearDown(() => DirectoryMode.open = previousOpen);

      notifier.debugSynthesize =
          (_, __, ___) async => Uint8List.fromList(audio);
      await container.read(localeProvider.notifier).setLocaleCode('zh_CN');
      final taskId = notifier.addTask(
        title: original.name,
        text: 'Replacement text',
        providerConfig: providerConfig,
        modelConfig: modelConfig,
        folder: original.folder,
        replaceRecordId: original.id,
        replaceVersion: replaceVersion,
      );
      await waitUntil(() async {
        final status = container
            .read(taskListProvider)
            .singleWhere((task) => task.id == taskId)
            .status;
        return status == TaskStatus.failed || status == TaskStatus.completed;
      });
      final task = container
          .read(taskListProvider)
          .singleWhere((item) => item.id == taskId);

      expect(task.status, TaskStatus.failed);
      expect(racingStore.replaced, isTrue);
      expect(racingStore.externalVersion, racingStore.publishedVersion);
      expect(task.replaceRecordId, original.id);
      expect(task.replaceVersion, replaceVersion);
      expect(task.downloadedFilePath, isNull);
      expect(task.outputVersion, isNull);
      expect(
        task.error,
        appLocalizationsForLocale(const Locale('zh', 'CN'))
            .ttsOverwriteSourceChanged,
      );
      expect(await FileManifest.readFile(original.id), externalAudio);
      expect(
        await FileManifest.readFile('${original.id}.txt'),
        utf8.encode('Original text'),
      );
      expect((await FileManifest.loadRecords()).map((record) => record.id), [
        original.id,
      ]);
    },
  );

  test('new companion collision reports a localized stale-source error',
      () async {
    final original =
        await FileManifest.library.save('', 'Original speech', 'wav', audio);
    final replaceVersion =
        await FileManifest.library.replacementVersion(original);
    final externalCompanion = utf8.encode('External source text');
    final racingStore = _ReplaceAudioAfterEdit(
      directory.path,
      audioPath: original.id,
      companionBytes: Uint8List.fromList(externalCompanion),
    );
    final previousOpen = DirectoryMode.open;
    DirectoryMode.open = (root) => root == 'tts_audio'
        ? racingStore
        : DirectoryStore.native(root, documentsPath: directory.path);
    addTearDown(() => DirectoryMode.open = previousOpen);
    await container.read(localeProvider.notifier).setLocaleCode('zh_CN');
    notifier.debugSynthesize =
        (_, __, ___) async => pcmToWav(Uint8List.fromList([5, 6, 7, 8]));

    final taskId = notifier.addTask(
      title: original.name,
      text: 'Replacement text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
      replaceRecordId: original.id,
      replaceVersion: replaceVersion,
    );
    final task = await waitForStatus(taskId, TaskStatus.failed);

    expect(racingStore.companionCreated, isTrue);
    expect(
      task.error,
      appLocalizationsForLocale(const Locale('zh', 'CN'))
          .ttsOverwriteSourceChanged,
    );
    expect(task.replaceRecordId, original.id);
    expect(task.downloadedFilePath, isNull);
    expect(task.outputVersion, isNull);
    expect(await FileManifest.readFile(original.id), audio);
    expect(
        await FileManifest.readFile('${original.id}.txt'), externalCompanion);
  });

  test('changed-format overwrite saves separately and keeps the original',
      () async {
    final originalAudio = Uint8List.fromList(audio);
    final original = await FileManifest.library.save(
      '',
      'Original speech',
      'wav',
      originalAudio,
      sourceText: utf8.encode('Original text'),
    );
    final originalReplaceVersion =
        await FileManifest.library.replacementVersion(original);
    final mp3Bytes = Uint8List.fromList([1, 2, 3, 4]);
    const outputParams = {'format': 'mp3', 'response_format': 'mp3'};
    notifier.debugSynthesize = (_, __, ___) async => mp3Bytes;

    final taskId = notifier.addTask(
      title: original.name,
      text: 'Replacement text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
      customParams: outputParams,
      folder: original.folder,
      replaceRecordId: original.id,
      replaceVersion: originalReplaceVersion,
    );
    final savedAs = await waitForStatus(taskId, TaskStatus.completed);

    expect(savedAs.replaceRecordId, isNull);
    expect(savedAs.replaceVersion, isNull);
    expect(savedAs.downloadedFilePath, endsWith('Original speech.mp3'));
    expect(savedAs.outputVersion, isNotNull);
    expect(await FileManifest.readFile(original.id), originalAudio);
    expect(
      await FileManifest.readFile('${original.id}.txt'),
      utf8.encode('Original text'),
    );
    expect(await FileManifest.readFile('Original speech.mp3'), mp3Bytes);
    expect(
      await FileManifest.readFile('Original speech.mp3.txt'),
      utf8.encode('Replacement text'),
    );
  });

  test('deleted overwrite target fails without recreating the old path',
      () async {
    final original =
        await FileManifest.library.save('', 'Original speech', 'wav', audio);
    final replaceVersion =
        await FileManifest.library.replacementVersion(original);
    final synthesisStarted = Completer<void>();
    final releaseSynthesis = Completer<void>();
    notifier.debugSynthesize = (_, __, ___) async {
      synthesisStarted.complete();
      await releaseSynthesis.future;
      return pcmToWav(Uint8List.fromList([1, 2, 3, 4]));
    };

    final taskId = notifier.addTask(
      title: original.name,
      text: 'Replacement text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
      replaceRecordId: original.id,
      replaceVersion: replaceVersion,
    );
    await synthesisStarted.future;
    final running = container.read(taskListProvider).single;
    // Simulate the live task-reference state after a committed deletion.
    // ignore: invalid_use_of_protected_member
    notifier.state = [running.copyWith(clearReplaceRecordId: true)];
    await FileManifest.deleteRecord(original.id);
    releaseSynthesis.complete();

    final failed = await waitForStatus(taskId, TaskStatus.failed);

    expect(failed.replaceRecordId, isNull);
    expect(failed.downloadedFilePath, isNull);
    expect(await FileManifest.readFile(original.id), isNull);
    expect(await FileManifest.loadRecords(), isEmpty);
  });

  test('Save As destination failure does not report an overwrite conflict',
      () async {
    final original =
        await FileManifest.library.save('', 'Original speech', 'wav', audio);
    final replaceVersion =
        await FileManifest.library.replacementVersion(original);
    await container.read(localeProvider.notifier).setLocaleCode('en_US');
    notifier.debugSynthesize = (_, __, ___) async => Uint8List.fromList([1, 2]);

    final taskId = notifier.addTask(
      title: original.name,
      text: 'Replacement text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
      customParams: const {'format': 'mp3'},
      folder: 'missing/folder',
      replaceRecordId: original.id,
      replaceVersion: replaceVersion,
    );
    final failed = await waitForStatus(taskId, TaskStatus.failed);

    expect(
      failed.error,
      isNot(appLocalizationsForLocale(const Locale('en', 'US'))
          .ttsOverwriteSourceChanged),
    );
    expect(await FileManifest.readFile(original.id), audio);
  });

  test('blank response format falls back to the configured output format',
      () async {
    notifier.debugSynthesize = (_, __, ___) async => Uint8List.fromList([1, 2]);
    final taskId = notifier.addTask(
      title: 'Speech',
      text: 'Hello',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
      customParams: const {'response_format': '', 'format': 'mp3'},
    );

    final task = await waitForStatus(taskId, TaskStatus.completed);

    expect(task.downloadedFilePath, endsWith('Speech.mp3'));
    expect(task.replaceRecordId, isNull);
  });

  test('canceling a written overwrite restores its original pair', () async {
    final original = await FileManifest.library.save(
      '',
      'Original speech',
      'wav',
      audio,
      sourceText: utf8.encode('Original text'),
    );
    final replaceVersion =
        await FileManifest.library.replacementVersion(original);
    final replacementAudio = pcmToWav(Uint8List.fromList([1, 2, 3, 4]));
    final pairWritten = Completer<void>();
    final allowTaskCommit = Completer<void>();
    notifier.debugSynthesize = (_, __, ___) async => replacementAudio;
    notifier.debugAfterSaveCommit = () async {
      pairWritten.complete();
      await allowTaskCommit.future;
    };

    final taskId = notifier.addTask(
      title: original.name,
      text: 'Replacement text',
      providerConfig: providerConfig,
      modelConfig: modelConfig,
      replaceRecordId: original.id,
      replaceVersion: replaceVersion,
    );
    await pairWritten.future.timeout(const Duration(seconds: 5));

    expect(await FileManifest.readFile(original.id), replacementAudio);
    expect(
      await FileManifest.readFile('${original.id}.txt'),
      utf8.encode('Replacement text'),
    );
    notifier.pauseTask(taskId);
    allowTaskCommit.complete();
    final paused = await waitForStatus(taskId, TaskStatus.paused);
    await waitUntil(() async =>
        listEquals(await FileManifest.readFile(original.id), audio) &&
        listEquals(
          await FileManifest.readFile('${original.id}.txt'),
          utf8.encode('Original text'),
        ));

    expect(paused.replaceRecordId, original.id);
    expect(paused.replaceVersion, replaceVersion);
    expect(paused.downloadedFilePath, isNull);
    expect(paused.outputVersion, isNull);
    expect(await FileManifest.loadRecords(), hasLength(1));
    expect(await FileManifest.readFile(original.id), audio);
    expect(
      await FileManifest.readFile('${original.id}.txt'),
      utf8.encode('Original text'),
    );
  });
}
