import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/website_event_stream.dart';

void main() {
  const arena = WebsiteEventStream.arenaA,
      zai = WebsiteEventStream.zai,
      doubao = WebsiteEventStream.doubao;
  Stream<List<int>> wire(String text) =>
      Stream.fromIterable(utf8.encode(text).map((b) => [b]));
  test('Arena keeps only selected participant and splits reasoning', () async {
    final events = await arena
        .decode(
          wire('''ag:"why"
b0:"hidden"
bd:{}
a0:"你好"
ae:{}
ad:{"finishReason":"stop"}'''),
        )
        .toList();
    expect(events.map((e) => (e.text, e.isReasoning)), [
      ('why', true),
      ('你好', false),
    ]);
  });
  test('Z.ai separates thinking from final text', () async {
    final events = await zai
        .decode(
          wire('''data: {"data":{"phase":"thinking","delta_content":"why"}}
data: {"data":{"phase":"finish","content":"你好"}}'''),
        )
        .toList();
    expect(events.map((e) => (e.text, e.isReasoning)), [
      ('why', true),
      ('你好', false),
    ]);
  });
  test('Z.ai preserves mixed envelope and choices text', () async {
    final events = await zai
        .decode(
          wire('''data: {"delta_content":"你"}
data: {"choices":[{"delta":{"content":"好"},"finish_reason":"stop"}]}'''),
        )
        .toList();
    expect(events.map((e) => e.text).join(), '你好');
  });
  const preview =
      'data: {"content":{"content_block":[{"content":{"text_block":{"text":"preview"}}}]}}';
  const end = 'event: SSE_REPLY_END\ndata: {}';
  const patch =
      'data: {"data":{"patch_op":[{"patch_value":{"content_block":[{"block_type":10040,"is_finish":true},{"content":{"text_block":{"text":"你好"}}}]}}]}}';
  test('Dola deep think requires an answer boundary', () async {
    const deep = WebsiteEventStream.dolaDeepThink;
    await expectLater(
      deep.decode(wire('$preview\n\n$end')).toList(),
      throwsStateError,
    );
    expect(
      (await deep.decode(wire('$preview\n\n$patch\n\n$end')).single).text,
      '你好',
    );
  });
  test('Doubao drops previews after answer boundary', () async {
    expect(
      (await doubao.decode(wire('$preview\n\n$patch\n\n$end')).single).text,
      '你好',
    );
  });
  test('Doubao permits text without boundary only after end', () async {
    expect(
      (await doubao.decode(wire('$preview\n\n$end')).single).text,
      'preview',
    );
  });
  for (final (route, raw) in [
    (doubao, preview),
    (doubao, 'event: STREAM_ERROR\ndata: {}'),
    (arena, 'a0:"partial"'),
    (arena, 'a3:"private"'),
    (arena, 'a0:"x"\nad:{"finishReason":"error"}'),
    (zai, 'data: {"data":{"error":"secret","done":true}}'),
    (zai, 'data: {"phase":"thinking","content":"x","done":true}'),
    (zai, 'data: {"content":"partial"}'),
  ]) {
    test('$route rejects $raw', () async {
      await expectLater(
        route.decode(wire(raw)).drain<void>(),
        throwsStateError,
      );
    });
  }
}
