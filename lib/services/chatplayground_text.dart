import 'dart:convert';

import 'package:uuid/uuid.dart';

/// OmniRoute d1ba822 chatplayground.ts, ordinary plain-text bots only.
Map<String, Object?> chatPlaygroundRequest({
  required String botId,
  required String model,
  required List<Map<String, String>> messages,
}) {
  if (botId.trim().isEmpty ||
      model.trim().isEmpty ||
      messages.isEmpty ||
      messages.last['role'] != 'user') {
    throw const FormatException();
  }
  final history = <Map<String, String>>[];
  for (final message in messages) {
    final role = message['role'], content = message['content'];
    if (message.length != 2 ||
        role == null ||
        !const {'user', 'assistant', 'system'}.contains(role) ||
        content == null ||
        content.trim().isEmpty ||
        content.length > 15000) {
      throw const FormatException();
    }
    history.add({'role': role, 'content': content});
  }
  String id() => const Uuid().v4().replaceAll('-', '');
  return {
    'messages': history,
    'botId': botId,
    'model': model,
    'chatId': id().substring(0, 24),
    'submissionId': id(),
    'stream': false,
    'temperature': 0.7,
    'isRegenerate': false,
    'promptTemplate': null,
    'fileUrl': null,
    'noSave': true,
  };
}

/// Only strip boundary markers. Inline examples can be part of the answer.
Future<String> chatPlaygroundText(
  Stream<List<int>> bytes, {
  required String chatId,
}) async {
  if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(chatId)) {
    throw const FormatException();
  }
  var remaining = 16 * 1024 * 1024;
  final text = await utf8.decoder
      .bind(
        bytes.map((chunk) {
          remaining -= chunk.length;
          if (remaining < 0) {
            throw const FormatException();
          }
          return chunk;
        }),
      )
      .join();
  final marker = 'CHAT_ID:$chatId';
  var result = text.trim();
  if (result.startsWith(marker) &&
      (result.length == marker.length ||
          !RegExp(r'[a-zA-Z0-9_-]').hasMatch(result[marker.length]))) {
    result = result.substring(marker.length).trimLeft();
  }
  if (result.endsWith(marker)) {
    result = result.substring(0, result.length - marker.length).trimRight();
  }
  if (result.isEmpty) {
    throw const FormatException();
  }
  return result;
}
