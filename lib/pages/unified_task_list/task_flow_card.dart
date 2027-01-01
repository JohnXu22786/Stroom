import 'dart:async';
import 'dart:io' show File;
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../catcatch/models/catcatch_task.dart' as catcatch;
import '../../l10n/app_localizations.dart';
import '../../catcatch/providers/catcatch_provider.dart';
import '../../providers/background_task_provider.dart';
import '../../providers/task_provider.dart';
import '../../providers/notification_provider.dart';
import '../../services/notification_service.dart';
import '../../task_flow/models/task_flow_execution.dart';
import '../../task_flow/models/flow_payload.dart';
import '../../task_flow/models/io_type.dart';
import '../../task_flow/providers/task_flow_execution_provider.dart';
import '../../task_flow/services/task_flow_execution_service.dart';
import '../../task_flow/services/flow_temporary_artifact_storage.dart';
import '../../task_flow/services/block_executors/shared_helpers.dart';
import '../../task_flow/services/task_flow_validator.dart';
import '../../utils/text_manifest.dart';
import '../../utils/web_file_store.dart';
import '../../task_flow/pages/task_flow_builder_page.dart';
import '../../task_flow/pages/task_flow_run_page.dart';
import '../../task_flow/providers/task_flow_provider.dart';
import 'file_opener.dart';
import 'background_task_card.dart';
import 'catcatch_task_card.dart';
import 'synthesis_task_card.dart';
import 'task_utils.dart';
import 'task_summary.dart';

import '../../widgets/constrained_text.dart';
import '../../widgets/modal_bottom_sheet_constraints.dart';

import 'package:visibility_detector/visibility_detector.dart';
import 'package:stroom/widgets/island_feedback.dart';

@visibleForTesting
String flowReferenceDisplayName(String input, int index, {String? fallback}) {
  final uri = Uri.tryParse(input);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }
  if (!input.contains('/') && !input.contains(r'\')) {
    final generatedName = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}_|^[a-fA-F0-9]{32,64}$',
    ).hasMatch(input);
    return generatedName ? (fallback ?? '#${index + 1}') : '#${index + 1}';
  }
  final name =
      input.split(RegExp(r'[/\\]')).where((part) => part.isNotEmpty).lastOrNull;
  if (name == null || name.isEmpty) return fallback ?? '#${index + 1}';
  final readableName = name.replaceFirst(
    RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}_',
    ),
    '',
  );
  if (readableName.isEmpty) return fallback ?? '#${index + 1}';
  final stem = fileNameStem(readableName);
  if (stem.isEmpty || RegExp(r'^[a-fA-F0-9]{32,64}$').hasMatch(stem)) {
    return fallback ?? '#${index + 1}';
  }
  return readableName;
}

bool _hasExistingNativeOpenFile(String path) =>
    !shouldAbortFileOpenForMissingFile(
      isWeb: false,
      existsSync: () => File(path).existsSync(),
    );

Widget _withOpenFileAvailability(
  String? path,
  Widget Function(bool available) buildChild,
) =>
    path == null
        ? buildChild(false)
        : _OpenFileAvailability(path: path, buildChild: buildChild);

class _OpenFileAvailability extends StatefulWidget {
  const _OpenFileAvailability({
    required this.path,
    required this.buildChild,
  });

  final String path;
  final Widget Function(bool available) buildChild;

  @override
  State<_OpenFileAvailability> createState() => _OpenFileAvailabilityState();
}

class _OpenFileAvailabilityState extends State<_OpenFileAvailability> {
  late Future<bool> _availability;

  Future<bool> _checkAvailability() async {
    if (kIsWeb || WebFileStore.isTestMode) {
      // TextManifest returns a bare filename for web OCR/ASR results.
      final path = widget.path;
      if (!path.contains('/') &&
          !path.contains(r'\') &&
          await fileOpenKind(path, isWeb: true) == FileOpenKind.text) {
        return await TextManifest.readFilePath(path) != null;
      }
      return WebFileStore.exists(path);
    }
    return _hasExistingNativeOpenFile(widget.path);
  }

  @override
  void initState() {
    super.initState();
    _availability = _checkAvailability();
  }

  @override
  void didUpdateWidget(covariant _OpenFileAvailability oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _availability = _checkAvailability();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: _availability,
        builder: (context, snapshot) =>
            widget.buildChild(snapshot.data == true),
      );
}

/// Card for a task flow execution in the unified task list.
///
/// Watches the execution provider DIRECTLY (not via parent prop) so
/// subTaskId updates from the execution service are always reflected.
class TaskFlowCardViewState {
  bool expanded = false;
  bool initialized = false;
  final Map<String, CatCatchTaskCardViewState> catCatchCardViewStates = {};
}

class TaskFlowCard extends ConsumerStatefulWidget {
  final TaskFlowExecution execution;
  final String? initialTaskId;
  final NotificationSource? initialTaskSource;
  final GlobalKey? initialTaskRevealKey;
  final bool isUnread;
  final double? taskListViewportHeight;
  final TaskFlowCardViewState? viewState;
  final DateTime Function()? now;

  const TaskFlowCard({
    super.key,
    required this.execution,
    this.initialTaskId,
    this.initialTaskSource,
    this.initialTaskRevealKey,
    this.isUnread = false,
    this.taskListViewportHeight,
    this.viewState,
    this.now,
  });

  @override
  ConsumerState<TaskFlowCard> createState() => _TaskFlowCardState();
}

class _TaskFlowCardState extends ConsumerState<TaskFlowCard> {
  late TaskFlowCardViewState _viewState;
  bool get _expanded => _viewState.expanded;
  set _expanded(bool value) => _viewState.expanded = value;
  Map<String, CatCatchTaskCardViewState> get _catCatchCardViewStates =>
      _viewState.catCatchCardViewStates;
  double _visibleFraction = 0;
  final Key _visibilityKey = UniqueKey();
  late ProviderContainer _providerContainer;

