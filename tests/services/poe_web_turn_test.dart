import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/poe_web_turn.dart';

void main() {
  const user = {'role': 'user', 'content': '你好 " } query {'};
  Map<String, Object> turn(
    List<Map<String, Object?>> messages, {
    String bot = 'demo',
  }) => poeWebTurn(bot: bot, grantedBots: const {'demo'}, messages: messages);
  test('Keep user input out of the Poe query', () {
    final body = turn([user]);
    expect(body['variables'], {'bot': 'demo', 'query': user['content']});
    expect(body['query'], isNot(contains('你好')));
    expect(body['query'], contains('messageId text state'));
    expect(body['operationName'], 'ChatViewQuery');
  });
  test(
    'No bot fallback',
    () => expect(() => turn([user], bot: 'other'), throwsStateError),
  );
  test('Reject unsupported history and message types', () {
    for (final messages in <List<Map<String, Object?>>>[
      [],
      [user, user],
      [
        {...user, 'role': 'assistant'},
      ],
      [
        {...user, 'content': ' '},
      ],
      [
        {...user, 'content': []},
      ],
      [
        {...user, 'tool_calls': []},
      ],
    ]) {
      expect(() => turn(messages), throwsStateError);
    }
  });
}
