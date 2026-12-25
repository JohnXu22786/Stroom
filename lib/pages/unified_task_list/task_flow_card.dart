import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../catcatch/models/catcatch_task.dart' as catcatch;
import '../../l10n/app_localizations.dart';
import '../../catcatch/providers/catcatch_provider.dart';
import '../../providers/background_task_provider.dart';
import '../../providers/task_provider.dart';
import '../../providers/task_provider_shared.dart';
import '../../task_flow/models/task_flow_execution.dart';
import '../../task_flow/models/flow_payload.dart';
import '../../task_flow/providers/task_flow_execution_provider.dart';
import '../../task_flow/services/task_flow_execution_service.dart';
import '../../task_flow/services/task_flow_validator.dart';
import '../../task_flow/pages/task_flow_builder_page.dart';
import '../../task_flow/pages/task_flow_run_page.dart';
import '../../task_flow/providers/task_flow_provider.dart';
import 'file_opener.dart';
import 'background_task_card.dart';
import 'catcatch_task_card.dart';
import 'synthesis_task_card.dart';
import 'task_utils.dart';

import '../../widgets/constrained_text.dart';

/// Card for a task flow execution in the unified task list.
///
/// Watches the execution provider DIRECTLY (not via parent prop) so
/// subTaskId updates from the execution service are always reflected.
class TaskFlowCardViewState {
  bool expanded = false;
  bool initialized = false;
}

class TaskFlowCard extends ConsumerStatefulWidget {
  final TaskFlowExecution execution;
  final bool isUnread;
  final double? taskListViewportHeight;
  final TaskFlowCardViewState? viewState;

  const TaskFlowCard({
    super.key,
    required this.execution,
    this.isUnread = false,
    this.taskListViewportHeight,
    this.viewState,
  });

  @override
  ConsumerState<TaskFlowCard> createState() => _TaskFlowCardState();
}

class _TaskFlowCardState extends ConsumerState<TaskFlowCard> {
  late TaskFlowCardViewState _viewState;
  bool get _expanded => _viewState.expanded;
  set _expanded(bool value) => _viewState.expanded = value;
  final Map<String, CatCatchTaskCardViewState> _catCatchCardViewStates = {};