  void _scheduleVisibilitySync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncTaskResultVisibility();
    });
  }

  void _syncTaskResultVisibility() {
    final latest = _providerContainer
        .read(taskFlowExecutionsProvider)
        .where((execution) => execution.id == widget.execution.id)
        .firstOrNull;
    final status = latest?.status ?? widget.execution.status;
    final terminal = const {
      FlowExecutionStatus.completed,
      FlowExecutionStatus.failed,
      FlowExecutionStatus.interrupted,
    }.contains(status);
    final visible = terminal && _expanded && _visibleFraction > 0;
    final becameVisible = setTaskResultVisibility(
      _providerContainer,
      NotificationSource.taskFlow,
      widget.execution.id,
      visible: visible,
    );
    if (becameVisible) {
      markTaskNotificationsRead(
        _providerContainer,
        NotificationSource.taskFlow,
        widget.execution.id,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _providerContainer = ProviderScope.containerOf(context, listen: false);
    _viewState = widget.viewState ?? TaskFlowCardViewState();
    if (!_viewState.initialized) {
      // A restored failed run has no status transition for ref.listen to catch.
      final initialStatus = ref
              .read(taskFlowExecutionsProvider)
              .where((execution) => execution.id == widget.execution.id)
              .firstOrNull
              ?.status ??
          widget.execution.status;
      _expanded = [
        FlowExecutionStatus.failed,
        FlowExecutionStatus.interrupted,
      ].contains(initialStatus);
      _viewState.initialized = true;
    }
    _scheduleVisibilitySync();
  }

  @override
  void didUpdateWidget(covariant TaskFlowCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewState != widget.viewState && widget.viewState != null) {
      _viewState = widget.viewState!;
      if (!_viewState.initialized) {
        final initialStatus = ref
                .read(taskFlowExecutionsProvider)
                .where((execution) => execution.id == widget.execution.id)
                .firstOrNull
                ?.status ??
            widget.execution.status;
        _expanded = [
          FlowExecutionStatus.failed,
          FlowExecutionStatus.interrupted,
        ].contains(initialStatus);
        _viewState.initialized = true;
      }
    }
    _scheduleVisibilitySync();
  }

  @override
  void dispose() {
    final container = _providerContainer;
    final executionId = widget.execution.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        setTaskResultVisibility(
          container,
          NotificationSource.taskFlow,
          executionId,
          visible: false,
        );
      } catch (_) {
        // The provider scope may end with the card's frame.
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;

    // Watch execution directly for real-time subTaskId/subTask status.
    // Use .select() so the card only rebuilds when ITS execution changes,
    // not when any unrelated execution is added/updated/removed.
    final execution = ref.watch(
      taskFlowExecutionsProvider.select(
        (list) => list.where((e) => e.id == widget.execution.id).firstOrNull,
      ),
    );

    // Other TaskFlowCard callers do not have the list owner's retained state
    // or status listener, so keep their transition behavior local.
    if (widget.viewState == null) {
      ref.listen(
        taskFlowExecutionsProvider.select(
          (list) => list.where((e) => e.id == widget.execution.id).firstOrNull,
        ),
        (prev, next) {
          final wasRunning =
              prev != null && prev.status == FlowExecutionStatus.running;
          if ([
                FlowExecutionStatus.failed,
                FlowExecutionStatus.interrupted,
              ].contains(next?.status) &&
              next?.status != prev?.status) {
            setState(() => _expanded = true);
          } else if (wasRunning &&
              next?.status == FlowExecutionStatus.completed &&
              _expanded) {
            setState(() => _expanded = false);
          }
        },
      );
    }

    if (execution == null) return const SizedBox.shrink();

    final subTasks = execution.subTasks;
    final catcatchTasks = ref.watch(catcatchTasksProvider);
    final childIds = flowOwnedTaskIds(
      [execution],
      'catcatch',
      catCatchTasks: catcatchTasks,
    );
    final hasBrowserRecovery = catcatchTasks.any(
      (task) =>
          childIds.contains(task.id) &&
          task.metadata[catcatch.CatCatchTask.webViewRecoveryRequiredKey] ==
              'true',
    );
    final inputTaskState = catcatchTasks
        .where((task) => childIds.contains(task.id))
        .map(TaskStateStyle.forDownload)
        .where(
          (state) =>
              state == TaskStateStyle.selecting ||
              state == TaskStateStyle.confirming,
        )
        .firstOrNull;
    final canRetry = _canRetry(execution.status) &&
        ref.watch(taskFlowExecutionRestoreStatusProvider) ==
            FlowExecutionRestoreStatus.ready;

    final state = inputTaskState ??
        (hasBrowserRecovery ? TaskStateStyle.waiting : null) ??
        switch (execution.status) {
          FlowExecutionStatus.running ||
          FlowExecutionStatus.waiting when execution.queued =>
            TaskStateStyle.queued,
          FlowExecutionStatus.running => TaskStateStyle.running,
          FlowExecutionStatus.waiting => TaskStateStyle.waiting,
          FlowExecutionStatus.failed => TaskStateStyle.failed,
          FlowExecutionStatus.paused => TaskStateStyle.paused,
          FlowExecutionStatus.completed => TaskStateStyle.completed,
          FlowExecutionStatus.interrupted => TaskStateStyle.interrupted,
          FlowExecutionStatus.cancelled => TaskStateStyle.cancelled,
        };
    final done = subTasks
        .where((step) => step.outcome == FlowStepOutcome.succeeded)
        .length;
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        _visibleFraction = info.visibleFraction;
        _syncTaskResultVisibility();
      },
      child: TaskSummary(
        title: execution.flowName,
        category: null,
        categoryIcon: Icons.account_tree,
        state: state,
        status: switch (state) {
          TaskStateStyle.selecting => strings.catcatchStepUserSelecting,
          TaskStateStyle.confirming => strings.unifiedTaskWaitingConfirmation,
          TaskStateStyle.waiting when hasBrowserRecovery =>
            strings.browserRecoveryOpenPage,
          _ => state == TaskStateStyle.queued
              ? strings.taskFlowCardQueued
              : _executionLabel(execution.status, strings),
        },
        createdAt: execution.createdAt,
        now: widget.now,
        expanded: _expanded,
        isUnread: widget.isUnread,
        onToggle: () {
          setState(() => _expanded = !_expanded);
          _scheduleVisibilitySync();
        },
        progress: subTasks.isEmpty ||
                execution.status != FlowExecutionStatus.running ||
                inputTaskState != null ||
                hasBrowserRecovery
            ? null
            : done / subTasks.length,
        progressLabel: subTasks.isEmpty ||
                execution.status != FlowExecutionStatus.running ||
                inputTaskState != null ||
                hasBrowserRecovery
            ? null
            : '$done / ${subTasks.length}',
        metadata: _progressText(subTasks, strings),
        quickAction: canRetry
            ? IconButton(
                tooltip: strings.taskFlowCardRetryAsNew,
                onPressed: () =>
                    _ExpandedContent._confirmRetry(context, ref, execution.id),
                icon: Icon(
                  Icons.refresh,
                  color: Theme.of(context).colorScheme.primary,
                ),
              )
            : null,
        error:
            execution.error == null ? null : _safeFlowError(execution.error!),
        children: [
          if (_expanded) ...[
            const Divider(height: 1, indent: 12, endIndent: 12),
            _ExpandedContent(
              subTasks: subTasks,
              executionId: execution.id,
              executionStatus: execution.status,
              initialTaskId: widget.initialTaskId,
              initialTaskSource: widget.initialTaskSource,
              initialTaskRevealKey: widget.initialTaskRevealKey,
              taskListViewportHeight: widget.taskListViewportHeight,
              catCatchCardViewStates: _catCatchCardViewStates,
              onShowDetails: _showDetails,
              now: widget.now,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showDetails() async {
    final details = TaskFlowDetailsPage(
      executionId: widget.execution.id,
      now: widget.now,
      initialTaskId: widget.initialTaskId,
      initialTaskSource: widget.initialTaskSource,
      catCatchViewStates: _catCatchCardViewStates,
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => details),
    );
    // The picker in Details may have changed without a provider update.
    if (mounted) setState(() {});
  }

  String? _progressText(List<FlowSubTask> subTasks, AppLocalizations strings) {
    final details = <String>[];
    for (final (outcome, label) in [
      (FlowStepOutcome.failed, strings.taskFlowCardFailedLabel),
      (FlowStepOutcome.skipped, strings.taskFlowCardSkippedLabel),
      (FlowStepOutcome.cancelled, strings.taskFlowCardCancelledLabel),
      (FlowStepOutcome.interrupted, strings.taskFlowCardInterruptedLabel),
    ]) {
      final count = subTasks.where((step) => step.outcome == outcome).length;
      if (count > 0) details.add(strings.taskFlowCardCountLabel(count, label));
    }
    return details.isEmpty ? null : details.join(' · ');
  }
}

// ===========================================================================
// Expanded content — only built when _expanded is true
// ===========================================================================

class _FlowCheckpointDetails extends ConsumerWidget {
  final TaskFlowExecution execution;
  final List<catcatch.CatCatchTask> catcatchTasks;
  final List<BackgroundTask> backgroundTasks;
  final List<SynthesisTask> synthesisTasks;
  final bool compact;
  final bool showTitle;

  const _FlowCheckpointDetails({
    required this.execution,
    required this.catcatchTasks,
    required this.backgroundTasks,
    required this.synthesisTasks,
    this.compact = false,
    this.showTitle = true,
  });

  FlowStepOutcome _displayChildOutcome(FlowChildOperation child) {
    if (execution.status == FlowExecutionStatus.cancelled &&
        const {
          FlowStepOutcome.pending,
          FlowStepOutcome.running,
          FlowStepOutcome.paused,
        }.contains(child.outcome)) {
      return FlowStepOutcome.cancelled;
    }
    return child.outcome;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final completed = execution.subTasks
        .where(
          (step) =>
              step.outcome == FlowStepOutcome.succeeded && step.result != null,
        )
        .toList(growable: false);
    if (compact) {
      final last = completed.lastOrNull;
      final result = last?.result;
      if (last == null || result == null || !_containsFilePayload(result)) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(48, 4, 12, 8),
        child: _filePayloadPreview(
          context,
          ref,
          last,
          result,
          null,
        ),
      );
    }
    final mappedSteps = execution.subTasks
        .where((step) => step.childOperations.isNotEmpty)
        .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: cs.outlineVariant, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showTitle)
              Text(
                strings.taskFlowCheckpointTitle,
                style: TextStyle(
                  color: cs.onSurface,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (execution.initialInputs.isNotEmpty ||
                execution.inputFileName != null ||
                execution.inputText.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                strings.taskFlowCheckpointInitialInput,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
              if (execution.initialInputs.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    execution.inputFileName?.trim().isNotEmpty == true
                        ? execution.inputFileName!
                        : _safeSource(
                            execution.inputText,
                            0,
                            fallback: strings.taskFlowCheckpointUnknownFile,
                          ),
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                  ),
                ),
              for (final (i, input) in _allInputs(
                execution.initialInputs,
              ).indexed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _inputLabel(
                      input,
                      i,
                      fallback: strings.taskFlowCheckpointUnknownFile,
                    ),
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                  ),
                ),
            ],
            for (final step in completed) ...[
              const SizedBox(height: 8),
              Text(
                strings.taskFlowCheckpointLastSuccess(step.blockLabel),
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
              _payloadRows(context, ref, step, step.result!, null),
            ],
            for (final step in mappedSteps) ...[
              const SizedBox(height: 10),
              Text(
                strings.taskFlowCheckpointMappedStep(step.blockLabel),
                style: TextStyle(
                  color: cs.onSurface,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final child in step.childOperations)
                _childRow(
                  context,
                  ref,
                  step,
                  child,
                  showResult: step.result?.items == null,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _childRow(
    BuildContext context,
    WidgetRef ref,
    FlowSubTask step,
    FlowChildOperation child, {
    bool showResult = true,
  }) {
    final strings = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final source = _safeSource(
      child.input,
      child.sourceIndex,
      fallback: strings.taskFlowCheckpointUnknownFile,
    );
    final outcome = _displayChildOutcome(child);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _statusIcon(outcome, cs),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  strings.taskFlowCheckpointItem(child.sourceIndex + 1, source),
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                ),
              ),
              Text(
                _stepLabel(outcome, strings),
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11),
              ),
            ],
          ),
          if (child.error != null && child.error!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 26, top: 3),
              child: Text(
                _safeFlowError(child.error!),
                style: TextStyle(color: cs.error, fontSize: 11),
              ),
            ),
          if (showResult && child.result != null)
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: _payloadRows(context, ref, step, child.result!, child),
            ),
        ],
      ),
    );
  }

  bool _containsFilePayload(FlowPayload payload) =>
      payload.isFile || payload.items?.any(_containsFilePayload) == true;

  bool _hasReadableCompactSource(
    FlowSubTask step,
    int itemIndex,
    FlowChildOperation? child,
  ) {
    final sourceChild = child ?? _childForOutput(step, itemIndex);
    if (sourceChild == null || sourceChild.input.trim().isEmpty) return false;
    return !_safeSource(sourceChild.input, sourceChild.sourceIndex)
        .startsWith('#');
  }

  List<(FlowSubTask, FlowChildOperation)> _childStagesFor(
    FlowSubTask step,
    FlowChildOperation child,
  ) {
    final stepIndex = execution.subTasks.indexWhere(
      (candidate) => candidate.id == step.id,
    );
    if (stepIndex < 0) return [(step, child)];

    final stages = <(FlowSubTask, FlowChildOperation)>[(step, child)];
    var input = child.input;
    for (var index = stepIndex - 1; index >= 0 && input.isNotEmpty; index--) {
      final priorStep = execution.subTasks[index];
      final matches = priorStep.childOperations
          .where((candidate) => candidate.result?.value == input)
          .toList(growable: false);
      if (matches.length != 1) break;
      final priorChild = matches.single;
      stages.insert(0, (priorStep, priorChild));
      input = priorChild.input;
    }

    var output = child.result?.value;
    for (var index = stepIndex + 1;
        index < execution.subTasks.length && output?.isNotEmpty == true;
        index++) {
      final nextStep = execution.subTasks[index];
      final matches = nextStep.childOperations
          .where((candidate) => candidate.input == output)
          .toList(growable: false);
      if (matches.length != 1) break;
      final nextChild = matches.single;
      stages.add((nextStep, nextChild));
      output = nextChild.result?.value;
    }
    return stages;
  }

  Widget _filePayloadPreview(
    BuildContext context,
    WidgetRef ref,
    FlowSubTask step,
    FlowPayload payload,
    FlowChildOperation? child,
  ) {
    final items = payload.items;
    if (items != null) {
      final fileIndexes = [
        for (var index = 0; index < items.length; index++)
          if (_containsFilePayload(items[index])) index,
      ];
      final strings = AppLocalizations.of(context)!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final index in fileIndexes.take(2)) ...[
            if (_hasReadableCompactSource(step, index, child))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _collectionItemLabel(step, index, child, strings),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ),
            _filePayloadPreview(
              context,
              ref,
              step,
              items[index],
              child ?? _childForOutput(step, index),
            ),
          ],
          if (fileIndexes.length > 2)
            Text(
              strings.taskFlowCardCountLabel(
                fileIndexes.length - 2,
                strings.taskFlowCheckpointOutput,
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      );
    }
    if (!payload.isFile) return const SizedBox.shrink();
    return _payloadRows(context, ref, step, payload, child);
  }

  Widget _payloadRows(
    BuildContext context,
    WidgetRef ref,
    FlowSubTask step,
    FlowPayload payload,
    FlowChildOperation? child,
  ) {
    final strings = AppLocalizations.of(context)!;
    if (payload.items != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < payload.items!.length; i++) ...[
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _collectionItemLabel(step, i, child, strings),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ),
            _payloadRows(
              context,
              ref,
              step,
              payload.items![i],
              child ?? _childForOutput(step, i),
            ),
          ],
        ],
      );
    }
    if (!payload.isFile) {
      if (payload.text.trim().isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Container(
          constraints: const BoxConstraints(maxHeight: 180),
          width: double.infinity,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(6),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              payload.text,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 12,
              ),
            ),
          ),
        ),
      );
    }
    final cs = Theme.of(context).colorScheme;
    final reference = payload.fileReference!;
    final displayName = payload.fileName?.trim().isNotEmpty == true
        ? payload.fileName!
        : flowReferenceDisplayName(
            reference,
            child?.sourceIndex ?? 0,
            fallback: strings.taskFlowCheckpointUnknownFile,
          );
    final typeLabel = _payloadTypeLabel(payload.type, strings);
    return FutureBuilder<bool>(
      future: _isAvailable(ref, step, child, payload),
      builder: (context, snapshot) {
        final available = snapshot.data == true;
        final checking = snapshot.connectionState != ConnectionState.done;
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Icon(
                Icons.insert_drive_file_outlined,
                size: 16,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: InkWell(
                  onTap: checking
                      ? null
                      : () => _showPayloadDetails(
                            context,
                            step,
                            child,
                            displayName,
                            payload,
                            typeLabel,
                            available,
                          ),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ConstrainedText(
                          displayName,
                          style: TextStyle(color: cs.onSurface, fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          available || checking
                              ? typeLabel
                              : strings.taskFlowCheckpointUnavailable(
                                  typeLabel,
                                ),
                          style: TextStyle(
                            color: available || checking
                                ? cs.onSurfaceVariant
                                : cs.error,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (available)
                IconButton(
                  tooltip: strings.unifiedTaskOpenFile,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  onPressed: () => _open(context, ref, step, child, payload),
                ),
              if (checking)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 1.5),
                ),
            ],
          ),
        );
      },
    );
  }

  String _payloadTypeLabel(IOType type, AppLocalizations strings) =>
      switch (type) {
        IOType.text => strings.taskFlowIoTypeText,
        IOType.audio => strings.taskFlowIoTypeAudio,
        IOType.video => strings.taskFlowIoTypeVideo,
        IOType.image => strings.taskFlowIoTypeImage,
        IOType.url => strings.taskFlowIoTypeLink,
        IOType.file => strings.taskFlowIoTypeFile,
        IOType.any => strings.taskFlowIoTypeAny,
      };

  void _showPayloadDetails(
    BuildContext context,
    FlowSubTask step,
    FlowChildOperation? child,
    String displayName,
    FlowPayload payload,
    String typeLabel,
    bool available,
  ) {
    final strings = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final displayOutcome =
        child == null ? step.outcome : _displayChildOutcome(child);
    final stages = child == null
        ? <(FlowSubTask, FlowChildOperation)>[]
        : _childStagesFor(step, child);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: modalBottomSheetWidthConstraints(context),
      builder: (context) {
        final screenHeight = MediaQuery.sizeOf(context).height;
        final availableHeight = screenHeight * 0.8;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 640,
              maxHeight: availableHeight < 640 ? availableHeight : 640,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                20 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          displayName,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: strings.unifiedTaskClose,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    step.blockLabel,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    _stepLabel(displayOutcome, strings),
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    available
                        ? typeLabel
                        : strings.taskFlowCheckpointUnavailable(typeLabel),
                  ),
                  if (payload.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      payload.text,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                  if (stages.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      strings.taskFlowDetailsProgress,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    for (final (stage, operation) in stages) ...[
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _statusIcon(
                            _displayChildOutcome(operation),
                            cs,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(stage.blockLabel),
                                Text(
                                  _stepLabel(
                                    _displayChildOutcome(operation),
                                    strings,
                                  ),
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: _stepState(
                                          _displayChildOutcome(operation),
                                        ).color(cs),
                                      ),
                                ),
                                if (operation.error?.trim().isNotEmpty == true)
                                  Text(
                                    _safeFlowError(operation.error!),
                                    style: TextStyle(color: cs.error),
                                  ),
                                if (operation.result != null)
                                  Text(
                                    operation.result!.fileName ??
                                        (operation.result!.isFile
                                            ? strings.taskFlowCheckpointOutput
                                            : operation.result!.text),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ] else if (child?.error?.trim().isNotEmpty == true) ...[
                    const SizedBox(height: 12),
                    Text(
                      _safeFlowError(child!.error!),
                      style: TextStyle(color: cs.error),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _collectionItemLabel(
    FlowSubTask step,
    int itemIndex,
    FlowChildOperation? parentChild,
    AppLocalizations strings,
  ) {
    final sourceChild = parentChild ?? _childForOutput(step, itemIndex);
    return sourceChild == null
        ? strings.taskFlowCheckpointItem(
            itemIndex + 1,
            strings.taskFlowCheckpointOutput,
          )
        : strings.taskFlowCheckpointItem(
            sourceChild.sourceIndex + 1,
            _safeSource(sourceChild.input, sourceChild.sourceIndex),
          );
  }

  FlowChildOperation? _childForOutput(FlowSubTask step, int itemIndex) {
    final completed = step.childOperations
        .where(
          (operation) =>
              operation.outcome == FlowStepOutcome.succeeded &&
              operation.result != null,
        )
        .toList()
      ..sort((a, b) => a.sourceIndex.compareTo(b.sourceIndex));
    return itemIndex < completed.length ? completed[itemIndex] : null;
  }

  Future<bool> _isAvailable(
    WidgetRef ref,
    FlowSubTask step,
    FlowChildOperation? child,
    FlowPayload payload,
  ) async {
    if (payload.temporaryArtifact == null &&
        !_isOwnedTaskOutput(step, child, payload.fileReference!)) {
      return false;
    }
    return ref.read(taskFlowCheckpointAvailabilityCheckProvider)(
      execution.id,
      _blockId(step),
      payload,
    );
  }

  String _blockId(FlowSubTask step) {
    final index = execution.subTasks.indexWhere(
      (candidate) => candidate.id == step.id,
    );
    final blocks = execution.snapshot?.flow.blocks;
    return blocks != null && index >= 0 && index < blocks.length
        ? blocks[index].id
        : '';
  }

  bool _isOwnedTaskOutput(
    FlowSubTask step,
    FlowChildOperation? child,
    String reference,
  ) {
    final taskId = child?.taskId ?? step.subTaskId;
    return catcatchTasks.any(
          (task) => task.id == taskId && task.downloadedFilePath == reference,
        ) ||
        backgroundTasks.any(
          (task) => task.id == taskId && task.downloadedFilePath == reference,
        ) ||
        synthesisTasks.any(
          (task) => task.id == taskId && task.downloadedFilePath == reference,
        );
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    FlowSubTask step,
    FlowChildOperation? child,
    FlowPayload payload,
  ) async {
    final strings = AppLocalizations.of(context)!;
    if (!await _isAvailable(ref, step, child, payload)) {
      if (context.mounted) {
        StroomFeedback.show(context,
            content: Text(
              strings.taskFlowCheckpointMissingFile(
                payload.fileName ?? strings.taskFlowCheckpointUnknownFile,
              ),
            ),
            kind: IslandFeedbackKind.warning);
      }
      return;
    }
    if (context.mounted) await openFile(payload.fileReference!, context);
  }

  List<FlowRunInput> _allInputs(List<FlowRunInput> inputs) => [
        for (final input in inputs)
          if (input.childInputs.isEmpty)
            input
          else
            ..._allInputs(input.childInputs),
      ];

  String _inputLabel(FlowRunInput input, int index, {String? fallback}) {
    final name = input.fileName;
    return name?.trim().isNotEmpty == true
        ? name!
        : _safeSource(
            input.text,
            input.sourceIndex ?? index,
            fallback: fallback,
          );
  }

  String _safeSource(String input, int index, {String? fallback}) {
    return flowReferenceDisplayName(input, index, fallback: fallback);
  }
}

class _ExpandedContent extends ConsumerWidget {
  final List<FlowSubTask> subTasks;
  final String executionId;
  final FlowExecutionStatus executionStatus;
  final String? initialTaskId;
  final NotificationSource? initialTaskSource;
  final GlobalKey? initialTaskRevealKey;
  final double? taskListViewportHeight;
  final Map<String, CatCatchTaskCardViewState> catCatchCardViewStates;
  final DateTime Function()? now;

  final VoidCallback onShowDetails;

  const _ExpandedContent({
    required this.onShowDetails,
    required this.subTasks,
    required this.executionId,
    required this.executionStatus,
    this.initialTaskId,
    this.initialTaskSource,
    this.initialTaskRevealKey,
    required this.taskListViewportHeight,
    required this.catCatchCardViewStates,
    this.now,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final restoreReady = ref.watch(taskFlowExecutionRestoreStatusProvider) ==
        FlowExecutionRestoreStatus.ready;
    final executions = ref.watch(taskFlowExecutionsProvider);
    final execution = executions.where((e) => e.id == executionId).firstOrNull;
    final hasBatchWork = execution != null &&
        hasUnfinishedFlowBatchMember(execution, executions);

    final catcatchTasks = ref.watch(catcatchTasksProvider);
    final backgroundTasks = ref.watch(backgroundTasksProvider);
    final synthesisTasks = ref.watch(taskListProvider);

    return Column(
      children: [
        for (int i = 0; i < subTasks.length; i++) ...[
          if (i > 0) const Divider(height: 1, indent: 48, endIndent: 12),
          KeyedSubtree(
            key: ValueKey('flow_step_${subTasks[i].id}'),
            child: _buildSubTaskCard(
              subTasks[i],
              catcatchTasks,
              cs,
              strings,
              initialTaskRevealKey: _isInitialFlowStep(
                subTasks[i],
                catcatchTasks,
                backgroundTasks,
                synthesisTasks,
              )
                  ? initialTaskRevealKey
                  : null,
            ),
          ),
        ],
        if (execution != null && execution.subTasks.isNotEmpty)
          if (execution.subTasks.any(
            (step) =>
                step.outcome == FlowStepOutcome.succeeded &&
                step.result != null,
          ))
            _FlowCheckpointDetails(
              execution: execution,
              catcatchTasks: catcatchTasks,
              backgroundTasks: backgroundTasks,
              synthesisTasks: synthesisTasks,
              compact: true,
            ),
        if (execution != null && execution.subTasks.isNotEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: 12,
              end: 12,
              top: 8,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('task_flow_details_button'),
                onPressed: onShowDetails,
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(strings.taskFlowDetails),
              ),
            ),
          ),
        const Divider(height: 1, indent: 12, endIndent: 12),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Wrap(
              alignment: WrapAlignment.end,
              children: [
                if (restoreReady &&
                    (executionStatus == FlowExecutionStatus.running ||
                        executionStatus == FlowExecutionStatus.waiting))
                  TextButton.icon(
                    onPressed: () => _control(
                      context,
                      () => ref
                          .read(taskFlowExecutionServiceProvider)
                          .pauseExecution(executionId),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: TaskStateStyle.paused.color(cs),
                    ),
                    icon: const Icon(Icons.pause, size: 18),
                    label: ConstrainedText(
                      strings.taskFlowCardPause,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (restoreReady && (execution?.canResume ?? false))
                  TextButton.icon(
                    onPressed: () => _control(
                      context,
                      () => ref
                          .read(taskFlowExecutionServiceProvider)
                          .resumeExecution(executionId),
                    ),
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: ConstrainedText(
                      executionStatus == FlowExecutionStatus.failed ||
                              executionStatus == FlowExecutionStatus.interrupted
                          ? strings.taskFlowCardContinueExecution
                          : strings.taskFlowCardResume,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (restoreReady &&
                    [
                      FlowExecutionStatus.running,
                      FlowExecutionStatus.waiting,
                      FlowExecutionStatus.paused,
                    ].contains(executionStatus))
                  TextButton.icon(
                    onPressed: () => _control(
                      context,
                      () => ref
                          .read(taskFlowExecutionServiceProvider)
                          .cancelExecution(executionId),
                    ),
                    style: TextButton.styleFrom(foregroundColor: cs.error),
                    icon: const Icon(Icons.stop, size: 18),
                    label: ConstrainedText(
                      strings.taskFlowCardCancelFlow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (restoreReady && _canRetry(executionStatus))
                  TextButton.icon(
                    onPressed: () => _confirmRetry(context, ref, executionId),
                    icon: Icon(Icons.refresh, size: 18, color: cs.primary),
                    label: ConstrainedText(
                      strings.taskFlowCardRetryAsNew,
                      style: TextStyle(fontSize: 13, color: cs.primary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(48, 48),
                    ),
                  ),
                if (restoreReady &&
                    executionStatus != FlowExecutionStatus.completed)
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert),
                    onSelected: (value) {
                      if (ref.read(taskFlowExecutionRestoreStatusProvider) !=
                          FlowExecutionRestoreStatus.ready) {
                        return;
                      }
                      if (value == 'remove') {
                        _confirmDelete(context, ref, executionId);
                      } else if (value == 'cancelBatch' && hasBatchWork) {
                        _control(
                          context,
                          () => ref
                              .read(taskFlowExecutionServiceProvider)
                              .cancelBatch(execution.batchId!),
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      if (hasBatchWork)
                        PopupMenuItem(
                          value: 'cancelBatch',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.stop, color: cs.error),
                            title: Text(
                              strings.taskFlowCardCancelBatch,
                              style: TextStyle(color: cs.error),
                            ),
                          ),
                        ),
                      PopupMenuItem(
                        value: 'remove',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.delete_outline, color: cs.error),
                          title: Text(
                            strings.taskFlowCardDelete,
                            style: TextStyle(color: cs.error),
                          ),
                        ),
                      ),
                    ],
                  )
                else ...[
                  if (restoreReady && hasBatchWork)
                    TextButton.icon(
                      onPressed: () => _control(
                        context,
                        () => ref
                            .read(taskFlowExecutionServiceProvider)
                            .cancelBatch(execution.batchId!),
                      ),
                      style: TextButton.styleFrom(foregroundColor: cs.error),
                      icon: const Icon(Icons.stop, size: 18),
                      label: ConstrainedText(
                        strings.taskFlowCardCancelBatch,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  TextButton.icon(
                    onPressed: restoreReady
                        ? () => _confirmDelete(context, ref, executionId)
                        : null,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    label: ConstrainedText(
                      strings.taskFlowCardDelete,
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(48, 48),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  bool _isInitialTask(String taskId, NotificationSource source) =>
      initialTaskId == taskId &&
      (initialTaskSource == null || initialTaskSource == source);

  Future<void> _control(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error) {
      if (context.mounted)
        StroomFeedback.show(context,
            content: Text(error.toString()), kind: IslandFeedbackKind.error);
    }
  }

  static void _confirmRetry(
    BuildContext context,
    WidgetRef ref,
    String executionId,
  ) {
    final strings = AppLocalizations.of(context)!;
    final execution = ref
        .read(taskFlowExecutionsProvider)
        .where((e) => e.id == executionId)
        .firstOrNull;
    if (execution == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: ConstrainedText(
          strings.taskFlowCardRetryFlow,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          execution.snapshot == null
              ? strings.taskFlowCardNoSnapshot
              : strings.taskFlowCardRetryInfo,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: ConstrainedText(
              strings.taskFlowCardCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (execution.snapshot != null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _retry(context, ref, execution, useLatest: true);
              },
              child: ConstrainedText(
                strings.taskFlowCardRunLatest,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _retry(
                context,
                ref,
                execution,
                useLatest: execution.snapshot == null,
              );
            },
            child: ConstrainedText(
              execution.snapshot == null
                  ? strings.taskFlowCardRetryAsNew
                  : strings.taskFlowCardRetryOriginal,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> _retry(
    BuildContext context,
    WidgetRef ref,
    TaskFlowExecution execution, {
    required bool useLatest,
  }) async {
    final input = FlowRunInput(
      text: execution.inputText,
      durationSec: execution.inputDurationSec,
    );
    try {
      final ids = await ref
          .read(taskFlowExecutionServiceProvider)
          .retryExecution(execution.id, useLatestConfiguration: useLatest);
      if (context.mounted)
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TaskFlowRunPage(executionIds: ids),
          ),
        );
    } on TaskFlowValidationException catch (error) {
      if (!context.mounted) return;
      if (!useLatest ||
          !ref
              .read(taskFlowListProvider)
              .any((f) => f.id == execution.flowId)) {
        StroomFeedback.show(context,
            content: Text(error.toString()), kind: IslandFeedbackKind.error);
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TaskFlowBuilderPage(
            flowId: execution.flowId,
            startInRunMode: true,
            initialInput: input,
            validationError: error,
          ),
        ),
      );
    } catch (error) {
      if (context.mounted)
        StroomFeedback.show(context,
            content: Text(error.toString()), kind: IslandFeedbackKind.error);
    }
  }

  void _confirmDelete(BuildContext context, WidgetRef ref, String execId) {
    final strings = AppLocalizations.of(context)!;
    final execution = ref
        .read(taskFlowExecutionsProvider)
        .where((e) => e.id == execId)
        .firstOrNull;
    final isRunning = execution != null && !execution.isTerminal;
    final cancelsBatch = execution != null &&
        hasUnfinishedFlowBatchMember(
          execution,
          ref.read(taskFlowExecutionsProvider),
        );
    // Clearing a card with unfinished batch members cancels their work;
    // deleting the selected card also removes its own child tasks.
    // Save the cancellation and child removals before removing the record.
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: ConstrainedText(
          strings.taskFlowCardDeleteRecord,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          cancelsBatch
              ? strings.taskFlowCardDeleteBatchConfirm
              : isRunning
                  ? strings.taskFlowCardDeleteRunningConfirm
                  : execution != null && execution.subTasks.isNotEmpty
                      ? strings.taskFlowCardDeleteRecordConfirm
                      : strings.taskFlowCardDeleteConfirm,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: ConstrainedText(
              strings.taskFlowCardCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () async {
              try {
                // Re-read after awaits: the dialog may have been open while
                // later blocks started or a terminal cancellation failed to
                // persist on an earlier delete attempt.
                while (ctx.mounted) {
                  final current = ref
                      .read(taskFlowExecutionsProvider)
                      .where((e) => e.id == execId)
                      .firstOrNull;
                  if (current == null) {
                    if (ctx.mounted) Navigator.pop(ctx);
                    return;
                  }
                  final service = ref.read(taskFlowExecutionServiceProvider);
                  if (hasUnfinishedFlowBatchMember(
                    current,
                    ref.read(taskFlowExecutionsProvider),
                  )) {
                    await service.cancelBatch(current.batchId!);
                    if (!ctx.mounted) return;
                  } else if (!current.isTerminal) {
                    await service.cancelExecution(execId);
                    if (!ctx.mounted) return;
                  }
                  final snapshot = ref.read(taskFlowExecutionsProvider);
                  if (!await ref
                      .read(taskFlowExecutionsProvider.notifier)
                      .persist()) {
                    throw TaskFlowPersistenceException(
                      strings.taskFlowCardSaveCancelStateError,
                    );
                  }
                  if (!ctx.mounted) return;
                  if (!identical(
                    snapshot,
                    ref.read(taskFlowExecutionsProvider),
                  )) {
                    continue;
                  }
                  final latest =
                      snapshot.where((e) => e.id == execId).firstOrNull;
                  if (latest != null && !latest.isTerminal) {
                    throw StateError(strings.taskFlowCardStillRunning);
                  }
                  final executionsNotifier = ref.read(
                    taskFlowExecutionsProvider.notifier,
                  );
                  if (latest != null) {
                    await removeFlowChildTasksPersisted(ref, [latest]);
                  }
                  if (!await executionsNotifier.removeExecutionsPersisted([
                    execId,
                  ])) {
                    throw TaskFlowPersistenceException(
                      strings.taskFlowCardSaveDeleteStateError,
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  return;
                }
              } catch (error) {
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  final message = switch (error.toString()) {
                    '猫抓子任务删除状态无法保存，请重试' =>
                      strings.taskFlowCardCatCatchDeletePersistError,
                    '合成子任务删除状态无法保存，请重试' =>
                      strings.taskFlowCardSynthesisDeletePersistError,
                    '后台子任务删除状态无法保存，请重试' =>
                      strings.taskFlowCardBackgroundDeletePersistError,
                    _ => error.toString(),
                  };
                  StroomFeedback.show(context,
                      content: Text(message), kind: IslandFeedbackKind.error);
                }
              }
            },
            child: ConstrainedText(
              strings.taskFlowCardConfirm,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubTaskCard(
    FlowSubTask subTask,
    List<catcatch.CatCatchTask> catcatchTasks,
    ColorScheme cs,
    AppLocalizations strings, {
    GlobalKey? initialTaskRevealKey,
  }) {
    if ([
      FlowStepOutcome.skipped,
      FlowStepOutcome.cancelled,
    ].contains(subTask.outcome)) {
      return _buildFallbackCardWithReveal(
        subTask,
        cs,
        strings,
        initialTaskRevealKey,
      );
    }
    if (subTask.subTaskType == 'catcatch') {
      final linkedIds = flowSubTaskTaskIds(subTask);
      final inlineAction = catcatchTasks.any(
        (task) =>
            (linkedIds.contains(task.id) ||
                (task.metadata[flowTaskExecutionIdKey] == executionId &&
                    flowHasSingleMatchingStep(
                      subTasks,
                      'catcatch',
                      subTask.blockTypeKey,
                    ))) &&
            _needsInlineCatCatchAction(task),
      );
      if (inlineAction) {
        return _buildCatCatchCard(subTask, catcatchTasks, cs, strings);
      }
    }
    return _buildFallbackCardWithReveal(
      subTask,
      cs,
      strings,
      initialTaskRevealKey,
    );
  }

  Widget _buildFallbackCardWithReveal(
    FlowSubTask subTask,
    ColorScheme cs,
    AppLocalizations strings,
    GlobalKey? revealKey,
  ) =>
      KeyedSubtree(
        key: revealKey,
        child: _buildFallbackCard(subTask, cs, strings),
      );

  bool _isInitialFlowStep(
    FlowSubTask step,
    List<catcatch.CatCatchTask> catcatchTasks,
    List<BackgroundTask> backgroundTasks,
    List<SynthesisTask> synthesisTasks,
  ) {
    final targetId = initialTaskId;
    if (targetId == null) return false;
    final targetType = switch (initialTaskSource) {
      NotificationSource.catCatch => 'catcatch',
      NotificationSource.backgroundTask => 'background',
      NotificationSource.synthesis => 'synthesis',
      _ => null,
    };
    if (targetType != null) {
      final directStep = subTasks
          .where(
            (candidate) =>
                flowSubTaskMatchesType(candidate, targetType) &&
                flowSubTaskTaskIds(candidate).contains(targetId),
          )
          .firstOrNull;
      if (directStep != null) return identical(step, directStep);
    }
    if (initialTaskSource == null) {
      final directStep = subTasks
          .where(
              (candidate) => flowSubTaskTaskIds(candidate).contains(targetId))
          .firstOrNull;
      return identical(step, directStep);
    }
    return switch (initialTaskSource) {
      NotificationSource.catCatch => catcatchTasks.any(
          (task) =>
              task.id == targetId &&
              task.metadata[flowTaskExecutionIdKey] == executionId &&
              flowHasSingleMatchingStep(
                  subTasks, 'catcatch', step.blockTypeKey),
        ),
      NotificationSource.backgroundTask => backgroundTasks.any(
          (task) =>
              task.id == targetId &&
              task.flowExecutionId == executionId &&
              flowSubTaskMatchesType(step, 'background') &&
              flowHasSingleMatchingStep(
                subTasks,
                'background',
                task.type.name,
              ),
        ),
      NotificationSource.synthesis => synthesisTasks.any(
          (task) =>
              task.id == targetId &&
              task.customParams?[flowTaskExecutionIdKey] == executionId &&
              flowSubTaskMatchesType(step, 'synthesis') &&
              flowHasSingleMatchingStep(subTasks, 'synthesis', 'tts'),
        ),
      _ => false,
    };
  }

  bool _needsInlineCatCatchAction(catcatch.CatCatchTask task) {
    final state = TaskStateStyle.forDownload(task);
    return state == TaskStateStyle.selecting ||
        state == TaskStateStyle.confirming ||
        task.metadata[catcatch.CatCatchTask.webViewRecoveryRequiredKey] ==
            'true';
  }

  Widget _buildCatCatchCard(
    FlowSubTask subTask,
    List<catcatch.CatCatchTask> tasks,
    ColorScheme cs,
    AppLocalizations strings,
  ) {
    final hasUniqueCatCatchStep = flowHasSingleMatchingStep(
      subTasks,
      'catcatch',
      subTask.blockTypeKey,
    );
    final childIds = <String>{
      ...flowSubTaskTaskIds(subTask),
      if (hasUniqueCatCatchStep)
        ...tasks
            .where(
              (task) => task.metadata[flowTaskExecutionIdKey] == executionId,
            )
            .map((task) => task.id),
    }.toList(growable: false);
    if (childIds.isNotEmpty) {
      final children = <Widget>[];
      for (final id in childIds) {
        final child = tasks.where((task) => task.id == id).firstOrNull;
        if (child == null || !_needsInlineCatCatchAction(child)) continue;
        final needsBrowserRecovery =
            child.metadata[catcatch.CatCatchTask.webViewRecoveryRequiredKey] ==
                'true';
        children.add(
          KeyedSubtree(
            key: _isInitialTask(child.id, NotificationSource.catCatch)
                ? initialTaskRevealKey
                : null,
            child: CatCatchTaskCard(
              key: ValueKey('catcatch_${child.id}'),
              task: child,
              isUnread: false,
              isFlowManaged: true,
              now: now,
              inlineFlowAction: true,
              taskListViewportHeight: taskListViewportHeight,
              viewState: catCatchCardViewStates.putIfAbsent(
                child.id,
                () => CatCatchTaskCardViewState()
                  ..initialized =
                      _isInitialTask(child.id, NotificationSource.catCatch) ||
                          child.status == catcatch.TaskStatus.running ||
                          needsBrowserRecovery
                  ..expanded =
                      _isInitialTask(child.id, NotificationSource.catCatch) ||
                          child.status == catcatch.TaskStatus.running ||
                          needsBrowserRecovery,
              ),
            ),
          ),
        );
      }
      if (children.isNotEmpty) {
        return Column(
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0) const Divider(height: 1, indent: 48, endIndent: 12),
              child,
            ],
          ],
        );
      }
    }
    final task = tasks.where((t) => t.id == subTask.subTaskId).firstOrNull;
    if (task != null) {
      final needsBrowserRecovery =
          task.metadata[catcatch.CatCatchTask.webViewRecoveryRequiredKey] ==
              'true';
      return KeyedSubtree(
        key: _isInitialTask(task.id, NotificationSource.catCatch)
            ? initialTaskRevealKey
            : null,
        child: CatCatchTaskCard(
          key: ValueKey('catcatch_${task.id}'),
          task: task,
          isUnread: false,
          isFlowManaged: true,
          inlineFlowAction: _needsInlineCatCatchAction(task),
          taskListViewportHeight: taskListViewportHeight,
          viewState: catCatchCardViewStates.putIfAbsent(
            task.id,
            () => CatCatchTaskCardViewState()
              ..initialized =
                  _isInitialTask(task.id, NotificationSource.catCatch) ||
                      task.status == catcatch.TaskStatus.running ||
                      needsBrowserRecovery
              ..expanded =
                  _isInitialTask(task.id, NotificationSource.catCatch) ||
                      task.status == catcatch.TaskStatus.running ||
                      needsBrowserRecovery,
          ),
          now: now,
        ),
      );
    }
    return _buildFallbackCard(subTask, cs, strings);
  }

  Widget _buildFallbackCard(
    FlowSubTask subTask,
    ColorScheme cs,
    AppLocalizations strings,
  ) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 8, 8),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            _statusIcon(subTask.outcome, cs),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                subTask.blockLabel,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: cs.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.4),
              child: ConstrainedText(
                _stepLabel(subTask.outcome, strings),
                style: TextStyle(
                  fontSize: 12,
                  color: _stepState(subTask.outcome).color(cs),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full record view for one live task-flow execution.
List<Widget> _flowChildCards(
  BuildContext context,
  TaskFlowExecution execution,
  List<catcatch.CatCatchTask> catcatchTasks,
  List<BackgroundTask> backgroundTasks,
  List<SynthesisTask> synthesisTasks,
  AppLocalizations strings,
  DateTime Function()? now, {
  String? initialTaskId,
  NotificationSource? initialTaskSource,
  GlobalKey? initialTaskRevealKey,
  required Map<String, CatCatchTaskCardViewState> catCatchViewStates,
  required Map<String, BackgroundTaskCardViewState> backgroundViewStates,
  required Map<String, SynthesisTaskCardViewState> synthesisViewStates,
}) {
  var targetSource = initialTaskSource;
  if (targetSource == null && initialTaskId != null) {
    final matchingSources = <NotificationSource>[
      if (catcatchTasks.any((task) => task.id == initialTaskId))
        NotificationSource.catCatch,
      if (backgroundTasks.any((task) => task.id == initialTaskId))
        NotificationSource.backgroundTask,
      if (synthesisTasks.any((task) => task.id == initialTaskId))
        NotificationSource.synthesis,
    ];
    if (matchingSources.length == 1) targetSource = matchingSources.single;
  }
  bool isInitialTask(String taskId, NotificationSource source) =>
      initialTaskId == taskId && targetSource == source;
  List<T> targetFirst<T>(List<T> items, String Function(T) taskId) {
    if (initialTaskId == null) return items;
    final index = items.indexWhere((item) => taskId(item) == initialTaskId);
    if (index <= 0) return items;
    final target = items.removeAt(index);
    items.insert(0, target);
    return items;
  }

  bool isTargetStep(FlowSubTask step) {
    final targetId = initialTaskId;
    if (targetId == null) return false;
    final targetType = switch (targetSource) {
      NotificationSource.catCatch => 'catcatch',
      NotificationSource.backgroundTask => 'background',
      NotificationSource.synthesis => 'synthesis',
      _ => null,
    };
    if (targetType == null || !flowSubTaskMatchesType(step, targetType)) {
      return false;
    }
    if (flowSubTaskTaskIds(step).contains(targetId)) return true;
    return switch (targetSource) {
      NotificationSource.catCatch => catcatchTasks.any(
          (task) =>
              task.id == targetId &&
              task.metadata[flowTaskExecutionIdKey] == execution.id &&
              flowHasSingleMatchingStep(
                execution.subTasks,
                'catcatch',
                step.blockTypeKey,
              ),
        ),
      NotificationSource.backgroundTask => backgroundTasks.any(
          (task) =>
              task.id == targetId &&
              task.flowExecutionId == execution.id &&
              flowHasSingleMatchingStep(
                execution.subTasks,
                'background',
                task.type.name,
              ),
        ),
      NotificationSource.synthesis => synthesisTasks.any(
          (task) =>
              task.id == targetId &&
              task.customParams?[flowTaskExecutionIdKey] == execution.id &&
              flowHasSingleMatchingStep(
                execution.subTasks,
                'synthesis',
                'tts',
              ),
        ),
      _ => false,
    };
  }

  final cards = <Widget>[];
  final seen = <String>{};
  final orderedSteps = [...execution.subTasks];
  final targetStepIndex = orderedSteps.indexWhere(isTargetStep);
  if (targetStepIndex > 0) {
    orderedSteps.insert(0, orderedSteps.removeAt(targetStepIndex));
  }
  for (final step in orderedSteps) {
    final stepCards = <Widget>[];
    final directIds = flowSubTaskTaskIds(step);
    if (flowSubTaskMatchesType(step, 'catcatch')) {
      for (final task in targetFirst([...catcatchTasks], (task) => task.id)) {
        final ownedByStep = directIds.contains(task.id) ||
            (task.metadata[flowTaskExecutionIdKey] == execution.id &&
                flowHasSingleMatchingStep(
                  execution.subTasks,
                  'catcatch',
                  'catcatch',
                ));
        if (!ownedByStep || !seen.add('catcatch:${task.id}')) {
          continue;
        }
        final taskState = TaskStateStyle.forDownload(task);
        stepCards.add(
          Padding(
            key: isInitialTask(task.id, NotificationSource.catCatch)
                ? initialTaskRevealKey
                : null,
            padding: const EdgeInsets.only(top: 8),
            child: _withOpenFileAvailability(
              task.downloadedFilePath,
              (available) => CatCatchTaskCard(
                key: ValueKey('catcatch_${task.id}'),
                task: task,
                isUnread: false,
                isFlowManaged: true,
                showOpenFileAction: available,
                now: now,
                inlineFlowAction: taskState == TaskStateStyle.selecting ||
                    taskState == TaskStateStyle.confirming ||
                    task.metadata[
                            catcatch.CatCatchTask.webViewRecoveryRequiredKey] ==
                        'true',
                viewState: catCatchViewStates.putIfAbsent(
                  task.id,
                  () => CatCatchTaskCardViewState()
                    ..initialized = true
                    ..expanded = true,
                ),
              ),
            ),
          ),
        );
      }
    }
    if (flowSubTaskMatchesType(step, 'background')) {
      for (final task in targetFirst([...backgroundTasks], (task) => task.id)) {
        final ownedByStep = directIds.contains(task.id) ||
            (task.flowExecutionId == execution.id &&
                flowHasSingleMatchingStep(
                  execution.subTasks,
                  'background',
                  task.type.name,
                ));
        if (!ownedByStep || !seen.add('background:${task.id}')) {
          continue;
        }
        stepCards.add(
          Padding(
            key: isInitialTask(task.id, NotificationSource.backgroundTask)
                ? initialTaskRevealKey
                : null,
            padding: const EdgeInsets.only(top: 8),
            child: _withOpenFileAvailability(
              task.downloadedFilePath,
              (available) => BackgroundTaskCard(
                key: ValueKey('bg_${task.id}'),
                task: task,
                isUnread: false,
                isFlowManaged: true,
                showOpenFileAction: available,
                flowBlockTypeKey: step.blockTypeKey,
                now: now,
                viewState: backgroundViewStates.putIfAbsent(
                  task.id,
                  () => BackgroundTaskCardViewState()
                    ..initialized = true
                    ..expanded = true,
                ),
              ),
            ),
          ),
        );
      }
    }
    if (flowSubTaskMatchesType(step, 'synthesis')) {
      for (final task in targetFirst([...synthesisTasks], (task) => task.id)) {
        final ownedByStep = directIds.contains(task.id) ||
            (task.customParams?[flowTaskExecutionIdKey] == execution.id &&
                flowHasSingleMatchingStep(
                  execution.subTasks,
                  'synthesis',
                  'tts',
                ));
        if (!ownedByStep || !seen.add('synthesis:${task.id}')) {
          continue;
        }
        stepCards.add(
          Padding(
            key: isInitialTask(task.id, NotificationSource.synthesis)
                ? initialTaskRevealKey
                : null,
            padding: const EdgeInsets.only(top: 8),
            child: _withOpenFileAvailability(
              task.downloadedFilePath,
              (available) => SynthesisTaskCard(
                key: ValueKey('tts_${task.id}'),
                task: task,
                isUnread: false,
                isFlowManaged: true,
                showOpenFileAction: available,
                now: now,
                viewState: synthesisViewStates.putIfAbsent(
                  task.id,
                  () => SynthesisTaskCardViewState()
                    ..initialized = true
                    ..expanded = true,
                ),
              ),
            ),
          ),
        );
      }
    }
    if (stepCards.isNotEmpty) {
      cards.add(
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            strings.taskFlowCheckpointMappedStep(step.blockLabel),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      );
      cards.addAll(stepCards);
    }
  }
  return cards;
}

class TaskFlowDetailsPage extends ConsumerStatefulWidget {
  final Map<String, CatCatchTaskCardViewState>? catCatchViewStates;

  const TaskFlowDetailsPage({
    this.catCatchViewStates,
    super.key,
    required this.executionId,
    this.now,
    this.initialTaskId,
    this.initialTaskSource,
  });

  final String executionId;
  final DateTime Function()? now;
  final String? initialTaskId;
  final NotificationSource? initialTaskSource;

  @override
  ConsumerState<TaskFlowDetailsPage> createState() =>
      _TaskFlowDetailsPageState();
}

class _TaskFlowDetailsPageState extends ConsumerState<TaskFlowDetailsPage> {
  final GlobalKey _initialTaskRevealKey = GlobalKey();
  final Map<String, CatCatchTaskCardViewState> _catCatchViewStates = {};
  final Map<String, BackgroundTaskCardViewState> _backgroundViewStates = {};
  final Map<String, SynthesisTaskCardViewState> _synthesisViewStates = {};
  bool _initialTaskRevealScheduled = false;
  bool _initialTaskRevealComplete = false;

  @override
  void didUpdateWidget(covariant TaskFlowDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTaskId != widget.initialTaskId ||
        oldWidget.initialTaskSource != widget.initialTaskSource) {
      _initialTaskRevealScheduled = false;
      _initialTaskRevealComplete = false;
    }
  }

  void _scheduleInitialTaskReveal() {
    if (widget.initialTaskId == null ||
        _initialTaskRevealScheduled ||
        _initialTaskRevealComplete) {
      return;
    }
    _initialTaskRevealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialTaskRevealScheduled = false;
      if (!mounted) return;
      final target = _initialTaskRevealKey.currentContext;
      if (target != null && target.mounted) {
        _initialTaskRevealComplete = true;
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

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final execution = ref.watch(
      taskFlowExecutionsProvider.select(
        (items) =>
            items.where((item) => item.id == widget.executionId).firstOrNull,
      ),
    );
    final catcatchTasks = ref.watch(catcatchTasksProvider);
    final backgroundTasks = ref.watch(backgroundTasksProvider);
    final synthesisTasks = ref.watch(taskListProvider);
    if (execution == null) {
      return Scaffold(
        appBar: AppBar(title: Text(strings.taskFlowDetails)),
        body: Center(child: Text(strings.taskFlowDetailsUnavailable)),
      );
    }
    final childTaskCards = _flowChildCards(
      context,
      execution,
      catcatchTasks,
      backgroundTasks,
      synthesisTasks,
      strings,
      widget.now,
      initialTaskId: widget.initialTaskId,
      initialTaskSource: widget.initialTaskSource,
      initialTaskRevealKey: _initialTaskRevealKey,
      catCatchViewStates: widget.catCatchViewStates ?? _catCatchViewStates,
      backgroundViewStates: _backgroundViewStates,
      synthesisViewStates: _synthesisViewStates,
    );
    final prioritizeNotificationChild = widget.initialTaskId != null &&
        const {
          NotificationSource.catCatch,
          NotificationSource.backgroundTask,
          NotificationSource.synthesis,
        }.contains(widget.initialTaskSource);
    _scheduleInitialTaskReveal();
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        title: Text(strings.taskFlowDetails),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                execution.flowName,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                strings.taskFlowTechnicalStatus(
                  _executionLabel(execution.status, strings),
                ),
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (execution.error?.trim().isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _safeFlowError(execution.error!),
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: cs.error),
                  ),
                ),
              if (prioritizeNotificationChild && childTaskCards.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...childTaskCards,
              ],
              const SizedBox(height: 16),
              Text(
                strings.taskFlowDetailsProgress,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final step in execution.subTasks) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _statusIcon(step.outcome, cs),
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(step.blockLabel),
                      Text(
                        _stepLabel(step.outcome, strings),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: _stepState(step.outcome).color(cs),
                            ),
                      ),
                    ],
                  ),
                ),
              ],
              if (execution.subTasks.any((step) => step.result != null) ||
                  execution.subTasks.any(
                    (step) => step.childOperations.isNotEmpty,
                  ) ||
                  execution.initialInputs.isNotEmpty ||
                  execution.inputFileName != null ||
                  execution.inputText.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  strings.taskFlowDetailsFiles,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                _FlowCheckpointDetails(
                  execution: execution,
                  catcatchTasks: catcatchTasks,
                  backgroundTasks: backgroundTasks,
                  synthesisTasks: synthesisTasks,
                  showTitle: false,
                ),
              ],
              if (!prioritizeNotificationChild &&
                  childTaskCards.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...childTaskCards,
              ],
              const SizedBox(height: 12),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(strings.taskFlowTechnicalDetails),
                children: [
                  SelectableText(
                    strings.taskFlowTechnicalIds(
                      execution.id,
                      execution.flowId,
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(
                            text:
                                '${strings.taskFlowTechnicalIds(execution.id, execution.flowId)}\n${strings.taskFlowTechnicalStatus(_executionLabel(execution.status, strings))}',
                          ),
                        );
                        if (context.mounted) {
                          StroomFeedback.show(context,
                              content: Text(strings.taskFlowDetailsCopied),
                              kind: IslandFeedbackKind.success);
                        }
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: Text(strings.taskFlowDetailsCopySafe),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool _canRetry(FlowExecutionStatus status) => const [
      FlowExecutionStatus.failed,
      FlowExecutionStatus.interrupted,
      FlowExecutionStatus.cancelled,
    ].contains(status);

TaskStateStyle _stepState(FlowStepOutcome outcome) => switch (outcome) {
      FlowStepOutcome.pending => TaskStateStyle.waiting,
      FlowStepOutcome.running => TaskStateStyle.running,
      FlowStepOutcome.paused => TaskStateStyle.paused,
      FlowStepOutcome.succeeded => TaskStateStyle.completed,
      FlowStepOutcome.failed => TaskStateStyle.failed,
      FlowStepOutcome.skipped => TaskStateStyle.skipped,
      FlowStepOutcome.cancelled => TaskStateStyle.cancelled,
      FlowStepOutcome.interrupted => TaskStateStyle.interrupted,
    };

Widget _statusIcon(FlowStepOutcome outcome, ColorScheme cs) {
  final state = _stepState(outcome);
  return Icon(state.icon, color: state.color(cs), size: 20);
}

String _executionLabel(FlowExecutionStatus status, AppLocalizations strings) =>
    switch (status) {
      FlowExecutionStatus.waiting => strings.taskFlowCardWaiting,
      FlowExecutionStatus.running => strings.taskFlowCardRunning,
      FlowExecutionStatus.paused => strings.taskFlowCardPaused,
      FlowExecutionStatus.completed => strings.taskFlowCardCompleted,
      FlowExecutionStatus.failed => strings.taskFlowCardFailed,
      FlowExecutionStatus.cancelled => strings.taskFlowCardCanceled,
      FlowExecutionStatus.interrupted => strings.taskFlowCardInterrupted,
    };

String _safeFlowError(String error) {
  final withoutFileUris = error.replaceAll(
    RegExp(r'file:(?://)?[^\s,;)]*', caseSensitive: false),
    '[file]',
  );
  final withoutUrlSecrets = withoutFileUris.replaceAllMapped(
    RegExp(r'https?://[^\s,;)]*', caseSensitive: false),
    (match) {
      final uri = Uri.tryParse(match.group(0)!);
      if (uri == null) return '[url]';
      return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    },
  );
  final withoutQuotedPaths = withoutUrlSecrets.replaceAll(
    RegExp(r'''["']([^"']*(?:/|\\)[^"']*)["']'''),
    '[file]',
  );
  return withoutQuotedPaths.replaceAll(
    RegExp(r'(?<![:/])(?:[A-Za-z]:[\\/]|/)[^,;)\n]+'),
    '[file]',
  );
}

String _stepLabel(FlowStepOutcome outcome, AppLocalizations strings) =>
    switch (outcome) {
      FlowStepOutcome.pending => strings.taskFlowCardWaiting,
      FlowStepOutcome.running => strings.taskFlowCardRunning,
      FlowStepOutcome.paused => strings.taskFlowCardPaused,
      FlowStepOutcome.succeeded => strings.taskFlowCardCompleted,
      FlowStepOutcome.failed => strings.taskFlowCardFailed,
      FlowStepOutcome.skipped => strings.taskFlowCardSucceeded,
      FlowStepOutcome.cancelled => strings.taskFlowCardCanceled,
      FlowStepOutcome.interrupted => strings.taskFlowCardInterrupted,
    };
