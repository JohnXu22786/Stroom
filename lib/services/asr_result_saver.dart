import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import 'directory_mode.dart';
import '../providers/background_task_provider.dart';
import '../providers/task_provider.dart';
import '../utils/file_record.dart';
import '../utils/text_manifest.dart';

/// Publishes a verified transcript and its task reference together.
class AsrResultSaver {
  final String taskId;
  final BackgroundTaskNotifier notifier;
  final String title;
  final String folder;
  final CancelToken cancelToken;
  final void Function() onSaved;

  AsrResultSaver({
    required this.taskId,
    required this.notifier,
    required this.title,
    required this.folder,
    required this.cancelToken,
    required this.onSaved,
  });

  void _checkActive() {
    final task = notifier.taskById(taskId);
    if (task == null || task.status != TaskStatus.running) {
      if (!cancelToken.isCancelled) cancelToken.cancel('已取消');
    }
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
  }

  Future<String> saveResult(String text, {required String format}) async {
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
        title,
        format,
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
