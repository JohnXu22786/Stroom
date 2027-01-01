import 'dart:typed_data';

import 'pending_video_thumbnail_loader.dart';
import 'web_thumbnail.dart';

Future<PendingVideoFrame> loadPendingVideoFrame({
  required String storagePath,
  required Future<Uint8List?> Function() readBytes,
}) async {
  final bytes = await readBytes();
  if (bytes == null || bytes.isEmpty) {
    return const PendingVideoFrame(bytes: null, duration: null);
  }
  final frame = await generateVideoFrameData(bytes);
  return PendingVideoFrame(bytes: frame.bytes, duration: frame.duration);
}
