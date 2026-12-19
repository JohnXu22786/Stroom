import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/chatplayground_text.dart';

void main() {
  test('preserves fragmented whitespace between text chunks', () async {
    final chunks = [
      'first',
      ...List.filled(4096, ' '),
      '\n',
      'next',
      'CHAT_ID:id',
      '  ',
    ];
    expect(
      await chatPlaygroundText(
        Stream.fromIterable(chunks.map(utf8.encode)),
        chatId: 'id',
      ),
      'first' + ' ' * 4096 + '\nnext',
    );
  });
  test('emit before EOF and cancel the source', () async {
    final source = StreamController<List<int>>();
    source.add(utf8.encode('CHAT_ID:bot\nfirst 中'));
    expect(
      await chatPlaygroundChunks(
        source.stream,
        chatId: 'bot',
      ).first.timeout(const Duration(seconds: 2)),
      'first 中',
    );
    expect(source.hasListener, isFalse);
    await source.close();
  });
  test('snapshot history and isolate submissions', () {
    final last = {'role': 'user', 'content': '文' * 15000};
    Map request() => chatPlaygroundRequest(
      botId: 'bot',
      model: 'selected',
      messages: [last],
    );
    final first = request();
    last['content'] = 'changed';
    final next = request();
    expect(first['messages'].single['content'], '文' * 15000);
    expect(first['chatId'], hasLength(24));
    expect(first['submissionId'], hasLength(32));
    for (final key in ['chatId', 'submissionId']) {
      expect(first[key], isNot(next[key]));
    }
    expect(first['noSave'], true);
    expect(first['stream'], false);
  });
  test('reject unsupported or oversized messages', () {
    for (final message in [
      {'role': 'user', 'content': 'x' * 15001},
      {'role': 'user', 'content': ' '},
      {'role': 'tool', 'content': 'x'},
      {'role': 'user', 'content': 'x', 'tool_calls': 'x'},
    ]) {
      expect(
        () => chatPlaygroundRequest(
          botId: 'bot',
          model: 'm',
          messages: [message],
        ),
        throwsFormatException,
      );
    }
  });
  test('preserve inline examples across every byte split', () async {
    const answer = '你好 CHAT_ID:example 正文';
    final bytes = utf8.encode('CHAT_ID:abc-123\n$answer\nCHAT_ID:abc-123');
    for (var i = 0; i <= bytes.length; i++) {
      expect(
        await chatPlaygroundText(
          Stream.fromIterable([bytes.sublist(0, i), bytes.sublist(i)]),
          chatId: 'abc-123',
        ),
        answer,
      );
    }
  });
  test('keep unrelated boundary examples', () async {
    const text = 'CHAT_ID:abc-extra 示例 CHAT_ID:example';
    expect(
      await chatPlaygroundText(Stream.value(utf8.encode(text)), chatId: 'abc'),
      text,
    );
  });
  test('reject empty, malformed and oversized replies', () async {
    for (final bytes in [
      utf8.encode('CHAT_ID:only'),
      [255],
      List<int>.filled(1, 32),
    ]) {
      final chunks = bytes.first == 32
          ? List.filled(17, List<int>.filled(1024 * 1024, 32))
          : [bytes];
      await expectLater(
        chatPlaygroundText(Stream.fromIterable(chunks), chatId: 'only'),
        throwsFormatException,
      );
    }
  });
}
