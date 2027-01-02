import 'dart:convert';

import '../models/ai_stream_event.dart';
import '../services/sse_data_line.dart';

/// Single-line JSON events from the corresponding OmniRoute d1ba822 executors.
enum AccountSse {
  syntx,
  maxAi,
  notrack,
  adapta,
  innerAi,
  hyperAgent,
  twinMind,
  vercelV0,
  yuanbao;

  Stream<AIStreamEvent> decode(Stream<List<int>> bytes) async* {
    var answered = false;
    final buffer = StringBuffer();
    var remaining = 16 * 1024 * 1024;
    final bounded = bytes.map((chunk) {
      remaining -= chunk.length;
      if (remaining < 0) throw StateError('Oversized account response');
      return chunk;
    });
    try {
      await for (final line
          in utf8.decoder.bind(bounded).transform(const LineSplitter())) {
        if (line.startsWith('event:')) {
          final name = line.substring(6).trim();
          if (name == 'error' || name == 'stream_error') {
            throw StateError('Account generation failed');
          }
          continue;
        }
        final data = sseDataLineValue(line);
        if (data == null || data.trim().isEmpty) continue;
        if (data.trim() == '[DONE]') {
          if (this == maxAi) {
            final text = buffer.toString();
            var offset = 0;
            var thinking = false;
            for (final tag in RegExp(r'</?think>').allMatches(text)) {
              if ((tag[0] == '<think>') == thinking) {
                throw StateError('Invalid MaxAI tag');
              }
              final chunk = text.substring(offset, tag.start);
              if (chunk.isNotEmpty) {
                answered |= !thinking && chunk.trim().isNotEmpty;
                yield AIStreamEvent(chunk, isReasoning: thinking);
              }
              offset = tag.end;
              thinking = !thinking;
            }
            if (thinking) break;
            final tail = text.substring(offset);
            if (tail.isNotEmpty) {
              answered |= tail.trim().isNotEmpty;
              yield AIStreamEvent(tail);
            }
          }
          if (answered &&
              const {
                hyperAgent,
                twinMind,
                syntx,
                maxAi,
                vercelV0,
              }.contains(this)) {
            return;
          }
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
        if (this == maxAi &&
            frame['data_key'] == 'text' &&
            frame['need_merge'] == true) {
          if (frame['text'] is! String) throw StateError('Invalid MaxAI text');
          buffer.write(frame['text']);
        }
        if (this == vercelV0) {
          final choices = frame['choices'];
          if (choices is List && choices.isEmpty && frame['usage'] is Map)
            continue;
          if (choices is! List ||
              choices.length != 1 ||
              choices.single is! Map) {
            throw StateError('Invalid v0 response');
          }
          final choice = choices.single as Map;
          final delta = choice['delta'];
          if (delta is! Map ||
              delta['tool_calls'] != null ||
              choice['error'] != null ||
              !const {null, 'stop'}.contains(choice['finish_reason'])) {
            throw StateError('Incomplete v0 response');
          }
          for (final key in ['reasoning_content', 'content']) {
            final value = delta[key];
            if (value == null || value == '') continue;
            if (value is! String) throw StateError('Invalid v0 delta');
            answered |= key == 'content' && value.trim().isNotEmpty;
            yield AIStreamEvent(value, isReasoning: key == 'reasoning_content');
          }
          continue;
        }
        if (this == notrack) {
          if (type == 'delta') {
            if (frame['chunk'] is! String) {
              throw StateError('Invalid Notrack text');
            }
            buffer.write(frame['chunk']);
          }
          if (type == 'message') {
            final message = frame['content'];
            if (message is! String ||
                message.trim().isEmpty ||
                (buffer.isNotEmpty && buffer.toString() != message)) {
              break;
            }
            yield AIStreamEvent(message);
            return;
          }
        }
        // Only the synthetic success marker is covered by our fixtures.
        final stop = frame['stopReason'];
        if (this == yuanbao && stop != null && stop != '' && stop != 'stop') {
          throw StateError('Unrecognized Yuanbao stop reason');
        }
        final text = switch ((this, type)) {
          (adapta, 'text-delta') when frame['id'] != 'quick-response' =>
            frame['delta'],
          (syntx, 'content') => frame['content'],
          (innerAi, 'text') => frame['item'],
          (hyperAgent, 'text' || 'thinking') ||
          (twinMind, 'text_delta' || 'text_start') ||
          (yuanbao, 'think') =>
            frame['content'],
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
          twinMind || syntx || maxAi || notrack || vercelV0 => false,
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
