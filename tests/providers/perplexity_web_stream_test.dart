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
  String workflow(Map block) =>
      'data: ${jsonEncode({
        'blocks': [
          {'intended_usage': 'workflow_root', ...block},
        ],
      })}';
  Map item(String variant, String text) => {
    'payload': {
      'text_payload': {
        'variant': variant,
        'chunks': [text],
        'text': 'old',
      },
    },
  };
  String update(String path, Object value) => workflow({
    'diff_block': {
      'field': 'workflow_block',
      'patches': [
        {'op': 'add', 'path': path, 'value': value},
      ],
    },
  });
  final seed = workflow({
    'workflow_block': {
      'steps': [
        {
          'items': [item('status', 'private'), item('answer', 'a')],
        },
      ],
    },
  });
  const prefix = '/steps/0/items/1/payload/text_payload';
  test('workflow orders interleaved answers and filters progress', () async {
    final result = await decodePerplexityWeb(
      wire([
        initial,
        seed,
        update('/steps/1', {
          'items': [item('answer', '界')],
        }),
        update('/steps/0/items/0/payload/text_payload/text', 'private'),
        update('$prefix/chunks/1', '世'),
        end,
      ]),
    ).single;
    expect(result.text, 'a世界');
  });
  test('workflow preserves chunks over lagging terminal text', () async {
    final result = await decodePerplexityWeb(
      wire([seed, update('$prefix/text', 'old'), end]),
    ).single;
    expect(result.text, 'a');
  });
  test('workflow fills empty answer items with terminal text', () async {
    final result = await decodePerplexityWeb(
      wire([
        seed,
        update('/steps/0/items/1', item('answer', '')),
        update('$prefix/text', 'new'),
        update('/steps/0/items/2', item('answer', '!')),
        end,
      ]),
    ).single;
    expect(result.text, 'new!');
  });
  test(
    'workflow rejects missing chunks, missing terminal and status-only replies',
    () async {
      for (final lines in [
        [seed, update('$prefix/chunks/9', 'gap'), end],
        [seed],
        [seed, update('/steps/0/items/1', item('status', 'private')), end],
      ]) {
        await expectLater(
          decodePerplexityWeb(wire(lines)).toList(),
          throwsStateError,
        );
      }
    },
  );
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