  @override
  void initState() {
    super.initState();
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
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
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

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: widget.isUnread ? cs.primary : cs.outlineVariant,
          width: widget.isUnread ? 1 : 0.5,
        ),
      ),
      child: Column(
        children: [
          // ── Header (always visible) ──
          InkWell(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(16),
              bottom: Radius.circular(0),
            ),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  _flowStatusIcon(execution, cs),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: cs.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                strings.taskFlowCardTag,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: cs.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Flexible(
                              child: ConstrainedText(
                                execution.flowName,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_executionLabel(execution.status, strings)} · ${_progressText(subTasks, strings)}',
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        // Queued badge: the flow is alive but its current
                        // block is waiting for scheduler resources.
                        if (execution.queued) ...[
                          const SizedBox(height: 2),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.orange.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              strings.taskFlowCardQueued,
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.orange.shade800,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    color: cs.onSurfaceVariant,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),

          // ── Expanded: nested real task cards ──
          if (_expanded) ...[
            _ExpandedContent(
              subTasks: subTasks,
              executionId: execution.id,
              executionStatus: execution.status,
              taskListViewportHeight: widget.taskListViewportHeight,
              catCatchCardViewStates: _catCatchCardViewStates,
            ),
            if (execution.error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: Text(
                  _safeFlowError(execution.error!),
                  style: TextStyle(color: cs.error, fontSize: 12),
                ),
              ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // Flow status icon
  // ===========================================================================

  Widget _flowStatusIcon(TaskFlowExecution execution, ColorScheme cs) {
    return switch (execution.status) {
      FlowExecutionStatus.running => SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2.5, color: cs.primary),
        ),
      FlowExecutionStatus.completed => const Icon(
          Icons.check_circle,
          size: 20,
          color: Colors.green,
        ),
      FlowExecutionStatus.failed => Icon(
          Icons.error,
          size: 20,
          color: cs.error,
        ),
      FlowExecutionStatus.paused => const Icon(
          Icons.pause_circle,
          size: 20,
          color: Colors.orange,
        ),
      FlowExecutionStatus.cancelled => Icon(
          Icons.cancel_outlined,
          size: 20,
          color: cs.onSurfaceVariant,
        ),
      FlowExecutionStatus.interrupted => const Icon(
          Icons.warning_amber,
          size: 20,
          color: Colors.orange,
        ),
      FlowExecutionStatus.waiting => Icon(
          Icons.hourglass_empty,
          size: 20,
          color: cs.onSurfaceVariant,
        ),
    };
  }

  String _progressText(List<FlowSubTask> subTasks, AppLocalizations strings) {
    final done = subTasks
        .where((step) => step.outcome == FlowStepOutcome.succeeded)
        .length;
    final details = <String>[
      strings.taskFlowCardCompletedProgress(done, subTasks.length),
    ];
    for (final (outcome, label) in [
      (FlowStepOutcome.failed, strings.taskFlowCardFailedLabel),
      (FlowStepOutcome.skipped, strings.taskFlowCardSkippedLabel),
      (FlowStepOutcome.cancelled, strings.taskFlowCardCancelledLabel),
      (FlowStepOutcome.interrupted, strings.taskFlowCardInterruptedLabel),
    ]) {
      final count = subTasks.where((step) => step.outcome == outcome).length;
      if (count > 0) details.add(strings.taskFlowCardCountLabel(count, label));
    }
    return details.join(' · ');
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

  const _FlowCheckpointDetails({
    required this.execution,
    required this.catcatchTasks,
    required this.backgroundTasks,
    required this.synthesisTasks,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final completed = execution.subTasks
        .where((step) =>
            step.outcome == FlowStepOutcome.succeeded && step.result != null)
        .toList(growable: false);
    final lastCompleted = completed.isEmpty ? null : completed.last;
    final mappedFailure = execution.subTasks
        .where((step) =>
            step.childOperations.isNotEmpty &&
            step.childOperations.any((child) =>
                child.outcome == FlowStepOutcome.failed ||
                child.outcome == FlowStepOutcome.pending ||
                child.outcome == FlowStepOutcome.interrupted))
        .firstOrNull;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: cs.outlineVariant, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.taskFlowCheckpointTitle,
              style: TextStyle(
                color: cs.onSurface,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (lastCompleted != null) ...[
              const SizedBox(height: 8),
              Text(
                strings.taskFlowCheckpointLastSuccess(lastCompleted.blockLabel),
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
              _payloadRows(
                context,
                ref,
                lastCompleted,
                lastCompleted.result!,
                null,
              ),
            ] else if (execution.initialInputs.isNotEmpty ||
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
                        ? execution.inputFileName!.trim()
                        : _safeSource(execution.inputText, 0),
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                  ),
                ),
              for (final (i, input)
                  in _allInputs(execution.initialInputs).indexed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _inputLabel(input, i),
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                  ),
                ),
            ],
            if (mappedFailure != null) ...[
              const SizedBox(height: 10),
              Text(
                strings.taskFlowCheckpointMappedStep(mappedFailure.blockLabel),
                style: TextStyle(
                  color: cs.onSurface,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final child in mappedFailure.childOperations)
                _childRow(context, ref, mappedFailure, child),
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
    FlowChildOperation child,
  ) {
    final strings = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final source = _safeSource(child.input, child.sourceIndex);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _statusIcon(child.outcome, cs),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  strings.taskFlowCheckpointItem(child.sourceIndex + 1, source),
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                ),
              ),
              Text(
                _stepLabel(child.outcome, strings),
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
          if (child.result != null)
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: _payloadRows(context, ref, step, child.result!, child),
            ),
        ],
      ),
    );
  }

  Widget _statusIcon(FlowStepOutcome outcome, ColorScheme cs) =>
      switch (outcome) {
        FlowStepOutcome.running => SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
          ),
        FlowStepOutcome.succeeded => const Icon(
            Icons.check_circle,
            size: 16,
            color: Colors.green,
          ),
        FlowStepOutcome.failed => Icon(Icons.error, size: 16, color: cs.error),
        FlowStepOutcome.paused => const Icon(
            Icons.pause_circle,
            size: 16,
            color: Colors.orange,
          ),
        FlowStepOutcome.skipped => Icon(
            Icons.skip_next,
            size: 16,
            color: cs.onSurfaceVariant,
          ),
        FlowStepOutcome.cancelled => Icon(
            Icons.cancel_outlined,
            size: 16,
            color: cs.onSurfaceVariant,
          ),
        FlowStepOutcome.interrupted => const Icon(
            Icons.warning_amber,
            size: 16,
            color: Colors.orange,
          ),
        FlowStepOutcome.pending => Icon(
            Icons.hourglass_empty,
            size: 16,
            color: cs.onSurfaceVariant,
          ),
      };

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
                _collectionItemLabel(
                  step,
                  i,
                  child,
                  strings,
                ),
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
              _safeFlowError(payload.text),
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
        ? payload.fileName!.trim()
        : _safeSource(reference, child?.sourceIndex ?? 0);
    final typeLabel = payload.mimeType ?? payload.type.name;
    return FutureBuilder<bool>(
      future: _isAvailable(ref, step, child, payload),
      builder: (context, snapshot) {
        final available = snapshot.data == true;
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Icon(Icons.insert_drive_file_outlined,
                  size: 16, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(displayName,
                        style: TextStyle(color: cs.onSurface, fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    Text(
                      available
                          ? typeLabel
                          : strings.taskFlowCheckpointUnavailable(typeLabel),
                      style: TextStyle(
                        color: available ? cs.onSurfaceVariant : cs.error,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              if (available)
                IconButton(
                  tooltip: strings.unifiedTaskOpenFile,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  onPressed: () => _open(context, ref, step, child, payload),
                ),
              if (snapshot.connectionState == ConnectionState.waiting)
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

  FlowChildOperation? _childForOutput(
    FlowSubTask step,
    int itemIndex,
  ) {
    final completed = step.childOperations
        .where((operation) =>
            operation.outcome == FlowStepOutcome.succeeded &&
            operation.result != null)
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
    return ref
        .read(taskFlowExecutionServiceProvider)
        .checkpointArtifactIsReadable(
          execution.id,
          _blockId(step),
          payload,
        );
  }

  String _blockId(FlowSubTask step) {
    final index =
        execution.subTasks.indexWhere((candidate) => candidate.id == step.id);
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
    return catcatchTasks.any((task) =>
            task.id == taskId && task.downloadedFilePath == reference) ||
        backgroundTasks.any((task) =>
            task.id == taskId && task.downloadedFilePath == reference) ||
        synthesisTasks.any((task) =>
            task.id == taskId && task.downloadedFilePath == reference);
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.taskFlowCheckpointMissingFile(
              payload.fileName ?? strings.taskFlowCheckpointUnknownFile,
            )),
          ),
        );
      }
      return;
    }
    if (context.mounted)
      await openFile(payload.fileReference!, context,
          checkpoint: payload.temporaryArtifact,
          expectedVersion: payload.fileVersion);
  }

  List<FlowRunInput> _allInputs(List<FlowRunInput> inputs) => [
        for (final input in inputs)
          if (input.childInputs.isEmpty)
            input
          else
            ..._allInputs(input.childInputs),
      ];

  String _inputLabel(FlowRunInput input, int index) {
    final name = input.fileName?.trim();
    return name?.isNotEmpty == true
        ? name!
        : _safeSource(input.text, input.sourceIndex ?? index);
  }

  String _safeSource(String input, int index) {
    final uri = Uri.tryParse(input);
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    }
    if (!input.contains('/') && !input.contains(r'\')) return '#${index + 1}';
    final name = input
        .split(RegExp(r'[/\\]'))
        .where((part) => part.isNotEmpty)
        .lastOrNull;
    return name?.isNotEmpty == true ? name! : '#${index + 1}';
  }
}

// The checkpoint action verifies ownership before opening. Do not offer
// a second action on the child that treats the same path as a library file.
bool isTemporaryFlowOutput(FlowSubTask step, String? reference) {
  if (reference == null) return false;
  bool matches(FlowPayload? value) =>
      value?.temporaryArtifact?.reference == reference ||
      (value?.items?.any(matches) ?? false);
  return matches(step.result) ||
      step.childOperations.any((child) => matches(child.result));
}

class _ExpandedContent extends ConsumerWidget {
  final List<FlowSubTask> subTasks;
  final String executionId;
  final FlowExecutionStatus executionStatus;
  final double? taskListViewportHeight;
  final Map<String, CatCatchTaskCardViewState> catCatchCardViewStates;

  const _ExpandedContent({
    required this.subTasks,
    required this.executionId,
    required this.executionStatus,
    required this.taskListViewportHeight,
    required this.catCatchCardViewStates,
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
        if (execution != null &&
            (execution.subTasks.any((step) => step.result != null) ||
                execution.subTasks
                    .any((step) => step.childOperations.isNotEmpty) ||
                execution.initialInputs.isNotEmpty ||
                execution.inputFileName != null ||
                execution.inputText.isNotEmpty))
          _FlowCheckpointDetails(
            execution: execution,
            catcatchTasks: catcatchTasks,
            backgroundTasks: backgroundTasks,
            synthesisTasks: synthesisTasks,
          ),
        for (int i = 0; i < subTasks.length; i++)
          _buildSubTaskCard(
            subTasks[i],
            catcatchTasks,
            backgroundTasks,
            synthesisTasks,
            cs,
            strings,
          ),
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
                    icon: const Icon(Icons.stop, size: 18),
                    label: ConstrainedText(
                      strings.taskFlowCardCancelFlow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (restoreReady &&
                    [
                      FlowExecutionStatus.failed,
                      FlowExecutionStatus.interrupted,
                      FlowExecutionStatus.cancelled,
                    ].contains(executionStatus))
                  TextButton.icon(
                    onPressed: () => _confirmRetry(context, ref),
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
                if (restoreReady && hasBatchWork)
                  TextButton.icon(
                    onPressed: () => _control(
                      context,
                      () => ref
                          .read(taskFlowExecutionServiceProvider)
                          .cancelBatch(execution.batchId!),
                    ),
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
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _control(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error) {
      if (context.mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  void _confirmRetry(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context)!;
    final execution = ref
        .read(taskFlowExecutionsProvider)
        .where((e) => e.id == executionId)
        .firstOrNull;
    if (execution == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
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

  Future<void> _retry(
    BuildContext context,
    WidgetRef ref,
    TaskFlowExecution execution, {
    required bool useLatest,
  }) async {
    final input = FlowRunInput(
      text: execution.inputText,
      durationSec: execution.inputDurationSec,
      fileName: execution.inputFileName,
      mimeType: execution.inputMimeType,
      ownedStoragePath: execution.inputStoragePath,
      manifestStoragePath: execution.inputManifestStoragePath,
      manifestType: execution.inputManifestType,
      fileVersion: execution.inputFileVersion,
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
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
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(message)));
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
    List<BackgroundTask> backgroundTasks,
    List<SynthesisTask> synthesisTasks,
    ColorScheme cs,
    AppLocalizations strings,
  ) {
    if ([
      FlowStepOutcome.skipped,
      FlowStepOutcome.cancelled,
      FlowStepOutcome.interrupted,
    ].contains(subTask.outcome)) {
      return _buildFallbackCard(subTask, cs, strings);
    }
    switch (subTask.subTaskType) {
      case 'catcatch':
        return _buildCatCatchCard(subTask, catcatchTasks, cs, strings);
      case 'background':
        return _buildBackgroundCard(subTask, backgroundTasks, cs, strings);
      case 'synthesis':
        return _buildSynthesisCard(subTask, synthesisTasks, cs, strings);
      default:
        return _buildFallbackCard(subTask, cs, strings);
    }
  }

  Widget _buildCatCatchCard(
    FlowSubTask subTask,
    List<catcatch.CatCatchTask> tasks,
    ColorScheme cs,
    AppLocalizations strings,
  ) {
    final childIds = subTask.childOperations
        .map((child) => child.taskId)
        .whereType<String>()
        .toList(growable: false);
    if (childIds.isNotEmpty) {
      final children = <Widget>[];
      for (final id in childIds) {
        final child = tasks.where((task) => task.id == id).firstOrNull;
        if (child == null) continue;
        children.add(
          CatCatchTaskCard(
            key: ValueKey('catcatch_${child.id}'),
            task: isTemporaryFlowOutput(subTask, child.downloadedFilePath)
                ? child.copyWith(clearDownloadedFilePath: true)
                : child,
            isUnread: false,
            isFlowManaged: true,
            taskListViewportHeight: taskListViewportHeight,
            viewState: catCatchCardViewStates.putIfAbsent(
              child.id,
              CatCatchTaskCardViewState.new,
            ),
          ),
        );
      }
      if (children.isNotEmpty) return Column(children: children);
    }
    final task = tasks.where((t) => t.id == subTask.subTaskId).firstOrNull;
    if (task != null) {
      return CatCatchTaskCard(
        key: ValueKey('catcatch_${task.id}'),
        task: isTemporaryFlowOutput(subTask, task.downloadedFilePath)
            ? task.copyWith(clearDownloadedFilePath: true)
            : task,
        isUnread: false,
        isFlowManaged: true,
        taskListViewportHeight: taskListViewportHeight,
        viewState: catCatchCardViewStates.putIfAbsent(
          task.id,
          CatCatchTaskCardViewState.new,
        ),
      );
    }
    return _buildFallbackCard(subTask, cs, strings);
  }

  Widget _buildBackgroundCard(
    FlowSubTask subTask,
    List<BackgroundTask> tasks,
    ColorScheme cs,
    AppLocalizations strings,
  ) {
    final task = tasks.where((t) => t.id == subTask.subTaskId).firstOrNull;
    if (task != null) {
      return BackgroundTaskCard(
        key: ValueKey('bg_${task.id}'),
        task: isTemporaryFlowOutput(subTask, task.downloadedFilePath)
            ? task.copyWith(clearDownloadedFilePath: true)
            : task,
        isUnread: false,
        isFlowManaged: true,
        flowBlockTypeKey: subTask.blockTypeKey,
      );
    }
    return _buildFallbackCard(subTask, cs, strings);
  }

  Widget _buildSynthesisCard(
    FlowSubTask subTask,
    List<SynthesisTask> tasks,
    ColorScheme cs,
    AppLocalizations strings,
  ) {
    final task = tasks.where((t) => t.id == subTask.subTaskId).firstOrNull;
    if (task != null) {
      return SynthesisTaskCard(
        key: ValueKey('synth_${task.id}'),
        task: isTemporaryFlowOutput(subTask, task.downloadedFilePath)
            ? task.copyWith(clearDownloadedFilePath: true)
            : task,
        isUnread: false,
        isFlowManaged: true,
      );
    }
    return _buildFallbackCard(subTask, cs, strings);
  }

  Widget _buildFallbackCard(
    FlowSubTask subTask,
    ColorScheme cs,
    AppLocalizations strings,
  ) {
    final isInitializing = subTask.outcome == FlowStepOutcome.pending;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: cs.outlineVariant, width: 0.5),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              _statusIcon(subTask.outcome, cs),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subTask.blockLabel,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurface,
                      ),
                    ),
                    if (isInitializing)
                      Text(
                        strings.taskFlowCardWaiting,
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (!isInitializing)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.4,
                  ),
                  child: ConstrainedText(
                    _stepLabel(subTask.outcome, strings),
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusIcon(FlowStepOutcome outcome, ColorScheme cs) =>
      switch (outcome) {
        FlowStepOutcome.running => SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
          ),
        FlowStepOutcome.succeeded => const Icon(
            Icons.check_circle,
            size: 16,
            color: Colors.green,
          ),
        FlowStepOutcome.failed => Icon(Icons.error, size: 16, color: cs.error),
        FlowStepOutcome.paused => const Icon(
            Icons.pause_circle,
            size: 16,
            color: Colors.orange,
          ),
        FlowStepOutcome.skipped => Icon(
            Icons.skip_next,
            size: 16,
            color: cs.onSurfaceVariant,
          ),
        FlowStepOutcome.cancelled => Icon(
            Icons.cancel_outlined,
            size: 16,
            color: cs.onSurfaceVariant,
          ),
        FlowStepOutcome.interrupted => const Icon(
            Icons.warning_amber,
            size: 16,
            color: Colors.orange,
          ),
        FlowStepOutcome.pending => Icon(
            Icons.hourglass_empty,
            size: 16,
            color: cs.onSurfaceVariant,
          ),
      };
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
