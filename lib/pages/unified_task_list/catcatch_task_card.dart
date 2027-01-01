import 'dart:async';
import 'dart:convert';
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:stroom/widgets/island_feedback.dart';

import '../../catcatch/models/media_resource.dart';
import '../../catcatch/models/catcatch_step_detail_localizer.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/notification_provider.dart';
import '../../services/notification_service.dart';
import '../../catcatch/providers/catcatch_provider.dart';
import '../../catcatch/models/catcatch_task.dart' as catcatch;
import '../../task_flow/services/task_flow_execution_service.dart';
import '../../utils/audio_utils.dart';
import '../catcatch_page.dart';
import '../browser_page.dart';
import 'task_utils.dart';
import 'file_opener.dart';
import 'media_preview_sheet.dart';
import 'task_summary.dart';

import '../../widgets/constrained_text.dart';

String _localizedCatCatchStatus(
  catcatch.TaskStatus status,
  AppLocalizations strings,
) =>
    switch (status) {
      catcatch.TaskStatus.running => strings.catcatchStatusRunning,
      catcatch.TaskStatus.completed => strings.catcatchStatusCompleted,
      catcatch.TaskStatus.failed => strings.catcatchStatusFailed,
      catcatch.TaskStatus.paused => strings.catcatchStatusPaused,
      catcatch.TaskStatus.waiting => strings.catcatchStatusWaiting,
    };

String _localizedCatCatchStep(
  catcatch.StepType type,
  AppLocalizations strings,
) =>
    switch (type) {
      catcatch.StepType.fetching => strings.catcatchStepFetching,
      catcatch.StepType.analyzing => strings.catcatchStepAnalyzing,
      catcatch.StepType.parsingPlaylist => strings.catcatchStepParsingPlaylist,
      catcatch.StepType.filtering => strings.catcatchStepFiltering,
      catcatch.StepType.userSelecting => strings.catcatchStepUserSelecting,
      catcatch.StepType.downloading => strings.catcatchStepDownloading,
      catcatch.StepType.converting => strings.catcatchStepConverting,
      catcatch.StepType.saving => strings.catcatchStepSaving,
    };

String _mediaDisplayName(MediaResource media) {
  final name = media.name.trim();
  final extension = media.ext.trim().replaceFirst(RegExp(r'^\.+'), '');
  if (extension.isEmpty || name.isEmpty) return name;
  final suffix = '.$extension';
  return name.toLowerCase().endsWith(suffix.toLowerCase())
      ? name
      : '$name$suffix';
}

// =============================================================================
// CatCatch 任务卡片
// =============================================================================

/// View state retained by the task list while a lazily built card is evicted.
class CatCatchTaskCardViewState {
  bool expanded = false;
  bool initialized = false;
  final Set<int> expandedSteps = {};
  final Map<String, Set<String>> selectedMediaIdentities = {};
  final Map<String, String?> mergeAudioUrls = {};
  final Map<String, String> mergePrimaryVideoIdentities = {};
  final Set<String> expandedSegments = {};
}

class CatCatchTaskCard extends ConsumerStatefulWidget {
  final catcatch.CatCatchTask task;
  final bool isUnread;
  final bool isFlowManaged;
  final bool inlineFlowAction;
  final bool showOpenFileAction;
  final double? taskListViewportHeight;
  final CatCatchTaskCardViewState? viewState;
  final DateTime Function()? now;

  const CatCatchTaskCard({
    super.key,
    required this.task,
    this.isUnread = false,
    this.isFlowManaged = false,
    this.inlineFlowAction = false,
    this.showOpenFileAction = true,
    this.taskListViewportHeight,
    this.viewState,
    this.now,
  });

  @override
  ConsumerState<CatCatchTaskCard> createState() => _CatCatchTaskCardState();
}

