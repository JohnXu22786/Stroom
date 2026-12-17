import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/uc_persona_stream.dart';

void main() {
  test('UC rejects malformed JSON without forwarding its contents', () async {
    await expectLater(
      decodeUcPersona(Stream.value('private')).toList(),
      throwsA(UcPersonaFailure.malformed),
    );
  });
  const partial = '{"message_type":"text","text":"a"}';
  const done = '{"message_type":"text","end_of_stream":true,"raw_text":"abc"}';
  test(
    'UC distinguishes reasoning and emits only the remaining text',
    () async {
      final events = await decodeUcPersona(
        Stream.fromIterable([
          '{"message_type":"status"}\n{"message_type":"intermediary_message","text":"why"}',
          '$partial\r\n$done\n$partial',
        ]),
      ).toList();
      expect(events.map((e) => (e.text, e.isReasoning)), [
        ('why', true),
        ('a', false),
        ('bc', false),
      ]);
    },
  );
  test(
    'UC supports a terminal-only reply and cancels the socket listener',
    () async {
      var stopped = false;
      final socket = StreamController<String>(
        onCancel: () {
          stopped = true;
        },
      );
      addTearDown(socket.close);
      socket.add(done);
      expect((await decodeUcPersona(socket.stream).single).text, 'abc');
      expect(stopped, isTrue);
    },
  );
  test('UC rejects missing or contradictory terminal data', () async {
    for (final frames in [
      [partial],
      [partial, done.replaceFirst('abc', 'xy')],
    ]) {
      await expectLater(
        decodeUcPersona(Stream.fromIterable(frames)).toList(),
        throwsStateError,
      );
    }
  });
  test(
    'UC reports quota, authentication and generation failures without payloads',
    () async {
      for (final (failure, kind) in [
        ('"code":"message_limit_exceeded"', UcPersonaFailure.quota),
        ('"code":"rate_limit_exceeded"', UcPersonaFailure.rate),
        ('"code":"unauthorized"', UcPersonaFailure.authorization),
        ('"code":"forbidden"', UcPersonaFailure.authorization),
        ('"type":"error"', UcPersonaFailure.generation),
        ('"message_type":"generation_failed"', UcPersonaFailure.generation),
      ]) {
        await expectLater(
          decodeUcPersona(Stream.value('{$failure,"message":"private"}'))
              .toList(),
          throwsA(
            isA<UcPersonaFailure>()
                .having((e) => e, 'category', kind)
                .having(
                  (e) => e.toString(),
                  'redaction',
                  isNot(contains('private')),
                ),
          ),
        );
      }
    },
  );
}
