import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart'
    show kIsWeb, visibleForTesting;
import 'package:path/path.dart' as p;

import '../../utils/file_record.dart';
import '../../services/directory_mode.dart';
import '../../services/storage_service.dart';
import '../../utils/video_manifest.dart';
import '../../utils/file_manifest.dart';
import '../models/catcatch_task.dart';
import '../models/media_kind.dart';
import '../models/media_resource.dart';
import '../../task_flow/services/flow_temporary_artifact_storage.dart';
import 'ev1_decoder.dart';
import 'executor_utils.dart';

Future<String> executeSave({
  required CatCatchTask task,
  required List<StepStatus> steps,
  required String? sourcePath,
  CatCatchTask? Function()? currentTask,
  void Function(String?)? onVersion,
  required void Function(CatCatchTask) onUpdate,
  CancelToken? cancelToken,
  @visibleForTesting Future<void> Function()? afterRecordAdded,
}) async {
  if (sourcePath == null) throw Exception('源文件路径为空，无法保存');
  bool cancelled() => cancelToken?.isCancelled ?? false;
  File? completedFile;
  CompletedMediaRegistration? registration;
  try {
    _throwIfCancelled(cancelled);
    // EV1 may be XOR-obfuscated FLV, including when a server labels it .flv.
    // Its bytes need decoding before a media player can open them.
    final signature = await File(sourcePath).openRead(0, 3).toList();
    if (signature.isNotEmpty &&
        Ev1Decoder.isEv1(Uint8List.fromList(signature.first))) {
      throw StateError('EV1 原始文件无法直接播放，请选择转换为 MP4 后再保存');
    }
    _throwIfCancelled(cancelled);
    final verified = kIsWeb
        ? null
        : await catCatchVerifiedMediaFromPath(sourcePath);
    if (!kIsWeb && verified == null) {
      throw const FormatException('无法验证下载文件的音视频类型，请检查媒体文件');
    }
    _throwIfCancelled(cancelled);

    void finishStep() {
      _throwIfCancelled(cancelled);
      markExecutorStep(steps, 7, done: true);
      onUpdate(
        task.copyWith(steps: steps, progress: calcExecutorProgress(steps)),
      );
    }

    final temporaryExecutionId = task.metadata[flowTemporaryExecutionIdKey];
    final temporaryBlockId = task.metadata[flowTemporaryBlockIdKey];
    if (temporaryExecutionId != null && temporaryBlockId != null) {
      final temporaryPath = await FlowTemporaryArtifactStorage.copyNativeFile(
        sourcePath: sourcePath,
        executionId: temporaryExecutionId,
        blockId: temporaryBlockId,
        fileNamePrefix: '${task.id}_',
        cancelled: cancelled,
        afterPublish: () async => finishStep(),
      );
      return temporaryPath;
    }

    final appDirPath = await AppStorage.directory;
    _throwIfCancelled(cancelled);
    final saveDir = Directory(p.join(appDirPath, 'catcatch', 'completed'));
    await saveDir.create(recursive: true);
    _throwIfCancelled(cancelled);
    final fileName = _completedFileName(sourcePath, verified);
    _throwIfCancelled(cancelled);
    completedFile = await _reserveCompletedFile(saveDir.path, fileName);
    _throwIfCancelled(cancelled);
    await File(sourcePath)
        .openRead()
        .takeWhile((_) => !cancelled())
        .pipe(completedFile.openWrite());
    _throwIfCancelled(cancelled);
    if (!kIsWeb &&
        await catCatchVerifiedMediaFromPath(completedFile.path) != verified) {
      throw const FormatException('无法验证下载文件的音视频类型，请检查媒体文件');
    }
    _throwIfCancelled(cancelled);

    if (kIsWeb) {
      finishStep();
    } else {
      registration = await registerCompletedMedia(
        completedFile.path,
        task,
        currentTask: currentTask,
        cancelled: cancelled,
        afterRecordAdded: afterRecordAdded,
        onRegistered: finishStep,
      );
    }
    _throwIfCancelled(cancelled);
    if (registration != null) {
      final path = await registration.path();
      if (path == null) throw StateError('Published download is unavailable');
      onVersion?.call(registration.version);
      await completedFile.delete();
      _throwIfCancelled(cancelled);
      return path;
    }
    return completedFile.path;
  } catch (_) {
    try {
      await registration?.rollback();
    } finally {
      if (completedFile != null && await completedFile.exists()) {
        await completedFile.delete();
      }
    }
    rethrow;
  }
}

