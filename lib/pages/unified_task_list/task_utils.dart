import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../catcatch/models/catcatch_task.dart' as catcatch;
import '../../catcatch/providers/catcatch_provider.dart';
import '../../providers/chat_manager_provider.dart';
import '../../providers/task_provider.dart';
import '../../providers/background_task_provider.dart';
import '../../task_flow/models/task_flow_execution.dart';
import '../../task_flow/services/flow_temporary_artifact_storage.dart';
import '../../l10n/app_localizations.dart';
import '../../services/notification_service.dart';
import '../../task_flow/services/task_flow_execution_service.dart';
import '../../widgets/constrained_text.dart';

// =============================================================================
// 工具函数
// =============================================================================

bool flowSubTaskMatchesType(FlowSubTask step, String taskType) =>
    switch (taskType) {
      'background' =>
        step.subTaskType == 'background' || step.subTaskType == 'chat',
      'synthesis' =>
        step.subTaskType == 'synthesis' || step.subTaskType == 'tts',
      _ => step.subTaskType == taskType,
    };

Set<String> flowSubTaskTaskIds(FlowSubTask step) => {
      if (step.subTaskId.isNotEmpty) step.subTaskId,
      ...step.temporaryFileReferenceSubTaskIds.where((id) => id.isNotEmpty),
      ...step.childOperations
          .map((operation) => operation.taskId)
          .whereType<String>()
          .where((id) => id.isNotEmpty),
    };

bool flowHasSingleMatchingStep(
  Iterable<FlowSubTask> subTasks,
  String taskType,
  String blockTypeKey,
) =>
    subTasks
        .where((step) =>
            flowSubTaskMatchesType(step, taskType) &&
            step.blockTypeKey == blockTypeKey)
        .length ==
    1;

/// IDs currently owned by task flows for one user-visible task category.
/// IDs are scoped to the step's category before metadata links are considered.
Set<String> flowOwnedTaskIds(
  Iterable<TaskFlowExecution> executions,
  String taskType, {
  Iterable<BackgroundTask> backgroundTasks = const [],
  Iterable<SynthesisTask> synthesisTasks = const [],
  Iterable<catcatch.CatCatchTask> catCatchTasks = const [],
}) {
  final executionById = {
    for (final execution in executions) execution.id: execution,
  };
  bool parentOwnsTaskType(String? parentId, String type, String blockTypeKey) {
    final execution = executionById[parentId];
    return execution != null &&
        flowHasSingleMatchingStep(execution.subTasks, type, blockTypeKey);
  }

  return {
    for (final execution in executions)
      for (final step in execution.subTasks)
        if (flowSubTaskMatchesType(step, taskType)) ...flowSubTaskTaskIds(step),
    if (taskType == 'catcatch')
      for (final execution in executions)
        for (final step in execution.subTasks)
          if (step.subTaskType == 'catcatch')
            ...step.childOperations
                .map((operation) => operation.taskId)
                .whereType<String>()
                .where((id) => id.isNotEmpty),
    if (taskType == 'background')
      for (final task in backgroundTasks)
        if (task.flowExecutionId != null &&
            parentOwnsTaskType(
              task.flowExecutionId,
              'background',
              task.type.name,
            ))
          task.id,
    if (taskType == 'synthesis')
      for (final task in synthesisTasks)
        if (parentOwnsTaskType(
          task.customParams?[flowTaskExecutionIdKey],
          'synthesis',
          'tts',
        ))
          task.id,
    if (taskType == 'catcatch')
      for (final task in catCatchTasks)
        if (parentOwnsTaskType(
          task.metadata[flowTaskExecutionIdKey],
          'catcatch',
          'catcatch',
        ))
          task.id,
  };
}

Map<NotificationSource, Set<String>> validTaskNotificationTargets({
  required Iterable<TaskFlowExecution> flowExecutions,
  required Iterable<BackgroundTask> backgroundTasks,
  required Iterable<SynthesisTask> synthesisTasks,
  required Iterable<catcatch.CatCatchTask> catCatchTasks,
}) {
  final flowCatCatchIds = flowOwnedTaskIds(
    flowExecutions,
    'catcatch',
    catCatchTasks: catCatchTasks,
  );
  return {
    NotificationSource.backgroundTask: backgroundTasks
        .where((task) => task.type != BackgroundTaskType.chat)
        .map((task) => task.id)
        .toSet(),
    NotificationSource.synthesis: synthesisTasks.map((task) => task.id).toSet(),
    NotificationSource.catCatch: catCatchTasks
        .where((task) =>
            task.isGroupTask ||
            task.groupParentId == null ||
            flowCatCatchIds.contains(task.id))
        .map((task) => task.id)
        .toSet(),
    NotificationSource.taskFlow:
        flowExecutions.map((execution) => execution.id).toSet(),
  };
}

