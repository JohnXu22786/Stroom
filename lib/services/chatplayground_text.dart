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
}) =>
    chatPlaygroundChunks(bytes, chatId: chatId).join();

Stream<String> chatPlaygroundChunks(
  Stream<List<int>> bytes, {
  required String chatId,
}) async* {
  if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(chatId)) {
    throw const FormatException();
  }
  final marker = 'CHAT_ID:$chatId';
  var remaining = 16 * 1024 * 1024;
  var pending = '';
  final spaces = StringBuffer();
  var prefix = true;
  var emitted = false;
  final bounded = bytes.map((chunk) {
    remaining -= chunk.length;
    if (remaining < 0) throw const FormatException();
    return chunk;
  });
  await for (final chunk in utf8.decoder.bind(bounded)) {
    if (chunk.trim().isEmpty) {
      if (emitted || pending.isNotEmpty) spaces.write(chunk);
      continue;
    }
    pending += spaces.isEmpty ? chunk : '$spaces$chunk';
    spaces.clear();
    if (!emitted) pending = pending.trimLeft();
    if (prefix) {
      if (marker.startsWith(pending)) continue;
      if (pending.startsWith(marker) &&
          !RegExp(r'[a-zA-Z0-9_-]').hasMatch(pending[marker.length])) {
        pending = pending.substring(marker.length).trimLeft();
      }
      prefix = false;
    }
    // Hold trailing whitespace and any possible split closing marker.
    final text = pending.trimRight();
    var keep = 0;
    for (var n = marker.length; n > 0; n--) {
      if (text.endsWith(marker.substring(0, n))) {
        keep = n;
        break;
      }
    }
    final ready = text.substring(0, text.length - keep).trimRight();
    if (ready.isNotEmpty) {
      emitted = true;
      pending = pending.substring(ready.length);
      yield ready;
    }
  }
  var tail = pending.trimRight();
  if (tail.endsWith(marker)) {
    tail = tail.substring(0, tail.length - marker.length).trimRight();
  }
  if (tail.isNotEmpty) {
    yield tail;
  } else if (!emitted) {
    throw const FormatException();
  }
}
