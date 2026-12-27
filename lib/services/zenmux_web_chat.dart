import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/anthropic_chat_provider.dart';
import 'llm_connector_http_client.dart';
import 'llm_connector_service.dart';
import 'sse_data_line.dart';
import 'zenmux_studio_request.dart';

/// Text-only website subscription transport. Account eligibility must be
/// supplied by the caller, never inferred from a developer API model list.
Stream<AIStreamEvent> sendZenMuxWeb({
  required Dio client,
  required String cookie,
  required Set<String> eligibleModels,
  required String model,
  required String prompt,
  required CancelToken cancelToken,
}) async* {
  if (cancelToken.isCancelled) throw cancelToken.cancelError!;
  if (!LlmConnectorRegistry.acceptsCookieValue(cookie) ||
      model.trim().isEmpty ||
      !eligibleModels.contains(model) ||
      prompt.trim().isEmpty) {
    throw const LlmAccountConnectorException();
  }
  final studio = zenMuxStudioRequest(cookie);
  final request = CancelToken();
  cancelToken.whenCancel.then((_) => request.cancel());
  try {
    final response = await client.postUri<ResponseBody>(
      studio.uri,
      data: {
        'model': model,
        'stream': true,
        'max_tokens': 4096,
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': prompt},
            ],
          },
        ],
      },
      cancelToken: request,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.stream,
        headers: {'Cookie': cookie, ...studio.headers},
      ),
    );
    final stream = response.data?.stream;
    if (stream == null ||
        response.statusCode != 200 ||
        response.headers.value('content-type')?.split(';').first !=
            'text/event-stream') {
      await stream?.listen(null).cancel();
      if (response.statusCode == 401) throw const LlmConnectorAuthenticationRequired();
      throw StateError('Expected ZenMux stream');
    }
    final acc = AnthropicStreamAccumulator();
    var answered = false;
    await for (final line
        in stream
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      final data = sseDataLineValue(line);
      if (data == null || data.isEmpty) continue;
      final frame = jsonDecode(data);
      if (frame is! Map<String, dynamic> || frame['type'] == 'error') break;
      if (frame['type'] == 'message_stop') {
        if (answered) return;
        break;
      }
      for (final event in processAnthropicStreamData(frame, acc)) {
        if (!event.isReasoning && event.text.isNotEmpty) answered = true;
        yield event;
      }
    }
  } catch (error) {
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    if (error is LlmConnectorAuthenticationRequired ||
        (error is DioException && error.response?.statusCode == 401)) {
      throw const LlmConnectorAuthenticationRequired();
    }
    // Dio exceptions include the request URL and therefore the session token.
    throw StateError('ZenMux website request failed');
  } finally {
    request.cancel();
  }
  throw StateError('Incomplete ZenMux response');
}
