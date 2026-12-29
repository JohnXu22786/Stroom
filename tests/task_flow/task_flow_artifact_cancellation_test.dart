import 'package:stroom/services/directory_mode.dart';
// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member

import '../support/directory_fixtures.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/task_flow/models/block_type_definition.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/models/task_flow_exception.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:stroom/task_flow/services/block_executors/asr_executor.dart';
import 'package:stroom/task_flow/services/block_executors/audio_separation_executor.dart';
import 'package:stroom/task_flow/services/block_executors/ocr_executor.dart';
import 'package:stroom/task_flow/services/block_executors/shared_helpers.dart';
import 'package:stroom/utils/audio_utils.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/web_file_store.dart';

Uint8List _validPng() => img.encodePng(img.Image(width: 2, height: 2));

class _CancelOnCompletedStepBackground extends BackgroundTaskNotifier {
  void Function()? onCompletedStep;
  void Function()? onRunningStep;

  @override
  void updateStep(
    String taskId,
    int index, {
    bool? completed,
    bool? running,
    bool? failed,
    bool? skipped,
    String? error,
    String? label,
  }) {
    super.updateStep(
      taskId,
      index,
      completed: completed,
      running: running,
      failed: failed,
      skipped: skipped,
      error: error,
      label: label,
    );
    if (index == 1 && completed == true) onCompletedStep?.call();
    if (index == 1 && running == true) onRunningStep?.call();
  }
}

