import 'dart:async';

import 'package:dio/dio.dart';

import '../ai_gateway/realtime_channel_unsupported.dart'
    if (dart.library.io) '../ai_gateway/realtime_channel_io.dart';
import '../models/ai_stream_event.dart';
import '../providers/uc_persona_stream.dart';

import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';
import 'uc_persona_frame.dart';
import 'uc_session.dart';

Stream<AIStreamEvent> sendUcPersona({
  required String uid,
  required String model,
  required Set<String> grantedModels,
  required List<Map<String, String>> messages,
  required Future<String> Function() credential,
  required CancelToken cancelToken,
  DateTime Function()? clock,
  Future<RealtimeChannelConnection> Function(
        Uri,
        Map<String, String>,
        Duration, {
        bool followRedirects,
      })
      connect =
      connectRealtimeChannel,
}) {
  if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(uid)) throw const FormatException();
  final message = ucPersonaFrame(
    uid: uid,
    model: model,
    grantedModels: grantedModels,
    messages: messages,
  );

  Stream<AIStreamEvent> events() async* {
    if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
    RealtimeChannelConnection? connection;
    try {
      final cancelled = cancelToken.whenCancel.then<void>((_) {});
      Future<String> read() => Future.any([
        credential(),
        cancelled.then<String>(
          (_) => throw const LlmConnectorRequestCancelled(),
        ),
      ]).timeout(const Duration(seconds: 10));
      final jwt = await read();
      if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
      if (ucSessionUid(jwt, now: clock?.call()) != uid) {
        throw const LlmConnectorAuthenticationRequired();
      }
      final opening = connect(
        Uri(
          scheme: 'wss',
          host: 'internal-6.pubyar.com',
          pathSegments: ['ws', uid],
          queryParameters: {
            'token': jwt,
            '_t': DateTime.now().millisecondsSinceEpoch.toString(),
          },
        ),
        const {'Origin': 'https://uncensored.com'},
        const Duration(seconds: 15),
        followRedirects: false,
      );
      try {
        connection = await Future.any([
          opening,
          cancelled.then<RealtimeChannelConnection>(
            (_) => throw const LlmConnectorRequestCancelled(),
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
      try {
        await Future.any([channel.ready, cancelled])
            .timeout(const Duration(seconds: 15));
      } catch (error) {
        if (connection.handshakeStatusCode(error) == 401) {
          throw const LlmConnectorAuthenticationRequired();
        }
        rethrow;
      }
      if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
      if (await read() != jwt || ucSessionUid(jwt, now: clock?.call()) != uid) {
        throw const LlmConnectorAuthenticationRequired();
      }
      if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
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
        final frames = input.stream.timeout(const Duration(minutes: 2));
        await for (final event in decodeUcPersona(frames)) {
          if (cancelToken.isCancelled) {
            throw const LlmConnectorRequestCancelled();
          }
          yield event;
        }
      } finally {
        await subscription.cancel();
      }
    } on UcPersonaFailure catch (error) {
      if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
      if (error == UcPersonaFailure.authorization) {
        throw const LlmConnectorAuthenticationRequired();
      }
      rethrow;
    } on LlmConnectorAuthenticationRequired {
      if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
      rethrow;
    } catch (_) {
      if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
      throw StateError('UC connection failed');
    } finally {
      try {
        await connection?.abort();
      } catch (_) {
        // A disconnected socket can fail to close.
      }
    }
  }

  return events();
}
