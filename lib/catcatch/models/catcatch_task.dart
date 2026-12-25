import 'dart:convert';

import 'media_resource.dart';

// =============================================================================
// 步骤类型枚举
// =============================================================================

/// 任务执行步骤类型
enum StepType {
  fetching('获取网页内容'),
  analyzing('分析媒体资源'),
  parsingPlaylist('解析播放列表'),
  filtering('按时长筛选'),
  userSelecting('等待用户选择'),
  downloading('下载'),
  converting('转码/合并'),
  saving('保存到本地');

  final String label;
  const StepType(this.label);
}

// =============================================================================
// 步骤状态
// =============================================================================

/// 单个步骤的状态
class StepStatus {
  final StepType type;
  final bool completed;
  final bool running;
  final bool failed;
  final bool skipped;
  final String? error;
  final int progress; // 0-100，仅 running 时有效
  final String? detail; // 步骤执行详情，可点击展开查看

  const StepStatus({
    required this.type,
    this.completed = false,
    this.running = false,
    this.failed = false,
    this.skipped = false,
    this.error,
    this.progress = 0,
    this.detail,
  });

  // ---------------------------------------------------------------------------
  // 便捷构造
  // ---------------------------------------------------------------------------

  /// 初始待机状态
  factory StepStatus.pending(StepType type) => StepStatus(type: type);

  /// 运行中
  factory StepStatus.running(StepType type) =>
      StepStatus(type: type, running: true, progress: 0);

  /// 已完成
  factory StepStatus.done(StepType type, {String? detail}) =>
      StepStatus(type: type, completed: true, progress: 100, detail: detail);

  /// 已跳过（如因为无需转换直接复制）
  factory StepStatus.skipped(StepType type, {String? detail}) =>
      StepStatus(type: type, skipped: true, progress: 100, detail: detail);

  /// 已失败
  factory StepStatus.fail(StepType type, String? error, {String? detail}) =>
      StepStatus(type: type, failed: true, error: error, detail: detail);

  /// 运行中 + 进度
  factory StepStatus.progressing(StepType type, int progress,
          {String? detail}) =>
      StepStatus(type: type, running: true, progress: progress, detail: detail);

  // ---------------------------------------------------------------------------
  // 序列化
  // ---------------------------------------------------------------------------

  Map<String, dynamic> toMap() => {
        'type': type.name,
        'completed': completed,
        'running': running,
        'failed': failed,
        'skipped': skipped,
        'error': error,
        'progress': progress,
        'detail': detail,
      };

  factory StepStatus.fromMap(Map<String, dynamic> map) => StepStatus(
        type: StepType.values.byName(map['type'] as String),
        completed: map['completed'] as bool? ?? false,
        running: map['running'] as bool? ?? false,
        failed: map['failed'] as bool? ?? false,
        skipped: map['skipped'] as bool? ?? false,
        error: map['error'] as String?,
        progress: map['progress'] as int? ?? 0,
        detail: map['detail'] as String?,
      );

  StepStatus copyWith({
    StepType? type,
    bool? completed,
    bool? running,
    bool? failed,
    bool? skipped,
    String? error,
    int? progress,
    String? detail,
    bool clearError = false,
    bool clearDetail = false,
  }) =>
      StepStatus(
        type: type ?? this.type,
        completed: completed ?? this.completed,
        running: running ?? this.running,
        failed: failed ?? this.failed,
        skipped: skipped ?? this.skipped,
        error: clearError ? null : (error ?? this.error),
        progress: progress ?? this.progress,
        detail: clearDetail ? null : (detail ?? this.detail),
      );

  @override
  String toString() =>
      'StepStatus(${type.label}, completed=$completed, running=$running, '
      'failed=$failed, skipped=$skipped, progress=$progress, error=$error)';
}

// =============================================================================
// 任务整体状态
// =============================================================================

/// 任务整体状态
enum TaskStatus {
  running('运行中'),
  completed('已完成'),
  failed('失败'),
  paused('已暂停'),
  waiting('等待中');

  final String label;
  const TaskStatus(this.label);
}

// =============================================================================
// 任务模型
// =============================================================================

/// 猫抓下载任务
class CatCatchTask {
  static const groupTaskKey = 'catcatchGroupTask';
  static const groupParentIdKey = 'catcatchGroupParentId';
  static const groupChildIdsKey = 'catcatchGroupChildIds';

  bool get isGroupTask => metadata[groupTaskKey] == 'true';
  String? get groupParentId => metadata[groupParentIdKey];
  List<String> get groupChildIds => isGroupTask
      ? (jsonDecode(metadata[groupChildIdsKey] ?? '[]') as List)
          .whereType<String>()
          .toList()
      : const [];

  /// Marks a flow-owned ambiguity picker so the global CatCatch dialog stays
  /// closed while the task-flow card presents its scoped choices.
  static const flowManagedSelectionKey = 'flowManagedSelection';

