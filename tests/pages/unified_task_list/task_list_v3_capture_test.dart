import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/catcatch/models/catcatch_task.dart' as catcatch;
import 'package:stroom/catcatch/models/media_resource.dart';
import 'package:stroom/catcatch/providers/catcatch_provider.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/unified_task_list/background_task_card.dart';
import 'package:stroom/pages/unified_task_list/catcatch_task_card.dart';
import 'package:stroom/pages/unified_task_list/synthesis_task_card.dart';
import 'package:stroom/pages/unified_task_list/task_flow_card.dart';
import 'package:stroom/pages/unified_task_list_page.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/task_provider.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/models/flow_payload.dart';
import 'package:stroom/task_flow/models/io_type.dart';
import 'package:stroom/task_flow/services/flow_temporary_artifact_storage.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:stroom/task_flow/services/task_flow_execution_service.dart';
import 'package:visibility_detector/visibility_detector.dart';

const _captureKey = ValueKey('task-list-v3-capture');
final _selectionRevealKey = GlobalKey();
final _captureTime = DateTime(2026, 1, 1, 12, 2);
DateTime _captureNow() => _captureTime;

class _Preview {
  final String id;
  final String title;
  final String zhTitle;
  const _Preview(this.id, this.title, this.zhTitle);

  String titleFor(Locale locale) =>
      locale.languageCode == 'zh' ? zhTitle : title;
}

String _flowDetailsCapturePath(
  String name,
  Locale locale,
  Brightness brightness,
) {
  if (locale.languageCode == 'en' && brightness == Brightness.light) {
    return '../../../docs/qa/task_flow_media_selection/$name-en-280x640.png';
  }
  return '../../../docs/qa/task_flow_media_selection/$name-${locale.languageCode}-${brightness.name}-280x640.png';
}

const _previews = <_Preview>[
  _Preview('group-download', 'Course videos · 5 files', '课程视频 · 5 个文件'),
  _Preview('download', 'Coastal line · Episode 03.mp4', '海岸线 · 第 03 集.mp4'),
  _Preview('format-choice', 'Playlist · 6 videos', '播放列表 · 6 个视频'),
  _Preview('synthesis', 'French listening · Lesson 12', '法语听力 · 第 12 课'),
  _Preview('catcatch-single', 'Ocean walk · single video', '海边漫步 · 单个视频'),
  _Preview(
    'catcatch-group',
    'Ocean walk · playlist (5 videos)',
    '海边漫步 · 播放列表（5 个视频）',
  ),
  _Preview('task-flow', 'Record, transcribe and summarize', '录音、转写并总结'),
  _Preview('ocr', 'Workshop notes · 12 pages', '工作坊笔记 · 12 页'),
  _Preview('asr', 'Interview recording · 42 minutes', '采访录音 · 42 分钟'),
  _Preview(
    'audio-separation',
    'Live set · vocals and instruments',
    '现场演出 · 人声与伴奏',
  ),
  _Preview('chat', 'Summarize the interview notes', '总结采访笔记'),
  _Preview('resource-selection', 'Choose a video resource', '选择视频资源'),
  _Preview(
    'checkpoint-error',
    'Recording transcription · checkpoint',
    '录音转写 · 检查点',
  ),
  _Preview('flow-selection', 'Choose a video source', '选择视频来源'),
];

class _PreviewCard {
  final Widget widget;
  final bool initiallyExpanded;
  const _PreviewCard(this.widget, {this.initiallyExpanded = false});
}

class _CaptureCatCatchNotifier extends CatCatchNotifier {
  _CaptureCatCatchNotifier(super.ref, List<catcatch.CatCatchTask> tasks) {
    state = tasks;
  }
}

class _CaptureBackgroundNotifier extends BackgroundTaskNotifier {
  _CaptureBackgroundNotifier(List<BackgroundTask> tasks) {
    state = tasks;
  }
}

class _CaptureTaskListNotifier extends TaskListNotifier {
  _CaptureTaskListNotifier(super.ref);
}

class _CaptureFlowNotifier extends TaskFlowExecutionNotifier {
  _CaptureFlowNotifier(List<TaskFlowExecution> executions) {
    state = executions;
  }
}

