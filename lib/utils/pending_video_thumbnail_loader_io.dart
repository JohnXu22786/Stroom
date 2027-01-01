import 'dart:io';

import 'package:cross_platform_video_thumbnails/cross_platform_video_thumbnails.dart';
import 'package:flutter/foundation.dart';
import 'package:get_thumbnail_video/index.dart' show ImageFormat;
import 'package:get_thumbnail_video/video_thumbnail.dart' show VideoThumbnail;
import 'package:video_player/video_player.dart';

import 'pending_video_thumbnail_loader.dart';
import '../services/attachment_storage.dart';
import 'video_thumbnail_temp_file.dart';

Future<void>? _thumbnailInitialization;

Future<PendingVideoFrame> loadPendingVideoFrame({
  required String storagePath,
  required Future<Uint8List?> Function() readBytes,
}) async {
  if (storagePath.isEmpty) {
    return const PendingVideoFrame(bytes: null, duration: null);
  }
  String? path;
  try {
    path = await AttachmentStorage.nativeFilePath(storagePath);
  } catch (_) {
    // Fall back to the bounded storage read when path lookup is unavailable.
  }
  if (path != null) {
    return _processPath(path);
  }
  final bytes = await readBytes();
  if (bytes == null || bytes.isEmpty) {
    return const PendingVideoFrame(bytes: null, duration: null);
  }
  final temporaryResult = await withVideoThumbnailTempFile<PendingVideoFrame>(
    bytes,
    _processPath,
  );
  return temporaryResult ??
      const PendingVideoFrame(bytes: null, duration: null);
}

Future<PendingVideoFrame> _processPath(String path) async {
  return Future.wait<Object?>([
    _thumbnail(path),
    _duration(path),
  ]).then((results) {
    return PendingVideoFrame(
      bytes: results[0] as Uint8List?,
      duration: results[1] as Duration?,
    );
  });
}

Future<Uint8List?> _thumbnail(String path) async {
  try {
    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
      final bytes = await VideoThumbnail.thumbnailData(
        video: path,
        imageFormat: ImageFormat.JPEG,
        maxWidth: 320,
        quality: 78,
      ).timeout(const Duration(seconds: 18));
      return bytes.isEmpty ? null : bytes;
    }
    _thumbnailInitialization ??= CrossPlatformVideoThumbnails.initialize();
    try {
      await _thumbnailInitialization;
    } catch (_) {
      _thumbnailInitialization = null;
      rethrow;
    }
    final result = await CrossPlatformVideoThumbnails.generateThumbnail(
      path,
      const ThumbnailOptions(
        timePosition: 1,
        width: 320,
        height: 240,
        quality: 0.78,
        format: ThumbnailFormat.jpeg,
      ),
    ).timeout(const Duration(seconds: 18));
    return result.data.isEmpty ? null : Uint8List.fromList(result.data);
  } catch (_) {
    return null;
  }
}

Future<Duration?> _duration(String path) async {
  VideoPlayerController? controller;
  try {
    controller = VideoPlayerController.file(
      File(path),
      videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: false),
    );
    await controller.initialize().timeout(const Duration(seconds: 18));
    final value = controller.value.duration;
    return value > Duration.zero ? value : null;
  } catch (_) {
    return null;
  } finally {
    if (controller != null) {
      try {
        await controller.dispose();
      } catch (_) {}
    }
  }
}