  /// JSON selection-identity allow-list for the current flow-owned prompt.
  /// Legacy URL-only entries remain accepted for already-persisted tasks.
  static const flowSelectionCandidatesKey = 'flowSelectionCandidates';
  static const flowSelectionCandidatesIdentityVersionKey =
      'flowSelectionCandidatesIdentityVersion';
  static const flowSelectionCandidatesIdentityVersion = '2';

  static bool flowSelectionCandidateAllowed({
    required Set<String> candidates,
    required String identity,
    required String url,
    required bool hasByteRange,
    required bool identityVersioned,
  }) =>
      candidates.contains(identity) ||
      (!identityVersioned && hasByteRange && candidates.contains(url));

  /// Written only after native save registered this exact completed file.
  /// Legacy task records require the task-flow registration fallback.
  static const nativeRegisteredPathKey = 'nativeRegisteredPath';

  /// Marks the fetch step as waiting for a user to finish in BrowserPage.
  static const webViewRecoveryRequiredKey = 'webViewRecoveryRequired';

  // Keep ownership across immutable updates without persisting runtime state.
  final Object? _runtimeIdentity;
  Object get runtimeIdentity => _runtimeIdentity ?? this;
  final Map<String, String> _runtimeBrowserCookieHeadersByUrl;

  String? browserCookieHeaderForUrl(String url) {
    return _runtimeBrowserCookieHeadersByUrl[url];
  }

  final String id;
  final String url;
  final int expectedDurationSec;
  final String title;
  final TaskStatus status;
  final List<StepStatus> steps;
  final String? error;
  final DateTime createdAt;
  final DateTime? completedAt;
  final DateTime? statusChangedAt;
  final List<MediaResource> detectedMedia;
  final MediaResource? selectedMedia;
  final int progress;
  final String? downloadedFilePath;
  final String? outputVersion;
  final Map<String, String> metadata;

  /// Cumulative bytes received during the download step (byte-granularity
  /// progress signal). Useful when the server sends no Content-Length
  /// (chunked transfer): percent progress stays 0 while bytes stream in,
  /// so stall detection must look at bytes, not percent.
  final int downloadedBytes;

  const CatCatchTask({
    required this.id,
    required this.url,
    required this.expectedDurationSec,
    this.title = '',
    this.status = TaskStatus.running,
    this.steps = const [],
    this.error,
    required this.createdAt,
    this.completedAt,
    this.statusChangedAt,
    this.detectedMedia = const [],
    this.selectedMedia,
    this.progress = 0,
    this.downloadedFilePath,
    this.outputVersion,
    this.metadata = const {},
    this.downloadedBytes = 0,
    Object? runtimeIdentity,
    Map<String, String> runtimeBrowserCookieHeadersByUrl = const {},
  })  : _runtimeIdentity = runtimeIdentity,
        _runtimeBrowserCookieHeadersByUrl = runtimeBrowserCookieHeadersByUrl;

  // ---------------------------------------------------------------------------
  // copyWith
  // ---------------------------------------------------------------------------

  CatCatchTask copyWith({
    String? id,
    String? url,
    int? expectedDurationSec,
    String? title,
    TaskStatus? status,
    List<StepStatus>? steps,
    String? error,
    DateTime? createdAt,
    DateTime? completedAt,
    DateTime? statusChangedAt,
    List<MediaResource>? detectedMedia,
    MediaResource? selectedMedia,
    int? progress,
    String? downloadedFilePath,
    String? outputVersion,
    Map<String, String>? metadata,
    int? downloadedBytes,
    bool clearError = false,
    bool clearCompletedAt = false,
    bool clearDownloadedFilePath = false,
    bool clearSelectedMedia = false,
    Map<String, String>? runtimeBrowserCookieHeadersByUrl,
    bool clearRuntimeBrowserCookieHeader = false,
  }) {
    final newStatus = status ?? this.status;
    final newStatusChangedAt = statusChangedAt ??
        (status != null && status != this.status
            ? DateTime.now()
            : this.statusChangedAt);

    return CatCatchTask(
      runtimeIdentity: runtimeIdentity,
      runtimeBrowserCookieHeadersByUrl: clearRuntimeBrowserCookieHeader
          ? const {}
          : runtimeBrowserCookieHeadersByUrl == null
              ? _runtimeBrowserCookieHeadersByUrl
              : Map.unmodifiable(runtimeBrowserCookieHeadersByUrl),
      id: id ?? this.id,
      url: url ?? this.url,
      expectedDurationSec: expectedDurationSec ?? this.expectedDurationSec,
      title: title ?? this.title,
      status: newStatus,
      steps: steps ?? this.steps,
      error: clearError ? null : (error ?? this.error),
      createdAt: createdAt ?? this.createdAt,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      statusChangedAt: newStatusChangedAt,
      detectedMedia: detectedMedia ?? this.detectedMedia,
      selectedMedia:
          clearSelectedMedia ? null : (selectedMedia ?? this.selectedMedia),
      progress: progress ?? this.progress,
      outputVersion:
          clearDownloadedFilePath ? null : outputVersion ?? this.outputVersion,
      downloadedFilePath: clearDownloadedFilePath
          ? null
          : (downloadedFilePath ?? this.downloadedFilePath),
      metadata: metadata ?? this.metadata,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
    );
  }

