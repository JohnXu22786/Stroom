import 'dart:convert';

import '../models/ai_stream_event.dart';
import '../services/sse_data_line.dart';

/// Single-line JSON events from the corresponding OmniRoute d1ba822 executors.
enum AccountSse {
  adapta,
  innerAi,
  hyperAgent,
  twinMind,
  yuanbao;

  Stream<AIStreamEvent> decode(Stream<List<int>> bytes) async* {
    var answered = false;
    try {
      await for (final line
          in utf8.decoder.bind(bytes).transform(const LineSplitter())) {
        final data = sseDataLineValue(line);
        if (data == null || data.trim().isEmpty) continue;
        if (data.trim() == '[DONE]') {
          if (answered && (this == hyperAgent || this == twinMind)) return;
          break;
        }
        final frame = jsonDecode(data);
        if (frame is! Map) throw StateError('Invalid account stream event');
        final type = frame['type'];
        if (type == 'error' ||
            type == 'stream_error' ||
            frame['error'] != null) {
          throw StateError('Account generation failed');
        }
        // Only the synthetic success marker is covered by our fixtures.
        final stop = frame['stopReason'];
        if (this == yuanbao && stop != null && stop != '' && stop != 'stop') {
          throw StateError('Unrecognized Yuanbao stop reason');
        }
        final text = switch ((this, type)) {
          (adapta, 'text-delta') when frame['id'] != 'quick-response' =>
            frame['delta'],
          (innerAi, 'text') => frame['item'],
          (hyperAgent, 'text' || 'thinking') ||
          (twinMind, 'text_delta' || 'text_start') ||
          (yuanbao, 'think') => frame['content'],
          (yuanbao, 'text') => frame['msg'] ?? frame['content'],
          _ => null,
        };
        if (text is String && text.isNotEmpty) {
          final reasoning = type == 'think' || type == 'thinking';
          answered = answered || !reasoning;
          yield AIStreamEvent(text, isReasoning: reasoning);
        }
        final terminal = switch (this) {
          adapta => type == 'done' || type == 'end',
          innerAi => type == 'end_stream',
          hyperAgent => type == 'done',
          twinMind => false,
          yuanbao => stop == 'stop',
        };
        if (terminal) {
          if (answered) return;
          break;
        }
      }
    } on FormatException {
      throw StateError('Malformed account response');
    }
    throw StateError('Incomplete account response');
  }
}
