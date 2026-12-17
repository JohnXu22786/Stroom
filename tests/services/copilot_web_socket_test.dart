import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/ai_gateway/realtime_channel_unsupported.dart'
    if (dart.library.io) 'package:stroom/ai_gateway/realtime_channel_io.dart';
import 'package:stroom/services/copilot_web_socket.dart';
import 'package:stroom/services/llm_connector_http_client.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _Sink extends Fake implements WebSocketSink {
  final sent = Completer<String>();
  @override
  void add(dynamic value) => sent.complete(value as String);
}

class _Channel extends Fake implements WebSocketChannel {
  final input = StreamController<String>();
  @override
  final _Sink sink = _Sink();
  @override
  Stream<String> get stream => input.stream;
  @override
  final Future<void> ready;
  _Channel(this.ready);
}

void main() {
  test('cancel while reading Copilot credential', () async {
    final token = CancelToken();
    final client = Dio();
    addTearDown(client.close);
    final started = Completer<void>();
    final release = Completer<String>();
    final pending = sendCopilotSession(
      client: client,
      credential: () {
        started.complete();
        return release.future;
      },
      prompt: 'test',
      model: 'copilot',
      cancelToken: token,
      connect: (_) => fail('unexpected socket'),
    ).toList();
    await started.future;
    token.cancel();
    await expectLater(pending, throwsA(isA<LlmConnectorRequestCancelled>()));
    release.complete('late');
  });
  for (final rotate in [0, 2, 3]) {
    test('Copilot credential rotation at read $rotate', () async {
      final socket = _Channel(Future.value());
      final client = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              expect(r.headers['Authorization'], 'Bearer mock');
              h.resolve(
                Response(
                  requestOptions: r,
                  statusCode: 200,
                  data: {'conversationId': 'owned'},
                ),
              );
            },
          ),
        );
      addTearDown(client.close);
      var reads = 0, opens = 0, closes = 0;
      final result = sendCopilotSession(
        client: client,
        credential: () async => ++reads == rotate ? 'changed' : 'mock',
        prompt: 'private',
        model: 'copilot',
        cancelToken: CancelToken(),
        connect: (token) async {
          expect(token, 'mock');
          opens++;
          return RealtimeChannelConnection(
            channel: socket,
            abort: () async {
              closes++;
              unawaited(socket.input.close());
            },
            handshakeStatusCode: (_) => null,
          );
        },
      ).toList();
      if (rotate == 0) {
        await socket.sink.sent.future.timeout(const Duration(seconds: 2));
        socket.input
          ..add('{"event":"appendText","text":"ok"}')
          ..add('{"event":"done"}');
        expect((await result).single.text, 'ok');
      } else {
        await expectLater(
          result,
          throwsA(isA<LlmConnectorAuthenticationRequired>()),
        );
        expect(socket.sink.sent.isCompleted, isFalse);
      }
      expect(opens, rotate == 2 ? 0 : 1);
      expect(closes, opens);
    });
  }

  for (final mode in [
    'current',
    'fallback',
    'missing',
    'cancel',
    'redirect',
    'challenge',
    'unauthorized',
    'invalid',
  ]) {
    test('Copilot session $mode', () async {
      final token = CancelToken();
      final socket = _Channel(Future.value());
      final requests = <RequestOptions>[];
      var opens = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              requests.add(r);
              if (mode == 'cancel') token.cancel('private');
              h.resolve(
                Response(
                  requestOptions: r,
                  statusCode: mode == 'redirect'
                      ? 302
                      : mode == 'unauthorized'
                      ? 401
                      : 200,
                  data: {
                    if (mode != 'missing') 'conversationId': 'fallback',
                    if (mode == 'current') 'currentConversationId': 'current',
                    if (mode == 'challenge') 'challenge': 'private',
                  },
                ),
              );
            },
          ),
        );
      final stream = startCopilotWeb(
        authorizedClient: dio,
        open: () async {
          opens++;
          return RealtimeChannelConnection(
            channel: socket,
            abort: () async {
              unawaited(socket.input.close());
            },
            handshakeStatusCode: (_) => null,
          );
        },
        prompt: 'private',
        model: mode == 'invalid' ? 'unknown' : 'copilot',
        cancelToken: token,
      );
      expect(requests, isEmpty);
      final result = stream.toList();
      if (mode == 'current' || mode == 'fallback') {
        expect(
          jsonDecode(
            await socket.sink.sent.future.timeout(const Duration(seconds: 2)),
          )['conversationId'],
          mode,
        );
        socket.input
          ..add('{"event":"appendText","text":"ok"}')
          ..add('{"event":"done"}');
        expect((await result).single.text, 'ok');
        expect(opens, 1);
      } else {
        await expectLater(
          result,
          throwsA(
            allOf(switch (mode) {
              'cancel' => isA<LlmConnectorRequestCancelled>(),
              'unauthorized' => isA<LlmConnectorAuthenticationRequired>(),
              'invalid' => isA<FormatException>(),
              _ => isA<StateError>(),
            }, predicate((Object e) => !e.toString().contains('private'))),
          ),
        );
        expect(opens, 0);
      }
      if (mode == 'invalid') {
        expect(requests, isEmpty);
      } else {
        final req = requests.single;
        expect(req.uri.toString(), 'https://copilot.microsoft.com/c/api/start');
        expect(req.method, 'POST');
        expect(req.followRedirects, isFalse);
        expect(req.data, {'timeZone': 'UTC', 'startNewConversation': true});
      }
      dio.close(force: true);
    });
  }
  for (final status in [401, 403, 503]) {
    test('Copilot handshake $status closes before sending', () async {
      final ready = Completer<void>();
      final socket = _Channel(ready.future);
      final opened = Completer<void>();
      var closed = 0;
      final result = sendCopilotWeb(
        open: () async {
          opened.complete();
          return RealtimeChannelConnection(
            channel: socket,
            abort: () async {
              closed++;
            },
            handshakeStatusCode: (_) => status,
          );
        },
        conversationId: 'owned',
        prompt: 'hello',
        model: 'copilot',
        cancelToken: CancelToken(),
      ).drain<void>();
      await opened.future;
      await Future<void>.delayed(Duration.zero);
      ready.completeError(StateError('private'));
      await expectLater(
        result,
        throwsA(
          status == 401
              ? isA<LlmConnectorAuthenticationRequired>()
              : isA<StateError>().having(
                  (e) => e.toString(),
                  'error',
                  isNot(contains('private')),
                ),
        ),
      );
      expect(closed, 1);
      expect(socket.sink.sent.isCompleted, isFalse);
    });
  }
  test('late socket closes without sending after cancellation', () async {
    final token = CancelToken();
    final opening = Completer<RealtimeChannelConnection>();
    final started = Completer<void>();
    final closed = Completer<void>();
    final result = sendCopilotWeb(
      open: () {
        started.complete();
        return opening.future;
      },
      conversationId: 'owned',
      prompt: 'hi',
      model: 'copilot',
      cancelToken: token,
    ).toList();
    await started.future;
    token.cancel();
    await expectLater(
      result.timeout(const Duration(seconds: 2)),
      throwsA(isA<DioException>()),
    );
    final channel = _Channel(Future.value());
    opening.complete(
      RealtimeChannelConnection(
        channel: channel,
        abort: () async {
          closed.complete();
        },
        handshakeStatusCode: (_) => null,
      ),
    );
    await closed.future;
    expect(channel.sink.sent.isCompleted, isFalse);
  });
  for (final mode in ['success', 'challenge', 'handshake', 'silent', 'error']) {
    test('Copilot closes socket once on $mode', () async {
      final token = CancelToken();
      final channel = _Channel(
        mode == 'handshake' ? Completer<void>().future : Future.value(),
      );
      final opened = Completer<void>();
      var closed = 0;
      final result = sendCopilotWeb(
        open: () async {
          opened.complete();
          return RealtimeChannelConnection(
            channel: channel,
            abort: () async {
              closed++;
              unawaited(channel.input.close());
            },
            handshakeStatusCode: (_) => null,
          );
        },
        conversationId: 'owned',
        prompt: 'hi',
        model: 'copilot',
        cancelToken: token,
      ).toList();
      await opened.future;
      if (mode != 'handshake') {
        expect(
          jsonDecode(await channel.sink.sent.future)['conversationId'],
          'owned',
        );
      }
      switch (mode) {
        case 'success':
          channel.input
            ..add('{"event":"appendText","text":"ok"}')
            ..add('{"event":"done"}');
          expect((await result).single.text, 'ok');
        case 'silent' || 'handshake':
          token.cancel();
          await expectLater(
            result.timeout(const Duration(seconds: 2)),
            throwsA(isA<DioException>()),
          );
        default:
          if (mode == 'challenge') {
            channel.input.add('{"event":"challenge"}');
          } else {
            channel.input.addError(StateError('private'));
          }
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
      expect(closed, 1);
      expect(channel.input.hasListener, isFalse);
      expect(channel.sink.sent.isCompleted, mode != 'handshake');
    });
  }
}
