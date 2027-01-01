import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:path/path.dart' as p;
import 'package:mocktail/mocktail.dart';
import 'package:stroom/catcatch/models/catcatch_task.dart' as catcatch;
import 'package:stroom/catcatch/models/media_resource.dart';
import 'package:stroom/catcatch/providers/catcatch_provider.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/providers/locale_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/task_flow/services/task_flow_validator.dart';
import 'package:stroom/utils/provider_models.dart';
import 'package:stroom/task_flow/models/block_type_definition.dart';
import 'package:stroom/task_flow/models/io_type.dart';
import 'package:stroom/task_flow/models/flow_payload.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/task_flow/models/task_flow_exception.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:stroom/task_flow/services/block_executors/catcatch_executor.dart';

import 'task_flow_catcatch_policy_pr708.dart';

class _Notifier extends Mock implements CatCatchNotifier {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('PR708 regressions', registerCatCatchPr708PolicyTests);
  setUpAll(() => registerFallbackValue(const MediaResource(
      url: 'https://example.com', name: 'fallback', ext: 'mp4')));

  const audio =
      MediaResource(url: 'https://x/a.mp3', name: 'audio', ext: 'mp3');
  const audioB =
      MediaResource(url: 'https://x/b.wav', name: 'audio-b', ext: 'wav');
  const unknownMedia =
      MediaResource(url: 'https://x/unknown.bin', name: 'unknown', ext: 'bin');
  const videoContainer = MediaResource(
    url: 'https://x/video.webm',
    name: 'video-container',
    ext: 'webm',
    mimeType: 'video/webm',
  );
  const split = MediaResource(
      url: 'https://x/s.mp4',
      name: 'split',
      ext: 'mp4',
      isLikelySplitTrack: true);
  const videoZ = MediaResource(
      url: 'https://x/z.mp4', name: 'video', ext: 'mp4', mimeType: 'video/mp4');
  const videoA = MediaResource(
      url: 'https://x/a.mp4', name: 'video', ext: 'mp4', mimeType: 'video/mp4');
  const videoTransportStream = MediaResource(
    url: 'https://x/a.ts',
    name: 'video',
    ext: 'ts',
    mimeType: 'video/mp2t',
  );
  const playlist = MediaResource(
      url: 'https://x/list.m3u8', name: 'list', ext: 'm3u8', isPlaylist: true);

  test('manual selection and confirmation is the explicit safe default', () {
    final policy = BlockTypeDefinition.catcatch.params
        .singleWhere((p) => p.key == 'resourceSelectionPolicy');
    expect(policy.defaultValue, 'manual');
    expect(policy.hintText, contains('手动'));
    expect(policy.hintText, contains('询问'));
  });

  test('automatic resource choice is deterministic and avoids split tracks',
      () {
    for (final resources in [
      [audio, split, videoZ, playlist, videoA],
      [videoA, playlist, videoZ, split, audio],
    ]) {
      expect(selectAutomaticCatCatchResource(resources), videoA);
    }
    expect(selectAutomaticCatCatchResource([audio, playlist]), playlist);
    expect(selectAutomaticCatCatchResource([audio]), audio);
    expect(selectAutomaticCatCatchResource([split]), isNull);
  });

  test('safe candidates filter by media kind and preserve same-kind choices',
      () {
    expect(
      catCatchSafeResourceCandidates([audio, split, videoZ, videoA],
          desiredType: IOType.video),
      [videoA, videoZ],
    );
    expect(
      catCatchSafeResourceCandidates([audio, split, videoZ, videoA],
          desiredType: IOType.audio),
      [audio],
    );
  });

  test('declared audio output connects to ASR and survives serialization',
      () async {
    final model = ModelConfig(name: 'ASR', modelId: 'asr');
    final config = ProviderConfigItem(
        host: 'https://example.com', key: 'key', models: [model]);
    final providers = ProviderEntriesState(entries: [
      ProviderEntry(name: 'ASR', type: 'asr', configs: [config])
    ]);
    final download = TaskFlowBlock(
        typeKey: BlockType.catcatch, params: {'audioOutput': true});
    final restored = TaskFlowBlock.fromMap(download.toMap());
    expect(restored.getDefinition()!.outputType, IOType.audio);
    final flow = TaskFlowDefinition(name: 'Audio', blocks: [
      restored,
      TaskFlowBlock(typeKey: BlockType.asr, params: {
        'modelRef': providerModelReference((config: config, model: model))
      })
    ]);
    await validateTaskFlow(
        flow, [const FlowRunInput(text: 'https://example.com')],
        providers: providers, assistants: []);
    final video = flow.copyWith(blocks: [
      restored.copyWithParam('audioOutput', false),
      flow.blocks.last
    ]);
    await expectLater(
        validateTaskFlow(
            video, [const FlowRunInput(text: 'https://example.com')],
            providers: providers, assistants: []),
        throwsA(isA<TaskFlowValidationException>()
            .having((e) => e.blockIndex, 'video incompatible with ASR', 1)));
    expect(
        selectAutomaticCatCatchResource([audio, videoA],
            desiredType: IOType.audio),
        audio);
    expect(selectAutomaticCatCatchResource([audio], desiredType: IOType.video),
        isNull);
  });

