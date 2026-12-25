import 'dart:convert';
import 'dart:typed_data';

import '../../../utils/file_record.dart';
import '../../../services/directory_mode.dart';
import '../../../l10n/app_localizations.dart';
import '../../../providers/background_task_provider.dart';
import '../../../providers/task_provider_shared.dart';
import '../../../utils/text_manifest.dart';
import '../../providers/task_flow_execution_provider.dart';

/// A cancelled or otherwise finished execution can remain in the task list.
/// Child work must stop before saving output even when its record still exists.
bool isFlowExecutionActive(
  TaskFlowExecutionNotifier execNotifier,
  String execId,
) {
  final execution = execNotifier.execution(execId);
  return execution != null && !execution.isTerminal;
}

void failSubTask(
  BackgroundTaskNotifier bgNotifier,
  String taskId,
  TaskFlowExecutionNotifier execNotifier,
  String execId,
  String flowSubTaskId,
  String error, {
  Map<String, dynamic>? rawRequest,
  Map<String, dynamic>? rawResponse,
  Iterable<String> ocrCredentialValuesForSanitization = const [],
  AppLocalizations? localizations,
}) {
  bgNotifier.failTask(
    taskId,
    error: error,
    rawRequest: rawRequest,
    rawResponse: rawResponse,
    ocrCredentialValuesForSanitization: ocrCredentialValuesForSanitization,
    localizations: localizations,
  );
  execNotifier.updateSubTaskStatus(execId, flowSubTaskId, TaskStatus.failed);
}

/// Reads an int-typed block param safely.
///
/// Block params are `dynamic`: the editor stores `int` for dropdowns,
/// `num` for number fields, and JSON persistence round-trips numbers as
/// `num` and strings as `String`. `int.tryParse` on a `num` throws a
/// runtime `TypeError`, so values must be coerced before parsing.
int asIntParam(Map<String, dynamic> params, String key, int fallback) {
  final raw = params[key];
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '') ?? fallback;
}

/// Reads a String-typed block param safely.
///
/// Number fields store `num`; passing those directly into a
/// `Map<String, String>` throws a runtime `TypeError`. Values are
/// stringified (or the fallback returned) instead.
String asStringParam(
  Map<String, dynamic> params,
  String key,
  String fallback,
) {
  final raw = params[key];
  if (raw == null) return fallback;
  return raw is String ? raw : raw.toString();
}

String currentSaveFolder(TaskFlowExecutionNotifier notifier, String executionId,
    String blockId, String fallback,
    {String key = 'saveFolder'}) {
  if (!DirectoryMode.enabled) return fallback;
  final current = notifier
      .execution(executionId)
      ?.snapshot
      ?.flow
      .blocks
      .where((block) => block.id == blockId)
      .firstOrNull;
  return current == null
      ? fallback
      : asStringParam(current.params, key, fallback);
}

Future<String?> saveTextForFlow(
  String text, {
  String saveFolder = '',
  String? title,
  String Function()? currentFolder,
  void Function(String)? onVersion,

  /// Optional guard checked right before the gallery record is committed.
  /// Flow executors pass a check that the execution is still active, so a
  /// flow cancelled or deleted mid-save does not leave a gallery record.
  bool Function()? shouldCommit,
}) async {
  if (text.isEmpty) return null;
  final bytes = Uint8List.fromList(utf8.encode(text));
  if (DirectoryMode.enabled) {
    if (shouldCommit != null && !shouldCommit()) return null;
    final output = await TextManifest.library.saveOutput(
        currentFolder ?? () => saveFolder, title ?? 'FLOW', 'txt', bytes);
    if (shouldCommit != null && !shouldCommit()) {
      await TextManifest.library.discard(output.record);
      return null;
    }
    onVersion?.call(output.record.fileVersion);
    return output.path;
  }
  final hash = computeTextHash(bytes);

  if (shouldCommit != null && !shouldCommit()) return null;

  String baseName = title ?? 'FLOW_${DateTime.now().millisecondsSinceEpoch}';
  String recordName = baseName;
  final records = await TextManifest.loadRecords();
  int dedupIdx = 2;
  while (records.any((r) => r.name == recordName && r.folder == saveFolder) &&
      dedupIdx <= 10000) {
    recordName = '$baseName ($dedupIdx)';
    dedupIdx++;
  }
  if (dedupIdx > 10000) {
    recordName = '$baseName _${DateTime.now().millisecondsSinceEpoch}';
  }

  if (shouldCommit != null && !shouldCommit()) return null;

  final record = TextRecord(
    name: recordName,
    hash: hash,
    format: 'txt',
    createdAt: DateTime.now(),
    size: bytes.length,
    folder: saveFolder,
    textLength: text.length,
  );
  final filePath = await TextManifest.saveTextRecord(record, text);
  if (shouldCommit != null && !shouldCommit()) {
    await TextManifest.deleteRecord(record.id);
    return null;
  }
  return filePath;
}