/// Status accents stay local to task surfaces. Pausing is neutral, while
/// waiting (including a request for user input) uses a golden yellow.
enum TaskStateStyle {
  running(Icons.sync),
  paused(Icons.pause_circle),
  waiting(Icons.hourglass_empty),
  queued(Icons.schedule),
  selecting(Icons.touch_app),
  confirming(Icons.help_outline),
  completed(Icons.check_circle),
  failed(Icons.error),
  interrupted(Icons.warning_amber),
  cancelled(Icons.cancel_outlined),
  skipped(Icons.skip_next);

  const TaskStateStyle(this.icon);
  final IconData icon;

  static TaskStateStyle forTask(TaskStatus status) => switch (status) {
        TaskStatus.running => running,
        TaskStatus.paused => paused,
        TaskStatus.waiting => waiting,
        TaskStatus.completed => completed,
        TaskStatus.failed => failed,
      };

  static TaskStateStyle forDownload(catcatch.CatCatchTask task) =>
      switch (task.status) {
        catcatch.TaskStatus.running
            when task.metadata['pendingConfirm'] == 'special_format' =>
          confirming,
        catcatch.TaskStatus.running
            when task.steps.any((s) =>
                    s.running && s.type == catcatch.StepType.userSelecting) &&
                task.detectedMedia.isNotEmpty =>
          selecting,
        catcatch.TaskStatus.running => running,
        catcatch.TaskStatus.paused => paused,
        catcatch.TaskStatus.waiting => waiting,
        catcatch.TaskStatus.completed => completed,
        catcatch.TaskStatus.failed => failed,
      };

  Color color(ColorScheme cs) {
    final dark = cs.brightness == Brightness.dark;
    return switch (this) {
      running => cs.primary,
      completed => dark ? const Color(0xff8bd5ae) : const Color(0xff16663b),
      failed => cs.error,
      paused => dark ? const Color(0xffcccccc) : const Color(0xff525252),
      waiting ||
      queued ||
      selecting ||
      confirming =>
        dark ? const Color(0xffffde54) : const Color(0xff705900),
      interrupted => dark ? const Color(0xffffc37a) : const Color(0xff874600),
      cancelled || skipped => cs.onSurfaceVariant,
    };
  }
}

String formatSize(int? bytes, AppLocalizations strings) {
  if (bytes == null) return strings.unifiedTaskUnknownSize;
  if (bytes < 1024) return bytes.toString() + ' B';
  if (bytes < 1024 * 1024) return (bytes / 1024).toStringAsFixed(1) + ' KB';
  if (bytes < 1024 * 1024 * 1024) {
    return (bytes / (1024 * 1024)).toStringAsFixed(1) + ' MB';
  }
  return (bytes / (1024 * 1024 * 1024)).toStringAsFixed(1) + ' GB';
}

String formatDurationSimple(String duration, AppLocalizations strings) {
  final sec = parseDurationToSeconds(duration);
  if (sec == null) return duration;
  if (sec < 60) return strings.unifiedDurationSeconds(sec.round());
  if (sec < 3600) {
    return strings.unifiedDurationMinutesSeconds(sec ~/ 60, (sec % 60).round());
  }
  return strings.unifiedDurationHoursMinutes(sec ~/ 3600, (sec % 3600) ~/ 60);
}

double? parseDurationToSeconds(String duration) {
  final parts = duration.split(':');
  if (parts.length == 3) {
    final h = double.tryParse(parts[0]) ?? 0;
    final m = double.tryParse(parts[1]) ?? 0;
    final s = double.tryParse(parts[2]) ?? 0;
    return h * 3600 + m * 60 + s;
  }
  if (parts.length == 2) {
    final m = double.tryParse(parts[0]) ?? 0;
    final s = double.tryParse(parts[1]) ?? 0;
    return m * 60 + s;
  }
  return double.tryParse(duration);
}

