import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/t3_web_stream.dart';

void main() {
  Stream<List<int>> wire(String text) =>
      Stream.fromIterable(utf8.encode(text).map((b) => [b]));
  for (final end in [
    '[DONE]',
    '{"type":"done"}',
    '{"done":true}',
    '{"status":"complete"}',
    '{"finish_reason":"stop"}',
  ]) {
    test('T3 decodes direct and wrapped values through $end', () async {
      final events = await decodeT3Web(
        wire('''data: {"text":"a"}
{"delta":"b"}
{"content":"c"}
{"t":10,"p":{"k":["metadata","content"],"v":["hidden",{"t":2,"s":"你"}]}}
{"t":2,"s":"好"}
data: $end'''),
      ).toList();
      expect(events.map((e) => e.text).join(), 'abc你好');
    });
  }
  for (final e in {
    'empty': '[DONE]',
    'error': '{"error":"secret","done":true}',
    'bad object': '{"p":{"k":["text"],"v":[]}}',
    'truncated': '{"text":"partial"}',
    'length': '{"finish_reason":"length","done":true}',
    'malformed': '{private',
  }.entries) {
    test('T3 fails on ${e.key}', () async {
      await expectLater(
        decodeT3Web(wire(e.value)).drain<void>(),
        throwsStateError,
      );
    });
  }
}
