import 'dart:convert';

import '../models/ai_stream_event.dart';

/// Conol can revise the entire preview. Emit only the authoritative answer
/// when the done event arrives, even if the HTTP connection stays open.
Stream<AIStreamEvent> decodeConol(Stream<List<int>> bytes) async* {
  var remaining = 16 * 1024 * 1024;
  final bounded = bytes.map((chunk) {
    remaining -= chunk.length;
    if (remaining < 0) throw StateError('Conol response too large');
    return chunk;
  });
  final deltas = StringBuffer();
  String? answer;
  String? preview;
  try {
    await for (final raw
        in utf8.decoder.bind(bounded).transform(const LineSplitter())) {
      var line = raw.trim();
      if (line.isEmpty || line.startsWith(':') || line.startsWith('event:')) {
        continue;
      }
      if (line.startsWith('data:')) line = line.substring(5).trim();
      if (line.startsWith('message\t')) line = line.substring(8);
      if (line.isEmpty) continue;
      final frame = line == '[DONE]' ? {'type': 'done'} : jsonDecode(line);
      if (frame is! Map || frame['error'] != null || frame['type'] == 'error') {
        break;
      }
      final stages = frame['stages'];
      if (stages is List) {
        for (final stage in stages.whereType<Map>()) {
          answer = _assistant(stage['logs']) ?? answer;
          preview = _assistant(stage['preview']) ?? preview;
        }
      }
      final value = frame['content'] ?? frame['message'] ?? frame['text'];
      switch (frame['type']) {
        case 'assistant':
          final text = _text(value).trim();
          if (text.isNotEmpty) answer = text;
        case 'stream_event':
          deltas.write(_text(frame['delta'] ?? value));
        case 'done':
          final result = answer ?? preview ?? deltas.toString();
          if (result.trim().isEmpty) throw StateError('Empty Conol answer');
          yield AIStreamEvent(result);
          return;
      }
    }
  } on FormatException {
    throw StateError('Invalid Conol response');
  }
  throw StateError('Incomplete Conol response');
}

String? _assistant(Object? entries) {
  if (entries is List) {
    for (final item in entries.reversed.whereType<Map>()) {
      if (item['role']?.toString().toLowerCase() != 'assistant') continue;
      final text = _text(item['content']).trim();
      if (text.isNotEmpty) return text;
    }
  }
  return null;
}

String _text(Object? value) {
  if (value is String) return value;
  if (value is List) {
    return value.map(_text).where((s) => s.isNotEmpty).join('\n');
  }
  if (value is Map &&
      !const {'image', 'image_url', 'input_image'}.contains(value['type'])) {
    return _text(value['text'] ?? value['content']);
  }
  return '';
}
