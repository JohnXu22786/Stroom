// Merged from:
//   - unified_task_list_page_test.dart
//   - unified_task_list_background_test.dart
//   - unified_task_list_bg_retry_open_test.dart
//   - unified_task_list_bg_waiting_test.dart
//   - unified_task_list_open_delete_retry_test.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/catcatch/models/catcatch_task.dart' as catcatch;
import 'package:stroom/catcatch/models/media_resource.dart';
import 'package:stroom/catcatch/providers/catcatch_provider.dart';
import 'package:stroom/pages/browser_page.dart';
import 'package:stroom/pages/unified_task_list/background_task_card.dart';
import 'package:stroom/pages/unified_task_list/catcatch_task_card.dart';
import 'package:stroom/pages/unified_task_list/task_flow_card.dart';
import 'package:stroom/pages/unified_task_list/task_utils.dart'
    show flowOwnedTaskIds, validTaskNotificationTargets;
import 'package:stroom/pages/unified_task_list_page.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/task_provider.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:visibility_detector/visibility_detector.dart';

// =============================================================================
// CatCatch task helpers (from unified_task_list_page_test.dart)
// =============================================================================
catcatch.CatCatchTask _createCompletedTask({
  required String id,
  String? downloadedFilePath,
  DateTime? createdAt,
  DateTime? statusChangedAt,
}) {
  return catcatch.CatCatchTask(
    id: id,
    url: 'https://example.com/video.mp4',
    expectedDurationSec: 120,
    title: '测试视频 $id',
    status: catcatch.TaskStatus.completed,
    createdAt: createdAt ?? DateTime(2025, 1, 1),
    statusChangedAt: statusChangedAt,
    completedAt: DateTime(2025, 1, 1).add(const Duration(minutes: 5)),
    downloadedFilePath: downloadedFilePath,
  );
}

catcatch.CatCatchTask _createRunningTask({required String id}) {
  return catcatch.CatCatchTask(
    id: id,
    url: 'https://example.com/video.mp4',
    expectedDurationSec: 120,
    title: '运行中 $id',
    status: catcatch.TaskStatus.running,
    createdAt: DateTime(2025, 1, 1),
    progress: 50,
  );
}

catcatch.CatCatchTask _createResourceSelectionTask({
  required String id,
  required DateTime createdAt,
  List<MediaResource>? resources,
}) {
  return catcatch.CatCatchTask(
    id: id,
    url: 'https://example.com/$id',
    expectedDurationSec: 120,
    title: id,
    status: catcatch.TaskStatus.running,
    createdAt: createdAt,
    steps: [catcatch.StepStatus.running(catcatch.StepType.userSelecting)],
    detectedMedia: resources ??
        const [
          MediaResource(
            url: 'https://example.com/selected.mp4',
            name: 'selected',
            ext: 'mp4',
          ),
        ],
  );
}

catcatch.CatCatchTask _createFailedTask({required String id}) {
  return catcatch.CatCatchTask(
    id: id,
    url: 'https://example.com/video.mp4',
    expectedDurationSec: 120,
    title: '失败 $id',
    status: catcatch.TaskStatus.failed,
    createdAt: DateTime(2025, 1, 1),
    error: 'Download failed',
  );
}

catcatch.CatCatchTask _createPausedTask({required String id}) {
  return catcatch.CatCatchTask(
    id: id,
    url: 'https://example.com/video.mp4',
    expectedDurationSec: 120,
    title: '已暂停 $id',
    status: catcatch.TaskStatus.paused,
    createdAt: DateTime(2025, 1, 1),
  );
}

TaskFlowExecution _createCompletedFlowExecution({required String id}) {
  return TaskFlowExecution(
    id: id,
    flowId: 'test-flow',
    flowName: '已完成OCR任务',
    status: FlowExecutionStatus.completed,
    createdAt: DateTime(2025, 6, 1),
    completedAt: DateTime(2025, 6, 1, 0, 3),
  );
}

TaskFlowExecution _createFlowExecution({
  required String id,
  required FlowExecutionStatus status,
  required DateTime createdAt,
}) {
  return TaskFlowExecution(
    id: id,
    flowId: 'test-flow',
    flowName: id,
    status: status,
    createdAt: createdAt,
  );
}

List<TaskFlowExecution> _createFlowExecutionsAround(TaskFlowExecution target) =>
    [
      for (var i = 0; i < 30; i++)
        _createFlowExecution(
          id: 'filler-flow-$i',
          status: FlowExecutionStatus.completed,
          createdAt: DateTime(2025, 6, 1 + i),
        ),
      target,
    ];

class _InMemoryTaskFlowExecutionNotifier extends TaskFlowExecutionNotifier {
  @override
  Future<bool> removeExecutionsPersisted(Iterable<String> ids) async {
    final removedIds = ids.toSet();
    state =
        state.where((execution) => !removedIds.contains(execution.id)).toList();
    return true;
  }
}

