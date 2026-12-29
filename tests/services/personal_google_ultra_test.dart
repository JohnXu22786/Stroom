import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/personal_google_ultra.dart';

void main() {
  test('Ultra keeps text history and system instructions without remote storage', () {
    final data = PersonalGoogleUltra.request('gemini-4-carbon', {
      'messages': [
        {'role': 'system', 'content': 'brief'},
        {'role': 'user', 'content': 'hello'},
        {'role': 'assistant', 'content': 'hi'},
        {'role': 'user', 'content': 'again'},
      ],
    });
    expect(data['system_instruction'], 'brief');
    expect(data['store'], false);
    expect((data['input'] as List).map((step) => step['type']),
        ['user_input', 'model_output', 'user_input']);
  });

  test('Code Assist grant never reaches the Ultra endpoint', () async {
    final http = Dio();
    http.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      fail('Unexpected network request');
    }));
    final adapter = PersonalGoogleUltra('client', http, 'secret', 'test');
    await expectLater(adapter.inspect('{"provider":"gemini","client_id":"client"}'),
        throwsA(isA<LlmAccountConnectorException>()));
  });

  test('Ultra filters thoughts and requires explicit completion', () async {
    const frames = [
      '{"event_type":"step.start","step":{"type":"thought"}}',
      '{"event_type":"step.delta","delta":{"type":"text","text":"private"}}',
      '{"event_type":"step.start","index":1,"step":{"type":"model_output"}}',
      '{"event_type":"step.delta","index":1,"delta":{"type":"text","text":"你好"}}',
      '{"event_type":"interaction.completed"}',
    ];
    Stream<List<int>> decode(int count) => PersonalGoogleUltra.decodeEvents(
      Stream<List<int>>.fromIterable(frames.take(count).map((row) => utf8.encode('data: $row\n\n'))),
    );
    final text = await decode(5).transform(utf8.decoder).join();
    expect(text, contains('你好'));
    expect(text, isNot(contains('private')));
    await expectLater(decode(4).drain<void>(), throwsStateError);
  });
}
