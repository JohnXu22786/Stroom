import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/chat_event.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/api_protocol_config.dart';

void main() {
  test('legacy Responses endpoint is normalized for routed accounts', () {
    expect(apiProtocolFromLegacyEndpointType('responses'), 'openai.responses');
    final config = ProviderConfigItem.fromMap({
      'id': 'legacy-responses',
      'providerName': 'Responses',
      'host': 'https://example.test/v1/responses',
      'key': 'test-key',
      'endpointType': 'responses',
      'models': [
        {'id': 'local', 'modelId': 'test-model', 'name': 'Test'},
      ],
    });
    expect(config.apiProtocol, 'openai.responses');
    final entries = ProviderEntriesState(entries: [
      ProviderEntry(id: 'llm', type: 'llm', name: 'LLM', configs: [config]),
    ]);
    final adapter = ChatAdapter()..configure(entries);
    addTearDown(adapter.dispose);
    expect(adapter.getOrCreateService('legacy')!.protocol.name, 'responses');
  });

  test('direct Responses selection sends a Responses request', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final captured = <({String path, Map<String, dynamic> body})>[];
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      captured.add((
        path: request.uri.path,
        body: Map<String, dynamic>.from(jsonDecode(body) as Map),
      ));
      request.response.headers.contentType =
          ContentType('text', 'event-stream', charset: 'utf-8');
      request.response.write(
        'data: {"type":"response.output_text.delta","delta":"ok"}\n\n'
        'data: [DONE]\n\n',
      );
      await request.response.close();
    });
    final config = ProviderConfigItem(
      id: 'responses-provider',
      providerName: 'Responses',
      host: 'http://${server.address.address}:${server.port}/v1/responses',
      key: 'test-key',
      apiProtocol: 'openai.responses',
      models: [ModelConfig(id: 'local', modelId: 'test-model', name: 'Test')],
    );
    final entries = ProviderEntriesState(entries: [
      ProviderEntry(id: 'llm', type: 'llm', name: 'LLM', configs: [config]),
    ]);
    final adapter = ChatAdapter()..configure(entries);
    addTearDown(adapter.dispose);
    final service = adapter.getOrCreateService('conversation')!;
    final events = await service.sendStreamWithTools(
      'hello',
      history: [ChatMessage(role: 'user', content: 'hello')],
    ).toList();
    expect(events.whereType<TextEvent>().single.text, 'ok');
    expect(
      await service.send('hello', history: [
        ChatMessage(role: 'user', content: 'hello'),
      ]),
      'ok',
    );
    final transient = adapter.createTransientServiceForModel(
      entriesState: entries,
      modelId: 'test-model',
      providerName: 'Responses',
    )!;
    final title = await transient.sendPrompt(
      systemPrompt: 'Write a title',
      history: [ChatMessage(role: 'user', content: 'hello')],
    );
    expect(title, 'ok');
    expect(captured, hasLength(3));
    final request = captured.first;
    expect(request.path, '/v1/responses');
    expect(request.body['input'], isA<List>());
    expect(request.body.containsKey('messages'), isFalse);
    expect(request.body['model'], 'test-model');
    expect(captured[1].body['input'], isA<List>());
    expect(captured.last.body['input'], isA<List>());
    expect(captured.last.body['instructions'], 'Write a title');
  });
}
