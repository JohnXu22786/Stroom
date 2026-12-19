import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/venice_web_stream.dart';

void main() {
  const answer = '{"kind":"content","content":"正文"}';
  Stream<List<int>> split(String s) =>
      Stream.fromIterable(utf8.encode(s).map((b) => [b]));
  test('Venice decodes bytewise UTF8 and a final line without newline', () async {
    final events = await decodeVeniceWeb(
      split(
        '{"kind":"meta"}\r\n{"kind":"content","reasoning_content":"思考"}\n$answer',
      ),
    ).toList();
    expect(events.map((e) => (e.text, e.isReasoning)), [
      ('思考', true),
      ('正文', false),
    ]);
  });
  for (final (i, s) in [
    '',
    '{"kind":"meta"}',
    '{"kind":"content","reasoning_content":"draft"}',
    '$answer\n{"kind":"error"}',
    '$answer\n{"kind":"meta","error":"secret"}',
    '$answer\n{"kind":"content","content":1}',
    '$answer\n{"secret":',
  ].indexed) {
    test('Venice rejects incomplete or failed frame $i', () async {
      await expectLater(
        decodeVeniceWeb(split(s)).toList(),
        throwsA(
          isA<StateError>().having(
            (e) => e.toString(),
            'sanitized',
            isNot(contains('secret')),
          ),
        ),
      );
    });
  }
  test('Venice propagates transport failure after content', () async {
    final error = Exception();
    Stream<List<int>> failed() async* {
      yield utf8.encode('$answer\n');
      throw error;
    }

    await expectLater(decodeVeniceWeb(failed()).toList(), throwsA(same(error)));
  });
  test('Venice cancellation stops source', () async {
    var closed = false;
    Stream<List<int>> source() async* {
      try {
        yield utf8.encode('$answer\n');
        fail('continued');
      } finally {
        closed = true;
      }
    }

    expect((await decodeVeniceWeb(source()).first).text, '正文');
    expect(closed, isTrue);
  });
}
