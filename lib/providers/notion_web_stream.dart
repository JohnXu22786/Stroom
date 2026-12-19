import 'dart:convert';

import '../models/ai_stream_event.dart';

bool _failed(Object? step) {
  if (step is! Map) return false;
  final type = step['type'];
  final subtype = step['subType'];
  final message = step['message'];
  return step['error'] != null ||
      type is String && type.toLowerCase() == 'error' ||
      subtype is String && subtype.isNotEmpty ||
      step['isRetryable'] is bool &&
          message is String &&
          message.toLowerCase().contains('went wrong');
}

bool _failedSteps(Object? container) {
  final steps = container is Map ? container['s'] : null;
  return steps is List && steps.any(_failed);
}

/// Only the terminal record for this turn can supersede preliminary patches.
Stream<AIStreamEvent> decodeNotionWeb(
  Stream<List<int>> bytes, {
  required String assistantId,
}) async* {
  if (assistantId.trim().isEmpty) throw ArgumentError('Missing assistant ID');
  yield* _decode(bytes, assistantId);
}

/// Only for a newly created thread with no prior messages or retries.
Stream<AIStreamEvent> decodeFreshNotionThread(Stream<List<int>> bytes) =>
    _decode(bytes, null);

Stream<AIStreamEvent> _decode(
  Stream<List<int>> bytes,
  String? assistantId,
) async* {
  String? pending;
  var budget = 16 * 1024 * 1024;
  final bounded = bytes.map((chunk) {
    budget -= chunk.length;
    if (budget < 0) throw StateError('Oversized Notion response');
    return chunk;
  });
  try {
    await for (final line
        in bounded.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      final frame = jsonDecode(line);
      if (frame is! Map ||
          _failed(frame) ||
          _failedSteps(frame) ||
          _failedSteps(frame['data'])) {
        throw StateError('Notion generation failed');
      }
      if (frame['type'] != 'record-map' && frame['recordMap'] == null) continue;
      final record = frame['recordMap'] ?? frame;
      final messages = record is Map ? record['thread_message'] : null;
      if (assistantId == null &&
          (pending != null ||
              messages is! Map ||
              messages.length != 1 ||
              (messages.keys.single as String).trim().isEmpty)) {
        throw StateError('Ambiguous Notion response');
      }
      final message = messages is Map
          ? messages[assistantId ?? messages.keys.single]
          : null;
      if (message == null) continue;
      final wrapper = message is Map ? message['value'] : null;
      final inner = wrapper is Map ? wrapper['value'] : null;
      final step = inner is Map ? inner['step'] : null;
      if (step is! Map) break;
      if (_failed(step)) throw StateError('Notion generation failed');
      final value = step['value'];
      final answer = StringBuffer();
      if (step['type'] == 'markdown-chat' && value is String) {
        answer.write(value);
      } else if (step['type'] == 'agent-inference' && value is List) {
        for (final part in value) {
          if (_failed(part)) throw StateError('Notion generation failed');
          if (part is! Map || part['type'] != 'text') continue;
          if (part['content'] is! String) {
            throw StateError('Invalid Notion text');
          }
          answer.write(part['content']);
        }
      }
      final text = answer.toString();
      if (text.trim().isEmpty) break;
      if (assistantId == null) {
        pending = text;
        continue;
      }
      yield AIStreamEvent(text);
      return;
    }
  } on FormatException {
    throw StateError('Malformed Notion response');
  }
  if (pending != null) {
    yield AIStreamEvent(pending);
    return;
  }
  throw StateError('Incomplete Notion response');
}