/// Match a verified shared-container file to a suffix its gallery can open.
/// The source bytes are checked before reserving the final path so retries
/// cannot collide with another task's completed copy.
String _completedFileName(String sourcePath, CatCatchVerifiedMedia? verified) {
  var fileName = p.basename(sourcePath);
  if (verified != null) {
    // Keep the equally valid MPG alias for a verified MPEG container.
    final extension =
        p.extension(fileName).toLowerCase() == '.mpg' &&
            verified.extension == '.mpeg'
        ? '.mpg'
        : verified.extension;
    if (p.extension(fileName).toLowerCase() != extension) {
      fileName = '${p.basenameWithoutExtension(fileName)}$extension';
    }
  }
  return fileName;
}

/// Create the completed-path entry exclusively so a concurrent save can never
/// overwrite it or make cancellation delete a different task's copy.
Future<File> _reserveCompletedFile(String directory, String sourcePath) async {
  final basename = p.basenameWithoutExtension(sourcePath);
  final extension = p.extension(sourcePath);
  for (var index = 1; ; index++) {
    final name = index == 1
        ? '$basename$extension'
        : '$basename ($index)$extension';
    final file = File(p.join(directory, name));
    try {
      return await file.create(exclusive: true);
    } on FileSystemException {
      if (!(await file.exists())) rethrow;
    }
  }
}

class _SaveCancelled implements Exception {
  const _SaveCancelled();
}

void _throwIfCancelled(bool Function() cancelled) {
  if (cancelled()) throw const _SaveCancelled();
}

class _RegisteredVideo {
  _RegisteredVideo(this.record);
  final VideoRecord record;

  Future<void> rollback() => VideoManifest.library.discard(record);
}

class _RegisteredAudio {
  _RegisteredAudio(this.record);
  final AudioRecord record;

  Future<void> rollback() => FileManifest.library.discard(record);
}

class CompletedMediaRegistration {
  CompletedMediaRegistration._(this._video, this._audio);
  final _RegisteredVideo? _video;
  final _RegisteredAudio? _audio;

  String? get version =>
      _video?.record.fileVersion ?? _audio?.record.fileVersion;
  Future<String?> path() async {
    if (_video != null) return VideoManifest.readFilePath(_video.record.id);
    if (_audio != null) return FileManifest.readFilePath(_audio.record.id);
    return null;
  }

  Future<void> rollback() async {
    Object? firstError;
    StackTrace? firstStack;
    try {
      await _audio?.rollback();
    } catch (error, stack) {
      firstError = error;
      firstStack = stack;
    }
    try {
      await _video?.rollback();
    } catch (error, stack) {
      firstError ??= error;
      firstStack ??= stack;
    }
    if (firstError != null) Error.throwWithStackTrace(firstError, firstStack!);
  }
}

/// Registers native CatCatch output. A flow can request only-if-absent
/// registration as a fallback if the native save did not publish a record.
/// Cancellation rolls back only the records created by this call. A hash blob
/// can be shared with an unrelated writer, so rollback leaves its bytes.
Future<CompletedMediaRegistration> registerCompletedMedia(
  String filePath,
  CatCatchTask task, {
  bool Function()? cancelled,
  bool skipIfRegistered = false,
  CatCatchTask? Function()? currentTask,
  @visibleForTesting Future<void> Function()? beforeRecordAdded,
  Future<void> Function()? afterRecordAdded,
  void Function()? onRegistered,
}) async {
  final isCancelled = cancelled ?? () => false;
  _RegisteredVideo? video;
  _RegisteredAudio? audio;
  try {
    _throwIfCancelled(isCancelled);
    final kind = await catCatchMediaKindFromFile(task, filePath);
    _throwIfCancelled(isCancelled);
    if (kind == CatCatchMediaKind.video) {
      video = await _registerCompletedVideo(
        filePath,
        task,
        cancelled: isCancelled,
        currentTask: currentTask,
        skipIfRegistered: skipIfRegistered,
        beforeRecordAdded: beforeRecordAdded,
        afterRecordAdded: afterRecordAdded,
      );
    } else if (kind == CatCatchMediaKind.audio) {
      audio = await _registerCompletedAudio(
        filePath,
        task,
        cancelled: isCancelled,
        currentTask: currentTask,
        skipIfRegistered: skipIfRegistered,
        beforeRecordAdded: beforeRecordAdded,
        afterRecordAdded: afterRecordAdded,
      );
    } else {
      throw const FormatException('无法验证下载文件的音视频类型，请检查媒体文件');
    }
    _throwIfCancelled(isCancelled);
    onRegistered?.call();
    _throwIfCancelled(isCancelled);
    return CompletedMediaRegistration._(video, audio);
  } catch (_) {
    // A cancellation after the gallery commit must undo that registration.
    await CompletedMediaRegistration._(video, audio).rollback();
    rethrow;
  }
}

