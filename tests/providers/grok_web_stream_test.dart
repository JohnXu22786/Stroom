import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/grok_web_stream.dart';

void main() {
  String frame(Map<String, Object> value) => jsonEncode({
    'result': {'response': value},
  });
  Stream<List<int>> bytes(List<String> frames) =>
      Stream.fromIterable(utf8.encode(frames.join('\n')).map((b) => [b]));
  for (final structured in [true, false]) {
    test(
      'Grok emits final answer once with structured reasoning $structured',
      () async {
        final events = await decodeGrokWeb(
          bytes([
            frame({'isThinking': true, 'token': 'why'}),
            frame({
              'messageTag': 'tool_usage_card',
              'isThinking': true,
              'token': 'private',
            }),
            frame({'token': 'draft'}),
            frame({
              'modelResponse': {
                if (structured) 'reasoningContent': 'why now',
                'message':
                    '你好<xai:tool_usage_card>private</xai:tool_usage_card>!',
              },
            }),
          ]),
        ).toList();
        expect(events.map((e) => (e.text, e.isReasoning)), [
          (structured ? 'why now' : 'why', true),
          ('你好!', false),
        ]);
      },
    );
  }
  for (final e in {
    'disconnect': frame({'token': 'private'}),
    'error': '{"error":"private"}',
    'invalid': '{private',
    'markup': frame({
      'modelResponse': {'message': '<xai:tool_usage_card>private'},
    }),
    'empty': frame({
      'modelResponse': {'message': ''},
    }),
  }.entries) {
    test('Grok rejects ${e.key}', () async {
      await expectLater(
        decodeGrokWeb(bytes([e.value])),
        emitsError(
          isA<StateError>().having(
            (e) => e.toString(),
            'error',
            isNot(contains('private')),
          ),
        ),
      );
    });
  }
}
