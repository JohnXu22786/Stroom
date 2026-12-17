import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';
import 'package:stroom/services/twinmind_catalog.dart';

void main() {
  for (final mode in [
    'ok',
    'empty',
    'rotate',
    'cancel',
    'redirect',
    '401',
    'intercepted',
    '503',
  ]) {
    test('TwinMind catalog $mode', () async {
      final token = CancelToken();
      var secret = 'mock';
      final calls = <RequestOptions>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              calls.add(r);
              if (mode == 'rotate') secret = 'renewed';
              if (mode == 'cancel') token.cancel();
              final response = Response(
                requestOptions: r,
                statusCode: switch (mode) {
                  'redirect' => 302,
                  '401' || 'intercepted' => 401,
                  '503' => 503,
                  _ => 200,
                },
                data: mode == 'empty'
                    ? {}
                    : {
                        'providers': [
                          {
                            'models': [
                              {'name': 'one', 'display_name': ' One '},
                              {'id': 'auto'},
                              {'id': 'disabled'},
                              {'id': 'disabled', 'enabled': false},
                              {'id': 'disabled'},
                              {'name': 'one'},
                            ],
                          },
                        ],
                        'default_model': {'id': 'two'},
                      },
              );
              if (mode == 'intercepted') {
                return h.reject(
                  DioException(requestOptions: r, response: response),
                );
              }
              h.resolve(response);
            },
          ),
        );
      addTearDown(dio.close);
      final result = listTwinMindModels(dio, token, () async => secret);
      if (mode == 'ok') {
        expect(await result, {'one': 'One', 'two': 'two'});
      } else {
        await expectLater(
          result,
          throwsA(switch (mode) {
            '401' ||
            'intercepted' ||
            'rotate' => isA<LlmConnectorAuthenticationRequired>(),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(
        calls.single.uri.toString(),
        'https://api.twinmind.com/api/v3/chat/models',
      );
      expect(calls.single.headers['Authorization'], 'Bearer mock');
      expect(calls.single.followRedirects, isFalse);
    });
  }
}
