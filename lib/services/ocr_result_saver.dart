import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import 'directory_mode.dart';
import '../providers/background_task_provider.dart';
import '../providers/task_provider.dart';
import '../utils/file_record.dart';
import '../utils/text_manifest.dart';

/// Publishes and verifies one cancellable text output.
/// The OCR runner and the task-list save-only retry share this implementation.
class OcrResultSaver {
  final String taskId;
  final BackgroundTaskNotifier notifier;
  final String title;
  final String folder;
  final void Function() onSaved;
  final CancelToken _cancelToken;
  final BackgroundTask? _taskGeneration;

  OcrResultSaver({
    required this.taskId,
    required this.notifier,
    required this.title,
    required this.folder,
    required this.onSaved,
    CancelToken? cancelToken,
  })  : _taskGeneration = notifier.taskById(taskId),
        _cancelToken = cancelToken ?? CancelToken();

  void cancel() => _cancelToken.cancel('已取消');

  bool get _ownsTaskGeneration {
    final taskGeneration = _taskGeneration;
    return taskGeneration != null &&
        notifier.taskById(taskId)?.hasSameGenerationAs(taskGeneration) == true;
  }

  void _checkActive() {
    if (!notifier.mounted || !_ownsTaskGeneration) {
      cancel();
    }
    if (_cancelToken.isCancelled) throw _cancelToken.cancelError!;
  }

  /// Save an OCR result without issuing an OCR request.
  /// Incomplete results require [allowPartial], which is set only by the
  /// explicit partial-save action and persisted before writing.
  Future<String> retryTaskResult({bool allowPartial = false}) async {
    final task = notifier.state.where((task) => task.id == taskId).firstOrNull;
    if (task == null ||
        task.type != BackgroundTaskType.ocr ||
        task.status != TaskStatus.failed ||
        task.result == null) {
      throw StateError('没有可重试保存的 OCR 结果');
    }
    if (!task.resultIsComplete && !allowPartial && !task.partialSaveRequested) {
      throw StateError('不完整的 OCR 结果需要明确选择保存为部分结果');
    }

    _checkActive();
    final taskGeneration = _taskGeneration!;
    if (!task.resultIsComplete && allowPartial) {
      if (!await notifier.markPartialResultSaveRequested(taskId)) {
        throw StateError('不完整的 OCR 结果保存选择未能持久化');
      }
      _checkActive();
    }
    _checkActive();
    if (!notifier.startSaveRetry(taskId)) {
      throw StateError('OCR结果保存重试已开始');
    }
    final cancellationOwner = notifier.registerCancellationForGeneration(
      taskId,
      taskGeneration,
      cancel,
    );
    try {
      _checkActive();
      return await saveResult(
        task.result!,
        isComplete: task.resultIsComplete,
        allowPartial: allowPartial || task.partialSaveRequested,
      );
    } catch (error) {
      if (!_cancelToken.isCancelled &&
          notifier.mounted &&
          _ownsTaskGeneration) {
        final current = notifier.taskById(taskId);
        if (current != null && current.hasSameGenerationAs(taskGeneration)) {
          for (var i = 0; i < current.steps.length; i++) {
            if (_cancelToken.isCancelled || !_ownsTaskGeneration) break;
            if (current.steps[i].running) {
              notifier.updateStep(taskId, i, failed: true, error: '$error');
            } else if (current.steps[i].status == BgStepStatus.pending) {
              notifier.updateStep(taskId, i, skipped: true);
            }
          }
          if (!_cancelToken.isCancelled && _ownsTaskGeneration) {
            notifier.failTask(taskId, error: 'OCR结果保存失败: $error');
          }
        }
      }
      rethrow;
    } finally {
      if (cancellationOwner != null) {
        notifier.unregisterCancellationForGeneration(taskId, cancellationOwner);
      }
    }
  }

  /// Verify current bytes before publishing the path to the task.
  Future<String> saveResult(
    String text, {
    required bool isComplete,
    bool allowPartial = false,
  }) async {
    if (!isComplete && text.isEmpty) {
      throw StateError('空的 OCR 部分结果不能保存');
    }
    if (!isComplete && !allowPartial) {
      throw StateError('不完整的 OCR 结果不能自动保存');
    }
    final bytes = Uint8List.fromList(utf8.encode(text));

    return await DirectoryMode.publish(() async {
      _checkActive();
      String destination() {
        _checkActive();
        final current = notifier.taskById(taskId)!;
        final path = current.retryData?['saveFolder'];
        return path is String
            ? path
            : current.resultFolder.isNotEmpty
                ? current.resultFolder
                : folder;
      }

      final output = await TextManifest.library.saveOutput(
        destination,
        isComplete
            ? title
            : '$title${notifier.localizations.ocrPartialResultSuffix}',
        'txt',
        bytes,
      );
      try {
        _checkActive();
        if (await TextManifest.readText(output.record.id) != text)
          throw StateError('Text output verification failed');
        _checkActive();
        notifier.updateStep(taskId, 4, completed: true);
        _checkActive();
        notifier.completeTask(
          taskId,
          outputVersion: output.record.fileVersion,
          downloadedFilePath: output.path,
          resultSavedAsPartial: !isComplete,
        );
      } catch (_) {
        await TextManifest.library.discard(output.record);
        rethrow;
      }
      try {
        onSaved();
      } catch (error) {
        debugPrint('Saved result refresh failed: $error');
      }
      return output.path;
    });
  }
}
