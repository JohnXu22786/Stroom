import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/dola_turn.dart';

void main() {
  for (final (id, value) in [('dola-speed', 0), ('dola-deep-think', 3)]) {
    test('$id binds both options and decoder', () async {
      final mode = DolaMode.select(id);
      final turn = mode.createTurn(prompt: ' 问 ', fingerprint: 'mock');
      final options = turn['option'];
      expect(options['need_deep_think'], value);
      expect(turn['ext']['use_deep_think'], '$value');
      expect(turn['ext']['fp'], 'mock');
      expect(
        jsonDecode(turn['ext']['conversation_init_option']),
        options['conversation_init_option'],
      );
      expect(
        turn['messages']
            .single['content_block']
            .single['content']['text_block']['text'],
        ' 问 ',
      );
      final bytes = utf8.encode(
        'data: {"content":{"content_block":[{"content":{"text_block":{"text":"preview"}}}]}}\n\nevent: SSE_REPLY_END\ndata: {}\n\n',
      );
      final result = mode.decoder.decode(Stream.value(bytes)).toList();
      if (value == 3) {
        await expectLater(result, throwsStateError);
      } else {
        expect((await result).single.text, 'preview');
      }
    });
  }
  test(
    'fresh Dola turns have distinct conversation and message identifiers',
    () {
      final ids = <String>{};
      for (var i = 0; i < 2; i++) {
        final turn = DolaMode.speed.createTurn(
          prompt: 'x',
          fingerprint: 'mock',
        );
        final meta = turn['client_meta'];
        expect(meta['conversation_id'], '');
        expect(meta['local_conversation_id'], matches(r'^local_[0-9]{16}$'));
        ids.addAll([
          meta['local_conversation_id'],
          turn['messages'].single['local_message_id'],
          turn['messages'].single['content_block'].single['block_id'],
          turn['option']['unique_key'],
        ]);
      }
      expect(ids, hasLength(8));
    },
  );
  test('rejects unknown modes and incomplete turns', () {
    expect(() => DolaMode.select('unknown'), throwsFormatException);
    for (final (text, fp) in [(' ', 'mock'), ('x', ''), ('x', 'a\nb')]) {
      expect(
        () => DolaMode.speed.createTurn(prompt: text, fingerprint: fp),
        throwsFormatException,
      );
    }
  });
}