String formatRelativeTime(DateTime dt, AppLocalizations strings) {
  final now = DateTime.now();
  final diff = now.difference(dt);
  if (diff.inMinutes < 1) return strings.commonJustNow;
  if (diff.inMinutes < 60) return strings.commonMinutesAgo(diff.inMinutes);
  if (diff.inHours < 24) return strings.commonHoursAgo(diff.inHours);
  return dt.month.toString() +
      '/' +
      dt.day.toString() +
      ' ' +
      dt.hour.toString().padLeft(2, '0') +
      ':' +
      dt.minute.toString().padLeft(2, '0');
}

String getStatusLabel(TaskStatus status, AppLocalizations strings) {
  return switch (status) {
    TaskStatus.running => strings.taskFlowCardRunning,
    TaskStatus.completed => strings.taskFlowCardCompleted,
    TaskStatus.failed => strings.taskFlowCardFailed,
    TaskStatus.paused => strings.taskFlowCardPaused,
    TaskStatus.waiting => strings.taskFlowCardWaiting,
  };
}

Widget buildInfoRow(ColorScheme cs, IconData icon, String label, String value) {
  return LayoutBuilder(
    builder: (context, constraints) {
      const labelStyle = TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
      );
      const valueStyle = TextStyle(fontSize: 12);
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      final locale = Localizations.maybeLocaleOf(context);
      double textWidth(String text, TextStyle style) => (TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: direction,
            textScaler: scaler,
            locale: locale,
            maxLines: 1,
          )..layout())
              .width;

      final labelText = '$label: ';
      final labelWidth = textWidth(labelText, labelStyle);
      final valueWidth = textWidth(value, valueStyle);
      final availableWidth =
          (constraints.maxWidth - 20).clamp(0.0, double.infinity);
      final minimumValueWidth =
          valueWidth < availableWidth * 0.6 ? valueWidth : availableWidth * 0.6;
      final labelSlotWidth = (availableWidth - minimumValueWidth)
          .clamp(0.0, labelWidth)
          .toDouble();

      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: cs.onSurfaceVariant),
          const SizedBox(width: 6),
          SizedBox(
            width: labelSlotWidth,
            child: ConstrainedText(
              labelText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: valueStyle.copyWith(color: cs.onSurface),
            ),
          ),
        ],
      );
    },
  );
}

Widget buildStatusChip(TaskStatus status, AppLocalizations strings) {
  switch (status) {
    case TaskStatus.running:
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.blue.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          strings.taskFlowCardRunning,
          style: TextStyle(fontSize: 11, color: Colors.blue),
        ),
      );
    case TaskStatus.completed:
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.green.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          strings.taskFlowCardCompleted,
          style: TextStyle(fontSize: 11, color: Colors.green),
        ),
      );
    case TaskStatus.failed:
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          strings.taskFlowCardFailed,
          style: TextStyle(fontSize: 11, color: Colors.red),
        ),
      );
    case TaskStatus.paused:
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.orange.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          strings.taskFlowCardPaused,
          style: TextStyle(fontSize: 11, color: Colors.orange),
        ),
      );
    case TaskStatus.waiting:
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.purple.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          strings.taskFlowCardWaiting,
          style: TextStyle(fontSize: 11, color: Colors.purple),
        ),
      );
  }
}

// =============================================================================
// 步骤图标
// =============================================================================

Widget stepIcon(catcatch.StepStatus step) => Builder(builder: (context) {
      final cs = Theme.of(context).colorScheme;
      if (step.running) {
        return const SizedBox.square(
            dimension: 20, child: CircularProgressIndicator(strokeWidth: 2));
      }
      final state = step.skipped
          ? TaskStateStyle.skipped
          : step.completed
              ? TaskStateStyle.completed
              : step.failed
                  ? TaskStateStyle.failed
                  : TaskStateStyle.waiting;
      return Icon(state.icon, color: state.color(cs), size: 20);
    });

// =============================================================================
// UnifiedTaskItem 数据模型
// =============================================================================

/// Whether deleting [execution] should cancel its in-flight request and
/// scheduler slot. Cancel tokens are keyed per execution now (concurrent
/// flows), so only deleting the RUNNING execution cancels anything — a
/// completed/failed flow's deletion must not touch other flows.
@visibleForTesting
bool shouldCancelActiveRequest(TaskFlowExecution execution) =>
    !execution.isTerminal;

