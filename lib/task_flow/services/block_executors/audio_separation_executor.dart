import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show compute, kIsWeb, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../utils/file_record.dart';
import '../../../services/directory_mode.dart';
import '../../../providers/background_task_provider.dart';
import '../../../providers/task_provider_shared.dart';
import '../../../utils/audio_separation.dart';
import '../../../utils/audio_separation_web_audio_stub.dart'
    if (dart.library.js_interop) '../../../utils/audio_separation_web_audio.dart'
    as webAudio;
import '../../../utils/audio_utils.dart';
import '../../../utils/file_manifest.dart';
import '../../../utils/web_file_store.dart';
import '../../models/block_type_definition.dart';
import '../../models/task_flow_execution.dart';
import '../../models/task_flow_definition.dart';
import '../../models/task_flow_exception.dart';
import '../../models/flow_payload.dart';
import '../../providers/task_flow_execution_provider.dart';
import '../flow_temporary_artifact_storage.dart';
import 'shared_helpers.dart';

/// Runs [work] while polling whether the flow execution is still active.
///
/// The underlying read or extraction cannot be aborted, but the flow's
/// global run lock must free promptly when the flow ends mid-operation —
/// otherwise a new flow cannot start for the whole duration of the work.
Future<T> _awaitWhileFlowActive<T>(
  Future<T> work,
  TaskFlowExecutionNotifier execNotifier,
  String execId,
  BlockTypeDefinition def,
) async {
  var completed = false;
  late T result;
  Object? error;
  unawaited(
    work.then(
      (r) {
        completed = true;
        result = r;
      },
      onError: (e) {
        completed = true;
        error = e;
      },
    ),
  );
  while (!completed) {
    await Future.delayed(const Duration(milliseconds: 500));
    if (!(isFlowExecutionActive(execNotifier, execId))) {
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
  }
  if (!(isFlowExecutionActive(execNotifier, execId))) {
    throw BlockExecutionException(
      '任务流已结束或删除',
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }
  if (error != null) throw error!;
  return result;
}

Future<T> _startWhileFlowActive<T>(
  Future<T> Function() startWork,
  TaskFlowExecutionNotifier execNotifier,
  String execId,
  BlockTypeDefinition def,
) async {
  if (!(isFlowExecutionActive(execNotifier, execId))) {
    throw BlockExecutionException(
      '任务流已结束或删除',
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }
  return _awaitWhileFlowActive(startWork(), execNotifier, execId, def);
}

/// Reads a video file and extracts its audio track — all in a background
/// isolate so the GUI stays responsive even for 100+ MB files.
Future<Uint8List> _readAndExtractInIsolate(
  String filePath,
  String videoFormat,
) {
  return Isolate.run(() {
    final bytes = File(filePath).readAsBytesSync();
    return extractAudioSync(videoBytes: bytes, videoFormat: videoFormat);
  });
}

Uint8List _extractVideoBytes((Uint8List, String) input) {
  return extractAudioSync(videoBytes: input.$1, videoFormat: input.$2);
}

/// Uses an isolate on native platforms and the current event loop on Web.
Future<Uint8List> _extractVideoBytesInBackground(
  Uint8List videoBytes,
  String videoFormat, {
  bool Function()? isCancelled,
}) {
  if (kIsWeb) {
    return webAudio.extractAudioFromWebBytes(
      videoBytes,
      videoFormat,
      isCancelled: isCancelled,
    );
  }
  return compute(_extractVideoBytes, (videoBytes, videoFormat));
}

/// Temporary artifacts belong to an execution, even for identical audio.
@visibleForTesting
Future<(String, String)> computeAudioMetaWithEventLoopYield(
  Uint8List audioBytes,
) async {
  await _yieldFrame();
  return (
    'audio-${const Uuid().v4()}',
    normalizeAudioFormat(detectAudioFormat(audioBytes))
  );
}

/// Yields to the event loop so the Flutter framework can render a frame
/// (process pending widget builds) before the next CPU-intensive operation.
Future<void> _yieldFrame() => Future.delayed(Duration.zero);

Future<String> executeAudioSeparationBlock({
  required BlockTypeDefinition def,
  required TaskFlowBlock block,
  required String input,
  Future<Uint8List> Function({int? maxBytes})? readSelected,
  String? unavailable,
  required String execId,
  required TaskFlowExecutionNotifier execNotifier,
  required FlowSubTask flowSubTask,
  required BackgroundTaskNotifier bgNotifier,
  bool temporaryOutput = false,
  void Function(String?)? onVersion,

  /// Allows the extraction wait to be controlled in cancellation tests.
  Future<Uint8List> Function(String, String)? extractAudio,

  /// Allows the WebFileStore read wait to be controlled in cancellation tests.
  Future<Uint8List?> Function(String)? readWebFileBytes,

  /// Allows cancellation tests to observe when audio metadata work starts.
  Future<(String, String)> Function(Uint8List)? computeAudioMeta,

  /// Test barrier between publication and the final task status update.
  Future<void> Function()? onAudioFileWritten,
}) async {
  final inputBasename = p.basename(input);
  final inputFormat = p.extension(input).replaceFirst('.', '').toLowerCase();
  final title = '音频分离_${p.basenameWithoutExtension(inputBasename)}';

  final taskId = const Uuid().v4();
  if (temporaryOutput) {
    if (!(await execNotifier.updateSubTaskIdPersisted(
      execId,
      flowSubTask.id,
      taskId,
    ))) {
      throw BlockExecutionException(
        '无法保存临时任务标识',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    if (!(execNotifier.startSubTaskIfActive(execId, flowSubTask.id, taskId))) {
      throw BlockExecutionException(
        '任务流已暂停或结束，未启动临时分离任务',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
  } else {
    execNotifier.updateSubTaskId(execId, flowSubTask.id, taskId);
    execNotifier.updateSubTaskStatus(
      execId,
      flowSubTask.id,
      TaskStatus.running,
    );
  }
  bgNotifier.addTask(
    type: BackgroundTaskType.audioSeparation,
    title: title,
    taskId: taskId,
  );
  await _yieldFrame();

  Uint8List audioBytes;
  try {
    final usesWebFileStore =
        kIsWeb || (WebFileStore.isTestMode && await WebFileStore.exists(input));
    Uint8List? webVideoBytes;
    final bool inputExists;
    if (readSelected != null) {
      inputExists = true;
    } else if (usesWebFileStore) {
      final readWebFile = readWebFileBytes ?? WebFileStore.read;
      webVideoBytes = await _startWhileFlowActive(
        () => readWebFile(input),
        execNotifier,
        execId,
        def,
      );
      inputExists = webVideoBytes != null;
    } else {
      inputExists = await File(input).exists();
    }
    if (!(inputExists)) {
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

    await _yieldFrame();
    if (!(isFlowExecutionActive(execNotifier, execId))) {
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    bgNotifier.updateStep(taskId, 0, running: true);

    // Extraction cannot be interrupted, so poll while it runs to release
    // the flow's run lock promptly if the execution ends.
    final Future<Uint8List> extraction;
    if (readSelected != null) {
      final selected = await _startWhileFlowActive(
        () => readSelected(),
        execNotifier,
        execId,
        def,
      );
      extraction = _extractVideoBytesInBackground(
        selected,
        inputFormat,
        isCancelled: () => !isFlowExecutionActive(execNotifier, execId),
      );
    } else if (extractAudio != null) {
      extraction = extractAudio(input, inputFormat);
    } else if (usesWebFileStore) {
      extraction = _extractVideoBytesInBackground(
        webVideoBytes!,
        inputFormat,
        isCancelled: () => !isFlowExecutionActive(execNotifier, execId),
      );
    } else {
      extraction = _readAndExtractInIsolate(input, inputFormat);
    }
    audioBytes = await _awaitWhileFlowActive(
      extraction,
      execNotifier,
      execId,
      def,
    );

    await _yieldFrame();
    bgNotifier.updateStep(taskId, 0, completed: true);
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
      '音频提取失败: $e',
    );
    throw BlockExecutionException(
      '音频提取失败',
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }

  try {
    if (audioBytes.isEmpty) {
      failSubTask(
        bgNotifier,
        taskId,
        execNotifier,
        execId,
        flowSubTask.id,
        '提取的音频数据为空',
      );
      throw BlockExecutionException(
        '提取的音频数据为空',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }

    await _yieldFrame();
    bgNotifier.updateStep(taskId, 1, running: true);

    await _yieldFrame();
    if (!(temporaryOutput)) {
      void checkActive() {
        if (!(isFlowExecutionActive(execNotifier, execId)))
          throw BlockExecutionException(
            '任务流已结束或删除',
            blockType: def.typeKey.name,
            blockTitle: def.label,
          );
      }

      return await DirectoryMode.publish(() async {
        checkActive();
        final output = await FileManifest.library.saveOutput(
          () => currentSaveFolder(
            execNotifier,
            execId,
            block.id,
            asStringParam(block.params, 'saveFolder', ''),
          ),
          title,
          normalizeAudioFormat(detectAudioFormat(audioBytes)),
          audioBytes,
          afterWrite: onAudioFileWritten,
        );
        try {
          checkActive();
          bgNotifier.updateStep(taskId, 1, completed: true);
          checkActive();
          bgNotifier.completeTask(
            taskId,
            outputVersion: output.record.fileVersion,
            downloadedFilePath: output.path,
          );
          execNotifier.updateSubTaskStatus(
            execId,
            flowSubTask.id,
            TaskStatus.completed,
          );
          onVersion?.call(output.record.fileVersion);
          return output.path;
        } catch (_) {
          await FileManifest.library.discard(output.record);
          rethrow;
        }
      });
    }
    final computeMeta = computeAudioMeta ?? computeAudioMetaWithEventLoopYield;
    final meta = await _startWhileFlowActive(
      () => computeMeta(audioBytes),
      execNotifier,
      execId,
      def,
    );
    final stem = meta.$1;
    final format = meta.$2;
    final storageName = AudioRecord.storageFileNameFor(
      hash: stem,
      format: format,
    );
    {
      if (!(isFlowExecutionActive(execNotifier, execId))) {
        throw BlockExecutionException(
          '任务流已结束或删除',
          blockType: def.typeKey.name,
          blockTitle: def.label,
        );
      }
      final filePath = await FlowTemporaryArtifactStorage.writeBytes(
        executionId: execId,
        blockId: block.id,
        fileName: storageName,
        bytes: audioBytes,
      );
      await onAudioFileWritten?.call();
      if (!(isFlowExecutionActive(execNotifier, execId))) {
        await FlowTemporaryArtifactStorage.deleteArtifact(
          FlowTemporaryArtifact(
            executionId: execId,
            blockId: block.id,
            reference: filePath,
          ),
        );
        throw BlockExecutionException(
          '任务流已结束或删除',
          blockType: def.typeKey.name,
          blockTitle: def.label,
        );
      }
      await _yieldFrame();
      bgNotifier.updateStep(taskId, 1, completed: true);
      await _yieldFrame();
      bgNotifier.completeTask(taskId, downloadedFilePath: filePath);
      execNotifier.updateSubTaskStatus(
        execId,
        flowSubTask.id,
        TaskStatus.completed,
      );
      return filePath;
    }
  } catch (e) {
    if (e is BlockExecutionException) rethrow;
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      '音频处理失败: $e',
    );
    throw BlockExecutionException(
      e.toString(),
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }
}
