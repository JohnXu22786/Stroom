import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../providers/poe_web_response.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';
import 'llm_connector_service.dart';
import 'poe_web_turn.dart';

/// Caller owns the dedicated website client and supplies the verified state.
Future<String> sendPoeWeb({
  required Dio client,
  required String cookie,
  required String bot,
  required Set<String> grantedBots,
  required List<Map<String, Object?>> messages,
  required String completedState,
  required CancelToken token,
}) async {
  void check() {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  check();
  if (!LlmConnectorRegistry.acceptsCookieValue(cookie) ||
      !cookie.startsWith('p-b=') ||
      cookie.contains(';') ||
      cookie.substring(4).trim().isEmpty) {
    throw const LlmConnectorAuthenticationRequired();
  }
  if (completedState.trim().isEmpty) {
    throw StateError('Missing Poe completion state');
  }
  final body = poeWebTurn(
    bot: bot,
    grantedBots: grantedBots,
    messages: messages,
  );
  const origin = 'https://www.poe.com';
  try {
    final response = await client.post<ResponseBody>(
      '$origin/api/gql_POST',
      data: body,
      cancelToken: token,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: false,
        receiveTimeout: const Duration(minutes: 2),
        validateStatus: (_) => true,
        contentType: 'application/json',
        headers: {
          'Cookie': cookie,
          'Origin': origin,
          'Referer': '$origin/',
          'Accept': 'application/json',
        },
      ),
    );
    final stream = response.data?.stream;
    final mime = response.headers['content-type'];
    if (token.isCancelled ||
        response.statusCode != 200 ||
        stream == null ||
        mime == null ||
        mime.length != 1 ||
        mime.single.split(';').first.trim().toLowerCase() !=
            'application/json') {
      await stream?.listen(null).cancel();
      check();
      if (response.statusCode == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      throw StateError('Unexpected Poe response');
    }
    final bytes = BytesBuilder(copy: false);
    final chunks = StreamIterator(stream);
    final cancellation = token.whenCancel.asStream().listen((_) {
      // A transport close failure must not mask the user's cancellation.
      unawaited(chunks.cancel().catchError((Object _) {}));
    });
    try {
      while (await chunks.moveNext()) {
        check();
        final chunk = chunks.current;
        if (bytes.length + chunk.length > 8 * 1024 * 1024) {
          throw StateError('Oversized Poe response');
        }
        bytes.add(chunk);
      }
    } finally {
      await cancellation.cancel();
      await chunks.cancel();
    }
    check();
    return poeWebText(
      jsonDecode(utf8.decode(bytes.takeBytes())),
      completedState: completedState,
    );
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } on DioException catch (e) {
    check();
    if (e.response?.statusCode == 401) {
      throw const LlmConnectorAuthenticationRequired();
    }
    throw StateError('Poe website transport failed');
  } catch (_) {
    check();
    throw StateError('Poe website request failed');
  }
}
