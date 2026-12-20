import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/notion_web_stream.dart';

void main() {
  Map message(String type, Object value) => {
    'value': {
      'value': {
        'step': {'type': type, 'value': value},
      },
    },
  };
  String record(Map messages) => jsonEncode({
    'recordMap': {'thread_message': messages},
  });
  final old = message('markdown-chat', 'old answer');
  Stream<List<int>> wire(String raw) =>
      Stream.fromIterable(utf8.encode(raw).map((b) => [b]));
  final single = record({
    'm1': message('agent-inference', [
      {'type': 'text', 'content': 'reply'},
    ]),
  });
  final patches = [
    '{"type":"patch-start","data":{"s":[{"type":"agent-instruction-state"}]}}',
    '{"type":"patch","v":[{"o":"a","p":"/s/-","v":{"type":"agent-inference","value":[{"type":"thinking","content":"private"}]}}]}',
    '{"type":"patch","v":[{"o":"x","p":"/s/1/value/0/content","v":"hidden"}]}',
    '{"type":"patch","v":[{"o":"a","p":"/s/1/value/-","v":{"type":"text","content":"你"}}]}',
    '{"type":"patch","v":[{"o":"x","p":"/s/1/value/1/content","v":"好"}]}',
    '{"type":"patch","v":[{"o":"a","p":"/s/1/value/-","v":{"type":"text","content":"!"}}]}',
  ].join('\n');
  test('fresh thread joins visible patches only', () async {
    expect((await decodeFreshNotionThread(wire(patches)).single).text, '你好!');
    expect(
      (await decodeFreshNotionThread(wire('$patches\n$single')).single).text,
      'reply',
    );
    await expectLater(
      decodeNotionWeb(wire(patches), assistantId: 'old'),
      emitsError(isA<StateError>()),
    );
  });
  for (final invalid in [
    patches.replaceFirst('/s/1/value/1/content', '/s/9/value/1/content'),
    '$patches\n$patches',
    '$patches\n{"type":"error"}',
    '$patches\n{"type":"patch","v":[{"o":"a","p":"/s/-","v":{"type":"error"}}]}',
  ].indexed) {
    test('reject inconsistent Notion patch sequence ${invalid.$1}', () async {
      await expectLater(
        decodeFreshNotionThread(wire(invalid.$2)),
        emitsError(isA<StateError>()),
      );
    });
  }
  test('fresh thread accepts one terminal message at EOF', () async {
    expect((await decodeFreshNotionThread(wire(single)).single).text, 'reply');
  });
  for (final input in [
    record({'m1': old, 'm2': old}),
    '$single\n$single',
    '$single\n{"type":"error"}',
    record({'': old}),
    record({}),
  ].indexed) {
    test(
      'fresh thread rejects ambiguous or failed record ${input.$1}',
      () async {
        await expectLater(
          decodeFreshNotionThread(wire(input.$2)),
          emitsError(isA<StateError>()),
        );
      },
    );
  }
  for (final location in ['root', 's', 'data.s']) {
    test(
      'Notion stops on $location failures before a matching record',
      () async {
        for (final error in [
          {'type': 'ERROR'},
          {'subType': 'temporarily-unavailable'},
          {'isRetryable': false, 'message': 'Something went wrong: private'},
        ]) {
          final steps = {
            's': [error],
          };
          final frame = switch (location) {
            'root' => error,
            's' => steps,
            _ => {'type': 'patch-start', 'data': steps},
          };
          final input = [
            jsonEncode(frame),
            record({'current': old}),
          ].join('\n');
          await expectLater(
            decodeNotionWeb(wire(input), assistantId: 'current').toList(),
            throwsA(
              isA<StateError>().having(
                (e) => e.message,
                'message',
                'Notion generation failed',
              ),
            ),
          );
        }
      },
    );
  }
  for (final location in ['step', 'text', 'after text']) {
    test('Notion rejects terminal errors at $location', () async {
      final current = message('agent-inference', [
        {
          'type': 'text',
          'content': 'partial',
          if (location == 'text') 'error': 'private',
        },
        if (location == 'after text') {'type': 'error', 'message': 'private'},
      ]);
      if (location == 'step') {
        current['value']['value']['step']['error'] = 'private';
      }
      await expectLater(
        decodeNotionWeb(wire(record({'new': current})), assistantId: 'new'),
        emitsError(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            isNot(contains('private')),
          ),
        ),
      );
    });
  }
  test('Notion filters patches, other messages and tools', () async {
    final current = message('agent-inference', [
      {'type': 'text', 'content': '你'},
      {'type': 'tool', 'content': 'secret'},
      {'type': 'text', 'content': '好'},
    ]);
    final result = await decodeNotionWeb(
      wire(
        [
          '{"type":"patch"}',
          record({'old': old, 'new': current}),
        ].join('\n'),
      ),
      assistantId: 'new',
    ).single;
    expect(result.text, '你好');
  });
  test('Notion reads markdown after unrelated records', () async {
    final result = await decodeNotionWeb(
      wire(
        [
          record({'old': old}),
          record({'new': message('markdown-chat', 'done')}),
        ].join('\n'),
      ),
      assistantId: 'new',
    ).single;
    expect(result.text, 'done');
  });
  for (final e in {
    'other': record({'old': old}),
    'patch': '{"type":"patch"}',
    'error': '{"error":"secret"}',
    'malformed': '{bad',
    'tool': record({'new': message('tool', 'secret')}),
  }.entries) {
    test('Notion rejects ${e.key}', () async {
      await expectLater(
        decodeNotionWeb(wire(e.value), assistantId: 'new'),
        emitsError(isA<StateError>()),
      );
    });
  }
}
