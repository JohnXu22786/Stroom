import 'dart:convert';
import 'dart:typed_data';

import 'package:characters/characters.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

import '../../../l10n/app_localizations.dart';
import '../../../providers/background_task_provider.dart';
import '../../../providers/task_provider_shared.dart';
import '../../../utils/text_manifest.dart';
import '../../providers/task_flow_execution_provider.dart';

String fileNameStem(String value) {
  final separator = value.lastIndexOf(RegExp(r'[/\\]'));
  final dot = value.lastIndexOf('.');
  if (dot <= separator || (dot == separator + 1 && separator >= 0)) {
    return value;
  }
  if (dot == 0 && separator < 0) return value;
  const knownExtensions = {
    '3g2',
    '3gp',
    'aac',
    'aiff',
    'alac',
    'amr',
    'ape',
    'asf',
    'avi',
    'bmp',
    'caf',
    'csv',
    'doc',
    'docx',
    'ev1',
    'f4v',
    'flac',
    'flv',
    'gif',
    'hlv',
    'jpeg',
    'jpg',
    'm2ts',
    'm3u',
    'm3u8',
    'm4a',
    'm4s',
    'm4v',
    'md',
    'midi',
    'mid',
    'mka',
    'mkv',
    'mov',
    'mp3',
    'mp4',
    'mpeg',
    'mpg',
    'mpd',
    'mts',
    'mxf',
    'ogg',
    'ogv',
    'opus',
    'pdf',
    'pcm',
    'png',
    'ppt',
    'pptx',
    'rm',
    'rst',
    'rtf',
    'svg',
    'ts',
    'txt',
    'vob',
    'wav',
    'weba',
    'webm',
    'webp',
    'wmv',
    'xls',
    'xlsx',
    'yaml',
    'yml',
  };
  final extension = value.substring(dot + 1).toLowerCase();
  if (!knownExtensions.contains(extension) && lookupMimeType(value) == null) {
    return value;
  }
  return value.substring(0, dot);
}

String truncateFlowName(String value, int maxCharacters) =>
    value.characters.take(maxCharacters).join();

String readableFlowInputName(
  String inputPath, {
  String? fileName,
  required String fallbackName,
}) {
  final hasExplicitName = fileName?.trim().isNotEmpty == true;
  final sourceName = hasExplicitName ? fileName! : p.basename(inputPath);
  var name = fileNameStem(sourceName);
  if (!hasExplicitName) {
    name = name.replaceFirst(
        RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}_'),
        '');
  }
  if (name.isEmpty ||
      (!hasExplicitName && RegExp(r'^[a-fA-F0-9]{32,64}$').hasMatch(name))) {
    return fallbackName;
  }
  return name;
}

String readableFlowInputFileName(
  String inputPath, {
  String? fileName,
  required String fallbackName,
}) {
  if (fileName?.trim().isNotEmpty == true) return fileName!;
  var name = p.basename(inputPath);
  name = name.replaceFirst(
      RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}_'),
      '');
  final stem = fileNameStem(name);
  if (name.trim().isEmpty ||
      stem.isEmpty ||
      RegExp(r'^[a-fA-F0-9]{32,64}$').hasMatch(stem)) {
    return fallbackName;
  }
  return name;
}

String flowOutputFileName(
  String? inputFileName,
  String inputPath,
  String outputPath, {
  required String fallbackName,
}) {
  final inputName = inputFileName?.trim();
  final sourceName = inputName == null || inputName.isEmpty
      ? readableFlowInputName(inputPath, fallbackName: fallbackName)
      : inputFileName!;
  final candidateStem = fileNameStem(sourceName);
  final stem = candidateStem.trim().isEmpty ? fallbackName : candidateStem;
  final extension = p.extension(outputPath);
  return extension.isEmpty ? stem : '$stem$extension';
}

String flowOutputFileNameFromStem(
  String stem,
  String outputPath, {
  required String fallbackName,
}) {
  final sourceName = stem.trim().isEmpty ? fallbackName : stem;
  final extension = p.extension(outputPath);
  return extension.isEmpty ? sourceName : '$sourceName$extension';
}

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

Future<String?> saveTextForFlow(
  String text, {
  String saveFolder = '',
  String? title,

  /// Optional guard checked right before the gallery record is committed.
  /// Flow executors pass a check that the execution is still active, so a
  /// flow cancelled or deleted mid-save does not leave a gallery record.
  bool Function()? shouldCommit,
}) async {
  if (text.isEmpty) return null;
  final bytes = Uint8List.fromList(utf8.encode(text));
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
