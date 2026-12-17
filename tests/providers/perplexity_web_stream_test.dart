import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/perplexity_web_stream.dart';

void main() {
  const initial =
      'data: {"blocks":[{"intended_usage":"ask_text","markdown_block":{"answer":"draft"}}]}';
  const end = 'event: end_of_stream';
  Stream<List<int>> wire(List<String> lines) =>
      Stream.fromIterable(utf8.encode(lines.join('\r\n\r\n')).map((b) => [b]));
  String patch(String changes) =>
      'data: {"blocks":[{"intended_usage":"ask_text","diff_block":{"field":"markdown_block","patches":[$changes]}}]}';
  test('Perplexity applies replacement and indexed patches', () async {
    final events = await decodePerplexityWeb(
      wire([
        initial,
        patch('{"path":"","value":{"chunks":["x"]}}'),
        patch(
          '{"path":"/chunks/0","value":"a"},{"path":"/chunks/1","value":"b"}',
        ),
        end,
      ]),
    ).toList();
    expect(events.single.text, 'ab');
  });
  test('Perplexity rejects gaps and removal', () async {
    for (final change in [
      '{"path":"/chunks/3","value":"x"}',
      '{"path":"/chunks/0","op":"remove"}',
    ]) {
      await expectLater(
        decodePerplexityWeb(wire([initial, patch(change), end])),
        emitsError(isA<StateError>()),
      );
    }
  });
  test('Perplexity replaces draft with final markdown chunks', () async {
    final events = await decodePerplexityWeb(
      wire([
        initial,
        'data: {"blocks":[{"intended_usage":"ask_text","markdown_block":{"chunks":["你","好"]}},{"intended_usage":"plan","markdown_block":{"answer":"private"}}]}',
        end,
      ]),
    ).toList();
    expect(events.single.text, '你好');
  });
  for (final e in {
    'patch': [
      initial,
      'data: {"blocks":[{"intended_usage":"ask_text","diff_block":{}}]}',
      end,
    ],
    'error': [initial, 'event: error', end],
    'empty': [end],
    'malformed': [initial, 'data: {private', end],
    'interrupted': [initial],
  }.entries) {
    test('Perplexity rejects ${e.key}', () async {
      await expectLater(
        decodePerplexityWeb(wire(e.value)),
        emitsError(isA<StateError>()),
      );
    });
  }
}
