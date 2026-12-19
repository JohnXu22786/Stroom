import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/m365_turn.dart';

typedef Frame = Map<String, dynamic>;
Frame update(Frame data) => {
  'type': 1,
  'target': 'update',
  'arguments': [data],
};
Frame bot(String text) => update({
  'messages': [
    {'author': 'bot', 'text': text},
  ],
});
const done = <String, dynamic>{'type': 3};
const result = <String, dynamic>{
  'type': 2,
  'item': {
    'result': {'message': 'fallback', 'value': 'Success'},
  },
};
Future<List<String>> read(List<Frame> frames) =>
    decodeM365Turn(Stream.fromIterable(frames)).map((e) => e.text).toList();
void main() {
  test('M365 split and combined SignalR records', () async {
    final wire = Stream.fromIterable([
      '{"ty',
      'pe":1,"target":"update","arguments":[{"writeAtCursor":"ok"}]}\x1e{"type":3,"invocationId":"0"}\x1e',
    ]);
    expect((await decodeM365Turn(m365Frames(wire)).single).text, 'ok');
  });
  test('M365 rejects unrelated completion', () async {
    await expectLater(
      read([
        bot('a'),
        {'type': 3, 'invocationId': '1'},
      ]),
      throwsStateError,
    );
  });
  test('M365 rejects malformed and unterminated records', () async {
    for (final data in ['{}', '[]\x1e', 'private\x1e']) {
      await expectLater(
        m365Frames(Stream.value(data)).drain<void>(),
        throwsStateError,
      );
    }
  });
  test('M365 combines snapshots and cursor without replay', () async {
    expect(
      await read([
        bot('a'),
        bot('a'),
        update({'writeAtCursor': 'b'}),
        bot('abc'),
        result,
        done,
        bot('late'),
      ]),
      ['a', 'b', 'c'],
    );
  });
  test('M365 uses final answer only after completion', () async {
    expect(await read([result, done]), ['fallback']);
  });
  for (final kind in [
    'Progress',
    'SearchResults',
    'ToolCall',
    'Code',
    'EarlyProgress',
  ]) {
    test('M365 ignores $kind and associated cursor', () async {
      expect(
        await read([
          update({
            'messages': [
              {
                'author': 'bot',
                'text': 'private',
                if (kind == 'Progress')
                  'messageType': kind
                else
                  'contentType': kind,
              },
            ],
            'writeAtCursor': 'private',
          }),
          bot('ok'),
          done,
        ]),
        ['ok'],
      );
    });
  }
  for (final entry in <String, List<Frame>>{
    'truncated': [bot('a')],
    'missing completion': [result],
    'empty': [done],
    'rewrite': [bot('abc'), bot('z'), done],
    'socket close': [
      bot('a'),
      {'type': 7},
    ],
    'failure': [
      result,
      {
        'type': 3,
        'error': {'message': 'private'},
      },
    ],
    'rejected': [
      bot('a'),
      {
        'type': 2,
        'item': {
          'result': {'value': 'Failed', 'message': 'private'},
        },
      },
      done,
    ],
    'user echo': [
      update({
        'messages': [
          {'author': 'user', 'text': 'private'},
        ],
      }),
      done,
    ],
    'invalid cursor': [
      update({'writeAtCursor': 5}),
      done,
    ],
  }.entries) {
    test('M365 rejects ${entry.key}', () async {
      await expectLater(
        read(entry.value),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            isNot(contains('private')),
          ),
        ),
      );
    });
  }
}
