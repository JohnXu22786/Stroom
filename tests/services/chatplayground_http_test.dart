import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/chatplayground_http.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';

void main() {
  for (final mode in [
    'azure',
    'lmsys',
    'removed',
    'duplicate',
    'rotate',
    'cancel',
    '401',
    'redirect',
    'html',
    'mismatch',
    'disabled',
    'premium',
    'unknown',
    'malformed',
  ]) {
    test('ChatPlayground $mode', () async {
      final endpoint = mode == 'lmsys'
          ? ChatPlaygroundEndpoint.lmsys
          : ChatPlaygroundEndpoint.azure;
      final calls = <RequestOptions>[];
      final token = CancelToken();
      var secret = 'mock';
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              calls.add(r);
              if (r.method == 'GET') {
                if (mode == 'cancel') token.cancel();
                if (mode == 'rotate') secret = 'next';
                final row = {
                  'botId': 'bot',
                  'group': 'chat',
                  'modelName': 'm',
                  if (mode != 'unknown')
                    'active': mode == 'malformed'
                        ? 'false'
                        : mode != 'disabled',
                  if (mode != 'unknown') 'premiumOnly': mode == 'premium',
                  if (mode != 'unknown')
                    'endpoint': mode == 'mismatch' ? 'other' : endpoint.name,
                };
                return h.resolve(
                  Response(
                    requestOptions: r,
                    statusCode: 200,
                    data: {
                      'models': [
                        if (mode != 'removed') row,
                        if (mode == 'duplicate') row,
                      ],
                    },
                  ),
                );
              }
              final code = switch (mode) {
                '401' => 401,
                'redirect' => 302,
                _ => 200,
              };
              h.resolve(
                Response<ResponseBody>(
                  requestOptions: r,
                  statusCode: code,
                  headers: Headers.fromMap({
                    'content-type': [
                      mode == 'html' ? 'text/html' : 'text/plain',
                    ],
                  }),
                  data: ResponseBody.fromString('reply', code),
                ),
              );
            },
          ),
        );
      addTearDown(dio.close);
      final result = sendChatPlayground(
        client: dio,
        token: token,
        credential: () async => secret,
        endpoint: endpoint,
        botId: 'bot',
        model: 'm',
        messages: [
          {'role': 'user', 'content': 'hello'},
        ],
      );
      if (mode == endpoint.name || mode == 'unknown') {
        expect(await result, 'reply');
      } else {
        await expectLater(
          result,
          throwsA(switch (mode) {
            'rotate' || '401' => isA<LlmConnectorAuthenticationRequired>(),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(calls.first.uri.path, '/api/models');
      for (final r in calls) {
        expect(r.uri.origin, 'https://app.chatplayground.ai');
        expect(r.followRedirects, isFalse);
        expect(r.headers['Authorization'], 'Bearer mock');
      }
      if (const {
        'removed',
        'duplicate',
        'rotate',
        'cancel',
        'mismatch',
        'disabled',
        'premium',
        'malformed',
      }.contains(mode)) {
        expect(calls, hasLength(1));
      } else {
        expect(calls, hasLength(2));
        expect(calls.last.uri.path, '/api/chat/${endpoint.name}');
        expect(calls.last.data['noSave'], true);
      }
    });
  }
}
