import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';
import 'package:stroom/services/m365_graph_http.dart';

void main() {
  const id = '00000000-0000-0000-0000-000000000001';
  for (final scenario in [
    'success',
    'redirect',
    'expired',
    'forbidden',
    'limited',
    'json',
    'invalid',
    'cancel',
    'bad turn',
    'blank',
    'timezone',
    'truncated',
  ]) {
    test('Graph HTTP $scenario', () async {
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      final token = CancelToken();
      if (scenario == 'cancel') token.cancel();
      final sent = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            sent.add(options);
            final code = switch (scenario) {
              'redirect' => 307,
              'expired' => 401,
              'forbidden' => 403,
              'limited' => 429,
              _ => 200,
            };
            final headers = {
              'content-type': [
                scenario == 'json'
                    ? 'application/json'
                    : 'text/event-stream; charset=utf-8',
              ],
            };
            final event = jsonEncode({
              'id': id,
              'state': 'active',
              'turnCount': 1,
              'messages': [
                for (final text in ['question', 'answer'])
                  {
                    'id': text,
                    'text': text,
                    '@odata.type':
                        '#microsoft.graph.copilotConversationResponseMessage',
                  },
              ],
            });
            handler.resolve(
              Response<ResponseBody>(
                requestOptions: options,
                statusCode: code,
                headers: Headers.fromMap(headers),
                data: ResponseBody.fromString(
                  scenario == 'truncated'
                      ? 'data: private-demo'
                      : 'data: $event\n\n',
                  code,
                  headers: headers,
                ),
              ),
            );
          },
        ),
      );
      final result = sendM365GraphTurn(
        dio,
        conversationId: scenario == 'invalid' ? '../' : id,
        expectedTurn: scenario == 'bad turn' ? 0 : 1,
        prompt: scenario == 'blank' ? ' ' : 'question',
        timeZone: scenario == 'timezone' ? '' : 'Asia/Taipei',
        token: token,
      );
      if (scenario == 'success') {
        expect(await result, 'answer');
      } else {
        await expectLater(
          result,
          throwsA(switch (scenario) {
            'expired' => isA<LlmConnectorAuthenticationRequired>(),
            'forbidden' => equals(GraphTurnFailure.forbidden),
            'limited' => equals(GraphTurnFailure.rateLimited),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            'invalid' ||
            'bad turn' ||
            'blank' ||
            'timezone' => isA<ArgumentError>(),
            _ => isA<StateError>().having(
              (e) => e.message,
              'message',
              isNot(contains('private-demo')),
            ),
          }),
        );
      }
      if ([
        'invalid',
        'bad turn',
        'blank',
        'timezone',
        'cancel',
      ].contains(scenario)) {
        expect(sent, isEmpty);
        return;
      }
      final request = sent.single;
      expect(
        request.uri.toString(),
        'https://graph.microsoft.com/beta/copilot/conversations/$id/chatOverStream',
      );
      expect(request.followRedirects, isFalse);
      expect(request.method, 'POST');
      expect(request.headers['Accept'], 'text/event-stream');
      expect(request.data, {
        'message': {'text': 'question'},
        'locationHint': {'timeZone': 'Asia/Taipei'},
      });
    });
  }
}
