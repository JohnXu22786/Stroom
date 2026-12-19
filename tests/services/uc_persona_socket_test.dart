import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/ai_gateway/realtime_channel_unsupported.dart'
    if (dart.library.io) 'package:stroom/ai_gateway/realtime_channel_io.dart';
import 'package:stroom/services/uc_persona_socket.dart';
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
  test('UC blocks mismatched identities before opening a socket', () async {
    final payload = base64Url
        .encode(
          utf8.encode(
            jsonEncode({
              'uid': '00000000-0000-4000-8000-000000000001',
              'exp': 101,
            }),
          ),
        )
        .replaceAll('=', '');
    var opened = false;
    await expectLater(
      sendUcPersona(
        uid: '00000000-0000-4000-8000-000000000002',
        clock: () => DateTime.fromMillisecondsSinceEpoch(100000),
        model: 'mock',
        grantedModels: {'mock'},
        messages: [
          {'role': 'user', 'content': 'test'},
        ],
        credential: () async => 'mock.$payload.private',
        cancelToken: CancelToken(),
        connect: (uri, headers, timeout, {followRedirects = true}) async {
          opened = true;
          fail('unexpected connection');
        },
      ).toList(),
      throwsA(isA<LlmConnectorAuthenticationRequired>()),
    );
    expect(opened, isFalse);
  });
  for (final mode in [
    'ok',
    'rotate',
    'cancel',
    '401',
    'failure',
    'late',
    'handshake',
    'expires',
  ]) {
    test('UC socket $mode', () async {
      const uid = '00000000-0000-4000-8000-000000000001';
      final payload = base64Url
          .encode(utf8.encode(jsonEncode({'uid': uid, 'exp': 101})))
          .replaceAll('=', '');
      final session = 'mock.$payload.private';
      var seconds = 100;
      final token = CancelToken();
      final socket = _Channel(
        mode == 'handshake'
            ? Future<void>.delayed(
                Duration.zero,
                () => throw StateError('private'),
              )
            : Future.value(),
      );
      final entered = Completer<void>();
      final release = Completer<void>();
      var reads = 0;
      var closes = 0;
      final pending = sendUcPersona(
        uid: uid,
        clock: () => DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
        model: 'mock',
        grantedModels: {'mock'},
        messages: [
          {'role': 'user', 'content': 'test'},
        ],
        credential: () async =>
            ++reads == 2 && mode == 'rotate' ? 'new' : session,
        cancelToken: token,
        connect: (uri, headers, timeout, {followRedirects = true}) async {
          expect(uri.authority, 'internal-6.pubyar.com');
          expect(uri.scheme, 'wss');
          expect(uri.path, '/ws/$uid');
          expect(uri.queryParameters['token'], session);
          expect(headers, {'Origin': 'https://uncensored.com'});
          expect(followRedirects, isFalse);
          if (mode == 'expires') {
            seconds++;
          }
          entered.complete();
          if (mode == 'failure') throw StateError(uri.toString());
          if (mode == 'late') await release.future;
          return RealtimeChannelConnection(
            channel: socket,
            handshakeStatusCode: (_) => mode == 'handshake' ? 401 : null,
            abort: () async {
              closes++;
            },
          );
        },
      ).toList();
      await entered.future;
      if (mode == 'late') token.cancel();
      if (['ok', '401', 'cancel'].contains(mode)) {
        expect(jsonDecode(await socket.sink.sent.future)['model'], 'mock');
        if (mode == 'cancel') {
          token.cancel();
        } else {
          socket.input.add(
            mode == '401' ? '{"code":"unauthorized"}' : '{"message_type":"text","end_of_stream":true,"raw_text":"answer"}',
          );
        }
      }
      if (mode == 'ok') {
        expect((await pending).single.text, 'answer');
      } else {
        await expectLater(
          pending,
          throwsA(switch (mode) {
            'cancel' || 'late' => isA<LlmConnectorRequestCancelled>(),
            'failure' => isA<StateError>().having(
              (e) => e.toString(),
              'message',
              isNot(contains('private')),
            ),
            _ => isA<LlmConnectorAuthenticationRequired>(),
          }),
        );
      }
      release.complete();
      await Future<void>.delayed(Duration.zero);
      expect(closes, mode == 'failure' ? 0 : 1);
      if (mode == 'expires' ||
          mode == 'rotate' ||
          mode == 'late' ||
          mode == 'handshake') {
        expect(socket.sink.sent.isCompleted, isFalse);
      }
    });
  }
}
