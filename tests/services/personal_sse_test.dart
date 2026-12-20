import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_connector_http_client.dart';
import 'package:stroom/services/personal_sse.dart';
import 'package:stroom/services/deepseek_chat_request.dart';

class _Transport implements HttpClientAdapter {
  _Transport(this.status, this.mime);
  final int status;
  final String mime;
  Stream<Uint8List>? incoming;
  int requests = 0;
  bool closed = false;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    requests++;
    expect(options.followRedirects, isFalse);
    if (incoming != null) {
      return ResponseBody(
        incoming!,
        200,
        headers: {
          'content-type': [mime],
        },
      );
    }
    if (status == 0) {
      return ResponseBody(
        Stream.error(Exception('private')),
        200,
        headers: {
          'content-type': ['text/event-stream'],
        },
      );
    }
    return ResponseBody.fromString(
      'private',
      status,
      headers: {
        'content-type': [mime],
        'location': ['https://other.invalid/private'],
      },
    );
  }

  @override
  void close({bool force = false}) {
    closed = true;
  }
}

void main() {
  test(
    'DeepSeek receive timeout releases listener before client cleanup',
    () async {
      final idle = StreamController<Uint8List>();
      addTearDown(idle.close);
      final transport = _Transport(200, 'text/event-stream')
        ..incoming = idle.stream;
      final client = Dio()..httpClientAdapter = transport;
      addTearDown(() => client.close(force: true));
      final result = runZoned(
        () async {
          final stream = await DeepSeekChatRequest.send(
            authorizedClient: client,
            body: {
              'messages': [
                {'role': 'user', 'content': 'hello'},
              ],
            },
            sessionId: 'owned',
            mode: DeepSeekChatMode.standard,
            cancelToken: null,
          );
          await stream.drain<void>();
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) =>
              parent.createTimer(
                zone,
                duration == const Duration(minutes: 2)
                    ? Duration.zero
                    : duration,
                callback,
              ),
        ),
      );
      await expectLater(
        result.timeout(const Duration(seconds: 1)),
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.receiveTimeout,
          ),
        ),
      );
      expect(idle.hasListener, isFalse);
      expect(transport.closed, isFalse);
    },
  );
  test('Idle personal SSE releases listener and client', () async {
    final idle = StreamController<Uint8List>();
    addTearDown(idle.close);
    final transport = _Transport(200, 'text/event-stream')
      ..incoming = idle.stream;
    final token = CancelToken();
    final stream = personalSse(
      endpoint: Uri.https('grant.invalid', '/turn'),
      openClient: () => Dio()..httpClientAdapter = transport,
      body: {},
      cancelToken: token,
    );
    final result = runZoned(
      () => stream.toList(),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) =>
            parent.createTimer(
              zone,
              duration == const Duration(minutes: 2) ? Duration.zero : duration,
              callback,
            ),
      ),
    );
    await expectLater(
      result.timeout(
        const Duration(seconds: 1),
        onTimeout: () => fail('stalled'),
      ),
      throwsStateError,
    );
    expect(transport.closed, isTrue);
    expect(idle.hasListener, isFalse);
    expect(token.isCancelled, isFalse);
  });
  for (final early in [true, false]) {
    test('Sanitize personal SSE cancellation early=$early', () async {
      final token = CancelToken();
      if (early) token.cancel('private');
      final transport = _Transport(200, 'text/event-stream');
      final stream = personalSse(
        endpoint: Uri.https('grant.invalid', '/turn'),
        openClient: () {
          final client = Dio()..httpClientAdapter = transport;
          client.interceptors.add(
            InterceptorsWrapper(
              onRequest: (r, h) {
                token.cancel('private');
                h.reject(token.cancelError!);
              },
            ),
          );
          return client;
        },
        body: {},
        cancelToken: token,
      );
      await expectLater(
        stream.drain<void>(),
        throwsA(isA<LlmConnectorRequestCancelled>()),
      );
      expect(transport.requests, 0);
      expect(transport.closed, !early);
    });
  }
  test('Personal SSE cancels idle reads and closes client', () async {
    final token = CancelToken();
    final idle = StreamController<Uint8List>(onListen: () => token.cancel());
    addTearDown(idle.close);
    final transport = _Transport(200, 'text/event-stream');
    final client = Dio()..httpClientAdapter = transport;
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          handler.resolve(
            Response<ResponseBody>(
              requestOptions: request,
              statusCode: 200,
              headers: Headers.fromMap({
                'content-type': ['text/event-stream'],
              }),
              data: ResponseBody(idle.stream, 200),
            ),
          );
        },
      ),
    );
    final stream = personalSse(
      endpoint: Uri.https('grant.invalid', '/turn'),
      openClient: () => client,
      body: {},
      cancelToken: token,
    );
    await expectLater(
      stream.drain<void>().timeout(const Duration(seconds: 1)),
      throwsA(isA<LlmConnectorRequestCancelled>()),
    );
    expect(idle.hasListener, isFalse);
    expect(transport.closed, isTrue);
  });

  for (final status in [401, 403, 429, 503]) {
    test('Personal SSE interceptor rejection $status', () async {
      final transport = _Transport(status, 'text/html');
      final client = Dio()..httpClientAdapter = transport;
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.reject(
              DioException(
                requestOptions: request,
                message: 'private',
                response: Response(requestOptions: request, statusCode: status),
              ),
            );
          },
        ),
      );
      final result = personalSse(
        endpoint: Uri.https('grant.invalid', '/turn'),
        openClient: () => client,
        body: {},
        cancelToken: null,
      );
      await expectLater(
        result.drain<void>(),
        throwsA(
          allOf(
            status == 429
                ? isA<PersonalRateLimited>()
                : status == 503
                ? isA<StateError>()
                : isA<LlmConnectorAuthenticationRequired>(),
            predicate((Object e) => !e.toString().contains('private')),
          ),
        ),
      );
      expect(transport.closed, isTrue);
      expect(transport.requests, 0);
    });
  }
  for (final status in [0, 200, 302, 401, 403, 429, 500]) {
    test('Sanitize failure $status and close client', () async {
      final transport = _Transport(status, 'text/html');
      final stream = personalSse(
        endpoint: Uri.https('grant.invalid', '/turn'),
        openClient: () => Dio()..httpClientAdapter = transport,
        body: {},
        cancelToken: null,
      );
      expect(transport.requests, 0);
      await expectLater(
        stream.drain<void>(),
        throwsA(
          allOf(
            status == 429
                ? isA<PersonalRateLimited>()
                : status == 401 || status == 403
                ? isA<LlmConnectorAuthenticationRequired>()
                : isA<StateError>(),
            predicate((Object e) => !e.toString().contains('private')),
          ),
        ),
      );
      expect(transport.requests, 1);
      expect(transport.closed, isTrue);
    });
  }
  test('Personal response releases client on early completion', () async {
    final transport = _Transport(200, 'text/event-stream; charset=utf-8');
    await personalSse(
      endpoint: Uri.https('grant.invalid', '/turn'),
      openClient: () => Dio()..httpClientAdapter = transport,
      body: {},
      cancelToken: null,
    ).first;
    expect(transport.closed, isTrue);
  });
  for (final endpoint in [
    'http://grant.invalid',
    'https://id@grant.invalid',
    'https://grant.invalid/#secret',
  ]) {
    test('Invalid personal endpoint $endpoint', () async {
      await expectLater(
        personalSse(
          endpoint: Uri.parse(endpoint),
          openClient: () => fail('opened'),
          body: {},
          cancelToken: null,
        ).drain<void>(),
        throwsStateError,
      );
    });
  }
}
