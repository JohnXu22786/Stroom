import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../providers/task_provider.dart';
import '../../providers/notification_provider.dart';
import '../../services/notification_service.dart';
import '../../l10n/app_localizations.dart';
import '../tts_create_page.dart';
import 'task_utils.dart';
import 'file_opener.dart';
import 'task_summary.dart';
import '../../widgets/constrained_text.dart';

// =============================================================================
// 合成任务卡片
// =============================================================================

/// Expansion state retained by the task list while a lazy card is evicted.
class SynthesisTaskCardViewState {
  bool expanded = false;
  bool initialized = false;
}

class SynthesisTaskCard extends ConsumerStatefulWidget {
  final SynthesisTask task;
  final bool isUnread;
  final bool isFlowManaged;
  final bool showOpenFileAction;
  final SynthesisTaskCardViewState? viewState;
  final DateTime Function()? now;

  const SynthesisTaskCard({
    super.key,
    required this.task,
    this.isUnread = false,
    this.isFlowManaged = false,
    this.showOpenFileAction = true,
    this.viewState,
    this.now,
  });

  @override
  ConsumerState<SynthesisTaskCard> createState() => _SynthesisTaskCardState();
}

class _SynthesisTaskCardState extends ConsumerState<SynthesisTaskCard> {
  late SynthesisTaskCardViewState _viewState;
  bool get _expanded => _viewState.expanded;
  set _expanded(bool value) => _viewState.expanded = value;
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
        task.status == TaskStatus.completed || task.status == TaskStatus.failed;
    final visible =
        !widget.isFlowManaged && terminal && _expanded && _visibleFraction > 0;
    final becameVisible = setTaskResultVisibility(
      _providerContainer,
      NotificationSource.synthesis,
      task.id,
      visible: visible,
    );
    if (becameVisible) {
      markTaskNotificationsRead(
        _providerContainer,
        NotificationSource.synthesis,
        task.id,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _providerContainer = ProviderScope.containerOf(context, listen: false);
    _viewState = widget.viewState ?? SynthesisTaskCardViewState();
    // Failed tasks used to show their error box in the header unconditionally;
    // expand by default so the error stays visible in the collapsible design.
    if (!_viewState.initialized) {
      _expanded = widget.task.status == TaskStatus.running ||
          widget.task.status == TaskStatus.failed;
      _viewState.initialized = true;
    }
    _scheduleVisibilitySync();
  }

  @override
  void didUpdateWidget(covariant SynthesisTaskCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewState != widget.viewState && widget.viewState != null) {
      _viewState = widget.viewState!;
      if (!_viewState.initialized) {
        _expanded = widget.task.status == TaskStatus.running ||
            widget.task.status == TaskStatus.failed;
        _viewState.initialized = true;
      }
    }
    if (widget.task.status != oldWidget.task.status &&
        (widget.task.status == TaskStatus.running ||
            widget.task.status == TaskStatus.failed)) {
      setState(() => _expanded = true);
    }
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
          NotificationSource.synthesis,
          taskId,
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
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final task = widget.task;
    final action = switch (task.status) {
      TaskStatus.completed
          when widget.showOpenFileAction && task.downloadedFilePath != null =>
        (
          Icons.folder_open,
          strings.unifiedTaskOpenFile,
          () => openFile(task.downloadedFilePath!, context)
        ),
      TaskStatus.running when !widget.isFlowManaged => (
          Icons.pause,
          strings.unifiedTaskPause,
          () => ref.read(taskListProvider.notifier).pauseTask(task.id)
        ),
      TaskStatus.paused when !widget.isFlowManaged => (
          Icons.play_arrow,
          strings.unifiedTaskContinue,
          () => ref.read(taskListProvider.notifier).resumeTask(task.id)
        ),
      TaskStatus.failed when !widget.isFlowManaged => (
          Icons.refresh,
          strings.unifiedTaskRetry,
          () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => TTSCreatePage(retryTask: task)))
        ),
      _ => null,
    };
    final more = !widget.isFlowManaged && task.status != TaskStatus.waiting;
    final pause = TaskStateStyle.paused.color(cs);
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        _visibleFraction = info.visibleFraction;
        _syncTaskResultVisibility();
      },
      child: TaskSummary(
        title: task.title.isEmpty
            ? strings.unifiedTaskUnnamedRecording
            : task.title,
        category: strings.unifiedTaskSynthesisTag,
        categoryIcon: Icons.record_voice_over,
        categoryColor: cs.tertiary,
        state: TaskStateStyle.forTask(task.status),
        status: getStatusLabel(task.status, strings),
        createdAt: task.createdAt,
        now: widget.now,
        nested: widget.isFlowManaged,
        isUnread: widget.isUnread,
        expanded: _expanded,
        onToggle: () {
          setState(() => _expanded = !_expanded);
          _scheduleVisibilitySync();
        },
        error:
            !_expanded && task.status == TaskStatus.failed ? task.error : null,
        quickAction: action != null && task.status != TaskStatus.running
            ? IconButton(
                tooltip: action.$2,
                onPressed: action.$3,
                icon: Icon(action.$1, color: cs.primary))
            : null,
        children: [
          if (_expanded) ...[
            _buildExpandedDetail(context),
            if (action != null || more) ...[
              const Divider(height: 1, indent: 12, endIndent: 12),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (action != null)
                        TextButton.icon(
                            onPressed: action.$3,
                            icon: Icon(action.$1, size: 18),
                            label: ConstrainedText(action.$2, maxLines: 1),
                            style: TextButton.styleFrom(
                                foregroundColor:
                                    task.status == TaskStatus.running
                                        ? pause
                                        : cs.primary)),
                      if (more)
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.more_vert),
                          onSelected: (value) {
                            final notifier =
                                ref.read(taskListProvider.notifier);
                            if (value == 'pause' &&
                                widget.task.status == TaskStatus.running) {
                              notifier.pauseTask(task.id);
                            }
                            if (value == 'remove') notifier.removeTask(task.id);
                          },
                          itemBuilder: (_) => [
                            if (task.status == TaskStatus.running) ...[
                              PopupMenuItem(
                                  value: 'pause',
                                  child: ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(Icons.pause, color: pause),
                                      title: Text(strings.unifiedTaskPause,
                                          style: TextStyle(color: pause)))),
                              const PopupMenuDivider(),
                            ],
                            PopupMenuItem(
                                value: 'remove',
                                child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.delete_outline,
                                        color: cs.error),
                                    title: Text(
                                        task.status == TaskStatus.completed
                                            ? strings.unifiedTaskRemoveFromList
                                            : strings.unifiedTaskClearTask,
                                        style: TextStyle(color: cs.error)))),
                          ],
                        ),
                    ],
                  )),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildExpandedDetail(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        const Divider(height: 1, indent: 12, endIndent: 12),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Text content being synthesized
              if (widget.task.text.isNotEmpty) ...[
                Text(
                  AppLocalizations.of(context)!.unifiedTaskSynthesisText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.task.text,
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurface,
                          height: 1.4,
                        ),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: IconButton(
                          tooltip: AppLocalizations.of(context)!
                              .unifiedTaskViewFullSynthesisText,
                          icon: const Icon(Icons.open_in_full),
                          onPressed: () => _showSynthesisTextDialog(
                            context,
                            widget.task.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              // Status info
              buildInfoRow(
                cs,
                Icons.info_outline,
                AppLocalizations.of(context)!.unifiedTaskStatus,
                getStatusLabel(
                  widget.task.status,
                  AppLocalizations.of(context)!,
                ),
              ),
              const SizedBox(height: 4),
              buildInfoRow(
                cs,
                Icons.access_time,
                AppLocalizations.of(context)!.unifiedTaskCreatedAt,
                formatRelativeTime(
                  widget.task.createdAt,
                  AppLocalizations.of(context)!,
                ),
              ),
              if (widget.task.completedAt != null) ...[
                const SizedBox(height: 4),
                buildInfoRow(
                  cs,
                  Icons.check_circle_outline,
                  AppLocalizations.of(context)!.unifiedTaskCompletedAt,
                  formatRelativeTime(
                    widget.task.completedAt!,
                    AppLocalizations.of(context)!,
                  ),
                ),
              ],
              // Error message for failed tasks
              if (widget.task.status == TaskStatus.failed &&
                  widget.task.error != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .error
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Theme.of(context)
                          .colorScheme
                          .error
                          .withValues(alpha: 0.25),
                    ),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final errorColor = Theme.of(context).colorScheme.error;
                      final errorText = GestureDetector(
                        onTap: () =>
                            _showErrorDetailDialog(context, widget.task.error!),
                        child: Text(
                          widget.task.error!,
                          style: TextStyle(
                            fontSize: 12,
                            color: errorColor,
                            height: 1.4,
                          ),
                        ),
                      );
                      final hasDetails = widget.task.originalRequest != null ||
                          widget.task.originalResponse != null;
                      final details = hasDetails
                          ? GestureDetector(
                              onTap: () => _showOriginalDetailDialog(
                                context,
                                widget.task,
                              ),
                              child: Text(
                                AppLocalizations.of(context)!
                                    .unifiedTaskDetails,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: errorColor,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          : null;

                      final icon = Icon(
                        Icons.error_outline,
                        size: 14,
                        color: errorColor,
                      );
                      if (constraints.maxWidth < 480) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                icon,
                                const SizedBox(width: 6),
                                Expanded(child: errorText),
                              ],
                            ),
                            if (details != null)
                              Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: details,
                                ),
                              ),
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          icon,
                          const SizedBox(width: 6),
                          Expanded(child: errorText),
                          if (details != null) ...[
                            const SizedBox(width: 4),
                            details,
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  void _showSynthesisTextDialog(BuildContext context, String text) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.unifiedTaskSynthesisText),
        content: SingleChildScrollView(
          child: SelectableText(
            text,
            style: const TextStyle(fontSize: 13, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(AppLocalizations.of(context)!.unifiedTaskClose),
          ),
        ],
      ),
    );
  }

  void _showErrorDetailDialog(BuildContext context, String error) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              Icons.error_outline,
              color: Theme.of(context).colorScheme.error,
              size: 20,
            ),
            SizedBox(width: 8),
            Expanded(
              child: ConstrainedText(
                AppLocalizations.of(context)!.unifiedTaskSynthesisError,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: SelectableText(
            error,
            style: const TextStyle(fontSize: 13, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: ConstrainedText(
              AppLocalizations.of(context)!.unifiedTaskClose,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  void _showOriginalDetailDialog(BuildContext context, SynthesisTask task) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.code,
                color: Theme.of(context).colorScheme.primary, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                AppLocalizations.of(context)!.unifiedTaskRawRequestResponse,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (task.originalRequest != null) ...[
                  Text(
                    AppLocalizations.of(context)!.unifiedTaskRawRequestBody,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      task.originalRequest!,
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (task.originalResponse != null) ...[
                  Text(
                    AppLocalizations.of(context)!.unifiedTaskRawResponseBody,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .error
                          .withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      task.originalResponse!,
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(AppLocalizations.of(context)!.unifiedTaskClose),
          ),
        ],
      ),
    );
  }
}
