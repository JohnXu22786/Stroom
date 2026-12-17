import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/ai_gateway/realtime_channel_unsupported.dart'
    if (dart.library.io) 'package:stroom/ai_gateway/realtime_channel_io.dart';
import 'package:stroom/services/copilot_web_socket.dart';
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
