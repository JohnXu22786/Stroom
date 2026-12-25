import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../providers/task_provider_shared.dart';
import 'flow_launch_snapshot.dart';
import 'flow_payload.dart';
import 'io_type.dart';

class FlowRunInput {
  final String text;
  final int durationSec;
  final bool hasDurationSecOverride;
  final String? mimeType;
  final String? fileName;

  /// Picker copy retained while an execution can retry this input.
  final String? ownedStoragePath;

  /// Stable key in an app media manifest, independent of its current resolved
  /// path inside the application container.
  final String? manifestStoragePath;
  final String? fileVersion;
  final FlowInputManifestType? manifestType;

  /// Ordered CatCatch URL cards submitted together as one logical execution.
  final List<FlowRunInput> childInputs;

  /// Original card position, retained for validation errors after empty cards
  /// are ignored.
  final int? sourceIndex;
  const FlowRunInput({
    required this.text,
    this.durationSec = 0,
    this.hasDurationSecOverride = false,
    this.mimeType,
    this.fileName,
    this.ownedStoragePath,
    this.manifestStoragePath,
    this.fileVersion,
    this.manifestType,
    this.childInputs = const [],
    this.sourceIndex,
  });

  Map<String, dynamic> toMap() => {
        'text': text,
        if (durationSec != 0) 'durationSec': durationSec,
        if (hasDurationSecOverride) 'hasDurationSecOverride': true,
        if (mimeType != null) 'mimeType': mimeType,
        if (fileName != null) 'fileName': fileName,
        if (ownedStoragePath != null) 'ownedStoragePath': ownedStoragePath,
        if (manifestStoragePath != null)
          'manifestStoragePath': manifestStoragePath,
        if (fileVersion != null) 'fileVersion': fileVersion,
        if (manifestType != null) 'manifestType': manifestType!.name,
        if (sourceIndex != null) 'sourceIndex': sourceIndex,
        if (childInputs.isNotEmpty)
          'childInputs': childInputs.map((input) => input.toMap()).toList(),
      };

  factory FlowRunInput.fromMap(Map<String, dynamic> map) => FlowRunInput(
        text: map['text'] as String? ?? '',
        durationSec: map['durationSec'] as int? ?? 0,
        hasDurationSecOverride: map['hasDurationSecOverride'] as bool? ?? false,
        mimeType: map['mimeType'] as String?,
        fileName: map['fileName'] as String?,
        ownedStoragePath: map['ownedStoragePath'] as String?,
        manifestStoragePath: map['manifestStoragePath'] as String?,
        fileVersion: map['fileVersion'] as String?,
        manifestType: FlowInputManifestType.values
            .where((type) => type.name == map['manifestType'])
            .firstOrNull,
        sourceIndex: map['sourceIndex'] as int?,
        childInputs: (map['childInputs'] as List? ?? const [])
            .whereType<Map>()
            .map(
                (item) => FlowRunInput.fromMap(Map<String, dynamic>.from(item)))
            .toList(growable: false),
      );
}

@immutable
class FlowChildOperation {
  final int sourceIndex;
  final String input;
  final int durationSec;
  final String? taskId;
  final FlowStepOutcome outcome;
  final FlowPayload? result;
  final String? error;

  const FlowChildOperation({
    required this.sourceIndex,
    required this.input,
    required this.durationSec,
    this.taskId,
    this.outcome = FlowStepOutcome.pending,
    this.result,
    this.error,
  });

  FlowChildOperation copyWith({
    String? input,
    String? taskId,
    FlowStepOutcome? outcome,
    FlowPayload? result,
    String? error,
    bool clearError = false,
    bool clearResult = false,
  }) =>
      FlowChildOperation(
        sourceIndex: sourceIndex,
        input: input ?? this.input,
        durationSec: durationSec,
        taskId: taskId ?? this.taskId,
        outcome: outcome ?? this.outcome,
        result: clearResult ? null : result ?? this.result,
        error: clearError ? null : error ?? this.error,
      );

  Map<String, dynamic> toMap() => {
        'sourceIndex': sourceIndex,
        'input': input,
        'durationSec': durationSec,
        if (taskId != null) 'taskId': taskId,
        'outcome': outcome.name,
        if (result != null) 'result': result!.toMap(),
        if (error != null) 'error': error,
      };

