import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';
import 'package:stroom/services/twinmind_chat.dart';

void main() {
  for (final scenario in [
    'ok',
    'removed',
    'rotate',
    'cancel',
    '401',
    'redirect',
    'html',
    'truncated',
  ]) {
    test('TwinMind private turn $scenario', () async {
      final calls = <RequestOptions>[];
      var secret = 'mock';
      final token = CancelToken();
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              calls.add(r);
              if (r.method == 'GET') {
                if (scenario == 'rotate') secret = 'next';
                if (scenario == 'cancel') token.cancel();
                return h.resolve(
                  Response(
                    requestOptions: r,
                    statusCode: 200,
                    data: {
                      'default_model': {
                        'id': scenario == 'removed' ? 'other' : 'selected',
                      },
                    },
                  ),
                );
              }
              final type = scenario == 'html'
                  ? 'text/html'
                  : 'text/event-stream';
              final code = switch (scenario) {
                '401' => 401,
                'redirect' => 302,
                _ => 200,
              };
              final data =
                  'data: {"type":"text_delta","content":"hello"}\n\n${scenario == 'truncated' ? '' : 'data: [DONE]\n\n'}';
              h.resolve(
                Response<ResponseBody>(
                  requestOptions: r,
                  statusCode: code,
                  headers: Headers.fromMap({
                    'content-type': [type],
                  }),
                  data: ResponseBody.fromString(data, code),
                ),
              );
            },
          ),
        );
      addTearDown(dio.close);
      final result = sendTwinMind(
        client: dio,
        token: token,
        credential: () async => secret,
        model: 'selected',
        prompt: 'question',
      ).map((e) => e.text).join();
      if (scenario == 'ok') {
        expect(await result, 'hello');
      } else {
        await expectLater(
          result,
          throwsA(switch (scenario) {
            '401' || 'rotate' => isA<LlmConnectorAuthenticationRequired>(),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(
        calls.first.uri.toString(),
        'https://api.twinmind.com/api/v3/chat/models',
      );
      for (final call in calls) {
        expect(call.followRedirects, isFalse);
        expect(call.headers['Authorization'], 'Bearer mock');
      }
      if (const {'removed', 'rotate', 'cancel'}.contains(scenario)) {
        expect(calls, hasLength(1));
        return;
      }
      expect(calls, hasLength(2));
      final chat = calls.last;
      expect(chat.uri.toString(), 'https://api2.twinmind.com/api/v3/chat');
      expect(chat.data['model'], {'model_name': 'selected'});
      expect(chat.data['query'], 'question');
      expect(chat.data['mode'], 'private');
      expect(chat.data['capabilities'], {
        'allow_web_search': false,
        'allow_notes_access': false,
      });
    });
  }
}
