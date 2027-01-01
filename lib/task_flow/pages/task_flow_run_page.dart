import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/widgets/island_feedback.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../../pages/unified_task_list/task_flow_card.dart';
import '../providers/task_flow_execution_provider.dart';
import '../services/task_flow_execution_service.dart';
import '../../l10n/app_localizations.dart';

import '../../widgets/constrained_text.dart';

/// A direct entry to the records created by one launch.
class TaskFlowRunPage extends ConsumerWidget {
  final List<String> executionIds;

  const TaskFlowRunPage({super.key, required this.executionIds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final restoreStatus = ref.watch(taskFlowExecutionRestoreStatusProvider);
    final executions = ref
        .watch(taskFlowExecutionsProvider)
        .where((execution) => executionIds.contains(execution.id))
        .toList();
    final finished =
        executions.where((execution) => execution.isTerminal).length;
    final batchId = executions
        .map((execution) => execution.batchId)
        .whereType<String>()
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        scrolledUnderElevation: 0,
        title: ConstrainedText(
          AppLocalizations.of(context)!.taskFlowUiRunTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (restoreStatus == FlowExecutionRestoreStatus.ready &&
              batchId != null &&
              finished < executions.length)
            TextButton(
              style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error),
              onPressed: () async {
                try {
                  await ref
                      .read(taskFlowExecutionServiceProvider)
                      .cancelBatch(batchId);
                } catch (error) {
                  if (context.mounted)
                    StroomFeedback.show(context,
                        content: Text(error.toString()),
                        kind: IslandFeedbackKind.error);
                }
              },
              child: ConstrainedText(
                AppLocalizations.of(context)!.taskFlowUiCancelBatch,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
      body: restoreStatus != FlowExecutionRestoreStatus.ready
          ? Center(
              child: Text(
                restoreStatus == FlowExecutionRestoreStatus.restoring
                    ? AppLocalizations.of(context)!.taskFlowUiRestoringRecords
                    : AppLocalizations.of(context)!.taskFlowUiRecordsPaused,
              ),
            )
          : executions.isEmpty
              ? Center(
                  child: Text(
                    AppLocalizations.of(context)!.taskFlowUiRecordsCleared,
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) => Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: ListView(
                        key: const ValueKey('task_flow_run_list'),
                        children: [
                          if (executions.length > 1 &&
                              executions
                                      .map((e) => e.flowName)
                                      .toSet()
                                      .length ==
                                  1)
                            Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 12, 16, 4),
                                child: Text(executions.first.flowName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium)),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                            child: Text(
                              AppLocalizations.of(context)!
                                      .taskFlowUiRunSummary(
                                    finished,
                                    executionIds.length,
                                  ) +
                                  (executions.length < executionIds.length
                                      ? AppLocalizations.of(context)!
                                          .taskFlowUiClearedRecordCount(
                                          executionIds.length -
                                              executions.length,
                                        )
                                      : ''),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant),
                            ),
                          ),
                          for (final execution in executions)
                            TaskFlowCard(
                              key: ValueKey(execution.id),
                              execution: execution,
                              taskListViewportHeight: constraints.maxHeight,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
    );
  }
}
