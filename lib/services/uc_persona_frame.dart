import 'dart:convert';

import 'package:uuid/uuid.dart';

/// Text-only UC persona request. The caller supplies account-scoped grants.
String ucPersonaFrame({
  required String uid,
  required String model,
  required Set<String> grantedModels,
  required List<Map<String, String>> messages,
}) {
  if (uid.trim().isEmpty ||
      uid.trim() != uid ||
      model.trim().isEmpty ||
      !grantedModels.contains(model) ||
      messages.isEmpty ||
      messages.last['role'] != 'user') {
    throw const FormatException();
  }
  final history = <Map<String, Object>>[];
  for (var i = 0; i < messages.length; i++) {
    final message = messages[i];
    final text = message['content'];
    final role = message['role'];
    if (message.length != 2 ||
        text == null ||
        text.trim().isEmpty ||
        !const {'user', 'assistant'}.contains(role)) {
      throw const FormatException();
    }
    if (i < messages.length - 1) {
      history.add({
        'role': role == 'user' ? 'human' : 'assistant',
        'content': [
          {'type': 'text', 'text': text},
        ],
      });
    }
  }
  const ids = Uuid();
  return jsonEncode({
    'message_id': ids.v4(),
    'client_request_id': ids.v4(),
    'thread_id': ids.v4(),
    'app_version': '1.0.0-web',
    'model': model,
    'text': messages.last['content'],
    'chat_history': history,
    'chat_history_truncated': false,
    'chat_mode': 'chat',
    'use_memory': false,
    'web_search_enabled': false,
    'perplexity_search_enabled': false,
    'is_smartify': false,
    'is_refresh': false,
    'is_suggested_input': false,
    'followups_enabled': false,
    'free_tier_model_selected': false,
    'user_identifier': uid,
    'no_media_in_chat': true,
    'media_blob_name': '',
    'media_content_type': '',
    'adapty_profile_id': null,
  });
}
