import 'dart:async';

import 'package:dio/dio.dart';

import '../ai_gateway/realtime_channel_unsupported.dart'
    if (dart.library.io) '../ai_gateway/realtime_channel_io.dart';
import '../models/ai_stream_event.dart';
import '../providers/copilot_web_turn.dart';

import 'llm_connector_http_client.dart';

typedef CopilotSocketOpener = Future<RealtimeChannelConnection> Function(String);

Future<RealtimeChannelConnection> openCopilotSocket(String token) {
  if (token.isEmpty || token.contains(RegExp(r'\s'))) {
    throw const LlmConnectorAuthenticationRequired();
  }
  return connectRealtimeChannel(
    Uri.parse('wss://copilot.microsoft.com/c/api/chat?api-version=2'),
    {
      'Authorization': 'Bearer $token',
      'Origin': 'https://copilot.microsoft.com',
    },
    const Duration(seconds: 15),
    followRedirects: false,
  );
}

Stream<AIStreamEvent> sendCopilotSession({
  required Dio client,
  required Future<String> Function() credential,
  required String prompt,
  required String model,
  required CancelToken cancelToken,
  Future<RealtimeChannelConnection> Function(String) connect =
      openCopilotSocket,
}) async* {
  CopilotWebTurn.validate(prompt, model);
  Future<String> read() async {
    if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
    final value =
        await Future.any([
          credential(),
          cancelToken.whenCancel.then<String>(
            (_) => throw const LlmConnectorRequestCancelled(),
          ),
        ]).timeout(
          const Duration(seconds: 10),
          onTimeout: () => throw const LlmConnectorAuthenticationRequired(),
        );
    if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
    if (value.isEmpty || value.contains(RegExp(r'\s')))
      throw const LlmConnectorAuthenticationRequired();
    return value;
  }

  final bearer = await read();
  Future<void> check() async {
    if (await read() != bearer)
      throw const LlmConnectorAuthenticationRequired();
  }

  yield* startCopilotWeb(
    authorizedClient: client,
    bearer: bearer,
    open: () async {
      await check();
      return connect(bearer);
    },
    beforeSend: check,
    prompt: prompt,
    model: model,
    cancelToken: cancelToken,
  );
}

/// Both transports share one caller-owned, authorized account session.
Stream<AIStreamEvent> startCopilotWeb({
  required Dio authorizedClient,
  required Future<RealtimeChannelConnection> Function() open,
  required String prompt,
  required String model,
  required CancelToken cancelToken,
  String timeZone = 'UTC',
  String? bearer,
  Future<void> Function()? beforeSend,
}) async* {
  if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
  CopilotWebTurn.validate(prompt, model);
  try {
    final response = await authorizedClient.post<Object?>(
      'https://copilot.microsoft.com/c/api/start',
      data: {'timeZone': timeZone, 'startNewConversation': true},
      cancelToken: cancelToken,
      options: Options(
        headers: bearer == null ? null : {'Authorization': 'Bearer $bearer'},
        followRedirects: false,
        validateStatus: (_) => true,
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
    if (response.statusCode == 401) {
      throw const LlmConnectorAuthenticationRequired();
    }
    final data = response.data;
    if (response.statusCode != 200 ||
        data is! Map ||
        data['error'] != null ||
        data['challenge'] != null) {
      throw const FormatException();
    }
    final id = data['currentConversationId'] ?? data['conversationId'];
    if (id is! String ||
        id.trim().isEmpty ||
        id.length > 512 ||
        id.trim() != id) {
      throw const FormatException();
    }
    await for (final event in sendCopilotWeb(
      open: open,
      conversationId: id,
      beforeSend: beforeSend,
      prompt: prompt,
      model: model,
      cancelToken: cancelToken,
    )) {
      yield event;
    }
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } catch (_) {
    if (cancelToken.isCancelled) throw const LlmConnectorRequestCancelled();
    throw StateError('Copilot conversation failed');
  }
}

/// The adapter owns authorization. This turn owns one dedicated connection.
Stream<AIStreamEvent> sendCopilotWeb({
  required Future<RealtimeChannelConnection> Function() open,
  required String conversationId,
  Future<void> Function()? beforeSend,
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
    try {
      await Future.any([channel.ready, cancelled])
          .timeout(const Duration(seconds: 15));
    } catch (error) {
      if (connection.handshakeStatusCode(error) == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      rethrow;
    }
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    if (beforeSend != null) {
      await Future.any([beforeSend(), cancelled])
          .timeout(const Duration(seconds: 15));
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    }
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
  } on LlmConnectorAuthenticationRequired {
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    rethrow;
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