  test('output type verifies audio bytes in an MP4 container', () async {
    final task = catcatch.CatCatchTask(
      id: 'task',
      url: 'https://x',
      expectedDurationSec: 0,
      createdAt: DateTime(2026),
      downloadedFilePath: p.absolute('tests/fixtures/catcatch/audio_only.mp4'),
      selectedMedia: const MediaResource(
          url: 'https://x/audio.mp4',
          name: 'audio',
          ext: 'mp4',
          mimeType: 'audio/mp4'),
    );
    expect(await catCatchOutputType(task), IOType.audio);
  });

  for (final pendingConfirm in [false, true]) {
    test(
        'manual ${pendingConfirm ? 'confirmation' : 'selection'} is exempt from stall timeout',
        () async {
      final notifier = _Notifier();
      final executions = TaskFlowExecutionNotifier();
      final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
      final subTask = FlowSubTask(
          blockTypeKey: 'catcatch',
          blockLabel: '下载',
          subTaskId: 'pending',
          subTaskType: 'catcatch',
          status: TaskStatus.waiting);
      executions.addSubTask(execId, subTask);
      late String taskId;
      var reads = 0;
      when(() => notifier.addTask(any(), any(),
              taskId: any(named: 'taskId'),
              flowExecutionId: any(named: 'flowExecutionId'),
              flowManagedSelection: any(named: 'flowManagedSelection')))
          .thenAnswer((invocation) {
        taskId = invocation.namedArguments[#taskId] as String;
        return taskId;
      });
      when(() => notifier.state).thenAnswer((_) {
        reads++;
        return [
          catcatch.CatCatchTask(
            id: taskId,
            url: 'https://x',
            expectedDurationSec: 0,
            createdAt: DateTime(2026),
            status: reads < 5
                ? catcatch.TaskStatus.running
                : catcatch.TaskStatus.completed,
            detectedMedia: const [videoZ, videoA],
            metadata: pendingConfirm && reads < 5
                ? {'pendingConfirm': 'special_format'}
                : {},
            steps: reads < 5
                ? [
                    catcatch.StepStatus(
                        type: pendingConfirm
                            ? catcatch.StepType.converting
                            : catcatch.StepType.userSelecting,
                        running: true)
                  ]
                : [],
            downloadedFilePath: reads < 5
                ? null
                : p.absolute('tests/fixtures/catcatch/video_only.mp4'),
          )
        ];
      });
      when(() => notifier.removeTask(any())).thenReturn(null);
      when(() => notifier.selectMedia(any(), any())).thenReturn(null);
      when(() => notifier.confirmAndContinue(any())).thenReturn(null);
      final result = await executeCatCatchBlock(
        def: BlockTypeDefinition.catcatch,
        block: TaskFlowBlock(typeKey: BlockType.catcatch),
        input: 'https://x',
        execId: execId,
        execNotifier: executions,
        flowSubTask: subTask,
        catcatchNotifier: notifier,
        stallTimeout: const Duration(milliseconds: 1),
        pollInterval: const Duration(milliseconds: 5),
      );
      expect(result, p.absolute('tests/fixtures/catcatch/video_only.mp4'));
      expect(reads, greaterThanOrEqualTo(5));
      verifyNever(() => notifier.selectMedia(any(), any()));
      verifyNever(() => notifier.confirmAndContinue(any()));
      verifyNever(() => notifier.removeTask(any()));
    });
  }

  test('automatic policy selects the declared resource and confirms conversion',
      () async {
    final notifier = _Notifier();
    final executions = TaskFlowExecutionNotifier();
    final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    final subTask = FlowSubTask(
        blockTypeKey: 'catcatch',
        blockLabel: '下载',
        subTaskId: 'pending',
        subTaskType: 'catcatch',
        status: TaskStatus.waiting);
    executions.addSubTask(execId, subTask);
    late String taskId;
    var stage = 0;
    MediaResource? selected;
    when(() => notifier.addTask(any(), any(),
        taskId: any(named: 'taskId'),
        flowExecutionId: any(named: 'flowExecutionId'),
        flowManagedSelection: any(named: 'flowManagedSelection'),
        deferSingleResourceSelection: true)).thenAnswer((invocation) {
      taskId = invocation.namedArguments[#taskId] as String;
      return taskId;
    });
    when(() => notifier.selectMedia(any(), any())).thenAnswer((invocation) {
      selected = invocation.positionalArguments[1] as MediaResource;
      stage = 1;
    });
    when(() => notifier.confirmAndContinue(any())).thenAnswer((_) => stage = 2);
    when(() => notifier.state).thenAnswer((_) => [
          catcatch.CatCatchTask(
            id: taskId,
            url: 'https://x',
            expectedDurationSec: 0,
            createdAt: DateTime(2026),
            status: stage == 2
                ? catcatch.TaskStatus.completed
                : catcatch.TaskStatus.running,
            detectedMedia: const [audio, videoZ, videoA],
            selectedMedia: selected,
            metadata: stage == 1 ? {'pendingConfirm': 'special_format'} : {},
            steps: stage == 0
                ? [
                    const catcatch.StepStatus(
                        type: catcatch.StepType.userSelecting, running: true)
                  ]
                : [],
            downloadedFilePath: stage == 2
                ? p.absolute('tests/fixtures/catcatch/video_only.mp4')
                : null,
          )
        ]);
    final result = await executeCatCatchBlock(
      def: BlockTypeDefinition.catcatch,
      block: TaskFlowBlock(
          typeKey: BlockType.catcatch,
          params: {'automaticResourceSelection': true}),
      input: 'https://x',
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      catcatchNotifier: notifier,
      pollInterval: const Duration(milliseconds: 1),
    );
    expect(result, p.absolute('tests/fixtures/catcatch/video_only.mp4'));
    expect(selected, videoA);
    verify(() => notifier.confirmAndContinue(taskId)).called(1);
  });

  test(
      'automatic with prompt only offers candidates compatible with downstream type',
      () async {
    final notifier = _Notifier();
    final executions = TaskFlowExecutionNotifier();
    final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    final subTask = FlowSubTask(
        blockTypeKey: 'catcatch',
        blockLabel: '下载',
        subTaskId: 'pending',
        subTaskType: 'catcatch',
        status: TaskStatus.waiting);
    executions.addSubTask(execId, subTask);
    late String taskId;
    var reads = 0;
    var promptWaits = 0;
    List<MediaResource>? promptedCandidates;
    IOType? actualOutputType;
    FlowPayload? actualOutputPayload;
    when(() => notifier.addTask(any(), any(),
        taskId: any(named: 'taskId'),
        flowExecutionId: any(named: 'flowExecutionId'),
        flowManagedSelection: any(named: 'flowManagedSelection'),
        deferSingleResourceSelection: true)).thenAnswer((invocation) {
      taskId = invocation.namedArguments[#taskId] as String;
      return taskId;
    });
    when(() => notifier.state).thenAnswer((_) {
      reads++;
      final chosen = reads > 2;
      return [
        catcatch.CatCatchTask(
          id: taskId,
          url: 'https://x',
          expectedDurationSec: 0,
          createdAt: DateTime(2026),
          status: reads > 5
              ? catcatch.TaskStatus.completed
              : catcatch.TaskStatus.running,
          detectedMedia: const [
            audio,
            audioB,
            videoA,
            unknownMedia,
            videoContainer
          ],
          selectedMedia: chosen ? audioB : null,
          steps: chosen
              ? []
              : [
                  const catcatch.StepStatus(
                      type: catcatch.StepType.userSelecting, running: true)
                ],
          downloadedFilePath: reads > 5
              ? p.absolute('tests/fixtures/catcatch/audio_only.mp3')
              : null,
        )
      ];
    });
    when(() => notifier.removeTask(any())).thenReturn(null);
    when(() => notifier.selectMedia(any(), any())).thenReturn(null);
    final result = await executeCatCatchBlock(
      def: BlockTypeDefinition.catcatch,
      block: TaskFlowBlock(
        typeKey: BlockType.catcatch,
        params: {
          'resourceSelectionPolicy': 'automaticWithPrompt',
          'outputPolicy': 'followDownstream',
        },
      ),
      input: 'https://x',
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      catcatchNotifier: notifier,
      nextInputType: IOType.audio,
      onManualWait: (_) => promptWaits++,
      onManualWaitWithCandidates: (_, candidates) {
        promptedCandidates = candidates;
      },
      onOutputType: (type) => actualOutputType = type,
      onOutputPayload: (payload) => actualOutputPayload = payload,
      stallTimeout: const Duration(seconds: 1),
      pollInterval: const Duration(milliseconds: 2),
    );
    expect(result, p.absolute('tests/fixtures/catcatch/audio_only.mp3'));
    expect(promptWaits, 1);
    expect(promptedCandidates, [audio, audioB]);
    expect(promptedCandidates, isNot(contains(videoA)));
    expect(promptedCandidates, isNot(contains(unknownMedia)));
    expect(promptedCandidates, isNot(contains(videoContainer)));
    expect(actualOutputType, IOType.audio);
    expect(actualOutputPayload?.type, IOType.audio);
    verifyNever(() => notifier.selectMedia(any(), any()));
  });

  test('video prompt keeps compatible HLS playlist candidates', () {
    expect(
      catCatchPromptResourceCandidates(
        [videoA, playlist],
        desiredType: IOType.video,
      ),
      [videoA, playlist],
    );
  });

  test('video prompt keeps a shared-container fallback with misleading MIME',
      () {
    const misleadingMime = MediaResource(
      url: 'https://x/video.mp4',
      name: 'video container',
      ext: 'mp4',
      mimeType: 'audio/mp4',
    );
    expect(
      catCatchPromptResourceCandidates(
        [misleadingMime],
        desiredType: IOType.video,
      ),
      [misleadingMime],
    );
  });

  test('video prompt retains distinct byte ranges sharing one URL', () {
    const firstRange = MediaResource(
      url: 'https://x/video.mp4',
      name: 'first range',
      ext: 'mp4',
      mimeType: 'video/mp4',
      byteRangeStart: 0,
      byteRangeLength: 100,
    );
    const secondRange = MediaResource(
      url: 'https://x/video.mp4',
      name: 'second range',
      ext: 'mp4',
      mimeType: 'video/mp4',
      byteRangeStart: 100,
      byteRangeLength: 100,
    );

    expect(
      catCatchPromptResourceCandidates(
        [firstRange, secondRange],
        desiredType: IOType.video,
      ),
      [firstRange, secondRange],
    );
  });

  test('video prompt preserves duplicate URL candidates without ranges', () {
    const first = MediaResource(
      url: 'https://x/video.mp4',
      name: 'first',
      ext: 'mp4',
    );
    const duplicate = MediaResource(
      url: 'https://x/video.mp4',
      name: 'duplicate',
      ext: 'mp4',
    );

    expect(
      catCatchPromptResourceCandidates(
        [first, duplicate],
        desiredType: IOType.video,
      ),
      unorderedEquals([first, duplicate]),
    );
  });

  test('versioned allow-lists do not use URL fallback for byte ranges', () {
    const range = MediaResource(
      url: 'https://x/video.ts',
      name: 'range',
      ext: 'ts',
      byteRangeStart: 100,
      byteRangeLength: 100,
    );
    final candidate = catcatch.CatCatchTask.flowSelectionCandidateAllowed;

    expect(
      candidate(
        candidates: {range.url},
        identity: range.selectionIdentity,
        url: range.url,
        hasByteRange: true,
        identityVersioned: true,
      ),
      isFalse,
    );
    expect(
      candidate(
        candidates: {range.url},
        identity: range.selectionIdentity,
        url: range.url,
        hasByteRange: true,
        identityVersioned: false,
      ),
      isTrue,
    );
  });

  test('failed CatCatch task uses fallback only when its error is null',
      () async {
    final fallback = appLocalizationsForLocale(const Locale('zh', 'CN'))
        .notificationBannerTaskFailedHeading;
    for (final (error, expected) in <(String?, String)>[
      (null, fallback),
      ('provider detail: HTTP 503', 'provider detail: HTTP 503'),
    ]) {
      final notifier = _Notifier();
      final executions = TaskFlowExecutionNotifier();
      final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
      final subTask = FlowSubTask(
        blockTypeKey: 'catcatch',
        blockLabel: '下载',
        subTaskId: 'pending',
        subTaskType: 'catcatch',
        status: TaskStatus.waiting,
      );
      executions.addSubTask(execId, subTask);
      late String taskId;
      when(() => notifier.addTask(any(), any(),
          taskId: any(named: 'taskId'),
          flowExecutionId: any(named: 'flowExecutionId'),
          flowManagedSelection: any(named: 'flowManagedSelection'),
          deferSingleResourceSelection:
              any(named: 'deferSingleResourceSelection'))).thenAnswer(
        (invocation) {
          taskId = invocation.namedArguments[#taskId] as String;
          return taskId;
        },
      );
      when(() => notifier.state).thenAnswer((_) => [
            catcatch.CatCatchTask(
              id: taskId,
              url: 'https://x',
              expectedDurationSec: 0,
              createdAt: DateTime(2026),
              status: catcatch.TaskStatus.failed,
              error: error,
            ),
          ]);

      await expectLater(
        executeCatCatchBlock(
          def: BlockTypeDefinition.catcatch,
          block: TaskFlowBlock(typeKey: BlockType.catcatch),
          input: 'https://x',
          execId: execId,
          execNotifier: executions,
          flowSubTask: subTask,
          catcatchNotifier: notifier,
          taskFailedFallback: fallback,
          pollInterval: const Duration(milliseconds: 1),
        ),
        throwsA(isA<BlockExecutionException>().having(
          (exception) => exception.message,
          'message',
          expected,
        )),
      );
      executions.dispose();
    }
  });

  test('automatic with prompt includes compatible split-track choices',
      () async {
    const audioSplit = MediaResource(
      url: 'https://x/audio.m4a',
      name: 'audio split',
      ext: 'm4a',
      groupId: 'split',
      isLikelySplitTrack: true,
    );
    final notifier = _Notifier();
    final executions = TaskFlowExecutionNotifier();
    final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    final subTask = FlowSubTask(
      blockTypeKey: 'catcatch',
      blockLabel: '下载',
      subTaskId: 'pending',
      subTaskType: 'catcatch',
      status: TaskStatus.waiting,
    );
    executions.addSubTask(execId, subTask);
    late String taskId;
    var reads = 0;
    var promptWaits = 0;
    List<MediaResource>? promptedCandidates;
    when(() => notifier.addTask(any(), any(),
        taskId: any(named: 'taskId'),
        flowExecutionId: any(named: 'flowExecutionId'),
        flowManagedSelection: any(named: 'flowManagedSelection'),
        deferSingleResourceSelection: true)).thenAnswer((invocation) {
      taskId = invocation.namedArguments[#taskId] as String;
      return taskId;
    });
    when(() => notifier.state).thenAnswer((_) {
      reads++;
      final chosen = reads > 2;
      return [
        catcatch.CatCatchTask(
          id: taskId,
          url: 'https://x',
          expectedDurationSec: 0,
          createdAt: DateTime(2026),
          status: reads > 5
              ? catcatch.TaskStatus.completed
              : catcatch.TaskStatus.running,
          detectedMedia: const [audio, audioSplit, videoA],
          selectedMedia: chosen ? audio : null,
          steps: chosen
              ? []
              : [
                  const catcatch.StepStatus(
                      type: catcatch.StepType.userSelecting, running: true)
                ],
          downloadedFilePath: reads > 5
              ? p.absolute('tests/fixtures/catcatch/audio_only.mp3')
              : null,
        )
      ];
    });
    when(() => notifier.removeTask(any())).thenReturn(null);
    when(() => notifier.selectMedia(any(), any())).thenReturn(null);

    await executeCatCatchBlock(
      def: BlockTypeDefinition.catcatch,
      block: TaskFlowBlock(
        typeKey: BlockType.catcatch,
        params: {
          'resourceSelectionPolicy': 'automaticWithPrompt',
          'outputPolicy': 'audio',
        },
      ),
      input: 'https://x',
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      catcatchNotifier: notifier,
      onManualWait: (_) => promptWaits++,
      onManualWaitWithCandidates: (_, candidates) {
        promptedCandidates = candidates;
      },
      pollInterval: const Duration(milliseconds: 2),
    );

    expect(promptWaits, 1);
    expect(promptedCandidates, [audio, audioSplit]);
    verifyNever(() => notifier.selectMedia(any(), any()));
  });

  test('manual Follow downstream auto-selects its sole typed candidate',
      () async {
    final notifier = _Notifier();
    final executions = TaskFlowExecutionNotifier();
    final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    final subTask = FlowSubTask(
      blockTypeKey: 'catcatch',
      blockLabel: '下载',
      subTaskId: 'pending',
      subTaskType: 'catcatch',
      status: TaskStatus.waiting,
    );
    executions.addSubTask(execId, subTask);
    late String taskId;
    var reads = 0;
    var promptWaits = 0;
    when(() => notifier.addTask(any(), any(),
        taskId: any(named: 'taskId'),
        flowExecutionId: any(named: 'flowExecutionId'),
        flowManagedSelection: true,
        deferSingleResourceSelection: true)).thenAnswer((invocation) {
      taskId = invocation.namedArguments[#taskId] as String;
      return taskId;
    });
    when(() => notifier.state).thenAnswer((_) {
      reads++;
      final chosen = reads > 2;
      return [
        catcatch.CatCatchTask(
          id: taskId,
          url: 'https://x',
          expectedDurationSec: 0,
          createdAt: DateTime(2026),
          status: reads > 5
              ? catcatch.TaskStatus.completed
              : catcatch.TaskStatus.running,
          detectedMedia: const [audio, videoA],
          selectedMedia: chosen ? audio : null,
          steps: chosen
              ? []
              : [
                  const catcatch.StepStatus(
                      type: catcatch.StepType.userSelecting, running: true)
                ],
          downloadedFilePath: reads > 5
              ? p.absolute('tests/fixtures/catcatch/audio_only.mp3')
              : null,
        )
      ];
    });
    when(() => notifier.removeTask(any())).thenReturn(null);
    when(() => notifier.selectMedia(any(), any())).thenReturn(null);

    await executeCatCatchBlock(
      def: BlockTypeDefinition.catcatch,
      block: TaskFlowBlock(
        typeKey: BlockType.catcatch,
        params: {'outputPolicy': 'followDownstream'},
      ),
      input: 'https://x',
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      catcatchNotifier: notifier,
      nextInputType: IOType.audio,
      onManualWait: (_) => promptWaits++,
      pollInterval: const Duration(milliseconds: 2),
    );

    expect(promptWaits, 0);
    verify(() => notifier.selectMedia(taskId, audio)).called(1);
  });

  test('manual Follow downstream keeps multiple typed candidates in picker',
      () async {
    final notifier = _Notifier();
    final executions = TaskFlowExecutionNotifier();
    final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    final subTask = FlowSubTask(
      blockTypeKey: 'catcatch',
      blockLabel: '下载',
      subTaskId: 'pending',
      subTaskType: 'catcatch',
      status: TaskStatus.waiting,
    );
    executions.addSubTask(execId, subTask);
    late String taskId;
    var reads = 0;
    var promptWaits = 0;
    List<MediaResource>? promptedCandidates;
    when(() => notifier.addTask(any(), any(),
        taskId: any(named: 'taskId'),
        flowExecutionId: any(named: 'flowExecutionId'),
        flowManagedSelection: true,
        deferSingleResourceSelection: true)).thenAnswer((invocation) {
      taskId = invocation.namedArguments[#taskId] as String;
      return taskId;
    });
    when(() => notifier.state).thenAnswer((_) {
      reads++;
      final chosen = reads > 2;
      return [
        catcatch.CatCatchTask(
          id: taskId,
          url: 'https://x',
          expectedDurationSec: 0,
          createdAt: DateTime(2026),
          status: reads > 5
              ? catcatch.TaskStatus.completed
              : catcatch.TaskStatus.running,
          detectedMedia: const [audio, audioB, videoA],
          selectedMedia: chosen ? audio : null,
          steps: chosen
              ? []
              : [
                  const catcatch.StepStatus(
                      type: catcatch.StepType.userSelecting, running: true)
                ],
          downloadedFilePath: reads > 5
              ? p.absolute('tests/fixtures/catcatch/audio_only.mp3')
              : null,
        )
      ];
    });
    when(() => notifier.removeTask(any())).thenReturn(null);
    when(() => notifier.selectMedia(any(), any())).thenReturn(null);

    await executeCatCatchBlock(
      def: BlockTypeDefinition.catcatch,
      block: TaskFlowBlock(
        typeKey: BlockType.catcatch,
        params: {'outputPolicy': 'followDownstream'},
      ),
      input: 'https://x',
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      catcatchNotifier: notifier,
      nextInputType: IOType.audio,
      onManualWait: (_) => promptWaits++,
      onManualWaitWithCandidates: (_, candidates) {
        promptedCandidates = candidates;
      },
      pollInterval: const Duration(milliseconds: 2),
    );

    expect(promptWaits, 1);
    expect(promptedCandidates, [audio, audioB]);
    verifyNever(() => notifier.selectMedia(any(), any()));
  });

  test('manual Follow downstream leaves a sole split track for user choice',
      () async {
    const audioSplit = MediaResource(
      url: 'https://x/s.m4a',
      name: 'split audio',
      ext: 'm4a',
      isLikelySplitTrack: true,
    );
    final notifier = _Notifier();
    final executions = TaskFlowExecutionNotifier();
    final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    final subTask = FlowSubTask(
      blockTypeKey: 'catcatch',
      blockLabel: '下载',
      subTaskId: 'pending',
      subTaskType: 'catcatch',
      status: TaskStatus.waiting,
    );
    executions.addSubTask(execId, subTask);
    late String taskId;
    var reads = 0;
    var promptWaits = 0;
    List<MediaResource>? promptedCandidates;
    when(() => notifier.addTask(any(), any(),
        taskId: any(named: 'taskId'),
        flowExecutionId: any(named: 'flowExecutionId'),
        flowManagedSelection: true,
        deferSingleResourceSelection: true)).thenAnswer((invocation) {
      taskId = invocation.namedArguments[#taskId] as String;
      return taskId;
    });
    when(() => notifier.state).thenAnswer((_) {
      reads++;
      final chosen = reads > 2;
      return [
        catcatch.CatCatchTask(
          id: taskId,
          url: 'https://x',
          expectedDurationSec: 0,
          createdAt: DateTime(2026),
          status: reads > 5
              ? catcatch.TaskStatus.completed
              : catcatch.TaskStatus.running,
          detectedMedia: const [audioSplit],
          selectedMedia: chosen ? audioSplit : null,
          steps: chosen
              ? []
              : [
                  const catcatch.StepStatus(
                      type: catcatch.StepType.userSelecting, running: true)
                ],
          downloadedFilePath: reads > 5
              ? p.absolute('tests/fixtures/catcatch/audio_only.mp3')
              : null,
        )
      ];
    });
    when(() => notifier.removeTask(any())).thenReturn(null);
    when(() => notifier.selectMedia(any(), any())).thenReturn(null);

    await executeCatCatchBlock(
      def: BlockTypeDefinition.catcatch,
      block: TaskFlowBlock(
        typeKey: BlockType.catcatch,
        params: {'outputPolicy': 'followDownstream'},
      ),
      input: 'https://x',
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      catcatchNotifier: notifier,
      nextInputType: IOType.audio,
      onManualWait: (_) => promptWaits++,
      onManualWaitWithCandidates: (_, candidates) {
        promptedCandidates = candidates;
      },
      pollInterval: const Duration(milliseconds: 2),
    );

    expect(promptWaits, 1);
    expect(promptedCandidates, [audioSplit]);
    verifyNever(() => notifier.selectMedia(any(), any()));
  });

  test('manual Follow downstream fails when no safe typed candidate exists',
      () async {
    final notifier = _Notifier();
    final executions = TaskFlowExecutionNotifier();
    final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    final subTask = FlowSubTask(
      blockTypeKey: 'catcatch',
      blockLabel: '下载',
      subTaskId: 'pending',
      subTaskType: 'catcatch',
      status: TaskStatus.waiting,
    );
    executions.addSubTask(execId, subTask);
    late String taskId;
    var promptWaits = 0;
    when(() => notifier.addTask(any(), any(),
        taskId: any(named: 'taskId'),
        flowExecutionId: any(named: 'flowExecutionId'),
        flowManagedSelection: true,
        deferSingleResourceSelection: true)).thenAnswer((invocation) {
      taskId = invocation.namedArguments[#taskId] as String;
      return taskId;
    });
    when(() => notifier.state).thenAnswer((_) => [
          catcatch.CatCatchTask(
            id: taskId,
            url: 'https://x',
            expectedDurationSec: 0,
            createdAt: DateTime(2026),
            status: catcatch.TaskStatus.running,
            detectedMedia: const [videoTransportStream],
            steps: const [
              catcatch.StepStatus(
                  type: catcatch.StepType.userSelecting, running: true)
            ],
          ),
        ]);
    when(() => notifier.removeTask(any())).thenReturn(null);

    await expectLater(
      executeCatCatchBlock(
        def: BlockTypeDefinition.catcatch,
        block: TaskFlowBlock(
          typeKey: BlockType.catcatch,
          params: {'outputPolicy': 'followDownstream'},
        ),
        input: 'https://x',
        execId: execId,
        execNotifier: executions,
        flowSubTask: subTask,
        catcatchNotifier: notifier,
        nextInputType: IOType.audio,
        onManualWait: (_) => promptWaits++,
        pollInterval: const Duration(milliseconds: 2),
      ),
      throwsA(isA<BlockExecutionException>().having(
        (error) => error.message,
        'message',
        contains('没有与下游输入类型兼容的媒体资源'),
      )),
    );

    expect(promptWaits, 0);
    verify(() => notifier.removeTask(taskId)).called(1);
    verifyNever(() => notifier.selectMedia(any(), any()));
  });

  test('automatic with prompt lets the user inspect unclassified resources',
      () async {
    const unclassified = MediaResource(
      url: 'https://x/resource.bin',
      name: 'resource',
      ext: 'bin',
    );
    final notifier = _Notifier();
    final executions = TaskFlowExecutionNotifier();
    final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    final subTask = FlowSubTask(
      blockTypeKey: 'catcatch',
      blockLabel: '下载',
      subTaskId: 'pending',
      subTaskType: 'catcatch',
      status: TaskStatus.waiting,
    );
    executions.addSubTask(execId, subTask);
    late String taskId;
    var reads = 0;
    var promptWaits = 0;
    IOType? actualOutputType;
    FlowPayload? actualOutputPayload;
    when(() => notifier.addTask(any(), any(),
        taskId: any(named: 'taskId'),
        flowExecutionId: any(named: 'flowExecutionId'),
        flowManagedSelection: any(named: 'flowManagedSelection'),
        deferSingleResourceSelection: true)).thenAnswer((invocation) {
      taskId = invocation.namedArguments[#taskId] as String;
      return taskId;
    });
    when(() => notifier.state).thenAnswer((_) {
      reads++;
      final chosen = reads > 2;
      return [
        catcatch.CatCatchTask(
          id: taskId,
          url: 'https://x',
          expectedDurationSec: 0,
          createdAt: DateTime(2026),
          status: reads > 5
              ? catcatch.TaskStatus.completed
              : catcatch.TaskStatus.running,
          detectedMedia: const [unclassified],
          selectedMedia: chosen ? videoA : null,
          steps: chosen
              ? []
              : [
                  const catcatch.StepStatus(
                      type: catcatch.StepType.userSelecting, running: true)
                ],
          downloadedFilePath: reads > 5
              ? p.absolute('tests/fixtures/catcatch/video_only.mp4')
              : null,
        )
      ];
    });
    when(() => notifier.removeTask(any())).thenReturn(null);
    when(() => notifier.selectMedia(any(), any())).thenReturn(null);
    final result = await executeCatCatchBlock(
      def: BlockTypeDefinition.catcatch,
      block: TaskFlowBlock(
        typeKey: BlockType.catcatch,
        params: {
          'resourceSelectionPolicy': 'automaticWithPrompt',
          'outputPolicy': 'followDownstream',
        },
      ),
      input: 'https://x',
      execId: execId,
      execNotifier: executions,
      flowSubTask: subTask,
      catcatchNotifier: notifier,
      nextInputType: IOType.any,
      onManualWait: (_) => promptWaits++,
      onOutputType: (type) => actualOutputType = type,
      onOutputPayload: (payload) => actualOutputPayload = payload,
      pollInterval: const Duration(milliseconds: 2),
    );
    expect(result, p.absolute('tests/fixtures/catcatch/video_only.mp4'));
    expect(promptWaits, 1);
    expect(actualOutputType, IOType.video);
    expect(actualOutputPayload?.type, IOType.video);
    verifyNever(() => notifier.selectMedia(any(), any()));
  });

  test('downloaded audio fails before a declared-video consumer starts',
      () async {
    final notifier = _Notifier();
    final executions = TaskFlowExecutionNotifier();
    final execId = executions.addExecution(flowId: 'flow', flowName: 'Flow');
    final subTask = FlowSubTask(
        blockTypeKey: 'catcatch',
        blockLabel: '下载',
        subTaskId: 'pending',
        subTaskType: 'catcatch',
        status: TaskStatus.waiting);
    executions.addSubTask(execId, subTask);
    late String taskId;
    when(() => notifier.addTask(any(), any(),
            taskId: any(named: 'taskId'),
            flowExecutionId: any(named: 'flowExecutionId'),
            flowManagedSelection: any(named: 'flowManagedSelection')))
        .thenAnswer((invocation) {
      taskId = invocation.namedArguments[#taskId] as String;
      return taskId;
    });
    when(() => notifier.state).thenAnswer((_) => [
          catcatch.CatCatchTask(
            id: taskId,
            url: 'https://x',
            expectedDurationSec: 0,
            createdAt: DateTime(2026),
            status: catcatch.TaskStatus.completed,
            downloadedFilePath:
                p.absolute('tests/fixtures/catcatch/audio_only.mp3'),
            selectedMedia: audio,
          )
        ]);
    await expectLater(
        executeCatCatchBlock(
          def: BlockTypeDefinition.catcatch,
          block: TaskFlowBlock(typeKey: BlockType.catcatch),
          input: 'https://x',
          execId: execId,
          execNotifier: executions,
          flowSubTask: subTask,
          catcatchNotifier: notifier,
          nextInputType: IOType.video,
          pollInterval: const Duration(milliseconds: 1),
        ),
        throwsA(isA<BlockExecutionException>()
            .having((e) => e.message, 'message', contains('音频'))));
    expect(executions.state.single.subTasks.single.status, TaskStatus.failed);
  });
}
