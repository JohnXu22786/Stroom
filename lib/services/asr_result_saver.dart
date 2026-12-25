import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import 'directory_mode.dart';
import '../providers/background_task_provider.dart';
import '../providers/task_provider.dart';
import '../utils/file_record.dart';
import '../utils/text_manifest.dart';

typedef AsrTextWriter = Future<String> Function(
  String fileName,
  String text, {
  void Function()? beforeCommit,
});

typedef AsrTextRecordWriter = Future<void> Function(TextRecord record,
    {void Function()? beforeCommit});

typedef AsrTextRecordsLoader = Future<List<TextRecord>> Function();

/// Saves an ASR transcript as one cancellable file-and-manifest operation.
class AsrResultSaver {
  final String taskId;
  final BackgroundTaskNotifier notifier;
  final String title;
  final String folder;
  final CancelToken cancelToken;
  final void Function() onSaved;
  final AsrTextWriter _writeText;
  final AsrTextRecordWriter _addRecord;
  final AsrTextRecordsLoader _loadRecordsUncached;

  AsrResultSaver({
    required this.taskId,
    required this.notifier,
    required this.title,
    required this.folder,
    required this.cancelToken,
    required this.onSaved,
    AsrTextWriter? writeText,
    AsrTextRecordWriter? addRecord,
    AsrTextRecordsLoader? loadRecordsUncached,
  })  : _writeText = writeText ?? TextManifest.writeText,
        _addRecord = addRecord ?? TextManifest.addRecord,
        _loadRecordsUncached =
            loadRecordsUncached ?? TextManifest.loadRecordsUncached;

  void _checkActive() {
    final task = notifier.taskById(taskId);
    if (task == null || task.status != TaskStatus.running) {
      if (!cancelToken.isCancelled) cancelToken.cancel('已取消');
    }
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
  }

  Future<String> saveResult(String text, {required String format}) async {
    final bytes = Uint8List.fromList(utf8.encode(text));
    if (DirectoryMode.enabled) {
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

        final output = await TextManifest.library
            .saveOutput(destination, title, format, bytes);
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
    final hash = computeTextHash(bytes);
    return TextManifest.withSaveLock(hash, () async {
      _checkActive();
      final existing = (await _loadRecordsUncached()).where(
        (record) =>
            record.hash == hash &&
            record.format == format &&
            record.folder == folder &&
            record.name == title,
      );
      if (existing.isNotEmpty) {
        final fileName = existing.first.storageFileName;
        var publishedPath = await TextManifest.readFilePath(fileName);
        String? publishedText;
        try {
          publishedText = await TextManifest.readText(fileName);
        } on FormatException {
          // A corrupt existing file can be repaired from this task's verified
          // transcript just like a missing or mismatched file.
        }
        if (publishedPath == null || publishedText != text) {
          await _writeText(fileName, text, beforeCommit: _checkActive);
          publishedPath = await TextManifest.readFilePath(fileName);
        }
        publishedText = await TextManifest.readText(fileName);
        if (publishedPath == null || publishedText != text) {
          throw StateError('ASR文本文件写入未确认');
        }
        _checkActive();
        notifier.updateStep(taskId, 4, completed: true);
        notifier.completeTask(taskId, downloadedFilePath: publishedPath);
        try {
          onSaved();
        } catch (error) {
          debugPrint('[AsrResultSaver] Saved result refresh failed: $error');
        }
        return publishedPath;
      }

      final now = DateTime.now();
      final record = TextRecord(
        name: title,
        hash: hash,
        format: format,
        createdAt: now,
        size: bytes.length,
        folder: folder,
        textLength: text.length,
      );
      final fileName = record.storageFileName;
      var existed = true;
      try {
        existed = await TextManifest.readFilePath(fileName) != null;
        _checkActive();
        await _writeText(fileName, text, beforeCommit: _checkActive);
        _checkActive();

        final publishedPath = await TextManifest.readFilePath(fileName);
        final publishedText = await TextManifest.readText(fileName);
        if (publishedPath == null || publishedText != text) {
          throw StateError('ASR文本文件写入未确认');
        }
        _checkActive();

        await _addRecord(record, beforeCommit: _checkActive);
        _checkActive();
        final records = await _loadRecordsUncached();
        if (!records.any((item) => item.id == record.id && item.hash == hash)) {
          throw StateError('ASR文本清单记录写入未确认');
        }
        _checkActive();

        notifier.updateStep(taskId, 4, completed: true);
        notifier.completeTask(taskId, downloadedFilePath: publishedPath);
        try {
          onSaved();
        } catch (error) {
          debugPrint('[AsrResultSaver] Saved result refresh failed: $error');
        }
        return publishedPath;
      } catch (error, stackTrace) {
        await _rollback(record, fileName, hash, existed: existed);
        Error.throwWithStackTrace(error, stackTrace);
      }
    });
  }

  Future<void> _rollback(
    TextRecord record,
    String fileName,
    String hash, {
    required bool existed,
  }) async {
    try {
      var records = await _loadRecordsUncached();
      if (records.any((item) => item.id == record.id)) {
        await TextManifest.deleteRecordWithKnownHash(
          record.id,
          hash,
          preserveFiles: true,
        );
        records = await _loadRecordsUncached();
      }
      if (!existed &&
          !records.any((item) => item.storageFileName == fileName)) {
        await TextManifest.deleteFile(fileName);
      }
    } catch (error) {
      debugPrint('[AsrResultSaver] Rollback failed: $error');
    }
  }
}
