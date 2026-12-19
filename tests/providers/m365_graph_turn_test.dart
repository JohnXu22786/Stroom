import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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
  test('split UTF-8 and multiline SSE return only the final text', () async {
    final json = jsonEncode({
      ...done,
      'messages': [
        question,
        {...answer, 'text': '完成'},
      ],
    });
    final wire =
        ': ping\r\ndata:${jsonEncode(partial)}\r\n\r\nevent: message\r\ndata: {\r\ndata:${json.substring(1)}\r\n\r\n';
    final bytes = Stream.fromIterable(utf8.encode(wire).map((b) => [b]));
    expect(
      await m365GraphReply(
        m365GraphEvents(bytes),
        conversationId: 'chat',
        expectedTurn: 2,
        prompt: 'hello',
      ),
      '完成',
    );
  });
  test('sanitize transport failures', () async {
    final source = Stream<List<int>>.error(StateError('private-demo'));
    await expectLater(
      m365GraphEvents(source).toList(),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          isNot(contains('private-demo')),
        ),
      ),
    );
  });
  test('idle timeout cancels the original subscription', () async {
    final source = StreamController<List<int>>();
    await expectLater(
      m365GraphEvents(
        source.stream,
        idle: const Duration(milliseconds: 10),
      ).toList(),
      throwsA(isA<TimeoutException>()),
    );
    expect(source.hasListener, isFalse);
    await source.close();
  });
  for (final entry in <String, List<int>>{
    'invalid UTF-8': [255],
    'oversized': Uint8List(16 * 1024 * 1024 + 1),
    'incomplete': utf8.encode('data: {}\n'),
    'malformed': utf8.encode('data: private-demo\n\n'),
    'named error': utf8.encode('event: error\ndata: {}\n\n'),
  }.entries) {
    test(entry.key, () async {
      await expectLater(
        m365GraphEvents(Stream.value(entry.value)).toList(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'error',
            isNot(contains('private-demo')),
          ),
        ),
      );
    });
  }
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
