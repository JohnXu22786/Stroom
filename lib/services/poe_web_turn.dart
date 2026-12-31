/// Single-turn website query observed in OmniRoute d1ba822 (poe-web.ts).
Map<String, Object> poeWebTurn({
  required String bot,
  required Set<String> grantedBots,
  required List<Map<String, Object?>> messages,
}) {
  if (bot.trim().isEmpty || !grantedBots.contains(bot)) {
    throw StateError('Poe bot unavailable');
  }
  if (messages case [{'role': 'user', 'content': String text}]
      when text.trim().isNotEmpty && messages.single.length == 2) {
    return {
      'operationName': 'ChatViewQuery',
      'query': r'''query ChatViewQuery($bot: String!, $query: String!) {
  chatWithBot(bot: $bot, query: $query) { messageId text state }
}''',
      'variables': {'bot': bot, 'query': text},
    };
  }
  throw StateError('Expected a single Poe user text message');
}
