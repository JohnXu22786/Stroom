import '../../models/flow_payload.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../services/directory_mode.dart';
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

@visibleForTesting
String asrOutputTitleFromRecords(String input, List<AudioRecord> records) {
  final basename = p.basenameWithoutExtension(input);
  final matchingNames = records
      .where((record) =>
          record.hash == basename ||
          p.basenameWithoutExtension(record.id) == basename)
      .map((record) => record.name.trim())
      .where((name) => name.isNotEmpty)
      .toSet();
  final title = matchingNames.length == 1 ? matchingNames.single : basename;
  return '语音识别_$title';
}

@visibleForTesting
Future<String> asrOutputTitle(
  String input, {
  Future<List<AudioRecord>> Function()? loadRecords,
}) async {
  try {
    return asrOutputTitleFromRecords(
      input,
      await (loadRecords ?? FileManifest.loadRecords)(),
    );
  } catch (_) {
    return asrOutputTitleFromRecords(input, const []);
  }
}

Future<String> executeAsrBlock({
  required TaskFlowBlock block,
  required BlockTypeDefinition def,
  required String input,
  Future<Uint8List> Function({int? maxBytes})? readSelected,
  String? unavailable,
  required String execId,
  required TaskFlowExecutionNotifier execNotifier,
  required FlowSubTask flowSubTask,
  required BackgroundTaskNotifier bgNotifier,
  required ProviderEntriesState providerEntries,
  CancelToken? cancelToken,
  AppLocalizations? localizations,

  /// Allows the response to be held and released in cancellation tests.
  Future<String> Function(Uint8List, String)? requestAsr,
  AsrService Function(AsrConfig config)? asrServiceFactory,
  Future<List<AudioRecord>> Function()? loadAudioRecordsForTitle,
}) async {
  final title = await asrOutputTitle(
    input,
    loadRecords: loadAudioRecordsForTitle,
  );
  if (!isFlowExecutionActive(execNotifier, execId)) {
    throw BlockExecutionException(
      '任务流已结束或删除',
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }
  final taskId = const Uuid().v4();
  execNotifier.updateSubTaskId(execId, flowSubTask.id, taskId);
  execNotifier.updateSubTaskStatus(execId, flowSubTask.id, TaskStatus.running);
  bgNotifier.addTask(
    type: BackgroundTaskType.asr,
    title: title,
    taskId: taskId,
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
    if (readSelected != null) {
      storedBytes = await readSelected();
    } else if (usesWebFileStore) {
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
  } on FlowFileChanged {
    if (unavailable != null)
      failSubTask(
        bgNotifier,
        taskId,
        execNotifier,
        execId,
        flowSubTask.id,
        unavailable,
      );
    rethrow;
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

    await DirectoryMode.publish(() async {
      String? outputVersion;
      final textPath = await saveTextForFlow(
        result,
        saveFolder: saveFolder,
        onVersion: (value) => outputVersion = value,
        currentFolder: () =>
            currentSaveFolder(execNotifier, execId, block.id, saveFolder),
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
      bgNotifier.completeTask(
        taskId,
        downloadedFilePath: textPath,
        outputVersion: outputVersion,
      );
    });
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
