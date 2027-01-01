import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../models/ocr_batch_execution.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/background_task_provider.dart';
import '../../providers/long_running_progress_provider.dart';
import '../../providers/notification_provider.dart';
import '../../services/notification_service.dart';
import '../../providers/task_provider.dart';
import '../../providers/text_provider.dart';
import '../../services/ocr_result_saver.dart';
import '../chat/dialogs/error_detail_dialog.dart';
import '../asr_page.dart';
import '../ocr_page.dart';
import '../audio_separation_page.dart';
import 'task_utils.dart';
import 'file_opener.dart';
import 'task_summary.dart';

import '../../widgets/constrained_text.dart';

String _localizedBackgroundStepLabel(String label, AppLocalizations strings) =>
    switch (label) {
      '连接服务器' => strings.bgStepConnectServer,
      '上传图片' => strings.bgStepUploadImage,
      '等待识别结果' => strings.bgStepWaitRecognition,
      '解析结果' => strings.bgStepParseResult,
      '保存文件' => strings.bgStepSaveFile,
      '上传音频' => strings.bgStepUploadAudio,
      '转写中' => strings.bgStepTranscribing,
      '接收结果' => strings.bgStepReceiveResult,
      '分离音频' => strings.bgStepSeparateAudio,
      '保存到文件' => strings.bgStepSaveToFile,
      '发送请求' => strings.bgStepSendRequest,
      '等待回复' => strings.bgStepWaitReply,
      _ => label,
    };

String _localizedBackgroundTaskTitle(
  BackgroundTask task,
  AppLocalizations strings,
  String? flowBlockTypeKey,
) {
  if (flowBlockTypeKey != task.type.name) return task.title;

  final (prefix, localize) = switch (task.type) {
    BackgroundTaskType.ocr => (
        '文字识别_',
        strings.backgroundTaskGeneratedOcrTitle,
      ),
    BackgroundTaskType.audioSeparation => (
        '音频分离_',
        strings.backgroundTaskGeneratedAudioSeparationTitle,
      ),
    _ => (null, null),
  };
  if (prefix == null || localize == null || !task.title.startsWith(prefix)) {
    return task.title;
  }
  return localize(task.title.substring(prefix.length));
}

// =============================================================================
// 后台任务卡片（OCR / ASR / 音频分离）
// 默认折叠，只显示标题栏和类型等基本信息。
// 点击卡片可展开查看步骤详情、错误信息、操作按钮。
// =============================================================================

/// Expansion state retained by the task list while a lazy card is evicted.
class BackgroundTaskCardViewState {
  bool expanded = false;
  bool initialized = false;
}

class BackgroundTaskCard extends ConsumerStatefulWidget {
  final BackgroundTask task;
  final bool isUnread;
  final bool isFlowManaged;
  final bool showOpenFileAction;
  final String? flowBlockTypeKey;
  final BackgroundTaskCardViewState? viewState;
  final DateTime Function()? now;

  const BackgroundTaskCard({
    super.key,
    required this.task,
    this.isUnread = false,
    this.isFlowManaged = false,
    this.showOpenFileAction = true,
    this.flowBlockTypeKey,
    this.viewState,
    this.now,
  });

  @override
  ConsumerState<BackgroundTaskCard> createState() => _BackgroundTaskCardState();
}