class _CatCatchTaskCardState extends ConsumerState<CatCatchTaskCard> {
  late CatCatchTaskCardViewState _viewState;
  bool get _expanded => _viewState.expanded;
  set _expanded(bool value) => _viewState.expanded = value;
  Set<int> get _expandedSteps => _viewState.expandedSteps;
  Map<String, Set<String>> get _selectedMediaIdentities =>
      _viewState.selectedMediaIdentities;
  Map<String, String?> get _mergeAudioUrls => _viewState.mergeAudioUrls;
  Map<String, String> get _mergePrimaryVideoIdentities =>
      _viewState.mergePrimaryVideoIdentities;
  final Set<String> _pendingFlowActions = {};
  Set<String> get _expandedSegments => _viewState.expandedSegments;
  bool _recoveryPageOpened = false;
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
    final terminal = task.status == catcatch.TaskStatus.completed ||
        task.status == catcatch.TaskStatus.failed;
    final visible =
        !widget.isFlowManaged && terminal && _expanded && _visibleFraction > 0;
    final becameVisible = setTaskResultVisibility(
      _providerContainer,
      NotificationSource.catCatch,
      task.id,
      visible: visible,
    );
    if (becameVisible) {
      markTaskNotificationsRead(
        _providerContainer,
        NotificationSource.catCatch,
        task.id,
      );
    }
  }

  void _openRecoveryPageWhenReady() {
    if (widget.isFlowManaged ||
        _recoveryPageOpened ||
        widget.task.status != catcatch.TaskStatus.paused ||
        widget.task
                .metadata[catcatch.CatCatchTask.webViewRecoveryRequiredKey] !=
            'true') {
      return;
    }
    _recoveryPageOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openRecoveryPage();
    });
  }

  Future<void> _openRecoveryPage() async {
    final result = await Navigator.push<BrowserRecoveryResult>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            BrowserPage(initialUrl: widget.task.url, recoveryMode: true),
      ),
    );
    if (!mounted || result == null || result.mediaUrls.isEmpty) return;
    final notifier = ref.read(catcatchTasksProvider.notifier);
    final action =
        (CatCatchNotifier current) => current.continueAfterBrowserRecovery(
              widget.task.id,
              mediaUrls: result.mediaUrls,
              mimeTypesByUrl: result.mimeTypesByUrl,
              initiatorsByUrl: result.initiatorsByUrl,
              pageUrl: result.pageUrl,
              pageTitle: result.pageTitle,
              cookieHeadersByUrl: result.cookieHeadersByUrl,
            );
    if (widget.isFlowManaged) {
      await _performFlowAction(widget.task.id, false, action);
    } else {
      action(notifier);
    }
  }

  bool _isFlowActionPending(String taskId) =>
      widget.isFlowManaged && _pendingFlowActions.contains(taskId);

  Future<void> _performFlowAction(
    String taskId,
    bool selecting,
    void Function(CatCatchNotifier) action, {
    String? selectedMediaUrl,
    String? selectedMediaIdentity,
    bool selectedMediaHasByteRange = false,
  }) async {
    if (!_pendingFlowActions.add(taskId)) return;
    setState(() {});
    try {
      final started = await ref
          .read(taskFlowExecutionServiceProvider)
          .performManualCatCatchAction(
            taskId,
            selecting,
            action,
            selectedMediaUrl: selectedMediaUrl,
            selectedMediaIdentity: selectedMediaIdentity,
            selectedMediaHasByteRange: selectedMediaHasByteRange,
          );
      if (!started && mounted) {
        _showFlowActionError(
          AppLocalizations.of(context)!.catcatchFlowActionNotStarted,
        );
      }
    } catch (error) {
      if (mounted)
        _showFlowActionError(
          AppLocalizations.of(context)!
              .catcatchFlowActionFailed(error.toString()),
        );
    } finally {
      _pendingFlowActions.remove(taskId);
      if (mounted) setState(() {});
    }
  }

  void _showFlowActionError(String message) {
    StroomFeedback.show(context,
        content: Text(message), kind: IslandFeedbackKind.error);
  }

  Set<String> _getSelectedIdentities(String taskId) =>
      _selectedMediaIdentities.putIfAbsent(taskId, () => {});

  bool _isSelected(String taskId, String identity) =>
      _getSelectedIdentities(taskId).contains(identity);

  void _toggleSelection(String taskId, String identity) {
    if (_isFlowActionPending(taskId)) return;
    setState(() {
      final identities = _getSelectedIdentities(taskId);
      if (identities.contains(identity)) {
        identities.remove(identity);
      } else {
        if (widget.isFlowManaged) identities.clear();
        identities.add(identity);
      }
      _mergeAudioUrls[taskId] = null;
      _mergePrimaryVideoIdentities.remove(taskId);
    });
  }

  @override
  void initState() {
    super.initState();
    _providerContainer = ProviderScope.containerOf(context, listen: false);
    _viewState = widget.viewState ?? CatCatchTaskCardViewState();
    if (!_viewState.initialized) {
      _expanded = widget.task.status == catcatch.TaskStatus.running;
      _viewState.initialized = true;
    }
    if (widget.inlineFlowAction) _expanded = true;
    _scheduleVisibilitySync();
    _openRecoveryPageWhenReady();
  }

  @override
  void didUpdateWidget(covariant CatCatchTaskCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewState != widget.viewState && widget.viewState != null) {
      _viewState = widget.viewState!;
    }
    if (widget.task.status == catcatch.TaskStatus.running &&
        oldWidget.task.status != catcatch.TaskStatus.running) {
      setState(() => _expanded = true);
    }
    if (widget.inlineFlowAction) _expanded = true;
    _scheduleVisibilitySync();
    _openRecoveryPageWhenReady();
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
        // The provider scope may end with the card's frame.
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final colorScheme = Theme.of(context).colorScheme;
    final isSelectingMedia = task.status == catcatch.TaskStatus.running &&
        task.steps.any(
          (s) => s.type == catcatch.StepType.userSelecting && s.running,
        ) &&
        task.detectedMedia.isNotEmpty;
    final viewportHeight = widget.taskListViewportHeight;
    final resourceViewportHeight =
        viewportHeight != null && viewportHeight.isFinite && viewportHeight > 0
            ? viewportHeight * (2 / 3)
            : MediaQuery.sizeOf(context).height * (2 / 3);
    final strings = AppLocalizations.of(context)!;
    final state = TaskStateStyle.forDownload(task);
    final status = switch (state) {
      TaskStateStyle.selecting => strings.catcatchStepUserSelecting,
      TaskStateStyle.confirming => strings.unifiedTaskWaitingConfirmation,
      _ => _localizedCatCatchStatus(task.status, strings),
    };
    final progress = state == TaskStateStyle.running ||
        (state == TaskStateStyle.paused && task.progress > 0);
    final failure = task.error ??
        task.steps.where((s) => s.failed && s.error != null).firstOrNull?.error;
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        _visibleFraction = info.visibleFraction;
        _syncTaskResultVisibility();
      },
      child: TaskSummary(
        title: task.title.isNotEmpty ? task.title : task.url,
        titleKey: ValueKey('catcatch_task_title_${task.id}'),
        category: strings.unifiedTaskDownloadTag,
        categoryIcon: Icons.file_download,
        state: state,
        status: status,
        createdAt: task.createdAt,
        now: widget.now,
        nested: widget.isFlowManaged,
        hideHeader: widget.inlineFlowAction,
        isUnread: widget.isUnread,
        expanded: _expanded,
        onToggle: () {
          setState(() => _expanded = !_expanded);
          _scheduleVisibilitySync();
        },
        progress: progress ? task.progress / 100 : null,
        progressLabel: '${task.progress}%',
        error: task.status == catcatch.TaskStatus.failed ? failure : null,
        quickAction: widget.showOpenFileAction &&
                task.status == catcatch.TaskStatus.completed &&
                task.downloadedFilePath != null
            ? IconButton(
                tooltip: strings.unifiedTaskOpenFile,
                icon: Icon(Icons.folder_open, color: colorScheme.primary),
                onPressed: () => openFile(task.downloadedFilePath!, context),
              )
            : null,
        children: [
          if (widget.inlineFlowAction)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Semantics(
                header: true,
                child: Text(
                  _taskDisplayTitle(task),
                  key: ValueKey('catcatch_inline_action_title_${task.id}'),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ),
          if (task.metadata[catcatch.CatCatchTask.webViewRecoveryRequiredKey] ==
              'true')
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppLocalizations.of(context)!
                        .catcatchWebViewRecoveryGuidance,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        _recoveryPageOpened = true;
                        _openRecoveryPage();
                      },
                      icon: const Icon(Icons.open_in_browser),
                      label: ConstrainedText(
                        AppLocalizations.of(context)!.browserRecoveryOpenPage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (_expanded) ...[
            if (!widget.inlineFlowAction)
              const Divider(height: 1, indent: 12, endIndent: 12),
            if (isSelectingMedia)
              ConstrainedBox(
                key: const Key('catcatch_task_resource_viewport'),
                constraints: BoxConstraints(maxHeight: resourceViewportHeight),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_getMediaSelectionData(task)
                        .selectableMedia
                        .any((media) => media.isPlaylistSegment))
                      _buildSegmentCollapseControl(task),
                    Flexible(
                      fit: FlexFit.loose,
                      child: CustomScrollView(
                        key: const Key('catcatch_resource_scroll_view'),
                        shrinkWrap: true,
                        slivers: [
                          if (!widget.inlineFlowAction)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: _buildStepTimeline(task, colorScheme),
                              ),
                            ),
                          if (task.metadata['pendingConfirm'] ==
                              'special_format')
                            SliverToBoxAdapter(
                              child: _buildSpecialFormatConfirm(
                                task,
                                colorScheme,
                              ),
                            ),
                          ..._buildMediaSelectionSlivers(task, colorScheme),
                        ],
                      ),
                    ),
                    _buildMediaSelectionAction(task),
                  ],
                ),
              )
            else ...[
              if (!widget.inlineFlowAction)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: _buildStepTimeline(task, colorScheme),
                ),
              if (task.metadata['pendingConfirm'] == 'special_format')
                _buildSpecialFormatConfirm(task, colorScheme),
            ],
            if (!widget.inlineFlowAction) ...[
              const Divider(height: 1, indent: 12, endIndent: 12),
              _buildActionButtons(task, colorScheme),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildStepTimeline(
    catcatch.CatCatchTask task,
    ColorScheme colorScheme,
  ) {
    final steps = task.steps;
    final state = TaskStateStyle.forDownload(task);
    final blocked = state == TaskStateStyle.paused ||
        state == TaskStateStyle.selecting ||
        state == TaskStateStyle.confirming;

    if (steps.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          AppLocalizations.of(context)!.unifiedTaskWaitingStart,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: steps.length,
      itemBuilder: (_, i) {
        final step = steps[i];
        final isLast = i == steps.length - 1;
        final isDetailExpanded = _expandedSteps.contains(i);
        final hasDetail = step.detail != null && step.detail!.isNotEmpty;

        return InkWell(
          onTap: hasDetail
              ? () {
                  setState(() {
                    if (isDetailExpanded) {
                      _expandedSteps.remove(i);
                    } else {
                      _expandedSteps.add(i);
                    }
                  });
                }
              : null,
          borderRadius: BorderRadius.circular(8),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 28,
                  child: Column(
                    children: [
                      if (step.running && blocked)
                        Icon(
                          state.icon,
                          color: state.color(colorScheme),
                          size: 20,
                        )
                      else
                        stepIcon(step),
                      if (!isLast)
                        Expanded(
                          child: Container(
                            width: 2,
                            color: step.skipped
                                ? colorScheme.outlineVariant
                                : step.completed
                                    ? TaskStateStyle.completed
                                        .color(colorScheme)
                                    : colorScheme.outlineVariant,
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
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _localizedCatCatchStep(
                                  step.type,
                                  AppLocalizations.of(context)!,
                                ),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w500,
                                      color: step.completed
                                          ? TaskStateStyle.completed.color(
                                              colorScheme,
                                            )
                                          : step.skipped
                                              ? colorScheme.onSurfaceVariant
                                              : step.running
                                                  ? state.color(colorScheme)
                                                  : step.failed
                                                      ? colorScheme.error
                                                      : colorScheme.onSurface,
                                    ),
                              ),
                            ),
                            if (hasDetail)
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: Icon(
                                  isDetailExpanded
                                      ? Icons.expand_less
                                      : Icons.expand_more,
                                  size: 16,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                        if (hasDetail && isDetailExpanded) ...[
                          const SizedBox(height: 4),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              localizeCatCatchStepDetail(
                                step.detail!,
                                AppLocalizations.of(context)!,
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ] else if (hasDetail && !isDetailExpanded) ...[
                          const SizedBox(height: 2),
                          ConstrainedText(
                            localizeCatCatchStepDetail(
                              step.detail!,
                              AppLocalizations.of(context)!,
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        if (step.skipped && step.detail == null) ...[
                          const SizedBox(height: 4),
                          Text(
                            AppLocalizations.of(context)!.catcatchSkipped,
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (step.running && step.progress > 0) ...[
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: step.progress / 100.0,
                              color: state.color(colorScheme),
                              minHeight: 4,
                              backgroundColor: colorScheme.outlineVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${step.progress}%',
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (step.running &&
                            step.type == catcatch.StepType.downloading &&
                            task.downloadedBytes > 0) ...[
                          const SizedBox(height: 2),
                          Text(
                            formatSize(
                              task.downloadedBytes,
                              AppLocalizations.of(context)!,
                            ),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                        if (step.failed && step.error != null) ...[
                          const SizedBox(height: 4),
                          SelectableText(
                            step.error!,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.error,
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (!widget.isFlowManaged)
                            TextButton.icon(
                              onPressed: () {
                                ref
                                    .read(catcatchTasksProvider.notifier)
                                    .retryStep(task.id, step.type);
                              },
                              icon: const Icon(Icons.refresh, size: 16),
                              label: ConstrainedText(
                                AppLocalizations.of(context)!.catcatchRetryStep,
                                style: TextStyle(fontSize: 12),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: colorScheme.error,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _taskDisplayTitle(catcatch.CatCatchTask task) {
    final rawPageTitle = task.metadata['pageTitle'];
    if (rawPageTitle is String && rawPageTitle.trim().isNotEmpty) {
      return rawPageTitle.trim();
    }
    final title = task.title.trim();
    return title.isNotEmpty ? title : task.url;
  }

  ({
    List<MediaResource> mediaList,
    Map<String, List<MediaResource>> splitGroups,
    List<MediaResource> selectableMedia,
  }) _getMediaSelectionData(catcatch.CatCatchTask task) {
    final encodedCandidates = widget.isFlowManaged
        ? task.metadata[catcatch.CatCatchTask.flowSelectionCandidatesKey]
        : null;
    final allowedIdentities = encodedCandidates == null
        ? null
        : (jsonDecode(encodedCandidates) as List).cast<String>().toSet();
    final identityVersioned = task.metadata.containsKey(
      catcatch.CatCatchTask.flowSelectionCandidatesIdentityVersionKey,
    );
    final mediaList = allowedIdentities == null
        ? task.detectedMedia
        : task.detectedMedia
            .where(
              (media) => catcatch.CatCatchTask.flowSelectionCandidateAllowed(
                candidates: allowedIdentities,
                identity: media.selectionIdentity,
                url: media.url,
                hasByteRange: media.hasByteRange,
                identityVersioned: identityVersioned,
              ),
            )
            .toList();

    final splitGroups = <String, List<MediaResource>>{};
    for (final media in mediaList) {
      if (media.groupId != null && media.isLikelySplitTrack) {
        splitGroups.putIfAbsent(media.groupId!, () => []).add(media);
      }
    }
    final splitUrls = allowedIdentities == null
        ? splitGroups.values
            .expand((group) => group.map((media) => media.selectionIdentity))
            .toSet()
        : <String>{
            for (final group in splitGroups.values)
              if (group.any((media) => media.isAudio) &&
                  group.any((media) => media.isVideo))
                ...group.map((media) => media.selectionIdentity),
          };

    return (
      mediaList: mediaList,
      splitGroups: splitGroups,
      selectableMedia: mediaList
          .where((media) => !splitUrls.contains(media.selectionIdentity))
          .toList(),
    );
  }

  Widget _buildSegmentCollapseControl(catcatch.CatCatchTask task) {
    final segments = _getMediaSelectionData(task)
        .selectableMedia
        .where((media) => media.isPlaylistSegment)
        .toList();
    final segmentsExpanded = _expandedSegments.contains(task.id);
    return Padding(
      padding: const EdgeInsets.only(left: 16),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('m3u8_segments_toggle'),
          onPressed: () => setState(() {
            if (segmentsExpanded) {
              _expandedSegments.remove(task.id);
            } else {
              _expandedSegments.add(task.id);
            }
          }),
          icon: Icon(segmentsExpanded ? Icons.expand_less : Icons.expand_more),
          label: ConstrainedText(
            segmentsExpanded
                ? AppLocalizations.of(context)!
                    .catcatchCollapseSegments(segments.length)
                : AppLocalizations.of(context)!
                    .catcatchShowSegments(segments.length),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildMediaSelectionSlivers(
    catcatch.CatCatchTask task,
    ColorScheme colorScheme,
  ) {
    final selection = _getMediaSelectionData(task);
    final mediaList = selection.mediaList;
    final splitGroups = selection.splitGroups;
    if (mediaList.isEmpty) return const [];

    final selectedIdentities = _getSelectedIdentities(task.id);
    final pageTitle = _taskDisplayTitle(task);
    final isSegment = (MediaResource media) => media.isPlaylistSegment;
    final selectableMedia = selection.selectableMedia;
    final segments = selectableMedia.where(isSegment).toList();
    final segmentsExpanded = _expandedSegments.contains(task.id);
    final visibleResources = segments.isEmpty || segmentsExpanded
        ? selectableMedia
        : selectableMedia.where((media) => !isSegment(media)).toList();
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!widget.inlineFlowAction) ...[
                ConstrainedText(
                  pageTitle,
                  key: const Key('catcatch_selection_title'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                selectedIdentities.isNotEmpty
                    ? AppLocalizations.of(context)!.catcatchSelectedResources(
                        selectedIdentities.length,
                        mediaList.length,
                      )
                    : AppLocalizations.of(
                          context,
                        )!
                            .catcatchDetectedMediaResources(mediaList.length) +
                        (widget.isFlowManaged
                            ? AppLocalizations.of(context)!
                                .catcatchFlowSelectOrCombine
                            : AppLocalizations.of(context)!
                                .catcatchSelectMultiple),
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              if (splitGroups.isNotEmpty) ...[
                for (final entry in splitGroups.entries)
                  _buildSplitTrackGroup(
                    context,
                    task,
                    entry.value,
                    colorScheme,
                  ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
      if (visibleResources.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          sliver: SliverList.builder(
            key: const Key('catcatch_resource_list'),
            itemCount: visibleResources.length,
            itemBuilder: (context, index) =>
                _buildMediaItem(visibleResources[index], task, colorScheme),
          ),
        ),
    ];
  }

  Widget _buildMediaSelectionAction(catcatch.CatCatchTask task) {
    final selectedIdentities = _getSelectedIdentities(task.id);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: selectedIdentities.isNotEmpty &&
                  !_isFlowActionPending(task.id) &&
                  (!widget.isFlowManaged ||
                      task.status == catcatch.TaskStatus.running)
              ? () async {
                  final encodedCandidates = widget.isFlowManaged
                      ? task.metadata[
                          catcatch.CatCatchTask.flowSelectionCandidatesKey]
                      : null;
                  final allowedIdentities = encodedCandidates == null
                      ? null
                      : (jsonDecode(encodedCandidates) as List)
                          .cast<String>()
                          .toSet();
                  final identityVersioned = task.metadata.containsKey(
                    catcatch
                        .CatCatchTask.flowSelectionCandidatesIdentityVersionKey,
                  );
                  final selectedMediaList = task.detectedMedia
                      .where(
                        (media) =>
                            (allowedIdentities == null ||
                                catcatch.CatCatchTask
                                    .flowSelectionCandidateAllowed(
                                  candidates: allowedIdentities,
                                  identity: media.selectionIdentity,
                                  url: media.url,
                                  hasByteRange: media.hasByteRange,
                                  identityVersioned: identityVersioned,
                                )) &&
                            selectedIdentities.contains(
                              media.selectionIdentity,
                            ),
                      )
                      .toList();
                  if (selectedMediaList.isEmpty) return;
                  final notifier = ref.read(catcatchTasksProvider.notifier);
                  final mergeAudio = _mergeAudioUrls[task.id];
                  if (mergeAudio != null) {
                    final primaryVideoIdentity =
                        _mergePrimaryVideoIdentities[task.id];
                    final primaryVideoIndex = selectedMediaList.indexWhere(
                      (media) =>
                          media.selectionIdentity == primaryVideoIdentity,
                    );
                    if (primaryVideoIndex > 0) {
                      selectedMediaList.insert(
                        0,
                        selectedMediaList.removeAt(primaryVideoIndex),
                      );
                    }
                  }
                  if (widget.isFlowManaged) {
                    await _performFlowAction(
                      task.id,
                      true,
                      (notifier) => notifier.selectMedia(
                        task.id,
                        selectedMediaList.first,
                        mergeAudioUrl: mergeAudio,
                      ),
                      selectedMediaUrl: selectedMediaList.first.url,
                      selectedMediaIdentity:
                          selectedMediaList.first.selectionIdentity,
                      selectedMediaHasByteRange:
                          selectedMediaList.first.hasByteRange,
                    );
                  } else {
                    notifier.batchSelectMedia(
                      task.id,
                      selectedMediaList,
                      mergeAudioUrl: mergeAudio,
                    );
                  }
                }
              : null,
          icon: Icon(
            _isFlowActionPending(task.id)
                ? Icons.hourglass_top
                : Icons.download,
          ),
          label: Text(
            _isFlowActionPending(task.id)
                ? AppLocalizations.of(context)!.catcatchWaitingForResources
                : selectedIdentities.isNotEmpty
                    ? AppLocalizations.of(context)!
                        .catcatchDownloadSelected(selectedIdentities.length)
                    : AppLocalizations.of(context)!.catcatchSelectResources,
            softWrap: true,
            textAlign: TextAlign.center,
          ),
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSplitTrackGroup(
    BuildContext context,
    catcatch.CatCatchTask task,
    List<MediaResource> group,
    ColorScheme colorScheme,
  ) {
    final audioResources = group.where((m) => m.isAudio).toList();
    final videoResources = group.where((m) => m.isVideo).toList();

    if (audioResources.isEmpty || videoResources.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: TaskStateStyle.waiting.color(colorScheme),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppLocalizations.of(context)!.catcatchPossibleSplit,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: TaskStateStyle.waiting.color(colorScheme),
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            AppLocalizations.of(context)!.catcatchSplitExplanation,
            style: TextStyle(
              fontSize: 12,
              color: TaskStateStyle.waiting.color(colorScheme),
            ),
          ),
          const SizedBox(height: 12),
          if (audioResources.isNotEmpty) ...[
            Text(
              AppLocalizations.of(context)!.catcatchAudioStream,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            ...audioResources.map(
              (audio) => _buildSplitTrackItem(
                context,
                task,
                audio,
                colorScheme,
                isAudio: true,
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (videoResources.isNotEmpty) ...[
            Text(
              AppLocalizations.of(context)!.catcatchVideoStream,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            ...videoResources.map(
              (video) => _buildSplitTrackItem(
                context,
                task,
                video,
                colorScheme,
                isAudio: false,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: _isFlowActionPending(task.id)
                    ? null
                    : () {
                        final primaryVideo = videoResources.first;
                        setState(() {
                          final identities = _getSelectedIdentities(task.id);
                          _mergePrimaryVideoIdentities[task.id] =
                              primaryVideo.selectionIdentity;
                          if (widget.isFlowManaged) identities.clear();
                          identities.add(primaryVideo.selectionIdentity);
                          if (!widget.isFlowManaged) {
                            identities.add(
                              audioResources.first.selectionIdentity,
                            );
                          }
                          _mergeAudioUrls[task.id] = audioResources.first.url;
                        });
                      },
                icon: const Icon(Icons.merge, size: 18),
                label: Text(
                  AppLocalizations.of(context)!.catcatchMergeAudioVideo,
                  style: TextStyle(fontSize: 12),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              OutlinedButton.icon(
                onPressed: _isFlowActionPending(task.id)
                    ? null
                    : () {
                        setState(() {
                          final identities = _getSelectedIdentities(task.id);
                          if (widget.isFlowManaged) {
                            identities
                              ..clear()
                              ..add(videoResources.first.selectionIdentity);
                          } else {
                            for (final v in videoResources) {
                              identities.add(v.selectionIdentity);
                            }
                          }
                          _mergeAudioUrls[task.id] = null;
                          _mergePrimaryVideoIdentities.remove(task.id);
                        });
                      },
                icon: const Icon(Icons.videocam, size: 18),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.catcatchVideoOnly,
                  style: TextStyle(fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              OutlinedButton.icon(
                onPressed: _isFlowActionPending(task.id)
                    ? null
                    : () {
                        setState(() {
                          final identities = _getSelectedIdentities(task.id);
                          if (widget.isFlowManaged) {
                            identities
                              ..clear()
                              ..add(audioResources.first.selectionIdentity);
                          } else {
                            for (final a in audioResources) {
                              identities.add(a.selectionIdentity);
                            }
                          }
                          _mergeAudioUrls[task.id] = null;
                        });
                      },
                icon: const Icon(Icons.audiotrack, size: 18),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.catcatchAudioOnly,
                  style: TextStyle(fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSplitTrackItem(
    BuildContext context,
    catcatch.CatCatchTask task,
    MediaResource media,
    ColorScheme colorScheme, {
    required bool isAudio,
  }) {
    final identity = media.selectionIdentity;
    final isSelected = _isSelected(task.id, identity);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 4),
      color: isSelected
          ? colorScheme.primaryContainer.withValues(alpha: 0.5)
          : colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: isSelected ? colorScheme.primary : colorScheme.outlineVariant,
          width: 1.5,
        ),
      ),
      child: Semantics(
        selected: isSelected,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _isFlowActionPending(task.id)
              ? null
              : () => _toggleSelection(task.id, identity),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Icon(
                  isSelected ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 18,
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedText(
                        _mediaDisplayName(media),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              isSelected ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                      Text(
                        formatSize(media.size, AppLocalizations.of(context)!),
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(
                    Icons.play_circle_filled,
                    size: 26,
                    color: media.canPreview
                        ? colorScheme.primary
                        : Theme.of(context).disabledColor,
                  ),
                  tooltip: media.isPlaylistSegment
                      ? AppLocalizations.of(context)!
                          .catcatchSegmentsPlaylistPreview
                      : isAudio
                          ? AppLocalizations.of(context)!.catcatchPreviewAudio
                          : AppLocalizations.of(context)!.catcatchPreviewVideo,
                  onPressed: media.canPreview
                      ? () => showMediaPreview(
                            context,
                            media,
                            task.title.isNotEmpty ? task.title : task.url,
                          )
                      : null,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildGroupedMediaList(
    catcatch.CatCatchTask task,
    List<MediaResource> mediaList,
    ColorScheme colorScheme, {
    bool allowPartialSplitTracks = false,
  }) {
    if (mediaList.isEmpty) return [];

    final splitGroups = <String, List<MediaResource>>{};
    for (final m in mediaList) {
      if (m.groupId != null && m.isLikelySplitTrack) {
        splitGroups.putIfAbsent(m.groupId!, () => []).add(m);
      }
    }
    final splitIds = allowPartialSplitTracks
        ? <String>{
            for (final group in splitGroups.values)
              if (group.any((media) => media.isAudio) &&
                  group.any((media) => media.isVideo))
                ...group.map((media) => media.url),
          }
        : splitGroups.values.expand((group) => group.map((m) => m.url)).toSet();
    final remaining =
        mediaList.where((m) => !splitIds.contains(m.url)).toList();
    if (remaining.isEmpty) return [];

    final withDuration = <MediaResource>[];
    final withoutDuration = <MediaResource>[];
    for (final m in remaining) {
      if (m.duration != null) {
        withDuration.add(m);
      } else {
        withoutDuration.add(m);
      }
    }

    withDuration.sort((a, b) {
      final aSec = parseDurationToSeconds(a.duration!);
      final bSec = parseDurationToSeconds(b.duration!);
      if (aSec == null && bSec == null) return 0;
      if (aSec == null) return 1;
      if (bSec == null) return -1;
      return aSec.compareTo(bSec);
    });

    final widgets = <Widget>[];

    double? lastDurationSec;
    for (final media in withDuration) {
      final currSec = media.duration != null
          ? parseDurationToSeconds(media.duration!)
          : null;
      final showLabel = currSec != null &&
          (lastDurationSec == null || (currSec - lastDurationSec).abs() > 5);
      if (showLabel) {
        lastDurationSec = currSec;
        final durationLabel = formatDurationSimple(
          media.duration!,
          AppLocalizations.of(context)!,
        );
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Row(
              children: [
                Icon(
                  Icons.schedule,
                  size: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  AppLocalizations.of(context)!.catcatchDuration(durationLabel),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (currSec != null &&
          lastDurationSec != null &&
          (currSec - lastDurationSec).abs() <= 5) {}
      widgets.add(_buildMediaItem(media, task, colorScheme));
    }

    if (withoutDuration.isNotEmpty) {
      if (withDuration.isNotEmpty) {
        widgets.add(const SizedBox(height: 4));
      }
      for (final media in withoutDuration) {
        widgets.add(_buildMediaItem(media, task, colorScheme));
      }
    }

    return widgets;
  }

  Widget _buildMediaItem(
    MediaResource media,
    catcatch.CatCatchTask task,
    ColorScheme colorScheme,
  ) {
    final identity = media.selectionIdentity;
    final isSelected = _isSelected(task.id, identity);
    final isAudioType = isAudioPreviewResource(media);
    final previewUnavailableLabel = media.isPlaylistSegment
        ? AppLocalizations.of(context)!.catcatchPreviewPlaylistOnly
        : AppLocalizations.of(context)!.catcatchPreviewUnsupported;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 6),
      color: isSelected
          ? colorScheme.primary.withValues(alpha: .1)
          : colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: isSelected ? colorScheme.primary : colorScheme.outlineVariant,
          width: isSelected ? 1.5 : 0.5,
        ),
      ),
      child: Semantics(
        selected: isSelected,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _isFlowActionPending(task.id)
              ? null
              : () => _toggleSelection(task.id, identity),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                Icon(
                  isAudioType ? Icons.audiotrack : Icons.videocam,
                  size: 18,
                  color:
                      isAudioType ? colorScheme.tertiary : colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    isSelected
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                    color: isSelected
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    size: 20,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final badge = _ResourceKindBadge(
                            label: media.isPlaylistSegment
                                ? AppLocalizations.of(context)!.catcatchSegment
                                : media.isPlaylist
                                    ? AppLocalizations.of(context)!
                                        .catcatchPlaylist
                                    : AppLocalizations.of(context)!
                                        .catcatchFullVideo,
                          );
                          final filename = ConstrainedText(
                            _mediaDisplayName(media),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w500),
                          );

                          if (constraints.maxWidth < 240) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                badge,
                                const SizedBox(height: 2),
                                filename,
                              ],
                            );
                          }

                          return Row(
                            children: [
                              Flexible(child: badge),
                              const SizedBox(width: 6),
                              Expanded(flex: 2, child: filename),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 2),
                      ConstrainedText(
                        '${formatSize(media.size, AppLocalizations.of(context)!)} · ${media.mimeType ?? formatDisplayName(media.ext)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                      if (!media.canPreview) ...[
                        const SizedBox(height: 2),
                        ConstrainedText(
                          previewUnavailableLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (media.isLikelySplitTrack) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(
                              Icons.call_split,
                              size: 12,
                              color: TaskStateStyle.waiting.color(colorScheme),
                            ),
                            const SizedBox(width: 2),
                            Expanded(
                              child: ConstrainedText(
                                AppLocalizations.of(context)!
                                    .catcatchSeparateTracks,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: TaskStateStyle.waiting.color(
                                    colorScheme,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (media.canPreview)
                  IconButton(
                    icon: Icon(
                      Icons.play_circle_filled,
                      color: colorScheme.primary,
                    ),
                    tooltip: isAudioType
                        ? AppLocalizations.of(context)!.catcatchPreviewAudio
                        : AppLocalizations.of(context)!.catcatchPreviewVideo,
                    onPressed: () {
                      showMediaPreview(
                        context,
                        media,
                        task.title.isNotEmpty ? task.title : task.url,
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpecialFormatConfirm(
    catcatch.CatCatchTask task,
    ColorScheme colorScheme,
  ) {
    return SpecialFormatConfirmation(
      task: task,
      flowPaused:
          widget.isFlowManaged && task.status != catcatch.TaskStatus.running,
      actionPending: _isFlowActionPending(task.id),
      onConfirm: () async {
        if (widget.isFlowManaged) {
          await _performFlowAction(
            task.id,
            false,
            (notifier) => notifier.confirmAndContinue(task.id),
          );
        } else {
          ref.read(catcatchTasksProvider.notifier).confirmAndContinue(task.id);
        }
      },
      onKeepOriginal: () async {
        if (widget.isFlowManaged) {
          await _performFlowAction(
            task.id,
            false,
            (notifier) => notifier.skipConversion(task.id),
          );
        } else {
          ref.read(catcatchTasksProvider.notifier).skipConversion(task.id);
        }
      },
    );
  }

  Widget _buildActionButtons(
    catcatch.CatCatchTask task,
    ColorScheme colorScheme,
  ) {
    final isDownloadingStep = task.steps.any(
      (s) =>
          s.type == catcatch.StepType.downloading && (s.running || s.completed),
    );
    final resumeSupported = task.metadata['resumeSupported'] == 'true';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (isDownloadingStep &&
              task.metadata['resumeSupported'] != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6, right: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    resumeSupported ? Icons.cloud_download : Icons.cloud_off,
                    size: 14,
                    color: resumeSupported
                        ? TaskStateStyle.completed.color(colorScheme)
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      resumeSupported
                          ? AppLocalizations.of(context)!
                              .catcatchResumeSupported
                          : AppLocalizations.of(context)!
                              .catcatchResumeUnsupported,
                      style: TextStyle(
                        fontSize: 11,
                        color: resumeSupported
                            ? TaskStateStyle.completed.color(colorScheme)
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              if (!widget.isFlowManaged &&
                  task.status == catcatch.TaskStatus.running) ...[
                _actionButton(
                  icon: Icons.pause,
                  label: AppLocalizations.of(context)!.catcatchPauseDownload,
                  color: TaskStateStyle.paused.color(colorScheme),
                  onPressed: () => ref
                      .read(catcatchTasksProvider.notifier)
                      .pauseTask(task.id),
                ),
                _actionButton(
                  icon: Icons.delete_outline,
                  label: AppLocalizations.of(context)!.unifiedTaskDelete,
                  color: colorScheme.error,
                  onPressed: () => ref
                      .read(catcatchTasksProvider.notifier)
                      .removeTask(task.id),
                ),
              ],
              if (!widget.isFlowManaged &&
                  task.status == catcatch.TaskStatus.paused) ...[
                _actionButton(
                  icon: Icons.play_arrow,
                  label: resumeSupported
                      ? AppLocalizations.of(context)!.catcatchResumeDownload
                      : AppLocalizations.of(context)!.catcatchRestartDownload,
                  color: colorScheme.primary,
                  onPressed: () => ref
                      .read(catcatchTasksProvider.notifier)
                      .resumeTask(task.id),
                ),
                _actionButton(
                  icon: Icons.delete_outline,
                  label: AppLocalizations.of(context)!.unifiedTaskDelete,
                  color: colorScheme.error,
                  onPressed: () => ref
                      .read(catcatchTasksProvider.notifier)
                      .removeTask(task.id),
                ),
              ],
              if (task.status == catcatch.TaskStatus.completed) ...[
                if (widget.showOpenFileAction &&
                    task.downloadedFilePath != null)
                  _actionButton(
                    icon: Icons.folder_open,
                    label: AppLocalizations.of(context)!.unifiedTaskOpenFile,
                    color: colorScheme.primary,
                    onPressed: () =>
                        openFile(task.downloadedFilePath!, context),
                  ),
                if (!widget.isFlowManaged)
                  _actionButton(
                    icon: Icons.delete_outline,
                    label: AppLocalizations.of(context)!.unifiedTaskDelete,
                    color: colorScheme.error,
                    onPressed: () => ref
                        .read(catcatchTasksProvider.notifier)
                        .removeTask(task.id),
                  ),
              ],
              if (!widget.isFlowManaged &&
                  task.status == catcatch.TaskStatus.failed) ...[
                _actionButton(
                  icon: Icons.refresh,
                  label: AppLocalizations.of(context)!.unifiedTaskRetry,
                  color: colorScheme.primary,
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CatCatchPage(
                        initialUrl: task.url,
                        initialDurationSec: task.expectedDurationSec,
                      ),
                    ),
                  ),
                ),
                _actionButton(
                  icon: Icons.delete_outline,
                  label: AppLocalizations.of(context)!.unifiedTaskDelete,
                  color: colorScheme.error,
                  onPressed: () => ref
                      .read(catcatchTasksProvider.notifier)
                      .removeTask(task.id),
                ),
              ],
            ],
          ),
        ],
      ),
    );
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
          style: const TextStyle(fontSize: 12),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        style: TextButton.styleFrom(
          foregroundColor: color,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        ),
      ),
    );
  }
}

class SpecialFormatConfirmation extends StatelessWidget {
  const SpecialFormatConfirmation({
    super.key,
    required this.task,
    required this.onConfirm,
    required this.onKeepOriginal,
    this.flowPaused = false,
    this.actionPending = false,
  });

  final catcatch.CatCatchTask task;
  final bool flowPaused;
  final bool actionPending;
  final VoidCallback onConfirm;
  final VoidCallback onKeepOriginal;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final format =
        task.metadata['pendingConfirmFormat'] ?? strings.catcatchUnknownFormat;
    final allowWork = !flowPaused &&
        !actionPending &&
        task.status == catcatch.TaskStatus.running;
    final playlist = task.selectedMedia?.isPlaylist ?? false;
    final actions = [
      FilledButton.icon(
        onPressed: allowWork ? onConfirm : null,
        icon: const Icon(Icons.auto_fix_high, size: 18),
        label: ConstrainedText(strings.catcatchAutoProcess, maxLines: 1),
      ),
      OutlinedButton.icon(
        onPressed: allowWork ? onKeepOriginal : null,
        icon: const Icon(Icons.save_alt, size: 18),
        label: ConstrainedText(strings.catcatchKeepOriginalFormat, maxLines: 1),
      ),
    ];
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.settings_suggest,
                size: 20,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist
                          ? strings.catcatchNeedPlaylistProcessing
                          : strings.catcatchSpecialFormatDetected,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      playlist
                          ? strings.catcatchPlaylistInfo(format)
                          : strings.catcatchFormatInfo(format),
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (flowPaused) Text(strings.catcatchContinueBeforeConfirm),
          if (actionPending) Text(strings.catcatchWaitingForResources),
          const SizedBox(height: 8),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: 8,
            overflowSpacing: 4,
            children: actions,
          ),
        ],
      ),
    );
  }
}

class _ResourceKindBadge extends StatelessWidget {
  final String label;

  const _ResourceKindBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = label == AppLocalizations.of(context)!.catcatchSegment
        ? TaskStateStyle.interrupted.color(cs)
        : TaskStateStyle.completed.color(cs);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Semantics(
        label: label,
        excludeSemantics: true,
        child: ConstrainedText(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10,
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
