import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/deepseek_chat_request.dart';

import 'package:stroom/services/llm_connector_authentication.dart';

void main() {
  for (final output in ['image', 'audio', 'video']) {
    test('DeepSeek rejects $output output before creation', () async {
      final client = Dio();
      var requests = 0;
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests++;
            handler.reject(DioException(requestOptions: request));
          },
        ),
      );
      final stream = DeepSeekChatRequest.granted(
        authorizedClient: client,
        model: 'standard',
        eligibleModes: const {'standard': DeepSeekChatMode.standard},
        body: {
          'modalities': ['text', output],
          'messages': [
            {'role': 'user', 'content': 'hello'},
          ],
        },
        cancelToken: null,
      );
      await expectLater(stream.drain<void>(), throwsFormatException);
      expect(requests, 0);
    });
  }
  for (final key in ['attachments', 'files', 'ref_file_ids']) {
    for (final nested in [true, false]) {
      test('DeepSeek rejects $key before creation nested=$nested', () async {
        final client = Dio();
        var requests = 0;
        client.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests++;
              handler.reject(DioException(requestOptions: request));
            },
          ),
        );
        final stream = DeepSeekChatRequest.granted(
          authorizedClient: client,
          model: 'standard',
          eligibleModes: const {'standard': DeepSeekChatMode.standard},
          body: {
            if (!nested) key: ['demo'],
            'messages': [
              {
                'role': 'user',
                'content': 'summarize',
                if (nested) key: ['demo'],
              },
            ],
          },
          cancelToken: null,
        );
        await expectLater(stream.drain<void>(), throwsFormatException);
        expect(requests, 0);
      });
    }
  }
  for (final model in ['other-expert', 'removed']) {
    test('No DeepSeek session for $model', () async {
      final client = Dio();
      var requests = 0;
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests++;
            handler.reject(DioException(requestOptions: request));
          },
        ),
      );
      final modes = {'removed': DeepSeekChatMode.expert};
      final stream = DeepSeekChatRequest.granted(
        authorizedClient: client,
        model: model,
        eligibleModes: modes,
        body: {
          'messages': [
            {'role': 'user', 'content': 'hello'},
          ],
        },
        cancelToken: null,
      );
      if (model == 'removed') modes.clear();
      await expectLater(stream.drain<void>(), throwsStateError);
      expect(requests, 0);
    });
  }
  for (final scenario in [
    'done',
    'cancel',
    'cancel after create',
    'failure',
    'cleanup failure',
    'cleanup throttled',
    'create timeout',
    'cleanup timeout',
    'idle body',
    'idle JSON',
    'idle cancel JSON',
    'idle cancel SSE',
    'null outer rejection',
    'null business rejection',
    'null data rejection',
    'outer rejection',
    'quota rejection',
    'auth rejection',
    'business rejection',
    'nested error rejection',
    'session error rejection',
  ]) {
    test('temporary session cleanup on $scenario', () async {
      CancelToken? stalled;
      final jsonIdle = scenario.endsWith('JSON');
      final idleResponse = scenario.startsWith('idle ');
      final mime = jsonIdle ? 'application/json' : 'text/event-stream';
      final idle = StreamController<Uint8List>();
      if (idleResponse) addTearDown(idle.close);
      final token = CancelToken();
      final client = Dio();
      final paths = <String>[];
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            paths.add(request.uri.path);
            final path = request.uri.path;
            if ((scenario == 'create timeout' && path.endsWith('/create')) ||
                (scenario == 'cleanup timeout' && path.endsWith('/delete'))) {
              stalled = request.cancelToken;
              return;
            }
            if (path.endsWith('/create') && scenario == 'cancel after create') {
              token.cancel();
            }
            if (path.endsWith('/delete')) {
              expect(request.cancelToken, isNot(same(token)));
              expect(request.data, {'chat_session_id': 'owned'});
              expect(request.followRedirects, isFalse);
              if (scenario == 'cleanup throttled') {
                return handler.reject(
                  DioException(
                    requestOptions: request,
                    response: Response(
                      requestOptions: request,
                      statusCode: 429,
                    ),
                  ),
                );
              }
              if (scenario == 'cleanup failure') {
                return handler.reject(DioException(requestOptions: request));
              }
            }
            if (idleResponse && path.endsWith('/completion')) {
              return handler.resolve(
                Response<ResponseBody>(
                  requestOptions: request,
                  statusCode: 200,
                  headers: Headers.fromMap({
                    'content-type': [mime],
                  }),
                  data: ResponseBody(
                    idle.stream,
                    200,
                    headers: {
                      'content-type': [mime],
                    },
                  ),
                ),
              );
            }
            if (path.endsWith('/completion') && scenario == 'failure') {
              return handler.reject(DioException(requestOptions: request));
            }
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                headers: Headers.fromMap({
                  'content-type': ['text/event-stream'],
                }),
                data: path.endsWith('/completion')
                    ? ResponseBody.fromString(
                        'data: hello',
                        200,
                        headers: const {
                          'content-type': ['text/event-stream'],
                        },
                      )
                    : {
                        if (scenario == 'null outer rejection') 'code': null,
                        if (scenario == 'null business rejection')
                          'biz_code': null,
                        if (scenario == 'null data rejection') 'data': null,
                        if (scenario == 'outer rejection') 'code': 1,
                        if (scenario == 'quota rejection') 'code': 40002,
                        if (scenario == 'auth rejection') 'code': 40003,
                        if (scenario == 'business rejection') 'biz_code': 1,
                        'biz_data': {
                          if (scenario == 'nested error rejection')
                            'error': true,
                          'chat_session': {
                            'id': 'owned',
                            if (scenario == 'session error rejection')
                              'error': 'failed',
                          },
                        },
                      },
              ),
            );
          },
        ),
      );
      final stream = DeepSeekChatRequest.granted(
        model: 'standard',
        eligibleModes: const {'standard': DeepSeekChatMode.standard},
        authorizedClient: client,
        body: {
          'messages': [
            {'role': 'user', 'content': 'hello'},
          ],
        },
        cancelToken: token,
      );
      expect(paths, isEmpty);
      if (scenario.startsWith('idle cancel')) {
        idle.onListen = () => token.cancel();
        await expectLater(
          stream.drain<void>().timeout(const Duration(seconds: 1)),
          throwsA(
            isA<DioException>().having(
              (e) => e.type,
              'type',
              DioExceptionType.cancel,
            ),
          ),
        );
        expect(idle.hasListener, isFalse);
        expect(paths.last, '/api/v0/chat_session/delete');
        return;
      }
      if (idleResponse) {
        final deadline = jsonIdle
            ? const Duration(seconds: 5)
            : const Duration(minutes: 2);
        var accelerated = false;
        final result = runZoned(
          () => stream.toList(),
          zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, callback) {
              if (!accelerated &&
                  duration == deadline &&
                  paths.isNotEmpty &&
                  paths.last.endsWith('/completion')) {
                accelerated = true;
                return parent.createTimer(zone, Duration.zero, callback);
              }
              return parent.createTimer(zone, duration, callback);
            },
          ),
        );
        await expectLater(
          result.timeout(
            const Duration(seconds: 1),
            onTimeout: () => fail('stalled'),
          ),
          throwsA(isA<TimeoutException>()),
        );
        expect(idle.hasListener, isFalse);
        expect(paths.last, '/api/v0/chat_session/delete');
        expect(token.isCancelled, isFalse);
        return;
      }
      if (scenario.endsWith('timeout')) {
        final result = stream.toList();
        if (scenario == 'create timeout') {
          await expectLater(result, throwsStateError);
          expect(paths, ['/api/v0/chat_session/create']);
        } else {
          expect(await result, isNotEmpty);
          expect(paths.last, '/api/v0/chat_session/delete');
        }
        expect(stalled?.isCancelled, isTrue);
        expect(token.isCancelled, isFalse);
        return;
      }
      if (scenario.endsWith('rejection')) {
        await expectLater(stream.drain<void>(), switch (scenario) {
          'quota rejection' => throwsA(isA<DeepSeekRateLimited>()),
          'auth rejection' => throwsA(
            isA<LlmConnectorAuthenticationRequired>(),
          ),
          _ => throwsFormatException,
        });
        expect(paths, ['/api/v0/chat_session/create']);
        return;
      }
      if (scenario == 'cancel after create') {
        await expectLater(
          stream.drain<void>(),
          throwsA(
            isA<DioException>().having(
              (e) => e.type,
              'type',
              DioExceptionType.cancel,
            ),
          ),
        );
      } else if (scenario == 'failure') {
        await expectLater(stream.toList(), throwsA(isA<DioException>()));
      } else if (scenario == 'cancel') {
        expect(await stream.first, isNotEmpty);
      } else {
        expect(await stream.toList(), isNotEmpty);
      }
      expect(paths, [
        '/api/v0/chat_session/create',
        if (scenario != 'cancel after create') '/api/v0/chat/completion',
        '/api/v0/chat_session/delete',
      ]);
    });
  }
  for (final scenario in [
    'invalid input',
    'rejected',
    'root error',
    'business error',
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
                  if (scenario == 'root error') 'error': {'message': 'failed'},
                  'data': {
                    if (scenario == 'business error') 'error': 'failed',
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
