import 'dart:async';

import 'package:dio/dio.dart';

import '../ai_gateway/realtime_channel_unsupported.dart'
    if (dart.library.io) '../ai_gateway/realtime_channel_io.dart';
import '../models/ai_stream_event.dart';
import '../providers/copilot_web_turn.dart';

/// The adapter owns authorization. This turn owns one dedicated connection.
Stream<AIStreamEvent> sendCopilotWeb({
  required Future<RealtimeChannelConnection> Function() open,
  required String conversationId,
  required String prompt,
  required String model,
  required CancelToken cancelToken,
}) async* {
  final turn = CopilotWebTurn(conversationId);
  final message = turn.encode(prompt, model);
  if (cancelToken.isCancelled) throw cancelToken.cancelError!;
  RealtimeChannelConnection? connection;
  try {
    final cancelled = cancelToken.whenCancel.then<void>((_) {});
    final opening = open();
    try {
      connection = await Future.any([
        opening,
        cancelled.then<RealtimeChannelConnection>(
          (_) => throw cancelToken.cancelError!,
        ),
      ]).timeout(const Duration(seconds: 15));
    } catch (_) {
      // Opening can still succeed after cancellation or timeout.
      unawaited(
        opening
            .then<void>((lateSocket) => lateSocket.abort())
            .catchError((Object _) {}),
      );
      rethrow;
    }
    final channel = connection.channel;
    await Future.any([channel.ready, cancelled])
        .timeout(const Duration(seconds: 15));
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    channel.sink.add(message);
    final input = StreamController<String>();
    final subscription = channel.stream.cast<String>().listen(
      (frame) {
        if (!input.isClosed) input.add(frame);
      },
      onError: (Object error) {
        if (!input.isClosed) input.addError(error);
      },
      onDone: input.close,
    );
    try {
      unawaited(cancelled.then((_) => input.close()));
      final frames = input.stream.timeout(const Duration(minutes: 5));
      await for (final event in turn.decode(frames)) {
        if (cancelToken.isCancelled) throw cancelToken.cancelError!;
        yield event;
      }
    } finally {
      await subscription.cancel();
    }
  } catch (_) {
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    throw StateError('Copilot connection failed');
  } finally {
    try {
      await connection?.abort();
    } catch (_) {
      // A disconnected socket can fail to close.
    }
  }
}
