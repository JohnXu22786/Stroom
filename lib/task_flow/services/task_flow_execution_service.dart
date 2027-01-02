import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';
import 'package:path/path.dart' as p;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, visibleForTesting, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../catcatch/models/media_kind.dart';
import '../../catcatch/providers/catcatch_provider.dart';
import '../../catcatch/models/catcatch_task.dart' as catcatch;
import '../../models/assistant.dart';
import '../../models/built_in_prompts.dart';
import '../../providers/assistant_provider.dart';
import '../../providers/background_task_provider.dart';
import '../../providers/chat_manager_provider.dart';
import '../../providers/conversation_provider.dart';
import '../../providers/locale_provider.dart';
import '../../providers/provider_config.dart';
import '../../providers/task_provider.dart';
import '../../services/operation_log.dart';
import '../../providers/tts_state_provider.dart';
import '../models/block_type_definition.dart';
import '../models/io_type.dart';
import '../models/task_flow_definition.dart';
import '../models/task_flow_execution.dart';
import '../models/flow_launch_snapshot.dart';
import '../models/flow_payload.dart';
import '../models/flow_temporary_output.dart';
import '../../utils/web_file_store.dart';
import '../../utils/file_manifest.dart';
import '../../utils/provider_models.dart';
import '../models/task_flow_exception.dart';
import '../providers/task_flow_execution_provider.dart';
import '../providers/task_flow_provider.dart';
import 'block_executors/block_executors.dart';
import 'flow_temporary_artifact_storage.dart';
import 'task_flow_scheduler.dart';
import 'task_flow_validator.dart';

final taskFlowExecutionServiceProvider = Provider<TaskFlowExecutionService>((
  ref,
) {
  final service = TaskFlowExecutionService._(ref);
  ref.onDispose(service.dispose);
  return service;
});

typedef TaskFlowCheckpointAvailabilityCheck = Future<bool> Function(
  String executionId,
  String blockId,
  FlowPayload payload,
);

final taskFlowCheckpointAvailabilityCheckProvider =
    Provider<TaskFlowCheckpointAvailabilityCheck>((ref) {
  final service = ref.read(taskFlowExecutionServiceProvider);
  return service.checkpointArtifactIsReadable;
});

/// Resource-aware scheduler shared by all concurrent flow executions.
final taskFlowSchedulerProvider = Provider<TaskFlowScheduler>(
  (ref) => TaskFlowScheduler(),
);

/// Maps a block type to the unified-task-list sub-task card type.
///
/// Must match the switch in `TaskFlowCard._buildSubTaskCard`
/// ('catcatch' | 'background' | 'synthesis'). The chat block creates a
/// [BackgroundTask] (id `chat_<execId>_<subTaskId>`), so it must map to
/// 'background' — otherwise the flow card never links to the real task.
///
/// Note: executions persisted before chat mapped to 'background' still
/// carry `subTaskType: 'chat'`; the card's default case renders those
/// with the fallback card (label + status only, no task link).
String subTaskTypeFor(BlockType? typeKey) {
  switch (typeKey) {
    case BlockType.catcatch:
      return 'catcatch';
    case BlockType.tts:
      return 'synthesis';
    default:
      return 'background';
  }
}

/// Resolves a chat block's assistantId to an [Assistant]:
/// - empty → null (the currently selected assistant is used);
/// - any other id → the matching user-defined assistant;
/// - unresolvable (deleted id or a legacy `builtin:prompt_*` id — flow
///   blocks only allow user-defined assistants) → null (callers fail
///   loudly).
@visibleForTesting
Assistant? resolveChatAssistant(
  String assistantId,
  List<Assistant> assistants,
) {
  if (assistantId.isEmpty) {
    return null;
  }
  if (assistantId.startsWith(kBuiltInPromptIdPrefix)) {
    return null;
  }
  return assistants.where((a) => a.id == assistantId).firstOrNull;
}

typedef FlowBlockRunner = Future<FlowPayload> Function(
  TaskFlowBlock block,
  FlowPayload input,
  String executionId,
  FlowSubTask step,
);
@visibleForTesting
final taskFlowBlockRunnerProvider = Provider<FlowBlockRunner?>((ref) => null);

@visibleForTesting
String catCatchOutputFileName(
  String path, {
  String? temporaryTaskId,
  String? originalFileName,
}) {
  if (originalFileName?.trim().isNotEmpty == true) {
    return originalFileName!;
  }
  final basename = p.basename(path);
  final prefix = temporaryTaskId == null ? null : '${temporaryTaskId}_';
  if (prefix != null && basename.startsWith(prefix)) {
    return basename.substring(prefix.length);
  }
  return basename;
}

Future<FlowPayload> catCatchOutputPayload(
  String path, {
  String? temporaryTaskId,
  String? fileName,
}) async {
  // CatCatch has already checked the downloaded file. Probe its saved path
  // again here so the payload cannot lose the verified kind when a container
  // extension or MIME magic describes only the container, not its tracks.
  final kind = await catCatchMediaKindFromPath(path);
  final type = switch (kind) {
    CatCatchMediaKind.audio => IOType.audio,
    CatCatchMediaKind.video => IOType.video,
    CatCatchMediaKind.other => IOType.file,
  };
  if (type == IOType.file) {
    throw const FormatException('无法验证下载文件的音视频类型，请检查媒体文件');
  }
  final extension = p.extension(path).toLowerCase();
  final mimeType = switch (extension) {
    '.mp4' || '.m4a' => type == IOType.audio ? 'audio/mp4' : 'video/mp4',
    '.mov' => type == IOType.audio ? 'audio/quicktime' : 'video/quicktime',
    '.webm' || '.weba' => type == IOType.audio ? 'audio/webm' : 'video/webm',
    '.mkv' ||
    '.mka' =>
      type == IOType.audio ? 'audio/x-matroska' : 'video/x-matroska',
    '.ogg' ||
    '.ogv' ||
    '.opus' =>
      type == IOType.audio ? 'audio/ogg' : 'video/ogg',
    '.avi' => type == IOType.audio ? 'audio/x-msvideo' : 'video/x-msvideo',
    '.flv' => type == IOType.audio ? 'audio/x-flv' : 'video/x-flv',
    '.mpeg' ||
    '.mpg' =>
      type == IOType.audio ? 'audio/x-mpeg-program-stream' : 'video/mpeg',
    _ => null,
  };
  return FlowPayload.fromValue(
    path,
    type,
    mimeType: mimeType,
    fileName: catCatchOutputFileName(
      path,
      temporaryTaskId: temporaryTaskId,
      originalFileName: fileName,
    ),
  );
}

class TaskFlowPersistenceException implements Exception {
  final String message;
  const TaskFlowPersistenceException(this.message);
  @override
  String toString() => message;
}

class TaskFlowExecutionService {
  final Ref _ref;
  late final TaskFlowExecutionNotifier _savedNotifier;
  late final TaskFlowScheduler _scheduler;
  final Map<String, BlockType> _activeBlockTypes = {};
  final Map<String, void Function(TaskFlowExecution)> _stopActions = {};
  final Map<String, CancelToken> _activeRequestCancelTokens = {};
  final Map<String, Future<void>> _workers = {};
  final Map<String, Future<void>> _restoredBatchPredecessors = {};
  final Map<String, Completer<void>> _restoredBatchBarriers = {};
  final Map<String, Completer<void>> _pauseGates = {};
  final Map<String, OperationLog> _operationLogs = {};
  final Map<String, int> _resumePending = {};
  final Map<String, int> _controlRevisions = {};
  final Map<String, String> _manualCatCatchWaits = {};
  final Set<String> _manualCatCatchActions = {};
  bool _disposed = false;

  TaskFlowExecutionService._(this._ref) {
    _savedNotifier = _ref.read(taskFlowExecutionsProvider.notifier);
    _scheduler = _ref.read(taskFlowSchedulerProvider);
    _ref.listen(taskFlowExecutionsProvider, (previous, next) {
      final records = {for (final e in next) e.id: e};
      for (final old in previous ?? <TaskFlowExecution>[]) {
        if (!records.containsKey(old.id) ||
            (!old.isTerminal && records[old.id]!.isTerminal)) {
          _stopUnderlying(old, remove: true);
        }
      }
    });
  }

  TaskFlowExecutionNotifier get _notifier => _savedNotifier;
  TaskFlowExecution? _execution(String id) =>
      _disposed ? null : _notifier.execution(id);
  bool _live(String id) {
    final e = _execution(id);
    return e != null && !e.isTerminal;
  }

  int _invalidateControl(String id) =>
      _controlRevisions[id] = (_controlRevisions[id] ?? 0) + 1;

  TaskFlowExecution? _currentControl(String id, int revision) {
    final current = _execution(id);
    return _controlRevisions[id] == revision &&
            current != null &&
            current.status != FlowExecutionStatus.cancelled &&
            current.status != FlowExecutionStatus.completed
        ? current
        : null;
  }

  TaskFlowExecution? _manualCatCatchExecution(String taskId, bool selecting) {
    if (_disposed) return null;
    final task = _ref
        .read(catcatchTasksProvider)
        .where((task) => task.id == taskId)
        .firstOrNull;
    final awaitingBrowserRecovery =
        task?.status == catcatch.TaskStatus.paused &&
            task?.metadata[catcatch.CatCatchTask.webViewRecoveryRequiredKey] ==
                'true';
    if (task == null ||
        (task.status != catcatch.TaskStatus.running &&
            !(awaitingBrowserRecovery && !selecting))) {
      return null;
    }
    final awaitingSelection = task.selectedMedia == null &&
        (task.detectedMedia.length > 1 ||
            task.metadata['deferSingleResourceSelection'] == 'true') &&
        task.steps.any(
          (step) =>
              step.type == catcatch.StepType.userSelecting &&
              step.running &&
              !step.completed &&
              !step.skipped,
        );
    final awaitingConfirmation =
        task.metadata['pendingConfirm'] == 'special_format';
    if (selecting
        ? !awaitingSelection
        : !awaitingConfirmation && !awaitingBrowserRecovery) {
      return null;
    }
    return _notifier.executions.where((execution) {
      final isBrowserRecoveryContinuation = !selecting &&
          awaitingBrowserRecovery &&
          _manualCatCatchWaits[taskId] == execution.id &&
          execution.status == FlowExecutionStatus.paused;
      return (execution.status == FlowExecutionStatus.running ||
              isBrowserRecoveryContinuation) &&
          _activeBlockTypes[execution.id] == BlockType.catcatch &&
          execution.subTasks.any(
            (step) =>
                step.subTaskType == 'catcatch' &&
                step.subTaskId == taskId &&
                (step.outcome == FlowStepOutcome.running ||
                    step.outcome == FlowStepOutcome.paused),
          );
    }).firstOrNull;
  }

  void _releaseManualCatCatchSlot(String executionId, String taskId) {
    if (_manualCatCatchActions.contains(taskId)) return;
    final waiting = _manualCatCatchExecution(taskId, true) ??
        _manualCatCatchExecution(taskId, false);
    if (waiting?.id != executionId) return;
    _manualCatCatchWaits[taskId] = executionId;
    _scheduler.release(executionId);
  }

