import 'dart:convert';

import '../models/ai_stream_event.dart';

/// Venice uses transport EOF, with no application-level completion frame.
Stream<AIStreamEvent> decodeVeniceWeb(Stream<List<int>> bytes) async* {
  var size = 0;
  var answered = false;
  final lines = bytes
      .map((chunk) {
        size += chunk.length;
        if (size > 16 * 1024 * 1024) {
          throw StateError('Venice response too large');
        }
        return chunk;
      })
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  try {
    await for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final frame = jsonDecode(line);
      if (frame is! Map || frame['error'] != null) {
        throw StateError('Venice request failed');
      }
      if (frame['kind'] == 'meta') continue;
      final answer = frame['content'];
      final reasoning = frame['reasoning_content'];
      if (frame['kind'] != 'content' ||
          (answer != null && answer is! String) ||
          (reasoning != null && reasoning is! String) ||
          (answer == null && reasoning == null)) {
        throw StateError('Invalid Venice event');
      }
      if (reasoning is String && reasoning.isNotEmpty) {
        yield AIStreamEvent(reasoning, isReasoning: true);
      }
      if (answer is String && answer.isNotEmpty) {
        answered = answered || answer.trim().isNotEmpty;
        yield AIStreamEvent(answer);
      }
    }
  } on FormatException {
    throw StateError('Malformed Venice response');
  }
  if (!answered) {
    throw StateError('Missing Venice answer');
  }
}
