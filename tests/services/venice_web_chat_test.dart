import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/venice_web_chat.dart';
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
      mode == 'html'
          ? '<html>login</html>'
          : mode == 'incomplete'
          ? '{}'
          : '{"kind":"content","content":"ok"}',
      int.tryParse(mode) ?? 200,
      headers: {
        'content-type': [
          mode == 'html' || mode == 'web'
              ? 'text/html'
              : 'application/x-ndjson',
        ],
      },
    );
  }
}

void main() {
  for (final mode in [
    'web',
    'json',
    'expired',
    'cancel',
    'cookie',
    '401',
    '403',
    '302',
    'html',
    'incomplete',
  ]) {
    test('Venice web $mode', () async {
      final calls = <RequestOptions>[];
      final client = Dio()..httpClientAdapter = _Transport(mode, calls);
      addTearDown(client.close);
      final token = CancelToken();
      final payload = base64Url
          .encode(
            utf8.encode(
              jsonEncode({
                'sub': 'user_mock',
                'exp': mode == 'expired' ? 1 : 4102444800,
              }),
            ),
          )
          .replaceAll('=', '');
      final session = 'mock.$payload.fake';
      var denied = false;
      final pending = sendVeniceWeb(
        client: client,
        token: token,
        model: 'mock',
        grantedModels: {'mock'},
        messages: [
          {'role': 'user', 'content': '问'},
        ],
        onUnauthorized: () => denied = true,
        credential: () async {
          if (mode == 'cancel') {
            token.cancel();
          }
          return mode == 'cookie' ? '$session; extra=bad' : session;
        },
      ).toList();
      if (mode == 'web' || mode == 'json') {
        expect((await pending).single.text, 'ok');
      } else {
        await expectLater(
          pending,
          throwsA(switch (mode) {
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            '401' ||
            'expired' ||
            'cookie' => isA<LlmConnectorAuthenticationRequired>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(denied, mode == '401');
      if (mode == 'cancel' || mode == 'expired' || mode == 'cookie') {
        expect(calls, isEmpty);
        return;
      }
      final req = calls.single;
      expect(
        req.uri.toString(),
        'https://outerface.venice.ai/api/inference/chat',
      );
      expect(req.method, 'POST');
      expect(req.followRedirects, isFalse);
      expect(req.headers['Cookie'], isNull);
      expect(req.headers['Authorization'], 'Bearer $session');
      expect(req.data['userId'], 'user_mock');
      expect(req.data['modelId'], 'mock');
      expect(req.data['prompt'].single['content'], '问');
      expect(req.data['webEnabled'], false);
    });
  }
  test('Venice rejects aliases', () {
    final client = Dio();
    addTearDown(client.close);
    expect(
      () => sendVeniceWeb(
        client: client,
        token: CancelToken(),
        credential: () async => fail('unexpected'),
        model: 'unknown',
        grantedModels: {'mock'},
        messages: [
          {'role': 'user', 'content': 'x'},
        ],
      ),
      throwsFormatException,
    );
  });
}