  /// Called by flow-managed CatCatch cards before an action starts engine work.
  /// Only one tap per task may wait in the scheduler queue at a time.
  Future<bool> performManualCatCatchAction(
    String taskId,
    bool selecting,
    void Function(CatCatchNotifier) action, {
    String? selectedMediaUrl,
    String? selectedMediaIdentity,
    bool selectedMediaHasByteRange = false,
  }) async {
    final execution = _manualCatCatchExecution(taskId, selecting);
    if (execution == null || _manualCatCatchActions.contains(taskId))
      return false;
    if (selecting) {
      final task = _ref
          .read(catcatchTasksProvider)
          .where((task) => task.id == taskId)
          .firstOrNull;
      final encoded =
          task?.metadata[catcatch.CatCatchTask.flowSelectionCandidatesKey];
      if (encoded != null) {
        final candidates = (jsonDecode(encoded) as List).cast<String>().toSet();
        final identityVersioned = task?.metadata.containsKey(
              catcatch.CatCatchTask.flowSelectionCandidatesIdentityVersionKey,
            ) ??
            false;
        final allowed = selectedMediaIdentity == null
            ? !identityVersioned &&
                selectedMediaUrl != null &&
                candidates.contains(selectedMediaUrl)
            : selectedMediaUrl != null &&
                catcatch.CatCatchTask.flowSelectionCandidateAllowed(
                  candidates: candidates,
                  identity: selectedMediaIdentity,
                  url: selectedMediaUrl,
                  hasByteRange: selectedMediaHasByteRange,
                  identityVersioned: identityVersioned,
                );
        if (!allowed) {
          return false;
        }
      }
    }
    if (!_manualCatCatchActions.add(taskId)) return false;
    final id = execution.id;
    var acquired = false;
    try {
      if (!_scheduler.holds(id)) {
        if (_manualCatCatchWaits[taskId] != id) return false;
        try {
          await _scheduler.acquire(
            id,
            TaskFlowScheduler.weightFor(BlockType.catcatch),
          );
        } on FlowSchedulerCancelledException {
          return false;
        } on FlowSchedulerPausedException {
          return false;
        }
        acquired = true;
      }
      final currentExecution = _manualCatCatchExecution(taskId, selecting);
      if (currentExecution?.id != id || !_scheduler.holds(id)) {
        if (acquired) _scheduler.release(id);
        return false;
      }
      if (currentExecution!.status == FlowExecutionStatus.paused) {
        // Browser recovery marks the CatCatch subtask paused while its live
        // block runner waits for a manual Continue. Reopen that execution
        // only after Continue has reacquired its scheduler slot.
        _notifier.setExecutionStatus(id, FlowExecutionStatus.running);
        final stepId = currentExecution.subTasks
            .firstWhere((step) => step.subTaskId == taskId)
            .id;
        _notifier.updateSubTaskStatus(id, stepId, TaskStatus.running);
        if (!await _notifier.persist()) {
          _notifier.setExecutionStatus(
            id,
            FlowExecutionStatus.paused,
            error: '继续状态无法保存',
          );
          _notifier.updateSubTaskStatus(id, stepId, TaskStatus.paused);
          _scheduler.release(id);
          return false;
        }
        action(_ref.read(catcatchTasksProvider.notifier));
        _pauseGates.remove(id)?.complete();
        _manualCatCatchWaits.remove(taskId);
        return true;
      }
      action(_ref.read(catcatchTasksProvider.notifier));
      _manualCatCatchWaits.remove(taskId);
      return true;
    } catch (_) {
      if (acquired) _scheduler.release(id);
      rethrow;
    } finally {
      _manualCatCatchActions.remove(taskId);
    }
  }

  void cancelActiveRequest(String id) {
    final token = _activeRequestCancelTokens[id];
    if (token != null && !token.isCancelled) token.cancel();
  }

  Future<bool> startFlow(
    String flowId,
    String inputText, {
    int durationSec = 0,
  }) async {
    await startFlowMany(flowId, [
      FlowRunInput(text: inputText, durationSec: durationSec),
    ]);
    return true;
  }

  Future<void> startFlowMany(String flowId, List<FlowRunInput> inputs) async {
    final ids = await launchFlowMany(flowId, inputs);
    await Future.wait(ids.map((id) => _workers[id] ?? Future<void>.value()));
  }

  /// Validate, persist the complete submission, then start workers from saved
  /// records. A process exit can never discard an input waiting in a batch.
  Future<List<String>> launchFlowMany(
    String flowId,
    List<FlowRunInput> inputs,
  ) async {
    try {
      return await _notifier.withInputStoragePathsLock(
        _expandedInputs(inputs).map((input) => input.ownedStoragePath),
        () => _launchFlowMany(flowId, inputs),
      );
    } on Object catch (error) {
      final operationLog = OperationLog.start(
        OperationLogModule.taskFlow,
        OperationLogAction.execute,
      );
      operationLog.fail(error);
      rethrow;
    }
  }

  List<FlowRunInput> _expandedInputs(List<FlowRunInput> inputs) => [
        for (final input in inputs)
          if (input.childInputs.isNotEmpty) ...input.childInputs else input,
      ];

  Future<List<String>> _launchFlowMany(
    String flowId,
    List<FlowRunInput> inputs, {
    OperationLog? lifecycleLog,
  }) async {
    final flow = await _prepareFlow(flowId);
    final snapshot = FlowLaunchSnapshot.capture(
      flow,
      _ref.read(providerEntriesProvider),
      _ref.read(assistantProvider),
      selectedChatModel: _ref
          .read(chatStreamManagerProvider)
          .adapter
          .selectedProviderModelReference,
      synthesisDefaults: flow.blocks.any((b) => b.typeKey == BlockType.tts)
          ? _ref.read(synthesisConfigProvider).toMap()
          : const {},
    );
    // The capture can turn an unbound assistant into the selected model.
    // Validate that exact frozen selection before any run record is saved.
    await _validateSnapshot(snapshot, _expandedInputs(inputs));
    return _submit(snapshot, inputs, lifecycleLog: lifecycleLog);
  }

  Future<TaskFlowDefinition> _prepareFlow(String flowId) async {
    await _ref.read(providerEntriesProvider.notifier).ready;
    await _ref.read(assistantProvider.notifier).ready;
    final flow = _ref
        .read(taskFlowListProvider)
        .where((f) => f.id == flowId)
        .firstOrNull;
    if (flow == null) {
      throw TaskFlowValidationException('任务流已删除，请重新选择', flowId: flowId);
    }
    if (flow.blocks.any((b) => b.typeKey == BlockType.tts)) {
      await _ref.read(synthesisConfigProvider.notifier).ready;
    }
    return flow;
  }

  List<FlowSubTask> _steps(
    TaskFlowDefinition flow, {
    List<FlowRunInput> initialInputs = const [],
  }) =>
      flow.blocks.asMap().entries.map((entry) {
        final block = entry.value;
        final def = block.getDefinition();
        return FlowSubTask(
          blockTypeKey: block.typeKey.name,
          blockLabel: def?.label ?? block.typeKey.name,
          subTaskId: 'pending_${block.typeKey.name}_${entry.key}',
          subTaskType: subTaskTypeFor(def?.typeKey),
          status: TaskStatus.waiting,
          childOperations: entry.key == 0
              ? initialInputs
                  .asMap()
                  .entries
                  .map(
                    (input) => FlowChildOperation(
                      sourceIndex: input.value.sourceIndex ?? input.key,
                      input: input.value.text,
                      durationSec: input.value.durationSec,
                    ),
                  )
                  .toList(growable: false)
              : const [],
        );
      }).toList();

  Future<List<String>> _submit(
    FlowLaunchSnapshot snapshot,
    List<FlowRunInput> inputs, {
    OperationLog? lifecycleLog,
  }) async {
    if (_disposed) {
      throw StateError('任务流服务已关闭');
    }
    final flow = snapshot.flow;
    final batch = const Uuid().v4();
    final records = inputs
        .asMap()
        .entries
        .map(
          (entry) => TaskFlowExecution(
            flowId: flow.id,
            flowName: flow.name,
            status: FlowExecutionStatus.waiting,
            batchId: batch,
            batchIndex: entry.key,
            snapshot: snapshot,
            subTasks: _steps(flow, initialInputs: entry.value.childInputs),
            inputText: entry.value.ownedStoragePath ?? entry.value.text,
            initialInputs: entry.value.childInputs,
            inputDurationSec: entry.value.durationSec,
            inputMimeType: entry.value.mimeType,
            inputType: flow.inputType,
            inputFileName: entry.value.fileName,
            inputStoragePath: FlowPayload.isFileType(flow.inputType)
                ? entry.value.ownedStoragePath
                : null,
            inputManifestStoragePath: entry.value.manifestStoragePath,
            inputManifestType: entry.value.manifestType,
          ),
        )
        .toList();
    if (!await _notifier.addExecutions(records)) {
      const failure = TaskFlowPersistenceException('无法保存执行记录，尚未开始运行');
      for (final record in records) {
        _notifier.interruptExecution(record.id, error: '无法保存执行记录，请检查存储后重试');
      }
      throw failure;
    }
    final operationLog = OperationLog.start(
      OperationLogModule.taskFlow,
      OperationLogAction.schedule,
    );
    operationLog.success();
    if (_disposed) {
      lifecycleLog?.cancel();
      return records.map((e) => e.id).toList();
    }
    for (final record in records) {
      _operationLogs[record.id] = lifecycleLog ??
          OperationLog.start(
            OperationLogModule.taskFlow,
            OperationLogAction.execute,
          );
    }
    _startBatch(records.map((e) => e.id).toList());
    return records.map((e) => e.id).toList();
  }

  /// Serialize inputs within a batch; scheduler still shares its weighted
  /// budget with independently submitted batches.
  void _startBatch(List<String> ids, {Future<void>? after}) {
    var previous = after ?? Future<void>.value();
    for (final id in ids) {
      final existing = _workers[id];
      if (existing != null) {
        previous = existing;
        continue;
      }
      // A restored paused input keeps its batch position without reserving
      // scheduler resources until it resumes or is cancelled.
      if (_execution(id)?.status == FlowExecutionStatus.paused) {
        _restoredBatchPredecessors.putIfAbsent(id, () => previous);
        final barrier = _restoredBatchBarriers.putIfAbsent(
          id,
          () => Completer<void>(),
        );
        previous = previous.then((_) => barrier.future);
        continue;
      }
      final work = previous.then((_) => _runSaved(id));
      _workers[id] = work;
      previous = work;
      unawaited(
        work.whenComplete(() {
          _workers.remove(id);
          _releaseRestoredBatchBarrier(id);
        }),
      );
    }
  }

  void _releaseRestoredBatchBarrier(String id) {
    _restoredBatchPredecessors.remove(id);
    final barrier = _restoredBatchBarriers.remove(id);
    if (barrier != null && !barrier.isCompleted) barrier.complete();
  }

