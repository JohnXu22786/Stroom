import 'dart:convert';

import '../models/ai_stream_event.dart';

/// One text turn over a dedicated Copilot website socket.
class CopilotWebTurn {
  CopilotWebTurn(this.conversationId) {
    if (conversationId.trim().isEmpty) {
      throw const FormatException('Missing Copilot conversation');
    }
  }
  final String conversationId;

  static String validate(String prompt, String model) {
    if (prompt.trim().isEmpty) throw const FormatException('Empty prompt');
    final mode = switch (model) {
      'copilot-chat' || 'copilot-study' || 'copilot' => 'chat',
      'copilot-think' || 'copilot-think-deeper' => 'reasoning',
      'copilot-smart' || 'copilot-gpt5' => 'smart',
      _ => throw const FormatException('Unknown Copilot model'),
    };
    return mode;
  }

  String encode(String prompt, String model) {
    final mode = validate(prompt, model);
    return jsonEncode({
      'event': 'send',
      'conversationId': conversationId,
      'mode': mode,
      'content': [
        {'type': 'text', 'text': prompt},
      ],
    });
  }

  // Replacements can retract earlier text. Publish only the final revision.
  Stream<AIStreamEvent> decode(Stream<String> frames) async* {
    final answer = StringBuffer();
    var remaining = 8 * 1024 * 1024;
    await for (final raw in frames) {
      remaining -= raw.length;
      if (remaining < 0) throw StateError('Copilot turn too large');
      final Object? frame;
      try {
        frame = jsonDecode(raw);
      } on FormatException {
        throw StateError('Invalid Copilot event');
      }
      if (frame is! Map ||
          frame['event'] is! String ||
          (frame['conversationId'] != null &&
              frame['conversationId'] != conversationId)) {
        throw StateError('Unexpected Copilot event');
      }
      switch (frame['event']) {
        case 'challenge':
          throw StateError('Copilot verification required');
        case 'error':
          throw StateError('Copilot request failed');
        case 'appendText' || 'replaceText' || 'chainOfThought':
          final text = frame['text'];
          if (text is! String) throw StateError('Invalid Copilot text');
          if (frame['event'] == 'chainOfThought') {
            if (text.isNotEmpty) yield AIStreamEvent(text, isReasoning: true);
          } else {
            if (frame['event'] == 'replaceText') answer.clear();
            answer.write(text);
          }
        case 'done':
          final result = answer.toString();
          if (result.trim().isEmpty) throw StateError('Missing Copilot text');
          yield AIStreamEvent(result);
          return;
      }
    }
    throw StateError('Incomplete Copilot response');
  }
}
