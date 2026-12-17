import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/deepseek_chat_request.dart';
import 'package:stroom/services/deepseek_personal_adapter.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/llm_connector_http_client.dart';

class _Grant extends Fake implements PersonalInferenceAdapter {}

class _Adapter extends _Grant with DeepSeekPersonalAdapter {
  final client = Dio();
  @override
  String get provider => 'deepseek';
  @override
  Dio openDeepSeekClient(String credential, CancelToken? cancelToken) => client;
  @override
  Map<String, DeepSeekChatMode> deepSeekModesFor(String credential) => {
    'model': DeepSeekChatMode.standard,
  };
}

class _BrokenAdapter extends _Adapter {
  @override
  Dio openDeepSeekClient(String credential, CancelToken? cancelToken) =>
      throw StateError(credential);
}

void main() {
  test('DeepSeek client setup protects credentials', () async {
    final stream = await _BrokenAdapter().submit(
      'private',
      'model',
      {},
      stream: true,
      cancelToken: null,
    ) as Stream;
    await expectLater(
      stream.drain<void>(),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          isNot(contains('private')),
        ),
      ),
    );
  });
  for (final stage in ['create', 'completion']) {
    for (final status in [401, 403, 500]) {
      test('DeepSeek $stage rejects $status without replay', () async {
        final adapter = _Adapter();
        final paths = <String>[];
        adapter.client.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              final path = request.uri.pathSegments.last;
              paths.add(path);
              if (path == stage) {
                handler.reject(
                  DioException(
                    requestOptions: request,
                    message: 'private',
                    response: Response(
                      requestOptions: request,
                      statusCode: status,
                      data: 'private',
                    ),
                  ),
                );
                return;
              }
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: {
                    'biz_data': {
                      'chat_session': {'id': 'session'},
                    },
                  },
                ),
              );
            },
          ),
        );
        final stream = await adapter.submit(
          'private',
          'model',
          {
            'messages': [
              {'role': 'user', 'content': 'private'},
            ],
          },
          stream: true,
          cancelToken: null,
        ) as Stream;
        await expectLater(
          stream.drain<void>(),
          throwsA(
            allOf(
              status == 401
                  ? isA<LlmConnectorAuthenticationRequired>()
                  : isA<StateError>(),
              predicate((Object e) => !e.toString().contains('private')),
            ),
          ),
        );
        expect(
          paths,
          stage == 'create' ? ['create'] : ['create', 'completion', 'delete'],
        );
      });
    }
  }
}
