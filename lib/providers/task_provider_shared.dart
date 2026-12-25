import '../providers/provider_config.dart';

// ============================================================================
// 任务状态枚举
// ============================================================================

enum TaskStatus { running, completed, failed, paused, waiting }

// ============================================================================
// 合成任务模型
// ============================================================================

class SynthesisTask {
  final String id;
  final String title;
  final TaskStatus status;
  final String? error;
  final DateTime createdAt;
  final DateTime? completedAt;
  final DateTime? statusChangedAt;

  // 用于重试的完整参数
  final String text;
  final ProviderConfigItem providerConfig;
  final ModelConfig modelConfig;
  final Map<String, String>? customParams;
  final Map<String, dynamic>? trimPreset;

  /// 原始请求体 JSON（用于错误详情展示，不做解析）
  final String? originalRequest;

  /// 原始错误响应体（用于错误详情展示，不做解析）
  final String? originalResponse;

  // File path for "open file" button
  final String? downloadedFilePath;
  final String? outputVersion;

  /// 生成的音频保存到的文件夹路径（空字符串表示根目录）。
  /// 由语音合成页面选择，重试时沿用。
  final String folder;

  /// Existing audio to remove after a replacement has been saved successfully.
  final String? replaceRecordId;
  final String? replaceVersion;

  SynthesisTask({
    required this.id,
    required this.title,
    this.status = TaskStatus.running,
    this.error,
    DateTime? createdAt,
    this.completedAt,
    this.statusChangedAt,
    required this.text,
    required this.providerConfig,
    required this.modelConfig,
    this.customParams,
    this.trimPreset,
    this.originalRequest,
    this.originalResponse,
    this.downloadedFilePath,
    this.outputVersion,
    this.folder = '',
    this.replaceRecordId,
    this.replaceVersion,
  }) : createdAt = createdAt ?? DateTime.now();

  SynthesisTask copyWith({
    ProviderConfigItem? providerConfig,
    ModelConfig? modelConfig,
    TaskStatus? status,
    String? error,
    DateTime? completedAt,
    DateTime? statusChangedAt,
    String? originalRequest,
    String? originalResponse,
    String? downloadedFilePath,
    String? outputVersion,
    Map<String, String>? customParams,
    bool clearCompletedAt = false,
    bool clearDownloadedFilePath = false,
    bool clearReplaceRecordId = false,
    String? folder,
    String? replaceRecordId,
    String? replaceVersion,
  }) {
    final newStatus = status ?? this.status;
    final newStatusChangedAt = statusChangedAt ??
        (status != null && status != this.status
            ? DateTime.now()
            : this.statusChangedAt);
    return SynthesisTask(
      id: id,
      title: title,
      status: newStatus,
      error: error,
      createdAt: createdAt,
      completedAt: clearCompletedAt ? null : completedAt ?? this.completedAt,
      statusChangedAt: newStatusChangedAt,
      text: text,
      providerConfig: providerConfig ?? this.providerConfig,
      modelConfig: modelConfig ?? this.modelConfig,
      customParams: customParams ?? this.customParams,
      trimPreset: trimPreset,
      originalRequest: originalRequest ?? this.originalRequest,
      originalResponse: originalResponse ?? this.originalResponse,
      outputVersion:
          clearDownloadedFilePath ? null : outputVersion ?? this.outputVersion,
      downloadedFilePath: clearDownloadedFilePath
          ? null
          : (downloadedFilePath ?? this.downloadedFilePath),
      folder: folder ?? this.folder,
      replaceVersion:
          clearReplaceRecordId ? null : replaceVersion ?? this.replaceVersion,
      replaceRecordId:
          clearReplaceRecordId ? null : replaceRecordId ?? this.replaceRecordId,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'status': status.name,
        'error': error,
        'createdAt': createdAt.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
        'statusChangedAt': statusChangedAt?.toIso8601String(),
        'text': text,
        'providerConfig': providerConfig.toMap(),
        'modelConfig': modelConfig.toMap(),
        'customParams': customParams,
        'trimPreset': trimPreset,
        'originalRequest': originalRequest,
        'originalResponse': originalResponse,
        if (downloadedFilePath != null)
          'downloadedFilePath': downloadedFilePath,
        if (outputVersion != null) 'outputVersion': outputVersion,
        'folder': folder,
        if (replaceVersion != null) 'replaceVersion': replaceVersion,
        if (replaceRecordId != null) 'replaceRecordId': replaceRecordId,
      };

  factory SynthesisTask.fromMap(Map<String, dynamic> map) => SynthesisTask(
        id: map['id'] as String,
        title: map['title'] as String,
        status: TaskStatus.values.byName(map['status'] as String),
        error: map['error'] as String?,
        createdAt: DateTime.parse(map['createdAt'] as String),
        completedAt: map['completedAt'] != null
            ? DateTime.parse(map['completedAt'] as String)
            : null,
        statusChangedAt: map['statusChangedAt'] != null
            ? DateTime.parse(map['statusChangedAt'] as String)
            : null,
        text: map['text'] as String,
        providerConfig: ProviderConfigItem.fromMap(
            map['providerConfig'] as Map<String, dynamic>),
        modelConfig:
            ModelConfig.fromMap(map['modelConfig'] as Map<String, dynamic>),
        customParams: map['customParams'] != null
            ? Map<String, String>.from(map['customParams'] as Map)
            : null,
        trimPreset: map['trimPreset'] != null
            ? Map<String, dynamic>.from(map['trimPreset'] as Map)
            : null,
        originalRequest: map['originalRequest'] as String?,
        originalResponse: map['originalResponse'] as String?,
        outputVersion: map['outputVersion'] as String?,
        downloadedFilePath: map['downloadedFilePath'] as String?,
        folder: map['folder'] as String? ?? '',
        replaceVersion: map['replaceVersion'] as String?,
        replaceRecordId: map['replaceRecordId'] as String?,
      );
}
