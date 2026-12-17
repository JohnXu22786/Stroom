import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../models/ai_stream_event.dart';

class KimiUnauthenticated implements Exception {
  const KimiUnauthenticated();
}

/// Uncompressed Connect JSON. A clean HTTP EOF cannot replace EndStream.
Stream<AIStreamEvent> decodeKimiWeb(Stream<List<int>> bytes) async* {
  final header = Uint8List(5);
  var used = 0;
  Uint8List? payload;
  var answered = false;
  await for (final chunk in bytes) {
    var offset = 0;
    while (offset < chunk.length) {
      final target = payload ?? header;
      final count = min(target.length - used, chunk.length - offset);
      target.setRange(used, used + count, chunk, offset);
      used += count;
      offset += count;
      if (used != target.length) continue;
      used = 0;
      if (payload == null) {
        final size = ByteData.sublistView(header).getUint32(1);
        if ((header.first != 0 && header.first != 2) ||
            size == 0 ||
            size > 8 * 1024 * 1024) {
          throw StateError('Invalid Kimi frame');
        }
        payload = Uint8List(size);
        continue;
      }
      final Object? frame;
      try {
        frame = jsonDecode(utf8.decode(payload));
      } on FormatException {
        throw StateError('Invalid Kimi message');
      }
      payload = null;
      if (header.first == 2 &&
          frame is Map &&
          frame['error'] is Map &&
          frame['error']['code'] == 'unauthenticated') {
        throw const KimiUnauthenticated();
      }
      if (frame is! Map || frame['error'] != null) {
        throw StateError('Kimi request failed');
      }
      if (header.first == 2) {
        if (!answered || (frame['code'] != null && frame['code'] != 'ok')) {
          throw StateError('Unsuccessful Kimi response');
        }
        return;
      }
      final kind = switch ((frame['op'], frame['mask'])) {
        ('set', 'block.text') || ('append', 'block.text.content') => 'text',
        ('set', 'block.think') || ('append', 'block.think.content') => 'think',
        _ => null,
      };
      if (kind == null) continue;
      final block = frame['block'];
      final part = block is Map ? block[kind] : null;
      final text = part is Map ? part['content'] : null;
      if (text is! String) throw StateError('Invalid Kimi text');
      if (text.isEmpty) continue;
      if (kind == 'text') answered = true;
      yield AIStreamEvent(text, isReasoning: kind == 'think');
    }
  }
  throw StateError('Incomplete Kimi stream');
}
