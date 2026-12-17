import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/account_sse.dart';

void main() {
  Stream<List<int>> wire(List<String> frames) => Stream.fromIterable(
    utf8
        .encode(
          ': heartbeat\r\n\r\n${frames.map((s) => "data:$s\r\n\r\n").join()}',
        )
        .map((b) => [b]),
  );
  test('Yuanbao rejects unrecognized stop reasons', () async {
    await expectLater(
      AccountSse.yuanbao
          .decode(
            wire(['{"type":"text","msg":"partial"}', '{"stopReason":"error"}']),
          )
          .toList(),
      throwsStateError,
    );
  });
  test(
    'Adapta skips quick previews and ignores intermediate text-end',
    () async {
      final events = await AccountSse.adapta
          .decode(
            wire([
              '{"type":"text-delta","id":"quick-response","delta":"preview"}',
              '{"type":"text-end"}',
              '{"type":"text-delta","delta":"answer"}',
              '{"type":"end"}',
            ]),
          )
          .toList();
      expect(events.single.text, 'answer');
    },
  );
  for (final (route, answer, stop) in [
    (
      AccountSse.adapta,
      '{"type":"text-delta","delta":"中文"}',
      '{"type":"done"}',
    ),
    (
      AccountSse.innerAi,
      '{"type":"text","item":"中文"}',
      '{"type":"end_stream","item":"end"}',
    ),
    (
      AccountSse.hyperAgent,
      '{"type":"text","content":"中文"}',
      '{"type":"done"}',
    ),
    (AccountSse.twinMind, '{"type":"text_delta","content":"中文"}', '[DONE]'),
    (AccountSse.yuanbao, '{"type":"text","msg":"中文"}', '{"stopReason":"stop"}'),
  ]) {
    test('$route emits a split UTF-8 response exactly once', () async {
      final chunks = await route.decode(wire([answer, stop, answer])).toList();
      expect(chunks.single.text, '中文');
    });
    test('$route rejects interrupted and failed responses', () async {
      for (final frames in [
        [answer],
        [answer, '{"type":"error","message":"secret"}', stop],
        ['private', stop],
      ]) {
        await expectLater(
          route.decode(wire(frames)).toList(),
          throwsA(
            isA<StateError>().having(
              (e) => e.toString(),
              'redacted',
              isNot(contains('secret')),
            ),
          ),
        );
      }
    });
  }
  test('Yuanbao separates reasoning and terminal text', () async {
    final events = await AccountSse.yuanbao
        .decode(
          wire([
            '{"type":"think","content":"why"}',
            '{"type":"text","content":"yes","stopReason":"stop"}',
          ]),
        )
        .toList();
    expect(events.map((e) => (e.text, e.isReasoning)), [
      ('why', true),
      ('yes', false),
    ]);
  });
}
