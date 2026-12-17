import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/inner_ai_chat.dart';

void main() {
  for (final scenario in [
    'ok',
    'paid',
    'hidden',
    'duplicate',
    'disabled',
    'identity',
    'rotate',
    'html',
    'removed',
    'cancel',
  ]) {
    test('Inner.ai $scenario', () async {
      final calls = <RequestOptions>[];
      final token = CancelToken();
      var secret = 'mock';
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              calls.add(r);
              expect(r.followRedirects, isFalse);
              expect(r.headers['Cookie'], 'token=mock');
              expect(r.headers['USER-TOKEN'], 'mock');
              if (calls.length == 1) {
                expect(
                  r.uri.toString(),
                  'https://platformapi.innerai.com/api/v1/users/profile',
                );
                expect(r.headers.containsKey('USER-EMAIL'), isFalse);
                h.resolve(
                  Response(
                    requestOptions: r,
                    statusCode: 200,
                    data: {
                      'user': {'email': 'a@example.invalid'},
                      if (scenario == 'identity')
                        'email': 'other@example.invalid',
                    },
                  ),
                );
                return;
              }
              expect(r.headers['USER-EMAIL'], 'a@example.invalid');
              if (calls.length == 2) {
                expect(
                  r.uri.toString(),
                  'https://platformapi.innerai.com/api/v1/ai_models',
                );
                final model = {
                  'id': 'unique',
                  'llm_model': 'demo',
                  'enable': scenario != 'disabled',
                  'visible': scenario != 'hidden',
                  'pro_only': scenario == 'paid',
                  'ai_model_categories': [
                    {'unique_identifier': 'text'},
                  ],
                };
                if (scenario == 'rotate') secret = 'new';
                h.resolve(
                  Response(
                    requestOptions: r,
                    statusCode: 200,
                    data: {
                      'ai_models': [
                        model,
                        if (scenario == 'duplicate') model,
                        {...model, 'llm_model': 'other', 'id': 'extra'},
                      ],
                    },
                  ),
                );
                return;
              }
              expect(r.uri.toString(), 'https://chatapi.innerai.com/chat');
              expect(r.data['ai_model'], {'id': 'unique', 'llm_model': 'demo'});
              expect(r.data['temporary'], true);
              final headers = {
                'content-type': [
                  scenario == 'html' ? 'text/html' : 'text/event-stream',
                ],
              };
              h.resolve(
                Response<ResponseBody>(
                  requestOptions: r,
                  statusCode: 200,
                  headers: Headers.fromMap(headers),
                  data: ResponseBody.fromString(
                    'data: {"type":"text","item":"hi"}\n\ndata: {"type":"end_stream","item":"end"}\n\n',
                    200,
                    headers: headers,
                  ),
                ),
              );
            },
          ),
        );
      if (scenario == 'cancel') token.cancel();
      final client = InnerAiChat(dio, token, () async => secret);
      final events = client
          .send(scenario == 'removed' ? 'missing' : 'demo', 'hello')
          .toList();
      if (scenario == 'ok') {
        expect((await events).single.text, 'hi');
      } else {
        await expectLater(events, throwsStateError);
      }
      expect(
        calls,
        hasLength(switch (scenario) {
          'cancel' => 0,
          'identity' => 1,
          'ok' || 'html' => 3,
          _ => 2,
        }),
      );
    });
  }
}
