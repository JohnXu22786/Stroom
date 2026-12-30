import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../l10n/app_localizations.dart';
import '../catcatch/models/catcatch_task.dart' as catcatch;
import '../catcatch/providers/catcatch_provider.dart';
import '../providers/task_provider.dart';
import '../providers/background_task_provider.dart';
import '../providers/notification_provider.dart';
import '../services/notification_service.dart';
import '../task_flow/models/task_flow_execution.dart';
import '../task_flow/providers/task_flow_execution_provider.dart';
import '../task_flow/services/task_flow_execution_service.dart';
import '../task_flow/services/flow_temporary_artifact_storage.dart';
import 'unified_task_list/catcatch_task_card.dart';
import 'unified_task_list/synthesis_task_card.dart';
import 'unified_task_list/background_task_card.dart';
import 'unified_task_list/task_flow_card.dart';
import 'unified_task_list/task_utils.dart';
import 'unified_task_list/task_summary.dart';
import 'unified_task_list/task_session_tracker.dart';

import '../widgets/constrained_text.dart';

// Re-export public APIs for backward compatibility
export 'unified_task_list/media_preview_sheet.dart' show showMediaPreview;
export 'unified_task_list/task_utils.dart'
    show
        formatSize,
        formatDurationSimple,
        parseDurationToSeconds,
        stepIcon,
        UnifiedTaskItem,
        formatRelativeTime;
export 'unified_task_list/file_opener.dart' show openFile;
export 'unified_task_list/task_session_tracker.dart'
    show
        taskListLastReadProvider,
        persistTaskListLastRead,
        loadTaskListLastRead;

/// Task tab categories.
enum TaskTab { all, inProgress, completed, failed, stopped }

/// Map a [UnifiedTaskItem] to its [TaskTab] category.
TaskTab _taskTab(UnifiedTaskItem item) {
  if (item.isTaskFlow) {
    final execution = item.taskFlowExecution!;
    if (execution.status == FlowExecutionStatus.cancelled ||
        execution.status == FlowExecutionStatus.interrupted) {
      return TaskTab.stopped;
    }
    final status = execution.taskStatus;
    switch (status) {
      case TaskStatus.running:
      case TaskStatus.paused:
      case TaskStatus.waiting:
        return TaskTab.inProgress;
      case TaskStatus.completed:
        return TaskTab.completed;
      case TaskStatus.failed:
        return TaskTab.failed;
    }
  } else if (item.isCatCatch) {
    final t = item.catCatchTask!;
    switch (t.status) {
      case catcatch.TaskStatus.running:
      case catcatch.TaskStatus.paused:
      case catcatch.TaskStatus.waiting:
        return TaskTab.inProgress;
      case catcatch.TaskStatus.completed:
        return TaskTab.completed;
      case catcatch.TaskStatus.failed:
        return TaskTab.failed;
    }
  } else {
    final TaskStatus status;
    if (item.isBackground) {
      status = item.backgroundTask!.status;
    } else {
      status = item.synthesisTask!.status;
    }
    switch (status) {
      case TaskStatus.running:
      case TaskStatus.paused:
      case TaskStatus.waiting:
        return TaskTab.inProgress;
      case TaskStatus.completed:
        return TaskTab.completed;
      case TaskStatus.failed:
        return TaskTab.failed;
    }
  }
}

class _TabData {
  final String label;
  const _TabData(this.label);
}

class UnifiedTaskListPage extends ConsumerStatefulWidget {
  final int initialTab;
  final String? initialTaskId;
  final NotificationSource? initialTaskSource;
  final String? initialNotificationEventId;

  const UnifiedTaskListPage({
    super.key,
    this.initialTab = 0,
    this.initialTaskId,
    this.initialTaskSource,
    this.initialNotificationEventId,
  });

  @override
  ConsumerState<UnifiedTaskListPage> createState() =>
      _UnifiedTaskListPageState();
}

/// One CatCatch parent row with its URL downloads expanded beneath it.
class CatCatchTaskGroupCard extends ConsumerStatefulWidget {
  final catcatch.CatCatchTask task;
  final bool isUnread;
  final DateTime Function()? now;

  const CatCatchTaskGroupCard({
    super.key,
    required this.task,
    this.isUnread = false,
    this.now,
  });

  @override
  ConsumerState<CatCatchTaskGroupCard> createState() =>
      _CatCatchTaskGroupCardState();
}

class _CatCatchTaskGroupCardState extends ConsumerState<CatCatchTaskGroupCard> {
  bool _expanded = true;
  double _visibleFraction = 0;
  final Key _visibilityKey = UniqueKey();
  late ProviderContainer _providerContainer;