  Future<void> restorePendingExecutions() async {
    if (_disposed) {
      return;
    }
    await _ref.read(providerEntriesProvider.notifier).ready;
    if (_disposed) return;
    await _ref.read(assistantProvider.notifier).ready;
    if (_disposed) {
      return;
    }
    try {
      await FlowTemporaryArtifactStorage.cleanupOrphanedExecutions(
        _notifier.executions.map((execution) => execution.id),
      );
    } catch (error) {
      debugPrint('[TaskFlow] Failed to clean orphaned temporary files: $error');
    }
    final waiting = _notifier.executions
        .where(
          (e) =>
              e.status == FlowExecutionStatus.waiting ||
              e.status == FlowExecutionStatus.paused,
        )
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final batches = <String, List<TaskFlowExecution>>{};
    for (final e in waiting) {
      if (e.snapshot == null) {
        if (e.status == FlowExecutionStatus.waiting) {
          _notifier.interruptExecution(e.id, error: '旧记录没有运行快照，请选择使用最新配置重试');
        }
        continue;
      }
      batches.putIfAbsent(e.batchId ?? e.id, () => []).add(e);
    }
    if (!await _notifier.persist()) {
      throw const TaskFlowPersistenceException('无法保存恢复队列');
    }
    if (batches.isNotEmpty) {
      final operationLog = OperationLog.start(
        OperationLogModule.taskFlow,
        OperationLogAction.restore,
      );
      operationLog.success();
    }
    for (final batch in batches.values) {
      batch.sort((a, b) => a.batchIndex.compareTo(b.batchIndex));
      for (final execution in batch) {
        _operationLogs[execution.id] ??= OperationLog.start(
          OperationLogModule.taskFlow,
          OperationLogAction.execute,
        );
      }
      _startBatch(batch.map((e) => e.id).toList());
    }
  }

  /// A retry creates a new record. Legacy histories require the explicit
  /// latest-config option because their original configuration is unknown.
  Future<List<String>> retryExecution(
    String id, {
    bool useLatestConfiguration = false,
  }) async {
    final path = _execution(id)?.inputStoragePath;
    final retryLog = OperationLog.start(
      OperationLogModule.taskFlow,
      OperationLogAction.retry,
    );
    return _notifier.withInputStoragePathLock(path, () async {
      try {
        return await _retryExecution(
          id,
          useLatestConfiguration: useLatestConfiguration,
          operationLog: retryLog,
        );
      } on TaskFlowValidationException catch (error) {
        retryLog.warn(OperationLogStage.retry, error: error);
        retryLog.fail(error);
        final original = _execution(id);
        if ((original?.inputStoragePath != null ||
                original?.inputManifestStoragePath != null) &&
            error.isStorageError) {
          await _persistRetryInputFailure(original!, error);
        }
        rethrow;
      } on Object catch (error) {
        retryLog.fail(error);
        rethrow;
      }
    });
  }

  Future<void> _persistRetryInputFailure(
    TaskFlowExecution original,
    TaskFlowValidationException error,
  ) async {
    final snapshot = original.snapshot;
    final failure = TaskFlowExecution(
      flowId: original.flowId,
      flowName: original.flowName,
      status: FlowExecutionStatus.failed,
      completedAt: DateTime.now(),
      snapshot: snapshot,
      subTasks: snapshot == null ? original.subTasks : _steps(snapshot.flow),
      error: error.toString(),
      inputText: original.inputStoragePath ?? original.inputText,
      inputDurationSec: original.inputDurationSec,
      inputMimeType: original.inputMimeType,
      inputType: original.inputType,
      inputFileName: original.inputFileName,
      inputStoragePath: original.inputStoragePath,
      inputManifestStoragePath: original.inputManifestStoragePath,
      inputManifestType: original.inputManifestType,
    );
    if (!await _notifier.addExecutions([failure])) {
      throw const TaskFlowPersistenceException('无法保存失败的输入重试记录');
    }
  }

  Future<List<String>> _retryExecution(
    String id, {
    required bool useLatestConfiguration,
    required OperationLog operationLog,
  }) async {
    final e = _execution(id);
    if (e == null) {
      throw StateError('执行记录已删除');
    }
    if (!e.isTerminal) {
      throw StateError('执行仍在运行，请先暂停或取消');
    }
    if (!useLatestConfiguration &&
        e.initialInputs.isNotEmpty &&
        e.subTasks.firstOrNull?.artifactCleanupStatus !=
            FlowArtifactCleanupStatus.cleaned &&
        e.snapshot?.flow.blocks.firstOrNull?.typeKey == BlockType.catcatch) {
      final existingWorker = _workers[id];
      if (existingWorker != null) await existingWorker;
      final current = _execution(id);
      if (current == null) throw StateError('执行记录已删除');
      if (!current.isTerminal) {
        throw StateError('执行仍在运行，请先暂停或取消');
      }
      _notifier.prepareGroupedRetry(id);
      if (!await _notifier.persist()) {
        throw const TaskFlowPersistenceException('无法保存 URL 子任务重试状态');
      }
      _operationLogs[id] = operationLog;
      _startBatch([id]);
      return [id];
    }
    final inputs = [
      FlowRunInput(
        text: e.inputText,
        childInputs: e.initialInputs,
        durationSec: e.inputDurationSec,
        mimeType: e.inputMimeType,
        fileName: e.inputFileName,
        ownedStoragePath: e.inputStoragePath,
        manifestStoragePath: e.inputManifestStoragePath,
        manifestType: e.inputManifestType,
      ),
    ];
    if (useLatestConfiguration) {
      final latest = _ref
          .read(taskFlowListProvider)
          .where((f) => f.id == e.flowId)
          .firstOrNull;
      final originalType = e.inputType ?? e.snapshot?.flow.inputType;
      if (latest != null &&
          originalType != null &&
          latest.inputType != originalType) {
        throw TaskFlowValidationException(
          '初始输入类型已修改，请重新选择运行输入',
          flowId: e.flowId,
          isInputError: true,
        );
      }
      return _launchFlowMany(
        e.flowId,
        inputs,
        lifecycleLog: operationLog,
      );
    }
    final snapshot = e.snapshot;
    if (snapshot == null) {
      throw TaskFlowValidationException(
        '旧记录没有运行快照，请选择使用最新配置重试',
        flowId: e.flowId,
      );
    }
    await _validateSnapshot(snapshot, _expandedInputs(inputs));
    return _submit(snapshot, inputs, lifecycleLog: operationLog);
  }

  Future<void> _validateSnapshot(
    FlowLaunchSnapshot snapshot,
    List<FlowRunInput> inputs,
  ) async {
    await _ref.read(providerEntriesProvider.notifier).ready;
    await _ref.read(assistantProvider.notifier).ready;
    await validateTaskFlow(
      snapshot.flow,
      inputs,
      providers: snapshot.resolveProviders(_ref.read(providerEntriesProvider)),
      assistants: snapshot.resolveAssistants(_ref.read(assistantProvider)),
      fallbackChatEndpointType:
          _ref.read(chatStreamManagerProvider).adapter.endpointType,
    );
    // The test-only block runner bypasses ChatAdapter; production chat blocks
    // need a captured endpoint. The adapter has no implicit first-model
    // fallback when an assistant has no binding or usable legacy name.
    if (_ref.read(taskFlowBlockRunnerProvider) == null) {
      final selected =
          (snapshot.toMap()['chatModels'] as List? ?? []).cast<Map>();
      final blocks = snapshot.flow.blocks;
      for (var index = 0; index < blocks.length; index++) {
        final block = blocks[index];
        if (block.typeKey == BlockType.chat &&
            !selected.any((item) => item['blockId'] == block.id)) {
          throw TaskFlowValidationException(
            '助手模型未选择或不可用，请先在对话页选择模型或给助手设置默认模型',
            flowId: snapshot.flow.id,
            blockId: block.id,
            blockIndex: index,
          );
        }
      }
    }
  }

  Future<void> _readable(FlowPayload payload, String flowId) async {
    if (payload.items != null) {
      for (final item in payload.items!) {
        await _readable(item, flowId);
      }
      return;
    }
    final path = payload.fileReference;
    if (path == null) {
      return;
    }
    try {
      if (kIsWeb) {
        if ((await WebFileStore.read(path))?.isNotEmpty != true) {
          throw const FileSystemException();
        }
      } else {
        final nativeFile = File(path);
        if (WebFileStore.isTestMode && !await nativeFile.exists()) {
          if ((await WebFileStore.read(path))?.isNotEmpty != true) {
            throw const FileSystemException();
          }
        } else {
          final file = await nativeFile.open();
          try {
            if ((await file.read(1)).isEmpty) {
              throw const FileSystemException();
            }
          } finally {
            await file.close();
          }
        }
      }
    } catch (_) {
      throw TaskFlowValidationException(
        '已保存的步骤文件不存在、为空或无法读取，请重新运行',
        flowId: flowId,
      );
    }
  }

  /// Checks that a persisted checkpoint can still be inspected. Temporary
  /// outputs must retain their execution/block ownership; ordinary outputs
  /// are only read here and are never claimed or deleted by this check.
  Future<bool> checkpointArtifactIsReadable(
    String executionId,
    String blockId,
    FlowPayload payload,
  ) async {
    try {
      Future<bool> check(FlowPayload item) async {
        if (item.items != null) {
          for (final child in item.items!) {
            if (!await check(child)) return false;
          }
          return true;
        }
        final artifact = item.temporaryArtifact;
        if (artifact != null &&
            (artifact.executionId != executionId ||
                artifact.blockId != blockId ||
                artifact.reference != item.fileReference ||
                !await FlowTemporaryArtifactStorage.ownsReference(
                  executionId: executionId,
                  blockId: blockId,
                  reference: artifact.reference,
                ))) {
          return false;
        }
        await _readable(item, _execution(executionId)?.flowId ?? '');
        return true;
      }

      return await check(payload);
    } catch (_) {
      return false;
    }
  }

