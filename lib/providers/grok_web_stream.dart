import 'dart:convert';

import '../models/ai_stream_event.dart';

String _visible(String value) {
  final text = value.replaceAll(
    RegExp(
      r'<xai:tool_usage_card\b[^>]*>.*?</xai:tool_usage_card>',
      dotAll: true,
    ),
    '',
  );
  if (RegExp(r'</?(?:xai:|grok:|argument\b)').hasMatch(text)) {
    throw StateError('Unsupported Grok markup');
  }
  return text;
}

/// Token drafts can be superseded by the complete model message.
Stream<AIStreamEvent> decodeGrokWeb(Stream<List<int>> bytes) async* {
  var remaining = 16 * 1024 * 1024;
  final lines = bytes
      .map((chunk) {
        remaining -= chunk.length;
        if (remaining < 0) throw StateError('Oversized Grok response');
        return chunk;
      })
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  final thought = StringBuffer();
  String? snapshot;
  await for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final Object? event;
    try {
      event = jsonDecode(line);
    } on FormatException {
      throw StateError('Invalid Grok frame');
    }
    if (event is! Map || event['error'] != null) {
      throw StateError('Grok request failed');
    }
    final result = event['result'];
    if (result is! Map || result['error'] != null) {
      throw StateError('Invalid Grok result');
    }
    final response = result['response'];
    if (response == null) continue;
    if (response is! Map || response['error'] != null) {
      throw StateError('Invalid Grok response');
    }
    if (const {
      'raw_function_result',
      'tool_usage_card',
    }.contains(response['messageTag'])) {
      continue;
    }
    final model = response['modelResponse'];
    if (model != null && model is! Map) {
      throw StateError('Invalid Grok message');
    }
    final Map source = model is Map ? model : response;
    for (final key in const [
      'reasoning',
      'reasoningContent',
      'reasoning_content',
      'thinking',
      'thought',
    ]) {
      final value = source[key];
      if (value is String && value.isNotEmpty) {
        snapshot = value;
        break;
      }
    }
    if (response['isThinking'] == true && response['token'] is String) {
      thought.write(response['token']);
    }
    if (model is! Map || model['message'] == null) continue;
    final message = model['message'];
    if (message is! String) throw StateError('Invalid Grok answer');
    final answer = _visible(message);
    if (answer.trim().isEmpty) throw StateError('Missing Grok answer');
    final reasoning = _visible(snapshot ?? thought.toString());
    if (reasoning.trim().isNotEmpty) {
      yield AIStreamEvent(reasoning, isReasoning: true);
    }
    yield AIStreamEvent(answer);
    return;
  }
  throw StateError('Incomplete Grok response');
}
