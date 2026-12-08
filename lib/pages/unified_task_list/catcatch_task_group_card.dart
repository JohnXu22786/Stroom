import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../catcatch/models/catcatch_task.dart';
import '../../catcatch/providers/catcatch_provider.dart';
import '../../l10n/app_localizations.dart';

class CatCatchTaskGroupCard extends ConsumerStatefulWidget {
  final CatCatchTask task;
  final bool isUnread;

  const CatCatchTaskGroupCard({
    super.key,
    required this.task,
    this.isUnread = false,
  });

  @override
  ConsumerState<CatCatchTaskGroupCard> createState() =>
      _CatCatchTaskGroupCardState();
}

class _CatCatchTaskGroupCardState extends ConsumerState<CatCatchTaskGroupCard> {
  bool _expanded = true;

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
    final statusColor = switch (widget.task.status) {
      TaskStatus.running => Colors.blue,
      TaskStatus.completed => Colors.green,
      TaskStatus.failed => Colors.red,
      TaskStatus.paused => Colors.orange,
      TaskStatus.waiting => Colors.purple,
    };
    final completed = children
        .where((task) => task.status == TaskStatus.completed)
        .length;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: widget.isUnread
              ? colorScheme.primary
              : colorScheme.outlineVariant,
          width: 0.5,
        ),
      ),
      child: Column(
        children: [
          ListTile(
            leading: Icon(Icons.folder_copy_outlined, color: statusColor),
            title: Text(widget.task.title),
            subtitle: Text(
              '${_statusLabel(widget.task.status, strings)} · $completed/${children.length}',
              style: TextStyle(color: statusColor),
            ),
            trailing: IconButton(
              tooltip: _expanded ? 'Collapse' : 'Expand',
              icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
              onPressed: () => setState(() => _expanded = !_expanded),
            ),
            onTap: () => setState(() => _expanded = !_expanded),
          ),
          if (widget.task.error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.task.error!,
                  style: TextStyle(color: colorScheme.error),
                ),
              ),
            ),
          if (_expanded) ...[
            for (var i = 0; i < children.length; i++)
              _ChildTaskRow(index: i + 1, task: children[i]),
          ],
          Padding(
            padding: const EdgeInsets.only(right: 12, bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (widget.task.status == TaskStatus.running)
                  TextButton.icon(
                    onPressed: () => ref
                        .read(catcatchTasksProvider.notifier)
                        .pauseTaskGroup(widget.task.id),
                    icon: const Icon(Icons.pause),
                    label: Text(strings.catcatchPauseDownload),
                  ),
                if (widget.task.status == TaskStatus.paused)
                  TextButton.icon(
                    onPressed: () => ref
                        .read(catcatchTasksProvider.notifier)
                        .resumeTaskGroup(widget.task.id),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(strings.catcatchResumeDownload),
                  ),
                if (widget.task.status == TaskStatus.failed)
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
                  icon: const Icon(Icons.delete_outline),
                  label: Text(strings.unifiedTaskDelete),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(TaskStatus status, AppLocalizations strings) =>
      switch (status) {
        TaskStatus.running => strings.catcatchStatusRunning,
        TaskStatus.completed => strings.catcatchStatusCompleted,
        TaskStatus.failed => strings.catcatchStatusFailed,
        TaskStatus.paused => strings.catcatchStatusPaused,
        TaskStatus.waiting => strings.catcatchStatusWaiting,
      };
}

class _ChildTaskRow extends ConsumerWidget {
  final int index;
  final CatCatchTask task;

  const _ChildTaskRow({required this.index, required this.task});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final status = switch (task.status) {
      TaskStatus.running => strings.catcatchStatusRunning,
      TaskStatus.completed => strings.catcatchStatusCompleted,
      TaskStatus.failed => strings.catcatchStatusFailed,
      TaskStatus.paused => strings.catcatchStatusPaused,
      TaskStatus.waiting => strings.catcatchStatusWaiting,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$index. ${task.title.isEmpty ? task.url : task.title}'),
          Text(task.url, style: Theme.of(context).textTheme.bodySmall),
          if (task.status == TaskStatus.running)
            LinearProgressIndicator(value: task.progress / 100),
          Text(status, style: Theme.of(context).textTheme.bodySmall),
          if (task.status == TaskStatus.running &&
              task.steps.any(
                (step) => step.type == StepType.userSelecting && step.running,
              )) ...[
            for (final media in task.detectedMedia)
              TextButton.icon(
                onPressed: () => ref
                    .read(catcatchTasksProvider.notifier)
                    .selectMedia(task.id, media),
                icon: const Icon(Icons.download),
                label: Text('${media.name}.${media.ext}'),
              ),
          ],
          if (task.downloadedFilePath != null)
            SelectableText(
              task.downloadedFilePath!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (task.error != null)
            Text(task.error!, style: TextStyle(color: colorScheme.error)),
          const Divider(height: 12),
        ],
      ),
    );
  }
}
