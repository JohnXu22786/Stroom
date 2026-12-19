import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/dola_web_chat.dart';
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
      mode == 'incomplete' ? '{}' : 'data: {"content":{"content_block":[{"block_type":10040,"is_finish":true},{"content":{"text_block":{"text":"ok"}}}]}}\n\nevent: SSE_REPLY_END\ndata: {}\n\n',
      int.tryParse(mode) ?? 200,
      headers: {
        'content-type': [mode == 'html' ? 'text/html' : 'text/event-stream'],
      },
    );
  }
}

void main() {
  const cookie = 'sessionid=mock; ttwid=mock%3D; s_v_web_id=mock_fp';
  for (final mode in [
    'speed',
    'deep-think',
    '401',
    '403',
    '302',
    'html',
    'incomplete',
    'cancel',
    'missing',
  ]) {
    test('Dola $mode', () async {
      final calls = <RequestOptions>[];
      final client = Dio()..httpClientAdapter = _Transport(mode, calls);
      addTearDown(client.close);
      final token = CancelToken();
      var expired = false;
      final stream = sendDolaWeb(
        client: client,
        token: token,
        model: mode == 'deep-think' ? 'dola-deep-think' : 'dola-speed',
        deviceId: '123',
        query: 'question',
        onUnauthorized: () => expired = true,
        cookie: () async {
          if (mode == 'cancel') {
            token.cancel();
          }
          return mode == 'missing' ? 'sessionid=mock' : cookie;
        },
      );
      expect(calls, isEmpty);
      if (mode == 'speed' || mode == 'deep-think') {
        expect((await stream.single).text, 'ok');
      } else {
        await expectLater(
          stream.toList(),
          throwsA(switch (mode) {
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            '401' || 'missing' => isA<LlmConnectorAuthenticationRequired>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(expired, mode == '401');
      if (mode == 'cancel' || mode == 'missing') {
        expect(calls, isEmpty);
        return;
      }
      final req = calls.single;
      expect(req.uri.origin, 'https://www.dola.com');
      expect(req.uri.path, '/chat/completion');
      expect(req.method, 'POST');
      expect(req.followRedirects, isFalse);
      expect(req.headers['Cookie'], cookie);
      expect(req.uri.queryParameters['fp'], 'mock_fp');
      expect(req.uri.queryParameters['device_id'], '123');
      expect(
        req.data['option']['need_deep_think'],
        mode == 'deep-think' ? 3 : 0,
      );
    });
  }
  test('device ID is required once and stays outside the Cookie header', () {
    final session = dolaSession('device_id=123; $cookie');
    expect(session?.cookie, cookie);
    expect(session?.deviceId, '123');
    for (final suffix in ['', '; device_id=x', '; device_id=1; device_id=2']) {
      expect(dolaSession('$cookie$suffix'), isNull);
    }
  });
  test('reject duplicate and unrelated credentials', () {
    for (final suffix in ['; sessionid=new', '; other=secret', '\r\nx: a']) {
      expect(dolaFingerprint('$cookie$suffix'), isNull);
    }
  });
}
