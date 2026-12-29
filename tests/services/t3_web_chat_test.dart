import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/t3_web_chat.dart';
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
      mode == 'incomplete' ? '{}' : '{"text":"answer","done":true}',
      int.tryParse(mode) ?? 200,
      headers: {
        'content-type': [mode == 'html' ? 'text/html' : 'application/x-ndjson'],
      },
    );
  }
}

void main() {
  test('T3 imports require an exact nonempty session field', () {
    expect(hasT3SessionCookie('other=mock'), isFalse);
    expect(hasT3SessionCookie('other-convex-session-id=mock'), isFalse);
    expect(hasT3SessionCookie('convex-session-id=; other=x'), isFalse);
    expect(hasT3SessionCookie('other=x; convex-session-id=mock=='), isTrue);
  });

  for (final mode in [
    'ok',
    'cancel',
    'bad cookie',
    '401',
    '302',
    '500',
    'html',
    'incomplete',
  ]) {
    test('T3 $mode', () async {
      final token = CancelToken();
      final calls = <RequestOptions>[];
      final client = Dio()..httpClientAdapter = _Transport(mode, calls);
      addTearDown(client.close);
      final messages = [
        {'role': 'user', 'content': 'original'},
      ];
      final result = sendT3Web(
        client: client,
        token: token,
        cookie: () async => mode == 'bad cookie' ? 'bad' : 'session=mock',
        model: 'm',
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
            '401' || 'bad cookie' => isA<LlmConnectorAuthenticationRequired>(),
            _ => isA<StateError>(),
          }),
        );
      }
      if (mode == 'cancel' || mode == 'bad cookie') {
        expect(calls, isEmpty);
        return;
      }
      final req = calls.single;
      expect(req.uri.toString(), 'https://t3.chat/api/chat');
      expect(req.method, 'POST');
      expect(req.followRedirects, isFalse);
      expect(req.headers['Cookie'], 'session=mock');
      expect(req.data['messages'][0]['content'], 'original');
    });
  }
}