  /// Builds the same task at the first step after an interactive browser
  /// recovery, retaining any media found before the pause.
  CatCatchTask? resumeAfterBrowserRecovery({
    required List<MediaResource> recoveredMedia,
    String? pageTitle,
    Map<String, String> cookieHeadersByUrl = const {},
  }) {
    if (status != TaskStatus.paused ||
        metadata[webViewRecoveryRequiredKey] != 'true') {
      return null;
    }
    final media = <MediaResource>[];
    final mediaIndexByIdentity = <String, int>{};
    for (final resource in detectedMedia) {
      final identity = resource.selectionIdentity;
      if (mediaIndexByIdentity.containsKey(identity)) continue;
      mediaIndexByIdentity[identity] = media.length;
      media.add(resource);
    }
    for (final resource in recoveredMedia) {
      final identity = resource.selectionIdentity;
      final existingIndex = mediaIndexByIdentity[identity];
      if (existingIndex == null) {
        mediaIndexByIdentity[identity] = media.length;
        media.add(resource);
      } else {
        // Browser recovery carries fresher metadata for a selection that an
        // earlier headless scan may have classified incompletely.
        media[existingIndex] = resource;
      }
    }
    if (media.isEmpty) return null;

    final nextSteps = List<StepStatus>.from(steps);
    while (nextSteps.length < StepType.values.length) {
      nextSteps.add(StepStatus.pending(StepType.values[nextSteps.length]));
    }
    nextSteps[0] = StepStatus.done(
      StepType.fetching,
      detail: '浏览器中获取到${media.length}个资源',
    );
    nextSteps[1] = StepStatus.done(StepType.analyzing);
    final nextMetadata = Map<String, String>.from(metadata)
      ..remove(webViewRecoveryRequiredKey);
    return copyWith(
      status: TaskStatus.running,
      steps: nextSteps,
      detectedMedia: media,
      metadata: nextMetadata,
      title: pageTitle?.trim().isNotEmpty == true ? pageTitle!.trim() : title,
      runtimeBrowserCookieHeadersByUrl: cookieHeadersByUrl,
      clearError: true,
    );
  }

  // ---------------------------------------------------------------------------
  // 序列化
  // ---------------------------------------------------------------------------

  Map<String, dynamic> toMap() => {
        'id': id,
        'url': url,
        'expectedDurationSec': expectedDurationSec,
        'title': title,
        'status': status.name,
        'steps': steps.map((s) => s.toMap()).toList(),
        'error': error,
        'createdAt': createdAt.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
        'statusChangedAt': statusChangedAt?.toIso8601String(),
        'detectedMedia': detectedMedia.map((m) => m.toMap()).toList(),
        'selectedMedia': selectedMedia?.toMap(),
        'progress': progress,
        'downloadedFilePath': downloadedFilePath,
        if (outputVersion != null) 'outputVersion': outputVersion,
        'metadata': metadata,
        'downloadedBytes': downloadedBytes,
      };

  factory CatCatchTask.fromMap(Map<String, dynamic> map) => CatCatchTask(
        id: map['id'] as String,
        url: map['url'] as String,
        expectedDurationSec: map['expectedDurationSec'] as int,
        title: map['title'] as String? ?? '',
        status: TaskStatus.values.byName(map['status'] as String? ?? 'running'),
        steps: (map['steps'] as List?)
                ?.map((s) =>
                    StepStatus.fromMap(Map<String, dynamic>.from(s as Map)))
                .toList() ??
            [],
        error: map['error'] as String?,
        createdAt: DateTime.tryParse(map['createdAt'] as String? ?? '') ??
            DateTime.now(),
        completedAt: map['completedAt'] != null
            ? DateTime.tryParse(map['completedAt'] as String)
            : null,
        statusChangedAt: map['statusChangedAt'] != null
            ? DateTime.tryParse(map['statusChangedAt'] as String)
            : null,
        detectedMedia: (map['detectedMedia'] as List?)
                ?.map((m) =>
                    MediaResource.fromMap(Map<String, dynamic>.from(m as Map)))
                .toList() ??
            [],
        selectedMedia: map['selectedMedia'] != null
            ? MediaResource.fromMap(
                Map<String, dynamic>.from(map['selectedMedia'] as Map))
            : null,
        progress: map['progress'] as int? ?? 0,
        outputVersion: map['outputVersion'] as String?,
        downloadedFilePath: map['downloadedFilePath'] as String?,
        metadata: Map<String, String>.from(map['metadata'] as Map? ?? {}),
        downloadedBytes: map['downloadedBytes'] as int? ?? 0,
      );

  @override
  String toString() =>
      'CatCatchTask(id=$id, title=$title, status=${status.label}, progress=$progress)';
}
