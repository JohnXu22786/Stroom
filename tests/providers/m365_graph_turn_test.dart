import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/m365_graph_turn.dart';

void main() {
  const question = {
    '@odata.type': '#microsoft.graph.copilotConversationResponseMessage',
    'id': 'q',
    'text': 'hello',
  };
  final answer = {...question, 'id': 'a', 'text': 'reply'};
  final done = {
    'id': 'chat',
    'state': 'active',
    'turnCount': 2,
    'messages': [question, answer],
  };
  final partial = {
    ...done,
    'turnCount': 0,
    'messages': [answer],
  };
  Future<String> decode(List<Object?> events) => m365GraphReply(
    Stream.fromIterable(events),
    conversationId: 'chat',
    expectedTurn: 2,
    prompt: 'hello',
  );
  test('ignore intermediate snapshots and empty updates', () async {
    expect(
      await decode([
        partial,
        {...partial, 'messages': []},
        done,
      ]),
      'reply',
    );
  });
  for (final entry in <String, List<Object?>>{
    'truncation': [partial],
    'duplicate': [done, done],
    'late failure': [
      done,
      {'error': 'private-demo'},
    ],
    'foreign conversation': [
      {...partial, 'id': 'other'},
      done,
    ],
    'wrong turn': [
      {...done, 'turnCount': 1},
    ],
    'error': [
      {...done, 'error': 'private-demo'},
    ],
    'inactive': [
      {...done, 'state': 'closed'},
    ],
    'wrong order': [
      {
        ...done,
        'messages': [answer, question],
      },
    ],
    'duplicate id': [
      {
        ...done,
        'messages': [question, question],
      },
    ],
    'missing request': [
      {
        ...done,
        'messages': [answer],
      },
    ],
    'blank': [
      {
        ...done,
        'messages': [
          question,
          {...answer, 'text': ' '},
        ],
      },
    ],
    'wrong type': [
      {
        ...done,
        'messages': [
          question,
          {...answer, '@odata.type': 'other'},
        ],
      },
    ],
  }.entries) {
    test(entry.key, () async {
      await expectLater(
        decode(entry.value),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            isNot(contains('private-demo')),
          ),
        ),
      );
    });
  }
}
