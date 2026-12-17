import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/yuanbao_chat.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';

void main() {
  const models = {
    'deepseek-v3': 'deep_seek_v3',
    'deepseek-r1': 'deep_seek',
    'hunyuan': 'hunyuan_gpt_175B_0404',
    'hunyuan-t1': 'hunyuan_t1',
  };
  for (final name in [
    ...models.keys,
    for (final key in models.keys) '$key-search',
    'unknown',
    'cancel',
    'malformed',
    'html',
  ]) {
    test('Yuanbao $name', () async {
      final token = CancelToken();
      final calls = <RequestOptions>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              calls.add(r);
              if (calls.length == 1) {
                h.resolve(
                  Response(
                    requestOptions: r,
                    statusCode: 200,
                    data: {'id': name == 'malformed' ? '../bad' : 'owned'},
                  ),
                );
                return;
              }
              final headers = {
                'content-type': [
                  name == 'html' ? 'text/html' : 'text/event-stream',
                ],
              };
              h.resolve(
                Response<ResponseBody>(
                  requestOptions: r,
                  statusCode: 200,
                  headers: Headers.fromMap(headers),
                  data: ResponseBody.fromString(
                    'data: {"type":"text","msg":"ok","stopReason":"stop"}\n\n',
                    200,
                    headers: headers,
                  ),
                ),
              );
            },
          ),
        );
      final result = sendYuanbao(
        client: dio,
        headers: () async {
          if (name == 'cancel' && calls.isNotEmpty) token.cancel();
          return {'Cookie': 'sid=mock'};
        },
        model: ['cancel', 'malformed', 'html'].contains(name)
            ? 'hunyuan'
            : name,
        prompt: 'hello',
        token: token,
      ).toList();
      if (name == 'unknown') {
        await expectLater(result, throwsFormatException);
        expect(calls, isEmpty);
        return;
      }
      if (name == 'cancel' || name == 'malformed' || name == 'html') {
        await expectLater(
          result,
          name == 'cancel'
              ? throwsA(isA<LlmConnectorRequestCancelled>())
              : throwsStateError,
        );
        expect(calls, hasLength(name == 'html' ? 2 : 1));
        return;
      }
      expect((await result).single.text, 'ok');
      expect(calls, hasLength(2));
      expect(calls.first.data, {'agentId': 'naQivTmsDa'});
      for (final r in calls) {
        expect(r.followRedirects, isFalse);
        expect(r.headers['Cookie'], 'sid=mock');
        expect(r.uri.origin, 'https://yuanbao.tencent.com');
      }
      expect(calls.last.uri.path, '/api/chat/owned');
      final body = calls.last.data;
      expect(body['chatModelId'], models[name.replaceFirst('-search', '')]);
      expect(
        body['supportFunctions'],
        name.endsWith('-search') ? ['supportInternetSearch'] : null,
      );
      expect(body['prompt'], 'hello');
    });
  }
}
