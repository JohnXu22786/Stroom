import 'dart:async';
import 'dart:convert';

import '../services/sse_data_line.dart';

/// Frame a Graph chatOverStream response before validating its final turn.
Stream<Object?> m365GraphEvents(
  Stream<List<int>> bytes, {
  Duration idle = const Duration(seconds: 60),
}) async* {
  var remaining = 16 * 1024 * 1024;
  final payload = StringBuffer();
  try {
    final bounded = bytes.timeout(idle).map((chunk) {
      remaining -= chunk.length;
      if (remaining < 0) throw const FormatException();
      return chunk;
    });
    await for (final line
        in bounded.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.isEmpty) {
        if (payload.isNotEmpty) {
          final event = jsonDecode(payload.toString());
          payload.clear();
          yield event;
        }
        continue;
      }
      if (line.startsWith(':') ||
          line.startsWith('id:') ||
          line.startsWith('retry:')) {
        continue;
      }
      if (line.startsWith('event:') && line.substring(6).trim() == 'message') {
        continue;
      }
      final data = sseDataLineValue(line);
      if (data == null) throw const FormatException();
      payload.writeln(data);
    }
    if (payload.isNotEmpty) throw const FormatException();
  } on TimeoutException {
    throw TimeoutException('Microsoft 365 Copilot stream stalled');
  } catch (_) {
    throw StateError('Invalid Microsoft 365 Copilot stream');
  }
}

/// Decoded Graph beta chatOverStream events for a single text turn.
/// Intermediate snapshots may contain partial answers or no messages.
/// https://learn.microsoft.com/en-us/microsoft-365-copilot/extensibility/api/ai-services/chat/copilotconversation-chatoverstream
Future<String> m365GraphReply(
  Stream<Object?> events, {
  required String conversationId,
  required int expectedTurn,
  required String prompt,
}) async {
  Never invalid() => throw StateError('Invalid Microsoft 365 Copilot reply');
  if (conversationId.trim().isEmpty ||
      expectedTurn < 1 ||
      prompt.trim().isEmpty) {
    invalid();
  }
  String? reply;
  await for (final event in events) {
    if (reply != null ||
        event is! Map ||
        event['id'] != conversationId ||
        event['state'] != 'active' ||
        event['error'] != null) {
      invalid();
    }
    final messages = event['messages'];
    final count = event['turnCount'];
    if (messages is! List || count is! int) invalid();
    if (count == 0) continue;
    if (count != expectedTurn || messages.length != 2) invalid();
    for (final message in messages) {
      if (message is! Map ||
          message['@odata.type'] !=
              '#microsoft.graph.copilotConversationResponseMessage' ||
          message['error'] != null ||
          message['id'] is! String ||
          (message['id'] as String).trim().isEmpty) {
        invalid();
      }
    }
    final text = messages.last['text'];
    if (messages.first['text'] != prompt ||
        messages.first['id'] == messages.last['id'] ||
        text is! String ||
        text.trim().isEmpty) {
      invalid();
    }
    reply = text;
  }
  return reply ?? invalid();
}
