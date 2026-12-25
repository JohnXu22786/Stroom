import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

// Only send raw pixels and scalars. A closure could also capture the editor
// or ui.Image handles, which cannot cross isolate boundaries.
Future<Uint8List> encodeQuickEdit(
  ByteData rgba,
  int width,
  int height, {
  required bool jpeg,
}) =>
    compute(_encode, (rgba, width, height, jpeg));

Uint8List _encode((ByteData, int, int, bool) request) {
  final (rgba, width, height, jpeg) = request;
  final frame = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
  );
  return jpeg
      ? img.encodeJpg(frame, quality: 90, chroma: img.JpegChroma.yuv420)
      : img.encodePng(frame);
}
