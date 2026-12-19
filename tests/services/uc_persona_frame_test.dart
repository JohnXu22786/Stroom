import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/uc_persona_frame.dart';

void main() {
  const user = {'role': 'user', 'content': 'next'};
  String frame(
    List<Map<String, String>> messages, {
    String model = 'mock',
    String uid = 'account',
  }) => ucPersonaFrame(
    uid: uid,
    model: model,
    grantedModels: const {'mock'},
    messages: messages,
  );
  test('UC preserves prior turns separately and isolates each request', () {
    final ids = <String>{};
    for (var i = 0; i < 2; i++) {
      final data = jsonDecode(
        frame([
          {'role': 'user', 'content': 'first'},
          {'role': 'assistant', 'content': 'answer'},
          user,
        ]),
      );
      expect(data['chat_history'], [
        {
          'role': 'human',
          'content': [
            {'type': 'text', 'text': 'first'},
          ],
        },
        {
          'role': 'assistant',
          'content': [
            {'type': 'text', 'text': 'answer'},
          ],
        },
      ]);
      expect(data['text'], 'next');
      expect(data['user_identifier'], 'account');
      expect(data['model'], 'mock');
      for (final key in ['message_id', 'thread_id', 'client_request_id']) {
        expect(ids.add(data[key] as String), isTrue);
      }
      for (final key in [
        'use_memory',
        'web_search_enabled',
        'perplexity_search_enabled',
        'followups_enabled',
      ]) {
        expect(data[key], isFalse);
      }
    }
  });
  test('UC requires an identity and a granted model', () {
    expect(() => frame([user], uid: ''), throwsFormatException);
    expect(() => frame([user], model: 'other'), throwsFormatException);
  });
  test('UC rejects unsupported messages without dropping content', () {
    for (final messages in <List<Map<String, String>>>[
      [],
      [
        {'role': 'assistant', 'content': 'a'},
      ],
      [
        {'role': 'tool', 'content': 'a'},
        user,
      ],
      [
        {...user, 'attachment': 'a'},
      ],
      [
        {...user, 'content': ' '},
      ],
    ]) {
      expect(() => frame(messages), throwsFormatException);
    }
  });
}