void main() {
  useTestDirectories();
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late TaskFlowExecutionNotifier executions;
  late BackgroundTaskNotifier background;
  late Set<BackgroundTaskNotifier> backgroundNotifiers;
  final disposedBackgroundNotifiers = <BackgroundTaskNotifier>{};
  late String execId;
  late FlowSubTask subTask;

  void disposeBackground(BackgroundTaskNotifier notifier) {
    if (disposedBackgroundNotifiers.add(notifier)) notifier.dispose();
  }

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('flow_artifact_cancel_');
    BackgroundTaskNotifier.debugStorageDirectoryOverride = directory.path;
  });

  tearDownAll(() async {
    BackgroundTaskNotifier.debugStorageDirectoryOverride = null;
    await directory.delete(recursive: true);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    backgroundNotifiers = <BackgroundTaskNotifier>{};
    disposedBackgroundNotifiers.clear();
    executions = TaskFlowExecutionNotifier();
    background = BackgroundTaskNotifier();
    backgroundNotifiers.add(background);
    execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    subTask = FlowSubTask(
      blockTypeKey: 'asr',
      blockLabel: 'ASR',
      subTaskId: 'pending_asr_0',
      subTaskType: 'background',
      status: TaskStatus.waiting,
    );
    executions.addSubTask(execId, subTask);
  });

  tearDown(() async {
    if (executions.mounted) executions.dispose();
    await executions.persistenceResult;
    for (final notifier in backgroundNotifiers) {
      disposeBackground(notifier);
    }
    await Future.wait(
      backgroundNotifiers.map((notifier) => notifier.pendingPersistence),
    );
  });

  ProviderEntriesState providerFor(
    String type, {
    String host = 'https://example.invalid/recognition',
    Map<String, dynamic> typeConfig = const {},
    List<CustomParam> customParams = const [],
  }) {
    return ProviderEntriesState(
      entries: [
        ProviderEntry(
          name: type,
          type: type,
          configs: [
            ProviderConfigItem(
              id: 'config',
              host: host,
              key: 'test-key',
              models: [
                ModelConfig(
                  id: 'model',
                  name: 'Test',
                  modelId: 'test',
                  typeConfig: typeConfig,
                  customParams: customParams,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  TaskFlowBlock blockFor(BlockType type) => TaskFlowBlock(
        typeKey: type,
        params: {
          'modelRef': {'configId': 'config', 'modelId': 'model'},
        },
      );

  for (final type in [BlockType.asr, BlockType.ocr]) {
    test('${type.name} late response cannot save after cancellation', () async {
      final arrived = Completer<void>();
      final release = Completer<String>();

      final isAsr = type == BlockType.asr;
      final source =
          await File('${directory.path}/input.${isAsr ? 'wav' : 'png'}')
              .writeAsBytes(
        isAsr ? pcmToWav(Uint8List.fromList([0, 0])) : _validPng(),
      );
      final pending = isAsr
          ? executeAsrBlock(
              block: blockFor(type),
              def: BlockTypeDefinition.asr,
              input: source.path,
              execId: execId,
              execNotifier: executions,
              flowSubTask: subTask,
              bgNotifier: background,
              providerEntries: providerFor('asr'),
              requestAsr: (_, __) {
                arrived.complete();
                return release.future;
              },
            )
          : executeOcrBlock(
              block: blockFor(type),
              def: BlockTypeDefinition.ocr,
              input: source.path,
              execId: execId,
              execNotifier: executions,
              flowSubTask: subTask,
              bgNotifier: background,
              providerEntries: providerFor('ocr'),
              requestOcr: (_, format) {
                expect(format, 'png');
                arrived.complete();
                return release.future;
              },
            );
      final assertion = expectLater(
        pending,
        throwsA(isA<BlockExecutionException>()),
      );
      await arrived.future.timeout(const Duration(seconds: 5));
      executions.cancelExecution(execId);
      expect(
        executions.execution(execId)?.status,
        FlowExecutionStatus.cancelled,
      );
      release.complete('late result');
      await assertion;

      final hash = legacyFixtureHash(
        Uint8List.fromList(utf8.encode('late result')),
      );
      expect(await TextManifest.loadRecords(), isEmpty);
      expect(await WebFileStore.exists('texts/$hash.txt'), isFalse);
      if (isAsr) {
        expect(background.state.single.status, isNot(TaskStatus.completed));
      } else {
        expect(background.state, isEmpty);
      }
      expect(
        executions.execution(execId)?.status,
        FlowExecutionStatus.cancelled,
      );
    });

    test('${type.name} response still saves for an active execution', () async {
      final isAsr = type == BlockType.asr;
      final source =
          await File('${directory.path}/active.${isAsr ? 'wav' : 'png'}')
              .writeAsBytes(
        isAsr ? pcmToWav(Uint8List.fromList([0, 0])) : _validPng(),
      );
      final result = await (isAsr
          ? executeAsrBlock(
              block: blockFor(type),
              def: BlockTypeDefinition.asr,
              input: source.path,
              execId: execId,
              execNotifier: executions,
              flowSubTask: subTask,
              bgNotifier: background,
              providerEntries: providerFor('asr'),
              requestAsr: (_, __) async => 'active result',
            )
          : executeOcrBlock(
              block: blockFor(type),
              def: BlockTypeDefinition.ocr,
              input: source.path,
              execId: execId,
              execNotifier: executions,
              flowSubTask: subTask,
              bgNotifier: background,
              providerEntries: providerFor('ocr'),
              requestOcr: (_, format) async {
                expect(format, 'png');
                return 'active result';
              },
            ));
      expect(result, 'active result');
      final records = await TextManifest.loadRecords();
      expect(records, hasLength(1));
      expect(records.single.name, startsWith(isAsr ? '语音识别_' : '文字识别_'));
      expect(
        await TextManifest.readText(records.single.storageFileName),
        'active result',
      );
      expect(background.state.single.status, TaskStatus.completed);
      expect(executions.execution(execId)?.status, FlowExecutionStatus.running);
    });
  }

  test('OCR shares options and fails truncated output', () async {
    final source = await File('${directory.path}/ocr_contract.png')
        .writeAsBytes(_validPng());
    final providers = providerFor(
      'ocr',
      host: 'https://example.invalid/v1/chat/completions/',
      typeConfig: {
        'enableMaxTokens': true,
        'maxTokens': 777,
        'enableTemperature': true,
        'temperature': 0.35,
        'enableTopP': true,
        'topP': 0.8,
        'userInstruction': '提取票据号码',
      },
      customParams: [
        CustomParam(
          paramName: 'response_format',
          defaultValue: '{"type":"json_object"}',
          type: 'json',
        ),
        CustomParam(
          paramName: 'top_k',
          defaultValue: '',
          type: 'number',
          options: ['50', '100'],
        ),
      ],
    );
    Map<String, dynamic>? requestBody;
    String? requestUrl;
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requestBody = Map<String, dynamic>.from(options.data as Map);
            requestUrl = options.uri.toString();
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'choices': [
                    {
                      'finish_reason': 'length',
                      'message': {
                        'content': [
                          {'type': 'text', 'text': 'partial OCR text'},
                        ],
                      },
                    },
                  ],
                },
              ),
            );
          },
        ),
      );

    await expectLater(
      executeOcrBlock(
        block: blockFor(BlockType.ocr),
        def: BlockTypeDefinition.ocr,
        input: source.path,
        execId: execId,
        execNotifier: executions,
        flowSubTask: subTask,
        bgNotifier: background,
        providerEntries: providers,
        ocrDio: dio,
      ),
      throwsA(isA<BlockExecutionException>()),
    );

    expect(requestUrl, 'https://example.invalid/v1/chat/completions/');
    expect(requestBody?['model'], 'test');
    expect(requestBody?['max_tokens'], 777);
    expect(requestBody?['temperature'], 0.35);
    expect(requestBody?['top_p'], 0.8);
    expect(requestBody?['response_format'], {'type': 'json_object'});
    expect(requestBody?['top_k'], 50);
    final messages = requestBody?['messages'] as List;
    final userContent = (messages[1] as Map)['content'] as List;
    expect(userContent.last, {'type': 'text', 'text': '提取票据号码'});

    expect(background.state.single.status, TaskStatus.failed);
    expect(background.state.single.result, 'partial OCR text');
    expect(background.state.single.steps.first.status, BgStepStatus.failed);
    expect(
      executions.execution(execId)?.subTasks.single.status,
      TaskStatus.failed,
    );
    expect(await TextManifest.loadRecords(), isEmpty);
  });

  Future<String> separateVideo(String input) => executeAudioSeparationBlock(
        def: BlockTypeDefinition.audioSeparation,
        block: TaskFlowBlock(typeKey: BlockType.audioSeparation),
        input: input,
        execId: execId,
        execNotifier: executions,
        flowSubTask: subTask,
        bgNotifier: background,
      );

  test(
    'temporary audio outputs have independent names for identical data',
    () async {
      final data = Uint8List(2 * 1024 * 1024);
      final first = await computeAudioMetaWithEventLoopYield(data);
      final second = await computeAudioMetaWithEventLoopYield(data);
      expect(first.$1, isNot(second.$1));
      expect(first.$2, 'pcm');
    },
  );

  test('separates a video stored behind a WebFileStore key', () async {
    const key = 'videos/library_clip.mp4';
    final video =
        await File('tests/fixtures/catcatch/audio_only.mp4').readAsBytes();
    await (await DirectoryMode.store('videos'))
        .write(key.substring('videos/'.length), video);

    final outputPath = await separateVideo(key);

    expect(await File(outputPath).readAsBytes(), isNotEmpty);
    expect(await FileManifest.loadRecords(), hasLength(1));
  });

  test('separates a video from a native file path', () async {
    final video =
        await File('tests/fixtures/catcatch/audio_only.mp4').readAsBytes();
    final inputFile =
        await File('${directory.path}/native_clip.mp4').writeAsBytes(video);

    final outputPath = await separateVideo(inputFile.path);

    expect(await File(outputPath).readAsBytes(), isNotEmpty);
    expect(await FileManifest.loadRecords(), hasLength(1));
  });

  test(
    'does not start a WebFileStore read after cancellation during yield',
    () async {
      const key = 'videos/cancel_before_read.mp4';
      await (await DirectoryMode.store('videos'))
          .write(key.substring('videos/'.length), Uint8List.fromList([1]));
      var readCalls = 0;

      final pending = executeAudioSeparationBlock(
        def: BlockTypeDefinition.audioSeparation,
        block: TaskFlowBlock(typeKey: BlockType.audioSeparation),
        input: key,
        execId: execId,
        execNotifier: executions,
        flowSubTask: subTask,
        bgNotifier: background,
        readWebFileBytes: (_) {
          readCalls++;
          return Future.value(Uint8List.fromList([1]));
        },
      );
      // The executor is suspended at its first frame yield, immediately before
      // it checks the WebFileStore key and starts reading the input.
      executions.cancelExecution(execId);

      await expectLater(pending, throwsA(isA<BlockExecutionException>()));

      expect(readCalls, 0);
      expect(
        executions.execution(execId)?.status,
        FlowExecutionStatus.cancelled,
      );
    },
  );

  test('active flow still reads and separates a WebFileStore input', () async {
    const key = 'videos/active_read.mp4';
    final video =
        await File('tests/fixtures/catcatch/audio_only.mp4').readAsBytes();
    await (await DirectoryMode.store('videos'))
        .write(key.substring('videos/'.length), video);
    final extracted = pcmToWav(Uint8List.fromList([0, 0]));
    var readCalls = 0;

    final outputPath = await executeAudioSeparationBlock(
      def: BlockTypeDefinition.audioSeparation,
      block: TaskFlowBlock(typeKey: BlockType.audioSeparation),
      input: key,
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      bgNotifier: background,
      readWebFileBytes: (path) {
        readCalls++;
        expect(path, key);
        return WebFileStore.read(path);
      },
      extractAudio: (path, format) {
        expect(path, key);
        expect(format, 'mp4');
        return Future.value(extracted);
      },
    );

    expect(readCalls, 1);
    expect(outputPath, endsWith((await FileManifest.loadRecords()).single.id));
    expect(await File(outputPath).readAsBytes(), extracted);
    expect(await FileManifest.loadRecords(), hasLength(1));
    expect(executions.execution(execId)?.status, FlowExecutionStatus.running);
  });

  test(
    'does not start metadata hashing after cancellation during yield',
    () async {
      final source = await File('${directory.path}/cancel_before_hash.mp4')
          .writeAsBytes([1]);
      final extracted = pcmToWav(Uint8List.fromList([0, 0]));
      final cancellationScheduled = Completer<void>();
      disposeBackground(background);
      final cancellingBackground = _CancelOnCompletedStepBackground();
      background = cancellingBackground;
      backgroundNotifiers.add(background);
      cancellingBackground.onRunningStep = () {
        scheduleMicrotask(() {
          executions.cancelExecution(execId);
          cancellationScheduled.complete();
        });
      };
      final pendingMetadata = Completer<(String, String)>();
      var metadataCalls = 0;

      final pending = executeAudioSeparationBlock(
        def: BlockTypeDefinition.audioSeparation,
        block: TaskFlowBlock(typeKey: BlockType.audioSeparation),
        input: source.path,
        execId: execId,
        execNotifier: executions,
        flowSubTask: subTask,
        bgNotifier: background,
        extractAudio: (_, __) => Future.value(extracted),
        computeAudioMeta: (_) {
          metadataCalls++;
          return pendingMetadata.future;
        },
      );

      await expectLater(
        pending.timeout(const Duration(seconds: 2)),
        throwsA(isA<BlockExecutionException>()),
      );
      await cancellationScheduled.future;
      pendingMetadata.complete((legacyFixtureHash(extracted), 'wav'));

      expect(metadataCalls, 0);
      expect(
        executions.execution(execId)?.status,
        FlowExecutionStatus.cancelled,
      );
      expect(await FileManifest.loadRecords(), isEmpty);
    },
  );

  test('active flow persists separated audio without hashing', () async {
    final source =
        await File('${directory.path}/active_metadata.mp4').writeAsBytes([1]);
    final extracted = pcmToWav(Uint8List.fromList([0, 0]));
    var metadataCalls = 0;

    final outputPath = await executeAudioSeparationBlock(
      def: BlockTypeDefinition.audioSeparation,
      block: TaskFlowBlock(typeKey: BlockType.audioSeparation),
      input: source.path,
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      bgNotifier: background,
      extractAudio: (_, __) => Future.value(extracted),
      computeAudioMeta: (audioBytes) {
        metadataCalls++;
        return computeAudioMetaWithEventLoopYield(audioBytes);
      },
    );

    expect(metadataCalls, 0);
    expect(outputPath, endsWith((await FileManifest.loadRecords()).single.id));
    expect(await File(outputPath).readAsBytes(), extracted);
    expect(await FileManifest.loadRecords(), hasLength(1));
    expect(executions.execution(execId)?.status, FlowExecutionStatus.running);
  });

  test('cancellation releases a pending WebFileStore read', () async {
    const key = 'videos/pending_clip.mp4';
    await (await DirectoryMode.store('videos'))
        .write(key.substring('videos/'.length), Uint8List.fromList([1]));
    final readStarted = Completer<void>();
    final releaseRead = Completer<Uint8List?>();
    var extractionStarted = false;
    final pending = executeAudioSeparationBlock(
      def: BlockTypeDefinition.audioSeparation,
      block: TaskFlowBlock(typeKey: BlockType.audioSeparation),
      input: key,
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      bgNotifier: background,
      readWebFileBytes: (_) {
        readStarted.complete();
        return releaseRead.future;
      },
      extractAudio: (_, __) {
        extractionStarted = true;
        return Future.value(pcmToWav(Uint8List.fromList([0, 0])));
      },
    );
    final assertion = expectLater(
      pending.timeout(const Duration(seconds: 2)),
      throwsA(isA<BlockExecutionException>()),
    );
    await readStarted.future.timeout(const Duration(seconds: 5));
    executions.cancelExecution(execId);
    try {
      await assertion;
    } finally {
      releaseRead.complete(Uint8List.fromList([1]));
    }

    expect(extractionStarted, isFalse);
    expect(executions.execution(execId)?.status, FlowExecutionStatus.cancelled);
  });

  test(
    'cancellation releases an active separation wait before work finishes',
    () async {
      final source =
          await File('${directory.path}/input.mp4').writeAsBytes([1]);
      final entered = Completer<void>();
      final release = Completer<Uint8List>();
      final extracted = pcmToWav(Uint8List.fromList([0, 0]));
      final pending = executeAudioSeparationBlock(
        def: BlockTypeDefinition.audioSeparation,
        block: TaskFlowBlock(typeKey: BlockType.audioSeparation),
        input: source.path,
        execId: execId,
        execNotifier: executions,
        flowSubTask: subTask,
        bgNotifier: background,
        extractAudio: (_, __) {
          entered.complete();
          return release.future;
        },
      );
      final assertion = expectLater(
        pending.timeout(const Duration(seconds: 2)),
        throwsA(isA<BlockExecutionException>()),
      );
      await entered.future.timeout(const Duration(seconds: 5));
      executions.cancelExecution(execId);
      try {
        await assertion;
      } finally {
        release.complete(extracted);
      }
      expect(await FileManifest.loadRecords(), isEmpty);
      expect(
        await WebFileStore.exists(
          'tts_audio/${legacyFixtureHash(extracted)}.wav',
        ),
        isFalse,
      );
      expect(background.state.single.status, isNot(TaskStatus.completed));
      expect(
        executions.execution(execId)?.status,
        FlowExecutionStatus.cancelled,
      );
    },
  );

  test('cancellation after audio write removes unreferenced output', () async {
    final source =
        await File('${directory.path}/written.mp4').writeAsBytes([1]);
    final extracted = pcmToWav(Uint8List.fromList([0, 0]));
    final sibling = await FileManifest.library.save(
      '',
      '音频分离_written',
      'wav',
      extracted,
    );
    await expectLater(
      executeAudioSeparationBlock(
        def: BlockTypeDefinition.audioSeparation,
        block: TaskFlowBlock(typeKey: BlockType.audioSeparation),
        input: source.path,
        execId: execId,
        execNotifier: executions,
        flowSubTask: subTask,
        bgNotifier: background,
        extractAudio: (_, __) async => extracted,
        onAudioFileWritten: () async {
          expect(await FileManifest.loadRecords(), hasLength(2));
          executions.cancelExecution(execId);
        },
      ),
      throwsA(isA<BlockExecutionException>()),
    );
    expect((await FileManifest.loadRecords()).single.id, sibling.id);
    expect(await FileManifest.readFile(sibling.id), extracted);
  });

  test(
    'folder removal preserves an independent identical audio file',
    () async {
      final bytes = Uint8List.fromList([3, 4, 5]);
      await FileManifest.addFolder('to_remove');
      await FileManifest.library.save('to_remove', 'same', 'wav', bytes);
      final keep = await FileManifest.library.save('', 'same', 'wav', bytes);
      await FileManifest.removeFolder('to_remove');
      expect(await FileManifest.readFile(keep.id), bytes);
      expect((await FileManifest.loadRecords()).single.id, keep.id);
    },
  );

  test('text guard refuses a cancelled publication', () async {
    final path = await saveTextForFlow('cancelled', shouldCommit: () => false);
    expect(path, isNull);
    expect(await TextManifest.loadRecords(), isEmpty);
  });

  test('text save resolves the selected folder inside serialized output',
      () async {
    await TextManifest.addFolder('before');
    await TextManifest.addFolder('after');
    final releaseOutput = Completer<void>();
    final queuedOutput = DirectoryMode.output(() async {
      await releaseOutput.future;
    });
    var selectedFolder = 'before';
    final saving = saveTextForFlow(
      'latest folder',
      currentFolder: () => selectedFolder,
    );
    selectedFolder = 'after';
    releaseOutput.complete();
    await queuedOutput;
    final path = await saving;

    expect(path, isNotNull);
    final records = await TextManifest.loadRecords();
    expect(records.single.folder, 'after');
    expect(await TextManifest.getAllFolders(), {'before', 'after'});
    expect(await TextManifest.readText(records.single.storageFileName),
        'latest folder');
  });

  test('text commit guard is checked again after record lookup', () async {
    var checks = 0;
    final path = await saveTextForFlow(
      'late result',
      shouldCommit: () => ++checks == 1,
    );
    expect(path, isNull);
    expect(checks, 2);
    expect(await TextManifest.loadRecords(), isEmpty);
  });
}
