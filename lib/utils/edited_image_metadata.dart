import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute, kIsWeb;

typedef EditedImageMetadata = ({String hash, String? base64Data});

/// Compute the storage key and optional chat payload in one worker dispatch.
/// Keep small thumbnails local, where isolate startup costs more than hashing.
Future<EditedImageMetadata> prepareEditedImageMetadata(
  Uint8List bytes, {
  bool includeBase64 = false,
}) async {
  const chunkSize = 64 * 1024;
  if (bytes.length <= chunkSize) return _encode((bytes, includeBase64));
  if (!kIsWeb) return compute(_encode, (bytes, includeBase64));

  // Web compute runs inline. Yield between slices and let the streaming
  // encoder carry any partial base64 group across their boundaries.
  late String hash;
  final digest = md5.startChunkedConversion(
    ChunkedConversionSink<Digest>.withCallback((values) {
      hash = values.single.toString();
    }),
  );
  final text = includeBase64 ? StringBuffer() : null;
  final encoder = text == null
      ? null
      : base64.encoder.startChunkedConversion(
          StringConversionSink.fromStringSink(text),
        );
  for (var offset = 0; offset < bytes.length; offset += chunkSize) {
    final end = (offset + chunkSize).clamp(0, bytes.length);
    final slice = Uint8List.sublistView(bytes, offset, end);
    digest.add(slice);
    encoder?.add(slice);
    if (end < bytes.length) await Future<void>.delayed(Duration.zero);
  }
  digest.close();
  encoder?.close();
  return (hash: hash, base64Data: text?.toString());
}

EditedImageMetadata _encode((Uint8List, bool) request) => (
      hash: md5.convert(request.$1).toString(),
      base64Data: request.$2 ? base64Encode(request.$1) : null,
    );