_PreviewCard _productionCard(
  _Preview preview, {
  Locale locale = const Locale('en', 'US'),
  List<catcatch.CatCatchTask>? groupTasks,
}) {
  final title = preview.titleFor(locale);
  final zh = locale.languageCode == 'zh';
  final createdAt = _captureNow().subtract(const Duration(minutes: 2));
  CatCatchTaskCardViewState catCatchViewState() =>
      CatCatchTaskCardViewState()..initialized = true;
  BackgroundTaskCardViewState backgroundViewState() =>
      BackgroundTaskCardViewState()..initialized = true;
  SynthesisTaskCardViewState synthesisViewState() =>
      SynthesisTaskCardViewState()..initialized = true;
  TaskFlowCardViewState flowViewState() =>
      TaskFlowCardViewState()..initialized = true;

  switch (preview.id) {
    case 'group-download':
    case 'catcatch-group':
      final group = (groupTasks ?? _groupTasksFor(preview, locale)).first;
      return _PreviewCard(
        CatCatchTaskGroupCard(task: group, now: _captureNow),
        initiallyExpanded: true,
      );

    case 'download':
    case 'catcatch-single':
    case 'format-choice':
    case 'resource-selection':
      final isFormat = preview.id == 'format-choice';
      final isSelection = preview.id == 'resource-selection';
      final task = catcatch.CatCatchTask(
        id: preview.id,
        title: title,
        url: 'https://example.test/video/42',
        expectedDurationSec: 120,
        status: catcatch.TaskStatus.running,
        createdAt: createdAt,
        progress: 68,
        steps: [
          if (isFormat) ...[
            catcatch.StepStatus.done(catcatch.StepType.parsingPlaylist),
            catcatch.StepStatus.running(catcatch.StepType.downloading),
          ] else if (isSelection)
            catcatch.StepStatus.running(catcatch.StepType.userSelecting)
          else ...[
            catcatch.StepStatus.done(catcatch.StepType.fetching),
            catcatch.StepStatus.running(catcatch.StepType.downloading),
          ],
        ],
        detectedMedia: isSelection
            ? [
                MediaResource(
                  url: 'https://example.test/720.mp4',
                  name: '720p',
                  ext: 'mp4',
                ),
                MediaResource(
                  url: 'https://example.test/1080.mp4',
                  name: '1080p',
                  ext: 'mp4',
                ),
              ]
            : const [],
        metadata: {
          if (isFormat) ...{
            'pendingConfirm': 'special_format',
            'pendingConfirmFormat': 'HLS playlist',
          },
        },
      );
      return _PreviewCard(
        CatCatchTaskCard(
          task: task,
          viewState: catCatchViewState(),
          now: _captureNow,
        ),
      );

    case 'synthesis':
      return _PreviewCard(
        SynthesisTaskCard(
          task: SynthesisTask(
            id: 'synthesis',
            title: title,
            status: TaskStatus.paused,
            createdAt: createdAt,
            text: 'Bonjour, bienvenue à la leçon douze.',
            providerConfig: ProviderConfigItem(providerName: 'Local'),
            modelConfig: ModelConfig(name: 'Voice', modelId: 'voice'),
          ),
          viewState: synthesisViewState(),
          now: _captureNow,
        ),
      );

    case 'ocr':
    case 'asr':
    case 'audio-separation':
    case 'chat':
      final type = switch (preview.id) {
        'ocr' => BackgroundTaskType.ocr,
        'asr' => BackgroundTaskType.asr,
        'audio-separation' => BackgroundTaskType.audioSeparation,
        _ => BackgroundTaskType.chat,
      };
      final status = preview.id == 'chat'
          ? TaskStatus.completed
          : preview.id == 'audio-separation'
              ? TaskStatus.paused
              : TaskStatus.waiting;
      return _PreviewCard(
        BackgroundTaskCard(
          task: BackgroundTask(
            id: preview.id,
            type: type,
            title: title,
            status: status,
            createdAt: createdAt,
            result: preview.id == 'chat'
                ? (zh ? '采访笔记摘要已生成。' : 'A concise summary is ready.')
                : null,
            steps: [
              BgTaskStep(
                label: zh ? '连接服务' : 'Connect to service',
                status: status == TaskStatus.completed
                    ? BgStepStatus.completed
                    : BgStepStatus.pending,
              ),
              BgTaskStep(
                label: zh ? '处理媒体' : 'Process media',
                status: status == TaskStatus.completed
                    ? BgStepStatus.completed
                    : BgStepStatus.pending,
              ),
              BgTaskStep(
                label: zh ? '保存结果' : 'Save result',
                status: status == TaskStatus.completed
                    ? BgStepStatus.completed
                    : BgStepStatus.pending,
              ),
            ],
            resultIsComplete: status == TaskStatus.completed,
          ),
          viewState: backgroundViewState(),
          now: _captureNow,
        ),
      );

    case 'task-flow':
    case 'checkpoint-error':
      final interrupted = preview.id == 'checkpoint-error';
      final execution = TaskFlowExecution(
        id: preview.id,
        flowId: 'preview-flow',
        flowName: title,
        status: interrupted
            ? FlowExecutionStatus.interrupted
            : FlowExecutionStatus.running,
        createdAt: createdAt,
        error: interrupted
            ? (zh
                ? '转写文本保存前，任务流已中断。'
                : 'The flow stopped before the transcript was saved.')
            : null,
        initialInputs: interrupted
            ? [
                FlowRunInput(
                  text: zh ? '采访录音.wav' : 'Interview recording.wav',
                  fileName: 'interview.wav',
                ),
              ]
            : const [],
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'record',
            blockLabel: zh ? '录制音频' : 'Record audio',
            subTaskId: 'record',
            subTaskType: 'unknown',
            status: TaskStatus.completed,
          ),
          FlowSubTask(
            blockTypeKey: interrupted ? 'transcribe' : 'ocr',
            blockLabel: interrupted
                ? (zh ? '从语音识别继续' : 'Resume from speech recognition')
                : (zh ? '转写录音' : 'Transcribe recording'),
            subTaskId: interrupted ? 'transcribe' : 'nested-ocr',
            subTaskType: interrupted ? 'unknown' : 'background',
            status: interrupted ? TaskStatus.waiting : TaskStatus.completed,
            outcome: interrupted
                ? FlowStepOutcome.pending
                : FlowStepOutcome.succeeded,
            result: interrupted
                ? null
                : FlowPayload.collection([
                    FlowPayload.text(
                      zh
                          ? '采访转写内容已保存，可在此查看。'
                          : 'Transcript is ready to review.',
                    ),
                    FlowPayload.file(
                      fileReference: '/preview/Interview transcript.txt',
                      type: IOType.file,
                      fileName: zh ? '采访转写.txt' : 'Interview transcript.txt',
                    ),
                  ]),
          ),
          if (!interrupted)
            FlowSubTask(
              blockTypeKey: 'summarize',
              blockLabel: zh ? '总结转写内容' : 'Summarize transcript',
              subTaskId: 'summarize',
              subTaskType: 'unknown',
              status: TaskStatus.waiting,
            ),
        ],
      );
      return _PreviewCard(
        TaskFlowCard(
          execution: execution,
          viewState: flowViewState(),
          now: _captureNow,
        ),
      );

    case 'flow-selection':
      return _PreviewCard(
        TaskFlowCard(
          execution: TaskFlowExecution(
            id: 'selection-flow',
            flowId: 'video-flow',
            flowName: title,
            status: FlowExecutionStatus.running,
            createdAt: createdAt,
            subTasks: [
              FlowSubTask(
                blockTypeKey: 'catcatch',
                blockLabel: zh ? '下载视频' : 'Download video',
                subTaskId: 'metadata-linked-child',
                subTaskType: 'catcatch',
                outcome: FlowStepOutcome.running,
              ),
            ],
          ),
          viewState: TaskFlowCardViewState()..initialized = true,
          initialTaskId: 'selection-child',
          initialTaskSource: NotificationSource.catCatch,
          initialTaskRevealKey: _selectionRevealKey,
          now: _captureNow,
        ),
      );

    default:
      throw StateError('No production widget for ${preview.id}');
  }
}

