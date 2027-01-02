import 'dart:convert';

import '../models/ai_stream_event.dart';

enum UcPersonaFailure implements Exception {
  quota,
  rate,
  authorization,
  generation,
  malformed,
}

/// One UC persona socket per turn. A WebSocket message can contain multiple
/// JSON lines. Protocol reference: OmniRoute d1ba822 executors/uc/stream.ts.
Stream<AIStreamEvent> decodeUcPersona(Stream<String> socket) async* {
  final answer = StringBuffer();
  await for (final packet in socket) {
    for (final line in const LineSplitter().convert(packet)) {
      if (line.trim().isEmpty) continue;
      final Object? frame;
      try {
        frame = jsonDecode(line);
      } on FormatException {
        throw UcPersonaFailure.malformed;
      }
      if (frame is! Map) throw UcPersonaFailure.malformed;
      switch (frame['code']) {
        case 'unauthorized':
        case 'forbidden':
          throw UcPersonaFailure.authorization;
        case 'message_limit_exceeded':
          throw UcPersonaFailure.quota;
        case 'rate_limit_exceeded':
          throw UcPersonaFailure.rate;
      }
      if (frame['type'] == 'error') throw UcPersonaFailure.generation;
      final text = frame['text'];
      switch (frame['message_type']) {
        case 'generation_failed':
          throw UcPersonaFailure.generation;
        case 'intermediary_message':
          if (text is String && text.isNotEmpty) {
            yield AIStreamEvent(text, isReasoning: true);
          }
        case 'text':
          if (frame['end_of_stream'] == true) {
            final full = frame['raw_text'];
            if (full is String && full.isNotEmpty) {
              if (!full.startsWith(answer.toString())) {
                throw StateError('Conflicting UC completion');
              }
              if (full.length > answer.length) {
                yield AIStreamEvent(full.substring(answer.length));
              }
            } else if (answer.isEmpty) {
              throw StateError('Empty UC completion');
            }
            return;
          }
          if (text is String && text.isNotEmpty) {
            answer.write(text);
            yield AIStreamEvent(text);
          }
      }
    }
  }
  throw StateError('Incomplete UC completion');
}