/// Clearing any member with unfinished batch work cancels the whole batch,
/// including when the selected card already completed or failed.
bool hasUnfinishedFlowBatchMember(
  TaskFlowExecution execution,
  Iterable<TaskFlowExecution> records,
) =>
    execution.batchId != null &&
    records.any(
      (member) => member.batchId == execution.batchId && !member.isTerminal,
    );

/// Remove the real tasks behind a flow execution's sub-tasks from their
/// providers, so they don't resurface as orphaned standalone cards when
/// the execution record is removed (card delete and AppBar 清除 actions).
///
/// This genuinely cancels the underlying work where possible: catcatch and
/// TTS `removeTask` cancel their engine/HTTP tokens; chat streams are
/// cancelled by conversation id; the in-flight ASR/OCR request of the
/// currently executing block is cancelled via the execution service.
void removeFlowSubTaskTasks(WidgetRef ref, TaskFlowExecution execution) {
  unawaited(
    ref
        .read(taskFlowExecutionServiceProvider)
        .cancelExecution(execution.id)
        .catchError((Object error) {
      debugPrint('无法保存任务流取消状态: $error');
    }),
  );
  removeFlowSubTaskTasksCore(
    execution,
    removeCatCatch: (id) =>
        ref.read(catcatchTasksProvider.notifier).removeTask(id),
    removeSynthesis: (id) => ref.read(taskListProvider.notifier).removeTask(id),
    removeBackground: (id) =>
        ref.read(backgroundTasksProvider.notifier).removeTask(id),
    // convId derivation matches chat_executor:
    // 'flow_${execId}_${flowSubTask.id}' (execution.id == execId).
    cancelChat: (st) => ref
        .read(chatStreamManagerProvider)
        .cancel('flow_${execution.id}_${st.id}'),
    cancelActiveRequest: shouldCancelActiveRequest(execution)
        ? () {
            ref
                .read(taskFlowExecutionServiceProvider)
                .cancelActiveRequest(execution.id);
            // Also release/cancel the flow's scheduler slot so a queued
            // flow does not sit in the wait queue after deletion.
            ref.read(taskFlowSchedulerProvider).cancel(execution.id);
          }
        : null,
  );
  for (final task in ref.read(backgroundTasksProvider)) {
    if (task.flowExecutionId == execution.id) {
      ref.read(backgroundTasksProvider.notifier).removeTask(task.id);
    }
  }
  for (final task in ref.read(taskListProvider)) {
    if (task.customParams?[flowTaskExecutionIdKey] == execution.id) {
      ref.read(taskListProvider.notifier).removeTask(task.id);
    }
  }
  for (final task in ref.read(catcatchTasksProvider)) {
    if (task.metadata[flowTaskExecutionIdKey] == execution.id) {
      ref.read(catcatchTasksProvider.notifier).removeTask(task.id);
    }
  }
}

