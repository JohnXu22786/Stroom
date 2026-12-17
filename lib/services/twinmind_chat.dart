import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/account_sse.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';
import 'twinmind_catalog.dart';

/// OmniRoute d1ba822 twinmind.ts. The caller owns the client and must
/// authorize both the catalog and chat origins for the same account.
Stream<AIStreamEvent> sendTwinMind({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() credential,
  required String model,
  required String prompt,
}) async* {
  void check() {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  check();
  if (prompt.trim().isEmpty || model.trim().isEmpty) {
    throw const FormatException('Missing TwinMind input');
  }
  try {
    final secret = await credential();
    Future<String> active() async {
      check();
      final current = await credential();
      check();
      if (current != secret) throw const LlmConnectorAuthenticationRequired();
      return current;
    }

    final models = await listTwinMindModels(client, token, active);
    if (!models.containsKey(model)) throw const FormatException();
    final bearer = await active();
    final response = await client.post<ResponseBody>(
      'https://api2.twinmind.com/api/v3/chat',
      cancelToken: token,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: false,
        validateStatus: (_) => true,
        headers: {
          'Authorization': 'Bearer $bearer',
          'Accept': 'text/event-stream',
        },
      ),
      data: {
        'type': 'app',
        'version': 1,
        'response_version': 1,
        'query': prompt,
        'model': {'model_name': model},
        'context': null,
        'client': {
          'platform': 'web',
          'timezone': 'UTC',
          'client_time': DateTime.now().toUtc().toIso8601String(),
          'locale': 'en',
        },
        'capabilities': {
          'allow_web_search': false,
          'allow_notes_access': false,
        },
        'mode': 'private',
      },
    );
    final stream = response.data?.stream;
    if (token.isCancelled ||
        response.statusCode != 200 ||
        stream == null ||
        response.headers
                .value('content-type')
                ?.split(';')
                .first
                .trim()
                .toLowerCase() !=
            'text/event-stream') {
      await stream?.listen(null).cancel();
      check();
      if (response.statusCode == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      throw const FormatException();
    }
    // Require an explicit terminal marker. A disconnected stream is ambiguous.
    await for (final event in AccountSse.twinMind.decode(stream)) {
      check();
      yield event;
    }
    check();
  } on LlmConnectorAuthenticationRequired {
    check();
    rethrow;
  } catch (error) {
    check();
    if (error is DioException && error.response?.statusCode == 401) {
      throw const LlmConnectorAuthenticationRequired();
    }
    throw StateError('TwinMind turn failed');
  }
}