class _BackgroundTaskCardState extends ConsumerState<BackgroundTaskCard> {
  late BackgroundTaskCardViewState _viewState;
  bool get _expanded => _viewState.expanded;
  set _expanded(bool value) => _viewState.expanded = value;
  double _visibleFraction = 0;
  final Key _visibilityKey = UniqueKey();
  final Object _progressVisibilityOwner = Object();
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
      NotificationSource.backgroundTask,
      task.id,
      visible: visible,
    );
    if (becameVisible) {
      markTaskNotificationsRead(
        _providerContainer,
        NotificationSource.backgroundTask,
        task.id,
      );
    }
    if (task.type == BackgroundTaskType.asr) {
      ref.read(longRunningProgressNotifierProvider.notifier).setHidden(
            task.id,
            task.status == TaskStatus.running &&
                _expanded &&
                _visibleFraction > 0,
            owner: _progressVisibilityOwner,
          );
    }
  }

  @override
  void initState() {
    super.initState();
    _providerContainer = ProviderScope.containerOf(context, listen: false);
    _viewState = widget.viewState ?? BackgroundTaskCardViewState();
    if (!_viewState.initialized) {
      _expanded = widget.task.status == TaskStatus.running;
      _viewState.initialized = true;
    }
    _scheduleVisibilitySync();
  }

  @override
  void didUpdateWidget(covariant BackgroundTaskCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewState != widget.viewState && widget.viewState != null) {
      _viewState = widget.viewState!;
      if (!_viewState.initialized) {
        _expanded = widget.task.status == TaskStatus.running;
        _viewState.initialized = true;
      }
    }
    // Auto-expand when the task transitions into running so the step
    // timeline is visible while the task executes.  Keeps behaviour
    // consistent with CatCatchTaskCard and SynthesisTaskCard which
    // also auto-expand on the waiting→running transition.
    if (widget.task.status == TaskStatus.running &&
        oldWidget.task.status != TaskStatus.running) {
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
          NotificationSource.backgroundTask,
          taskId,
          visible: false,
        );
        container.read(longRunningProgressNotifierProvider.notifier).setHidden(
              taskId,
              false,
              owner: _progressVisibilityOwner,
            );
      } catch (_) {
        // A test or app scope may dispose its provider container in the same
        // frame as the card; the container no longer has visible state then.
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final hasRawData =
        widget.task.rawRequest != null || widget.task.rawResponse != null;
    final task = widget.task;
    final pages = task.ocrPageOutcomes;
    final completed =
        pages.where((p) => p.status == OcrPageOutcomeStatus.succeeded).length;
    final failure = task.error ??
        task.steps
            .where((step) => step.failed && step.error != null)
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
        title: _localizedBackgroundTaskTitle(
            task, strings, widget.flowBlockTypeKey),
        category: _taskTypeLabel(task.type, strings),
        categoryIcon: _taskTypeIcon(task.type),
        categoryColor: switch (task.type) {
          BackgroundTaskType.ocr => colorScheme.brightness == Brightness.dark
              ? const Color(0xff79d6c4)
              : const Color(0xff006c60),
          BackgroundTaskType.asr => colorScheme.tertiary,
          BackgroundTaskType.chat =>
            TaskStateStyle.completed.color(colorScheme),
          BackgroundTaskType.audioSeparation => colorScheme.primary,
        },
        state: TaskStateStyle.forTask(task.status),
        status: getStatusLabel(task.status, strings),
        createdAt: task.createdAt,
        now: widget.now,
        progress: pages.isEmpty ? null : completed / pages.length,
        progressLabel: '$completed / ${pages.length}',
        nested: widget.isFlowManaged,
        isUnread: widget.isUnread,
        expanded: _expanded,
        onToggle: () {
          setState(() => _expanded = !_expanded);
          _scheduleVisibilitySync();
        },
        error: !_expanded && task.status == TaskStatus.failed ? failure : null,
        quickAction: widget.showOpenFileAction &&
                task.status == TaskStatus.completed &&
                task.downloadedFilePath != null
            ? IconButton(
                tooltip: strings.unifiedTaskOpenFile,
                icon: Icon(Icons.folder_open, color: colorScheme.primary),
                onPressed: () => openFile(task.downloadedFilePath!, context))
            : null,
        children: [
          // ── Expanded detail section ──
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Column(
              children: [
                const Divider(height: 1, indent: 12, endIndent: 12),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: _buildDetailContent(
                    context,
                    widget.task,
                    colorScheme,
                    ref,
                    hasRawData,
                  ),
                ),
              ],
            ),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 200),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailContent(
    BuildContext context,
    BackgroundTask task,
    ColorScheme cs,
    WidgetRef ref,
    bool hasRawData,
  ) {
    final strings = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildInfoRow(
          cs,
          Icons.access_time,
          strings.unifiedTaskCreatedAt,
          formatRelativeTime(task.createdAt, strings),
        ),
        if (task.completedAt != null) ...[
          const SizedBox(height: 4),
          buildInfoRow(
            cs,
            Icons.check_circle_outline,
            strings.unifiedTaskCompletedAt,
            formatRelativeTime(task.completedAt!, strings),
          ),
        ],
        if (task.resultSavedAsPartial) ...[
          const SizedBox(height: 4),
          buildInfoRow(
            cs,
            Icons.warning_amber_outlined,
            strings.unifiedTaskResultStatus,
            strings.unifiedTaskPartialResult,
          ),
        ],

        // Step chain timeline — always visible in expanded mode
        const SizedBox(height: 12),
        _buildStepTimeline(task, cs, AppLocalizations.of(context)!),
        if (task.ocrPageOutcomes.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildOcrPageOutcomes(task, cs, AppLocalizations.of(context)!),
        ],

        // Error message for failed tasks
        if (task.status == TaskStatus.failed && task.error != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: cs.error.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.error.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 14,
                      color: cs.error,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ConstrainedText(
                        strings.unifiedTaskErrorDetails,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: cs.error,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (hasRawData) ...[
                      const SizedBox(width: 4),
                      Flexible(
                        flex: 2,
                        child: TextButton.icon(
                          onPressed: () =>
                              _showErrorDetailDialog(context, task),
                          icon: Icon(Icons.preview, size: 14),
                          label: ConstrainedText(
                            strings.unifiedTaskViewErrorDetails,
                            style: TextStyle(fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: cs.error,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  task.error!,
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.error,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],

        const Divider(height: 24),
        Align(
            alignment: AlignmentDirectional.centerEnd,
            child: _buildActionButtons(task, cs, ref, strings)),
      ],
    );
  }

  void _showErrorDetailDialog(BuildContext context, BackgroundTask task) {
    showDataDetailDialog(
      context: context,
      rawRequest: task.rawRequest,
      rawResponse: task.rawResponse,
      isOcrDiagnostics: task.type == BackgroundTaskType.ocr,
    );
  }

  Widget _buildOcrPageOutcomes(
    BackgroundTask task,
    ColorScheme cs,
    AppLocalizations strings,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings.unifiedTaskOcrPerImage,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        for (final outcome in task.ocrPageOutcomes) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ocrPageOutcomeIcon(outcome.status, cs),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(
                        strings.unifiedTaskOcrPageIndex(outcome.imageIndex + 1),
                        style: TextStyle(fontSize: 12, color: cs.onSurface),
                      ),
                      Text(
                        _ocrPageOutcomeLabel(outcome.status, strings),
                        style: TextStyle(
                          fontSize: 12,
                          color:
                              outcome.status == OcrPageOutcomeStatus.failed ||
                                      outcome.status ==
                                          OcrPageOutcomeStatus.incomplete
                                  ? cs.error
                                  : cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (outcome.error != null)
            Padding(
              padding: const EdgeInsets.only(left: 24, bottom: 3),
              child: Text(
                outcome.error!,
                style: TextStyle(
                  fontSize: 11,
                  color: cs.error,
                  height: 1.35,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _ocrPageOutcomeIcon(OcrPageOutcomeStatus status, ColorScheme cs) {
    switch (status) {
      case OcrPageOutcomeStatus.pending:
        return Icon(Icons.circle_outlined,
            size: 15, color: TaskStateStyle.waiting.color(cs));
      case OcrPageOutcomeStatus.running:
        return SizedBox(
          width: 15,
          height: 15,
          child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
        );
      case OcrPageOutcomeStatus.succeeded:
        return Icon(
          Icons.check_circle_outline,
          size: 15,
          color: TaskStateStyle.completed.color(cs),
        );
      case OcrPageOutcomeStatus.incomplete:
      case OcrPageOutcomeStatus.failed:
        return Icon(Icons.error_outline, size: 15, color: cs.error);
      case OcrPageOutcomeStatus.cancelled:
        return Icon(Icons.cancel_outlined, size: 15, color: cs.outline);
    }
  }

  String _ocrPageOutcomeLabel(
    OcrPageOutcomeStatus status,
    AppLocalizations strings,
  ) {
    switch (status) {
      case OcrPageOutcomeStatus.pending:
        return strings.unifiedTaskOcrPending;
      case OcrPageOutcomeStatus.running:
        return strings.unifiedTaskOcrRunning;
      case OcrPageOutcomeStatus.succeeded:
        return strings.unifiedTaskCompleted;
      case OcrPageOutcomeStatus.incomplete:
        return strings.unifiedTaskIncomplete;
      case OcrPageOutcomeStatus.failed:
        return strings.unifiedTaskOcrFailed;
      case OcrPageOutcomeStatus.cancelled:
        return strings.unifiedTaskCancelled;
    }
  }

  Widget _buildStepTimeline(
    BackgroundTask task,
    ColorScheme colorScheme,
    AppLocalizations strings,
  ) {
    final steps = task.steps;

    if (steps.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          strings.unifiedTaskWaitingStart,
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings.unifiedTaskSteps,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        ...List.generate(steps.length, (i) {
          final step = steps[i];
          final isLast = i == steps.length - 1;

          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 20,
                  child: Column(
                    children: [
                      _stepIconWidget(step, colorScheme),
                      if (!isLast)
                        Expanded(
                          child: Container(
                            width: 2,
                            color: _stepLineColor(step, colorScheme),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _localizedBackgroundStepLabel(step.label, strings),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: step.completed
                                ? TaskStateStyle.completed.color(colorScheme)
                                : step.skipped
                                    ? colorScheme.onSurfaceVariant
                                    : step.running
                                        ? TaskStateStyle.forTask(task.status)
                                            .color(colorScheme)
                                        : step.failed
                                            ? colorScheme.error
                                            : colorScheme.onSurface,
                          ),
                        ),
                        // Show step error detail directly (no folding)
                        if (step.failed && step.error != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            step.error!,
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.error,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _stepIconWidget(BgTaskStep step, ColorScheme colorScheme) {
    if (step.skipped) {
      return Icon(Icons.skip_next,
          color: colorScheme.onSurfaceVariant, size: 16);
    }
    if (step.completed) {
      return Icon(Icons.check_circle,
          color: TaskStateStyle.completed.color(colorScheme), size: 16);
    }
    if (step.running) {
      if (widget.task.status == TaskStatus.paused) {
        return Icon(Icons.pause_circle,
            color: TaskStateStyle.paused.color(colorScheme), size: 16);
      }
      return SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: colorScheme.primary,
        ),
      );
    }
    if (step.failed) {
      return Icon(Icons.cancel, color: colorScheme.error, size: 16);
    }
    return Icon(Icons.circle_outlined,
        color: TaskStateStyle.waiting.color(colorScheme), size: 16);
  }

  Color _stepLineColor(BgTaskStep step, ColorScheme colorScheme) {
    if (step.completed) return TaskStateStyle.completed.color(colorScheme);
    if (step.skipped) return colorScheme.onSurfaceVariant;
    if (step.running || step.failed) return colorScheme.primary;
    return colorScheme.outlineVariant;
  }

  Widget _buildActionButtons(
    BackgroundTask task,
    ColorScheme cs,
    WidgetRef ref,
    AppLocalizations strings,
  ) {
    // Chat tasks have no standalone page (they run inside a flow) — the
    // 立即开始/重试 buttons would be dead taps, so hide them.
    final hasRetryPage =
        !widget.isFlowManaged && task.type != BackgroundTaskType.chat;
    return Wrap(
      alignment: WrapAlignment.end,
      children: [
        // "立即开始" button for waiting tasks
        if (hasRetryPage && task.status == TaskStatus.waiting)
          _actionButton(
            icon: Icons.play_arrow,
            label: strings.unifiedTaskStartNow,
            color: cs.primary,
            onPressed: () => _navigateToTaskPage(context, task),
          ),
        // Open file button for completed tasks
        if (widget.showOpenFileAction &&
            task.status == TaskStatus.completed &&
            task.downloadedFilePath != null)
          _actionButton(
            icon: Icons.folder_open,
            label: strings.unifiedTaskOpenFile,
            color: cs.primary,
            onPressed: () => openFile(task.downloadedFilePath!, context),
          ),
        // A retained OCR result can be saved without repeating its API call.
        if (hasRetryPage &&
            task.type == BackgroundTaskType.ocr &&
            task.status == TaskStatus.failed &&
            task.result?.isNotEmpty == true)
          _actionButton(
            icon: Icons.save_outlined,
            label: task.resultIsComplete
                ? strings.unifiedTaskRetrySave
                : task.partialSaveRequested
                    ? strings.unifiedTaskRetryPartialSave
                    : strings.unifiedTaskSavePartialResult,
            color: cs.primary,
            onPressed: () => _retryOcrSave(task, ref),
          ),
        // OCR can still be rerun when the user prefers a fresh recognition.
        if (hasRetryPage && task.status == TaskStatus.failed)
          _actionButton(
            icon: Icons.refresh,
            label: strings.unifiedTaskRetry,
            color: cs.primary,
            onPressed: () => _navigateToTaskPage(context, task),
          ),
        if (!widget.isFlowManaged &&
            task.type == BackgroundTaskType.ocr &&
            task.status == TaskStatus.running)
          _actionButton(
            icon: Icons.stop_circle_outlined,
            label: strings.unifiedTaskCancel,
            color: cs.error,
            onPressed: () =>
                ref.read(backgroundTasksProvider.notifier).cancelTask(task.id),
          ),
        // Delete button
        if (!widget.isFlowManaged)
          TextButton.icon(
            onPressed: () {
              ref.read(backgroundTasksProvider.notifier).removeTask(task.id);
            },
            icon: Icon(Icons.delete_outline, size: 18, color: cs.error),
            label: ConstrainedText(
              strings.unifiedTaskDelete,
              style: TextStyle(fontSize: 13, color: cs.error),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(48, 48),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
      ],
    );
  }

  void _retryOcrSave(BackgroundTask task, WidgetRef ref) {
    final textNotifier = ref.read(textRecordsProvider.notifier);
    final saver = OcrResultSaver(
      taskId: task.id,
      notifier: ref.read(backgroundTasksProvider.notifier),
      title: task.title,
      folder: task.resultFolder,
      onSaved: () => unawaited(textNotifier.loadRecords().catchError((_) {})),
    );
    unawaited(
      saver
          .retryTaskResult(allowPartial: !task.resultIsComplete)
          .catchError((_) {}),
    );
  }

  void _navigateToTaskPage(BuildContext context, BackgroundTask task) {
    switch (task.type) {
      case BackgroundTaskType.ocr:
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => OcrPage(
              retryData: task.retryData,
              retryTaskId: task.id,
              retryTaskGeneration: task,
              retryPageOutcomes: task.ocrPageOutcomes,
            ),
          ),
        );
        break;
      case BackgroundTaskType.asr:
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                AsrPage(retryData: task.retryData, retryTaskId: task.id),
          ),
        );
        break;
      case BackgroundTaskType.audioSeparation:
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AudioSeparationPage(retryData: task.retryData),
          ),
        );
        break;
      case BackgroundTaskType.chat:
        // Chat block: no standalone page — handled within flow execution.
        break;
    }
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: TextButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: ConstrainedText(
          label,
          style: const TextStyle(fontSize: 13),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        style: TextButton.styleFrom(
          foregroundColor: color,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }

  // ===========================================================================
  // Helper widgets
  // ===========================================================================

  String _taskTypeLabel(BackgroundTaskType type, AppLocalizations strings) =>
      switch (type) {
        BackgroundTaskType.ocr => strings.taskFlowBlockOcr,
        BackgroundTaskType.asr => strings.taskFlowBlockAsr,
        BackgroundTaskType.audioSeparation =>
          strings.taskFlowBlockAudioSeparation,
        BackgroundTaskType.chat => strings.taskFlowBlockChat,
      };

  static IconData _taskTypeIcon(BackgroundTaskType type) {
    switch (type) {
      case BackgroundTaskType.ocr:
        return Icons.text_snippet;
      case BackgroundTaskType.asr:
        return Icons.multitrack_audio;
      case BackgroundTaskType.audioSeparation:
        return Icons.music_note;
      case BackgroundTaskType.chat:
        return Icons.chat_bubble_outline;
    }
  }
}
