import 'dart:typed_data';

import 'pending_video_thumbnail_loader.dart';

Future<PendingVideoFrame> loadPendingVideoFrame({
  required String storagePath,
  required Future<Uint8List?> Function() readBytes,
}) async =>
    const PendingVideoFrame(bytes: null, duration: null);
