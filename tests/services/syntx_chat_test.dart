import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/syntx_chat.dart';
import 'package:stroom/services/llm_connector_http_client.dart';

class _Reader implements HttpClientAdapter {
  _Reader(this.calls);
  final List<RequestOptions> calls;
  @override
  Future<ResponseBody> fetch(
    RequestOptions r,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    calls.add(r);
    expect(r.uri.toString(), 'https://sse.syntx.ai/stream/demo');
    expect(r.followRedirects, isFalse);
    expect(r.headers.containsKey('Authorization'), isFalse);
    expect(r.headers.containsKey('Cookie'), isFalse);
    return ResponseBody.fromString(
      'data: {"type":"content","content":"hi"}\n\ndata: [DONE]\n\n',
      200,
      headers: {
        'content-type': ['text/event-stream'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  for (final rotate in [true, false]) {
    test(
      'Syntx discovery filters ambiguous models and checks rotation $rotate',
      () async {
        var secret = 'mock';
        final dio = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (r, h) {
                if (rotate) secret = 'new';
                const row = {'id': 'one', 'ai_name': 'text'};
                h.resolve(
                  Response(
                    requestOptions: r,
                    statusCode: 200,
                    data: [
                      row,
                      row,
                      {...row, 'id': 'two', 'label': ' Two '},
                      {...row, 'id': 'three'},
                      {...row, 'id': 'four', 'enabled': 'false'},
                    ],
                  ),
                );
              },
            ),
          );
        addTearDown(dio.close);
        final result = listSyntxModels(dio, CancelToken(), () async => secret);
        if (rotate) {
          await expectLater(
            result,
            throwsA(isA<LlmConnectorAuthenticationRequired>()),
          );
        } else {
          expect(await result, {
            'two': (label: 'Two', aiName: 'text'),
            'three': (label: 'three', aiName: 'text'),
          });
        }
      },
    );
  }
  for (final mode in [
    'ok',
    'duplicate',
    'missing',
    'removed',
    'disabled',
    'host',
    'path',
    'redirect',
    'rotate',
    'cancel',
    '401',
    'catalog-denied',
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
                if (r.uri.path == '/api/v1/llm/models') {
                  expect(r.headers['Authorization'], 'Bearer mock');
                  expect(r.uri.queryParameters['enabled_only'], 'true');
                  if (mode == 'catalog-denied') {
                    return h.reject(DioException(requestOptions: r,
                        response: Response(requestOptions: r, statusCode: 401)));
                  }
                  final row = {
                    'id': mode == 'removed' ? 'other' : 'demo',
                    if (mode != 'missing') 'ai_name': 'text',
                    'enabled': mode != 'disabled',
                  };
                  h.resolve(
                    Response(
                      requestOptions: r,
                      statusCode: 200,
                      data: {
                        'models': [row, if (mode == 'duplicate') row],
                      },
                    ),
                  );
                  return;
                }
                expect(r.uri.origin, 'https://api.syntx.ai');
                expect(r.headers['Authorization'], 'Bearer mock');
                if (calls.length == 2) {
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
        openStreamTransport: () => _Reader(calls),
        credential: () async => secret,
        token: token,
        model: 'demo',
        prompt: 'hello',
      ).toList();
      if (mode == 'ok') {
        expect((await events).single.text, 'hi');
      } else {
        await expectLater(
          events,
          throwsA(switch (mode) {
            'rotate' || '401' || 'catalog-denied' => isA<LlmConnectorAuthenticationRequired>(),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(
        calls,
        hasLength(switch (mode) {
          'ok' => 4,
          'host' || 'path' => 3,
          'rotate' || '401' || 'redirect' || 'cancel' => 2,
          _ => 1,
        }),
      );
      expect(clients, 1);
    });
  }
}
