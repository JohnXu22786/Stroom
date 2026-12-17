import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/anthropic_chat_provider.dart';
import 'package:stroom/providers/deepseek_fragment_stream.dart';

void main() {
  test('Claude keeps initial text, thinking signatures and tool arguments', () {
    final acc = AnthropicStreamAccumulator();
    start(int index, Map<String, dynamic> block) => processAnthropicStreamData({
      'type': 'content_block_start',
      'index': index,
      'content_block': block,
    }, acc);
    expect(
      start(0, {
        'type': 'thinking',
        'thinking': 'why',
        'signature': 'sig',
      }).single.isReasoning,
      isTrue,
    );
    expect(acc.thinkingSignatures, ['sig']);
    expect(start(1, {'type': 'text', 'text': 'hello'}).single.text, 'hello');
    start(2, {
      'type': 'tool_use',
      'id': 'x',
      'name': 'lookup',
      'input': {'n': 1},
    });
    acc.stopReason = 'tool_use';
    expect(buildToolCallEvent(acc)!.toolCalls!.single['input'], {'n': 1});
    processAnthropicStreamData({
      'type': 'content_block_delta',
      'index': 2,
      'delta': {'type': 'input_json_delta', 'partial_json': '{"n":2}'},
    }, acc);
    expect(buildToolCallEvent(acc)!.toolCalls!.single['input'], {'n': 2});
  });
  test('DeepSeek routes fragments and does not emit status or search data', () {
    final stream = DeepSeekFragmentStream();
    final events = [
      for (final frame in <Map<String, dynamic>>[
        {
          'v': {
            'response': {
              'fragments': [
                {'type': 'THINK', 'content': 'a'},
              ],
            },
          },
        },
        {'v': 'b'},
        {'p': 'response/search_status', 'v': 'searching'},
        {
          'p': 'response/fragments',
          'v': [
            {'type': 'ANSWER', 'content': 'c'},
          ],
        },
        {'p': 'response/fragments/-1/content', 'v': 'd'},
        {'p': 'response/status', 'v': 'FINISHED'},
        {'v': 'e'},
      ])
        ...stream.read(frame),
    ];
    stream.close();
    expect(events.map((e) => e.text), ['a', 'b', 'c', 'd', 'e']);
    expect(events.map((e) => e.isReasoning), [true, true, false, false, false]);
  });
  test('DeepSeek detects interruption before the first fragment', () {
    final stream = DeepSeekFragmentStream();
    expect(stream.read({'p': 'response/status', 'v': 'WIP'}), isEmpty);
    expect(stream.close, throwsStateError);
  });
  test('DeepSeek fails truncated streams but leaves ordinary chat alone', () {
    final stream = DeepSeekFragmentStream();
    expect(stream.read({'choices': []}), isEmpty);
    stream.close();
    expect(
      stream.read({
        'p': 'response/fragments',
        'v': {'type': 'THINK'},
      }),
      isEmpty,
    );
    expect(stream.close, throwsStateError);
    expect(
      () => stream.read({'p': 'response/status', 'v': 'FAILED'}).toList(),
      throwsStateError,
    );
  });
  test(
    'DeepSeek ignores hidden fragment continuations until visible text resumes',
    () {
      final stream = DeepSeekFragmentStream();
      for (final type in ['ANSWER', 'SEARCH']) {
        expect(
          stream.read({
            'p': 'response/fragments',
            'v': {'type': type},
          }),
          isEmpty,
        );
      }
      expect(
        stream.read({'p': 'response/fragments/-1/content', 'v': 'metadata'}),
        isEmpty,
      );
      expect(stream.read({'v': 'hidden'}), isEmpty);
      expect(
        stream
            .read({
              'p': 'response/fragments',
              'v': {'type': 'ANSWER', 'content': 'shown'},
            })
            .single
            .text,
        'shown',
      );
    },
  );
}
