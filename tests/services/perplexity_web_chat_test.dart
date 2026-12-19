import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/perplexity_web_chat.dart';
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
      mode == 'incomplete' ? '{}' : 'data: {"blocks":[{"intended_usage":"ask_text","markdown_block":{"answer":"reply"}}]}\n\nevent: end_of_stream\n\n',
      int.tryParse(mode) ?? 200,
      headers: {
        'content-type': [mode == 'html' ? 'text/html' : 'text/event-stream'],
      },
    );
  }
}

void main() {
  test('requires exact session names and contiguous unique chunks', () {
    const n = '__Secure-next-auth.session-token';
    expect(validPerplexityCookie('$n.1=b; $n.0=a'), isTrue);
    for (final bad in [
      '__Secure-next-authXsession-token=x',
      '$n.0=a',
      '$n.0=a;$n.2=b',
      '$n.0=a;$n.0=b',
      '$n=x;$n.1=b',
      '$n.0=a;$n.1=',
      '$n.00=a;$n.1=b',
    ]) {
      expect(validPerplexityCookie(bad), isFalse);
    }
  });
  for (final mode in [
    'pplx-auto',
    'pplx-sonar',
    'cancel',
    'cookie',
    '401',
    '302',
    '500',
    'html',
    'incomplete',
  ]) {
    test('Perplexity web $mode', () async {
      final calls = <RequestOptions>[];
      final client = Dio()..httpClientAdapter = _Transport(mode, calls);
      addTearDown(client.close);
      final token = CancelToken();
      const session = '__Secure-next-auth.session-token=mock';
      final pending = sendPerplexityWeb(
        client: client,
        token: token,
        model: mode == 'pplx-auto' ? mode : 'pplx-sonar',
        query: '问',
        cookie: () async {
          if (mode == 'cancel') {
            token.cancel();
          }
          return mode == 'cookie' ? '$session; extra=bad' : session;
        },
      ).toList();
      if (mode.startsWith('pplx-')) {
        expect((await pending).single.text, 'reply');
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
      if (mode == 'cancel' || mode == 'cookie') {
        expect(calls, isEmpty);
        return;
      }
      final req = calls.single;
      expect(
        req.uri.toString(),
        'https://www.perplexity.ai/rest/sse/perplexity_ask',
      );
      expect(req.method, 'POST');
      expect(req.followRedirects, isFalse);
      expect(req.headers['Cookie'], session);
      expect(req.data['query_str'], '问');
      final p = req.data['params'] as Map;
      expect(p['model_preference'], mode == 'pplx-auto' ? 'pplx_pro' : 'turbo');
      expect(p['frontend_uuid'], req.headers['x-request-id']);
      expect(p['is_incognito'], isTrue);
      expect(p['sources'], ['web']);
      expect(p.containsKey('last_backend_uuid'), isFalse);
    });
  }
  test('Perplexity rejects unknown models', () {
    final client = Dio();
    addTearDown(client.close);
    expect(
      () => sendPerplexityWeb(
        client: client,
        token: CancelToken(),
        cookie: () async => fail('unexpected'),
        model: 'other',
        query: 'x',
      ),
      throwsFormatException,
    );
  });
}