  factory FlowChildOperation.fromMap(Map<String, dynamic> map) =>
      FlowChildOperation(
        sourceIndex: map['sourceIndex'] as int? ?? 0,
        input: map['input'] as String? ?? '',
        durationSec: map['durationSec'] as int? ?? 0,
        taskId: map['taskId'] as String?,
        outcome: FlowStepOutcome.values
                .where((value) => value.name == map['outcome'])
                .firstOrNull ??
            FlowStepOutcome.pending,
        result: map['result'] is Map
            ? FlowPayload.fromMap(
                Map<String, dynamic>.from(map['result'] as Map),
              )
            : null,
        error: map['error'] as String?,
      );
}

enum FlowInputManifestType { image, audio, video }

enum FlowExecutionStatus {
  waiting,
  running,
  paused,
  completed,
  failed,
  cancelled,
  interrupted,
}

enum FlowStepOutcome {
  pending,
  running,
  paused,
  succeeded,
  failed,
  skipped,
  cancelled,
  interrupted,
}

/// Durable progress for cleaning a temporary result after its successor has
/// stored a result. `pending` is safe to retry if the app exits mid-delete.
enum FlowArtifactCleanupStatus { none, pending, cleaned }

@immutable
class FlowSubTask {
  final String id;
  final String blockTypeKey;
  final String blockLabel;
  final String subTaskId;
  final String subTaskType;
  final TaskStatus status;
  final FlowStepOutcome outcome;
  final FlowPayload? result;
  final FlowArtifactCleanupStatus artifactCleanupStatus;
  final List<String> temporaryFileReferenceSubTaskIds;
  final List<FlowChildOperation> childOperations;
  FlowSubTask({
    String? id,
    required this.blockTypeKey,
    required this.blockLabel,
    required this.subTaskId,
    required this.subTaskType,
    this.status = TaskStatus.running,
    FlowStepOutcome? outcome,
    this.result,
    this.artifactCleanupStatus = FlowArtifactCleanupStatus.none,
    this.temporaryFileReferenceSubTaskIds = const [],
    this.childOperations = const [],
  })  : id = id ?? const Uuid().v4(),
        outcome = outcome ?? outcomeFor(status);

  /// Child tasks whose downloaded file path may still reference this step's
  /// temporary output, including a previous child replaced during resume.
  List<String> get temporaryFileReferenceTaskIdsToClear => {
        ...temporaryFileReferenceSubTaskIds,
        ...childOperations.map((child) => child.taskId).whereType<String>(),
        subTaskId,
      }.where((taskId) => taskId.isNotEmpty).toList(growable: false);

