import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/grok_web_chat.dart';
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
      mode == 'incomplete'
          ? '{}'
          : '{"result":{"response":{"modelResponse":{"message":"ok"}}}}',
      int.tryParse(mode) ?? 200,
      headers: {
        'content-type': [mode == 'html' ? 'text/html' : 'application/x-ndjson'],
      },
    );
  }
}

void main() {
  for (final mode in [
    'fast',
    'expert',
    'heavy',
    'cancel',
    'cookie',
    '401',
    '403',
    '302',
    'html',
    'incomplete',
  ]) {
    test('Grok web $mode', () async {
      final calls = <RequestOptions>[];
      final client = Dio()..httpClientAdapter = _Transport(mode, calls);
      addTearDown(client.close);
      final token = CancelToken();
      const session = 'sso=mock; sso-rw=pair';
      var denied = false;
      final pending = sendGrokWeb(
        client: client,
        token: token,
        model: grokModes.contains(mode) ? mode : 'fast',
        query: '问',
        onUnauthorized: () => denied = true,
        cookie: () async {
          if (mode == 'cancel') {
            token.cancel();
          }
          return mode == 'cookie' ? '$session; extra=bad' : session;
        },
      ).toList();
      if (grokModes.contains(mode)) {
        expect((await pending).single.text, 'ok');
      } else {
        await expectLater(
          pending,
          throwsA(switch (mode) {
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            '401' || 'cookie' => isA<LlmConnectorAuthenticationRequired>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(denied, mode == '401');
      if (mode == 'cancel' || mode == 'cookie') {
        expect(calls, isEmpty);
        return;
      }
      final req = calls.single;
      expect(
        req.uri.toString(),
        'https://grok.com/rest/app-chat/conversations/new',
      );
      expect(req.method, 'POST');
      expect(req.followRedirects, isFalse);
      expect(req.headers['Cookie'], session);
      expect(req.data['message'], '问');
      expect(req.data['modeId'], grokModes.contains(mode) ? mode : 'fast');
      expect(req.data['temporary'], isTrue);
      expect(req.data['disableMemory'], isTrue);
      expect(req.data['disableSearch'], isTrue);
    });
  }
  test('Grok rejects aliases', () {
    final client = Dio();
    addTearDown(client.close);
    expect(
      () => sendGrokWeb(
        client: client,
        token: CancelToken(),
        cookie: () async => fail('unexpected'),
        model: 'grok-4',
        query: 'x',
      ),
      throwsFormatException,
    );
  });
}
