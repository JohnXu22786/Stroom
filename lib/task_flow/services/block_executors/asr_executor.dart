import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/background_task_provider.dart';
import '../../../providers/provider_config.dart';
import '../../../providers/task_provider_shared.dart';
import '../../../services/asr_service.dart';
import '../../../utils/audio_utils.dart';
import '../../../utils/file_manifest.dart';
import '../../../utils/provider_models.dart';
import '../../../utils/web_file_store.dart';
import '../../models/block_type_definition.dart';
import '../../models/task_flow_execution.dart';
import '../../models/task_flow_definition.dart';
import '../../models/task_flow_exception.dart';
import '../../providers/task_flow_execution_provider.dart';
import 'shared_helpers.dart';

Future<List<AudioRecord>> _loadAudioRecords() async {
  try {
    return await FileManifest.loadRecords();
  } catch (_) {
    return const [];
  }
}

/// Builds the ASR block's output record title from the input audio path.
///
/// In-app audio (TTS synthesis / audio separation products) is stored
/// under a hash filename (`<hash>.<format>`), so the raw basename would
/// surface as a meaningless hex string. When the input hash matches one
/// distinct non-empty [AudioRecord] name, that human-readable name is used —
/// for TTS products that is the source text's first 20 chars, so a
/// chat → tts → asr flow names its result after the text it came from.
/// Matching records with different names cannot identify the source record,
/// so those inputs use a neutral localized title instead of exposing a hash.
@visibleForTesting
String asrOutputTitleFromRecords(
  String input,
  List<AudioRecord> records, {
  String? inputFileName,
  String fallbackName = '音频',
  String titlePrefix = '语音识别',
}) {
  final inputBasename = p.basename(input);
  final inputHash = p.basenameWithoutExtension(inputBasename);
  final explicitName = inputFileName;
  if (explicitName?.trim().isNotEmpty == true) {
    final name = fileNameStem(explicitName!);
    return '${titlePrefix}_${name.trim().isEmpty ? fallbackName : name}';
  }
  final matchingNames = records
      .where((record) => record.hash == inputHash)
      .map((record) => record.name)
      .where((name) => name.trim().isNotEmpty)
      .toSet();
  if (matchingNames.length == 1) {
    return '${titlePrefix}_${matchingNames.single}';
  }
  final name = readableFlowInputName(input, fallbackName: fallbackName);
  return '${titlePrefix}_${name.isEmpty ? '音频' : name}';
}

String? asrInputFileNameFromRecords(
  String input,
  List<AudioRecord> records, {
  String? inputFileName,
}) {
  if (inputFileName?.trim().isNotEmpty == true) return inputFileName!;
  final inputHash = p.basenameWithoutExtension(p.basename(input));
  final matchingNames = records
      .where((record) => record.hash == inputHash)
      .map((record) => record.name)
      .where((name) => name.trim().isNotEmpty)
      .toSet();
  if (matchingNames.length == 1) return matchingNames.single;
  return null;
}

