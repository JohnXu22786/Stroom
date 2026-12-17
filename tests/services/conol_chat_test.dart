import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/conol_chat.dart';

void main() {
  for (final mode in [
    'ok',
    'unknown',
    'effort',
    'preset rejected',
    'model rejected',
    'effort rejected',
    'downgrade',
    'empty',
  ]) {
    test('Conol model selection $mode', () async {
      final calls = <RequestOptions>[];
      final client = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              calls.add(r);
              const headers = {
                'content-type': ['application/x-ndjson'],
              };
              final data = switch (calls.length) {
                1 => {
                  'agentServers': [
                    {
                      'capabilities': {
                        'defaultAgent': 'chosen',
                        'agents': [
                          {
                            'name': 'other',
                            'models': ['hidden'],
                          },
                          {
                            'name': 'chosen',
                            'models': [
                              if (mode != 'empty')
                                {
                                  'modelId': 'model',
                                  'efforts': ['low'],
                                },
                            ],
                          },
                        ],
                      },
                    },
                  ],
                },
                2 => {'sessionId': 's'},
                3 => {'ok': mode != 'preset rejected'},
                4 => {
                  'ok': mode != 'model rejected',
                  'modelDowngraded': mode == 'downgrade',
                },
                5 => {'ok': mode != 'effort rejected'},
                6 => {'ok': true},
                _ => ResponseBody.fromString(
                  '{"type":"assistant","text":"reply"}\n[DONE]\n',
                  200,
                  headers: headers,
                ),
              };
              h.resolve(
                Response(
                  requestOptions: r,
                  statusCode: 200,
                  data: data,
                  headers: Headers.fromMap(headers),
                ),
              );
            },
          ),
        );
      final response = sendConol(
        authorizedClient: client,
        prompt: 'hello',
        cancelToken: CancelToken(),
        model: mode == 'unknown' ? 'hidden' : 'model',
        effort: mode == 'effort' ? 'high' : 'low',
      ).single;
      if (mode == 'ok') {
        expect((await response).text, 'reply');
        expect(calls.skip(2).take(3).map((r) => r.data), [
          {'modelPreset': 'pro', 'hasImageHistory': false},
          {'agentModel': 'model', 'agentEffort': null},
          {'agentEffort': 'low'},
        ]);
        expect(
          calls
              .skip(2)
              .take(3)
              .every(
                (r) =>
                    r.uri.path == '/api/sessions/s/model' && r.method == 'POST',
              ),
          isTrue,
        );
      } else {
        await expectLater(response, throwsStateError);
        expect(
          calls,
          hasLength(switch (mode) {
            'preset rejected' => 3,
            'model rejected' || 'downgrade' => 4,
            'effort rejected' => 5,
            _ => 1,
          }),
        );
        expect(calls.any((r) => r.uri.path.endsWith('/messages')), isFalse);
      }
      expect(calls.first.uri.toString(), 'https://conol.ai/api/agent-servers');
      expect(calls.every((r) => !r.followRedirects), isTrue);
    });
  }
  for (final mode in ['ok', 'bad id', 'cancel', 'html', 'empty']) {
    test('Conol new session $mode', () async {
      final token = CancelToken();
      final calls = <RequestOptions>[];
      final client = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              calls.add(request);
              final headers = {
                'content-type': [
                  mode == 'html' ? 'text/html' : 'application/x-ndjson',
                ],
              };
              if (mode == 'cancel' && calls.length == 2) token.cancel();
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  headers: Headers.fromMap(headers),
                  data: switch (calls.length) {
                    1 => {
                      'sessionId': mode == 'bad id' ? '../private' : 'chat_1',
                    },
                    2 => {},
                    _ => ResponseBody.fromString(
                      '{"type":"assistant","text":"reply"}\n[DONE]\n',
                      200,
                      headers: headers,
                    ),
                  },
                ),
              );
            },
          ),
        );
      final response = sendConol(
        authorizedClient: client,
        prompt: mode == 'empty' ? ' ' : '你好',
        cancelToken: token,
      ).single;
      switch (mode) {
        case 'empty':
          await expectLater(response, throwsFormatException);
          expect(calls, isEmpty);
        case 'bad id':
          await expectLater(response, throwsStateError);
          expect(calls, hasLength(1));
        case 'cancel':
          await expectLater(response, throwsA(isA<DioException>()));
          expect(calls, hasLength(2));
        case 'html':
          await expectLater(response, throwsStateError);
        case 'ok':
          expect((await response).text, 'reply');
          expect(calls.map((r) => r.method), ['POST', 'POST', 'GET']);
          expect(
            calls.last.uri.toString(),
            'https://conol.ai/api/sessions/chat_1/messages?logDeltas=1',
          );
          expect(calls[1].data['messages'], [
            {'type': 'text', 'content': '你好'},
          ]);
      }
      for (final call in calls) {
        expect(call.followRedirects, isFalse);
        expect(call.cancelToken, same(token));
        expect(call.uri.origin, 'https://conol.ai');
      }
    });
  }
}
