import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/syntx_chat.dart';
import 'package:stroom/services/llm_connector_http_client.dart';

void main() {
  for (final mode in [
    'ok',
    'host',
    'path',
    'redirect',
    'rotate',
    'cancel',
    '401',
  ]) {
    test('Syntx $mode', () async {
      final token = CancelToken();
      final calls = <RequestOptions>[];
      var secret = 'mock';
      var clients = 0;
      Dio open() {
        clients++;
        return Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (r, h) {
                calls.add(r);
                expect(r.followRedirects, isFalse);
                if (r.method == 'GET') {
                  expect(r.headers.containsKey('Authorization'), isFalse);
                  expect(r.uri.toString(), 'https://sse.syntx.ai/stream/demo');
                  const headers = {
                    'content-type': ['text/event-stream'],
                  };
                  h.resolve(
                    Response<ResponseBody>(
                      requestOptions: r,
                      statusCode: 200,
                      headers: Headers.fromMap(headers),
                      data: ResponseBody.fromString(
                        'data: {"type":"content","content":"hi"}\n\ndata: [DONE]\n\n',
                        200,
                        headers: headers,
                      ),
                    ),
                  );
                  return;
                }
                expect(r.uri.origin, 'https://api.syntx.ai');
                expect(r.headers['Authorization'], 'Bearer mock');
                if (calls.length == 1) {
                  if (mode == 'rotate') secret = 'other';
                  if (mode == 'cancel') token.cancel();
                  h.resolve(
                    Response(
                      requestOptions: r,
                      statusCode: mode == '401'
                          ? 401
                          : mode == 'redirect'
                          ? 302
                          : 200,
                      data: {'uuid': 'chat'},
                    ),
                  );
                  return;
                }
                expect(r.data['chat_uuid'], 'chat');
                expect(r.data['model'], 'demo');
                expect(r.uri.queryParameters['ai_name'], 'text');
                h.resolve(
                  Response(
                    requestOptions: r,
                    statusCode: 200,
                    data: {
                      'stream_url': switch (mode) {
                        'host' => 'https://other.invalid/stream/demo',
                        'path' => 'https://sse.syntx.ai/stream/../admin',
                        _ => 'https://sse.syntx.ai/stream/demo',
                      },
                    },
                  ),
                );
              },
            ),
          );
      }

      final events = sendSyntx(
        openClient: open,
        credential: () async => secret,
        token: token,
        aiName: 'text',
        model: 'demo',
        prompt: 'hello',
      ).toList();
      if (mode == 'ok') {
        expect((await events).single.text, 'hi');
      } else {
        await expectLater(
          events,
          throwsA(switch (mode) {
            'rotate' || '401' => isA<LlmConnectorAuthenticationRequired>(),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(
        calls,
        hasLength(switch (mode) {
          'ok' => 3,
          'host' || 'path' => 2,
          _ => 1,
        }),
      );
      expect(clients, mode == 'ok' ? 2 : 1);
    });
  }
}
