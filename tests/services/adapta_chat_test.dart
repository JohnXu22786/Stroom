import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/adapta_chat.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';

class _Transport implements HttpClientAdapter {
  _Transport(this.mode, this.calls);
  final String mode;
  final List<RequestOptions> calls;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions req,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    calls.add(req);
    return ResponseBody.fromString(
      mode == 'incomplete' ? '{}' : 'data: {"type":"text-delta","delta":"answer"}\n\ndata: {"type":"done"}\n\n',
      int.tryParse(mode) ?? 200,
      headers: {
        'content-type': [mode == 'html' ? 'text/html' : 'text/event-stream'],
      },
    );
  }
}

void main() {
  test('rejects unverified model aliases before reading credentials', () {
    final client = Dio();
    addTearDown(client.close);
    expect(
      () => sendAdapta(
        client: client,
        token: CancelToken(),
        sessionToken: () async => fail('unexpected read'),
        model: 'adapta-claude',
        messages: const [
          {'role': 'user', 'content': 'hello'},
        ],
      ),
      throwsFormatException,
    );
  });
  test('preserves history and applies instructions once', () async {
    final calls = <RequestOptions>[];
    final client = Dio()..httpClientAdapter = _Transport('ok', calls);
    addTearDown(client.close);
    await sendAdapta(
      client: client,
      token: CancelToken(),
      sessionToken: () async => 'mock',
      model: 'adapta-one',
      messages: const [
        {'role': 'system', 'content': 'style'},
        {'role': 'user', 'content': 'first'},
        {'role': 'assistant', 'content': 'reply'},
        {'role': 'user', 'content': 'second'},
      ],
    ).drain<void>();
    final history = calls.single.data['messages'] as List;
    expect(history.map((m) => m['role']), ['user', 'assistant', 'user']);
    expect(history.map((m) => m['parts'][0]['text']), [
      'style\n\nfirst',
      'reply',
      'second',
    ]);
  });
  for (final mode in [
    'ok',
    'cancel',
    'bad token',
    '401',
    '302',
    '500',
    'html',
    'incomplete',
  ]) {
    test('Adapta $mode', () async {
      final token = CancelToken();
      final calls = <RequestOptions>[];
      final client = Dio()..httpClientAdapter = _Transport(mode, calls);
      addTearDown(client.close);
      final messages = [
        {'role': 'user', 'content': 'original'},
      ];
      final result = sendAdapta(
        client: client,
        token: token,
        sessionToken: () async => mode == 'bad token' ? 'bad token' : 'mock',
        model: 'adapta-one',
        messages: messages,
      );
      messages.single['content'] = 'changed';
      if (mode == 'cancel') {
        token.cancel();
      }
      if (mode == 'ok') {
        expect((await result.single).text, 'answer');
      } else {
        await expectLater(
          result.drain<void>(),
          throwsA(switch (mode) {
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            '401' || 'bad token' => isA<LlmConnectorAuthenticationRequired>(),
            _ => isA<StateError>(),
          }),
        );
      }
      if (mode == 'cancel' || mode == 'bad token') {
        expect(calls, isEmpty);
        return;
      }
      final req = calls.single;
      expect(req.uri.toString(), 'https://agent.adapta.one/api/chat/stream/v1');
      expect(req.method, 'POST');
      expect(req.followRedirects, isFalse);
      expect(req.headers['Authorization'], 'Bearer mock');
      expect(req.data['aiModelId'], 14);
      expect(req.data['messages'][0]['parts'][0]['text'], 'original');
    });
  }
}
