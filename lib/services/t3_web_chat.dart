import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/account_sse.dart';
import '../providers/t3_web_stream.dart';
import 'llm_connector_service.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

bool hasT3SessionCookie(String cookie) => cookie.split(';').any(
  (part) => RegExp(r'^convex-session-id=S+$').hasMatch(part.trim()),
);

/// The caller supplies an account-scoped client and an eligible model.
Stream<AIStreamEvent> sendT3Web({
  bool vercelV0 = false,
  required Dio client,
  required CancelToken token,
  required Future<String> Function() cookie,
  required String model,
  void Function()? onUnauthorized,
  required List<Map<String, String>> messages,
}) {
  if (model.trim().isEmpty ||
      messages.isEmpty ||
      messages.last['role'] != 'user' ||
      messages.any(
        (m) =>
            m.length != 2 ||
            !const {'user', 'assistant', 'system'}.contains(m['role']) ||
            m['content']?.trim().isNotEmpty != true,
      )) {
    throw const FormatException();
  }
  final history = messages.map((m) => Map<String, String>.of(m)).toList();
  void check() {
    if (token.isCancelled) {
      throw const LlmConnectorRequestCancelled();
    }
  }

  Stream<AIStreamEvent> events() async* {
    check();
    try {
      final session = await cookie();
      check();
      if (!LlmConnectorRegistry.acceptsCookieValue(session)) {
        throw const LlmConnectorAuthenticationRequired();
      }
      final origin = vercelV0 ? 'https://v0.dev' : 'https://t3.chat';
      final accepted = vercelV0
          ? const {'text/event-stream'}
          : const {
              'application/x-tss-framed',
              'application/x-ndjson',
              'application/json',
            };
      final response = await client.post<ResponseBody>(
        '$origin/api/chat',
        data: {'model': model, 'messages': history, 'stream': true},
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          contentType: 'application/json',
          headers: {
            'Cookie': session,
            'Origin': origin,
            'Referer': '$origin/',
            'Accept': accepted.join(', '),
          },
        ),
      );
      final stream = response.data?.stream;
      final type = response.headers['content-type'];
      if (token.isCancelled ||
          response.statusCode != 200 ||
          type == null ||
          type.length != 1 ||
          !accepted.contains(
            type.single.split(';').first.trim().toLowerCase(),
          )) {
        await stream?.listen(null).cancel();
        check();
        if (response.statusCode == 401) {
          onUnauthorized?.call();
          throw const LlmConnectorAuthenticationRequired();
        }
        throw const FormatException();
      }
      final events = vercelV0
          ? AccountSse.vercelV0.decode(stream!)
          : decodeT3Web(stream!);
      await for (final event in events) {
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
      throw StateError(vercelV0 ? 'v0 chat failed' : 'T3 chat failed');
    }
  }

  return events();
}