Widget _app(
  _Preview preview,
  Brightness brightness, {
  Locale locale = const Locale('en', 'US'),
  double textScale = 1,
  bool assumeFlowFilesAvailable = false,
}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: Colors.blue,
    brightness: brightness,
  );
  final catTasks = preview.id == 'group-download' ||
          preview.id == 'catcatch-group'
      ? _groupTasksFor(preview, locale)
      : preview.id == 'flow-selection'
          ? [
              catcatch.CatCatchTask(
                id: 'selection-child',
                title: locale.languageCode == 'zh'
                    ? '讲座页面 · 来源 1'
                    : 'Lecture page · source 1',
                url: 'https://example.test/workshop',
                expectedDurationSec: 0,
                status: catcatch.TaskStatus.running,
                createdAt: _captureNow(),
                metadata: {flowTaskExecutionIdKey: 'selection-flow'},
                steps: [
                  catcatch.StepStatus.running(catcatch.StepType.userSelecting),
                ],
                detectedMedia: const [
                  MediaResource(
                    url: 'https://example.test/lecture.mp4',
                    name: 'Lecture HD.mp4',
                    ext: 'mp4',
                  ),
                  MediaResource(
                    url: 'https://example.test/lecture-audio.m4a',
                    name: 'Lecture audio.m4a',
                    ext: 'm4a',
                  ),
                ],
              ),
            ]
          : <catcatch.CatCatchTask>[];
  final card = _productionCard(preview, locale: locale, groupTasks: catTasks);
  final backgroundTasks = <BackgroundTask>[];
  final executions = <TaskFlowExecution>[];
  if (preview.id == 'task-flow' ||
      preview.id == 'checkpoint-error' ||
      preview.id == 'flow-selection') {
    // TaskFlowCard reads its mock execution and task stores from providers.
    executions.add((card.widget as TaskFlowCard).execution);
  }
  if (preview.id == 'task-flow') {
    backgroundTasks.add(
      BackgroundTask(
        id: 'nested-ocr',
        type: BackgroundTaskType.ocr,
        title: locale.languageCode == 'zh'
            ? '工作坊笔记 · 12 页'
            : 'Workshop notes · 12 pages',
        status: TaskStatus.running,
        createdAt: _captureNow().subtract(const Duration(minutes: 2)),
        downloadedFilePath: assumeFlowFilesAvailable
            ? '/preview/Interview transcript.txt'
            : null,
        steps: [
          BgTaskStep(
            label: locale.languageCode == 'zh' ? '连接服务' : 'Connect to service',
            status: BgStepStatus.completed,
          ),
          BgTaskStep(
            label: locale.languageCode == 'zh' ? '处理媒体' : 'Process media',
            status: BgStepStatus.running,
          ),
        ],
      ),
    );
  }
  return ProviderScope(
    overrides: [
      catcatchTasksProvider.overrideWith(
        (ref) => _CaptureCatCatchNotifier(ref, catTasks),
      ),
      backgroundTasksProvider.overrideWith(
        (ref) => _CaptureBackgroundNotifier(backgroundTasks),
      ),
      taskListProvider.overrideWith((ref) => _CaptureTaskListNotifier(ref)),
      taskFlowExecutionsProvider.overrideWith(
        (ref) => _CaptureFlowNotifier(executions),
      ),
      taskFlowExecutionRestoreStatusProvider.overrideWith(
        (ref) => FlowExecutionRestoreStatus.ready,
      ),
      if (assumeFlowFilesAvailable)
        taskFlowCheckpointAvailabilityCheckProvider.overrideWithValue(
          (executionId, blockId, payload) async => true,
        ),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        fontFamilyFallback: const ['Stroom Capture CJK'],
      ),
      builder: (context, child) => RepaintBoundary(
        key: _captureKey,
        child: MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
      home: Scaffold(
        body: SafeArea(
          child: ListView(
            key: const ValueKey('task-list-capture-scroll'),
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: card.widget,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

List<catcatch.CatCatchTask> _groupTasksFor(
  _Preview preview, [
  Locale locale = const Locale('en', 'US'),
]) {
  const count = 5;
  final ids = List.generate(count, (index) => 'child-$index');
  return [
    catcatch.CatCatchTask(
      id: 'group',
      title: preview.titleFor(locale),
      url: 'https://example.test/playlist',
      expectedDurationSec: 120,
      status: catcatch.TaskStatus.running,
      createdAt: _captureNow().subtract(const Duration(minutes: 2)),
      progress: 68,
      metadata: {
        catcatch.CatCatchTask.groupTaskKey: 'true',
        catcatch.CatCatchTask.groupChildIdsKey: jsonEncode(ids),
      },
    ),
    for (var index = 0; index < count; index++)
      catcatch.CatCatchTask(
        id: ids[index],
        title: locale.languageCode == 'zh'
            ? '视频 ${index + 1}'
            : 'Video ${index + 1}',
        url: 'https://example.test/video/${index + 1}',
        expectedDurationSec: 120,
        status: index < 2
            ? catcatch.TaskStatus.completed
            : catcatch.TaskStatus.running,
        createdAt: _captureNow().subtract(const Duration(minutes: 2)),
        progress: index < 2 ? 100 : 38,
        steps: [
          if (index < 2)
            catcatch.StepStatus.done(catcatch.StepType.downloading)
          else
            catcatch.StepStatus.running(catcatch.StepType.downloading),
        ],
      ),
  ];
}

void main() {
  setUpAll(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  setUpAll(() async {
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    if (flutterRoot == null) return;
    final fontDirectory = '$flutterRoot/bin/cache/artifacts/material_fonts';
    for (final (family, fileName) in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
      (
        'Stroom Capture CJK',
        'tests/assets/fonts/NotoSansCJKSC-CaptureSubset.otf',
      ),
    ]) {
      final fontPath =
          fileName.startsWith('tests/') ? fileName : '$fontDirectory/$fileName';
      final bytes = File(fontPath).readAsBytesSync();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes))))
          .load();
    }
  });

  for (final locale in const [Locale('en', 'US'), Locale('zh', 'CN')]) {
    for (final preview in _previews) {
      for (final brightness in Brightness.values) {
        for (final expanded in [false, true]) {
          testWidgets(
            '${locale.languageCode} ${preview.id} ${brightness.name} ${expanded ? 'expanded' : 'collapsed'}',
            (tester) async {
              tester.view.devicePixelRatio = 1;
              tester.view.physicalSize = const Size(280, 640);
              addTearDown(tester.view.resetPhysicalSize);
              addTearDown(tester.view.resetDevicePixelRatio);
              final title = preview.titleFor(locale);
              final card = _productionCard(preview, locale: locale);
              await tester.pumpWidget(
                _app(preview, brightness, locale: locale),
              );
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));
              if (card.initiallyExpanded != expanded) {
                await tester.tap(find.text(title).first);
                await tester.pump();
                await tester.pump(const Duration(milliseconds: 400));
              }
              if (expanded && preview.id == 'task-flow') {
                expect(find.byType(BackgroundTaskCard), findsNothing);
                expect(
                  find.byKey(const ValueKey('task_flow_details_button')),
                  findsOneWidget,
                );
              }
              if (expanded && preview.id == 'checkpoint-error') {
                expect(
                  find.byKey(const ValueKey('task_flow_details_button')),
                  findsOneWidget,
                );
              }
              if (expanded &&
                  preview.id == 'format-choice' &&
                  locale.languageCode == 'zh') {
                expect(find.text('检测到特殊格式'), findsOneWidget);
                expect(find.text('自动处理'), findsOneWidget);
                expect(find.text('保留原始格式'), findsOneWidget);
              }
              await expectLater(
                find.byKey(_captureKey),
                matchesGoldenFile(
                  '../../../docs/qa/task-list-v3/${preview.id}-${locale.languageCode == 'zh' ? 'zh-' : ''}${brightness.name}-${expanded ? 'expanded' : 'collapsed'}-280x640.png',
                ),
              );
            },
          );
        }
      }
    }
  }

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(600, 960),
    const Size(840, 620),
    const Size(1280, 800),
    const Size(640, 360),
  ]) {
    for (final brightness in Brightness.values) {
      for (final expanded in [false, true]) {
        testWidgets(
          'download ${size.width.toInt()}x${size.height.toInt()} ${brightness.name} ${expanded ? 'expanded' : 'collapsed'}',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = size;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            await tester.pumpWidget(
              _app(
                _previews.firstWhere((preview) => preview.id == 'download'),
                brightness,
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            if (expanded) {
              await tester.tap(find.text('Coastal line · Episode 03.mp4'));
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));
            }
            await expectLater(
              find.byKey(_captureKey),
              matchesGoldenFile(
                '../../../docs/qa/task-list-v3/download-${brightness.name}-${expanded ? 'expanded' : 'collapsed'}-${size.width.toInt()}x${size.height.toInt()}.png',
              ),
            );
          },
        );
      }
    }
  }

  for (final locale in const [Locale('en', 'US'), Locale('zh', 'CN')]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'flow detail page capture ${locale.languageCode} ${brightness.name}',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(280, 640);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          const preview = _Preview(
            'task-flow',
            'Record, transcribe and summarize',
            '录音、转写并总结',
          );
          await tester.pumpWidget(
            _app(
              preview,
              brightness,
              locale: locale,
              textScale: 1.6,
              assumeFlowFilesAvailable: true,
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text(preview.titleFor(locale)));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester
              .tap(find.byKey(const ValueKey('task_flow_details_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await expectLater(
            find.byKey(_captureKey),
            matchesGoldenFile(
              _flowDetailsCapturePath('flow-details', locale, brightness),
            ),
          );
        },
      );
    }
  }

  testWidgets('flow media selection has a rendered reference capture', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(280, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const preview = _Preview(
      'flow-selection',
      'Choose a video source',
      '选择视频来源',
    );
    await tester.pumpWidget(_app(preview, Brightness.light));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(preview.title));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Waiting for selection'), findsOneWidget);
    expect(find.text('0 / 1'), findsNothing);
    expect(find.byKey(_selectionRevealKey), findsOneWidget);
    await expectLater(
      find.byKey(_captureKey),
      matchesGoldenFile(
        '../../../docs/qa/task_flow_media_selection/flow-media-selection-en-280x640-1x-light.png',
      ),
    );
  });

  for (final locale in const [Locale('en', 'US'), Locale('zh', 'CN')]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'flow file details capture ${locale.languageCode} ${brightness.name}',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(280, 640);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          const preview = _Preview(
            'task-flow',
            'Record, transcribe and summarize',
            '录音、转写并总结',
          );
          await tester.pumpWidget(
            _app(
              preview,
              brightness,
              locale: locale,
              textScale: 1.6,
              assumeFlowFilesAvailable: true,
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text(preview.titleFor(locale)));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester
              .tap(find.byKey(const ValueKey('task_flow_details_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.dragFrom(const Offset(140, 550), const Offset(0, -420));
          await tester.pump(const Duration(milliseconds: 400));
          final file = find
              .text(
                locale.languageCode == 'zh'
                    ? '采访转写.txt'
                    : 'Interview transcript.txt',
              )
              .first;
          await tester.ensureVisible(file);
          await tester.tap(file);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 800));
          expect(find.byType(BottomSheet), findsOneWidget);
          await expectLater(
            find.byType(Overlay).last,
            matchesGoldenFile(
              _flowDetailsCapturePath(
                'flow-file-details',
                locale,
                brightness,
              ),
            ),
          );
        },
      );
    }
  }

  testWidgets('expanded group actions remain reachable in short landscape', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 360);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _app(
        _previews.firstWhere((preview) => preview.id == 'group-download'),
        Brightness.light,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const ValueKey('task-list-capture-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    final delete = find.text('Delete');
    expect(delete, findsOneWidget);
    await tester.ensureVisible(delete);
    await tester.pump();
    expect(tester.getRect(delete).bottom, lessThanOrEqualTo(360));
    expect(tester.takeException(), isNull);
  });
}