/// Save child task removals before a parent execution can be removed. A
/// failed child write leaves the parent visible so the user can retry.
Future<void> removeFlowChildTasksPersisted(
  WidgetRef ref,
  Iterable<TaskFlowExecution> executions, {
  Iterable<String> catcatchIds = const [],
  Iterable<String> synthesisIds = const [],
  Iterable<String> backgroundIds = const [],
}) async {
  final catcatchNotifier = ref.read(catcatchTasksProvider.notifier);
  final synthesisNotifier = ref.read(taskListProvider.notifier);
  final backgroundNotifier = ref.read(backgroundTasksProvider.notifier);
  final chat = ref.read(chatStreamManagerProvider);
  final catcatchToRemove = catcatchIds.toSet();
  final synthesisToRemove = synthesisIds.toSet();
  final backgroundToRemove = backgroundIds.toSet();
  final chatsToCancel = <String>[];

  for (final execution in executions) {
    for (final subTask in execution.subTasks) {
      switch (subTask.subTaskType) {
        case 'catcatch':
          if (!subTask.subTaskId.startsWith('pending_')) {
            catcatchToRemove.add(subTask.subTaskId);
          }
          catcatchToRemove.addAll(
            subTask.childOperations
                .map((child) => child.taskId)
                .whereType<String>(),
          );
        case 'synthesis':
        case 'tts':
          if (subTask.subTaskId.startsWith('pending_')) continue;
          synthesisToRemove.add(subTask.subTaskId);
        default:
          if (subTask.subTaskId.startsWith('pending_')) continue;
          backgroundToRemove.add(subTask.subTaskId);
          if (subTask.subTaskId.startsWith('chat_')) {
            chatsToCancel.add('flow_${execution.id}_${subTask.id}');
          }
      }
    }
  }
  final executionIds = executions.map((execution) => execution.id).toSet();
  backgroundToRemove.addAll(
    ref
        .read(backgroundTasksProvider)
        .where((task) => executionIds.contains(task.flowExecutionId))
        .map((task) => task.id),
  );
  synthesisToRemove.addAll(
    ref
        .read(taskListProvider)
        .where((task) =>
            executionIds.contains(task.customParams?[flowTaskExecutionIdKey]))
        .map((task) => task.id),
  );
  catcatchToRemove.addAll(
    ref
        .read(catcatchTasksProvider)
        .where((task) =>
            executionIds.contains(task.metadata[flowTaskExecutionIdKey]))
        .map((task) => task.id),
  );

  if (catcatchToRemove.isNotEmpty &&
      !await catcatchNotifier.removeTasksPersisted(catcatchToRemove)) {
    throw const TaskFlowPersistenceException('猫抓子任务删除状态无法保存，请重试');
  }
  if (synthesisToRemove.isNotEmpty &&
      !await synthesisNotifier.removeTasksPersisted(synthesisToRemove)) {
    throw const TaskFlowPersistenceException('合成子任务删除状态无法保存，请重试');
  }
  if (backgroundToRemove.isNotEmpty &&
      !await backgroundNotifier.removeTasksPersisted(backgroundToRemove)) {
    throw const TaskFlowPersistenceException('后台子任务删除状态无法保存，请重试');
  }
  for (final id in chatsToCancel) {
    chat.cancel(id);
  }
}

/// Testable core of [removeFlowSubTaskTasks] — all provider access is
/// injected as callbacks.
@visibleForTesting
void removeFlowSubTaskTasksCore(
  TaskFlowExecution execution, {
  required void Function(String id) removeCatCatch,
  required void Function(String id) removeSynthesis,
  required void Function(String id) removeBackground,
  required void Function(FlowSubTask st) cancelChat,
  void Function()? cancelActiveRequest,
}) {
  for (final st in execution.subTasks) {
    switch (st.subTaskType) {
      case 'catcatch':
        if (!st.subTaskId.startsWith('pending_')) {
          removeCatCatch(st.subTaskId);
        }
        for (final taskId in st.childOperations
            .map((child) => child.taskId)
            .whereType<String>()) {
          if (taskId != st.subTaskId && !taskId.startsWith('pending_')) {
            removeCatCatch(taskId);
          }
        }
      case 'synthesis':
      case 'tts':
        if (st.subTaskId.startsWith('pending_')) continue;
        removeSynthesis(st.subTaskId);
      default: // 'background' (including legacy 'chat' records)
        if (st.subTaskId.startsWith('pending_')) continue;
        if (st.subTaskId.startsWith('chat_')) {
          // Cancel the live chat stream (convId derived from the
          // execution id + FlowSubTask id, matching chat_executor).
          cancelChat(st);
        }
        removeBackground(st.subTaskId);
    }
  }
  // Abort the in-flight ASR/OCR request of the currently executing block
  // so the flow's run lock frees promptly (idempotent when idle).
  cancelActiveRequest?.call();
}

class UnifiedTaskItem {
  final String id;
  final DateTime createdAt;
  final bool isCatCatch;
  final bool isBackground;
  final bool isTaskFlow;
  final catcatch.CatCatchTask? catCatchTask;
  final SynthesisTask? synthesisTask;
  final BackgroundTask? backgroundTask;
  final TaskFlowExecution? taskFlowExecution;

  const UnifiedTaskItem({
    required this.id,
    required this.createdAt,
    this.isCatCatch = false,
    this.isBackground = false,
    this.isTaskFlow = false,
    this.catCatchTask,
    this.synthesisTask,
    this.backgroundTask,
    this.taskFlowExecution,
  });
}