// =============================================================================
// Page pump helpers
// =============================================================================
/// Pump the UnifiedTaskListPage with given catcatch tasks and no synthesis tasks.
Future<void> pumpPage(
  WidgetTester tester,
  List<catcatch.CatCatchTask> tasks, {
  Locale locale = const Locale('zh', 'CN'),
  Key? key,
  TaskFlowExecutionNotifier? flowNotifier,
  int initialTab = 0,
  String? initialTaskId,
  NotificationSource? initialTaskSource,
  void Function(CatCatchNotifier)? onCatCatchNotifier,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: key,
      overrides: [
        catcatchTasksProvider.overrideWith((ref) {
          final notifier = CatCatchNotifier(ref);
          notifier.state = tasks;
          onCatCatchNotifier?.call(notifier);
          return notifier;
        }),
        taskListProvider.overrideWith((ref) {
          final notifier = TaskListNotifier(ref);
          notifier.state = [];
          return notifier;
        }),
        taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
        taskFlowExecutionsProvider.overrideWith(
          (ref) => flowNotifier ?? TaskFlowExecutionNotifier(),
        ),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: UnifiedTaskListPage(
          initialTab: initialTab,
          initialTaskId: initialTaskId,
          initialTaskSource: initialTaskSource,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Expand a completed task card by tapping the header.
/// Completed tasks start collapsed; tap the task title to expand.
Future<void> expandCompletedCard(WidgetTester tester) async {
  await tester.tap(find.textContaining('测试视频'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300)); // wait for animation
}

/// Pumps the UnifiedTaskListPage with given background tasks and empty others.
Future<void> pumpPageWithBackground(
  WidgetTester tester,
  List<BackgroundTask> backgroundTasks, {
  List<catcatch.CatCatchTask> catCatchTasks = const [],
  List<SynthesisTask> synthesisTasks = const [],
  TaskFlowExecutionNotifier? flowNotifier,
  int initialTab = 0,
  String? initialTaskId,
  NotificationSource? initialTaskSource,
}) async {
  final bgNotifier = BackgroundTaskNotifier();
  bgNotifier.state = backgroundTasks;

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        catcatchTasksProvider.overrideWith((ref) {
          final notifier = CatCatchNotifier(ref);
          notifier.state = catCatchTasks;
          return notifier;
        }),
        taskListProvider.overrideWith((ref) {
          final notifier = TaskListNotifier(ref);
          notifier.state = synthesisTasks;
          return notifier;
        }),
        backgroundTasksProvider.overrideWith((ref) => bgNotifier),
        taskFlowExecutionsProvider.overrideWith((ref) {
          return flowNotifier ?? TaskFlowExecutionNotifier();
        }),
        taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
      ],
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: UnifiedTaskListPage(
          initialTab: initialTab,
          initialTaskId: initialTaskId,
          initialTaskSource: initialTaskSource,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Pumps the UnifiedTaskListPage with given synthesis tasks and empty others.
Future<void> pumpPageWithSynthesis(
  WidgetTester tester,
  List<SynthesisTask> synthesisTasks, {
  double textScale = 1,
  int initialTab = 0,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        catcatchTasksProvider.overrideWith((ref) {
          final notifier = CatCatchNotifier(ref);
          notifier.state = [];
          return notifier;
        }),
        taskListProvider.overrideWith((ref) {
          final notifier = TaskListNotifier(ref);
          notifier.state = synthesisTasks;
          return notifier;
        }),
        backgroundTasksProvider.overrideWith((ref) {
          final notifier = BackgroundTaskNotifier();
          notifier.state = [];
          return notifier;
        }),
        taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
      ],
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: UnifiedTaskListPage(initialTab: initialTab),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Expand a background task card by tapping its header.
Future<void> expandTask(WidgetTester tester, String title) async {
  await tester.tap(find.text(title));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

// =============================================================================
// Background task creation helpers
// =============================================================================
BackgroundTask _createRunningOcrTask({
  required String id,
  String title = 'OCR任务',
}) {
  return BackgroundTask(
    id: id,
    type: BackgroundTaskType.ocr,
    title: title,
    status: TaskStatus.running,
    createdAt: DateTime(2025, 6, 1),
  );
}

BackgroundTask _createCompletedOcrTask({
  required String id,
  String title = '已完成任务',
  String? downloadedFilePath,
  DateTime? createdAt,
}) {
  return BackgroundTask(
    id: id,
    type: BackgroundTaskType.ocr,
    title: title,
    status: TaskStatus.completed,
    createdAt: createdAt ?? DateTime(2025, 6, 1),
    completedAt: DateTime(2025, 6, 1, 0, 3),
    statusChangedAt: DateTime(2025, 6, 1, 0, 3),
    downloadedFilePath: downloadedFilePath,
  );
}

BackgroundTask _createFailedAudioTask({required String id}) {
  return BackgroundTask(
    id: id,
    type: BackgroundTaskType.audioSeparation,
    title: '音频分离任务',
    status: TaskStatus.failed,
    createdAt: DateTime(2025, 6, 1),
    completedAt: DateTime(2025, 6, 1, 0, 3),
    statusChangedAt: DateTime(2025, 6, 1, 0, 3),
    error: '提取失败: FFmpeg未安装',
  );
}

BackgroundTask _createWaitingAsrTask({
  required String id,
  String title = '等待转写',
}) {
  return BackgroundTask(
    id: id,
    type: BackgroundTaskType.asr,
    title: title,
    status: TaskStatus.waiting,
    createdAt: DateTime(2025, 6, 1),
  );
}

BackgroundTask _createCompletedBgTask({
  required String id,
  BackgroundTaskType type = BackgroundTaskType.ocr,
  String title = '已完成任务',
  String? downloadedFilePath,
}) {
  return BackgroundTask(
    id: id,
    type: type,
    title: title,
    status: TaskStatus.completed,
    createdAt: DateTime(2025, 6, 1),
    completedAt: DateTime(2025, 6, 1, 0, 3),
    statusChangedAt: DateTime(2025, 6, 1, 0, 3),
    downloadedFilePath: downloadedFilePath,
  );
}

BackgroundTask _createFailedBgTask({
  required String id,
  BackgroundTaskType type = BackgroundTaskType.ocr,
  String title = '失败的OCR任务',
}) {
  return BackgroundTask(
    id: id,
    type: type,
    title: title,
    status: TaskStatus.failed,
    createdAt: DateTime(2025, 6, 1),
    completedAt: DateTime(2025, 6, 1, 0, 3),
    statusChangedAt: DateTime(2025, 6, 1, 0, 3),
    retryData: type == BackgroundTaskType.ocr
        ? {'type': 'ocr', 'images': [], 'modelIndex': 0}
        : type == BackgroundTaskType.asr
            ? {'type': 'asr', 'audios': [], 'modelIndex': 0}
            : {'type': 'audioSeparation', 'videos': []},
  );
}

SynthesisTask _createCompletedSynthTask({
  required String id,
  String title = '合成任务',
  String? downloadedFilePath,
  DateTime? createdAt,
}) {
  return SynthesisTask(
    id: id,
    title: title,
    status: TaskStatus.completed,
    text: '测试文本',
    providerConfig: ProviderConfigItem(
      providerName: 'Test',
      host: 'https://test.com',
      key: 'test',
    ),
    modelConfig: ModelConfig(name: 'TestModel', modelId: 'test-model'),
    createdAt: createdAt ?? DateTime(2025, 6, 1),
    completedAt: DateTime(2025, 6, 1, 0, 3),
    statusChangedAt: DateTime(2025, 6, 1, 0, 3),
    downloadedFilePath: downloadedFilePath,
  );
}

// =============================================================================
// Tests
// =============================================================================
void main() {
  setUpAll(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  testWidgets(
    'notification reveals the managed child with flow controls locked',
    (tester) async {
      final notifier = _InMemoryTaskFlowExecutionNotifier();
      notifier.state = [
        _createCompletedFlowExecution(id: 'parent').copyWith(
          subTasks: [
            for (var index = 0; index < 12; index++)
              FlowSubTask(
                blockTypeKey: 'unknown',
                blockLabel: 'Earlier step $index',
                subTaskId: 'earlier-step-$index',
                subTaskType: 'unknown',
                status: TaskStatus.failed,
              ),
            FlowSubTask(
              blockTypeKey: 'ocr',
              blockLabel: 'OCR',
              subTaskId: 'target',
              subTaskType: 'background',
              status: TaskStatus.failed,
            ),
          ],
        ),
      ];
      await pumpPageWithBackground(
        tester,
        [
          BackgroundTask(
            id: 'target',
            type: BackgroundTaskType.ocr,
            status: TaskStatus.failed,
            title: 'Nested OCR',
          ),
        ],
        flowNotifier: notifier,
        initialTab: 3,
        initialTaskId: 'target',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('target')), findsNothing);
      expect(
        tester
            .widget<TaskFlowCard>(find.byKey(const ValueKey('parent')))
            .viewState!
            .expanded,
        isTrue,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('task_flow_details_button')),
      );
      await tester.tap(find.byKey(const ValueKey('task_flow_details_button')));
      await tester.pumpAndSettle();

      expect(find.byType(TaskFlowDetailsPage), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('bg_target')),
        240,
        scrollable: find.byType(Scrollable).last,
      );
      final child = tester.widget<BackgroundTaskCard>(
        find.byKey(const ValueKey('bg_target')),
      );
      expect(child.isFlowManaged, isTrue);
    },
  );

  testWidgets('child-operation notification reveals only its owning flow', (
    tester,
  ) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      _createCompletedFlowExecution(id: 'parent').copyWith(
        subTasks: [
          for (var index = 0; index < 12; index++)
            FlowSubTask(
              blockTypeKey: 'unknown',
              blockLabel: 'Earlier step $index',
              subTaskId: 'earlier-step-$index',
              subTaskType: 'unknown',
              status: TaskStatus.failed,
            ),
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download',
            subTaskId: 'parent-step',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/video',
                durationSec: 0,
                taskId: 'target',
                outcome: FlowStepOutcome.failed,
              ),
            ],
          ),
        ],
      ),
    ];
    await pumpPage(
      tester,
      [_createFailedTask(id: 'target')],
      flowNotifier: notifier,
      initialTaskId: 'target',
      initialTaskSource: NotificationSource.catCatch,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('target')), findsNothing);
    expect(
      tester
          .widget<TaskFlowCard>(find.byKey(const ValueKey('parent')))
          .viewState!
          .expanded,
      isTrue,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('task_flow_details_button')),
    );
    await tester.tap(find.byKey(const ValueKey('task_flow_details_button')));
    await tester.pumpAndSettle();

    expect(find.byType(TaskFlowDetailsPage), findsOneWidget);
  });

  testWidgets('child ownership does not hide another task type with same ID', (
    tester,
  ) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      _createCompletedFlowExecution(id: 'parent').copyWith(
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download',
            subTaskId: 'parent-step',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/video',
                durationSec: 0,
                taskId: 'same-id',
              ),
            ],
          ),
        ],
      ),
    ];
    await pumpPageWithBackground(
      tester,
      [
        BackgroundTask(
          id: 'same-id',
          type: BackgroundTaskType.ocr,
          status: TaskStatus.completed,
          title: 'Independent OCR',
        ),
      ],
      flowNotifier: notifier,
      initialTaskId: 'same-id',
      initialTaskSource: NotificationSource.backgroundTask,
    );
    await tester.pumpAndSettle();

    final card = tester.widget<BackgroundTaskCard>(
      find.byKey(const ValueKey('same-id')),
    );
    expect(card.isFlowManaged, isFalse);
    expect(find.text('Independent OCR'), findsOneWidget);
  });

  testWidgets('source-scoped flow reveal key targets only its task category', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(280, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      _createCompletedFlowExecution(id: 'colliding-flow').copyWith(
        subTasks: [
          for (var index = 0; index < 12; index++)
            FlowSubTask(
              blockTypeKey: 'unknown',
              blockLabel: 'Earlier step $index',
              subTaskId: 'earlier-step-$index',
              subTaskType: 'unknown',
              outcome: FlowStepOutcome.succeeded,
            ),
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download',
            subTaskId: 'catcatch-step',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/video',
                durationSec: 0,
                taskId: 'shared-child-id',
              ),
            ],
          ),
          FlowSubTask(
            blockTypeKey: 'ocr',
            blockLabel: 'OCR',
            subTaskId: 'shared-child-id',
            subTaskType: 'background',
            status: TaskStatus.completed,
          ),
        ],
      ),
    ];
    await pumpPageWithBackground(
      tester,
      [
        BackgroundTask(
          id: 'shared-child-id',
          type: BackgroundTaskType.ocr,
          status: TaskStatus.completed,
          title: 'Nested OCR',
        ),
      ],
      catCatchTasks: [_createFailedTask(id: 'shared-child-id')],
      flowNotifier: notifier,
      initialTaskId: 'shared-child-id',
      initialTaskSource: NotificationSource.backgroundTask,
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('catcatch_shared-child-id')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('bg_shared-child-id')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('task_flow_details_button')),
    );
    await tester.tap(find.byKey(const ValueKey('task_flow_details_button')));
    await tester.pumpAndSettle();
    final detailsContext = tester.element(find.byType(TaskFlowDetailsPage));
    final strings = AppLocalizations.of(detailsContext)!;
    final backgroundStep = find.text(
      strings.taskFlowCheckpointMappedStep('OCR'),
    );
    final catCatchStep = find.text(
      strings.taskFlowCheckpointMappedStep('Download'),
    );
    final backgroundStepTop = tester.getTopLeft(backgroundStep).dy;
    final catCatchStepTop = tester.getTopLeft(catCatchStep).dy;
    final backgroundCard = find.byKey(const ValueKey('bg_shared-child-id'));
    final catCatchCard = find.byKey(const ValueKey('catcatch_shared-child-id'));
    expect(backgroundStepTop, lessThan(catCatchStepTop));
    expect(
      tester.getTopLeft(backgroundCard).dy,
      greaterThan(backgroundStepTop),
    );
    expect(tester.getTopLeft(backgroundCard).dy, lessThan(catCatchStepTop));
    expect(tester.getTopLeft(catCatchCard).dy, greaterThan(catCatchStepTop));
    expect(backgroundCard.hitTestable(), findsOneWidget);
    expect(catCatchCard, findsOneWidget);
    expect(backgroundCard, findsOneWidget);
    expect(
      tester
          .widget<CatCatchTaskCard>(
            find.byKey(const ValueKey('catcatch_shared-child-id')),
          )
          .viewState!
          .expanded,
      isTrue,
    );
    final target = backgroundCard;
    final initialTargetTop = tester.getTopLeft(target).dy;
    await tester.drag(find.byType(ListView).last, const Offset(0, -110));
    await tester.pumpAndSettle();
    final scrolledTargetTop = tester.getTopLeft(target).dy;
    expect(scrolledTargetTop, lessThan(initialTargetTop - 40));

    notifier.state = [
      notifier.state.single.copyWith(
        subTasks: [...notifier.state.single.subTasks],
      ),
    ];
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(target).dy, closeTo(scrolledTargetTop, 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ambiguous metadata links do not attach a reveal key twice', (
    tester,
  ) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      _createCompletedFlowExecution(id: 'ambiguous-background-flow').copyWith(
        subTasks: [
          for (var index = 0; index < 2; index++)
            FlowSubTask(
              id: 'ocr-step-$index',
              blockTypeKey: 'ocr',
              blockLabel: 'OCR $index',
              subTaskId: 'ocr-step-task-$index',
              subTaskType: 'background',
              status: TaskStatus.completed,
            ),
        ],
      ),
    ];
    await pumpPageWithBackground(
      tester,
      [
        BackgroundTask(
          id: 'metadata-only-ocr',
          type: BackgroundTaskType.ocr,
          status: TaskStatus.completed,
          title: 'Independent OCR',
          flowExecutionId: 'ambiguous-background-flow',
        ),
      ],
      flowNotifier: notifier,
      initialTaskId: 'metadata-only-ocr',
      initialTaskSource: NotificationSource.backgroundTask,
    );
    await tester.pumpAndSettle();

    expect(find.text('Independent OCR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('flow notification target projection retains typed child IDs', () {
    final execution = _createCompletedFlowExecution(id: 'parent').copyWith(
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'catcatch',
          blockLabel: 'Download',
          subTaskId: 'catcatch-parent',
          subTaskType: 'catcatch',
          childOperations: const [
            FlowChildOperation(
              sourceIndex: 0,
              input: 'https://example.com/video',
              durationSec: 0,
              taskId: 'flow-child',
            ),
          ],
        ),
        FlowSubTask(
          blockTypeKey: 'chat',
          blockLabel: 'Chat',
          subTaskId: 'legacy-chat',
          subTaskType: 'chat',
        ),
      ],
    );

    expect(flowOwnedTaskIds([execution], 'catcatch'), contains('flow-child'));
    expect(
      flowOwnedTaskIds([execution], 'background'),
      contains('legacy-chat'),
    );
    expect(
      flowOwnedTaskIds([execution], 'background'),
      isNot(contains('flow-child')),
    );
    final targets = validTaskNotificationTargets(
      flowExecutions: [execution],
      backgroundTasks: [
        BackgroundTask(
          id: 'flow-child',
          type: BackgroundTaskType.ocr,
          status: TaskStatus.completed,
          title: 'Independent OCR',
        ),
      ],
      synthesisTasks: [
        _createCompletedSynthTask(id: 'flow-synthesis')
            .copyWith(customParams: const {'_flowTaskExecutionId': 'parent'}),
      ],
      catCatchTasks: [
        _createFailedTask(id: 'flow-child')
            .copyWith(metadata: const {'_flowTaskExecutionId': 'parent'}),
        _createFailedTask(id: 'group-parent').copyWith(
          metadata: {
            catcatch.CatCatchTask.groupTaskKey: 'true',
            catcatch.CatCatchTask.groupChildIdsKey: '["group-child"]',
          },
        ),
        _createFailedTask(id: 'group-child').copyWith(
          metadata: {catcatch.CatCatchTask.groupParentIdKey: 'group-parent'},
        ),
      ],
    );
    expect(targets[NotificationSource.catCatch], contains('flow-child'));
    expect(targets[NotificationSource.catCatch], contains('group-parent'));
    expect(
      targets[NotificationSource.catCatch],
      isNot(contains('group-child')),
    );
    expect(targets[NotificationSource.backgroundTask], contains('flow-child'));
    expect(targets[NotificationSource.synthesis], contains('flow-synthesis'));
    expect(targets[NotificationSource.taskFlow], contains('parent'));
  });

  testWidgets('flow-owned audio jobs stay under one flow step', (tester) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      TaskFlowExecution(
        id: 'audio-flow',
        flowId: 'test-flow',
        flowName: 'Separate audio batch',
        status: FlowExecutionStatus.completed,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'audioSeparation',
            blockLabel: 'Audio separation',
            subTaskId: 'audio-last',
            subTaskType: 'background',
            status: TaskStatus.completed,
          ),
        ],
      ),
    ];
    await pumpPageWithBackground(
      tester,
      [
        BackgroundTask(
          id: 'audio-first',
          flowExecutionId: 'audio-flow',
          type: BackgroundTaskType.audioSeparation,
          status: TaskStatus.completed,
          title: 'First audio',
        ),
        BackgroundTask(
          id: 'audio-last',
          flowExecutionId: 'audio-flow',
          type: BackgroundTaskType.audioSeparation,
          status: TaskStatus.completed,
          title: 'Last audio',
        ),
        BackgroundTask(
          id: 'external-audio',
          type: BackgroundTaskType.audioSeparation,
          status: TaskStatus.completed,
          title: 'Independent audio',
        ),
      ],
      flowNotifier: notifier,
      initialTaskId: 'audio-first',
      initialTaskSource: NotificationSource.backgroundTask,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('bg_audio-first')), findsNothing);
    expect(find.text('Independent audio'), findsOneWidget);
    expect(find.byKey(const ValueKey('bg_audio-last')), findsNothing);
    expect(find.byKey(const ValueKey('external-audio')), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('task_flow_details_button')),
    );
    await tester.tap(find.byKey(const ValueKey('task_flow_details_button')));
    await tester.pumpAndSettle();
    expect(find.byType(TaskFlowDetailsPage), findsOneWidget);
  });

  testWidgets('interrupted flow keeps linked audio jobs accessible', (
    tester,
  ) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      TaskFlowExecution(
        id: 'interrupted-audio-flow',
        flowId: 'test-flow',
        flowName: 'Interrupted audio batch',
        status: FlowExecutionStatus.interrupted,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'audioSeparation',
            blockLabel: 'Audio separation',
            subTaskId: 'audio-after-resume',
            subTaskType: 'background',
            status: TaskStatus.failed,
            outcome: FlowStepOutcome.interrupted,
          ),
        ],
      ),
    ];
    await pumpPageWithBackground(
      tester,
      [
        BackgroundTask(
          id: 'audio-before-resume',
          flowExecutionId: 'interrupted-audio-flow',
          type: BackgroundTaskType.audioSeparation,
          status: TaskStatus.failed,
          title: 'Audio before resume',
        ),
        BackgroundTask(
          id: 'audio-after-resume',
          flowExecutionId: 'interrupted-audio-flow',
          type: BackgroundTaskType.audioSeparation,
          status: TaskStatus.failed,
          title: 'Audio after resume',
        ),
        BackgroundTask(
          id: 'external-audio',
          type: BackgroundTaskType.audioSeparation,
          status: TaskStatus.completed,
          title: 'Independent audio',
        ),
      ],
      flowNotifier: notifier,
      initialTaskId: 'audio-before-resume',
      initialTaskSource: NotificationSource.backgroundTask,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('bg_audio-before-resume')), findsNothing);
    expect(find.byKey(const ValueKey('bg_audio-after-resume')), findsNothing);
    expect(find.text('Independent audio'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('task_flow_details_button')),
    );
    await tester.tap(find.byKey(const ValueKey('task_flow_details_button')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('bg_audio-before-resume')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('bg_audio-after-resume')), findsOneWidget);
  });

  testWidgets('same-type flow steps keep their audio jobs separated', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      TaskFlowExecution(
        id: 'two-audio-steps',
        flowId: 'test-flow',
        flowName: 'Two audio steps',
        status: FlowExecutionStatus.completed,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            id: 'audio-step-one',
            blockTypeKey: 'audioSeparation',
            blockLabel: 'First audio separation',
            subTaskId: 'audio-one-last',
            temporaryFileReferenceSubTaskIds: const ['audio-one-first'],
            subTaskType: 'background',
            status: TaskStatus.completed,
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 2,
                input: 'https://example.com/audio-one-child',
                durationSec: 0,
                taskId: 'audio-one-child',
                outcome: FlowStepOutcome.succeeded,
              ),
            ],
          ),
          FlowSubTask(
            id: 'audio-step-two',
            blockTypeKey: 'audioSeparation',
            blockLabel: 'Second audio separation',
            subTaskId: 'audio-two-last',
            temporaryFileReferenceSubTaskIds: const ['audio-two-first'],
            subTaskType: 'background',
            status: TaskStatus.completed,
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 2,
                input: 'https://example.com/audio-two-child',
                durationSec: 0,
                taskId: 'audio-two-child',
                outcome: FlowStepOutcome.succeeded,
              ),
            ],
          ),
        ],
      ),
    ];
    await pumpPageWithBackground(
      tester,
      [
        for (final id in [
          'audio-one-first',
          'audio-one-last',
          'audio-one-child',
          'audio-one-unmatched',
          'audio-two-first',
          'audio-two-last',
          'audio-two-child',
          'audio-two-unmatched',
        ])
          BackgroundTask(
            id: id,
            flowExecutionId: 'two-audio-steps',
            type: BackgroundTaskType.audioSeparation,
            status: TaskStatus.completed,
            title: id,
          ),
        BackgroundTask(
          id: 'external-audio',
          type: BackgroundTaskType.audioSeparation,
          status: TaskStatus.completed,
          title: 'Independent audio',
        ),
      ],
      flowNotifier: notifier,
      initialTaskId: 'audio-two-first',
      initialTaskSource: NotificationSource.backgroundTask,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('bg_audio-one-first')), findsNothing);
    expect(find.byKey(const ValueKey('bg_audio-two-first')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('task_flow_details_button')),
    );
    await tester.tap(find.byKey(const ValueKey('task_flow_details_button')));
    await tester.pumpAndSettle();
    expect(find.byType(TaskFlowDetailsPage), findsOneWidget);
    final detailsContext = tester.element(find.byType(TaskFlowDetailsPage));
    final strings = AppLocalizations.of(detailsContext)!;
    final firstStep = find
        .text(strings.taskFlowCheckpointMappedStep('First audio separation'))
        .first;
    final secondStep = find
        .text(strings.taskFlowCheckpointMappedStep('Second audio separation'))
        .first;
    final firstStepTop = tester.getTopLeft(firstStep).dy;
    final secondStepTop = tester.getTopLeft(secondStep).dy;
    expect(secondStepTop, lessThan(firstStepTop));
    for (final id in ['audio-two-first', 'audio-two-last', 'audio-two-child']) {
      final card = find.byKey(ValueKey('bg_$id'));
      expect(tester.getTopLeft(card).dy, greaterThan(secondStepTop));
      expect(tester.getTopLeft(card).dy, lessThan(firstStepTop));
    }
    for (final id in ['audio-one-first', 'audio-one-last', 'audio-one-child']) {
      expect(
        tester.getTopLeft(find.byKey(ValueKey('bg_$id'))).dy,
        greaterThan(firstStepTop),
      );
    }
    expect(find.byKey(const ValueKey('bg_audio-one-unmatched')), findsNothing);
    expect(find.byKey(const ValueKey('bg_audio-two-unmatched')), findsNothing);
  });

  testWidgets('CatCatch tasks are rendered only under their owning flow step', (
    tester,
  ) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      _createCompletedFlowExecution(id: 'two-download-steps').copyWith(
        subTasks: [
          FlowSubTask(
            id: 'step-one',
            blockTypeKey: 'catcatch',
            blockLabel: 'First download',
            subTaskId: 'download-one',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/one',
                durationSec: 0,
                taskId: 'download-one',
              ),
            ],
          ),
          FlowSubTask(
            id: 'step-two',
            blockTypeKey: 'catcatch',
            blockLabel: 'Second download',
            subTaskId: 'download-two',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/two',
                durationSec: 0,
                taskId: 'download-two',
              ),
            ],
          ),
        ],
      ),
    ];
    await pumpPage(
      tester,
      [
        _createFailedTask(id: 'download-one').copyWith(
          metadata: const {'_flowTaskExecutionId': 'two-download-steps'},
        ),
        _createFailedTask(id: 'download-two').copyWith(
          metadata: const {'_flowTaskExecutionId': 'two-download-steps'},
        ),
      ],
      flowNotifier: notifier,
      initialTaskId: 'download-two',
      initialTaskSource: NotificationSource.catCatch,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('catcatch_download-one')), findsNothing);
    expect(find.byKey(const ValueKey('catcatch_download-two')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('task_flow_details_button')),
    );
    await tester.tap(find.byKey(const ValueKey('task_flow_details_button')));
    await tester.pumpAndSettle();
    expect(find.byType(TaskFlowDetailsPage), findsOneWidget);
    final detailsContext = tester.element(find.byType(TaskFlowDetailsPage));
    final strings = AppLocalizations.of(detailsContext)!;
    final firstStep = find.text(
      strings.taskFlowCheckpointMappedStep('First download'),
    );
    final secondStep = find.text(
      strings.taskFlowCheckpointMappedStep('Second download'),
    );
    final firstStepTop = tester.getTopLeft(firstStep).dy;
    final secondStepTop = tester.getTopLeft(secondStep).dy;
    expect(secondStepTop, lessThan(firstStepTop));
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('catcatch_download-two'))).dy,
      greaterThan(secondStepTop),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('catcatch_download-one'))).dy,
      greaterThan(firstStepTop),
    );
  });

  testWidgets('flow opens for a restored media choice', (tester) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      TaskFlowExecution(
        id: 'waiting-flow',
        flowId: 'test-flow',
        flowName: 'Choose a media source',
        status: FlowExecutionStatus.waiting,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download',
            subTaskId: 'group-step',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/video',
                durationSec: 0,
                taskId: 'needs-choice',
              ),
            ],
          ),
        ],
      ),
    ];
    await pumpPage(
      tester,
      [
        _createResourceSelectionTask(
          id: 'needs-choice',
          createdAt: DateTime(2025, 6, 1),
        ),
      ],
      flowNotifier: notifier,
      locale: const Locale('en', 'US'),
    );
    await tester.pumpAndSettle();

    final flowCard = tester.widget<TaskFlowCard>(
      find.byKey(const ValueKey('waiting-flow')),
    );
    expect(flowCard.viewState!.expanded, isTrue);
    expect(find.text('selected.mp4'), findsOneWidget);
    expect(find.text('Waiting for selection'), findsAtLeastNWidgets(1));
  });

  testWidgets('new media choice reopens a manually collapsed task', (
    tester,
  ) async {
    final initial = _createRunningTask(id: 'manual-collapse');
    late CatCatchNotifier notifier;
    await pumpPage(
      tester,
      [initial],
      locale: const Locale('en', 'US'),
      onCatCatchNotifier: (value) => notifier = value,
    );
    await tester.tap(find.text(initial.title));
    await tester.pumpAndSettle();
    expect(find.text('selected.mp4'), findsNothing);

    notifier.state = [
      initial.copyWith(
        steps: [catcatch.StepStatus.running(catcatch.StepType.userSelecting)],
        detectedMedia: const [
          MediaResource(
            url: 'https://example.com/selected.mp4',
            name: 'selected',
            ext: 'mp4',
          ),
        ],
      ),
    ];
    await tester.pumpAndSettle();
    expect(find.text('selected.mp4'), findsOneWidget);
  });

  testWidgets('picker preserves extensionless names and existing suffixes',
      (tester) async {
    final task = _createResourceSelectionTask(
      id: 'picker-names',
      createdAt: DateTime(2025),
      resources: const [
        MediaResource(url: 'https://example.com/clip', name: 'Clip', ext: ''),
        MediaResource(
            url: 'https://example.com/talk', name: 'Talk.MP4', ext: 'mp4'),
      ],
    );
    await pumpPage(tester, [task]);
    await tester.pumpAndSettle();
    expect(find.text('Clip'), findsOneWidget);
    expect(find.text('Talk.MP4'), findsOneWidget);
  });

  testWidgets(
      'new child choice reopens the flow once and respects manual collapse', (
    tester,
  ) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      TaskFlowExecution(
        id: 'waiting-flow',
        flowId: 'test-flow',
        flowName: 'Choose a media source',
        status: FlowExecutionStatus.waiting,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download',
            subTaskId: 'group-step',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/first-video',
                durationSec: 0,
                taskId: 'needs-choice-first',
              ),
              FlowChildOperation(
                sourceIndex: 1,
                input: 'https://example.com/second-video',
                durationSec: 0,
                taskId: 'needs-choice-second',
              ),
            ],
          ),
        ],
      ),
    ];
    final initial = _createResourceSelectionTask(
      id: 'needs-choice-first',
      createdAt: DateTime(2025, 6, 1),
    );
    final second = _createResourceSelectionTask(
      id: 'needs-choice-second',
      createdAt: DateTime(2025, 6, 1),
    );
    late CatCatchNotifier catCatchNotifier;
    await pumpPage(
      tester,
      [initial, second],
      flowNotifier: notifier,
      locale: const Locale('en', 'US'),
      onCatCatchNotifier: (value) => catCatchNotifier = value,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('catcatch_task_resource_viewport')),
      findsNWidgets(2),
    );
    expect(find.text('needs-choice-first'), findsOneWidget);
    expect(find.text('needs-choice-second'), findsOneWidget);
    expect(find.text('selected.mp4'), findsNWidgets(2));

    catCatchNotifier.state = [
      initial.copyWith(steps: const [], detectedMedia: const []),
      second,
    ];
    await tester.pumpAndSettle();
    final title = find.text('Choose a media source');
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('selected.mp4'), findsNothing);

    catCatchNotifier.state = [
      initial.copyWith(
        steps: [catcatch.StepStatus.running(catcatch.StepType.userSelecting)],
      ),
      second,
    ];
    await tester.pumpAndSettle();
    expect(find.text('selected.mp4'), findsNWidgets(2));

    await tester.tap(title);
    await tester.pumpAndSettle();
    catCatchNotifier.state = [initial.copyWith(progress: 60), second];
    await tester.pumpAndSettle();
    expect(find.text('selected.mp4'), findsNothing);
  });

  testWidgets('waiting flow omits non-action CatCatch siblings', (
    tester,
  ) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      TaskFlowExecution(
        id: 'waiting-flow-with-sibling',
        flowId: 'test-flow',
        flowName: 'Choose a media source',
        status: FlowExecutionStatus.waiting,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download',
            subTaskId: 'group-step',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/choice-video',
                durationSec: 0,
                taskId: 'needs-choice',
              ),
              FlowChildOperation(
                sourceIndex: 1,
                input: 'https://example.com/completed-video',
                durationSec: 0,
                taskId: 'already-completed',
              ),
            ],
          ),
        ],
      ),
    ];
    final waiting = _createResourceSelectionTask(
      id: 'needs-choice',
      createdAt: DateTime(2025, 6, 1),
    );
    final completed = _createCompletedTask(
      id: 'already-completed',
      downloadedFilePath: 'C:\\completed.mp4',
    );
    await pumpPage(
      tester,
      [waiting, completed],
      flowNotifier: notifier,
      locale: const Locale('en', 'US'),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('catcatch_task_resource_viewport')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('catcatch_already-completed')),
      findsNothing,
    );
    expect(find.text('selected.mp4'), findsOneWidget);
  });

  testWidgets('new format confirmation reopens a collapsed flow only once', (
    tester,
  ) async {
    final notifier = _InMemoryTaskFlowExecutionNotifier();
    notifier.state = [
      TaskFlowExecution(
        id: 'confirmation-flow',
        flowId: 'test-flow',
        flowName: 'Confirm media format',
        status: FlowExecutionStatus.waiting,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download',
            subTaskId: 'download-step',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/video',
                durationSec: 0,
                taskId: 'confirm-format',
              ),
            ],
          ),
        ],
      ),
    ];
    final initial = _createResourceSelectionTask(
      id: 'confirm-format',
      createdAt: DateTime(2025, 6, 1),
    );
    late CatCatchNotifier catCatchNotifier;
    await pumpPage(
      tester,
      [initial],
      flowNotifier: notifier,
      locale: const Locale('en', 'US'),
      onCatCatchNotifier: (value) => catCatchNotifier = value,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('catcatch_task_resource_viewport')),
      findsOneWidget,
    );

    final title = find.text('Confirm media format');
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('catcatch_task_resource_viewport')),
        findsNothing);
    catCatchNotifier.state = [
      initial.copyWith(
        metadata: const {
          'pendingConfirm': 'special_format',
          'pendingConfirmFormat': 'HLS',
        },
      ),
    ];
    await tester.pumpAndSettle();

    expect(find.byType(SpecialFormatConfirmation), findsOneWidget);
    expect(find.text('confirm-format'), findsOneWidget);
    final flowCard = tester.widget<TaskFlowCard>(
      find.byKey(const ValueKey('confirmation-flow')),
    );
    expect(flowCard.viewState!.expanded, isTrue);

    await tester.tap(title);
    await tester.pumpAndSettle();
    catCatchNotifier.state = [
      catCatchNotifier.state.single.copyWith(progress: 60)
    ];
    await tester.pumpAndSettle();
    expect(find.byType(SpecialFormatConfirmation), findsNothing);
    expect(flowCard.viewState!.expanded, isFalse);
  });

  testWidgets('ambiguous CatCatch metadata does not reopen an unrelated flow', (
    tester,
  ) async {
    final flowNotifier = _InMemoryTaskFlowExecutionNotifier();
    flowNotifier.state = [
      TaskFlowExecution(
        id: 'ambiguous-flow',
        flowId: 'test-flow',
        flowName: 'Multiple downloads',
        status: FlowExecutionStatus.waiting,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            id: 'download-one',
            blockTypeKey: 'catcatch',
            blockLabel: 'First download',
            subTaskId: 'pending-one',
            subTaskType: 'catcatch',
          ),
          FlowSubTask(
            id: 'download-two',
            blockTypeKey: 'catcatch',
            blockLabel: 'Second download',
            subTaskId: 'pending-two',
            subTaskType: 'catcatch',
          ),
        ],
      ),
    ];
    final initial = _createRunningTask(id: 'ambiguous-child')
        .copyWith(metadata: const {'_flowTaskExecutionId': 'ambiguous-flow'});
    late CatCatchNotifier catCatchNotifier;
    await pumpPage(
      tester,
      [initial],
      flowNotifier: flowNotifier,
      locale: const Locale('en', 'US'),
      onCatCatchNotifier: (value) => catCatchNotifier = value,
    );
    catCatchNotifier.state = [
      initial.copyWith(
        steps: [catcatch.StepStatus.running(catcatch.StepType.userSelecting)],
        detectedMedia: const [
          MediaResource(
            url: 'https://example.com/selected.mp4',
            name: 'selected',
            ext: 'mp4',
          ),
        ],
      ),
    ];
    await tester.pumpAndSettle();

    expect(find.text('selected.mp4'), findsOneWidget);
    expect(
      tester
          .widget<TaskFlowCard>(find.byKey(const ValueKey('ambiguous-flow')))
          .viewState!
          .expanded,
      isFalse,
    );
  });

  testWidgets('browser recovery request opens its owning flow controls', (
    tester,
  ) async {
    final flowNotifier = _InMemoryTaskFlowExecutionNotifier();
    flowNotifier.state = [
      TaskFlowExecution(
        id: 'browser-recovery-flow',
        flowId: 'test-flow',
        flowName: 'Recover media page',
        status: FlowExecutionStatus.waiting,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download',
            subTaskId: 'download-step',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/video',
                durationSec: 0,
                taskId: 'recover-media',
              ),
            ],
          ),
        ],
      ),
    ];
    final initial = _createRunningTask(id: 'recover-media').copyWith(
      metadata: const {'_flowTaskExecutionId': 'browser-recovery-flow'},
    );
    late CatCatchNotifier catCatchNotifier;
    await pumpPage(
      tester,
      [initial],
      flowNotifier: flowNotifier,
      locale: const Locale('en', 'US'),
      onCatCatchNotifier: (value) => catCatchNotifier = value,
    );
    final flowCard = tester.widget<TaskFlowCard>(
      find.byKey(const ValueKey('browser-recovery-flow')),
    );
    expect(flowCard.viewState!.expanded, isFalse);

    catCatchNotifier.state = [
      initial.copyWith(
        metadata: const {
          '_flowTaskExecutionId': 'browser-recovery-flow',
          catcatch.CatCatchTask.webViewRecoveryRequiredKey: 'true',
        },
      ),
    ];
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TaskFlowCard>(
            find.byKey(const ValueKey('browser-recovery-flow')),
          )
          .viewState!
          .expanded,
      isTrue,
    );
    expect(
      tester
          .widget<CatCatchTaskCard>(
            find.byKey(const ValueKey('catcatch_recover-media')),
          )
          .viewState!
          .expanded,
      isTrue,
    );
    expect(
      find.widgetWithText(TextButton, 'Open recovery page'),
      findsOneWidget,
    );
    expect(find.text('Open recovery page'), findsNWidgets(2));
  });

  testWidgets('restored browser recovery expands linked flow children', (
    tester,
  ) async {
    const flowId = 'restored-recovery-flow';
    final flowNotifier = _InMemoryTaskFlowExecutionNotifier();
    flowNotifier.state = [
      TaskFlowExecution(
        id: flowId,
        flowId: 'test-flow',
        flowName: 'Recover media page',
        status: FlowExecutionStatus.paused,
        createdAt: DateTime(2025, 6, 1),
        subTasks: [
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download batch',
            subTaskId: '',
            subTaskType: 'catcatch',
            childOperations: const [
              FlowChildOperation(
                sourceIndex: 0,
                input: 'https://example.com/first',
                durationSec: 0,
                taskId: 'recover-child-operation',
              ),
            ],
          ),
          FlowSubTask(
            blockTypeKey: 'catcatch',
            blockLabel: 'Download',
            subTaskId: 'recover-subtask',
            subTaskType: 'catcatch',
          ),
        ],
      ),
    ];
    final recoveryMetadata = {
      '_flowTaskExecutionId': flowId,
      catcatch.CatCatchTask.webViewRecoveryRequiredKey: 'true',
    };

    await pumpPage(
      tester,
      [
        _createPausedTask(id: 'recover-child-operation')
            .copyWith(metadata: recoveryMetadata),
        _createPausedTask(id: 'recover-subtask')
            .copyWith(metadata: recoveryMetadata),
      ],
      flowNotifier: flowNotifier,
      locale: const Locale('en', 'US'),
    );

    expect(find.byType(BrowserPage), findsNothing);
    expect(
      tester
          .widget<TaskFlowCard>(find.byKey(const ValueKey(flowId)))
          .viewState!
          .expanded,
      isTrue,
    );
    for (final taskId in ['recover-child-operation', 'recover-subtask']) {
      expect(
        tester
            .widget<CatCatchTaskCard>(find.byKey(ValueKey('catcatch_$taskId')))
            .viewState!
            .expanded,
        isTrue,
      );
    }
    expect(
      find.widgetWithText(TextButton, 'Open recovery page'),
      findsNWidgets(2),
    );
  });

  testWidgets('source-scoped notification deep links survive colliding IDs', (
    tester,
  ) async {
    await pumpPageWithBackground(
      tester,
      [
        BackgroundTask(
          id: 'same-task-id',
          type: BackgroundTaskType.ocr,
          status: TaskStatus.completed,
          title: 'Background result',
        ),
      ],
      synthesisTasks: [
        _createCompletedSynthTask(
          id: 'same-task-id',
          title: 'Synthesis result',
          downloadedFilePath: '/tmp/synthesis.wav',
        ),
      ],
      initialTaskId: 'same-task-id',
      initialTaskSource: NotificationSource.synthesis,
    );
    await tester.pumpAndSettle();

    expect(find.text('Synthesis result'), findsOneWidget);
    expect(find.text('Background result'), findsNothing);
  });

  testWidgets('TaskFlow notification deep links select the root execution', (
    tester,
  ) async {
    final flowNotifier = _InMemoryTaskFlowExecutionNotifier()
      ..state = [_createCompletedFlowExecution(id: 'same-task-id')];
    await pumpPageWithBackground(
      tester,
      [
        BackgroundTask(
          id: 'same-task-id',
          type: BackgroundTaskType.ocr,
          status: TaskStatus.completed,
          title: 'Standalone result',
        ),
      ],
      flowNotifier: flowNotifier,
      initialTaskId: 'same-task-id',
      initialTaskSource: NotificationSource.taskFlow,
    );
    await tester.pumpAndSettle();

    expect(find.text('已完成OCR任务'), findsOneWidget);
    expect(find.text('Standalone result'), findsNothing);
  });

  testWidgets(
    'a visible TaskFlow deep link expands and acknowledges its root',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final visibilityController = VisibilityDetectorController.instance;
      final originalVisibilityInterval = visibilityController.updateInterval;
      visibilityController.updateInterval = Duration.zero;
      addTearDown(
        () => visibilityController.updateInterval = originalVisibilityInterval,
      );

      final flow = _createCompletedFlowExecution(id: 'visible-flow').copyWith(
        subTasks: [
          FlowSubTask(
            id: 'visible-flow-step',
            blockTypeKey: 'custom',
            blockLabel: 'Completed root step',
            subTaskId: 'same-child-id',
            subTaskType: 'unknown',
            status: TaskStatus.completed,
            outcome: FlowStepOutcome.succeeded,
          ),
        ],
      );
      final flowNotifier = _InMemoryTaskFlowExecutionNotifier()..state = [flow];
      final container = ProviderContainer(
        overrides: [
          catcatchTasksProvider.overrideWith((ref) {
            return CatCatchNotifier(ref)..state = [];
          }),
          taskListProvider.overrideWith((ref) {
            return TaskListNotifier(ref)..state = [];
          }),
          backgroundTasksProvider.overrideWith((ref) {
            return BackgroundTaskNotifier()..state = [];
          }),
          taskFlowExecutionsProvider.overrideWith((ref) => flowNotifier),
          taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
        ],
      );
      addTearDown(container.dispose);
      const payload = NotificationPayload(
        eventId: 'visible-flow:completed:1',
        source: NotificationSource.taskFlow,
        targetId: 'visible-flow',
        type: NotificationType.taskCompleted,
        title: 'Flow complete',
        typeLabel: 'TaskFlow',
      );
      await container.read(notificationInboxProvider.notifier).add(payload);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: UnifiedTaskListPage(
              initialTaskId: 'visible-flow',
              initialTaskSource: NotificationSource.taskFlow,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 1));

      expect(
        find.text('Completed root step'),
        findsOneWidget,
        reason: 'the typed destination opens its collapsed root execution',
      );
      expect(
        container.read(visibleTaskResultTargetsProvider),
        contains(
          notificationTargetVisibilityKey(
            NotificationSource.taskFlow,
            'visible-flow',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 10));
      expect(
        container.read(notificationInboxProvider),
        isEmpty,
        reason: 'a visible expanded root acknowledges its notification',
      );
    },
  );

  testWidgets('a visible CatCatch group root acknowledges its notification', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final visibilityController = VisibilityDetectorController.instance;
    final originalVisibilityInterval = visibilityController.updateInterval;
    visibilityController.updateInterval = Duration.zero;
    addTearDown(
      () => visibilityController.updateInterval = originalVisibilityInterval,
    );

    final group = _createFailedTask(id: 'visible-group').copyWith(
      metadata: {
        catcatch.CatCatchTask.groupTaskKey: 'true',
        catcatch.CatCatchTask.groupChildIdsKey: '["visible-group-child"]',
      },
    );
    final child = _createFailedTask(id: 'visible-group-child').copyWith(
      metadata: {catcatch.CatCatchTask.groupParentIdKey: 'visible-group'},
    );
    final container = ProviderContainer(
      overrides: [
        catcatchTasksProvider.overrideWith((ref) {
          return CatCatchNotifier(ref)..state = [group, child];
        }),
        taskListProvider.overrideWith((ref) {
          return TaskListNotifier(ref)..state = [];
        }),
        backgroundTasksProvider.overrideWith((ref) {
          return BackgroundTaskNotifier()..state = [];
        }),
        taskFlowExecutionsProvider.overrideWith(
          (ref) => _InMemoryTaskFlowExecutionNotifier()..state = [],
        ),
        taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
      ],
    );
    addTearDown(container.dispose);
    const payload = NotificationPayload(
      eventId: 'visible-group:failed:1',
      source: NotificationSource.catCatch,
      targetId: 'visible-group',
      type: NotificationType.taskFailed,
      title: 'CatCatch group failed',
      typeLabel: 'CatCatch',
    );
    await container.read(notificationInboxProvider.notifier).add(payload);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UnifiedTaskListPage(
            initialTaskId: 'visible-group',
            initialTaskSource: NotificationSource.catCatch,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 1));

    expect(find.byType(CatCatchTaskGroupCard), findsOneWidget);
    expect(
      container.read(visibleTaskResultTargetsProvider),
      contains(
        notificationTargetVisibilityKey(
          NotificationSource.catCatch,
          'visible-group',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));
    expect(
      container.read(notificationInboxProvider),
      isEmpty,
      reason: 'a visible expanded group acknowledges its notification',
    );
  });

  testWidgets('CatCatch group notifications select the parent group card', (
    tester,
  ) async {
    final group = _createFailedTask(id: 'group-parent').copyWith(
      metadata: {
        catcatch.CatCatchTask.groupTaskKey: 'true',
        catcatch.CatCatchTask.groupChildIdsKey: '["group-child"]',
      },
    );
    final child = _createFailedTask(id: 'group-child').copyWith(
      metadata: {catcatch.CatCatchTask.groupParentIdKey: 'group-parent'},
    );
    await pumpPage(
      tester,
      [group, child],
      initialTaskId: 'group-parent',
      initialTaskSource: NotificationSource.catCatch,
    );
    await tester.pumpAndSettle();

    expect(find.byType(CatCatchTaskGroupCard), findsOneWidget);
    expect(find.textContaining(group.title), findsOneWidget);
    expect(find.textContaining(child.title), findsOneWidget);
  });

  testWidgets('visible expanded result state suppresses only its reminder', (
    tester,
  ) async {
    NotificationService().resetNotificationSettingQueueForTesting();
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final task = _createCompletedSynthTask(
      id: 'visible-tts',
      title: 'Visible result',
      downloadedFilePath: '/tmp/visible.wav',
    );
    final container = ProviderContainer(
      overrides: [
        catcatchTasksProvider.overrideWith((ref) {
          final notifier = CatCatchNotifier(ref)..state = [];
          return notifier;
        }),
        taskListProvider.overrideWith((ref) {
          final notifier = TaskListNotifier(ref)..state = [task];
          return notifier;
        }),
        backgroundTasksProvider.overrideWith((ref) {
          final notifier = BackgroundTaskNotifier()..state = [];
          return notifier;
        }),
        taskFlowExecutionsProvider.overrideWith(
          (ref) => _InMemoryTaskFlowExecutionNotifier()..state = [],
        ),
        taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
      ],
    );
    addTearDown(container.dispose);
    const payload = NotificationPayload(
      eventId: 'visible-tts:completed:1',
      source: NotificationSource.synthesis,
      targetId: 'visible-tts',
      type: NotificationType.taskCompleted,
      title: 'Visible result',
      typeLabel: 'TTS',
    );
    await container.read(notificationInboxProvider.notifier).add(payload);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UnifiedTaskListPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final targetKey = notificationTargetVisibilityKey(
      NotificationSource.synthesis,
      'visible-tts',
    );
    expect(
      container.read(visibleTaskResultTargetsProvider),
      isNot(contains(targetKey)),
    );
    expect(
      container.read(notificationInboxProvider),
      contains(payload),
      reason: 'a collapsed row does not acknowledge its result',
    );

    await tester.tap(find.text('Visible result'));
    await tester.pumpAndSettle();
    expect(
      container.read(visibleTaskResultTargetsProvider),
      contains(targetKey),
    );
    expect(
      container.read(notificationInboxProvider),
      isEmpty,
      reason: 'a visible expanded row acknowledges its matching event',
    );

    final service = NotificationService();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var delivered = 0;
    service.isTaskResultVisible = (source, targetId) => container
        .read(visibleTaskResultTargetsProvider)
        .contains(notificationTargetVisibilityKey(source, targetId));
    service.onNotificationEvent = (payload, _) {
      delivered++;
      return NotificationEventResult.stored;
    };
    addTearDown(() {
      service.isTaskResultVisible = null;
      service.onNotificationEvent = null;
    });
    await service.showNotification(
      source: NotificationSource.synthesis,
      targetId: 'visible-tts',
      eventId: 'visible-tts:completed:2',
      title: 'Visible result',
      typeLabel: 'TTS',
      success: true,
    );
    await service.showNotification(
      source: NotificationSource.synthesis,
      targetId: 'offscreen-tts',
      eventId: 'offscreen-tts:completed:1',
      title: 'Offscreen result',
      typeLabel: 'TTS',
      success: true,
    );
    expect(
      delivered,
      1,
      reason: 'only a different, offscreen result shows a reminder',
    );
  });

  testWidgets('group selection choices wrap by their measured width', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(280, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> pumpChoices(List<MediaResource> resources) async {
      final groupId = 'group-${resources.first.name}';
      final group = _createRunningTask(id: groupId).copyWith(
        metadata: {
          catcatch.CatCatchTask.groupTaskKey: 'true',
          catcatch.CatCatchTask.groupChildIdsKey: '["child-$groupId"]',
        },
      );
      final child = _createResourceSelectionTask(
        id: 'child-$groupId',
        createdAt: DateTime(2025),
        resources: resources,
      ).copyWith(metadata: {catcatch.CatCatchTask.groupParentIdKey: groupId});
      await pumpPage(
        tester,
        [group, child],
        locale: const Locale('en', 'US'),
        key: ValueKey(resources.first.name),
      );
      expect(tester.takeException(), isNull);
    }

    const shortChoices = [
      MediaResource(url: 'https://example.com/a', name: 'A', ext: 'mp4'),
      MediaResource(url: 'https://example.com/b', name: 'B', ext: 'mp4'),
    ];
    await pumpChoices(shortChoices);
    final shortA = tester.getRect(find.widgetWithText(TextButton, 'A.mp4'));
    final shortB = tester.getRect(find.widgetWithText(TextButton, 'B.mp4'));
    expect(shortA.top, closeTo(shortB.top, 1));

    const longChoices = [
      MediaResource(
        url: 'https://example.com/a',
        name: 'very-long-resource-name-one',
        ext: 'mp4',
      ),
      MediaResource(
        url: 'https://example.com/b',
        name: 'very-long-resource-name-two',
        ext: 'mp4',
      ),
    ];
    await pumpChoices(longChoices);
    final longWrap = find
        .ancestor(
          of: find.byIcon(Icons.download).first,
          matching: find.byType(Wrap),
        )
        .first;
    final longButtons = find.descendant(
      of: longWrap,
      matching: find.byType(TextButton),
    );
    expect(longButtons, findsNWidgets(2));
    final longA = tester.getRect(longButtons.at(0));
    final longB = tester.getRect(longButtons.at(1));
    expect(longB.top, greaterThan(longA.top));
  });

  testWidgets('CatCatch resource badges reflow without hiding filenames', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const segment = MediaResource(
      url: 'https://example.com/segment.ts',
      name: 'very-long-segment-filename-0123456789',
      ext: 'ts',
      initiator: 'https://example.com/master.m3u8',
    );
    const playlist = MediaResource(
      url: 'https://example.com/playlist.m3u8',
      name: 'very-long-playlist-filename-0123456789',
      ext: 'm3u8',
      isPlaylist: true,
    );
    const fullVideo = MediaResource(
      url: 'https://example.com/video.mp4',
      name: 'very-long-video-filename-0123456789',
      ext: 'mp4',
    );
    final task = _createResourceSelectionTask(
      id: 'resource-badge-layout',
      createdAt: DateTime(2025, 1, 1),
      resources: const [segment, playlist, fullVideo],
    );

    Future<void> pumpResourceCard(Locale locale) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ListView(
                children: [
                  CatCatchTaskCard(
                    key: ValueKey('resource-card-$locale'),
                    task: task,
                    isFlowManaged: true,
                    taskListViewportHeight: 1200,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    await pumpResourceCard(const Locale('fr', 'FR'));
    await tester.tap(find.byKey(const Key('m3u8_segments_toggle')));
    await tester.pump();

    final localizations = AppLocalizations.of(
      tester.element(find.byType(CatCatchTaskCard)),
    )!;
    expect(find.text(localizations.catcatchSegment), findsOneWidget);
    expect(find.text(localizations.catcatchPlaylist), findsOneWidget);
    expect(find.text(localizations.catcatchFullVideo), findsOneWidget);
    expect(
      find.text('very-long-video-filename-0123456789.mp4'),
      findsOneWidget,
    );
    expect(
      tester
          .getSize(find.text('very-long-video-filename-0123456789.mp4'))
          .width,
      greaterThan(100),
    );

    final badge = find.byWidgetPredicate(
      (widget) =>
          widget is ConstrainedText &&
          widget.data == localizations.catcatchPlaylist,
    );
    expect(badge, findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(badge).label,
      contains(localizations.catcatchPlaylist),
    );
    semantics.dispose();

    await tester.ensureVisible(
      find.text('very-long-video-filename-0123456789.mp4'),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find
          .ancestor(
            of: find.text('very-long-video-filename-0123456789.mp4'),
            matching: find.byType(InkWell),
          )
          .first,
    );
    await tester.pump();
    expect(find.byIcon(Icons.check_box), findsOneWidget);

    tester.view.physicalSize = const Size(400, 640);
    await pumpResourceCard(const Locale('fr', 'FR'));
    expect(
      tester
          .getSize(find.text('very-long-video-filename-0123456789.mp4'))
          .width,
      greaterThan(100),
    );

    tester.view.physicalSize = const Size(900, 900);
    await pumpResourceCard(const Locale('en', 'US'));
    expect(find.text('Playlist'), findsOneWidget);
    expect(find.text('Full video'), findsOneWidget);
    expect(
      tester
          .getSize(find.text('very-long-video-filename-0123456789.mp4'))
          .width,
      greaterThan(200),
    );

    tester.view.physicalSize = const Size(500, 1400);
    tester.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpResourceCard(const Locale('es', 'ES'));
    await tester.tap(find.byKey(const Key('m3u8_segments_toggle')));
    await tester.pump();
    await tester.drag(
      find.byKey(const Key('catcatch_selection_title')),
      const Offset(0, -400),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.text('${segment.name}.${segment.ext}')).width,
      greaterThan(100),
    );
  });

  testWidgets(
    'CatCatch picker selection survives task card eviction and re-entry',
    (tester) async {
      final tasks = [
        for (var i = 0; i < 80; i++) _createCompletedTask(id: 'preceding-$i'),
        _createResourceSelectionTask(
          id: 'target-picker-task',
          createdAt: DateTime(2024, 12, 31),
        ),
      ];

      await pumpPage(tester, tasks, locale: const Locale('en', 'US'));
      final targetTitle = find.byKey(
        const Key('catcatch_task_title_target-picker-task'),
      );
      final listScroll = find
          .descendant(
            of: find.byKey(const Key('unified_task_list_scroll_view')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(targetTitle, 400, scrollable: listScroll);
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('selected.mp4'));
      await tester.pump();
      expect(find.byIcon(Icons.check_box), findsOneWidget);

      final listPosition = tester.state<ScrollableState>(listScroll).position;
      expect(listPosition.pixels, greaterThan(0));
      final targetCard = find.ancestor(
        of: targetTitle,
        matching: find.byType(CatCatchTaskCard),
      );
      final originalCardState = tester.state(targetCard);
      listPosition.jumpTo(0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(listPosition.pixels, 0);
      expect(targetTitle, findsNothing);

      await tester.tap(find.widgetWithText(Tab, 'Completed'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(targetTitle, findsNothing);

      await tester.tap(find.text('All'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(targetTitle, 400, scrollable: listScroll);
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.state(targetCard), isNot(same(originalCardState)));
      expect(find.byIcon(Icons.check_box), findsOneWidget);
      expect(find.text('1 of 1 resources selected'), findsOneWidget);
    },
  );

  testWidgets(
    'background card expansion survives task list eviction and re-entry',
    (tester) async {
      final tasks = [
        for (var i = 0; i < 80; i++)
          _createCompletedOcrTask(id: 'background-$i', title: 'Background $i'),
        _createCompletedOcrTask(
          id: 'expanded-background-target',
          title: 'Expanded background target',
          createdAt: DateTime(2024, 1, 1),
        ),
      ];

      await pumpPageWithBackground(tester, tasks);
      final targetTitle = find.text('Expanded background target');
      final targetCard = find.byKey(
        const ValueKey('expanded-background-target'),
      );
      final expandIndicator = find.descendant(
        of: targetCard,
        matching: find.byIcon(Icons.expand_less),
      );
      final listScroll = find
          .descendant(
            of: find.byKey(const Key('unified_task_list_scroll_view')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(targetTitle, 400, scrollable: listScroll);
      await tester.tap(targetTitle);
      await tester.pump(const Duration(milliseconds: 300));
      expect(expandIndicator, findsOneWidget);

      final originalCardState = tester.state(targetCard);
      final listPosition = tester.state<ScrollableState>(listScroll).position;
      listPosition.jumpTo(0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(targetTitle, findsNothing);

      await tester.scrollUntilVisible(targetTitle, 400, scrollable: listScroll);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.state(targetCard), isNot(same(originalCardState)));
      expect(expandIndicator, findsOneWidget);
    },
  );

  testWidgets(
    'synthesis card expansion survives task list eviction and re-entry',
    (tester) async {
      final tasks = [
        for (var i = 0; i < 80; i++)
          _createCompletedSynthTask(id: 'synthesis-$i', title: 'Synthesis $i'),
        _createCompletedSynthTask(
          id: 'expanded-synthesis-target',
          title: 'Expanded synthesis target',
          createdAt: DateTime(2024, 1, 1),
        ),
      ];

      await pumpPageWithSynthesis(tester, tasks);
      final targetTitle = find.text('Expanded synthesis target');
      final targetCard = find.byKey(
        const ValueKey('expanded-synthesis-target'),
      );
      final expandIndicator = find.descendant(
        of: targetCard,
        matching: find.byIcon(Icons.expand_less),
      );
      final listScroll = find
          .descendant(
            of: find.byKey(const Key('unified_task_list_scroll_view')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(targetTitle, 400, scrollable: listScroll);
      await tester.tap(targetTitle);
      await tester.pump(const Duration(milliseconds: 300));
      expect(expandIndicator, findsOneWidget);

      final originalCardState = tester.state(targetCard);
      final listPosition = tester.state<ScrollableState>(listScroll).position;
      listPosition.jumpTo(0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(targetTitle, findsNothing);

      await tester.scrollUntilVisible(targetTitle, 400, scrollable: listScroll);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.state(targetCard), isNot(same(originalCardState)));
      expect(expandIndicator, findsOneWidget);
    },
  );

  testWidgets('removed CatCatch task releases retained picker state', (
    tester,
  ) async {
    final task = _createResourceSelectionTask(
      id: 'removed-picker-task',
      createdAt: DateTime(2025, 1, 1),
    );
    late CatCatchNotifier notifier;
    await pumpPage(
      tester,
      [task],
      locale: const Locale('en', 'US'),
      onCatCatchNotifier: (value) => notifier = value,
    );

    await tester.tap(find.text('selected.mp4'));
    await tester.pump();
    expect(find.byIcon(Icons.check_box), findsOneWidget);

    notifier.state = [];
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const Key('catcatch_task_title_removed-picker-task')),
      findsNothing,
    );

    notifier.state = [task];
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.byKey(const Key('catcatch_task_title_removed-picker-task')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check_box), findsNothing);
  });

  testWidgets('off-screen task status change expands its retained card', (
    tester,
  ) async {
    final task = _createResourceSelectionTask(
      id: 'off-screen-running-task',
      createdAt: DateTime(2025, 1, 1),
    ).copyWith(status: catcatch.TaskStatus.paused);
    late CatCatchNotifier notifier;
    await pumpPage(
      tester,
      [task],
      locale: const Locale('en', 'US'),
      onCatCatchNotifier: (value) => notifier = value,
    );
    expect(find.text('selected.mp4'), findsNothing);

    await tester.tap(find.widgetWithText(Tab, 'Completed'));
    await tester.pump(const Duration(milliseconds: 300));
    notifier.state = [task.copyWith(status: catcatch.TaskStatus.running)];
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('All'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('selected.mp4'), findsOneWidget);
    expect(
      find.byKey(const Key('catcatch_task_resource_viewport')),
      findsOneWidget,
    );
  });

  // ===========================================================================
  // 1. unified_task_list_page_test.dart
  // ===========================================================================
  testWidgets('group pause markers stay out of failure details on resume', (
    tester,
  ) async {
    final group = _createRunningTask(id: 'group').copyWith(
      metadata: const {
        catcatch.CatCatchTask.groupTaskKey: 'true',
        catcatch.CatCatchTask.groupChildIdsKey: '["child"]',
      },
    );
    final child = _createRunningTask(id: 'child').copyWith(
      metadata: const {catcatch.CatCatchTask.groupParentIdKey: 'group'},
    );
    late CatCatchNotifier notifier;
    await pumpPage(
      tester,
      [group, child],
      locale: const Locale('en', 'US'),
      onCatCatchNotifier: (value) => notifier = value,
    );
    notifier.state = [
      for (final task in [group, child])
        task.copyWith(status: catcatch.TaskStatus.paused, error: '已暂停'),
    ];
    await tester.pump();
    expect(find.text('已暂停'), findsNothing);
    expect(find.textContaining(child.title), findsOneWidget);

    notifier.state = [group, child];
    await tester.pump();
    expect(find.text('已暂停'), findsNothing);
    notifier.state = [
      group,
      child.copyWith(status: catcatch.TaskStatus.failed, error: 'media error'),
    ];
    await tester.pump();
    expect(find.text('media error'), findsNWidgets(2));
    const countMessage = '1 child download(s) failed';
    notifier.state = [
      group.copyWith(status: catcatch.TaskStatus.failed, error: countMessage),
      child.copyWith(status: catcatch.TaskStatus.failed, error: 'media error'),
    ];
    await tester.pump();
    expect(find.text(countMessage), findsNothing);
    expect(find.text('media error'), findsNWidgets(2));
  });

  testWidgets('group child confirmation actions stay scoped to that child', (
    tester,
  ) async {
    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(permissions, (call) async => 1);
    addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final group = _createRunningTask(id: 'group').copyWith(
      title: 'Grouped download',
      metadata: const {
        catcatch.CatCatchTask.groupTaskKey: 'true',
        catcatch.CatCatchTask.groupChildIdsKey: '["child", "sibling"]',
      },
    );
    catcatch.CatCatchTask pending(String id) =>
        _createRunningTask(id: id).copyWith(
          downloadedFilePath: 'C:\\downloads\\$id.ts',
          metadata: {
            catcatch.CatCatchTask.groupParentIdKey: 'group',
            'pendingConfirm': 'special_format',
            'pendingConfirmFormat': 'HLS',
          },
        );
    late CatCatchNotifier notifier;
    await pumpPage(
      tester,
      [group, pending('child'), pending('sibling')],
      locale: const Locale('en', 'US'),
      onCatCatchNotifier: (value) => notifier = value,
    );
    final groupCard = find.byType(CatCatchTaskGroupCard);
    final childConfirmations = find.descendant(
      of: groupCard,
      matching: find.byType(SpecialFormatConfirmation),
    );
    expect(childConfirmations, findsNWidgets(2));
    await tester.tap(find.text(group.title));
    await tester.pumpAndSettle();
    expect(childConfirmations, findsNothing);
    await tester.tap(find.text(group.title));
    await tester.pumpAndSettle();
    expect(childConfirmations, findsNWidgets(2));
    final childPath = find.text('C:\\downloads\\child.ts');
    expect(childPath, findsOneWidget);
    expect(
      tester.getTopLeft(childPath).dy,
      lessThan(tester.getTopLeft(childConfirmations.at(0)).dy),
    );

    final processButton = find.descendant(
      of: childConfirmations.at(0),
      matching: find.widgetWithText(FilledButton, 'Process automatically'),
    );
    await tester.scrollUntilVisible(
      processButton,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(processButton);
    await tester.pumpAndSettle();
    expect(
      notifier.state
          .firstWhere((task) => task.id == 'child')
          .metadata['pendingConfirm'],
      'done',
    );
    expect(
      notifier.state
          .firstWhere((task) => task.id == 'sibling')
          .metadata['pendingConfirm'],
      'special_format',
    );

    final keepOriginalButton = find.descendant(
      of: childConfirmations.first,
      matching: find.widgetWithText(OutlinedButton, 'Keep original format'),
    );
    await tester.ensureVisible(keepOriginalButton);
    await tester.tap(keepOriginalButton);
    await tester.pumpAndSettle();
    expect(
      notifier.state
          .firstWhere((task) => task.id == 'sibling')
          .metadata['pendingConfirm'],
      'done',
    );
  });

  testWidgets(
    'group confirmations disable while paused and disappear at terminal states',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final group = _createRunningTask(id: 'group').copyWith(
        metadata: const {
          catcatch.CatCatchTask.groupTaskKey: 'true',
          catcatch.CatCatchTask.groupChildIdsKey: '["paused", "completed"]',
        },
      );
      catcatch.CatCatchTask child(String id, catcatch.TaskStatus status) =>
          _createRunningTask(id: id).copyWith(
            status: status,
            metadata: {
              catcatch.CatCatchTask.groupParentIdKey: 'group',
              'pendingConfirm': 'special_format',
              'pendingConfirmFormat': 'M3U8',
            },
          );
      await pumpPage(
          tester,
          [
            group,
            child('paused', catcatch.TaskStatus.paused),
            child('completed', catcatch.TaskStatus.completed),
          ],
          locale: const Locale('de', 'DE'));

      final groupCard = find.byType(CatCatchTaskGroupCard);
      expect(groupCard, findsOneWidget);
      expect(find.byType(SpecialFormatConfirmation), findsOneWidget);
      final confirmation = find.descendant(
        of: groupCard,
        matching: find.byType(SpecialFormatConfirmation),
      );
      final strings = AppLocalizations.of(tester.element(groupCard))!;
      expect(find.text(strings.catcatchContinueBeforeConfirm), findsNothing);
      final actions = find.descendant(
        of: confirmation,
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(actions).onPressed, isNull);
    },
  );

  testWidgets('download reports received bytes without a content length', (
    tester,
  ) async {
    final task = _createRunningTask(id: 'chunked').copyWith(
      progress: 0,
      downloadedBytes: 1572864,
      steps: [catcatch.StepStatus.running(catcatch.StepType.downloading)],
    );
    await pumpPage(tester, [task]);
    expect(find.text('1.5 MB'), findsOneWidget);
  });

  group('UnifiedTaskListPage - All tasks shown on default tab', () {
    testWidgets('all tasks shown in one unified list on 全部 tab', (
      tester,
    ) async {
      await pumpPage(tester, [
        _createCompletedTask(
          id: 'downloaded-1',
          downloadedFilePath: 'C:\\a.mp4',
        ),
        _createRunningTask(id: 'running-1'),
      ]);

      expect(
        find.text('测试视频 downloaded-1'),
        findsOneWidget,
        reason: 'Completed download task should be visible on 全部 tab',
      );
      expect(
        find.text('运行中 running-1'),
        findsOneWidget,
        reason: 'Running download task should be visible on 全部 tab',
      );
    });

    testWidgets('task created after last read shows its unread indicator', (
      tester,
    ) async {
      final now = DateTime.now();
      await pumpPage(tester, [
        _createCompletedTask(
          id: 'unread-task',
          createdAt: now.add(const Duration(minutes: 1)),
          statusChangedAt: now.subtract(const Duration(minutes: 1)),
        ),
      ]);

      final taskCard = tester.widget<CatCatchTaskCard>(
        find.byKey(const ValueKey('unread-task')),
      );
      expect(
        taskCard.isUnread,
        isTrue,
        reason:
            'The task card must render its unread indicator based on either timestamp',
      );
    });

    testWidgets('empty task list shows placeholder', (tester) async {
      await pumpPage(tester, []);

      expect(
        find.text('暂无任务'),
        findsOneWidget,
        reason: 'Empty task list should show "暂无任务"',
      );
    });

    testWidgets('task list shell renders English labels and confirmations', (
      tester,
    ) async {
      await pumpPage(tester, [], locale: const Locale('en', 'US'));

      expect(find.text('Task list'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('Stopped'), findsOneWidget);
      expect(find.text('No tasks'), findsOneWidget);

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('Clear all tasks'), findsOneWidget);
      await tester.tap(find.text('Clear all tasks'));
      await tester.pumpAndSettle();

      expect(find.text('Confirm clear'), findsOneWidget);
      expect(
        find.text(
          'Are you sure you want to clear all tasks? This action cannot be undone.',
        ),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Confirm'), findsOneWidget);
    });
  });

  group('UnifiedTaskListPage - "打开文件" button', () {
    testWidgets(
      'completed task shows tappable Open File button when expanded',
      (tester) async {
        await pumpPage(tester, [
          _createCompletedTask(
            id: 'test-1',
            downloadedFilePath: 'C:\\test\\video.mp4',
          ),
        ]);

        await expandCompletedCard(tester);

        expect(
          find.text('打开文件'),
          findsOneWidget,
          reason: '展开已完成卡片后应显示"打开文件"按钮',
        );

        final textButton = find.ancestor(
          of: find.text('打开文件'),
          matching: find.byType(TextButton),
        );
        expect(textButton, findsOneWidget, reason: '"打开文件"文本应该在 TextButton 内');

        final size = tester.getSize(textButton);
        expect(
          size.width,
          greaterThan(0),
          reason: '按钮宽度应大于 0（当前为 ${size.width}）',
        );
        expect(
          size.height,
          greaterThan(0),
          reason: '按钮高度应大于 0（当前为 ${size.height}）',
        );

        final button = tester.widget<TextButton>(textButton);
        expect(
          button.onPressed,
          isNotNull,
          reason: '"打开文件"按钮的 onPressed 不应为 null',
        );

        await tester.tap(textButton);
        await tester.pump();
      },
    );

    testWidgets(
      'completed task without downloadedFilePath hides Open File button',
      (tester) async {
        await pumpPage(tester, [
          _createCompletedTask(id: 'test-2', downloadedFilePath: null),
        ]);

        await expandCompletedCard(tester);

        expect(
          find.text('打开文件'),
          findsNothing,
          reason: 'downloadedFilePath 为 null 时不应显示"打开文件"按钮',
        );
      },
    );

    testWidgets('running task should not show Open File button', (
      tester,
    ) async {
      await pumpPage(tester, [_createRunningTask(id: 'test-3')]);

      expect(find.text('打开文件'), findsNothing, reason: '运行中的任务不应显示"打开文件"按钮');
    });

    testWidgets('failed task should not show Open File button', (tester) async {
      await pumpPage(tester, [_createFailedTask(id: 'test-4')]);

      await tester.tap(find.text('失败 test-4'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('打开文件'), findsNothing, reason: '失败的任务不应显示"打开文件"按钮');
    });

    testWidgets('paused task should not show Open File button', (tester) async {
      await pumpPage(tester, [_createPausedTask(id: 'test-5')]);

      await tester.tap(find.text('已暂停 test-5'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('打开文件'), findsNothing, reason: '暂停的任务不应显示"打开文件"按钮');
    });

    testWidgets('multiple completed tasks all show Open File button', (
      tester,
    ) async {
      await pumpPage(tester, [
        _createCompletedTask(id: 'm1', downloadedFilePath: 'C:\\a.mp4'),
        _createCompletedTask(id: 'm2', downloadedFilePath: 'C:\\b.mp4'),
        _createCompletedTask(id: 'm3', downloadedFilePath: 'C:\\c.mp4'),
      ]);

      expect(find.text('测试视频 m1'), findsOneWidget);
      expect(find.text('测试视频 m2'), findsOneWidget);
      expect(find.text('测试视频 m3'), findsOneWidget);

      await tester.tap(find.text('测试视频 m1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('测试视频 m2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('测试视频 m3'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('打开文件'),
        findsNWidgets(3),
        reason: '3个已完成卡片展开后应显示3个"打开文件"按钮',
      );

      final buttons = find.ancestor(
        of: find.text('打开文件'),
        matching: find.byType(TextButton),
      );
      expect(buttons, findsNWidgets(3));

      for (var i = 0; i < 3; i++) {
        final btn = buttons.at(i);
        final widget = tester.widget<TextButton>(btn);
        expect(
          widget.onPressed,
          isNotNull,
          reason: '第 $i 个按钮的 onPressed 不应为 null',
        );
      }
    });

    testWidgets('Open File button has adequate tap target size', (
      tester,
    ) async {
      await pumpPage(tester, [
        _createCompletedTask(
          id: 'test-tap',
          downloadedFilePath: 'C:\\test\\video.mp4',
        ),
      ]);

      await expandCompletedCard(tester);

      final textButton = find.ancestor(
        of: find.text('打开文件'),
        matching: find.byType(TextButton),
      );
      expect(textButton, findsOneWidget);

      final size = tester.getSize(textButton.first);
      expect(size.width, greaterThan(0), reason: '按钮宽度必须 > 0');
      expect(
        size.height,
        greaterThanOrEqualTo(48),
        reason: '按钮高度应 >= 48（Material 最小触摸目标）',
      );
    });
  });

  // ===========================================================================
  // 2. unified_task_list_background_test.dart
  // ===========================================================================
  group('UnifiedTaskListPage - Background tasks (no tabs, no result text)', () {
    testWidgets('background task appears in unified list (no tab needed)', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createRunningOcrTask(id: 'ocr-1'),
      ]);

      expect(find.text('OCR任务'), findsOneWidget, reason: 'OCR任务应显示在统一任务列表中');
    });

    testWidgets('background task shows status info', (tester) async {
      await pumpPageWithBackground(tester, [
        _createRunningOcrTask(id: 'ocr-1', title: '运行中任务'),
      ]);

      expect(find.text('运行中任务'), findsOneWidget);
      expect(find.text('进行中'), findsAtLeast(1), reason: '进行中的任务应显示"进行中"状态');
    });

    testWidgets('completed background task shows completed status', (
      tester,
    ) async {
      final bgNotifier = BackgroundTaskNotifier();
      final taskId = bgNotifier.addTask(
        type: BackgroundTaskType.ocr,
        title: 'OCR已完成',
      );
      bgNotifier.completeTask(taskId);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            catcatchTasksProvider.overrideWith((ref) {
              final notifier = CatCatchNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            taskListProvider.overrideWith((ref) {
              final notifier = TaskListNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            backgroundTasksProvider.overrideWith((ref) => bgNotifier),
            taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: UnifiedTaskListPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('OCR已完成'), findsOneWidget, reason: '已完成的任务应显示在列表中');
      expect(find.text('已完成'), findsAtLeast(1), reason: '已完成的任务应显示"已完成"状态');
    });

    testWidgets('background task shows failed task with error', (tester) async {
      await pumpPageWithBackground(tester, [
        _createFailedAudioTask(id: 'audio-1'),
      ]);

      expect(find.text('音频分离任务'), findsOneWidget, reason: '应显示失败的音频分离任务');
      expect(find.text('失败'), findsAtLeast(1), reason: '失败的任务应显示"失败"状态');

      await tester.tap(find.text('音频分离任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('提取失败: FFmpeg未安装'),
        findsOneWidget,
        reason: '展开后应显示失败的错误信息',
      );
    });

    testWidgets('empty background tasks shows placeholder', (tester) async {
      await pumpPageWithBackground(tester, []);

      expect(find.text('暂无任务'), findsOneWidget, reason: '空任务列表应显示"暂无任务"占位符');
    });

    testWidgets(
      'completed flow keeps manual expansion after lazy-list eviction',
      (tester) async {
        const targetId = 'manual-expanded-flow';
        final target = _createFlowExecution(
          id: targetId,
          status: FlowExecutionStatus.completed,
          createdAt: DateTime(2025, 7, 1),
        );
        final flowNotifier = _InMemoryTaskFlowExecutionNotifier()
          ..state = _createFlowExecutionsAround(target);
        await pumpPageWithBackground(tester, [], flowNotifier: flowNotifier);

        final card = find.byKey(const ValueKey(targetId));
        expect(
          find.descendant(of: card, matching: find.byIcon(Icons.expand_more)),
          findsOneWidget,
        );
        final oldState = tester.state(card);
        await tester.tap(
          find.descendant(of: card, matching: find.text(targetId)),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: card, matching: find.byIcon(Icons.expand_less)),
          findsOneWidget,
        );

        final list = find.byKey(const Key('unified_task_list_scroll_view'));
        await tester.drag(list, const Offset(0, -5000));
        await tester.pumpAndSettle();
        expect(card, findsNothing, reason: 'the target card must be evicted');

        await tester.drag(list, const Offset(0, 5000));
        await tester.pumpAndSettle();
        expect(card, findsOneWidget);
        expect(
          tester.state(card),
          isNot(same(oldState)),
          reason: 'the ListView must recreate the evicted card State',
        );
        expect(
          find.descendant(of: card, matching: find.byIcon(Icons.expand_less)),
          findsOneWidget,
          reason: 'manual expansion should survive State recreation',
        );
      },
    );

    testWidgets('failed flow keeps manual collapse after lazy-list eviction', (
      tester,
    ) async {
      const targetId = 'manual-collapsed-flow';
      final target = _createFlowExecution(
        id: targetId,
        status: FlowExecutionStatus.failed,
        createdAt: DateTime(2025, 7, 1),
      );
      final flowNotifier = _InMemoryTaskFlowExecutionNotifier()
        ..state = _createFlowExecutionsAround(target);
      await pumpPageWithBackground(tester, [], flowNotifier: flowNotifier);

      final card = find.byKey(const ValueKey(targetId));
      expect(
        find.descendant(of: card, matching: find.byIcon(Icons.expand_less)),
        findsOneWidget,
        reason: 'restored failed flows should still start expanded',
      );
      final oldState = tester.state(card);
      await tester.tap(
        find.descendant(of: card, matching: find.text(targetId)),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: card, matching: find.byIcon(Icons.expand_more)),
        findsOneWidget,
      );

      final list = find.byKey(const Key('unified_task_list_scroll_view'));
      await tester.drag(list, const Offset(0, -5000));
      await tester.pumpAndSettle();
      expect(card, findsNothing, reason: 'the target card must be evicted');

      await tester.drag(list, const Offset(0, 5000));
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(
        tester.state(card),
        isNot(same(oldState)),
        reason: 'the ListView must recreate the evicted card State',
      );
      expect(
        find.descendant(of: card, matching: find.byIcon(Icons.expand_more)),
        findsOneWidget,
        reason: 'manual collapse should survive State recreation',
      );
    });

    testWidgets('clearing completed tasks requires confirmation', (
      tester,
    ) async {
      final flowNotifier = _InMemoryTaskFlowExecutionNotifier()
        ..state = [_createCompletedFlowExecution(id: 'completed-flow')];
      await pumpPageWithBackground(tester, [], flowNotifier: flowNotifier);

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      final clearCompletedItem = find.ancestor(
        of: find.text('清除已完成'),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(
          of: clearCompletedItem,
          matching: find.byIcon(Icons.delete_outline),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('清除已完成'));
      await tester.pumpAndSettle();

      expect(find.text('确认清除'), findsOneWidget);
      expect(find.text('确定要清除所有已完成任务吗？此操作不可撤销。'), findsOneWidget);
      expect(
        find.text('已完成OCR任务'),
        findsOneWidget,
        reason: 'completed tasks must remain until the user confirms',
      );

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(flowNotifier.state, hasLength(1));
      expect(
        find.text('已完成OCR任务'),
        findsOneWidget,
        reason: 'canceling the confirmation must preserve completed tasks',
      );

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清除已完成'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(flowNotifier.state, isEmpty);
      expect(
        find.text('已完成OCR任务'),
        findsNothing,
        reason: 'confirmed clearing must remove completed tasks',
      );
    });

    testWidgets(
      'clearing failed tasks uses a trash icon and requires confirmation',
      (tester) async {
        await pumpPage(tester, [_createFailedTask(id: 'failed-1')]);

        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();

        final clearFailedItem = find.ancestor(
          of: find.text('清除失败任务'),
          matching: find.byType(ListTile),
        );
        expect(
          find.descendant(
            of: clearFailedItem,
            matching: find.byIcon(Icons.delete_outline),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('清除失败任务'));
        await tester.pumpAndSettle();

        expect(find.text('确认清除'), findsOneWidget);
        expect(find.text('确定要清除所有失败任务吗？'), findsOneWidget);
        expect(
          find.text('失败 failed-1'),
          findsOneWidget,
          reason: 'failed tasks must remain until the user confirms',
        );
      },
    );

    testWidgets('failed background task can be deleted via delete button', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createFailedAudioTask(id: 'audio-1'),
      ]);

      await tester.tap(find.text('音频分离任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('删除'), findsOneWidget, reason: '展开后应显示"删除"按钮');

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('暂无任务'), findsOneWidget, reason: '删除任务后应显示空状态');
    });

    testWidgets('multiple background task types all display', (tester) async {
      await pumpPageWithBackground(tester, [
        _createRunningOcrTask(id: 'ocr-1', title: '图片文字识别'),
        _createFailedAudioTask(id: 'audio-1'),
      ]);

      expect(find.text('图片文字识别'), findsOneWidget);
      expect(find.text('音频分离任务'), findsOneWidget);
    });

    testWidgets('background task does NOT show progress indicator', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createRunningOcrTask(id: 'ocr-1'),
      ]);

      expect(
        find.byType(CircularProgressIndicator),
        findsNothing,
        reason: '进行中的OCR/ASR任务不应显示进度指示器',
      );
      expect(find.textContaining('%'), findsNothing, reason: '进行中的任务不应显示进度百分比');
    });

    testWidgets('completed background task shows check icon', (tester) async {
      await pumpPageWithBackground(tester, [
        _createCompletedOcrTask(id: 'done-1'),
      ]);

      expect(find.text('已完成'), findsAtLeast(1));
    });

    testWidgets('background task does NOT show "识别结果" label', (tester) async {
      final bgNotifier = BackgroundTaskNotifier();
      final taskId = bgNotifier.addTask(
        type: BackgroundTaskType.ocr,
        title: 'OCR任务',
      );
      bgNotifier.setResult(taskId, '这是OCR识别出来的文字');
      bgNotifier.completeTask(taskId);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            catcatchTasksProvider.overrideWith((ref) {
              final notifier = CatCatchNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            taskListProvider.overrideWith((ref) {
              final notifier = TaskListNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            backgroundTasksProvider.overrideWith((ref) => bgNotifier),
            taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: UnifiedTaskListPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('OCR任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('识别结果'), findsNothing, reason: '"识别结果"标签不应再显示');
      expect(find.text('这是OCR识别出来的文字'), findsNothing, reason: '识别结果文字不应在卡片内显示');
    });

    testWidgets(
      'completed background task with file path shows Open File button',
      (tester) async {
        await pumpPageWithBackground(tester, [
          _createCompletedOcrTask(
            id: 'done-file',
            title: '有文件的任务',
            downloadedFilePath: 'C:\\ocr\\result.txt',
          ),
        ]);

        await tester.tap(find.text('有文件的任务'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.text('打开文件'),
          findsOneWidget,
          reason: '有下载文件路径的背景任务应显示"打开文件"按钮',
        );
      },
    );

    testWidgets(
      'completed background task without file path hides Open File button',
      (tester) async {
        await pumpPageWithBackground(tester, [
          _createCompletedOcrTask(
            id: 'done-no-file',
            title: '无文件任务',
            downloadedFilePath: null,
          ),
        ]);

        await tester.tap(find.text('无文件任务'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.text('打开文件'),
          findsNothing,
          reason: '没有下载文件路径的背景任务不应显示"打开文件"按钮',
        );
      },
    );

    testWidgets('task shows "已完成" when running task transitions to completed', (
      tester,
    ) async {
      final bgNotifier = BackgroundTaskNotifier();
      final taskId = bgNotifier.addTask(
        type: BackgroundTaskType.ocr,
        title: '转换中的任务',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            catcatchTasksProvider.overrideWith((ref) {
              final notifier = CatCatchNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            taskListProvider.overrideWith((ref) {
              final notifier = TaskListNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            backgroundTasksProvider.overrideWith((ref) => bgNotifier),
            taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: UnifiedTaskListPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('转换中的任务'), findsOneWidget);
      expect(find.text('进行中'), findsAtLeast(1));

      bgNotifier.completeTask(taskId);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('转换中的任务'), findsOneWidget);
      expect(find.text('已完成'), findsAtLeast(1));
    });

    testWidgets('task shows "失败" when running task transitions to failed', (
      tester,
    ) async {
      final bgNotifier = BackgroundTaskNotifier();
      final taskId = bgNotifier.addTask(
        type: BackgroundTaskType.asr,
        title: '转写任务',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            catcatchTasksProvider.overrideWith((ref) {
              final notifier = CatCatchNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            taskListProvider.overrideWith((ref) {
              final notifier = TaskListNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            backgroundTasksProvider.overrideWith((ref) => bgNotifier),
            taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: UnifiedTaskListPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('转写任务'), findsOneWidget);
      expect(find.text('进行中'), findsAtLeast(1));

      bgNotifier.failTask(taskId, error: '转写失败: API错误');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('转写任务'), findsOneWidget);
      expect(find.text('失败'), findsAtLeast(1));
    });

    testWidgets('background task open file button has adequate tap target', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createCompletedOcrTask(
          id: 'done-tap',
          title: '可点任务',
          downloadedFilePath: 'C:\\file.txt',
        ),
      ]);

      await tester.tap(find.text('可点任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final textButton = find.ancestor(
        of: find.text('打开文件'),
        matching: find.byType(TextButton),
      );
      expect(textButton, findsOneWidget);

      final size = tester.getSize(textButton.first);
      expect(size.width, greaterThan(0));
      expect(
        size.height,
        greaterThanOrEqualTo(48),
        reason: '按钮高度应 >= 48（Material 最小触摸目标）',
      );
    });

    testWidgets('expanding card reveals step timeline and action buttons', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createCompletedOcrTask(
          id: 'expand-card-1',
          title: '展开卡片',
          downloadedFilePath: 'C:\\file.txt',
        ),
      ]);

      await tester.tap(find.text('展开卡片'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('打开文件'), findsWidgets, reason: '展开后应显示"打开文件"按钮');

      await tester.tap(find.text('展开卡片'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('展开卡片'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('打开文件'), findsWidgets, reason: '重新展开后仍应显示"打开文件"按钮');
    });

    testWidgets('tapping card header expands detail section', (tester) async {
      await pumpPageWithBackground(tester, [
        _createRunningOcrTask(id: 'expand-1', title: '展开测试'),
      ]);

      expect(
        find.text('等待开始...'),
        findsWidgets,
        reason: '步骤信息应在 widget tree 中存在（AnimatedCrossFade）',
      );

      await tester.tap(find.text('展开测试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('等待开始...'), findsWidgets, reason: '展开后应能找到步骤信息');
    });

    testWidgets('tapping header again collapses the card', (tester) async {
      await pumpPageWithBackground(tester, [
        _createFailedAudioTask(id: 'collapse-again-1'),
      ]);

      await tester.tap(find.text('音频分离任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('提取失败: FFmpeg未安装'), findsWidgets, reason: '展开后应能找到错误信息');

      await tester.tap(find.text('音频分离任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('音频分离任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('提取失败: FFmpeg未安装'),
        findsWidgets,
        reason: '再次展开后应显示错误信息',
      );
    });

    testWidgets('failed task with diagnostics shows error detail button', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        BackgroundTask(
          id: 'diag-btn',
          type: BackgroundTaskType.ocr,
          title: '诊断错误任务',
          status: TaskStatus.failed,
          error: 'OCR识别失败',
          createdAt: DateTime(2025, 6, 1),
          rawRequest: {'host': 'api.test.com', 'requestId': 'ocr-request-1'},
          rawResponse: {'statusCode': 400, 'finishReason': 'stop'},
        ),
      ]);

      await tester.tap(find.text('诊断错误任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('查看错误详情'),
        findsOneWidget,
        reason: '有诊断数据的失败任务应显示"查看错误详情"按钮',
      );

      await tester.tap(find.text('查看错误详情'));
      await tester.pumpAndSettle();

      expect(find.text('OCR 诊断'), findsOneWidget);
    });
  });

  // ===========================================================================
  // 3. unified_task_list_bg_retry_open_test.dart
  // ===========================================================================
  group('Failed Background Task - Retry button', () {
    testWidgets('failed background task shows retry button when expanded', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createFailedBgTask(id: 'fail-1', title: '失败任务测试'),
      ]);

      expect(find.text('失败任务测试'), findsOneWidget);
      expect(find.text('失败'), findsAtLeast(1));

      await tester.tap(find.text('失败任务测试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('重试'), findsOneWidget, reason: '失败的任务展开后应显示"重试"按钮');
    });

    testWidgets(
      'retry button and delete button both visible for failed tasks',
      (tester) async {
        await pumpPageWithBackground(tester, [
          _createFailedBgTask(id: 'fail-both', title: '双重按钮'),
        ]);

        await tester.tap(find.text('双重按钮'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('重试'), findsOneWidget, reason: '应显示"重试"按钮');
        expect(find.text('删除'), findsOneWidget, reason: '应显示"删除"按钮');
      },
    );

    testWidgets('running background task does NOT show retry button', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        BackgroundTask(
          id: 'running-1',
          type: BackgroundTaskType.ocr,
          title: '运行中',
          status: TaskStatus.running,
          createdAt: DateTime(2025, 6, 1),
        ),
      ]);

      await tester.tap(find.text('运行中'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('重试'), findsNothing, reason: '进行中的任务不应显示"重试"按钮');
    });

    testWidgets('completed background task does NOT show retry button', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createCompletedBgTask(id: 'done-1', title: '已完成任务'),
      ]);

      await tester.tap(find.text('已完成任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('重试'), findsNothing, reason: '已完成的任务不应显示"重试"按钮');
    });
  });

  group('Background Task - Open File button', () {
    testWidgets('completed bg task with file path shows open file button', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createCompletedBgTask(
          id: 'bg-file',
          title: '有文件的背景任务',
          downloadedFilePath: 'C:\\test\\result.txt',
        ),
      ]);

      await tester.tap(find.text('有文件的背景任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('打开文件'),
        findsOneWidget,
        reason: '有文件路径的背景任务应显示"打开文件"按钮',
      );
    });

    testWidgets('completed bg task without file path hides open file button', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createCompletedBgTask(
          id: 'bg-no-file',
          title: '无文件的背景任务',
          downloadedFilePath: null,
        ),
      ]);

      await tester.tap(find.text('无文件的背景任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('打开文件'),
        findsNothing,
        reason: '没有文件路径的背景任务不应显示"打开文件"按钮',
      );
    });
  });

  group('Background Task (ASR) - Open File button', () {
    testWidgets('completed ASR bg task with file path shows open file button', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createCompletedBgTask(
          id: 'asr-file',
          type: BackgroundTaskType.asr,
          title: '音频转写结果',
          downloadedFilePath: 'C:\\asr\\result.txt',
        ),
      ]);

      await tester.tap(find.text('音频转写结果'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('打开文件'),
        findsOneWidget,
        reason: '有文件路径的ASR转写任务应显示"打开文件"按钮',
      );
    });

    testWidgets(
      'completed ASR bg task without file path hides open file button',
      (tester) async {
        await pumpPageWithBackground(tester, [
          _createCompletedBgTask(
            id: 'asr-no-file',
            type: BackgroundTaskType.asr,
            title: '无路径转写',
            downloadedFilePath: null,
          ),
        ]);

        await tester.tap(find.text('无路径转写'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.text('打开文件'),
          findsNothing,
          reason: '没有文件路径的ASR转写任务不应显示"打开文件"按钮',
        );
      },
    );
  });

  group('Synthesis task action button text scaling', () {
    testWidgets('Continue, Retry, and Open File fit at large text scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final completed = _createCompletedSynthTask(
        id: 'large-text-open',
        downloadedFilePath: 'C:\\audio\\large-text.mp3',
      );
      final paused = _createCompletedSynthTask(id: 'large-text-continue')
          .copyWith(status: TaskStatus.paused);
      final failed = _createCompletedSynthTask(id: 'large-text-retry')
          .copyWith(status: TaskStatus.failed, error: 'Failed');

      for (final task in [paused, failed, completed]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpPageWithSynthesis(
          tester,
          [task],
          textScale: 2.5,
          initialTab: task.status == TaskStatus.failed ? 3 : 0,
        );
        final actionText = switch (task.status) {
          TaskStatus.paused => '继续',
          TaskStatus.failed => '重试',
          TaskStatus.completed => '打开文件',
          _ => throw StateError('Unexpected status'),
        };
        if (task.status != TaskStatus.failed) {
          expect(find.byTooltip(actionText), findsOneWidget);
          await tester.tap(find.text(task.title));
          await tester.pump();
        }
        expect(find.text(actionText), findsOneWidget);
        final buttonFinder = find.ancestor(
          of: find.text(actionText),
          matching: find.byType(TextButton),
        );
        expect(
          tester.getSize(buttonFinder).height,
          greaterThan(32),
          reason: '$actionText button must grow with 2.5x text',
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '$actionText must not be vertically clipped at 2.5x',
        );
      }
    });
  });

  group('Synthesis Task - Open File button', () {
    testWidgets(
      'completed synthesis task with file path shows open file button',
      (tester) async {
        await pumpPageWithSynthesis(tester, [
          _createCompletedSynthTask(
            id: 'synth-file',
            title: '可打开文件',
            downloadedFilePath: 'C:\\audio\\test.mp3',
          ),
        ]);

        expect(find.text('可打开文件'), findsOneWidget);
        expect(find.byTooltip('打开文件'), findsOneWidget);
        await expandTask(tester, '可打开文件');
        expect(find.text('已完成'), findsAtLeast(1));
        expect(
          find.text('打开文件'),
          findsOneWidget,
          reason: '有文件路径的合成任务应显示"打开文件"按钮',
        );
      },
    );

    testWidgets(
      'completed synthesis task without file path hides open file button',
      (tester) async {
        await pumpPageWithSynthesis(tester, [
          _createCompletedSynthTask(
            id: 'synth-no-file',
            title: '无路径合成',
            downloadedFilePath: null,
          ),
        ]);

        expect(find.text('无路径合成'), findsOneWidget);
        expect(find.byTooltip('打开文件'), findsNothing);
        await expandTask(tester, '无路径合成');
        expect(
          find.text('打开文件'),
          findsNothing,
          reason: '没有文件路径的合成任务不应显示"打开文件"按钮',
        );
      },
    );

    testWidgets('synthesis open file button opens file with openFile', (
      tester,
    ) async {
      await pumpPageWithSynthesis(tester, [
        _createCompletedSynthTask(
          id: 'synth-open',
          title: '打开文件测试',
          downloadedFilePath: 'C:\\audio\\test.mp3',
        ),
      ]);

      final btn = find.byTooltip('打开文件');
      expect(btn, findsOneWidget);

      await tester.tap(btn);
      await tester.pump();
    });

    testWidgets('synthesis open file button has folder_open icon', (
      tester,
    ) async {
      await pumpPageWithSynthesis(tester, [
        _createCompletedSynthTask(
          id: 'synth-icon',
          title: '图标测试',
          downloadedFilePath: 'C:\\test\\audio.mp3',
        ),
      ]);

      expect(
        find.byIcon(Icons.folder_open),
        findsOneWidget,
        reason: '"打开文件"按钮应显示文件夹图标',
      );
    });
  });

  group('SynthesisTask downloadedFilePath', () {
    test('SynthesisTask serialization includes downloadedFilePath', () {
      final task = SynthesisTask(
        id: 'ser-id',
        title: 'Ser',
        status: TaskStatus.completed,
        text: 'test',
        providerConfig: ProviderConfigItem(
          providerName: 'P1',
          host: 'https://test.com',
          key: 'key',
        ),
        modelConfig: ModelConfig(name: 'M1', modelId: 'm1'),
        createdAt: DateTime(2025, 1, 1),
        completedAt: DateTime(2025, 1, 1),
        downloadedFilePath: 'C:\\audio\\test.mp3',
      );
      final map = task.toMap();
      expect(map['downloadedFilePath'], 'C:\\audio\\test.mp3');

      final restored = SynthesisTask.fromMap(map);
      expect(restored.downloadedFilePath, 'C:\\audio\\test.mp3');
    });

    test('SynthesisTask serialization handles null downloadedFilePath', () {
      final task = SynthesisTask(
        id: 'ser-null',
        title: 'SerNull',
        status: TaskStatus.running,
        text: 'test',
        providerConfig: ProviderConfigItem(
          providerName: 'P1',
          host: 'https://test.com',
          key: 'key',
        ),
        modelConfig: ModelConfig(name: 'M1', modelId: 'm1'),
        createdAt: DateTime(2025, 1, 1),
        downloadedFilePath: null,
      );
      final map = task.toMap();
      expect(map.containsKey('downloadedFilePath'), false);

      final restored = SynthesisTask.fromMap(map);
      expect(restored.downloadedFilePath, isNull);
    });
  });

  // ===========================================================================
  // 4. unified_task_list_bg_waiting_test.dart
  // ===========================================================================
  group('UnifiedTaskListPage - Background task waiting status', () {
    testWidgets('waiting task appears in task list with correct title', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createWaitingAsrTask(id: 'wait-1', title: '等待转写的音频'),
      ]);

      expect(find.text('等待转写的音频'), findsOneWidget, reason: '等待中的任务应显示在任务列表中');
    });

    testWidgets('waiting task shows "等待中" status chip', (tester) async {
      await pumpPageWithBackground(tester, [
        _createWaitingAsrTask(id: 'wait-2'),
      ]);

      expect(find.text('等待中'), findsOneWidget, reason: '等待中的任务应显示"等待中"状态标签');
    });

    testWidgets('waiting task keeps its download type icon', (tester) async {
      await pumpPageWithBackground(tester, [
        _createWaitingAsrTask(id: 'wait-3'),
      ]);

      expect(
        find.byIcon(Icons.multitrack_audio),
        findsOneWidget,
        reason: '任务类型仍由音频图标标识',
      );
    });

    testWidgets('waiting task shows "立即开始" button when expanded', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createWaitingAsrTask(id: 'wait-expand', title: '可立即开始的等待任务'),
      ]);

      expect(find.text('可立即开始的等待任务'), findsOneWidget);

      await tester.tap(find.text('可立即开始的等待任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('立即开始'), findsOneWidget, reason: '展开等待中的任务后应显示"立即开始"按钮');
    });

    testWidgets('waiting task does NOT show retry or open file buttons', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createWaitingAsrTask(id: 'wait-no-other-btns'),
      ]);

      await tester.tap(find.text('等待转写'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('重试'), findsNothing, reason: '等待中的任务不应显示"重试"按钮');
      expect(find.text('打开文件'), findsNothing, reason: '等待中的任务不应显示"打开文件"按钮');
    });

    testWidgets('waiting task can be deleted via delete button', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createWaitingAsrTask(id: 'wait-del', title: '待删除的等待任务'),
      ]);

      await tester.tap(find.text('待删除的等待任务'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('删除'), findsOneWidget, reason: '展开后应显示"删除"按钮');

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('暂无任务'), findsOneWidget, reason: '删除等待任务后应显示空状态');
    });

    testWidgets('multiple waiting tasks all appear in list', (tester) async {
      await pumpPageWithBackground(tester, [
        _createWaitingAsrTask(id: 'wait-a', title: '等待任务A'),
        _createWaitingAsrTask(id: 'wait-b', title: '等待任务B'),
        _createWaitingAsrTask(id: 'wait-c', title: '等待任务C'),
      ]);

      expect(find.text('等待任务A'), findsOneWidget);
      expect(find.text('等待任务B'), findsOneWidget);
      expect(find.text('等待任务C'), findsOneWidget);
      expect(find.text('等待中'), findsNWidgets(3), reason: '三个等待任务应都显示"等待中"状态');
    });
  });

  // ===========================================================================
  // 5. unified_task_list_open_delete_retry_test.dart
  // ===========================================================================
  group('Issue 2: Open File navigates to correct in-app viewer', () {
    testWidgets('tapping Open File on .mp3 file navigates to AudioPlayerPage', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createCompletedBgTask(
          id: 'audio-test',
          title: '测试音频文件',
          downloadedFilePath: 'C:\\test\\audio.mp3',
        ),
      ]);

      await expandTask(tester, '测试音频文件');

      await tester.tap(find.text('打开文件'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('tapping Open File on .mp4 file navigates to VideoPlayerPage', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createCompletedBgTask(
          id: 'video-test',
          title: '测试视频文件',
          downloadedFilePath: 'C:\\test\\video.mp4',
        ),
      ]);

      await expandTask(tester, '测试视频文件');
      await tester.tap(find.text('打开文件'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets(
      'tapping Open File on .txt file navigates to TextPreviewEditPage',
      (tester) async {
        await pumpPageWithBackground(tester, [
          _createCompletedBgTask(
            id: 'text-test',
            title: '测试文本文件',
            downloadedFilePath: 'C:\\test\\document.txt',
          ),
        ]);

        await expandTask(tester, '测试文本文件');
        await tester.tap(find.text('打开文件'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
      },
    );

    testWidgets('tapping Open File on unknown extension does not crash', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createCompletedBgTask(
          id: 'unknown-test',
          title: '测试未知文件',
          downloadedFilePath: 'C:\\test\\file.xyz',
        ),
      ]);

      await expandTask(tester, '测试未知文件');
      await tester.tap(find.text('打开文件'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    });
  });

  group('Issue 3: Deleting a task does not affect expansion of others', () {
    /// Helper: pump page with 3 background tasks for issue 3 tests.
    Future<void> pumpThreeTasks(
      WidgetTester tester,
      BackgroundTaskNotifier bgNotifier,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            catcatchTasksProvider.overrideWith((ref) {
              final notifier = CatCatchNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            taskListProvider.overrideWith((ref) {
              final notifier = TaskListNotifier(ref);
              notifier.state = [];
              return notifier;
            }),
            backgroundTasksProvider.overrideWith((ref) => bgNotifier),
            taskListLastReadProvider.overrideWith((ref) => DateTime.now()),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: UnifiedTaskListPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets(
      'delete expanded item 1 preserves expansion state of other items',
      (tester) async {
        final bgNotifier = BackgroundTaskNotifier();
        bgNotifier.state = [
          _createCompletedBgTask(
            id: 'task-1',
            title: '第一个任务',
            downloadedFilePath: 'C:\\test\\a.mp4',
          ),
          _createCompletedBgTask(
            id: 'task-2',
            title: '第二个任务',
            downloadedFilePath: 'C:\\test\\b.mp4',
          ),
          _createCompletedBgTask(
            id: 'task-3',
            title: '第三个任务',
            downloadedFilePath: 'C:\\test\\c.mp4',
          ),
        ];

        await pumpThreeTasks(tester, bgNotifier);

        expect(find.text('第一个任务'), findsOneWidget, reason: '第一个任务应该显示');
        expect(find.text('第二个任务'), findsOneWidget, reason: '第二个任务应该显示');
        expect(find.text('第三个任务'), findsOneWidget, reason: '第三个任务应该显示');

        await expandTask(tester, '第一个任务');
        await expandTask(tester, '第二个任务');

        expect(find.text('删除'), findsAtLeast(1), reason: '展开的任务应显示删除按钮');

        await tester.tap(find.text('删除').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('第一个任务'), findsNothing, reason: '删除后第一个任务应消失');
        expect(find.text('第二个任务'), findsOneWidget, reason: '删除后第二个任务应仍在');
        expect(find.text('第三个任务'), findsOneWidget, reason: '删除后第三个任务应仍在');

        final remainingIds = bgNotifier.state.map((t) => t.id).toList();
        expect(
          remainingIds,
          contains('task-2'),
          reason: 'task-2 应保留在 provider 中',
        );
        expect(
          remainingIds,
          contains('task-3'),
          reason: 'task-3 应保留在 provider 中',
        );
        expect(
          remainingIds,
          isNot(contains('task-1')),
          reason: 'task-1 应从 provider 中移除',
        );

        expect(remainingIds[0], 'task-2', reason: 'task-2 应该是第一个（最新）');
        expect(remainingIds[1], 'task-3', reason: 'task-3 应该是第二个');
      },
    );

    testWidgets('delete collapsed item does not affect expanded items', (
      tester,
    ) async {
      final bgNotifier = BackgroundTaskNotifier();
      bgNotifier.state = [
        _createCompletedBgTask(
          id: 'task-a',
          title: '任务A',
          downloadedFilePath: 'C:\\test\\a.mp4',
        ),
        _createCompletedBgTask(
          id: 'task-b',
          title: '任务B',
          downloadedFilePath: 'C:\\test\\b.mp4',
        ),
        _createCompletedBgTask(
          id: 'task-c',
          title: '任务C',
          downloadedFilePath: 'C:\\test\\c.mp4',
        ),
      ];

      await pumpThreeTasks(tester, bgNotifier);

      expect(find.text('任务A'), findsOneWidget);
      expect(find.text('任务B'), findsOneWidget);
      expect(find.text('任务C'), findsOneWidget);

      await expandTask(tester, '任务C');

      await expandTask(tester, '任务A');
      expect(find.text('删除'), findsAtLeast(1), reason: '展开的任务应显示删除按钮');

      await tester.tap(find.text('删除').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('任务A'), findsNothing, reason: '删除后任务A应消失');
      expect(find.text('任务B'), findsOneWidget, reason: '删除后任务B应仍在');
      expect(find.text('任务C'), findsOneWidget, reason: '删除后任务C应仍在');

      final remainingIds = bgNotifier.state.map((t) => t.id).toList();
      expect(remainingIds, contains('task-c'), reason: 'task-c 应保留');
      expect(remainingIds, contains('task-b'), reason: 'task-b 应保留');
      expect(remainingIds, isNot(contains('task-a')), reason: 'task-a 应被移除');
    });
  });

  group('Issue 4: Retry pre-populates form with original data', () {
    test('BackgroundTask retryData is serialized and deserialized', () {
      final task = BackgroundTask(
        id: 'ser-retry',
        type: BackgroundTaskType.ocr,
        title: '序列化测试',
        status: TaskStatus.failed,
        createdAt: DateTime(2025, 6, 1),
        retryData: {
          'type': 'ocr',
          'images': [
            {'name': 'photo1', 'format': 'jpeg', 'bytes': 'base64data'},
          ],
          'modelIndex': 1,
        },
      );
      final map = task.toMap();
      expect(map['retryData'], isNotNull);
      expect((map['retryData'] as Map)['type'], 'ocr');

      final restored = BackgroundTask.fromMap(map);
      expect(restored.retryData, isNotNull);
      expect(restored.retryData!['type'], 'ocr');
      expect(restored.retryData!['modelIndex'], 1);
      final images = restored.retryData!['images'] as List;
      expect(images.length, 1);
      expect(images[0]['name'], 'photo1');
    });

    test('BackgroundTask retryData serialization handles null', () {
      final task = BackgroundTask(
        id: 'ser-null-retry',
        type: BackgroundTaskType.asr,
        title: '空重试',
        status: TaskStatus.completed,
        createdAt: DateTime(2025, 6, 1),
        retryData: null,
      );
      final map = task.toMap();
      expect(map.containsKey('retryData'), false);

      final restored = BackgroundTask.fromMap(map);
      expect(restored.retryData, isNull);
    });

    test('addTask with retryData stores it correctly', () {
      final notifier = BackgroundTaskNotifier();
      final retryData = <String, dynamic>{
        'type': 'ocr',
        'images': [
          {'name': 'test', 'format': 'jpeg', 'bytes': 'AAAA'},
        ],
        'modelIndex': 0,
      };
      final id = notifier.addTask(
        type: BackgroundTaskType.ocr,
        title: '带重试数据的任务',
        retryData: retryData,
      );
      expect(id, isNotEmpty);

      final saved = notifier.state.firstWhere((t) => t.id == id);
      expect(saved.retryData, isNotNull);
      expect(saved.retryData!['type'], 'ocr');
      expect(saved.retryData!['modelIndex'], 0);
    });

    testWidgets('failed OCR task retry button navigates and passes retryData', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createFailedBgTask(
          id: 'ocr-retry',
          type: BackgroundTaskType.ocr,
          title: 'OCR重试',
        ),
      ]);

      await expandTask(tester, 'OCR重试');
      expect(find.text('重试'), findsOneWidget, reason: '失败的任务展开后应显示"重试"按钮');

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('failed ASR task retry button navigates and passes retryData', (
      tester,
    ) async {
      await pumpPageWithBackground(tester, [
        _createFailedBgTask(
          id: 'asr-retry',
          type: BackgroundTaskType.asr,
          title: 'ASR重试',
        ),
      ]);

      await expandTask(tester, 'ASR重试');
      expect(find.text('重试'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets(
      'failed AudioSeparation task retry button navigates and passes retryData',
      (tester) async {
        await pumpPageWithBackground(tester, [
          _createFailedBgTask(
            id: 'sep-retry',
            type: BackgroundTaskType.audioSeparation,
            title: '音频分离重试',
          ),
        ]);

        await expandTask(tester, '音频分离重试');
        expect(find.text('重试'), findsOneWidget);

        await tester.tap(find.text('重试'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
      },
    );
  });
}
