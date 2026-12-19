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
  for (final source in AccountSse.values) {
    test('$source rejects named SSE errors before completion', () async {
      for (final field in ['event:error', 'event: stream_error']) {
        final input = Stream.value(
          utf8.encode('$field\r\ndata: [DONE]\r\n\r\n'),
        );
        await expectLater(
          source.decode(input),
          emitsError(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'Account generation failed',
            ),
          ),
        );
      }
    });
  }
  const v0 =
      '{"choices":[{"delta":{"reasoning_content":"思考","content":"正文"}}]}';
  test('v0 cannot hide a named failure after partial output', () async {
    final input = Stream.value(
      utf8.encode('data:$v0\n\nevent: error\ndata: [DONE]\n\n'),
    );
    await expectLater(
      AccountSse.vercelV0.decode(input).toList(),
      throwsStateError,
    );
  });
  test('v0 accepts message events and comments mentioning errors', () async {
    final input = Stream.value(
      utf8.encode(
        ': event: error\nevent: message\ndata:$v0\n\ndata: [DONE]\n\n',
      ),
    );
    expect((await AccountSse.vercelV0.decode(input).last).text, '正文');
  });
  test('v0 separates reasoning and answer across byte splits', () async {
    final events = await AccountSse.vercelV0
        .decode(wire([v0, '[DONE]']))
        .toList();
    expect(events.map((e) => (e.text, e.isReasoning)), [
      ('思考', true),
      ('正文', false),
    ]);
  });
  for (final (i, frames) in [
    [v0],
    ['[DONE]'],
    [v0, '{"error":"failed"}', '[DONE]'],
    [v0, '{"choices":[{"delta":{},"finish_reason":"length"}]}', '[DONE]'],
  ].indexed) {
    test('v0 rejects failed or partial output $i', () async {
      await expectLater(
        AccountSse.vercelV0.decode(wire(frames)).toList(),
        throwsStateError,
      );
    });
  }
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
  test('MaxAI splits inline reasoning across events', () async {
    final events = await AccountSse.maxAi
        .decode(
          wire([
            for (final text in ['<th', 'ink>why</thi', 'nk>ok'])
              jsonEncode({
                'data_key': 'text',
                'need_merge': true,
                'text': text,
              }),
            '[DONE]',
          ]),
        )
        .toList();
    expect(events.map((e) => (e.text, e.isReasoning)), [
      ('why', true),
      ('ok', false),
    ]);
  });
  test('Notrack rejects a mismatched final message', () async {
    await expectLater(
      AccountSse.notrack.decode(
        wire([
          '{"type":"delta","chunk":"a"}',
          '{"type":"message","content":"b"}',
        ]),
      ),
      emitsError(isA<StateError>()),
    );
  });
  test('Reject malformed deltas and unfinished reasoning', () async {
    await expectLater(
      AccountSse.maxAi.decode(
        wire([
          '{"data_key":"text","need_merge":true,"text":"<think>private"}',
          '[DONE]',
        ]),
      ),
      emitsError(isA<StateError>()),
    );
    await expectLater(
      AccountSse.notrack.decode(
        wire([
          '{"type":"delta","chunk":1}',
          '{"type":"message","content":"partial"}',
        ]),
      ),
      emitsError(isA<StateError>()),
    );
  });
  for (final (route, answer, stop) in [
    (AccountSse.syntx, '{"type":"content","content":"中文"}', '[DONE]'),
    (
      AccountSse.maxAi,
      '{"data_key":"text","need_merge":true,"text":"中文"}',
      '[DONE]',
    ),
    (
      AccountSse.notrack,
      '{"type":"delta","chunk":"中文"}',
      '{"type":"message","content":"中文"}',
    ),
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
