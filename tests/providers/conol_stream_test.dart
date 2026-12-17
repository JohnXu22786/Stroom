import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/conol_stream.dart';

void main() {
  test('Conol bounds cumulative bytes before line splitting', () async {
    final bytes = Stream.fromIterable([
      [58],
      Uint8List(16 * 1024 * 1024),
    ]);
    await expectLater(
      decodeConol(bytes).single,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('too large'),
        ),
      ),
    );
  });

  Stream<List<int>> split(String text) =>
      Stream.fromIterable(utf8.encode(text).map((v) => [v]));

  test(
    'Conol uses the latest assistant log and stops on an open stream',
    () async {
      final input = StreamController<List<int>>();
      addTearDown(input.close);
      input.add(
        utf8.encode('''data: {"type":"stream_event","delta":"partial"}
message\t{"stages":[{"preview":[{"role":"assistant","content":"draft"}],"logs":[{"role":"assistant","content":"old"},{"role":"assistant","content":[{"text":"final"},{"type":"image","text":"skip"}]},{"role":"user","content":"skip"}]}]}
{"type":"done"}
'''),
      );
      expect((await decodeConol(input.stream).single).text, 'final');
      expect(input.hasListener, isFalse);
    },
  );

  test('Conol joins split UTF8 deltas and recognizes SSE completion', () async {
    final bytes = split(''': ping
event: message
data: {"type":"stream_event","delta":"你好"}
{"type":"stream_event","text":" 世界"}
data: [DONE]
''');
    expect((await decodeConol(bytes).single).text, '你好 世界');
  });

  test('Conol preview supersedes partial deltas', () async {
    final bytes = split('''{"type":"stream_event","delta":"x"}
{"stages":[{"preview":[{"role":"assistant","content":"ok"}]}]}
[DONE]''');
    expect((await decodeConol(bytes).single).text, 'ok');
  });

  for (final entry in {
    'disconnect': '{"type":"assistant","text":"draft"}',
    'empty': '[DONE]',
    'error': '{"error":"private"}\n[DONE]',
    'invalid': '{private',
  }.entries) {
    test('Conol rejects ${entry.key} without exposing raw data', () async {
      await expectLater(
        decodeConol(split(entry.value)).toList(),
        throwsA(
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