Future<String> executeAsrBlock({
  required TaskFlowBlock block,
  required BlockTypeDefinition def,
  required String input,
  String? inputFileName,
  required String execId,
  required TaskFlowExecutionNotifier execNotifier,
  required FlowSubTask flowSubTask,
  required BackgroundTaskNotifier bgNotifier,
  required ProviderEntriesState providerEntries,
  List<AudioRecord>? audioRecords,
  CancelToken? cancelToken,
  AppLocalizations? localizations,

  /// Allows the response to be held and released in cancellation tests.
  Future<String> Function(Uint8List, String)? requestAsr,
  AsrService Function(AsrConfig config)? asrServiceFactory,
}) async {
  // Resolve a human-readable base for the output record name: in-app
  // audio is stored under a hash filename — map it back to the record's
  // name (TTS products carry the source text) so results don't surface
  // as hex garbage. Unreadable record list → plain basename.
  final records = audioRecords ?? await _loadAudioRecords();
  final title = asrOutputTitleFromRecords(
    input,
    records,
    inputFileName: inputFileName,
    fallbackName: localizations?.taskFlowIoTypeAudio ?? '音频',
    titlePrefix: localizations?.taskFlowBlockAsr ?? '语音识别',
  );

  final taskId = const Uuid().v4();
  execNotifier.updateSubTaskId(execId, flowSubTask.id, taskId);
  execNotifier.updateSubTaskStatus(execId, flowSubTask.id, TaskStatus.running);
  bgNotifier.addTask(
    type: BackgroundTaskType.asr,
    title: title,
    taskId: taskId,
    flowExecutionId: execId,
  );

  final selected = resolveProviderModel(
    providerEntries,
    'asr',
    block.params['modelRef'],
  );
  if (selected == null) {
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      '未配置ASR模型或模型引用已失效，请重新选择',
    );
    throw BlockExecutionException(
      '未配置ASR模型',
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }

  final config = createAsrConfigFromProviderModel(
    host: selected.config.host,
    apiKey: selected.config.key,
    model: selected.model,
    providerTypeConfig: selected.config.typeConfig,
    credentialRef: selected.config.credentialRef,
  );
  if (config.uploadMethod == AudioUploadMethod.url) {
    const message = '当前供应商使用 URL 上传方式，任务流本地音频文件不能使用该配置';
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      message,
    );
    throw BlockExecutionException(
      message,
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }

  Uint8List audioBytes;
  String audioFormat;
  try {
    final usesWebFileStore =
        kIsWeb || (WebFileStore.isTestMode && await WebFileStore.exists(input));
    Uint8List? storedBytes;
    if (usesWebFileStore) {
      storedBytes = await WebFileStore.read(input);
    } else {
      final file = File(input);
      if (await file.exists()) {
        storedBytes = await file.readAsBytes();
      }
    }
    if (storedBytes == null) {
      failSubTask(
        bgNotifier,
        taskId,
        execNotifier,
        execId,
        flowSubTask.id,
        '输入文件不存在: $input',
      );
      throw BlockExecutionException(
        '输入文件不存在',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    audioBytes = storedBytes;
    audioFormat = p.extension(input).replaceFirst('.', '').toLowerCase();
    // Prefer the content-based format over the file extension — a file
    // with an unknown extension (or a .mp3-suffixed file that is actually
    // WAV) would otherwise be mislabeled in the multipart MIME and get
    // rejected by strict endpoints. Falls back to the extension when the
    // content is not a known audio format (detectAudioFormat → 'pcm').
    final detected = normalizeAudioFormat(detectAudioFormat(audioBytes));
    if (detected != 'pcm') {
      audioFormat = detected;
    }
    audioFormat = normalizeAsrUploadFormat(audioFormat);
    if (audioBytes.isEmpty) {
      failSubTask(
        bgNotifier,
        taskId,
        execNotifier,
        execId,
        flowSubTask.id,
        '输入文件为空',
      );
      throw BlockExecutionException(
        '输入文件为空',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
  } catch (e) {
    if (e is BlockExecutionException) rethrow;
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      '读取文件失败: $e',
    );
    throw BlockExecutionException(
      '读取文件失败',
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }

  final saveFolder = asStringParam(block.params, 'saveFolder', '');

  try {
    bgNotifier.updateStep(taskId, 0, running: true);
    final String result;
    if (requestAsr != null) {
      result = await requestAsr(audioBytes, audioFormat);
    } else {
      final service =
          asrServiceFactory?.call(config) ?? AsrService(config: config);
      try {
        result = (await service.transcribe(
          audioBytes: audioBytes,
          audioFormat: audioFormat,
          cancelToken: cancelToken,
        ))
            .text;
      } finally {
        service.close();
      }
    }
    // The flow may have ended while the request was in flight — don't
    // save an orphaned text record.
    if (!isFlowExecutionActive(execNotifier, execId)) {
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    bgNotifier.updateStep(taskId, 0, completed: true);
    bgNotifier.setResult(taskId, result);

    final textPath = await saveTextForFlow(
      result,
      saveFolder: saveFolder,
      title: title,
      // Guard against a flow cancelled or deleted mid-save.
      shouldCommit: () => isFlowExecutionActive(execNotifier, execId),
    );
    if (!isFlowExecutionActive(execNotifier, execId)) {
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    bgNotifier.completeTask(taskId, downloadedFilePath: textPath);
    execNotifier.updateSubTaskStatus(
      execId,
      flowSubTask.id,
      TaskStatus.completed,
    );
    return result;
  } catch (e) {
    if (e is BlockExecutionException) rethrow;
    final failure = localizations == null
        ? e.toString()
        : formatAsrTaskFailure(e, localizations);
    if (e is AsrChunkedTranscriptionException && e.partialText.isNotEmpty) {
      bgNotifier.setResult(taskId, e.partialText, isComplete: false);
    }
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      localizations == null
          ? '识别失败: $failure'
          : localizations.asrRecognitionFailed(failure),
    );
    throw BlockExecutionException(
      failure,
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }
}
