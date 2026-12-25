import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, kIsWeb;

// Only reuse simple static encodings. Skip pixel payloads, rejecting EXIF,
// animation, comments and unfamiliar metadata so normalization still runs.
enum StaticPng { plain, withMetadata }

/// A static display frame can be reused even if the file must be re-encoded.
/// Returns null for non-PNG, animated, or unrecognized files.
StaticPng? inspectStaticPng(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  if (bytes.length < 33 ||
      data.getUint32(0) != 0x89504e47 ||
      data.getUint32(4) != 0x0d0a1a0a) {
    return null;
  }
  if (data.getUint32(8) != 13 || data.getUint32(12) != 0x49484452) {
    return null;
  }
  // Bound header walking on the UI thread, even for fragmented files.
  var kind = StaticPng.plain;
  var chunks = 0;
  for (var i = 8; i + 12 <= bytes.length && ++chunks <= 4096;) {
    final type = data.getUint32(i + 4);
    if (type == 0x6163544c) return null; // acTL
    if (type == 0x49454e44) return i + 12 == bytes.length ? kind : null; // IEND
    if (type != 0x49484452 && // IHDR
        type != 0x49444154 && // IDAT
        type != 0x73424954 && // sBIT
        type != 0x73524742 && // sRGB
        type != 0x70485973) {
      // pHYs is the last allowed ancillary chunk above.
      kind = StaticPng.withMetadata;
    }
    i += 12 + data.getUint32(i);
  }
  return null;
}

/// Report dimensions only for an untagged, single-scan baseline JPEG.
Future<(int, int)?> plainJpegSize(Uint8List bytes) =>
    compute(_plainJpegSize, bytes);

Future<(int, int)?> _plainJpegSize(Uint8List bytes) async {
  (int, int)? size;
  final data = ByteData.sublistView(bytes);
  if (bytes.length < 4 || data.getUint16(0) != 0xffd8) return null;
  for (var i = 2; i + 4 <= bytes.length && i < 65536;) {
    final marker = data.getUint16(i);
    if (marker == 0xffc0) {
      if (size != null || i + 9 > bytes.length) return null;
      size = (data.getUint16(i + 7), data.getUint16(i + 5));
    }
    if (marker == 0xffda) {
      // A single baseline scan may contain stuffed FF 00 pairs. Any
      // other marker must be the final EOI, including for concatenated
      // JPEGs and files with a comment after the compressed data.
      final start = i + 2 + data.getUint16(i + 2);
      var yieldAt = start + 256 * 1024;
      for (var j = start; j + 1 < bytes.length; j++) {
        if (kIsWeb && j >= yieldAt) {
          await Future<void>.delayed(Duration.zero);
          yieldAt = j + 256 * 1024;
        }
        if (bytes[j] != 0xff) continue;
        if (bytes[++j] == 0) continue;
        return bytes[j] == 0xd9 && j == bytes.length - 1 ? size : null;
      }
      return null;
    }
    if (marker == 0xffe0 &&
        (i + 18 > bytes.length ||
            data.getUint16(i + 2) != 16 ||
            data.getUint32(i + 4) != 0x4a464946)) {
      return null; // Unknown APP0 or an embedded thumbnail.
    }
    if (marker != 0xffe0 && // JFIF
        marker != 0xffdb && // quantization tables
        marker != 0xffc0 && // baseline frame
        marker != 0xffc4) {
      // Huffman tables
      return null;
    }
    i += 2 + data.getUint16(i + 2);
  }
  return null;
}