  Future<void> resumeExecution(String id) async {
    var current = _execution(id);
    if (current == null || !current.canResume) {
      throw StateError('此执行无法继续，请重试任务流');
    }
    final revision = _invalidateControl(id);
    await _ref.read(providerEntriesProvider.notifier).ready;
    if (_currentControl(id, revision) == null) return;
    await _ref.read(assistantProvider.notifier).ready;
    current = _currentControl(id, revision);
    if (current == null) return;
    await _reconcileTemporaryArtifacts(
      id,
      current.snapshot!.flow,
      allowPausedOrFailed: true,
    );
    current = _currentControl(id, revision);
    if (current == null) return;
    for (final step in current.subTasks) {
      if (step.outcome != FlowStepOutcome.succeeded || step.result == null) {
        break;
      }
      if (step.artifactCleanupStatus != FlowArtifactCleanupStatus.cleaned) {
        await _readable(step.result!, current.flowId);
        final stepIndex = current.subTasks.indexOf(step);
        if (_containsTemporaryArtifact(step.result!) &&
            (stepIndex >= current.snapshot!.flow.blocks.length ||
                !await _temporaryArtifactsAreReadable(
                  step.result!,
                  executionId: id,
                  blockId: current.snapshot!.flow.blocks[stepIndex].id,
                  flowId: current.flowId,
                ))) {
          throw TaskFlowValidationException(
            '已保存的步骤文件不存在、为空或无法读取，请重新运行',
            flowId: current.flowId,
          );
        }
      }
      if (_currentControl(id, revision) == null) return;
    }
    current = _currentControl(id, revision);
    if (current == null) return;
    if (_workers.containsKey(id) &&
        current.status == FlowExecutionStatus.paused) {
      // A batch future can still be waiting behind another input. Pending
      // steps must remain durable waiting records, ready for cold restoration.
      final hasActiveStep = current.subTasks.any(
        (step) =>
            step.outcome == FlowStepOutcome.running ||
            step.outcome == FlowStepOutcome.paused,
      );
      _synthesisResumeModels(current); // Fail before opening the pause gate.
      _resumePending[id] = revision;
      try {
        final activeType = _activeBlockTypes[id];
        final awaitingManualChoice = activeType == BlockType.catcatch &&
            _manualCatCatchWaits.containsValue(id);
        if ((activeType == BlockType.catcatch || activeType == BlockType.tts) &&
            !awaitingManualChoice &&
            !_scheduler.holds(id)) {
          try {
            await _scheduler.acquire(
              id,
              TaskFlowScheduler.weightFor(activeType!),
            );
          } on FlowSchedulerCancelledException {
            if (_currentControl(id, revision) == null) return;
            rethrow;
          }
          current = _currentControl(id, revision);
          if (current == null || _activeBlockTypes[id] != activeType) {
            _scheduler.release(id);
            if (current == null) return;
          }
        }
        current = _currentControl(id, revision);
        if (current == null || current.status != FlowExecutionStatus.paused) {
          return;
        }
        _notifier.setExecutionStatus(
          id,
          hasActiveStep
              ? FlowExecutionStatus.running
              : FlowExecutionStatus.waiting,
        );
        final saved = await _notifier.persist();
        current = _currentControl(id, revision);
        if (current == null) return;
        if (!saved) {
          _notifier.setExecutionStatus(
            id,
            FlowExecutionStatus.paused,
            error: '继续状态无法保存',
          );
          if (activeType == BlockType.catcatch || activeType == BlockType.tts) {
            _scheduler.release(id);
          }
          throw const TaskFlowPersistenceException('无法保存继续状态');
        }
        try {
          _resumeUnderlying(current);
        } catch (error) {
          _notifier.setExecutionStatus(
            id,
            FlowExecutionStatus.paused,
            error: error.toString(),
          );
          if (activeType == BlockType.catcatch || activeType == BlockType.tts) {
            _scheduler.release(id);
          }
          await _notifier.persist();
          rethrow;
        }
        if (_currentControl(id, revision) != null) {
          _pauseGates.remove(id)?.complete();
          _operationLogs[id]?.debug(OperationLogStage.resumed);
        }
      } finally {
        if (_resumePending[id] == revision) _resumePending.remove(id);
      }
      return;
    }
    final runningWorker = _workers[id];
    if (runningWorker != null) {
      await runningWorker;
    }
    current = _currentControl(id, revision);
    if (current == null) return;
    final snapshot = current.snapshot!;
    var prefix = 0;
    for (final step in current.subTasks) {
      if (step.outcome != FlowStepOutcome.succeeded || step.result == null) {
        break;
      }
      prefix++;
    }
    final flow = snapshot.flow;
    late final FlowPayload data;
    try {
      data = prefix == 0
          ? FlowPayload.fromValue(
              await resolveTaskFlowInputReference(
                FlowRunInput(
                  text: current.inputText,
                  mimeType: current.inputMimeType,
                  fileName: current.inputFileName,
                  ownedStoragePath: current.inputStoragePath,
                  manifestStoragePath: current.inputManifestStoragePath,
                  manifestType: current.inputManifestType,
                ),
              ),
              flow.inputType,
              mimeType: current.inputMimeType,
              fileName: current.inputFileName,
            )
          : current.subTasks[prefix - 1].result!;
      await _readable(data, current.flowId);
    } catch (_) {
      if (_currentControl(id, revision) != null) {
        _notifier.setExecutionStatus(
          id,
          FlowExecutionStatus.failed,
          error: '已保存的步骤文件不存在、为空或无法读取，请重新运行',
        );
        await _notifier.persist();
      }
      throw TaskFlowValidationException(
        '已保存的步骤文件不存在、为空或无法读取，请重新运行',
        flowId: current.flowId,
        isInputError: true,
      );
    }
    current = _currentControl(id, revision);
    if (current == null) return;
    final remaining = flow.blocks.skip(prefix).toList();
    if (remaining.isNotEmpty) {
      final resumeInputs = data.items
              ?.map(
                (item) => FlowRunInput(
                  text: item.value,
                  durationSec: current!.inputDurationSec,
                  mimeType: item.mimeType,
                  fileName: item.fileName,
                ),
              )
              .toList() ??
          [
            FlowRunInput(
              text: data.value,
              durationSec: current.inputDurationSec,
              mimeType: data.mimeType,
              fileName: data.fileName,
            ),
          ];
      await validateTaskFlow(
        flow.copyWith(inputType: data.type, blocks: remaining),
        resumeInputs,
        providers: snapshot.resolveProviders(
          _ref.read(providerEntriesProvider),
          blocks: remaining,
        ),
        assistants: snapshot.resolveAssistants(
          _ref.read(assistantProvider),
          blocks: remaining,
        ),
        fallbackChatEndpointType:
            _ref.read(chatStreamManagerProvider).adapter.endpointType,
      );
      current = _currentControl(id, revision);
      if (current == null) return;
    }
    _stopUnderlying(current, remove: true, invalidateControl: false);
    _notifier.prepareResume(id);
    final saved = await _notifier.persist();
    if (_currentControl(id, revision) == null) return;
    if (!saved) {
      _notifier.interruptExecution(id, error: '无法保存恢复状态');
      throw const TaskFlowPersistenceException('无法保存恢复状态');
    }
    final operationLog = _operationLogs[id] ??= OperationLog.start(
      OperationLogModule.taskFlow,
      OperationLogAction.execute,
    );
    operationLog.debug(OperationLogStage.resumed);
    _startBatch([id], after: _restoredBatchPredecessors.remove(id));
  }

  Future<void> pauseExecution(String id) async {
    final e = _execution(id);
    if (e == null) return;
    final revision = _invalidateControl(id);
    if (e.isTerminal) return;
    if (e.status == FlowExecutionStatus.paused) {
      // A second pause can race a resume waiting to reacquire resources.
      // Remove that reservation request so it cannot block the FIFO queue.
      if (_resumePending.containsKey(id)) _scheduler.cancel(id);
      return;
    }
    _notifier.setExecutionStatus(id, FlowExecutionStatus.paused);
    _scheduler.pause(id);
    for (final step in e.subTasks.where(
      (s) => s.outcome == FlowStepOutcome.running,
    )) {
      switch (step.subTaskType) {
        case 'catcatch':
          _ref.read(catcatchTasksProvider.notifier).pauseTask(step.subTaskId);
        case 'synthesis':
          _ref.read(taskListProvider.notifier).pauseTask(step.subTaskId);
        default:
          break; // network/convert blocks finish into a saved checkpoint
      }
    }
    final activeType = _activeBlockTypes[id];
    if (activeType == null ||
        activeType == BlockType.catcatch ||
        activeType == BlockType.tts) {
      _scheduler.release(id);
    }
    if (!await _notifier.persist()) {
      if (_currentControl(id, revision) != null) {
        _notifier.setExecutionStatus(
          id,
          FlowExecutionStatus.paused,
          error: '暂停状态无法保存，重新启动后请检查此执行',
        );
      }
      throw const TaskFlowPersistenceException('已暂停，但无法保存暂停状态');
    }
    _operationLogs[id]?.debug(OperationLogStage.paused);
  }

  Map<String, ProviderModel> _synthesisResumeModels(TaskFlowExecution e) {
    final selected = <String, ProviderModel>{};
    final snapshot = e.snapshot!;
    final blocks = snapshot.flow.blocks;
    for (var i = 0; i < e.subTasks.length; i++) {
      final step = e.subTasks[i];
      if (step.subTaskType != 'synthesis' ||
          step.subTaskId.startsWith('pending_') ||
          (step.outcome != FlowStepOutcome.paused &&
              step.outcome != FlowStepOutcome.running)) {
        continue;
      }
      final block = blocks[i];
      final providers = snapshot.resolveProviders(
        _ref.read(providerEntriesProvider),
        blocks: [block],
      );
      final model = resolveProviderModel(
        providers,
        'tts',
        block.params['modelRef'],
      );
      if (model == null) throw StateError('合成模型已删除或不可用，请使用最新配置重试');
      selected[step.id] = model;
    }
    return selected;
  }

  void _resumeUnderlying(TaskFlowExecution e) {
    final synthesis = _synthesisResumeModels(e);
    for (final step in e.subTasks.where(
      (s) =>
          !s.subTaskId.startsWith('pending_') &&
          (s.outcome == FlowStepOutcome.paused ||
              s.outcome == FlowStepOutcome.running),
    )) {
      switch (step.subTaskType) {
        case 'catcatch':
          _ref.read(catcatchTasksProvider.notifier).resumeTask(step.subTaskId);
        case 'synthesis':
          final model = synthesis[step.id]!;
          _ref.read(taskListProvider.notifier).resumeTask(
                step.subTaskId,
                providerConfig: model.config,
                modelConfig: model.model,
              );
        default:
          break;
      }
    }
  }

  Future<void> cancelExecution(String id) async {
    final e = _execution(id);
    if (e == null || e.isTerminal) {
      return;
    }
    final worker = _workers[id];
    final workerStopsOnCancellation = _stopActions.containsKey(id);
    _notifier.cancelExecution(id);
    _notifier.invalidateTemporaryChildResults(id);
    _stopUnderlying(e, remove: true);
    if (!await _notifier.persist()) {
      _notifier.setExecutionStatus(
        id,
        FlowExecutionStatus.cancelled,
        error: '取消状态无法保存，重新启动后请再次取消',
      );
      throw const TaskFlowPersistenceException('已取消，但无法保存取消状态，重新启动后请检查此执行');
    }
    _operationLogs.remove(id)?.cancel();
    await _cleanupCancelledArtifacts(
      id,
      worker,
      waitForWorker: workerStopsOnCancellation,
    );
  }

  Future<void> cancelBatch(String batchId) async {
    final records = _notifier.executions
        .where((e) => e.batchId == batchId && !e.isTerminal)
        .toList();
    final workers = {
      for (final execution in records)
        execution.id: (
          _workers[execution.id],
          _stopActions.containsKey(execution.id),
        ),
    };
    for (final e in records) {
      _notifier.cancelExecution(e.id);
      _notifier.invalidateTemporaryChildResults(e.id);
      _stopUnderlying(e, remove: true);
    }
    if (!await _notifier.persist()) {
      for (final e in records) {
        _notifier.setExecutionStatus(
          e.id,
          FlowExecutionStatus.cancelled,
          error: '批次取消状态无法保存，重新启动后请再次取消',
        );
      }
      throw const TaskFlowPersistenceException('批次已取消，但无法保存取消状态，重新启动后请检查队列');
    }
    for (final execution in records) {
      _operationLogs.remove(execution.id)?.cancel();
    }
    for (final execution in records) {
      final (worker, waitForWorker) = workers[execution.id]!;
      await _cleanupCancelledArtifacts(
        execution.id,
        worker,
        waitForWorker: waitForWorker,
      );
    }
  }

