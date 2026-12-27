import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_connector_http_client.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/zenmux_web_chat.dart';

void main() {
  for (final mode in [
    'ok',
    'missing',
    'duplicate',
    'model',
    'expired',
    'forbidden',
    'network',
    'disconnect',
    'error',
    'cancel',
  ]) {
    test('ZenMux web $mode', () async {
      final calls = <RequestOptions>[];
      final client = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (req, h) {
              calls.add(req);
              if (mode == 'expired' || mode == 'network' || mode == 'forbidden') {
                return h.reject(
                  DioException(
                    requestOptions: req,
                    message: req.uri.toString(),
                    response: mode != 'network'
                        ? Response(requestOptions: req, statusCode: mode == 'forbidden' ? 403 : 401)
                        : null,
                  ),
                );
              }
              const headers = {
                'content-type': ['text/event-stream'],
              };
              final frames = [
                'data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"why"}}',
                'data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"ok"}}',
                if (mode == 'error')
                  'data: {"type":"error","message":"private"}',
                if (mode != 'disconnect') 'data: {"type":"message_stop"}',
              ];
              h.resolve(
                Response(
                  requestOptions: req,
                  statusCode: 200,
                  headers: Headers.fromMap(headers),
                  data: ResponseBody.fromString(
                    frames.join('\n\n'),
                    200,
                    headers: headers,
                  ),
                ),
              );
            },
          ),
        );
      final token = CancelToken();
      if (mode == 'cancel') token.cancel();
      final result = sendZenMuxWeb(
        client: client,
        cookie: switch (mode) {
          'missing' => 'otherctoken=x',
          'duplicate' => 'ctoken=x; ctoken=y',
          _ => 'session=mock; ctoken=private=a&b',
        },
        eligibleModels: {'test'},
        model: mode == 'model' ? 'other' : 'test',
        prompt: 'hi',
        cancelToken: token,
      ).toList();
      switch (mode) {
        case 'missing' || 'duplicate' || 'model':
          await expectLater(
            result,
            throwsA(isA<LlmAccountConnectorException>()),
          );
          expect(calls, isEmpty);
        case 'expired':
          await expectLater(
            result,
            throwsA(isA<LlmConnectorAuthenticationRequired>()),
          );
        case 'cancel':
          await expectLater(result, throwsA(isA<DioException>()));
          expect(calls, isEmpty);
        case 'ok':
          final events = await result;
          expect(events.map((e) => (e.text, e.isReasoning)), [
            ('why', true),
            ('ok', false),
          ]);
          final req = calls.single;
          expect(req.uri.origin, 'https://zenmux.ai');
          expect(req.uri.queryParameters, {'ctoken': 'private=a&b'});
          expect(req.followRedirects, isFalse);
          expect(req.headers['x-zenmux-apikey-source'], 'subscription');
          expect(req.data['model'], 'test');
        default:
          await expectLater(
            result,
            throwsA(
              isA<StateError>().having(
                (e) => e.toString(),
                'message',
                isNot(contains('private')),
              ),
            ),
          );
      }
    });
  }
}
