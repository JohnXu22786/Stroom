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
