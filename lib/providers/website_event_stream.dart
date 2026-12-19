import 'dart:convert';

import '../models/ai_stream_event.dart';
import '../services/sse_data_line.dart';

/// The Arena participant is explicit to avoid combining competing answers.
enum WebsiteEventStream {
  arenaA,
  arenaB,
  arenaSingle,
  doubao,
  dolaDeepThink,
  zai;

  Stream<AIStreamEvent> decode(Stream<List<int>> bytes) async* {
    var budget = 16 * 1024 * 1024;
    final bounded = bytes.map((chunk) {
      budget -= chunk.length;
      if (budget < 0) throw StateError('Oversized website reply');
      return chunk;
    });
    var answered = false;
    var event = '';
    final preview = StringBuffer();
    var started = false;
    try {
      await for (final line
          in bounded.transform(utf8.decoder).transform(const LineSplitter())) {
        final raw = line.trim();
        if (raw.isEmpty) {
          event = '';
          continue;
        }
        if (raw.startsWith(':')) continue;
        if (raw.startsWith('event:')) {
          event = raw.substring(6).trim();
          if (event == 'STREAM_ERROR' || event == 'error') {
            throw StateError('Website stream failed');
          }
          continue;
        }
        final data = (sseDataLineValue(raw) ?? raw).trim();
        var done = false;
        if (this == doubao || this == dolaDeepThink) {
          if (event == 'SSE_REPLY_END') {
            if (data.isNotEmpty && data != '[DONE]') _checked(jsonDecode(data));
            if (!started && preview.toString().trim().isNotEmpty) {
              yield AIStreamEvent(preview.toString());
              return;
            }
            if (answered) return;
            break;
          }
          final frame = _checked(jsonDecode(data));
          final payload = frame['data'] is Map
              ? _checked(frame['data'])
              : frame;
          final patches = frame['patch_op'] ?? payload['patch_op'] ?? const [];
          if (patches is! List) throw StateError('Invalid Doubao patches');
          for (final part in [
            frame['content'] ?? payload['content'],
            for (final op in patches) _checked(op)['patch_value'],
          ]) {
            if (part == null) continue;
            final blocks = _checked(part)['content_block'] ?? const [];
            if (blocks is! List) throw StateError('Invalid Doubao blocks');
            for (final item in blocks) {
              final block = _checked(item);
              if (block['block_type'] == 10040 && block['is_finish'] == true) {
                started = true;
                preview.clear();
                continue;
              }
              final content = block['content'];
              final textBlock = content is Map ? content['text_block'] : null;
              if (textBlock is! Map) continue;
              final text = textBlock['text'];
              if (text is! String) throw StateError('Invalid Doubao text');
              if (!started) {
                if (this == doubao) preview.write(text);
                continue;
              }
              answered |= text.trim().isNotEmpty;
              yield AIStreamEvent(text);
            }
          }
          continue;
        } else if (this == zai) {
          if (data == '[DONE]') {
            if (answered) return;
            break;
          }
          final frame = _checked(jsonDecode(data));
          final body = _checked(frame['data'] ?? frame);
          final phase = body['phase'];
          if (phase == 'error' || frame['type'] == 'chat:completion:error') {
            throw StateError('Z.ai generation failed');
          }
          final choices = frame['choices'];
          if (choices != null) {
            if (choices is! List || choices.length != 1) {
              throw StateError('Unsupported Z.ai choices');
            }
            final choice = _checked(choices.single);
            final delta = _checked(choice['delta'] ?? const {});
            final finish = choice['finish_reason'];
            if (finish != null && finish != 'stop') break;
            final thought = delta['reasoning_content'];
            if (thought is String && thought.isNotEmpty) {
              yield AIStreamEvent(thought, isReasoning: true);
            }
            final content = delta['content'];
            if (content is String && content.isNotEmpty) {
              answered |= content.trim().isNotEmpty;
              yield AIStreamEvent(content);
            }
            if (finish == null) continue;
            if (answered) return;
            break;
          }
          final text =
              body['delta_content'] ?? body['edit_content'] ?? body['content'];
          if (text is String && text.isNotEmpty) {
            final reasoning = phase == 'thinking';
            answered |= !reasoning && text.trim().isNotEmpty;
            yield AIStreamEvent(text, isReasoning: reasoning);
          }
          done =
              body['done'] == true ||
              phase == 'done' ||
              phase == 'finish' ||
              frame['type'] == 'chat:completion:finish';
        } else {
          final match = RegExp(r'^([ab]?)([023defg]):(.*)$').firstMatch(data);
          if (match == null) throw StateError('Invalid Arena event');
          final prefix = this == arenaA
              ? 'a'
              : this == arenaB
              ? 'b'
              : '';
          final code = match[2];
          if (match[1] != prefix && match[1] != '') continue;
          if (code == '3') throw StateError('Arena request failed');
          if (code == '2' || code == 'f') continue;
          final value = jsonDecode(match[3]!);
          if (value is Map) _checked(value);
          if (code == 'e') {
            if (value is Map && value['message'] != null) {
              throw StateError('Arena step failed');
            }
            continue;
          }
          if (match[1] != prefix) continue;
          if (code == 'd') {
            final reason = _checked(value)['finishReason'];
            if (reason != null && reason != 'stop') break;
            done = true;
          } else {
            final reasoning = code == 'g';
            final text = value is Map
                ? ((reasoning ? value['thinking'] : null) ??
                      value['text'] ??
                      value['textDelta'])
                : value;
            if (text is! String) throw StateError('Invalid Arena text');
            answered |= !reasoning && text.trim().isNotEmpty;
            yield AIStreamEvent(text, isReasoning: reasoning);
          }
        }
        if (done) {
          if (answered) return;
          break;
        }
      }
    } on FormatException {
      throw StateError('Malformed website event');
    }
    throw StateError('Incomplete website reply');
  }
}

Map _checked(Object? value) {
  if (value is! Map ||
      value['error'] != null ||
      value['type'] == 'error' ||
      value['status'] == 'failed') {
    throw StateError('Invalid website response');
  }
  return value;
}
