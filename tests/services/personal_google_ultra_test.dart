import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/personal_google_ultra.dart';

void main() {
  test('Ultra accepts inline images and maps supported reasoning levels', () {
    Map request(String url) => PersonalGoogleUltra.request('gemini-4-carbon', {
      'reasoning_effort': 'xhigh',
      'messages': [{'role': 'user', 'content': [
        {'type': 'image_url', 'image_url': {'url': url}},
        {'type': 'text', 'text': 'Describe'},
      ]}],
    });
    final data = request('data:image/png;base64,AQID');
    expect(data['input'][0]['content'][0], {'type': 'image', 'mime_type': 'image/png', 'data': 'AQID'});
    expect(data['generation_config']['thinking_level'], 'medium');
    expect(() => request('https://example.org/private'), throwsA(isA<InvalidPersonalRequest>()));
    expect(() => request('data:application/pdf;base64,AQID'), throwsA(isA<InvalidPersonalRequest>()));
  });

  test('Ultra completes tool arguments before replaying results', () async {
    final frames = [
      {'event_type': 'step.start', 'step': {'type': 'function_call', 'name': 'lookup', 'id': 'id1'}},
      for (final part in ['{"n":', '1}'])
        {'event_type': 'step.delta', 'delta': {'type': 'arguments_delta', 'arguments': part}},
      {'event_type': 'interaction.completed'},
    ];
    final rows = await PersonalGoogleUltra.decodeEvents(Stream<List<int>>.fromIterable(
      frames.map((frame) => utf8.encode('data: ${jsonEncode(frame)}\n\n')),
    )).transform(utf8.decoder).transform(const LineSplitter()).toList();
    final calls = jsonDecode(rows.first.substring(6))['choices'][0]['delta']['tool_calls'];
    final data = PersonalGoogleUltra.request('gemini-4-neon', {
      'tools': [{'type': 'function', 'function': {'name': 'lookup'}}],
      'tool_choice': 'required', 'reasoning_effort': 'xhigh',
      'messages': [
        {'role': 'user', 'content': 'lookup'},
        {'role': 'assistant', 'tool_calls': calls},
        {'role': 'tool', 'tool_call_id': 'id1', 'content': '{"ok":true}'},
      ],
    });
    expect(data['input'][1]['arguments'], {'n': 1});
    expect(data['input'][2]['result'], {'ok': true});
    expect(data['generation_config']['thinking_level'], 'xhigh');
    expect(data['generation_config']['tool_choice']['allowed_tools']['mode'], 'any');
  });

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
