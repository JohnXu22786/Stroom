import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;
import 'package:dio/dio.dart';

import '../config/default_rules.dart';
import '../../services/storage_service.dart';
import 'task_progress_path.dart';

final Map<String, Completer<void>> pauseTokens = {};

Future<String> progressPath(String taskId) async {
  final dirPath = await AppStorage.directory;
  final progDir = Directory(p.join(dirPath, 'catcatch', '.progress'));
  if (!await progDir.exists()) {
    await progDir.create(recursive: true);
  }
  return p.join(progDir.path, taskProgressFileName(taskId));
}

Future<void> saveSegmentProgress(
  String taskId,
  Map<String, dynamic> data,
) async {
  try {
    final path = await progressPath(taskId);
    final file = File(path);
    await file.writeAsString(jsonEncode(data));
  } catch (e) {
    debugPrint('[DownloadManager] Failed to save progress: $e');
  }
}

Future<Map<String, dynamic>?> loadSegmentProgress(String taskId) async {
  try {
    final path = await progressPath(taskId);
    final file = File(path);
    if (!await file.exists()) return null;
    final content = await file.readAsString();
    return jsonDecode(content) as Map<String, dynamic>;
  } catch (e) {
    debugPrint('[DownloadManager] Failed to load progress: $e');
    return null;
  }
}

Future<void> deleteSegmentProgress(String taskId) async {
  try {
    final path = await progressPath(taskId);
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (e) {
    debugPrint('[DownloadManager] Failed to delete progress: $e');
  }
}

Future<void> downloadSingleSegment({
  required int index,
  required String url,
  int? rangeStart,
  int? rangeLength,
  required String tempDir,
  required List<String?> partFiles,
  Map<String, String>? headers,
  required Semaphore semaphore,
  CancelToken? cancelToken,
  required Map<int, String> errors,
  required Future<void> Function(int index) onSegmentComplete,

  /// Byte-granularity progress: called with each chunk size after it is
  /// written. A negative correction removes bytes from a rejected ranged
  /// response after its streamed byte count is found to be invalid.
  void Function(int delta)? onBytesDelta,
  void Function(Object error)? onRetry,
  String taskId = '',
}) async {
  if ((rangeStart == null) != (rangeLength == null) ||
      (rangeStart != null && rangeStart < 0) ||
      (rangeLength != null && rangeLength <= 0)) {
    throw ArgumentError('Invalid segment byte range');
  }
  if (cancelToken?.isCancelled ?? false) return;

  await semaphore.acquire();
  try {
    if (cancelToken?.isCancelled ?? false) return;

    final partPath = p.join(tempDir, 'part_$index');
    partFiles[index] = partPath;

    int retries = 0;
    while (retries <= DefaultRules.maxRetriesPerSegment) {
      if (cancelToken?.isCancelled ?? false) return;

      try {
        final dio = Dio();
        cancelToken?.whenCancel.then((_) => dio.close());
        try {
          final mergedHeaders = Map<String, String>.from(
            DefaultRules.defaultHeaders,
          );
          if (headers != null) mergedHeaders.addAll(headers);
          if (rangeStart != null && rangeLength != null) {
            mergedHeaders[HttpHeaders.rangeHeader] =
                'bytes=$rangeStart-${rangeStart + rangeLength - 1}';
          }

          final response = await dio.get(
            url,
            options: Options(
              headers: mergedHeaders,
              responseType: ResponseType.stream,
              receiveTimeout: const Duration(seconds: 30),
            ),
            cancelToken: cancelToken,
          );

          final isRangeRequest = rangeStart != null;
          if ((isRangeRequest && response.statusCode != 206) ||
              (!isRangeRequest && response.statusCode != 200)) {
            throw DioException(
              requestOptions: response.requestOptions,
              response: response,
              message: 'HTTP ${response.statusCode}',
            );
          }
          if (isRangeRequest) {
            _validateRangeResponse(response, rangeStart, rangeLength);
          }

          var receivedBytes = 0;
          try {
            final file = File(partPath);
            final raf = await file.open(mode: FileMode.write);
            try {
              final stream = response.data.stream as Stream<List<int>>;
              await for (final chunk in stream) {
                if (taskId.isNotEmpty) {
                  final pauseCompleter = pauseTokens[taskId];
                  if (pauseCompleter != null) {
                    await Future.any<void>([
                      pauseCompleter.future,
                      if (cancelToken != null)
                        cancelToken.whenCancel.then((_) {}),
                    ]);
                    if (cancelToken?.isCancelled ?? false) return;
                  }
                }
                await raf.writeFrom(chunk);
                receivedBytes += chunk.length;
                onBytesDelta?.call(chunk.length);
              }
              if (isRangeRequest && receivedBytes != rangeLength) {
                throw StateError(
                  'Expected $rangeLength bytes for range starting at '
                  '$rangeStart, received $receivedBytes',
                );
              }
            } finally {
              await raf.close();
            }
          } catch (e) {
            if (isRangeRequest && receivedBytes > 0) {
              onBytesDelta?.call(-receivedBytes);
            }
            if (cancelToken?.isCancelled ?? false) return;
            if (retries < DefaultRules.maxRetriesPerSegment) {
              retries++;
              onRetry?.call(e);
              continue;
            }
            errors[index] = e.toString();
            return;
          }

          await onSegmentComplete(index);
          return;
        } finally {
          dio.close();
        }
      } catch (e) {
        if (cancelToken?.isCancelled ?? false) return;
        retries++;
        if (retries > DefaultRules.maxRetriesPerSegment) {
          errors[index] = e.toString();
          return;
        }
        onRetry?.call(e);
        debugPrint('[DownloadManager] Retry $retries for segment $index: $e');
        await Future.delayed(Duration(seconds: retries));
      }
    }
  } finally {
    semaphore.release();
  }
}

void _validateRangeResponse(
  Response<dynamic> response,
  int? rangeStart,
  int? rangeLength,
) {
  final start = rangeStart!;
  final length = rangeLength!;
  final end = start + length - 1;
  final contentRange = response.headers.value(HttpHeaders.contentRangeHeader);
  final match = RegExp(
    r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$',
    caseSensitive: false,
  ).firstMatch(contentRange?.trim() ?? '');
  final responseStart = int.tryParse(match?.group(1) ?? '');
  final responseEnd = int.tryParse(match?.group(2) ?? '');
  final total = int.tryParse(match?.group(3) ?? '');

  if (responseStart != start ||
      responseEnd != end ||
      (match?.group(3) != '*' && (total == null || total <= end))) {
    throw DioException(
      requestOptions: response.requestOptions,
      response: response,
      message: 'Invalid Content-Range for requested bytes $start-$end: '
          '${contentRange ?? '<missing>'}',
    );
  }
}

class Semaphore {
  final int _max;
  int _current = 0;
  final _queue = <Completer<void>>[];

  Semaphore(this._max);

  Future<void> acquire() async {
    while (_current >= _max) {
      final completer = Completer<void>();
      _queue.add(completer);
      await completer.future;
    }
    _current++;
  }

  void release() {
    _current--;
    if (_queue.isNotEmpty) {
      _queue.removeAt(0).complete();
    }
  }
}
