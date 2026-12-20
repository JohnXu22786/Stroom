import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/poe_web_http.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';

void main() {
  for (final scenario in [
    'ok',
    'invalid cookie',
    'multiple',
    'cancel',
    '401',
    'thrown 401',
    'late cancel',
    'idle cancel',
    'idle cancel error',
    'redirect',
    'html',
    'oversized',
    'pending',
    'broken',
    'missing state',
    'denied',
  ]) {
    test('Poe website $scenario', () async {
      final client = Dio();
      addTearDown(() => client.close(force: true));
      final token = CancelToken();
      if (scenario == 'cancel') token.cancel();
      final idle = StreamController<Uint8List>(
        onListen: () => token.cancel(),
        onCancel: () async {
          if (scenario == 'idle cancel error') throw StateError('close failed');
        },
      );
      addTearDown(() {
        unawaited(idle.close());
      });
      final requests = <RequestOptions>[];
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (req, h) {
            requests.add(req);
            if (scenario == 'late cancel') token.cancel();
            if (scenario == 'thrown 401') {
              return h.reject(
                DioException(
                  requestOptions: req,
                  response: Response(requestOptions: req, statusCode: 401),
                ),
              );
            }
            final payload = switch (scenario) {
              'oversized' => 'x' * (8 * 1024 * 1024 + 1),
              'broken' => 'private',
              'pending' =>
                '{"data":{"chatWithBot":{"state":"pending","text":"partial"}}}',
              _ => '{"data":{"chatWithBot":{"state":"mock","text":"answer"}}}',
            };
            final code = switch (scenario) {
              '401' => 401,
              'redirect' => 302,
              _ => 200,
            };
            h.resolve(
              Response<ResponseBody>(
                requestOptions: req,
                statusCode: code,
                headers: Headers.fromMap({
                  'content-type': [
                    scenario == 'html'
                        ? 'text/html'
                        : 'application/json; charset=utf-8',
                  ],
                }),
                data: scenario.startsWith('idle cancel')
                    ? ResponseBody(idle.stream, code)
                    : ResponseBody.fromString(payload, code),
              ),
            );
          },
        ),
      );
      final result = sendPoeWeb(
        client: client,
        cookie: switch (scenario) {
          'invalid cookie' => 'sid=private',
          'multiple' => 'p-b=private; sid=x',
          _ => 'p-b=private',
        },
        bot: 'demo',
        grantedBots: scenario == 'denied' ? {} : {'demo'},
        messages: [
          {'role': 'user', 'content': 'hi'},
        ],
        completedState: scenario == 'missing state' ? '' : 'mock',
        token: token,
      );
      if (scenario == 'ok') {
        expect(await result, 'answer');
      } else {
        await expectLater(
          result.timeout(const Duration(seconds: 2)),
          throwsA(switch (scenario) {
            'cancel' ||
            'late cancel' ||
            'idle cancel' ||
            'idle cancel error' => isA<LlmConnectorRequestCancelled>(),
            'thrown 401' ||
            '401' ||
            'multiple' ||
            'invalid cookie' => isA<LlmConnectorAuthenticationRequired>(),
            _ => isA<StateError>().having(
              (e) => e.message,
              'message',
              isNot(contains('private')),
            ),
          }),
        );
      }
      if ([
        'invalid cookie',
        'multiple',
        'cancel',
        'missing state',
        'denied',
      ].contains(scenario)) {
        expect(requests, isEmpty);
        return;
      }
      if (scenario.startsWith('idle cancel')) expect(idle.hasListener, isFalse);
      final req = requests.single;
      expect(req.uri.toString(), 'https://www.poe.com/api/gql_POST');
      expect(req.method, 'POST');
      expect(req.followRedirects, isFalse);
      expect(req.headers['Cookie'], 'p-b=private');
      expect(req.data['variables'], {'bot': 'demo', 'query': 'hi'});
    });
  }
}
