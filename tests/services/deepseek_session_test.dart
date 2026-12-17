import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/deepseek_chat_request.dart';

void main() {
  for (final scenario in [
    'invalid input',
    'rejected',
    'missing',
    'cancelled',
  ]) {
    test('DeepSeek skips completion after $scenario', () async {
      final client = Dio();
      final token = CancelToken();
      final paths = <String>[];
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            paths.add(request.uri.path);
            if (scenario == 'cancelled') token.cancel();
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: {
                  'code': 0,
                  'data': {
                    'biz_code': scenario == 'rejected' ? 1 : 0,
                    'biz_data': {
                      'chat_session': {
                        'id': scenario == 'missing' ? ' ' : 'fresh',
                      },
                    },
                  },
                },
              ),
            );
          },
        ),
      );
      await expectLater(
        DeepSeekChatRequest.send(
          authorizedClient: client,
          body: {
            'messages': [
              {
                'role': 'user',
                'content': scenario == 'invalid input' ? '' : 'hello',
              },
            ],
          },
          mode: DeepSeekChatMode.standard,
          cancelToken: token,
        ),
        throwsA(
          scenario == 'cancelled'
              ? isA<DioException>().having(
                  CancelToken.isCancel,
                  'cancelled',
                  true,
                )
              : isA<FormatException>(),
        ),
      );
      expect(
        paths,
        scenario == 'invalid input' ? [] : ['/api/v0/chat_session/create'],
      );
    });
  }
}
