import 'dart:typed_data';

import 'pending_video_thumbnail_loader_stub.dart'
    if (dart.library.io) 'pending_video_thumbnail_loader_io.dart'
    if (dart.library.html) 'pending_video_thumbnail_loader_web.dart'
    as platform;

class PendingVideoFrame {
  const PendingVideoFrame({required this.bytes, required this.duration});

  final Uint8List? bytes;
  final Duration? duration;
}

Future<PendingVideoFrame> loadPendingVideoFrame({
  required String storagePath,
  required Future<Uint8List?> Function() readBytes,
}) =>
    platform.loadPendingVideoFrame(
        storagePath: storagePath, readBytes: readBytes);