  static FlowStepOutcome outcomeFor(TaskStatus status) => switch (status) {
        TaskStatus.running => FlowStepOutcome.running,
        TaskStatus.waiting => FlowStepOutcome.pending,
        TaskStatus.paused => FlowStepOutcome.paused,
        TaskStatus.completed => FlowStepOutcome.succeeded,
        TaskStatus.failed => FlowStepOutcome.failed,
      };
  FlowSubTask copyWithStatus(TaskStatus status) =>
      copyWith(status: status, outcome: outcomeFor(status));
  FlowSubTask copyWith({
    String? subTaskId,
    TaskStatus? status,
    FlowStepOutcome? outcome,
    FlowPayload? result,
    FlowArtifactCleanupStatus? artifactCleanupStatus,
    List<String>? temporaryFileReferenceSubTaskIds,
    List<FlowChildOperation>? childOperations,
    bool clearResult = false,
  }) =>
      FlowSubTask(
        id: id,
        blockTypeKey: blockTypeKey,
        blockLabel: blockLabel,
        subTaskId: subTaskId ?? this.subTaskId,
        subTaskType: subTaskType,
        status: status ?? this.status,
        outcome: outcome ?? this.outcome,
        result: clearResult ? null : result ?? this.result,
        artifactCleanupStatus:
            artifactCleanupStatus ?? this.artifactCleanupStatus,
        temporaryFileReferenceSubTaskIds: temporaryFileReferenceSubTaskIds ??
            this.temporaryFileReferenceSubTaskIds,
        childOperations: childOperations ?? this.childOperations,
      );
  Map<String, dynamic> toMap() => {
        'id': id,
        'blockTypeKey': blockTypeKey,
        'blockLabel': blockLabel,
        'subTaskId': subTaskId,
        'subTaskType': subTaskType,
        'status': status.name,
        'outcome': outcome.name,
        if (result != null) 'result': result!.toMap(),
        if (artifactCleanupStatus != FlowArtifactCleanupStatus.none)
          'artifactCleanupStatus': artifactCleanupStatus.name,
        if (temporaryFileReferenceSubTaskIds.isNotEmpty)
          'temporaryFileReferenceSubTaskIds': temporaryFileReferenceSubTaskIds,
        if (childOperations.isNotEmpty)
          'childOperations':
              childOperations.map((child) => child.toMap()).toList(),
      };
  factory FlowSubTask.fromMap(Map<String, dynamic> map) => FlowSubTask(
        id: map['id'] as String?,
        blockTypeKey: map['blockTypeKey'] as String? ?? '',
        blockLabel: map['blockLabel'] as String? ?? '',
        subTaskId: map['subTaskId'] as String? ?? '',
        subTaskType: map['subTaskType'] as String? ?? '',
        status: TaskStatus.values
                .where((s) => s.name == map['status'])
                .firstOrNull ??
            TaskStatus.running,
        outcome: FlowStepOutcome.values
            .where((s) => s.name == map['outcome'])
            .firstOrNull,
        artifactCleanupStatus: FlowArtifactCleanupStatus.values
                .where((status) => status.name == map['artifactCleanupStatus'])
                .firstOrNull ??
            FlowArtifactCleanupStatus.none,
        temporaryFileReferenceSubTaskIds:
            (map['temporaryFileReferenceSubTaskIds'] as List?)
                    ?.whereType<String>()
                    .toList(growable: false) ??
                const [],
        childOperations: (map['childOperations'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (item) =>
                  FlowChildOperation.fromMap(Map<String, dynamic>.from(item)),
            )
            .toList(growable: false),
        result: map['result'] is Map
            ? FlowPayload.fromMap(
                Map<String, dynamic>.from(map['result'] as Map))
            : null,
      );
}

@immutable
class TaskFlowExecution {
  final String id;
  final String flowId;
  final String flowName;
  final FlowExecutionStatus status;
  final DateTime createdAt;
  final DateTime? completedAt;
  final List<FlowSubTask> subTasks;
  final String? error;
  final String inputText;
  final List<FlowRunInput> initialInputs;
  final int inputDurationSec;
  final String? inputMimeType;
  final IOType? inputType;
  final String? inputFileName;
  final String? inputStoragePath;
  final String? inputManifestStoragePath;
  final String? inputFileVersion;
  final FlowInputManifestType? inputManifestType;
  final bool queued;
  final String? batchId;
  final int batchIndex;
  final FlowLaunchSnapshot? snapshot;
  bool get isTerminal => [
        FlowExecutionStatus.completed,
        FlowExecutionStatus.failed,
        FlowExecutionStatus.cancelled,
        FlowExecutionStatus.interrupted,
      ].contains(status);
  bool get canResume =>
      snapshot != null &&
      [
        FlowExecutionStatus.paused,
        FlowExecutionStatus.failed,
        FlowExecutionStatus.interrupted,
      ].contains(status);
  TaskFlowExecution({
    String? id,
    required this.flowId,
    required this.flowName,
    this.status = FlowExecutionStatus.running,
    DateTime? createdAt,
    this.completedAt,
    List<FlowSubTask> subTasks = const [],
    this.error,
    this.inputText = '',
    List<FlowRunInput> initialInputs = const [],
    this.inputDurationSec = 0,
    this.inputMimeType,
    this.inputType,
    this.inputFileName,
    this.inputStoragePath,
    this.inputManifestStoragePath,
    this.inputFileVersion,
    this.inputManifestType,
    this.queued = false,
    this.batchId,
    this.batchIndex = 0,
    this.snapshot,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now(),
        subTasks = List.unmodifiable(subTasks),
        initialInputs = List.unmodifiable(initialInputs);
  TaskFlowExecution copyWith({
    FlowExecutionStatus? status,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    List<FlowSubTask>? subTasks,
    String? error,
    bool clearError = false,
    String? inputText,
    int? inputDurationSec,
    String? inputMimeType,
    IOType? inputType,
    String? inputFileName,
    String? inputStoragePath,
    bool? queued,
  }) =>
      TaskFlowExecution(
        id: id,
        flowId: flowId,
        flowName: flowName,
        status: status ?? this.status,
        createdAt: createdAt,
        completedAt: clearCompletedAt ? null : completedAt ?? this.completedAt,
        subTasks: subTasks ?? this.subTasks,
        error: clearError ? null : error ?? this.error,
        inputText: inputText ?? this.inputText,
        initialInputs: initialInputs,
        inputDurationSec: inputDurationSec ?? this.inputDurationSec,
        inputMimeType: inputMimeType ?? this.inputMimeType,
        inputType: inputType ?? this.inputType,
        inputFileName: inputFileName ?? this.inputFileName,
        inputStoragePath: inputStoragePath ?? this.inputStoragePath,
        inputManifestStoragePath:
            inputManifestStoragePath ?? this.inputManifestStoragePath,
        inputFileVersion: inputFileVersion,
        inputManifestType: inputManifestType ?? this.inputManifestType,
        queued: queued ?? this.queued,
        batchId: batchId,
        batchIndex: batchIndex,
        snapshot: snapshot,
      );
  TaskStatus get taskStatus => switch (status) {
        FlowExecutionStatus.waiting => TaskStatus.waiting,
        FlowExecutionStatus.running => TaskStatus.running,
        FlowExecutionStatus.paused ||
        FlowExecutionStatus.interrupted ||
        FlowExecutionStatus.cancelled =>
          TaskStatus.paused,
        FlowExecutionStatus.completed => TaskStatus.completed,
        FlowExecutionStatus.failed => TaskStatus.failed,
      };
  Map<String, dynamic> toMap() => {
        'id': id,
        'flowId': flowId,
        'flowName': flowName,
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        if (completedAt != null) 'completedAt': completedAt!.toIso8601String(),
        'subTasks': subTasks.map((s) => s.toMap()).toList(),
        if (error != null) 'error': error,
        'inputText': inputText,
        if (initialInputs.isNotEmpty)
          'initialInputs': initialInputs.map((input) => input.toMap()).toList(),
        if (inputDurationSec > 0) 'inputDurationSec': inputDurationSec,
        if (inputMimeType != null) 'inputMimeType': inputMimeType,
        if (inputType != null) 'inputType': inputType!.name,
        if (inputFileName != null) 'inputFileName': inputFileName,
        if (inputStoragePath != null) 'inputStoragePath': inputStoragePath,
        if (inputManifestStoragePath != null)
          'inputManifestStoragePath': inputManifestStoragePath,
        if (inputFileVersion != null) 'inputFileVersion': inputFileVersion,
        if (inputManifestType != null)
          'inputManifestType': inputManifestType!.name,
        if (batchId != null) 'batchId': batchId,
        'batchIndex': batchIndex,
        if (snapshot != null) 'snapshot': snapshot!.toMap(),
      };
  factory TaskFlowExecution.fromMap(
    Map<String, dynamic> map,
  ) =>
      TaskFlowExecution(
        id: map['id'] as String?,
        flowId: map['flowId'] as String? ?? '',
        flowName: map['flowName'] as String? ?? '',
        status: FlowExecutionStatus.values
                .where((s) => s.name == map['status'])
                .firstOrNull ??
            FlowExecutionStatus.running,
        createdAt: DateTime.tryParse(map['createdAt'] as String? ?? ''),
        completedAt: DateTime.tryParse(map['completedAt'] as String? ?? ''),
        subTasks: (map['subTasks'] as List? ?? [])
            .map(
                (s) => FlowSubTask.fromMap(Map<String, dynamic>.from(s as Map)))
            .toList(),
        error: map['error'] as String?,
        inputText: map['inputText'] as String? ?? '',
        initialInputs: (map['initialInputs'] as List? ?? const [])
            .whereType<Map>()
            .map(
                (item) => FlowRunInput.fromMap(Map<String, dynamic>.from(item)))
            .toList(growable: false),
        inputDurationSec: map['inputDurationSec'] as int? ?? 0,
        inputMimeType: map['inputMimeType'] as String?,
        inputType:
            IOType.values.where((t) => t.name == map['inputType']).firstOrNull,
        inputFileName: map['inputFileName'] as String?,
        inputStoragePath: map['inputStoragePath'] as String?,
        inputManifestStoragePath: map['inputManifestStoragePath'] as String?,
        inputFileVersion: map['inputFileVersion'] as String?,
        inputManifestType: FlowInputManifestType.values
            .where((type) => type.name == map['inputManifestType'])
            .firstOrNull,
        batchId: map['batchId'] as String?,
        batchIndex: map['batchIndex'] as int? ?? 0,
        snapshot: map['snapshot'] is Map
            ? FlowLaunchSnapshot.fromMap(
                Map<String, dynamic>.from(map['snapshot'] as Map),
              )
            : null,
      );
}
