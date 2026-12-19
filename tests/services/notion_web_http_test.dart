import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/notion_web_http.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';

void main() {
  const space = '00000000-0000-4000-8000-000000000001';
  const user = '00000000-0000-4000-8000-000000000002';
  for (final scenario in [
    'ok',
    '401',
    '307',
    '500',
    'cancel',
    'invalid',
    'partial',
  ]) {
    test('single Notion request $scenario', () async {
      final dio = Dio();
      final token = CancelToken();
      var calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) {
            calls++;
            expect(
              r.uri.toString(),
              'https://app.notion.com/api/v3/runInferenceTranscript',
            );
            expect(r.followRedirects, false);
            expect(r.headers['Cookie'], 'token_v2=mock');
            expect(r.headers['x-notion-space-id'], space);
            expect(r.headers['x-notion-active-user-header'], user);
            final record = {
              'recordMap': {
                'thread_message': {
                  'm1': {
                    'value': {
                      'value': {
                        'step': {'type': 'markdown-chat', 'value': 'reply'},
                      },
                    },
                  },
                },
              },
            };
            h.resolve(
              Response<ResponseBody>(
                requestOptions: r,
                statusCode: int.tryParse(scenario) ?? 200,
                data: ResponseBody.fromString(
                  scenario == 'partial' ? 'private' : jsonEncode(record),
                  200,
                ),
              ),
            );
          },
        ),
      );
      if (scenario == 'cancel') token.cancel();
      final result = sendFreshNotionThread(
        client: dio,
        cookie: scenario == 'invalid'
            ? 'token_v2=mock; extra=x'
            : 'token_v2=mock',
        spaceId: space,
        userId: user,
        model: 'mock',
        grantedModels: {'mock'},
        text: 'hello',
        token: token,
      );
      if (scenario == 'ok') {
        expect(await result, 'reply');
      } else {
        await expectLater(
          result,
          throwsA(switch (scenario) {
            '401' || 'invalid' => isA<LlmConnectorAuthenticationRequired>(),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(calls, scenario == 'invalid' || scenario == 'cancel' ? 0 : 1);
      dio.close();
    });
  }
}
