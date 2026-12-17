import 'dart:convert';

import '../models/ai_stream_event.dart';
import '../services/sse_data_line.dart';

String? _text(Map frame) {
  const fields = ['text', 'delta', 'content'];
  for (final field in fields) {
    if (frame[field] is String) return frame[field] as String;
  }
  final payload = frame['p'];
  if (payload is Map) {
    final keys = payload['k'];
    final values = payload['v'];
    if (keys is! List || values is! List || keys.length != values.length) {
      throw StateError('Malformed T3 object');
    }
    for (var i = 0; i < keys.length; i++) {
      if (!fields.contains(keys[i])) continue;
      final value = values[i];
      if (value is String) return value;
      if (value is Map && value['t'] == 2 && value['s'] is String) {
        return value['s'] as String;
      }
      throw StateError('Unsupported T3 text');
    }
  }
  if (frame['t'] == 2 && frame['s'] is String) return frame['s'] as String;
  return null;
}

/// T3's line-delimited TSS and plain JSON responses.
Stream<AIStreamEvent> decodeT3Web(Stream<List<int>> bytes) async* {
  var remaining = 16 * 1024 * 1024;
  final bounded = bytes.map((chunk) {
    remaining -= chunk.length;
    if (remaining < 0) throw StateError('Oversized T3 response');
    return chunk;
  });
  var answered = false;
  try {
    await for (final line
        in bounded.transform(utf8.decoder).transform(const LineSplitter())) {
      final raw = line.trim();
      if (raw.isEmpty || raw.startsWith(':')) continue;
      final data = (sseDataLineValue(raw) ?? raw).trim();
      if (data == '[DONE]') {
        if (answered) return;
        break;
      }
      final frame = jsonDecode(data);
      if (frame is! Map ||
          frame['error'] != null ||
          frame['type'] == 'error' ||
          frame['status'] == 'failed' ||
          (frame['finish_reason'] != null &&
              frame['finish_reason'] != 'stop')) {
        throw StateError('T3 generation failed');
      }
      final text = _text(frame);
      if (text != null && text.isNotEmpty) {
        answered |= text.trim().isNotEmpty;
        yield AIStreamEvent(text);
      }
      if (frame['type'] == 'done' ||
          frame['done'] == true ||
          frame['status'] == 'complete' ||
          frame['finish_reason'] == 'stop') {
        if (answered) return;
        break;
      }
    }
  } on FormatException {
    throw StateError('Malformed T3 response');
  }
  throw StateError('Incomplete T3 response');
}
