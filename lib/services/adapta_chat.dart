import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/account_sse.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

/// The caller supplies an account-scoped client and an eligible model.
Stream<AIStreamEvent> sendAdapta({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() sessionToken,
  required String model,
  void Function()? onUnauthorized,
  required List<Map<String, String>> messages,
}) {
  if (model != 'adapta-one' ||
      messages.isEmpty ||
      messages.last['role'] != 'user' ||
      messages.any(
        (m) =>
            m.length != 2 ||
            !const {
              'user',
              'assistant',
              'system',
              'developer',
            }.contains(m['role']) ||
            m['content']?.trim().isNotEmpty != true,
      )) {
    throw const FormatException();
  }
  final history = <Map<String, Object>>[];
  final prefix = <String>[];
  for (final message in messages) {
    final role = message['role']!;
    var text = message['content']!;
    if (role == 'system' || role == 'developer') {
      if (history.isNotEmpty) throw const FormatException();
      prefix.add(text);
      continue;
    }
    if (history.isEmpty) {
      if (role != 'user') throw const FormatException();
      text = [...prefix, text].join('\n\n');
    }
    history.add({
      'role': role,
      'parts': [
        {'type': 'text', 'text': text},
      ],
    });
  }
  void check() {
    if (token.isCancelled) {
      throw const LlmConnectorRequestCancelled();
    }
  }

  Stream<AIStreamEvent> events() async* {
    check();
    try {
      final session = await sessionToken();
      check();
      if (session.isEmpty || RegExp(r'[^A-Za-z0-9._~-]').hasMatch(session)) {
        throw const LlmConnectorAuthenticationRequired();
      }
      const origin = 'https://agent.adapta.one';
      final response = await client.post<ResponseBody>(
        '$origin/api/chat/stream/v1',
        data: {'aiModelId': 14, 'messages': history},
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          contentType: 'application/json',
          headers: {
            'Authorization': 'Bearer $session',
            'Origin': origin,
            'Referer': '$origin/agentic-chat',
            'Accept': 'text/event-stream',
          },
        ),
      );
      final stream = response.data?.stream;
      final type = response.headers['content-type'];
      if (token.isCancelled ||
          response.statusCode != 200 ||
          type == null ||
          type.length != 1 ||
          type.single.split(';').first.trim().toLowerCase() !=
              'text/event-stream') {
        await stream?.listen(null).cancel();
        check();
        if (response.statusCode == 401) {
          onUnauthorized?.call();
          throw const LlmConnectorAuthenticationRequired();
        }
        throw const FormatException();
      }
      await for (final event in AccountSse.adapta.decode(stream!)) {
        check();
        yield event;
      }
      check();
    } on LlmConnectorAuthenticationRequired {
      rethrow;
    } catch (e) {
      check();
      if (e is DioException && e.response?.statusCode == 401) {
        onUnauthorized?.call();
        throw const LlmConnectorAuthenticationRequired();
      }
      throw StateError('Adapta chat failed');
    }
  }

  return events();
}
