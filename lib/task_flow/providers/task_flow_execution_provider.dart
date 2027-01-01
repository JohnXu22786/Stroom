import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/legacy.dart';

import '../../providers/locale_provider.dart';
import '../../services/notification_service.dart';
import '../../catcatch/providers/catcatch_provider.dart';
import '../../providers/background_task_provider.dart';
import '../../providers/task_provider.dart';
import '../../providers/task_provider_shared.dart';
import '../../services/attachment_storage.dart';
import '../models/task_flow_execution.dart';
import '../models/flow_payload.dart';
import '../models/io_type.dart';
import '../models/flow_temporary_output.dart';
import '../services/flow_temporary_artifact_storage.dart';
import 'persistable_notifier.dart';

/// Provider for tracking task flow executions (for the unified task list).
final taskFlowExecutionsProvider =
    StateNotifierProvider<TaskFlowExecutionNotifier, List<TaskFlowExecution>>(
  (ref) => TaskFlowExecutionNotifier(
    localeResolver: () => ref.read(localeProvider),
    clearTemporaryTaskFileReference: (step) {
      switch (step.subTaskType) {
        case 'catcatch':
          return ref
              .read(catcatchTasksProvider.notifier)
              .clearDownloadedFilePath(step.subTaskId);
        case 'synthesis':
          return ref
              .read(taskListProvider.notifier)
              .clearDownloadedFilePath(step.subTaskId);
        default:
          return ref
              .read(backgroundTasksProvider.notifier)
              .clearDownloadedFilePath(step.subTaskId);
      }
    },
  ),
);

/// Startup sets this to restoring before loading any task lists. Directly
/// constructed pages default to ready; they have no startup restore window.
enum FlowExecutionRestoreStatus { ready, restoring, failed }

final taskFlowExecutionRestoreStatusProvider =
    StateProvider<FlowExecutionRestoreStatus>(
  (ref) => FlowExecutionRestoreStatus.ready,
);

