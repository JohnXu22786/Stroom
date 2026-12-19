import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/maxai_turn.dart';

void main() {
  const current = {'role': 'user', 'content': '继续'};
  Map<String, Object> build(
    List<Map<String, String>> messages, {
    String model = 'mock',
  }) => maxAiTurn(
    conversationId: 'thread',
    appVersion: 'fixture',
    language: 'Chinese',
    model: model,
    grantedModels: {'mock'},
    messages: messages,
  );
  test('single user turn binds model and language', () {
    final body = build([current]);
    expect(body['message_content'], [
      {'type': 'text', 'text': '继续'},
    ]);
    expect(body['model_name'], 'mock');
    expect(body['conversation_id'], 'thread');
    expect(
      body['prompt_inputs'],
      containsPair('AI_RESPONSE_LANGUAGE', 'Chinese'),
    );
    expect(body['streaming'], true);
  });
  test('history precedes current text once', () {
    final body = build([
      {'role': 'system', 'content': 'brief'},
      {'role': 'user', 'content': 'one'},
      {'role': 'assistant', 'content': 'two'},
      current,
    ]);
    expect(body['chat_history'], isEmpty);
    expect(body['message_content'], [
      {
        'type': 'text',
        'text': 'brief\n\n=== Conversation so far (for context) ===\n\nUser: one\n\nAssistant: two\n\n=== Current request (respond to THIS) ===\n\n继续',
      },
    ]);
  });
  test('no fallback for an ungranted model', () {
    expect(() => build([current], model: 'other'), throwsFormatException);
  });
  test('rejects empty text, tools and incomplete turns', () {
    for (final messages in <List<Map<String, String>>>[
      [],
      [
        {'role': 'user', 'content': ' '},
      ],
      [
        {...current, 'tool_calls': 'x'},
      ],
      [
        {'role': 'tool', 'content': 'x'},
        current,
      ],
      [
        {'role': 'assistant', 'content': 'x'},
      ],
    ]) {
      expect(() => build(messages), throwsFormatException);
    }
  });
}