Future<_RegisteredVideo?> _registerCompletedVideo(
  String filePath,
  CatCatchTask task, {
  required bool Function() cancelled,
  required bool skipIfRegistered,
  CatCatchTask? Function()? currentTask,
  Future<void> Function()? beforeRecordAdded,
  Future<void> Function()? afterRecordAdded,
}) async {
  final ext = p.extension(filePath).toLowerCase().replaceAll('.', '');
  const videoExts = {
    'mp4',
    'webm',
    'ogg',
    'mov',
    'mkv',
    'ogv',
    'avi',
    'flv',
    'wmv',
    'mpeg',
    'mpg',
  };
  if (!(videoExts.contains(ext))) {
    throw FormatException('不支持的视频文件格式: .$ext');
  }

  final file = File(filePath);
  if (!(await file.exists())) {
    throw FileSystemException('保存的视频文件不存在', filePath);
  }
  _throwIfCancelled(cancelled);

  final library = VideoManifest.library;
  String folder() =>
      (currentTask?.call() ?? task).metadata['videoFolder'] ?? '';
  if (skipIfRegistered &&
      task.metadata[CatCatchTask.nativeRegisteredPathKey] == filePath)
    return null;
  await beforeRecordAdded?.call();
  _throwIfCancelled(cancelled);
  final record = await DirectoryMode.output(
    () => library.importNativeFile(
      filePath,
      folder(),
      p.basenameWithoutExtension(filePath),
      ext,
      cancelled,
    ),
  );
  try {
    await afterRecordAdded?.call();
    _throwIfCancelled(cancelled);
    return _RegisteredVideo(record);
  } catch (_) {
    await library.discard(record);
    rethrow;
  }
}

Future<_RegisteredAudio?> _registerCompletedAudio(
  String filePath,
  CatCatchTask task, {
  required bool Function() cancelled,
  required bool skipIfRegistered,
  CatCatchTask? Function()? currentTask,
  Future<void> Function()? beforeRecordAdded,
  Future<void> Function()? afterRecordAdded,
}) async {
  final ext = p.extension(filePath).toLowerCase().replaceAll('.', '');
  const audioExts = {
    'mp3',
    'wav',
    'm4a',
    'aac',
    'wma',
    'opus',
    'flac',
    'mka',
    'ogg',
    'mp4',
    'webm',
    'weba',
    'mov',
    'flv',
    'avi',
    'mpeg',
    'mpg',
  };
  if (!(audioExts.contains(ext))) {
    throw FormatException('不支持的音频文件格式: .$ext');
  }

  final file = File(filePath);
  if (!(await file.exists())) {
    throw FileSystemException('保存的音频文件不存在', filePath);
  }
  _throwIfCancelled(cancelled);

  final library = FileManifest.library;
  String folder() =>
      (currentTask?.call() ?? task).metadata['audioFolder'] ?? '';
  if (skipIfRegistered &&
      task.metadata[CatCatchTask.nativeRegisteredPathKey] == filePath)
    return null;
  await beforeRecordAdded?.call();
  _throwIfCancelled(cancelled);
  final record = await DirectoryMode.output(
    () => library.importNativeFile(
      filePath,
      folder(),
      p.basenameWithoutExtension(filePath),
      ext,
      cancelled,
    ),
  );
  try {
    await afterRecordAdded?.call();
    _throwIfCancelled(cancelled);
    return _RegisteredAudio(record);
  } catch (_) {
    await library.discard(record);
    rethrow;
  }
}

String sanitizeForFileName(String title) {
  var clean = title.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ');
  clean = clean.replaceAll(RegExp(r'\s+'), ' ');
  clean = clean.trim();
  if (clean.length > 200) {
    clean = clean.substring(0, 200);
  }
  return clean;
}

String buildDownloadFileName(
  MediaResource media,
  Map<String, String> taskMetadata,
) {
  final pageTitle = taskMetadata['pageTitle'];
  if (pageTitle != null && pageTitle.trim().isNotEmpty) {
    final sanitized = sanitizeForFileName(pageTitle);
    if (sanitized.isNotEmpty) {
      return '$sanitized.${media.ext}';
    }
  }
  return '${media.name}.${media.ext}';
}