  Future<void> _cleanupCancelledArtifacts(
    String executionId,
    Future<void>? worker, {
    required bool waitForWorker,
  }) async {
    if (worker != null && waitForWorker) {
      try {
        await worker;
      } catch (error) {
        debugPrint(
            '[TaskFlow] Cancelled worker failed to stop cleanly: $error');
      }
    }
    await FlowTemporaryArtifactStorage.deleteExecution(executionId);
    if (worker == null || waitForWorker) return;

    // Injected or otherwise non-cancellable runners can remain pending after
    // the execution is cancelled. Delete now, then remove any late temporary
    // output again if that worker eventually unwinds.
    unawaited(
      worker.whenComplete(() async {
        try {
          await FlowTemporaryArtifactStorage.deleteExecution(executionId);
        } catch (error) {
          debugPrint(
            '[TaskFlow] Failed to clean late cancelled artifacts: $error',
          );
        }
      }).catchError((Object error) {
        debugPrint('[TaskFlow] Cancelled worker ended with an error: $error');
      }),
    );
  }

  void _stopUnderlying(
    TaskFlowExecution e, {
    required bool remove,
    bool invalidateControl = true,
  }) {
    if (invalidateControl) _invalidateControl(e.id);
    cancelActiveRequest(e.id);
    _scheduler.cancel(e.id);
    _scheduler.release(e.id);
    _manualCatCatchWaits.removeWhere((_, executionId) => executionId == e.id);
    _resumePending.remove(e.id);
    _pauseGates.remove(e.id)?.complete();
    if (invalidateControl && !_workers.containsKey(e.id)) {
      _releaseRestoredBatchBarrier(e.id);
    }
    _stopActions.remove(e.id)?.call(e);
  }

  Future<void> _waitUnpaused(String id) async {
    while (_live(id) &&
        (_execution(id)?.status == FlowExecutionStatus.paused ||
            _resumePending.containsKey(id))) {
      final gate = _pauseGates.putIfAbsent(id, () => Completer<void>());
      await gate.future;
    }
  }

  Future<bool> _ensureBlockSlot(
    String id,
    TaskFlowScheduler scheduler,
    int weight,
  ) async {
    while (_live(id)) {
      await _waitUnpaused(id);
      if (!_live(id)) return false;
      if (!scheduler.holds(id)) {
        try {
          await scheduler.acquire(id, weight);
        } on FlowSchedulerPausedException {
          continue;
        }
      }
      if (_execution(id)?.status == FlowExecutionStatus.paused ||
          _resumePending.containsKey(id)) {
        scheduler.release(id);
        continue;
      }
      return _live(id);
    }
    return false;
  }

  Future<void> _reconcileTemporaryArtifacts(
    String executionId,
    TaskFlowDefinition flow, {
    bool allowPausedOrFailed = false,
  }) async {
    final initial = _execution(executionId);
    if (initial == null) return;
    for (var index = 0;
        index + 1 < flow.blocks.length && index + 1 < initial.subTasks.length;
        index++) {
      final execution = _execution(executionId);
      if (execution == null) return;
      final canClean = allowPausedOrFailed ||
          execution.status == FlowExecutionStatus.running ||
          execution.status == FlowExecutionStatus.waiting;
      if (!canClean) return;
      final previous = execution.subTasks[index];
      final next = execution.subTasks[index + 1];
      if (previous.outcome != FlowStepOutcome.succeeded ||
          !_containsTemporaryArtifact(previous.result) ||
          next.outcome != FlowStepOutcome.succeeded ||
          next.result == null) {
        continue;
      }
      await _cleanupTemporaryArtifact(
        executionId,
        flow.blocks[index].id,
        previous,
        allowPausedOrFailed: allowPausedOrFailed,
      );
    }
  }

  bool _containsTemporaryArtifact(FlowPayload? payload) =>
      payload?.temporaryArtifact != null ||
      (payload?.items?.any((item) => item.temporaryArtifact != null) ?? false);

