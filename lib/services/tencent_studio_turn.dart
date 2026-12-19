/// Builds a text turn only. The website's response format is unconfirmed.
({Uri endpoint, Map<String, Object> body}) tencentStudioTurn({
  required String model,
  required List<Map<String, String>> messages,
}) {
  final target = switch (model) {
    'hy3-g' || 'hunyuan-default' => 'HunyuanDefault',
    _ => throw const FormatException(),
  };
  if (messages.isEmpty ||
      messages.last['role'] != 'user' ||
      messages.any(
        (message) =>
            message.length != 2 ||
            !const {'user', 'assistant', 'system'}.contains(message['role']) ||
            message['content']?.trim().isNotEmpty != true,
      )) {
    throw const FormatException();
  }
  return (
    endpoint: Uri.https('aistudio.tencent.ai', '/api/chat/$target'),
    body: <String, Object>{
      'model': target,
      'messages': messages
          .map((message) => Map<String, String>.of(message))
          .toList(),
    },
  );
}