  void _scheduleVisibilitySync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncTaskResultVisibility();
    });
  }

  void _syncTaskResultVisibility() {
    final task = widget.task;
    final terminal =
        task.status == catcatch.TaskStatus.completed ||
        task.status == catcatch.TaskStatus.failed;
    final visible = terminal && _expanded && _visibleFraction > 0;
    setTaskResultVisibility(
      _providerContainer,
      NotificationSource.catCatch,
      task.id,
      visible: visible,
    );
    if (visible) {
      markTaskNotificationsRead(
        _providerContainer,
        NotificationSource.catCatch,
        task.id,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _providerContainer = ProviderScope.containerOf(context, listen: false);
    _scheduleVisibilitySync();
  }

  @override
  void didUpdateWidget(covariant CatCatchTaskGroupCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleVisibilitySync();
  }

  @override
  void dispose() {
    final container = _providerContainer;
    final taskId = widget.task.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        setTaskResultVisibility(
          container,
          NotificationSource.catCatch,
          taskId,
          visible: false,
        );
      } catch (_) {
        // The provider scope may end with the group card's frame.
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(catcatchTasksProvider);
    final children = [
      for (final id in widget.task.groupChildIds)
        for (final task in tasks)
          if (task.id == id) task,
    ];
    final strings = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final task = widget.task;
    final completed = children
        .where((child) => child.status == catcatch.TaskStatus.completed)
        .length;
    final failures = children.where(
      (child) => child.status == catcatch.TaskStatus.failed,
    );
    // The provider's group error is just a count, localized in metadata below.
    final error = failures
        .where((child) => child.error?.trim().isNotEmpty ?? false)
        .firstOrNull
        ?.error;
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        _visibleFraction = info.visibleFraction;
        _syncTaskResultVisibility();
      },
      child: TaskSummary(
        title: task.title,
        category: strings.unifiedTaskGroupTag,
        categoryIcon: Icons.folder_copy,
        state: TaskStateStyle.forDownload(task),
        status: _statusLabel(task.status, strings),
        createdAt: task.createdAt,
        now: widget.now,
        expanded: _expanded,
        isUnread: widget.isUnread,
        onToggle: () {
          setState(() => _expanded = !_expanded);
          _scheduleVisibilitySync();
        },
        progress: children.isEmpty ? null : completed / children.length,
        progressLabel: '$completed / ${children.length}',
        metadata: failures.isEmpty
            ? null
            : strings.taskFlowCardCountLabel(
                failures.length,
                strings.taskFlowCardFailedLabel,
              ),
        error: error,
        children: [
          if (_expanded) ...[
            const Divider(height: 1, indent: 12, endIndent: 12),
            for (var i = 0; i < children.length; i++)
              _CatCatchGroupChildTaskRow(index: i + 1, task: children[i]),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                alignment: WrapAlignment.end,
                children: [
                  if (widget.task.status == catcatch.TaskStatus.running)
                    TextButton.icon(
                      onPressed: () => ref
                          .read(catcatchTasksProvider.notifier)
                          .pauseTaskGroup(widget.task.id),
                      style: TextButton.styleFrom(
                        foregroundColor: TaskStateStyle.paused.color(
                          colorScheme,
                        ),
                      ),
                      icon: const Icon(Icons.pause),
                      label: Text(strings.catcatchPauseDownload),
                    ),
                  if (widget.task.status == catcatch.TaskStatus.paused)
                    TextButton.icon(
                      onPressed: () => ref
                          .read(catcatchTasksProvider.notifier)
                          .resumeTaskGroup(widget.task.id),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(strings.catcatchResumeDownload),
                    ),
                  if (widget.task.status == catcatch.TaskStatus.failed)
                    TextButton.icon(
                      onPressed: () => ref
                          .read(catcatchTasksProvider.notifier)
                          .retryFailedGroupTasks(widget.task.id),
                      icon: const Icon(Icons.refresh),
                      label: Text(strings.unifiedTaskRetry),
                    ),
                  TextButton.icon(
                    onPressed: () => ref
                        .read(catcatchTasksProvider.notifier)
                        .removeTaskGroup(widget.task.id),
                    style: TextButton.styleFrom(
                      foregroundColor: colorScheme.error,
                    ),
                    icon: const Icon(Icons.delete_outline),
                    label: Text(strings.unifiedTaskDelete),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _statusLabel(catcatch.TaskStatus status, AppLocalizations strings) =>
      switch (status) {
        catcatch.TaskStatus.running => strings.catcatchStatusRunning,
        catcatch.TaskStatus.completed => strings.catcatchStatusCompleted,
        catcatch.TaskStatus.failed => strings.catcatchStatusFailed,
        catcatch.TaskStatus.paused => strings.catcatchStatusPaused,
        catcatch.TaskStatus.waiting => strings.catcatchStatusWaiting,
      };
}

class _CatCatchGroupChildTaskRow extends ConsumerWidget {
  final int index;
  final catcatch.CatCatchTask task;

  const _CatCatchGroupChildTaskRow({required this.index, required this.task});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final state = TaskStateStyle.forDownload(task);
    final color = state.color(colorScheme);
    final status = switch (task.status) {
      catcatch.TaskStatus.running when state == TaskStateStyle.selecting =>
        strings.catcatchStepUserSelecting,
      catcatch.TaskStatus.running when state == TaskStateStyle.confirming =>
        strings.unifiedTaskWaitingConfirmation,
      catcatch.TaskStatus.running => strings.catcatchStatusRunning,
      catcatch.TaskStatus.completed => strings.catcatchStatusCompleted,
      catcatch.TaskStatus.failed => strings.catcatchStatusFailed,
      catcatch.TaskStatus.paused => strings.catcatchStatusPaused,
      catcatch.TaskStatus.waiting => strings.catcatchStatusWaiting,
    };
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(state.icon, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: ConstrainedText(
                  '$index. ${task.title.isEmpty ? task.url : task.title}',
                  maxLines: 2,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ConstrainedText(
                    status,
                    maxLines: 1,
                    useNaturalWidthLayout: true,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: color),
                  ),
                ),
              ),
            ],
          ),
          if (task.title.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 28),
              child: ConstrainedText(
                task.url,
                maxLines: 1,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
          if (task.status == catcatch.TaskStatus.running)
            LinearProgressIndicator(value: task.progress / 100, color: color),
          if (task.status == catcatch.TaskStatus.running &&
              task.steps.any(
                (step) =>
                    step.type == catcatch.StepType.userSelecting &&
                    step.running,
              )) ...[
            Wrap(
              spacing: 4,
              runSpacing: 0,
              children: [
                for (final media in task.detectedMedia)
                  TextButton.icon(
                    onPressed: () => ref
                        .read(catcatchTasksProvider.notifier)
                        .selectMedia(task.id, media),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    icon: const Icon(Icons.download),
                    label: Text('${media.name}.${media.ext}'),
                  ),
              ],
            ),
          ],
          if (task.downloadedFilePath != null)
            SelectableText(
              task.downloadedFilePath!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (task.metadata['pendingConfirm'] == 'special_format' &&
              task.status != catcatch.TaskStatus.completed &&
              task.status != catcatch.TaskStatus.failed)
            SpecialFormatConfirmation(
              task: task,
              onConfirm: () => ref
                  .read(catcatchTasksProvider.notifier)
                  .confirmAndContinue(task.id),
              onKeepOriginal: () => ref
                  .read(catcatchTasksProvider.notifier)
                  .skipConversion(task.id),
            ),
          if (task.status == catcatch.TaskStatus.failed && task.error != null)
            Text(task.error!, style: TextStyle(color: colorScheme.error)),
          const Divider(height: 20, indent: 28),
        ],
      ),
    );
  }
}

class _UnifiedTaskListPageState extends ConsumerState<UnifiedTaskListPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final Map<String, CatCatchTaskCardViewState> _catCatchCardViewStates = {};
  final Map<String, BackgroundTaskCardViewState> _backgroundCardViewStates = {};
  final Map<String, SynthesisTaskCardViewState> _synthesisCardViewStates = {};
  final Map<String, TaskFlowCardViewState> _taskFlowCardViewStates = {};
  final GlobalKey _initialTaskRevealKey = GlobalKey();
  final GlobalKey _initialFlowRevealKey = GlobalKey();
  bool _initialTaskRevealScheduled = false;

  bool _matchesInitialTask(UnifiedTaskItem item) {
    final source = widget.initialTaskSource;
    if (item.isTaskFlow) {
      final execution = item.taskFlowExecution!;
      final targetId = widget.initialTaskId;
      if (targetId == null) return false;
      if (execution.id == targetId &&
          (source == null || source == NotificationSource.taskFlow)) {
        return true;
      }
      if (source == null) {
        return execution.subTasks.any(
          (step) => flowSubTaskTaskIds(step).contains(targetId),
        );
      }
      return switch (source) {
        NotificationSource.catCatch =>
          execution.subTasks.any(
                (step) =>
                    step.subTaskType == 'catcatch' &&
                    flowSubTaskTaskIds(step).contains(targetId),
              ) ||
              ref
                  .read(catcatchTasksProvider)
                  .any(
                    (task) =>
                        task.id == targetId &&
                        task.metadata[flowTaskExecutionIdKey] == execution.id &&
                        flowHasSingleMatchingStep(
                          execution.subTasks,
                          'catcatch',
                          'catcatch',
                        ),
                  ),
        NotificationSource.backgroundTask || NotificationSource.synthesis =>
          execution.subTasks.any(
                (step) =>
                    flowSubTaskTaskIds(step).contains(targetId) &&
                    flowSubTaskMatchesType(
                      step,
                      source == NotificationSource.synthesis
                          ? 'synthesis'
                          : 'background',
                    ),
              ) ||
              (source == NotificationSource.backgroundTask
                  ? ref
                        .read(backgroundTasksProvider)
                        .any(
                          (task) =>
                              task.id == targetId &&
                              task.flowExecutionId == execution.id &&
                              flowHasSingleMatchingStep(
                                execution.subTasks,
                                'background',
                                task.type.name,
                              ),
                        )
                  : ref
                        .read(taskListProvider)
                        .any(
                          (task) =>
                              task.id == targetId &&
                              task.customParams?[flowTaskExecutionIdKey] ==
                                  execution.id &&
                              flowHasSingleMatchingStep(
                                execution.subTasks,
                                'synthesis',
                                'tts',
                              ),
                        )),
        _ => false,
      };
    }
    if (widget.initialTaskId != item.id) return false;
    if (source == null) return true;
    return switch (source) {
      NotificationSource.backgroundTask => item.isBackground,
      NotificationSource.synthesis =>
        !item.isBackground && !item.isCatCatch && !item.isTaskFlow,
      NotificationSource.catCatch => item.isCatCatch,
      NotificationSource.taskFlow => item.isTaskFlow,
      _ => false,
    };
  }

  FlowSubTask? _flowOwnerForTaskId(
    Iterable<TaskFlowExecution> executions,
    String taskId,
    String taskType, {
    String? parentExecutionId,
    String? blockTypeKey,
  }) {
    for (final execution in executions) {
      for (final step in execution.subTasks) {
        if (flowSubTaskMatchesType(step, taskType) &&
            flowSubTaskTaskIds(step).contains(taskId)) {
          return step;
        }
      }
      if (parentExecutionId == execution.id &&
          blockTypeKey != null &&
          flowHasSingleMatchingStep(
            execution.subTasks,
            taskType,
            blockTypeKey,
          )) {
        return execution.subTasks.firstWhere(
          (step) =>
              flowSubTaskMatchesType(step, taskType) &&
              step.blockTypeKey == blockTypeKey,
        );
      }
    }
    return null;
  }

  TaskStateStyle? _catCatchInputMode(catcatch.CatCatchTask task) {
    if (task.metadata[catcatch.CatCatchTask.webViewRecoveryRequiredKey] ==
        'true') {
      return TaskStateStyle.waiting;
    }
    final state = TaskStateStyle.forDownload(task);
    return state == TaskStateStyle.selecting ||
            state == TaskStateStyle.confirming
        ? state
        : null;
  }

  bool _needsCatCatchInput(catcatch.CatCatchTask task) =>
      _catCatchInputMode(task) != null;

  bool _flowNeedsCatCatchInput(
    TaskFlowExecution execution,
    Iterable<catcatch.CatCatchTask> tasks,
  ) {
    final taskIds = flowOwnedTaskIds(
      [execution],
      'catcatch',
      catCatchTasks: tasks,
    );
    return tasks.any(
      (task) => taskIds.contains(task.id) && _needsCatCatchInput(task),
    );
  }

  String _clearErrorMessage(Object error, AppLocalizations strings) {
    if (error is StateError && error.message == '任务流取消后仍在运行') {
      return strings.unifiedTaskListCancellationStillRunning;
    }
    if (error is TaskFlowPersistenceException) {
      return switch (error.message) {
        '任务流取消状态无法保存，请重试清除' => strings.unifiedTaskListCancellationSaveFailed,
        '任务流记录删除状态无法保存，请重试清除' => strings.unifiedTaskListRemovalSaveFailed,
        '猫抓子任务删除状态无法保存，请重试' => strings.taskFlowCardCatCatchDeletePersistError,
        '合成子任务删除状态无法保存，请重试' => strings.taskFlowCardSynthesisDeletePersistError,
        '后台子任务删除状态无法保存，请重试' => strings.taskFlowCardBackgroundDeletePersistError,
        _ => error.toString(),
      };
    }
    return error.toString();
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: TaskTab.values.length,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, TaskTab.values.length - 1),
    );
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final now = DateTime.now();
        ref.read(taskListLastReadProvider.notifier).state = now;
        persistTaskListLastRead(now);
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _clearTerminalTasks(
    TaskStatus status, {
    FlowExecutionStatus? flowStatus,
  }) async {
    try {
      final executions = ref.read(taskFlowExecutionsProvider);
      var selectedExecutions = executions
          .where(
            (e) =>
                e.isTerminal &&
                (flowStatus == null
                    ? e.taskStatus == status
                    : e.status == flowStatus),
          )
          .toList();
      final nestedCatCatchIds = flowOwnedTaskIds(
        executions,
        'catcatch',
        catCatchTasks: ref.read(catcatchTasksProvider),
      );
      final nestedSynthesisIds = flowOwnedTaskIds(
        executions,
        'synthesis',
        synthesisTasks: ref.read(taskListProvider),
      );
      final nestedBackgroundIds = flowOwnedTaskIds(
        executions,
        'background',
        backgroundTasks: ref.read(backgroundTasksProvider),
      );
      final catcatchIds = flowStatus == null
          ? ref
                .read(catcatchTasksProvider)
                .where(
                  (t) =>
                      t.status.name == status.name &&
                      !nestedCatCatchIds.contains(t.id),
                )
                .map((t) => t.id)
                .toList()
          : <String>[];
      final synthesisIds = flowStatus == null
          ? ref
                .read(taskListProvider)
                .where(
                  (t) =>
                      t.status == status && !nestedSynthesisIds.contains(t.id),
                )
                .map((t) => t.id)
                .toList()
          : <String>[];
      final backgroundIds = flowStatus == null
          ? ref
                .read(backgroundTasksProvider)
                .where(
                  (t) =>
                      t.status == status && !nestedBackgroundIds.contains(t.id),
                )
                .map((t) => t.id)
                .toList()
          : <String>[];
      final executionsNotifier = ref.read(taskFlowExecutionsProvider.notifier);
      final selectedIds = selectedExecutions.map((e) => e.id).toSet();
      final batchIds = selectedExecutions
          .map((e) => e.batchId)
          .whereType<String>()
          .toSet();
      if (batchIds.isNotEmpty && flowStatus == null) {
        final service = ref.read(taskFlowExecutionServiceProvider);
        while (mounted) {
          final active = ref
              .read(taskFlowExecutionsProvider)
              .where((e) => batchIds.contains(e.batchId) && !e.isTerminal)
              .firstOrNull;
          if (active != null) {
            await service.cancelBatch(active.batchId!);
            if (!mounted) return;
            if (ref
                .read(taskFlowExecutionsProvider)
                .any((e) => e.id == active.id && !e.isTerminal)) {
              throw StateError('任务流取消后仍在运行');
            }
            continue;
          }
          // A failed earlier cancellation save can leave memory terminal.
          // Flush it again before deleting any selected child or parent.
          final snapshot = ref.read(taskFlowExecutionsProvider);
          if (!await executionsNotifier.persist()) {
            throw const TaskFlowPersistenceException('任务流取消状态无法保存，请重试清除');
          }
          if (!mounted) return;
          if (identical(snapshot, ref.read(taskFlowExecutionsProvider))) break;
        }
      }
      if (!mounted) return;
      selectedExecutions = ref
          .read(taskFlowExecutionsProvider)
          .where((e) => selectedIds.contains(e.id))
          .toList();
      await removeFlowChildTasksPersisted(
        ref,
        selectedExecutions,
        catcatchIds: catcatchIds,
        synthesisIds: synthesisIds,
        backgroundIds: backgroundIds,
      );
      if (!await executionsNotifier.removeExecutionsPersisted(
        selectedExecutions.map((e) => e.id),
      )) {
        throw const TaskFlowPersistenceException('任务流记录删除状态无法保存，请重试清除');
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.unifiedTaskListClearIncomplete(
                _clearErrorMessage(error, AppLocalizations.of(context)!),
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _retryTaskFlows(FlowExecutionStatus status) async {
    final strings = AppLocalizations.of(context)!;
    final executions = ref
        .read(taskFlowExecutionsProvider)
        .where(
          (execution) => execution.status == status && execution.isTerminal,
        );
    var succeeded = 0;
    var failed = 0;
    final service = ref.read(taskFlowExecutionServiceProvider);
    for (final execution in executions) {
      if (!mounted) return;
      try {
        await service.retryExecution(
          execution.id,
          useLatestConfiguration: execution.snapshot == null,
        );
        succeeded++;
      } catch (_) {
        failed++;
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            strings.unifiedTaskListBulkRetryResult(succeeded, failed),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(catcatchTasksProvider, (previous, tasks) {
      final previousStatuses = {
        for (final task in previous ?? <catcatch.CatCatchTask>[])
          task.id: task.status,
      };
      for (final task in tasks) {
        if (task.status == catcatch.TaskStatus.running &&
            previousStatuses[task.id] != catcatch.TaskStatus.running) {
          _catCatchCardViewStates[task.id]?.expanded = true;
        }
        final previousTask = (previous ?? <catcatch.CatCatchTask>[])
            .where((candidate) => candidate.id == task.id)
            .firstOrNull;
        final inputMode = _catCatchInputMode(task);
        if (inputMode != null &&
            (previousTask == null ||
                _catCatchInputMode(previousTask) != inputMode)) {
          _catCatchCardViewStates[task.id]?.expanded = true;
          for (final execution in ref.read(taskFlowExecutionsProvider)) {
            if (flowOwnedTaskIds(
              [execution],
              'catcatch',
              catCatchTasks: [task],
            ).contains(task.id)) {
              final flowViewState = _taskFlowCardViewStates[execution.id];
              if (flowViewState != null) {
                flowViewState.expanded = true;
                final childViewState = flowViewState.catCatchCardViewStates
                    .putIfAbsent(task.id, CatCatchTaskCardViewState.new);
                childViewState.initialized = true;
                childViewState.expanded = true;
              }
            }
          }
        }
      }
      final taskIds = tasks.map((task) => task.id).toSet();
      _catCatchCardViewStates.removeWhere((id, _) => !taskIds.contains(id));
    });
    ref.listen(backgroundTasksProvider, (previous, tasks) {
      final previousStatuses = {
        for (final task in previous ?? <BackgroundTask>[]) task.id: task.status,
      };
      for (final task in tasks) {
        if (task.status == TaskStatus.running &&
            previousStatuses[task.id] != TaskStatus.running) {
          _backgroundCardViewStates[task.id]?.expanded = true;
        }
      }
      final taskIds = tasks.map((task) => task.id).toSet();
      _backgroundCardViewStates.removeWhere((id, _) => !taskIds.contains(id));
    });
    ref.listen(taskListProvider, (previous, tasks) {
      final previousStatuses = {
        for (final task in previous ?? <SynthesisTask>[]) task.id: task.status,
      };
      for (final task in tasks) {
        if ((task.status == TaskStatus.running ||
                task.status == TaskStatus.failed) &&
            previousStatuses[task.id] != task.status) {
          _synthesisCardViewStates[task.id]?.expanded = true;
        }
      }
      final taskIds = tasks.map((task) => task.id).toSet();
      _synthesisCardViewStates.removeWhere((id, _) => !taskIds.contains(id));
    });
    ref.listen(taskFlowExecutionsProvider, (previous, executions) {
      final previousStatuses = {
        for (final execution in previous ?? <TaskFlowExecution>[])
          execution.id: execution.status,
      };
      for (final execution in executions) {
        final previousStatus = previousStatuses[execution.id];
        final viewState = _taskFlowCardViewStates[execution.id];
        if ([
              FlowExecutionStatus.failed,
              FlowExecutionStatus.interrupted,
            ].contains(execution.status) &&
            execution.status != previousStatus) {
          if (viewState != null) viewState.expanded = true;
        } else if (previousStatus == FlowExecutionStatus.running &&
            execution.status == FlowExecutionStatus.completed &&
            viewState?.expanded == true) {
          viewState!.expanded = false;
        }
      }
      final executionIds = executions.map((execution) => execution.id).toSet();
      _taskFlowCardViewStates.removeWhere(
        (id, _) => !executionIds.contains(id),
      );
    });
    final strings = AppLocalizations.of(context)!;
    final taskTabData = [
      _TabData(strings.unifiedTaskListTabAll),
      _TabData(strings.unifiedTaskListTabInProgress),
      _TabData(strings.unifiedTaskListTabCompleted),
      _TabData(strings.unifiedTaskListTabFailed),
      _TabData(strings.unifiedTaskListTabStopped),
    ];
    final theme = Theme.of(context);
    final tabBarTheme = TabBarTheme.of(context);
    final defaultTabStyle = theme.useMaterial3
        ? theme.textTheme.titleSmall
        : theme.primaryTextTheme.bodyLarge;
    final labelStyles = [
      tabBarTheme.labelStyle ?? defaultTabStyle,
      tabBarTheme.unselectedLabelStyle ?? defaultTabStyle,
    ];
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    var tabHeight = 46.0;
    var tabWidth = 0.0;
    var widestTab = 64.0;
    for (final tab in taskTabData) {
      var width = 0.0;
      for (final style in labelStyles) {
        final painter = TextPainter(
          text: TextSpan(text: tab.label, style: style),
          textDirection: textDirection,
          textScaler: textScaler,
          locale: Localizations.localeOf(context),
        )..layout();
        if (painter.width > width) width = painter.width;
        final height = 18 + 2 + painter.height;
        if (height > tabHeight) tabHeight = height;
        painter.dispose();
      }
      final requiredWidth = width + 24;
      if (requiredWidth > widestTab) widestTab = requiredWidth;
      tabWidth += requiredWidth > 64 ? requiredWidth : 64;
    }
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final scrollTabs =
        tabWidth > viewportWidth ||
        widestTab > viewportWidth / taskTabData.length;
    final tabBarHeight = tabHeight + 2;
    final catcatchTasks = ref.watch(catcatchTasksProvider);
    final synthesisTasks = ref.watch(taskListProvider);
    final backgroundTasks = ref.watch(backgroundTasksProvider);
    final taskFlowExecutions = ref.watch(taskFlowExecutionsProvider);
    final restoreStatus = ref.watch(taskFlowExecutionRestoreStatusProvider);
    final unreadNotificationCount = ref.watch(notificationInboxProvider).length;

    final allTasks = <UnifiedTaskItem>[
      for (final t in catcatchTasks)
        UnifiedTaskItem(
          id: t.id,
          createdAt: t.createdAt,
          isCatCatch: true,
          isBackground: false,
          catCatchTask: t,
        ),
      for (final t in synthesisTasks)
        UnifiedTaskItem(
          id: t.id,
          createdAt: t.createdAt,
          isCatCatch: false,
          isBackground: false,
          synthesisTask: t,
        ),
      for (final t in backgroundTasks)
        UnifiedTaskItem(
          id: t.id,
          createdAt: t.createdAt,
          isCatCatch: false,
          isBackground: true,
          backgroundTask: t,
        ),
      for (final t in taskFlowExecutions)
        UnifiedTaskItem(
          id: t.id,
          createdAt: t.createdAt,
          isTaskFlow: true,
          taskFlowExecution: t,
        ),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    // Keep flow-owned tasks inside their parent, matching IDs by task type.
    final flowCatCatchIds = flowOwnedTaskIds(
      taskFlowExecutions,
      'catcatch',
      catCatchTasks: catcatchTasks,
    );
    final flowBackgroundIds = flowOwnedTaskIds(
      taskFlowExecutions,
      'background',
      backgroundTasks: backgroundTasks,
    );
    final flowSynthesisIds = flowOwnedTaskIds(
      taskFlowExecutions,
      'synthesis',
      synthesisTasks: synthesisTasks,
    );
    final filteredByFlow = allTasks.where((item) {
      if (item.isTaskFlow) return true; // always show flow cards
      if (item.isCatCatch && item.catCatchTask!.groupParentId != null)
        return false;
      final isFlowOwned = item.isCatCatch
          ? flowCatCatchIds.contains(item.id)
          : item.isBackground
          ? flowBackgroundIds.contains(item.id)
          : flowSynthesisIds.contains(item.id);
      if (isFlowOwned) {
        return false;
      }
      if (_matchesInitialTask(item)) return true;
      if (widget.initialTaskSource != null && item.id == widget.initialTaskId) {
        return false;
      }
      return true;
    }).toList();

    // Filter tasks based on selected tab
    final filteredTasks = _filteredTasks(filteredByFlow, _tabController.index);

    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        title: ConstrainedText(
          strings.taskListTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(tabBarHeight),
          child: TabBar(
            controller: _tabController,
            isScrollable: scrollTabs,
            tabAlignment: scrollTabs ? TabAlignment.start : TabAlignment.fill,
            labelPadding: EdgeInsets.symmetric(horizontal: scrollTabs ? 12 : 4),
            indicatorSize: TabBarIndicatorSize.label,
            tabs: [
              for (final tab in taskTabData)
                Tab(
                  height: tabHeight,
                  child: ConstrainedText(
                    tab.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: strings.notificationInboxHeading,
            onPressed: unreadNotificationCount == 0
                ? null
                : () {
                    ref
                        .read(notificationBannerRequestProvider.notifier)
                        .state++;
                  },
            icon: Badge(
              isLabelVisible: unreadNotificationCount > 0,
              label: Text(
                unreadNotificationCount > 99
                    ? '99+'
                    : '$unreadNotificationCount',
              ),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          Theme(
            data: Theme.of(context).copyWith(
              dividerColor: Theme.of(context).colorScheme.outlineVariant,
              dividerTheme: DividerThemeData(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: PopupMenuButton<String>(
              enabled: restoreStatus == FlowExecutionRestoreStatus.ready,
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                if (value == 'retry_cancelled' || value == 'retry_failed') {
                  final status = value == 'retry_cancelled'
                      ? FlowExecutionStatus.cancelled
                      : FlowExecutionStatus.failed;
                  final count = ref
                      .read(taskFlowExecutionsProvider)
                      .where(
                        (execution) =>
                            execution.status == status && execution.isTerminal,
                      )
                      .length;
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      scrollable: true,
                      title: ConstrainedText(
                        strings.unifiedTaskListConfirmRetry,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      content: Text(
                        status == FlowExecutionStatus.cancelled
                            ? strings
                                  .unifiedTaskListConfirmRetryCancelledMessage(
                                    count,
                                  )
                            : strings.unifiedTaskListConfirmRetryFailedMessage(
                                count,
                              ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: ConstrainedText(
                            strings.unifiedTaskListCancel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await _retryTaskFlows(status);
                          },
                          child: ConstrainedText(
                            strings.unifiedTaskListConfirm,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                } else if (value == 'clear_cancelled') {
                  final count = ref
                      .read(taskFlowExecutionsProvider)
                      .where(
                        (execution) =>
                            execution.status == FlowExecutionStatus.cancelled &&
                            execution.isTerminal,
                      )
                      .length;
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      scrollable: true,
                      title: ConstrainedText(
                        strings.unifiedTaskListConfirmClear,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      content: Text(
                        strings.unifiedTaskListConfirmClearCancelledMessage(
                          count,
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: ConstrainedText(
                            strings.unifiedTaskListCancel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await _clearTerminalTasks(
                              TaskStatus.paused,
                              flowStatus: FlowExecutionStatus.cancelled,
                            );
                          },
                          child: ConstrainedText(
                            strings.unifiedTaskListConfirm,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                } else if (value == 'clear_completed') {
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      scrollable: true,
                      title: ConstrainedText(
                        strings.unifiedTaskListConfirmClear,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      content: Text(
                        strings.unifiedTaskListConfirmClearCompletedMessage,
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: ConstrainedText(
                            strings.unifiedTaskListCancel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await _clearTerminalTasks(TaskStatus.completed);
                          },
                          child: ConstrainedText(
                            strings.unifiedTaskListConfirm,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                } else if (value == 'clear_failed') {
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      scrollable: true,
                      title: ConstrainedText(
                        strings.unifiedTaskListConfirmClear,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      content: Text(
                        strings.unifiedTaskListConfirmClearFailedMessage,
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: ConstrainedText(
                            strings.unifiedTaskListCancel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await _clearTerminalTasks(TaskStatus.failed);
                          },
                          child: ConstrainedText(
                            strings.unifiedTaskListConfirm,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                } else if (value == 'clear_all') {
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      scrollable: true,
                      title: ConstrainedText(
                        strings.unifiedTaskListConfirmClear,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      content: Text(
                        strings.unifiedTaskListConfirmClearAllMessage,
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: ConstrainedText(
                            strings.unifiedTaskListCancel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            try {
                              final service = ref.read(
                                taskFlowExecutionServiceProvider,
                              );
                              // Re-read after each await: another run can start,
                              // or a queued run can finish while cancellation
                              // persistence is in progress.
                              while (mounted) {
                                final active = ref
                                    .read(taskFlowExecutionsProvider)
                                    .where((e) => !e.isTerminal)
                                    .firstOrNull;
                                if (active != null) {
                                  if (active.batchId == null) {
                                    await service.cancelExecution(active.id);
                                  } else {
                                    await service.cancelBatch(active.batchId!);
                                  }
                                  if (!mounted) return;
                                  final stillActive = ref
                                      .read(taskFlowExecutionsProvider)
                                      .where((e) => e.id == active.id)
                                      .firstOrNull;
                                  if (stillActive != null &&
                                      !stillActive.isTerminal) {
                                    throw StateError('任务流取消后仍在运行');
                                  }
                                  continue;
                                }
                                // Cancellation may have changed memory before
                                // its save failed. A retry must durably write
                                // even when every run is already terminal.
                                final snapshot = ref.read(
                                  taskFlowExecutionsProvider,
                                );
                                if (snapshot.isNotEmpty) {
                                  if (!await ref
                                      .read(taskFlowExecutionsProvider.notifier)
                                      .persist()) {
                                    throw const TaskFlowPersistenceException(
                                      '任务流取消状态无法保存，请重试清除',
                                    );
                                  }
                                }
                                if (!mounted) return;
                                if (identical(
                                  snapshot,
                                  ref.read(taskFlowExecutionsProvider),
                                )) {
                                  break;
                                }
                              }
                              if (!mounted) return;
                              // Snapshot after cancellation, then keep new
                              // tasks started during the removal write intact.
                              final executionsToClear = ref.read(
                                taskFlowExecutionsProvider,
                              );
                              final catcatchIds = ref
                                  .read(catcatchTasksProvider)
                                  .map((t) => t.id)
                                  .toList();
                              final synthesisIds = ref
                                  .read(taskListProvider)
                                  .map((t) => t.id)
                                  .toList();
                              final backgroundIds = ref
                                  .read(backgroundTasksProvider)
                                  .map((t) => t.id)
                                  .toList();
                              final executionsNotifier = ref.read(
                                taskFlowExecutionsProvider.notifier,
                              );
                              await removeFlowChildTasksPersisted(
                                ref,
                                executionsToClear,
                                catcatchIds: catcatchIds,
                                synthesisIds: synthesisIds,
                                backgroundIds: backgroundIds,
                              );
                              if (!await executionsNotifier
                                  .removeExecutionsPersisted(
                                    executionsToClear.map((e) => e.id),
                                  )) {
                                throw const TaskFlowPersistenceException(
                                  '任务流记录删除状态无法保存，请重试清除',
                                );
                              }
                            } catch (error) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      strings.unifiedTaskListClearIncomplete(
                                        _clearErrorMessage(error, strings),
                                      ),
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                          child: ConstrainedText(
                            strings.unifiedTaskListConfirm,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'retry_cancelled',
                  child: ListTile(
                    leading: const Icon(Icons.replay, size: 20),
                    title: ConstrainedText(
                      strings.unifiedTaskListRetryCancelled,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'retry_failed',
                  child: ListTile(
                    leading: const Icon(Icons.replay, size: 20),
                    title: ConstrainedText(
                      strings.unifiedTaskListRetryFailed,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'clear_completed',
                  child: ListTile(
                    leading: Icon(
                      Icons.delete_outline,
                      size: 20,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: ConstrainedText(
                      strings.unifiedTaskListClearCompleted,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'clear_failed',
                  child: ListTile(
                    leading: Icon(
                      Icons.delete_outline,
                      size: 20,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: ConstrainedText(
                      strings.unifiedTaskListClearFailed,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'clear_cancelled',
                  child: ListTile(
                    leading: Icon(
                      Icons.delete_outline,
                      size: 20,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: ConstrainedText(
                      strings.unifiedTaskListClearCancelled,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'clear_all',
                  child: ListTile(
                    leading: Icon(
                      Icons.delete_sweep,
                      size: 20,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: ConstrainedText(
                      strings.unifiedTaskListClearAll,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: restoreStatus != FlowExecutionRestoreStatus.ready
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Text(
                  restoreStatus == FlowExecutionRestoreStatus.restoring
                      ? strings.unifiedTaskListRestoreInProgress
                      : strings.unifiedTaskListRestoreFailed,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : Column(
              children: [
                // 任务列表
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => filteredTasks.isEmpty
                        ? _buildEmptyState(context)
                        : _buildTaskList(filteredTasks, constraints.maxHeight),
                  ),
                ),
              ],
            ),
    );
  }

  /// Filter [allTasks] by the currently selected tab.
  List<UnifiedTaskItem> _filteredTasks(
    List<UnifiedTaskItem> allTasks,
    int tabIndex,
  ) {
    final targetIndex = allTasks.indexWhere(_matchesInitialTask);
    final target = targetIndex < 0 ? null : allTasks[targetIndex];
    if (tabIndex == 0) {
      if (targetIndex <= 0) return allTasks;
      return [
        allTasks[targetIndex],
        ...allTasks.take(targetIndex),
        ...allTasks.skip(targetIndex + 1),
      ];
    }
    final targetTab = TaskTab.values[tabIndex];
    final filtered = allTasks
        .where((item) => _taskTab(item) == targetTab)
        .toList();
    if (target == null) return filtered;
    filtered.remove(target);
    return [target, ...filtered];
  }

  Widget _buildEmptyState(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.pending_actions,
              size: 64,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 16),
            Text(
              AppLocalizations.of(context)!.taskListEmpty,
              style: TextStyle(
                fontSize: 18,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskList(List<UnifiedTaskItem> tasks, double viewportHeight) {
    return ListView.builder(
      key: const Key('unified_task_list_scroll_view'),
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      itemCount: tasks.length,
      itemBuilder: (_, i) {
        final item = tasks[i];
        final lastRead = ref.watch(taskListLastReadProvider);
        final Widget card;
        if (item.isTaskFlow) {
          final exec = item.taskFlowExecution!;
          card = TaskFlowCard(
            key: ValueKey(item.id),
            execution: exec,
            initialTaskId: _matchesInitialTask(item)
                ? widget.initialTaskId
                : null,
            initialTaskSource: _matchesInitialTask(item)
                ? widget.initialTaskSource
                : null,
            initialTaskRevealKey: _matchesInitialTask(item)
                ? _initialTaskRevealKey
                : null,
            isUnread: exec.createdAt.isAfter(lastRead),
            taskListViewportHeight: viewportHeight,
            viewState: _taskFlowCardViewStates.putIfAbsent(exec.id, () {
              final state = TaskFlowCardViewState();
              if (_matchesInitialTask(item) ||
                  _flowNeedsCatCatchInput(
                    exec,
                    ref.read(catcatchTasksProvider),
                  )) {
                state.expanded = true;
                state.initialized = true;
              }
              return state;
            }),
          );
        } else if (item.isCatCatch) {
          final t = item.catCatchTask!;
          if (t.isGroupTask) {
            card = CatCatchTaskGroupCard(
              key: ValueKey(item.id),
              task: t,
              isUnread:
                  t.createdAt.isAfter(lastRead) ||
                  (t.statusChangedAt?.isAfter(lastRead) ?? false),
            );
          } else {
            final isUnread =
                t.createdAt.isAfter(lastRead) ||
                (t.statusChangedAt?.isAfter(lastRead) ?? false);
            final owner = _matchesInitialTask(item)
                ? _flowOwnerForTaskId(
                    ref.watch(taskFlowExecutionsProvider),
                    t.id,
                    'catcatch',
                    parentExecutionId: t.metadata[flowTaskExecutionIdKey],
                    blockTypeKey: 'catcatch',
                  )
                : null;
            card = CatCatchTaskCard(
              key: ValueKey(item.id),
              task: t,
              isUnread: isUnread,
              isFlowManaged: owner != null,
              taskListViewportHeight: viewportHeight,
              viewState: _catCatchCardViewStates.putIfAbsent(
                t.id,
                () => CatCatchTaskCardViewState()
                  ..initialized =
                      _matchesInitialTask(item) || _needsCatCatchInput(t)
                  ..expanded =
                      _matchesInitialTask(item) || _needsCatCatchInput(t),
              ),
            );
          }
        } else if (item.isBackground) {
          final t = item.backgroundTask!;
          final isUnread =
              t.createdAt.isAfter(lastRead) ||
              (t.statusChangedAt?.isAfter(lastRead) ?? false);
          final owner = _matchesInitialTask(item)
              ? _flowOwnerForTaskId(
                  ref.watch(taskFlowExecutionsProvider),
                  t.id,
                  'background',
                  parentExecutionId: t.flowExecutionId,
                  blockTypeKey: t.type.name,
                )
              : null;
          card = BackgroundTaskCard(
            isFlowManaged: owner != null,
            flowBlockTypeKey: owner?.blockTypeKey,
            key: ValueKey(item.id),
            task: t,
            isUnread: isUnread,
            viewState: _backgroundCardViewStates.putIfAbsent(
              t.id,
              () => BackgroundTaskCardViewState()
                ..initialized = _matchesInitialTask(item)
                ..expanded = _matchesInitialTask(item),
            ),
          );
        } else {
          final t = item.synthesisTask!;
          final isUnread =
              t.createdAt.isAfter(lastRead) ||
              (t.statusChangedAt?.isAfter(lastRead) ?? false);
          final owner = _matchesInitialTask(item)
              ? _flowOwnerForTaskId(
                  ref.watch(taskFlowExecutionsProvider),
                  t.id,
                  'synthesis',
                  parentExecutionId: t.customParams?[flowTaskExecutionIdKey],
                  blockTypeKey: 'tts',
                )
              : null;
          card = SynthesisTaskCard(
            key: ValueKey(item.id),
            task: t,
            isUnread: isUnread,
            isFlowManaged: owner != null,
            viewState: _synthesisCardViewStates.putIfAbsent(
              t.id,
              () => SynthesisTaskCardViewState()
                ..initialized = _matchesInitialTask(item)
                ..expanded = _matchesInitialTask(item),
            ),
          );
        }
        final row = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: card,
          ),
        );
        if (!_matchesInitialTask(item)) return row;
        if (!_initialTaskRevealScheduled) {
          _initialTaskRevealScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final target =
                _initialTaskRevealKey.currentContext ??
                _initialFlowRevealKey.currentContext;
            if (target != null && target.mounted) {
              unawaited(
                Scrollable.ensureVisible(
                  target,
                  alignment: .2,
                  duration: const Duration(milliseconds: 250),
                ),
              );
            }
          });
        }
        return KeyedSubtree(key: _initialFlowRevealKey, child: row);
      },
    );
  }
}