  Future<bool> _temporaryArtifactsAreReadable(
    FlowPayload payload, {
    required String executionId,
    required String blockId,
    required String flowId,
  }) async {
    if (payload.items != null) {
      for (final item in payload.items!) {
        if (!await _temporaryArtifactsAreReadable(
          item,
          executionId: executionId,
          blockId: blockId,
          flowId: flowId,
        )) {
          return false;
        }
      }
      return true;
    }
    final artifact = payload.temporaryArtifact;
    if (artifact == null ||
        artifact.executionId != executionId ||
        artifact.blockId != blockId ||
        artifact.reference != payload.fileReference) {
      return false;
    }
    try {
      if (!await FlowTemporaryArtifactStorage.ownsReference(
        executionId: executionId,
        blockId: blockId,
        reference: artifact.reference,
      )) {
        return false;
      }
      await _readable(payload, flowId);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _cleanupTemporaryArtifact(
    String executionId,
    String expectedBlockId,
    FlowSubTask step, {
    bool allowPausedOrFailed = false,
  }) async {
    final controlRevision = _controlRevisions[executionId];
    bool mayDelete(TaskFlowExecution? execution) {
      if (execution == null ||
          execution.status == FlowExecutionStatus.completed ||
          execution.status == FlowExecutionStatus.cancelled) {
        return false;
      }
      return allowPausedOrFailed ||
          execution.status == FlowExecutionStatus.running ||
          execution.status == FlowExecutionStatus.waiting;
    }

    final result = step.result;
    final artifacts = [
      if (result?.temporaryArtifact != null) result!.temporaryArtifact!,
      ...?result?.items
          ?.map((item) => item.temporaryArtifact)
          .whereType<FlowTemporaryArtifact>(),
    ];
    if (artifacts.isEmpty ||
        artifacts.any(
          (artifact) =>
              artifact.executionId != executionId ||
              artifact.blockId != expectedBlockId ||
              !((result?.items ?? [result!]).any(
                (item) => item.fileReference == artifact.reference,
              )),
        )) {
      throw const TaskFlowPersistenceException('临时步骤文件的所有权无法验证，已保留文件');
    }
    if (step.artifactCleanupStatus == FlowArtifactCleanupStatus.cleaned) return;

    if (step.artifactCleanupStatus != FlowArtifactCleanupStatus.pending &&
        !await _notifier.setArtifactCleanupStatus(
          executionId,
          step.id,
          FlowArtifactCleanupStatus.pending,
        )) {
      throw const TaskFlowPersistenceException('无法保存临时文件清理状态');
    }

    if (_controlRevisions[executionId] != controlRevision ||
        !mayDelete(_execution(executionId))) {
      return;
    }

    if (!await _clearTemporaryTaskFileReference(step)) {
      throw const TaskFlowPersistenceException('无法保存临时文件引用清理状态，原文件已保留');
    }
    if (_controlRevisions[executionId] != controlRevision ||
        !mayDelete(_execution(executionId))) {
      return;
    }
    bool mayDeleteNow() =>
        _controlRevisions[executionId] == controlRevision &&
        mayDelete(_execution(executionId));

    for (final artifact in artifacts) {
      if (!await FlowTemporaryArtifactStorage.deleteArtifact(
        artifact,
        shouldDelete: mayDeleteNow,
      )) {
        if (!mayDeleteNow()) return;
        throw const TaskFlowPersistenceException('临时步骤文件的存储位置无法验证，已保留文件');
      }
    }
    if (!await _notifier.setArtifactCleanupStatus(
      executionId,
      step.id,
      FlowArtifactCleanupStatus.cleaned,
    )) {
      throw const TaskFlowPersistenceException('无法保存临时文件已清理状态');
    }
  }

  Future<FlowPayload> _executeInitialCatCatchCollection({
    required String executionId,
    required TaskFlowBlock block,
    required FlowSubTask step,
    required TaskFlowExecutionNotifier notifier,
    required CatCatchNotifier catcatchNotifier,
    required ProviderEntriesState providerEntries,
    required IOType? nextInputType,
    required bool temporaryOutput,
    required List<FlowRunInput> inputs,
  }) async {
    final def = block.getDefinition()!;
    final outputs = <FlowPayload>[];
    final errors = <String>[];
    _stopActions[executionId] = (execution) {
      if (!catcatchNotifier.mounted) return;
      final activeStep = execution.subTasks
          .where((candidate) => candidate.id == step.id)
          .firstOrNull;
      final taskIds = {
        activeStep?.subTaskId,
        ...?activeStep?.childOperations
            .map((child) => child.taskId)
            .whereType<String>(),
      }..removeWhere(
          (taskId) => taskId == null || taskId.startsWith('pending_'));
      for (final taskId in taskIds.whereType<String>()) {
        catcatchNotifier.removeTask(taskId);
      }
    };
    for (var index = 0; index < inputs.length; index++) {
      await _waitUnpaused(executionId);
      if (!_live(executionId)) {
        throw BlockExecutionException(
          '任务流已删除或已停止',
          blockType: def.typeKey.name,
          blockTitle: def.label,
        );
      }
      final input = inputs[index];
      final sourceIndex = input.sourceIndex ?? index;
      var saved = _execution(executionId)!
          .subTasks
          .firstWhere((candidate) => candidate.id == step.id)
          .childOperations
          .where((child) => child.sourceIndex == sourceIndex)
          .firstOrNull;
      if (saved?.outcome == FlowStepOutcome.succeeded &&
          saved!.result != null) {
        var reusable = true;
        try {
          await _readable(
            saved.result!,
            notifier.execution(executionId)?.flowId ?? '',
          );
          if (temporaryOutput) {
            reusable = await _temporaryArtifactsAreReadable(
              saved.result!,
              executionId: executionId,
              blockId: block.id,
              flowId: notifier.execution(executionId)?.flowId ?? '',
            );
          }
        } catch (_) {
          reusable = false;
        }
        if (reusable) {
          outputs.add(saved.result!);
          continue;
        }
        saved = saved.copyWith(
          outcome: FlowStepOutcome.pending,
          clearResult: true,
          clearError: true,
        );
        if (!await notifier.updateChildOperation(
          executionId,
          step.id,
          saved,
        )) {
          throw const TaskFlowPersistenceException(
            '无法保存失效 URL 子任务的重试状态',
          );
        }
      }
      if (saved?.taskId != null) {
        // A previous process may have left this child running after its
        // checkpoint was interrupted. Clear that task before retrying the URL.
        catcatchNotifier.removeTask(saved!.taskId!);
      }
      try {
        final result = await _executeBlockInner(
          def,
          block,
          FlowPayload.text(input.text),
          executionId,
          notifier,
          flowSubTask: step,
          catcatchNotifier: catcatchNotifier,
          bgNotifier: _ref.read(backgroundTasksProvider.notifier),
          taskListNotifier: _ref.read(taskListProvider.notifier),
          providerEntries: providerEntries,
          inputDurationSec:
              input.hasDurationSecOverride ? 0 : input.durationSec,
          catCatchDurationOverride: input.hasDurationSecOverride
              ? input.durationSec
              : input.durationSec > 0
                  ? input.durationSec
                  : null,
          nextInputType: nextInputType,
          temporaryOutput: temporaryOutput,
          onCatCatchTaskCreated: (taskId) async {
            final current = _execution(executionId)!
                .subTasks
                .firstWhere((candidate) => candidate.id == step.id)
                .childOperations
                .where((child) => child.sourceIndex == sourceIndex)
                .firstOrNull;
            final operation = (current ??
                    FlowChildOperation(
                      sourceIndex: sourceIndex,
                      input: input.text,
                      durationSec: input.durationSec,
                    ))
                .copyWith(
              taskId: taskId,
              outcome: FlowStepOutcome.running,
              clearError: true,
            );
            if (!await notifier.updateChildOperation(
              executionId,
              step.id,
              operation,
            )) {
              throw const TaskFlowPersistenceException('无法保存 URL 子任务标识');
            }
          },
        );
        var savedResult = result;
        if (temporaryOutput) {
          final reference = result.fileReference;
          if (reference == null ||
              !await FlowTemporaryArtifactStorage.ownsReference(
                executionId: executionId,
                blockId: block.id,
                reference: reference,
              )) {
            throw BlockExecutionException(
              '临时文件未写入任务流专属存储',
              blockType: def.typeKey.name,
              blockTitle: def.label,
            );
          }
          savedResult = result.withTemporaryArtifact(
            FlowTemporaryArtifact(
              executionId: executionId,
              blockId: block.id,
              reference: reference,
            ),
          );
        }
        final current = _execution(executionId)!
            .subTasks
            .firstWhere((candidate) => candidate.id == step.id)
            .childOperations
            .where((child) => child.sourceIndex == sourceIndex)
            .firstOrNull;
        final operation = (current ??
                FlowChildOperation(
                  sourceIndex: sourceIndex,
                  input: input.text,
                  durationSec: input.durationSec,
                ))
            .copyWith(
          outcome: FlowStepOutcome.succeeded,
          result: savedResult,
          clearError: true,
        );
        if (!await notifier.updateChildOperation(
          executionId,
          step.id,
          operation,
        )) {
          throw const TaskFlowPersistenceException('无法保存 URL 子任务结果');
        }
        outputs.add(savedResult);
      } catch (error) {
        if (error is TaskFlowPersistenceException) rethrow;
        final current = _execution(executionId);
        if (current == null || current.isTerminal) rethrow;
        if (current.status == FlowExecutionStatus.paused) {
          await _waitUnpaused(executionId);
          if (!_live(executionId)) rethrow;
          // Registration can lose its final active-state check to a pause.
          // No child task was started, so retry this same URL after resume.
          index--;
          continue;
        }
        final child = current.subTasks
            .firstWhere((candidate) => candidate.id == step.id)
            .childOperations
            .where((entry) => entry.sourceIndex == sourceIndex)
            .firstOrNull;
        final operation = (child ??
                FlowChildOperation(
                  sourceIndex: sourceIndex,
                  input: input.text,
                  durationSec: input.durationSec,
                ))
            .copyWith(
          outcome: FlowStepOutcome.failed,
          error: error.toString(),
        );
        if (!await notifier.updateChildOperation(
          executionId,
          step.id,
          operation,
        )) {
          throw const TaskFlowPersistenceException('无法保存 URL 子任务失败状态');
        }
        errors.add('第 ${sourceIndex + 1} 个链接：$error');
      }
    }
    if (errors.isNotEmpty) {
      throw BlockExecutionException(
        errors.join('\n'),
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    if (outputs.length != inputs.length || outputs.isEmpty) {
      throw BlockExecutionException(
        'URL 子任务结果不完整，未执行后续步骤',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    return FlowPayload.collection(outputs, type: outputs.first.type);
  }

  List<FlowRunInput> _parseMiddleCatCatchInputs(
    String value,
    BlockTypeDefinition def,
  ) {
    final inputs = <FlowRunInput>[];
    final lines = value.split(RegExp(r'\r\n|\n|\r'));
    BlockExecutionException invalid(int line, String reason) =>
        BlockExecutionException(
          '第 $line 行：$reason',
          blockType: def.typeKey.name,
          blockTitle: def.label,
        );

    for (var index = 0; index < lines.length; index++) {
      final rawLine = lines[index];
      if (rawLine.trim().isEmpty) continue;
      // Trim surrounding spaces while preserving tab delimiters so an empty
      // duration column remains invalid instead of collapsing into a URL.
      final line = rawLine.replaceAll(RegExp(r'^ +| +$'), '');
      final columns = line.split('\t');
      if (columns.length > 2) {
        throw invalid(index + 1, '每行只能包含 URL 和可选的 durationSec');
      }
      final url = columns.first;
      if (url.isEmpty || RegExp(r'\s').hasMatch(url)) {
        throw invalid(index + 1, '请输入有效的 HTTP 或 HTTPS URL');
      }
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !const {'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
          uri.host.isEmpty) {
        throw invalid(index + 1, '请输入包含主机名的 HTTP 或 HTTPS URL');
      }

      var durationSec = 0;
      if (columns.length == 2) {
        final match = RegExp(r'^durationSec=(\d+)$').firstMatch(columns[1]);
        if (match == null) {
          throw invalid(index + 1, '时长格式应为 durationSec=非负整数');
        }
        final parsed = int.tryParse(match.group(1)!);
        if (parsed == null) {
          throw invalid(index + 1, '时长必须是非负整数');
        }
        durationSec = parsed;
      }
      inputs.add(
        FlowRunInput(
          text: url,
          durationSec: durationSec,
          hasDurationSecOverride: columns.length == 2,
          sourceIndex: index,
        ),
      );
    }
    if (inputs.isEmpty) throw invalid(1, '未提供 URL');
    return inputs;
  }

  Future<bool> _clearTemporaryTaskFileReference(FlowSubTask step) async {
    for (final taskId in step.temporaryFileReferenceTaskIdsToClear) {
      final cleared = switch (step.subTaskType) {
        'catcatch' => await _ref
            .read(catcatchTasksProvider.notifier)
            .clearDownloadedFilePath(taskId),
        'synthesis' => await _ref
            .read(taskListProvider.notifier)
            .clearDownloadedFilePath(taskId),
        _ => await _ref
            .read(backgroundTasksProvider.notifier)
            .clearDownloadedFilePath(taskId),
      };
      if (!cleared) return false;
    }
    return true;
  }

  Future<void> _runSaved(String id) async {
    if (!_live(id)) {
      _operationLogs.remove(id)?.cancel();
      return;
    }
    final original = _execution(id)!;
    final snapshot = original.snapshot;
    if (snapshot == null) {
      _operationLogs.remove(id)?.fail(StateError('missing flow snapshot'));
      return;
    }
    final operationLog = _operationLogs[id] ??= OperationLog.start(
      OperationLogModule.taskFlow,
      OperationLogAction.execute,
    );
    final TaskFlowDefinition flow;
    try {
      flow = snapshot.flow;
    } catch (error) {
      _notifier.interruptExecution(id, error: '运行快照无法读取，请使用最新配置重试');
      _operationLogs.remove(id);
      operationLog.fail(error);
      await _notifier.persist();
      return;
    }
    late FlowPayload current;
    final scheduler = _ref.read(taskFlowSchedulerProvider);
    String? activeStepId;
    try {
      current = FlowPayload.fromValue(
        original.inputText,
        flow.inputType,
        mimeType: original.inputMimeType,
        fileName: original.inputFileName,
      );
      await _reconcileTemporaryArtifacts(id, flow);
      if (!_live(id)) {
        operationLog.cancel();
        return;
      }
      for (var i = 0; i < flow.blocks.length; i++) {
        await _waitUnpaused(id);
        if (!_live(id)) {
          operationLog.cancel();
          return;
        }
        final step = _execution(id)!.subTasks[i];
        if (step.outcome == FlowStepOutcome.succeeded && step.result != null) {
          if (step.artifactCleanupStatus != FlowArtifactCleanupStatus.cleaned) {
            await _readable(step.result!, flow.id);
          }
          current = step.result!;
          continue;
        }
        if (i == 0) {
          current = FlowPayload.fromValue(
            await resolveTaskFlowInputReference(
              FlowRunInput(
                text: original.inputText,
                mimeType: original.inputMimeType,
                fileName: original.inputFileName,
                ownedStoragePath: original.inputStoragePath,
                manifestStoragePath: original.inputManifestStoragePath,
                manifestType: original.inputManifestType,
              ),
            ),
            flow.inputType,
            mimeType: original.inputMimeType,
            fileName: original.inputFileName,
          );
          await _readable(current, flow.id);
        }
        activeStepId = step.id;
        final block = flow.blocks[i];
        final def = block.getDefinition();
        if (def == null) {
          throw BlockExecutionException('未知功能块类型');
        }
        _notifier.setExecutionStatus(id, FlowExecutionStatus.waiting);
        _notifier.setExecutionQueued(id, true);
        final weight = TaskFlowScheduler.weightFor(def.typeKey);
        if (!await _ensureBlockSlot(id, scheduler, weight)) {
          operationLog.cancel();
          return;
        }
        _notifier.setExecutionStatus(id, FlowExecutionStatus.running);
        _notifier.updateSubTaskStatus(id, step.id, TaskStatus.running);
        if (!await _notifier.persist()) {
          throw const TaskFlowPersistenceException('无法保存步骤启动状态');
        }
        if (!await _ensureBlockSlot(id, scheduler, weight)) {
          operationLog.cancel();
          return;
        }
        final runner = _ref.read(taskFlowBlockRunnerProvider);
        final temporaryOutput = isFlowBlockTemporary(flow.blocks, i);
        final FlowPayload result;
        _activeBlockTypes[id] = def.typeKey;
        try {
          if (i == 0 &&
              original.initialInputs.isNotEmpty &&
              block.typeKey == BlockType.catcatch &&
              runner == null) {
            try {
              result = await _executeInitialCatCatchCollection(
                executionId: id,
                block: block,
                step: step,
                notifier: _notifier,
                catcatchNotifier: _ref.read(catcatchTasksProvider.notifier),
                providerEntries: snapshot.resolveProviders(
                  _ref.read(providerEntriesProvider),
                  blocks: [block],
                ),
                nextInputType: i + 1 < flow.blocks.length
                    ? flow.blocks[i + 1].getDefinition()?.inputType
                    : null,
                temporaryOutput: temporaryOutput,
                inputs: original.initialInputs,
              );
            } finally {
              _stopActions.remove(id);
            }
          } else if (runner != null) {
            result = await runner(block, current, id, step);
          } else if (block.typeKey == BlockType.catcatch &&
              i > 0 &&
              current.type == IOType.text) {
            try {
              result = await _executeInitialCatCatchCollection(
                executionId: id,
                block: block,
                step: step,
                notifier: _notifier,
                catcatchNotifier: _ref.read(catcatchTasksProvider.notifier),
                providerEntries: snapshot.resolveProviders(
                  _ref.read(providerEntriesProvider),
                  blocks: [block],
                ),
                nextInputType: i + 1 < flow.blocks.length
                    ? flow.blocks[i + 1].getDefinition()?.inputType
                    : null,
                temporaryOutput: temporaryOutput,
                inputs: _parseMiddleCatCatchInputs(current.text, def),
              );
            } finally {
              _stopActions.remove(id);
            }
          } else {
            result = await _executeBlock(
              def,
              block,
              current,
              id,
              _notifier,
              flowSubTask: step,
              catcatchNotifier: _ref.read(catcatchTasksProvider.notifier),
              bgNotifier: _ref.read(backgroundTasksProvider.notifier),
              taskListNotifier: _ref.read(taskListProvider.notifier),
              providerEntries: snapshot.resolveProviders(
                _ref.read(providerEntriesProvider),
                blocks: [block],
              ),
              inputDurationSec: original.inputDurationSec,
              nextInputType: i + 1 < flow.blocks.length
                  ? flow.blocks[i + 1].getDefinition()?.inputType
                  : null,
              temporaryOutput: temporaryOutput,
            );
          }
        } finally {
          _activeBlockTypes.remove(id);
          _manualCatCatchWaits.removeWhere(
            (_, executionId) => executionId == id,
          );
          scheduler.release(id);
        }
        if (!_live(id)) {
          operationLog.cancel();
          return;
        }
        var savedResult = result;
        if (temporaryOutput) {
          if (result.isCollection) {
            final items = <FlowPayload>[];
            for (final item in result.items!) {
              final reference = item.fileReference;
              if (reference == null ||
                  !await FlowTemporaryArtifactStorage.ownsReference(
                    executionId: id,
                    blockId: block.id,
                    reference: reference,
                  )) {
                throw BlockExecutionException(
                  '临时文件未写入任务流专属存储',
                  blockType: def.typeKey.name,
                  blockTitle: def.label,
                );
              }
              items.add(
                item.withTemporaryArtifact(
                  FlowTemporaryArtifact(
                    executionId: id,
                    blockId: block.id,
                    reference: reference,
                  ),
                ),
              );
            }
            savedResult = FlowPayload.collection(items, type: result.type);
          } else {
            final reference = result.fileReference;
            if (reference == null ||
                !await FlowTemporaryArtifactStorage.ownsReference(
                  executionId: id,
                  blockId: block.id,
                  reference: reference,
                )) {
              throw BlockExecutionException(
                '临时文件未写入任务流专属存储',
                blockType: def.typeKey.name,
                blockTitle: def.label,
              );
            }
            savedResult = result.withTemporaryArtifact(
              FlowTemporaryArtifact(
                executionId: id,
                blockId: block.id,
                reference: reference,
              ),
            );
          }
        }
        if (!await _notifier.saveStepResult(id, step.id, savedResult)) {
          throw const TaskFlowPersistenceException('无法保存步骤结果，后续步骤尚未运行');
        }
        current = savedResult;
        if (_execution(id)?.status == FlowExecutionStatus.running) {
          await _reconcileTemporaryArtifacts(id, flow);
        }
      }
      await _waitUnpaused(id);
      if (!_live(id)) {
        operationLog.cancel();
        return;
      }
      _notifier.completeExecution(id);
      if (!await _notifier.persist() && !_disposed && _execution(id) != null) {
        _notifier.setExecutionStatus(
          id,
          FlowExecutionStatus.interrupted,
          error: '步骤已完成，但无法保存完成状态，请检查存储后继续',
        );
        operationLog.fail(
          const TaskFlowPersistenceException('无法保存完成状态'),
        );
      } else {
        operationLog.success();
      }
    } on FlowSchedulerCancelledException {
      operationLog.cancel();
      return;
    } catch (error) {
      if (!_live(id)) {
        operationLog.cancel();
        return;
      }
      if (error is TaskFlowPersistenceException) {
        _notifier.interruptExecution(id, error: error.toString());
      } else {
        if (activeStepId != null) {
          _notifier.updateSubTaskStatus(id, activeStepId, TaskStatus.failed);
        }
        _notifier.failExecution(id, error: error.toString());
      }
      await _notifier.persist();
      operationLog.fail(error);
    } finally {
      if (identical(_operationLogs[id], operationLog)) {
        _operationLogs.remove(id);
      }
      scheduler.release(id);
    }
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    final records = _notifier.mounted
        ? _notifier.executions.where((e) => _workers.containsKey(e.id)).toList()
        : <TaskFlowExecution>[];
    _disposed = true;
    _resumePending.clear();
    for (final operationLog in _operationLogs.values) {
      operationLog.cancel();
    }
    _operationLogs.clear();
    _restoredBatchPredecessors.clear();
    for (final barrier in _restoredBatchBarriers.values) {
      if (!barrier.isCompleted) barrier.complete();
    }
    _restoredBatchBarriers.clear();
    _manualCatCatchWaits.clear();
    for (final token in _activeRequestCancelTokens.values) {
      if (!token.isCancelled) token.cancel();
    }
    _activeRequestCancelTokens.clear();
    for (final e in records) {
      _scheduler.cancel(e.id);
      _scheduler.release(e.id);
      _pauseGates.remove(e.id)?.complete();
    }
    // Riverpod lifecycle callbacks cannot mutate other providers. Captured
    // notifiers allow cleanup after the callback, without using a dead Ref.
    scheduleMicrotask(() {
      for (final e in records) {
        _stopActions[e.id]?.call(e);
      }
      _stopActions.clear();
      if (!_notifier.mounted) {
        return;
      }
      for (final e in records) {
        if (e.status == FlowExecutionStatus.running) {
          _notifier.interruptExecution(e.id, error: '执行中断，可从已保存的步骤继续');
        }
      }
    });
  }

  Future<FlowPayload> _executeBlock(
    BlockTypeDefinition def,
    TaskFlowBlock block,
    FlowPayload input,
    String execId,
    TaskFlowExecutionNotifier execNotifier, {
    required FlowSubTask flowSubTask,
    required CatCatchNotifier catcatchNotifier,
    required BackgroundTaskNotifier bgNotifier,
    required TaskListNotifier taskListNotifier,
    required ProviderEntriesState providerEntries,
    int inputDurationSec = 0,
    IOType? nextInputType,
    bool temporaryOutput = false,
  }) async {
    final manager = def.typeKey == BlockType.chat
        ? _ref.read(chatStreamManagerProvider)
        : null;
    _stopActions[execId] = (e) {
      final activeStep =
          e.subTasks.where((s) => s.id == flowSubTask.id).firstOrNull;
      final realId = activeStep?.subTaskId ?? flowSubTask.subTaskId;
      if (realId.startsWith('pending_')) {
        if (flowSubTask.subTaskType != 'catcatch') return;
      }
      switch (flowSubTask.subTaskType) {
        case 'catcatch':
          if (catcatchNotifier.mounted) {
            final ids = {
              realId,
              ...?activeStep?.childOperations
                  .map((child) => child.taskId)
                  .whereType<String>(),
            }..removeWhere((id) => id.startsWith('pending_'));
            for (final taskId in ids) {
              catcatchNotifier.removeTask(taskId);
            }
          }
        case 'synthesis':
          if (taskListNotifier.mounted) taskListNotifier.removeTask(realId);
        default:
          manager?.cancel('flow_${execId}_${flowSubTask.id}');
          if (bgNotifier.mounted) bgNotifier.removeTask(realId);
      }
    };
    // A fresh per-execution cancel token for this block, exposed via
    // cancelActiveRequest(execId) so deleting THIS flow aborts its
    // in-flight ASR/OCR request promptly (other flows are unaffected).
    _activeRequestCancelTokens[execId] = CancelToken();
    final scheduler = _ref.read(taskFlowSchedulerProvider);
    try {
      return await _executeBlockInner(
        def,
        block,
        input,
        execId,
        execNotifier,
        flowSubTask: flowSubTask,
        catcatchNotifier: catcatchNotifier,
        bgNotifier: bgNotifier,
        taskListNotifier: taskListNotifier,
        providerEntries: providerEntries,
        inputDurationSec: inputDurationSec,
        nextInputType: nextInputType,
        temporaryOutput: temporaryOutput,
      );
    } finally {
      _activeRequestCancelTokens.remove(execId);
      _stopActions.remove(execId);
      scheduler.release(execId);
    }
  }

  Future<FlowPayload> _executeBlockInner(
    BlockTypeDefinition def,
    TaskFlowBlock block,
    FlowPayload input,
    String execId,
    TaskFlowExecutionNotifier execNotifier, {
    required FlowSubTask flowSubTask,
    required CatCatchNotifier catcatchNotifier,
    required BackgroundTaskNotifier bgNotifier,
    required TaskListNotifier taskListNotifier,
    required ProviderEntriesState providerEntries,
    int inputDurationSec = 0,
    int? catCatchDurationOverride,
    IOType? nextInputType,
    bool temporaryOutput = false,
    Future<void> Function(String taskId)? onCatCatchTaskCreated,
  }) async {
    final collectionItems = input.items;
    if (collectionItems != null) {
      if (collectionItems.isEmpty) {
        throw BlockExecutionException(
          '上一步没有可处理的集合结果',
          blockType: def.typeKey.name,
          blockTitle: def.label,
        );
      }
      for (var index = 0; index < collectionItems.length; index++) {
        final item = collectionItems[index];
        if (!def.acceptsInput(item.type)) {
          throw BlockExecutionException(
            '第 ${index + 1} 项输出为${item.type.label}，「${def.label}」不支持此输入类型',
            blockType: def.typeKey.name,
            blockTitle: def.label,
          );
        }
      }
      // Chat receives one ordered collection and makes one assistant call.
      // Other compatible blocks map over each item and persist item results,
      // so retry can reuse successes and rerun only failed items.
      if (def.typeKey != BlockType.chat) {
        final outputs = <FlowPayload>[];
        final errors = <String>[];
        for (var index = 0; index < collectionItems.length; index++) {
          final child = collectionItems[index];
          final existing = _execution(execId)
              ?.subTasks
              .where((step) => step.id == flowSubTask.id)
              .firstOrNull
              ?.childOperations
              .where((operation) => operation.sourceIndex == index)
              .firstOrNull;
          if (existing?.outcome == FlowStepOutcome.succeeded &&
              existing?.result != null) {
            outputs.add(existing!.result!);
            continue;
          }

          final operation = FlowChildOperation(
            sourceIndex: index,
            input: child.value,
            durationSec: 0,
            taskId: existing?.taskId,
            outcome: FlowStepOutcome.running,
          );
          if (!await execNotifier.updateChildOperation(
            execId,
            flowSubTask.id,
            operation,
          )) {
            throw const TaskFlowPersistenceException('无法保存集合子项启动状态');
          }
          execNotifier.updateSubTaskStatus(
            execId,
            flowSubTask.id,
            TaskStatus.running,
          );

          try {
            var output = await _executeBlockInner(
              def,
              block,
              child,
              execId,
              execNotifier,
              flowSubTask: flowSubTask,
              catcatchNotifier: catcatchNotifier,
              bgNotifier: bgNotifier,
              taskListNotifier: taskListNotifier,
              providerEntries: providerEntries,
              inputDurationSec: inputDurationSec,
              nextInputType: nextInputType,
              temporaryOutput: temporaryOutput,
            );
            if (temporaryOutput && output.fileReference != null) {
              if (!await FlowTemporaryArtifactStorage.ownsReference(
                executionId: execId,
                blockId: block.id,
                reference: output.fileReference!,
              )) {
                throw BlockExecutionException(
                  '集合第 ${index + 1} 项临时文件未写入任务流专属存储',
                  blockType: def.typeKey.name,
                  blockTitle: def.label,
                );
              }
              output = output.withTemporaryArtifact(
                FlowTemporaryArtifact(
                  executionId: execId,
                  blockId: block.id,
                  reference: output.fileReference!,
                ),
              );
            }
            outputs.add(output);
            final liveStep = _execution(execId)
                ?.subTasks
                .where((step) => step.id == flowSubTask.id)
                .firstOrNull;
            final succeeded = operation.copyWith(
              taskId: liveStep?.subTaskId,
              outcome: FlowStepOutcome.succeeded,
              result: output,
              clearError: true,
            );
            if (!await execNotifier.updateChildOperation(
              execId,
              flowSubTask.id,
              succeeded,
            )) {
              throw const TaskFlowPersistenceException('无法保存集合子项结果');
            }
          } catch (error) {
            if (error is TaskFlowPersistenceException ||
                error is FlowSchedulerCancelledException) {
              rethrow;
            }
            final liveStep = _execution(execId)
                ?.subTasks
                .where((step) => step.id == flowSubTask.id)
                .firstOrNull;
            final failed = operation.copyWith(
              taskId: liveStep?.subTaskId,
              outcome: FlowStepOutcome.failed,
              error: error.toString(),
              clearResult: true,
            );
            if (!await execNotifier.updateChildOperation(
              execId,
              flowSubTask.id,
              failed,
            )) {
              throw const TaskFlowPersistenceException('无法保存集合子项失败状态');
            }
            errors.add('第 ${index + 1} 项：$error');
          }
        }
        if (errors.isNotEmpty) {
          throw BlockExecutionException(
            errors.join('\n'),
            blockType: def.typeKey.name,
            blockTitle: def.label,
          );
        }
        return FlowPayload.collection(
          outputs,
          type: outputs.map((item) => item.type).toSet().length == 1
              ? outputs.first.type
              : IOType.any,
        );
      }
    } else if (!def.acceptsInput(input.type)) {
      execNotifier.updateSubTaskStatus(
        execId,
        flowSubTask.id,
        TaskStatus.failed,
      );
      throw BlockExecutionException(
        '上一步实际输出为${input.type.label}，「${def.label}」需要${def.inputType.label}，请修改资源选择或输出类型',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    switch (def.typeKey) {
      case BlockType.catcatch:
        IOType? actualType =
            block.outputTypesForNext(nextInputType).singleOrNull;
        FlowPayload? outputPayload;
        final result = await executeCatCatchBlock(
          def: def,
          block: block,
          input: input.value,
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          catcatchNotifier: catcatchNotifier,
          videoFolder: temporaryOutput ? '' : block.params['videoFolder'] ?? '',
          audioFolder: temporaryOutput ? '' : block.params['audioFolder'] ?? '',
          temporaryOutput: temporaryOutput,
          taskFailedFallback: appLocalizationsForLocale(
            _ref.read(localeProvider),
          ).notificationBannerTaskFailedHeading,
          // Explicit middle-block overrides take precedence, including zero.
          durationSecOverride: catCatchDurationOverride ??
              (inputDurationSec > 0 ? inputDurationSec : null),
          nextInputType: nextInputType,
          onManualWait: (taskId) => _releaseManualCatCatchSlot(execId, taskId),
          onManualActionInProgress: (taskId) =>
              _manualCatCatchActions.contains(taskId),
          onManualWaitWithCandidates: (taskId, candidates) {
            catcatchNotifier.setFlowSelectionCandidates(taskId, candidates);
          },
          onTaskCreated: onCatCatchTaskCreated,
          onOutputType: (type) => actualType = type,
          onOutputPayload: (payload) => outputPayload = payload,
        );
        final payload = outputPayload;
        if (payload != null) {
          if (payload.type != IOType.audio && payload.type != IOType.video) {
            throw BlockExecutionException(
              '下载任务未产生具体的音频或视频输出',
              blockType: def.typeKey.name,
              blockTitle: def.label,
            );
          }
          return payload;
        }
        final resolvedType = actualType;
        if (resolvedType == null ||
            (resolvedType != IOType.audio && resolvedType != IOType.video)) {
          throw BlockExecutionException(
            '下载任务未能解析为具体的音频或视频输出',
            blockType: def.typeKey.name,
            blockTitle: def.label,
          );
        }
        return FlowPayload.fromValue(result, resolvedType);
      case BlockType.audioSeparation:
        final strings = appLocalizationsForLocale(_ref.read(localeProvider));
        final inputFileName = FlowPayload.isFileType(input.type)
            ? readableFlowInputFileName(
                input.value,
                fileName: input.fileName,
                fallbackName: strings.taskFlowIoTypeAudio,
              )
            : input.fileName;
        final output = await executeAudioSeparationBlock(
          def: def,
          block: block,
          input: input.value,
          inputFileName: inputFileName,
          fallbackInputName: strings.taskFlowIoTypeAudio,
          titlePrefix: strings.taskFlowBlockAudioSeparation,
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          bgNotifier: bgNotifier,
          temporaryOutput: temporaryOutput,
        );
        return FlowPayload.fromValue(
          output,
          def.outputType,
          fileName: flowOutputFileName(
            inputFileName,
            input.value,
            output,
            fallbackName: strings.taskFlowIoTypeAudio,
          ),
        );
      case BlockType.asr:
        final strings = appLocalizationsForLocale(_ref.read(localeProvider));
        final inputFileName = input.fileName;
        List<AudioRecord> records = const [];
        final shouldResolveRecordName =
            inputFileName?.trim().isNotEmpty != true &&
                FlowPayload.isFileType(input.type);
        if (shouldResolveRecordName) {
          try {
            records = await FileManifest.loadRecords();
          } catch (_) {
            records = const [];
          }
        }
        final output = await executeAsrBlock(
          block: block,
          def: def,
          input: input.value,
          inputFileName: inputFileName,
          audioRecords: records,
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          bgNotifier: bgNotifier,
          providerEntries: providerEntries,
          cancelToken: _activeRequestCancelTokens[execId],
          localizations: strings,
        );
        final recordFileName = shouldResolveRecordName
            ? asrInputFileNameFromRecords(input.value, records)
            : null;
        final outputFileName = inputFileName?.trim().isNotEmpty == true
            ? inputFileName
            : recordFileName ??
                (FlowPayload.isFileType(input.type)
                    ? readableFlowInputFileName(
                        input.value,
                        fallbackName: strings.taskFlowIoTypeAudio,
                      )
                    : null);
        return FlowPayload.fromValue(
          output,
          def.outputType,
          fileName: outputFileName,
          preserveFileName: recordFileName != null,
        );
      case BlockType.ocr:
        final strings = appLocalizationsForLocale(_ref.read(localeProvider));
        final inputFileName = FlowPayload.isFileType(input.type)
            ? readableFlowInputFileName(
                input.value,
                fileName: input.fileName,
                fallbackName: strings.taskFlowIoTypeImage,
              )
            : input.fileName;
        return FlowPayload.fromValue(
          await executeOcrBlock(
            block: block,
            def: def,
            input: input.value,
            inputFileName: inputFileName,
            execId: execId,
            execNotifier: execNotifier,
            flowSubTask: flowSubTask,
            bgNotifier: bgNotifier,
            providerEntries: providerEntries,
            localizations: strings,
            cancelToken: _activeRequestCancelTokens[execId],
          ),
          def.outputType,
          fileName: inputFileName,
        );
      case BlockType.tts:
        final strings = appLocalizationsForLocale(_ref.read(localeProvider));
        final output = await executeTtsBlock(
          block: block,
          def: def,
          input: input.value,
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          taskListNotifier: taskListNotifier,
          providerEntries: providerEntries,
          temporaryOutput: temporaryOutput,
          taskFailedFallback: strings.notificationBannerTaskFailedHeading,
        );
        final inputText = input.value;
        final sourceName = input.fileName?.trim().isNotEmpty == true
            ? input.preserveFileName
                ? input.fileName!
                : fileNameStem(input.fileName!)
            : inputText.trim().isEmpty
                ? strings.taskFlowIoTypeText
                : truncateFlowName(inputText, 20);
        return FlowPayload.fromValue(
          output,
          def.outputType,
          fileName: flowOutputFileNameFromStem(
            sourceName,
            output,
            fallbackName: strings.taskFlowIoTypeText,
          ),
        );
      case BlockType.chat:
        // Resolve the block's assistantId (empty = use the captured model).
        // Only user-defined assistants are allowed
        // on blocks — a legacy built-in prompt id resolves to null and
        // fails loudly below.
        final assistantId = block.params['assistantId']?.toString() ?? '';
        final snapshot = _execution(execId)?.snapshot;
        final chatAssistant = resolveChatAssistant(
          assistantId,
          snapshot?.resolveAssistants(
                _ref.read(assistantProvider),
                blocks: [block],
              ) ??
              _ref.read(assistantProvider),
        );
        // A configured assistant that no longer exists must fail loudly
        // (mirrors the ASR config resolution) — silently falling back to
        // whatever assistant the chat page last selected would produce
        // unexpected output.
        if (assistantId.isNotEmpty && chatAssistant == null) {
          execNotifier.updateSubTaskStatus(
            execId,
            flowSubTask.id,
            TaskStatus.failed,
          );
          throw BlockExecutionException(
            '助手已删除或不存在',
            blockType: def.typeKey.name,
            blockTitle: def.label,
          );
        }
        final modelReference = chatAssistant == null
            ? snapshot?.chatModelReference(block.id)
            : null;
        return FlowPayload.fromValue(
          await executeChatBlock(
            block: block,
            def: def,
            input: input.value,
            payload: input,
            localizations: appLocalizationsForLocale(_ref.read(localeProvider)),
            execId: execId,
            execNotifier: execNotifier,
            flowSubTask: flowSubTask,
            bgNotifier: bgNotifier,
            chatManager: _ref.read(chatStreamManagerProvider),
            conversationsNotifier: _ref.read(conversationsProvider.notifier),
            assistant: chatAssistant,
            providerEntries: providerEntries,
            modelReference: modelReference,
            endpointType: flowChatEndpointType(
              chatAssistant,
              providerEntries,
              modelReference: modelReference,
              fallback:
                  _ref.read(chatStreamManagerProvider).adapter.endpointType,
            ),
          ),
          def.outputType,
          fileName: FlowPayload.isFileType(input.type)
              ? readableFlowInputFileName(
                  input.value,
                  fileName: input.fileName,
                  fallbackName: appLocalizationsForLocale(
                    _ref.read(localeProvider),
                  ).taskFlowIoTypeFile,
                )
              : input.fileName,
          preserveFileName: input.preserveFileName,
        );
      case BlockType.custom:
        execNotifier.updateSubTaskStatus(
          execId,
          flowSubTask.id,
          TaskStatus.failed,
        );
        throw BlockExecutionException('Unsupported block type');
    }
  }
}
