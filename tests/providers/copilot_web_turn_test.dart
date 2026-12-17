import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/copilot_web_turn.dart';

void main() {
  final turn = CopilotWebTurn('owned');
  test('Copilot builds text-only messages for supported modes', () {
    for (final e in {
      'copilot-chat': 'chat',
      'copilot-think': 'reasoning',
      'copilot-smart': 'smart',
    }.entries) {
      expect(jsonDecode(turn.encode('你好', e.key)), {
        'event': 'send',
        'conversationId': 'owned',
        'mode': e.value,
        'content': [
          {'type': 'text', 'text': '你好'},
        ],
      });
    }
    expect(() => turn.encode('hi', 'unknown'), throwsFormatException);
    expect(() => turn.encode(' ', 'copilot'), throwsFormatException);
  });
  test(
    'Copilot emits separate reasoning and final revision and detaches',
    () async {
      final socket = StreamController<String>();
      addTearDown(socket.close);
      socket
        ..add('{"event":"chainOfThought","text":"why"}')
        ..add('{"event":"appendText","text":"draft"}')
        ..add('{"event":"replaceText","text":"final","conversationId":"owned"}')
        ..add('{"event":"appendText","text":"!"}')
        ..add('{"event":"done"}');
      final events = await turn.decode(socket.stream).toList();
      expect(events.map((e) => (e.text, e.isReasoning)), [
        ('why', true),
        ('final!', false),
      ]);
      expect(socket.hasListener, isFalse);
    },
  );
  for (final e in {
    'error': '{"event":"error","message":"private"}',
    'challenge': '{"event":"challenge"}',
    'other account': '{"event":"done","conversationId":"other"}',
    'malformed': '{private',
    'disconnect': '{"event":"citation"}',
  }.entries) {
    test('Copilot rejects ${e.key} before publishing the draft', () async {
      final stream = Stream.fromIterable([
        '{"event":"appendText","text":"private"}',
        e.value,
      ]);
      await expectLater(
        turn.decode(stream),
        emitsError(
          isA<StateError>().having(
            (e) => e.toString(),
            'message',
            isNot(contains('private')),
          ),
        ),
      );
    });
  }
}
