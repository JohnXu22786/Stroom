import 'dart:async';

import 'package:dio/dio.dart';

import '../providers/m365_graph_turn.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

enum GraphTurnFailure implements Exception { forbidden, rateLimited }

/// Caller owns a delegated Graph client and a conversation for the same tenant.
Future<String> sendM365GraphTurn(
  Dio authorizedClient, {
  required String conversationId,
  required int expectedTurn,
  required String prompt,
  required String timeZone,
  required CancelToken token,
}) async {
  void checkCancelled() {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  checkCancelled();
  if (!RegExp(r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$')
          .hasMatch(conversationId) ||
      expectedTurn < 1 ||
      prompt.trim().isEmpty ||
      timeZone.trim().isEmpty ||
      timeZone.length > 128 ||
      timeZone.contains(RegExp(r'[^ -~]'))) {
    throw ArgumentError('Invalid Graph turn');
  }
  try {
    final response = await authorizedClient.postUri<ResponseBody>(
      Uri.https(
        'graph.microsoft.com',
        '/beta/copilot/conversations/$conversationId/chatOverStream',
      ),
      data: {
        'message': {'text': prompt},
        'locationHint': {'timeZone': timeZone},
      },
      cancelToken: token,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.stream,
        validateStatus: (_) => true,
        contentType: Headers.jsonContentType,
        headers: {'Accept': 'text/event-stream'},
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(minutes: 1),
      ),
    );
    final body = response.data;
    final mime = response.headers.map['content-type'];
    if (token.isCancelled ||
        response.statusCode != 200 ||
        body == null ||
        mime == null ||
        mime.length != 1 ||
        mime.single.split(';').first.trim().toLowerCase() !=
            'text/event-stream') {
      await body?.stream.listen(null, onError: (Object _) {}).cancel();
      checkCancelled();
      switch (response.statusCode) {
        case 401:
          throw const LlmConnectorAuthenticationRequired();
        case 403:
          throw GraphTurnFailure.forbidden;
        case 429:
          throw GraphTurnFailure.rateLimited;
      }
      throw StateError('Graph request rejected');
    }
    final reply = await m365GraphReply(
      m365GraphEvents(body.stream),
      conversationId: conversationId,
      expectedTurn: expectedTurn,
      prompt: prompt,
    );
    checkCancelled();
    return reply;
  } on GraphTurnFailure {
    rethrow;
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } on TimeoutException {
    checkCancelled();
    throw TimeoutException('Graph request stalled');
  } catch (_) {
    checkCancelled();
    throw StateError('Graph request failed');
  }
}