class TaskFlowExecutionNotifier extends StateNotifier<List<TaskFlowExecution>>
    with PersistableNotifier<List<TaskFlowExecution>> {
  TaskFlowExecutionNotifier({
    this.clearTemporaryTaskFileReference,
    this.localeResolver,
  }) : super([]);

  final Future<bool> Function(FlowSubTask step)?
      clearTemporaryTaskFileReference;
  final Locale? Function()? localeResolver;

  Future<void> _registrationQueue = Future<void>.value();
  final Object _registrationWriteZone = Object();
  Completer<void>? _registrationBarrier;
  List<TaskFlowExecution>? _disposedSnapshot;
  Future<bool>? _disposedPersistence;

  // ===========================================================================
  // PersistableNotifier contract
  // ===========================================================================

  @override
  String get persistenceFileName => 'executions.json';

  @override
  List<TaskFlowExecution> fromJsonList(List<dynamic> json) {
    final result = <TaskFlowExecution>[];
    for (final item in json) {
      try {
        if (item is! Map ||
            item['id'] is! String ||
            (item['id'] as String).isEmpty ||
            item['subTasks'] is! List ||
            (item['subTasks'] as List).any(
              (subTask) =>
                  subTask is! Map ||
                  subTask['subTaskId'] is! String ||
                  (subTask['subTaskId'] as String).isEmpty,
            )) {
          throw const FormatException('Invalid task flow ownership record');
        }
        result.add(TaskFlowExecution.fromMap(Map<String, dynamic>.from(item)));
      } catch (e) {
        debugPrint('WARNING: Corrupt TaskFlowExecution: $e');
        rethrow;
      }
    }
    return result;
  }

  @override
  List<dynamic> toJsonList(List<TaskFlowExecution> state) {
    return state.map((e) => e.toMap()).toList();
  }

  final Map<String, TaskFlowExecution> _pendingInputRemovals = {};
  final Map<String, int> _pendingInputRegistrations = {};
  Future<void> _inputRemovalQueue = Future<void>.value();
  final Map<String, Future<void>> _inputPathLocks = {};
  final Set<String> _deletingInputPaths = {};

  /// Keep validation and durable registration of a picker copy together with
  /// the last-reference check and deletion of that same copy.
  Future<T> withInputStoragePathLock<T>(
    String? path,
    Future<T> Function() action,
  ) async {
    if (path == null || path.isEmpty) return action();
    final previous = _inputPathLocks[path];
    final released = Completer<void>();
    _inputPathLocks[path] = released.future;
    if (previous != null) await previous;
    try {
      return await action();
    } finally {
      if (identical(_inputPathLocks[path], released.future)) {
        _inputPathLocks.remove(path);
      }
      released.complete();
    }
  }

  /// Batches reserve shared picker copies in sorted order to avoid deadlocks.
  Future<T> withInputStoragePathsLock<T>(
    Iterable<String?> paths,
    Future<T> Function() action,
  ) {
    final ordered = paths
        .whereType<String>()
        .where((path) => path.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    Future<T> acquire(int index) => index == ordered.length
        ? action()
        : withInputStoragePathLock(ordered[index], () => acquire(index + 1));
    return acquire(0);
  }

  bool referencesInputStoragePath(String path) =>
      mounted &&
      (state.any((entry) => entry.inputStoragePath == path) ||
          (_pendingInputRegistrations[path] ?? 0) > 0 ||
          _pendingInputRemovals.values.any(
            (entry) => entry.inputStoragePath == path,
          ));

  /// Release copies only after their owning records were durably removed.
  /// Bulk history cleanup uses the same locks and last-reference checks.
  Future<void> cleanupInputStoragePaths(Iterable<String?> paths) async {
    final uniquePaths =
        paths.whereType<String>().where((path) => path.isNotEmpty).toSet();
    for (final path in uniquePaths) {
      if (!mounted || referencesInputStoragePath(path)) continue;
      await withInputStoragePathLock(path, () async {
        if (!mounted || referencesInputStoragePath(path)) return;
        _deletingInputPaths.add(path);
        try {
          await AttachmentStorage.deleteFile(path);
        } catch (error) {
          debugPrint('Failed to clean up flow input $path: $error');
        } finally {
          _deletingInputPaths.remove(path);
        }
      });
    }
  }

  Future<void> cleanupTemporaryArtifacts(Iterable<String> executionIds) async {
    for (final id in executionIds.toSet()) {
      try {
        await FlowTemporaryArtifactStorage.deleteExecution(id);
      } catch (error) {
        debugPrint('Failed to clean up task-flow artifacts: $error');
      }
    }
  }

  Future<bool> _clearTemporaryTaskFileReferences(
    Iterable<TaskFlowExecution> executions,
  ) async {
    final clearReference = clearTemporaryTaskFileReference;
    if (clearReference == null) return true;
    for (final execution in executions) {
      for (final step in _temporaryTaskFileReferenceSteps(execution)) {
        for (final taskId in step.temporaryFileReferenceTaskIdsToClear) {
          if (!await clearReference(step.copyWith(subTaskId: taskId))) {
            return false;
          }
        }
      }
    }
    return true;
  }

  Iterable<FlowSubTask> _temporaryTaskFileReferenceSteps(
    TaskFlowExecution execution,
  ) sync* {
    final blocks = execution.snapshot?.flow.blocks;
    for (var index = 0; index < execution.subTasks.length; index++) {
      final step = execution.subTasks[index];
      final hasTemporaryResult = step.result?.temporaryArtifact != null;
      final blockIsTemporary = blocks != null &&
          index < blocks.length &&
          blocks[index].typeKey.name == step.blockTypeKey &&
          isFlowBlockTemporary(blocks, index);
      if (hasTemporaryResult || blockIsTemporary) yield step;
    }
  }

  Timer? _persistTimer;
  Completer<void>? _removalBarrier;

  List<TaskFlowExecution> get executions => state;

  TaskFlowExecution? execution(String id) =>
      state.where((e) => e.id == id).firstOrNull;

  /// Serialize changes whose disk snapshots must exclude rejected or removed
  /// executions. Durable removal uses this same queue as registration.
  Future<T> serializeExecutionMutation<T>(Future<T> Function() action) {
    final operation = _registrationQueue.then((_) => action());
    _registrationQueue = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return operation;
  }

  /// One atomic submission snapshot contains every input and placeholder.
  Future<bool> addExecutions(List<TaskFlowExecution> executions) {
    if (executions.any(
      (entry) => _deletingInputPaths.contains(entry.inputStoragePath),
    )) {
      throw StateError('输入文件正在删除，请重新选择文件');
    }
    final submitted = List<TaskFlowExecution>.of(executions);
    // Queue publication can wait behind another durable registration. Reserve
    // picker copies now so removal cleanup sees these future owners as well.
    final reservedPaths = submitted
        .map((entry) => entry.inputStoragePath)
        .whereType<String>()
        .where((path) => path.isNotEmpty)
        .toSet();
    for (final path in reservedPaths) {
      _pendingInputRegistrations.update(
        path,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    return serializeExecutionMutation(() async {
      try {
        if (!mounted) return false;
        final barrier = Completer<void>();
        _registrationBarrier = barrier;
        var saved = false;
        try {
          state = [...submitted.reversed, ...state];
          saved = await runZoned<Future<bool>>(
            persist,
            zoneValues: {_registrationWriteZone: true},
          );
          return saved;
        } finally {
          if (!saved) {
            final ids = submitted.map((entry) => entry.id).toSet();
            if (mounted) {
              state = state.where((entry) => !ids.contains(entry.id)).toList();
            } else {
              // The disposal snapshot owns media references as well as
              // progress. Rejected submissions cannot enter its final flush.
              _disposedSnapshot = _disposedSnapshot
                  ?.where((entry) => !ids.contains(entry.id))
                  .toList();
            }
          }
          _registrationBarrier = null;
          barrier.complete();
        }
      } finally {
        for (final path in reservedPaths) {
          final count = _pendingInputRegistrations[path]!;
          if (count == 1) {
            _pendingInputRegistrations.remove(path);
          } else {
            _pendingInputRegistrations[path] = count - 1;
          }
        }
      }
    });
  }

  String addExecution({
    required String flowId,
    required String flowName,
    List<FlowSubTask> subTasks = const [],
    String inputText = '',
    int inputDurationSec = 0,
    String? inputMimeType,
    IOType? inputType,
    String? inputFileName,
    String? inputStoragePath,
  }) {
    if (_deletingInputPaths.contains(inputStoragePath)) {
      throw StateError('输入文件正在删除，请重新选择文件');
    }
    final entry = TaskFlowExecution(
      flowId: flowId,
      flowName: flowName,
      subTasks: subTasks,
      inputText: inputText,
      inputDurationSec: inputDurationSec,
      inputMimeType: inputMimeType,
      inputType: inputType,
      inputFileName: inputFileName,
      inputStoragePath: inputStoragePath,
    );
    state = [entry, ...state];
    unawaited(persist());
    return entry.id;
  }

  void _update(
    String id,
    TaskFlowExecution Function(TaskFlowExecution) update,
  ) {
    if (!mounted) {
      return;
    }
    var changed = false;
    final next = state.map((e) {
      if (e.id != id) {
        return e;
      }
      final value = update(e);
      changed = changed || !identical(value, e);
      _notifyTerminalExecution(e, value);
      return value;
    }).toList();
    if (!changed) {
      return;
    }
    state = next;
    _debouncedPersist();
  }

  void _notifyTerminalExecution(
      TaskFlowExecution previous, TaskFlowExecution current,
      {String? eventId, bool silent = false}) {
    if (previous.status == current.status ||
        current.queued ||
        (current.status != FlowExecutionStatus.completed &&
            current.status != FlowExecutionStatus.failed &&
            current.status != FlowExecutionStatus.interrupted)) {
      return;
    }
    final strings = appLocalizationsForLocale(localeResolver?.call());
    final completedCount = current.subTasks
        .where((step) => step.outcome == FlowStepOutcome.succeeded)
        .length;
    final failedCount = current.subTasks
        .where((step) => step.outcome == FlowStepOutcome.failed)
        .length;
    final interrupted = current.status == FlowExecutionStatus.interrupted;
    unawaited(NotificationService()
        .showNotification(
          source: NotificationSource.taskFlow,
          targetId: current.id,
          eventId: eventId ??
              '${current.id}:${current.status.name}:${current.completedAt?.microsecondsSinceEpoch ?? DateTime.now().microsecondsSinceEpoch}',
          title: [
            strings.notificationGroupSummary(
              strings.homeTaskFlowTitle,
              completedCount,
              failedCount,
            ),
            if (interrupted) strings.notificationTaskFlowInterrupted,
          ].join(' · '),
          typeLabel: strings.homeTaskFlowTitle,
          taskKind: NotificationTaskKind.taskFlow,
          success: current.status == FlowExecutionStatus.completed,
          completedCount: completedCount,
          failedCount: failedCount,
          occurredAt: current.completedAt,
          silent: silent,
        )
        .catchError((Object _) {}));
  }

  void addSubTask(String executionId, FlowSubTask subTask) => _update(
        executionId,
        (e) =>
            e.isTerminal ? e : e.copyWith(subTasks: [...e.subTasks, subTask]),
      );

  void updateSubTaskId(
    String executionId,
    String subTaskId,
    String newSubTaskId,
  ) =>
      _update(
        executionId,
        (e) => e.isTerminal
            ? e
            : e.copyWith(
                subTasks: e.subTasks
                    .map(
                      (st) => st.id == subTaskId
                          ? st.copyWith(subTaskId: newSubTaskId)
                          : st,
                    )
                    .toList(),
              ),
      );

  Future<bool> updateSubTaskIdPersisted(
    String executionId,
    String subTaskId,
    String newSubTaskId,
  ) async {
    updateSubTaskId(executionId, subTaskId, newSubTaskId);
    if (!await persist()) return false;
    final current = execution(executionId);
    return current != null &&
        (current.status == FlowExecutionStatus.running ||
            current.status == FlowExecutionStatus.waiting) &&
        current.subTasks.any(
          (step) => step.id == subTaskId && step.subTaskId == newSubTaskId,
        );
  }

  Future<bool> updateChildOperation(
    String executionId,
    String stepId,
    FlowChildOperation operation,
  ) async {
    _update(executionId, (execution) {
      if (execution.isTerminal) return execution;
      final steps = execution.subTasks.map((step) {
        if (step.id != stepId) return step;
        final children = [...step.childOperations];
        final index = children.indexWhere(
          (child) => child.sourceIndex == operation.sourceIndex,
        );
        if (index < 0) {
          children.add(operation);
          children.sort((a, b) => a.sourceIndex.compareTo(b.sourceIndex));
        } else {
          children[index] = operation;
        }
        return step.copyWith(childOperations: children);
      }).toList();
      return execution.copyWith(subTasks: steps);
    });
    if (!await persist()) return false;
    return execution(executionId)?.subTasks.any(
              (step) =>
                  step.id == stepId &&
                  step.childOperations.any(
                    (child) =>
                        child.sourceIndex == operation.sourceIndex &&
                        child.outcome == operation.outcome,
                  ),
            ) ??
        false;
  }

  void prepareGroupedRetry(String id) => _update(id, (execution) {
        final steps = execution.subTasks.asMap().entries.map((entry) {
          final step = entry.value;
          if (entry.key != 0)
            return step.copyWith(
              status: TaskStatus.waiting,
              outcome: FlowStepOutcome.pending,
              clearResult: true,
            );
          return step.copyWith(
            subTaskId: 'pending_${step.blockTypeKey}_${step.id}',
            status: TaskStatus.waiting,
            outcome: FlowStepOutcome.pending,
            clearResult: true,
            childOperations: step.childOperations
                .map(
                  (child) => child.outcome == FlowStepOutcome.succeeded
                      ? child
                      : child.copyWith(
                          outcome: FlowStepOutcome.pending,
                          clearError: true,
                        ),
                )
                .toList(),
          );
        }).toList();
        return execution.copyWith(
          status: FlowExecutionStatus.waiting,
          clearError: true,
          clearCompletedAt: true,
          subTasks: steps,
        );
      });

  void invalidateTemporaryChildResults(String id) => _update(id, (execution) {
        final steps = execution.subTasks.map((step) {
          final children = step.childOperations
              .map((child) => child.result?.temporaryArtifact == null
                  ? child
                  : child.copyWith(
                      outcome: FlowStepOutcome.pending,
                      clearResult: true,
                      clearError: true,
                    ))
              .toList();
          return step.copyWith(childOperations: children);
        }).toList();
        return execution.copyWith(subTasks: steps);
      });

  /// Atomically checks flow control and marks a persisted child as running
  /// immediately before its task is registered. Callers must not await between
  /// this and registering the child task, so pause/cancel cannot miss it.
  bool startSubTaskIfActive(
    String executionId,
    String subTaskId,
    String expectedSubTaskId,
  ) {
    final current = execution(executionId);
    if (current == null ||
        (current.status != FlowExecutionStatus.running &&
            current.status != FlowExecutionStatus.waiting)) {
      return false;
    }
    final step =
        current.subTasks.where((step) => step.id == subTaskId).firstOrNull;
    if (step == null || step.subTaskId != expectedSubTaskId) return false;
    updateSubTaskStatus(executionId, subTaskId, TaskStatus.running);
    return true;
  }

  /// Child callbacks cannot reopen a terminal execution. The service owns the
  /// final lifecycle; a completed child is not a durable checkpoint yet.
  void updateSubTaskStatus(
    String executionId,
    String subTaskId,
    TaskStatus status,
  ) {
    _update(executionId, (e) {
      if (e.isTerminal) {
        return e;
      }
      final current = e.subTasks.where((st) => st.id == subTaskId).firstOrNull;
      if (current == null ||
          (current.status == status &&
              current.outcome == FlowSubTask.outcomeFor(status) &&
              (status != TaskStatus.paused ||
                  e.status == FlowExecutionStatus.paused))) {
        return e;
      }
      final steps = e.subTasks
          .map((st) => st.id == subTaskId ? st.copyWithStatus(status) : st)
          .toList();
      if (status == TaskStatus.paused) {
        return e.copyWith(status: FlowExecutionStatus.paused, subTasks: steps);
      }
      return e.copyWith(subTasks: steps);
    });
  }

  void setExecutionStatus(
    String id,
    FlowExecutionStatus status, {
    String? error,
  }) =>
      _update(
        id,
        (e) => e.copyWith(
          status: status,
          error: error,
          clearError: error == null,
          queued: false,
          clearCompletedAt: ![
            FlowExecutionStatus.completed,
            FlowExecutionStatus.failed,
            FlowExecutionStatus.cancelled,
            FlowExecutionStatus.interrupted,
          ].contains(status),
          completedAt: [
            FlowExecutionStatus.completed,
            FlowExecutionStatus.failed,
            FlowExecutionStatus.cancelled,
            FlowExecutionStatus.interrupted,
          ].contains(status)
              ? DateTime.now()
              : null,
        ),
      );

  /// Save the output before the dispatcher is allowed to start the next step.
  Future<bool> saveStepResult(String id, String stepId, FlowPayload result) {
    _update(
      id,
      (e) => e.isTerminal
          ? e
          : e.copyWith(
              subTasks: e.subTasks
                  .map(
                    (st) => st.id == stepId
                        ? st.copyWith(
                            status: TaskStatus.completed,
                            outcome: FlowStepOutcome.succeeded,
                            result: result,
                          )
                        : st,
                  )
                  .toList(),
            ),
    );
    return persist();
  }

  Future<bool> setArtifactCleanupStatus(
    String executionId,
    String stepId,
    FlowArtifactCleanupStatus status,
  ) {
    _update(executionId, (execution) {
      final steps = execution.subTasks.map((step) {
        final ownsTemporaryOutput =
            step.result?.temporaryArtifact?.executionId == executionId ||
                (step.result?.items?.any(
                      (item) =>
                          item.temporaryArtifact?.executionId == executionId,
                    ) ??
                    false);
        if (step.id != stepId || !ownsTemporaryOutput) {
          return step;
        }
        return step.copyWith(artifactCleanupStatus: status);
      }).toList();
      return execution.copyWith(subTasks: steps);
    });
    return persist();
  }

  void prepareResume(String id) => _update(id, (e) {
        var prefix = true;
        final blocks = e.snapshot?.flow.blocks;
        final steps = e.subTasks.asMap().entries.map((entry) {
          final index = entry.key;
          final st = entry.value;
          if (prefix &&
              st.outcome == FlowStepOutcome.succeeded &&
              st.result != null) {
            return st;
          }
          prefix = false;
          final isTemporaryBlock = blocks != null &&
              index < blocks.length &&
              blocks[index].typeKey.name == st.blockTypeKey &&
              isFlowBlockTemporary(blocks, index);
          final previousTemporaryTaskIds = [
            ...st.temporaryFileReferenceSubTaskIds,
            if (isTemporaryBlock &&
                !st.subTaskId.startsWith('pending_') &&
                !st.temporaryFileReferenceSubTaskIds.contains(st.subTaskId))
              st.subTaskId,
          ];
          return st.copyWith(
            subTaskId: 'pending_${st.blockTypeKey}_${st.id}',
            status: TaskStatus.waiting,
            outcome: FlowStepOutcome.pending,
            temporaryFileReferenceSubTaskIds: previousTemporaryTaskIds,
            clearResult: true,
          );
        }).toList();
        return e.copyWith(
          status: FlowExecutionStatus.waiting,
          clearError: true,
          clearCompletedAt: true,
          subTasks: steps,
        );
      });

  void completeExecution(String id) => _update(id, (e) {
        if (e.isTerminal || e.status == FlowExecutionStatus.paused) {
          return e;
        }
        if (e.subTasks.any((st) => st.outcome == FlowStepOutcome.failed)) {
          return e.copyWith(
            status: FlowExecutionStatus.failed,
            completedAt: DateTime.now(),
            subTasks: e.subTasks
                .map(
                  (st) => st.outcome == FlowStepOutcome.succeeded ||
                          st.outcome == FlowStepOutcome.failed
                      ? st
                      : st.copyWith(
                          status: TaskStatus.paused,
                          outcome: st.outcome == FlowStepOutcome.pending
                              ? FlowStepOutcome.skipped
                              : FlowStepOutcome.interrupted,
                        ),
                )
                .toList(),
          );
        }
        if (e.subTasks.any((st) => st.outcome != FlowStepOutcome.succeeded)) {
          return e;
        }
        return e.copyWith(
          status: FlowExecutionStatus.completed,
          completedAt: DateTime.now(),
        );
      });

  void failExecution(String id, {String? error}) => _finish(
        id,
        FlowExecutionStatus.failed,
        FlowStepOutcome.interrupted,
        error: error,
      );
  void interruptExecution(String id, {String? error}) => _finish(
        id,
        FlowExecutionStatus.interrupted,
        FlowStepOutcome.interrupted,
        error: error,
      );
  void cancelExecution(String id) =>
      _finish(id, FlowExecutionStatus.cancelled, FlowStepOutcome.cancelled);

  void _finish(
    String id,
    FlowExecutionStatus status,
    FlowStepOutcome activeOutcome, {
    String? error,
  }) =>
      _update(id, (e) {
        if (e.isTerminal) {
          return e.status == status && e.error == null && error != null
              ? e.copyWith(error: error)
              : e;
        }
        return e.copyWith(
          status: status,
          completedAt: DateTime.now(),
          error: error,
          queued: false,
          subTasks: e.subTasks.map((st) {
            if (st.outcome == FlowStepOutcome.succeeded ||
                st.outcome == FlowStepOutcome.failed) {
              return st;
            }
            return st.copyWith(
              status: TaskStatus.paused,
              outcome: st.outcome == FlowStepOutcome.pending
                  ? (status == FlowExecutionStatus.cancelled
                      ? FlowStepOutcome.cancelled
                      : FlowStepOutcome.skipped)
                  : activeOutcome,
            );
          }).toList(),
        );
      });

  /// Removing waiting records itself prevents dispatch, even without a UI
  /// cleanup callback. The service observes removals to cancel active work.
  Future<void> removeExecution(String id) async {
    if (!mounted) {
      return;
    }
    final removed = execution(id);
    if (removed == null) return;
    // Preserve the legacy synchronous state update for ordinary executions.
    // Only temporary outputs need the provider write to finish before the
    // execution can be removed. Stop an active producer first so it cannot
    // restore its file path after that reference has been cleared.
    final hasTemporaryReferences =
        _temporaryTaskFileReferenceSteps(removed).isNotEmpty;
    if (hasTemporaryReferences && !removed.isTerminal) {
      cancelExecution(id);
    }
    if (hasTemporaryReferences &&
        !await _clearTemporaryTaskFileReferences([removed])) {
      debugPrint('Failed to clear temporary task file references for $id');
      return;
    }
    state = state.where((e) => e.id != id).map((e) {
      if (removed.batchId == null ||
          e.batchId != removed.batchId ||
          e.isTerminal) {
        return e;
      }
      return e.copyWith(
        status: FlowExecutionStatus.cancelled,
        queued: false,
        completedAt: DateTime.now(),
        subTasks: e.subTasks
            .map(
              (st) => st.outcome == FlowStepOutcome.succeeded ||
                      st.outcome == FlowStepOutcome.failed
                  ? st
                  : st.copyWith(
                      status: TaskStatus.paused,
                      outcome: FlowStepOutcome.cancelled,
                    ),
            )
            .toList(),
      );
    }).toList();
    _pendingInputRemovals[id] = removed;
    // Delete the copy only after the record removal has reached disk.
    final write = persist();
    final operation = _inputRemovalQueue.then((_) async {
      final saved = await write;
      if (!saved) {
        if (mounted) {
          state = [
            removed.copyWith(
              status: FlowExecutionStatus.interrupted,
              queued: false,
              completedAt: DateTime.now(),
              error: '删除记录未能保存，请重试',
              subTasks: removed.subTasks
                  .map(
                    (step) => step.outcome == FlowStepOutcome.succeeded ||
                            step.outcome == FlowStepOutcome.failed
                        ? step
                        : step.copyWith(
                            status: TaskStatus.paused,
                            outcome: FlowStepOutcome.interrupted,
                          ),
                  )
                  .toList(),
            ),
            ...state,
          ];
          await persist();
        }
        _pendingInputRemovals.remove(id);
        return;
      }
      _pendingInputRemovals.remove(id);
      await cleanupTemporaryArtifacts([id]);
      await cleanupInputStoragePaths([removed.inputStoragePath]);
    });
    _inputRemovalQueue = operation.catchError((Object error, StackTrace stack) {
      debugPrint('Failed to clean up removed flow input: $error');
    });
    return operation;
  }

  /// Save removals before publishing them to listeners. Failed writes leave
  /// the records visible and keep the last durable cancellation state intact.
  Future<bool> removeExecutionsPersisted(Iterable<String> ids) async {
    final removedIds = ids.toSet();
    final inputPaths = <String?>[];
    final saved = await serializeExecutionMutation(() async {
      if (!mounted) return false;
      final removed = state.where((e) => removedIds.contains(e.id)).toList();
      if (removed.isEmpty) return true;
      if (removed.any((e) => !e.isTerminal)) {
        throw StateError('任务流取消后仍在运行');
      }
      if (!await _clearTemporaryTaskFileReferences(removed)) return false;

      final gate = Completer<void>();
      _removalBarrier = gate;
      _persistTimer?.cancel();
      _persistTimer = null;
      try {
        final proposed =
            state.where((e) => !removedIds.contains(e.id)).toList();
        if (!await persistSnapshot(proposed)) return false;
        if (mounted) {
          // Preserve records added while the disk write was in progress.
          state = state.where((e) => !removedIds.contains(e.id)).toList();
        } else {
          // A final flush waiting behind this removal owns the disposal
          // snapshot. Successful removals must stay absent from that flush.
          _disposedSnapshot = _disposedSnapshot
              ?.where((e) => !removedIds.contains(e.id))
              .toList();
        }
        inputPaths.addAll(removed.map((entry) => entry.inputStoragePath));
        return true;
      } finally {
        _removalBarrier = null;
        gate.complete();
      }
    });
    // A retry can hold a picker-file lock while awaiting registration. Release
    // the mutation queue before taking those same locks for input cleanup.
    if (saved) {
      await cleanupTemporaryArtifacts(removedIds);
      await cleanupInputStoragePaths(inputPaths);
    }
    if (!mounted && _disposedSnapshot != null) {
      // The removal can finish after dispose has queued its barrier-dependent
      // flush. Persist the resolved snapshot last so a flush queued before the
      // removal outcome cannot leave stale IDs or omit a surviving update.
      final finalFlush = persistSnapshot(_disposedSnapshot!);
      _disposedPersistence = finalFlush;
      await finalFlush;
    }
    return saved;
  }

  void setExecutionQueued(String id, bool queued) => _update(
        id,
        (e) => e.isTerminal ||
                e.status == FlowExecutionStatus.paused ||
                e.queued == queued
            ? e
            : e.copyWith(queued: queued),
      );

  void _debouncedPersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 200), persist);
  }

  @override
  Future<bool> persist() {
    final removalBarrier = _removalBarrier;
    if (removalBarrier != null) {
      return _persistAfterBarrier(removalBarrier.future);
    }
    _persistTimer?.cancel();
    _persistTimer = null;
    final barrier = _registrationBarrier;
    if (barrier != null && Zone.current[_registrationWriteZone] != true) {
      return _persistAfterBarrier(barrier.future);
    }
    if (!mounted) {
      final snapshot = _disposedSnapshot;
      if (snapshot == null) return Future.value(false);
      // A registration override may reach this point in its own write zone.
      // Deduplicate only the final flush after that registration settles.
      if (barrier != null) return super.persistSnapshot(snapshot);
      return _disposedPersistence ??= super.persistSnapshot(snapshot);
    }
    return super.persist();
  }

  Future<bool> _persistAfterBarrier(Future<void> barrier) {
    if (!mounted) {
      return _disposedPersistence ??= persistSnapshotAfter(
        barrier,
        () => _disposedSnapshot ?? const <TaskFlowExecution>[],
      );
    }
    return persistSnapshotAfter(barrier, () {
      if (mounted) return state;
      return _disposedSnapshot ?? const <TaskFlowExecution>[];
    });
  }

  Future<bool> restoreFromPersistence() async {
    if (!await restore()) return false;
    final newlyInterrupted = <MapEntry<TaskFlowExecution, TaskFlowExecution>>[];
    state = state.map((e) {
      if (e.status != FlowExecutionStatus.running) {
        return e;
      }
      final interrupted = e.copyWith(
        status: FlowExecutionStatus.interrupted,
        completedAt: DateTime.now(),
        error: '应用退出时执行中断，可从已保存的步骤继续',
        subTasks: e.subTasks
            .map(
              (st) => switch (st.outcome) {
                FlowStepOutcome.running ||
                FlowStepOutcome.paused =>
                  st.copyWith(
                    status: TaskStatus.paused,
                    outcome: FlowStepOutcome.interrupted,
                  ),
                FlowStepOutcome.pending => st.copyWith(
                    status: TaskStatus.paused,
                    outcome: FlowStepOutcome.skipped,
                  ),
                _ => st,
              },
            )
            .toList(),
      );
      newlyInterrupted.add(MapEntry(e, interrupted));
      return interrupted;
    }).toList();
    for (final transition in newlyInterrupted) {
      _notifyTerminalExecution(
        transition.key,
        transition.value,
        eventId:
            '${transition.value.id}:interrupted:${transition.value.createdAt.microsecondsSinceEpoch}',
        silent: true,
      );
    }
    await persist();
    return true;
  }

  @override
  void dispose() {
    _disposedSnapshot = List<TaskFlowExecution>.of(state);
    if (_persistTimer != null ||
        _registrationBarrier != null ||
        _removalBarrier != null) {
      unawaited(persist());
    }
    super.dispose();
  }
}
