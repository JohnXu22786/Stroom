/// Text-only MaxAI request. The caller supplies the authorized app version.
Map<String, Object> maxAiTurn({
  required String conversationId,
  required String appVersion,
  required String language,
  required String model,
  required Set<String> grantedModels,
  required List<Map<String, String>> messages,
}) {
  if (!grantedModels.contains(model) ||
      [
        conversationId,
        appVersion,
        language,
        model,
      ].any((s) => s.isEmpty || s.trim() != s) ||
      messages.isEmpty ||
      messages.last['role'] != 'user') {
    throw const FormatException('Invalid MaxAI turn');
  }
  final parts = <String>[];
  final history = <String>[];
  for (final (i, m) in messages.indexed) {
    final text = m['content']?.trim();
    if (m.length != 2 || text == null || text.isEmpty) {
      throw const FormatException('Expected MaxAI text');
    }
    if (i == messages.length - 1) {
      if (history.isNotEmpty) {
        parts.add('=== Conversation so far (for context) ===');
        parts.addAll(history);
        parts.add('=== Current request (respond to THIS) ===');
      }
      parts.add(text);
    } else {
      switch (m['role']) {
        case 'system' when history.isEmpty:
          parts.add(text);
        case 'user':
          history.add('User: $text');
        case 'assistant':
          history.add('Assistant: $text');
        default:
          throw const FormatException('Unsupported MaxAI role');
      }
    }
  }
  return {
    'chat_mode': 'pro_chat',
    'conversation_id': conversationId,
    'chat_history': const [],
    'message_content': [
      {'type': 'text', 'text': parts.join('\n\n')},
    ],
    'chrome_extension_version': appVersion,
    'model_name': model,
    'prompt_id': 'chat',
    'prompt_name': 'chat',
    'prompt_inputs': {
      'RELATED_QUESTION_CNT': '5',
      'AI_RESPONSE_LANGUAGE': language,
    },
    'doc_list': const [],
    'event_source': 'web',
    'streaming': true,
    'prompt_type': 'freestyle',
    'feature_name': 'immersive_chat',
    'source_type': 'NA',
    'platform_feature': 'web_app',
  };
}
