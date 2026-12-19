import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../providers/m365_graph_turn.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

enum GraphTurnFailure implements Exception { forbidden, rateLimited }

final _conversationId = RegExp(
  r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$',
);

/// Create a fresh organizational conversation. The caller owns its lifetime.
Future<String> createM365GraphConversation(
  Dio authorizedClient, {
  required CancelToken token,
}) => _request(
  authorizedClient,
  token,
  path: '',
  data: const {},
  status: 201,
  accept: Headers.jsonContentType,
  decode: (body) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in body.stream.timeout(
      const Duration(seconds: 30),
    )) {
      if (bytes.length + chunk.length > 65536) throw const FormatException();
      bytes.add(chunk);
    }
    final result = jsonDecode(utf8.decode(bytes.takeBytes()));
    if (result
        case {'id': String id, 'status': 'active', 'turnCount': int count}
        when count == 0 &&
            _conversationId.hasMatch(id) &&
            result['error'] == null &&
            (result['messages'] == null ||
                result['messages'] is List &&
                    (result['messages'] as List).isEmpty)) {
      return id;
    }
    throw const FormatException();
  },
);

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
  if (!_conversationId.hasMatch(conversationId) ||
      expectedTurn < 1 ||
      prompt.trim().isEmpty ||
      timeZone.trim().isEmpty ||
      timeZone.length > 128 ||
      timeZone.contains(RegExp(r'[^ -~]'))) {
    throw ArgumentError('Invalid Graph turn');
  }
  return _request(
    authorizedClient,
    token,
    path: '/$conversationId/chatOverStream',
    data: {
      'message': {'text': prompt},
      'locationHint': {'timeZone': timeZone},
    },
    status: 200,
    accept: 'text/event-stream',
    decode: (body) => m365GraphReply(
      m365GraphEvents(body.stream),
      conversationId: conversationId,
      expectedTurn: expectedTurn,
      prompt: prompt,
    ),
  );
}

Future<String> _request(
  Dio authorizedClient,
  CancelToken token, {
  required String path,
  required Map<String, Object> data,
  required int status,
  required String accept,
  required Future<String> Function(ResponseBody) decode,
}) async {
  void checkCancelled() {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  checkCancelled();
  try {
    final response = await authorizedClient.postUri<ResponseBody>(
      Uri.https('graph.microsoft.com', '/beta/copilot/conversations$path'),
      data: data,
      cancelToken: token,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.stream,
        validateStatus: (_) => true,
        contentType: Headers.jsonContentType,
        headers: {'Accept': accept},
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(minutes: 1),
      ),
    );
    final body = response.data;
    final mime = response.headers.map['content-type'];
    if (token.isCancelled ||
        response.statusCode != status ||
        body == null ||
        mime == null ||
        mime.length != 1 ||
        mime.single.split(';').first.trim().toLowerCase() != accept) {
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
    final reply = await decode(body);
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
