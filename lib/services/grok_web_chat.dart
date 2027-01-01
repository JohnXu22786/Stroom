import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/grok_web_stream.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

const grokBase = 'https://grok.com/rest/app-chat';
const grokModes = {'fast', 'expert', 'heavy'};
bool validGrokCookie(String session) {
  if (session.length > 8192) {
    return false;
  }
  final names = <String>{};
  for (final pair in session.split(RegExp(r'; ?'))) {
    final match = RegExp(r'^(sso|sso-rw)=[A-Za-z0-9._~-]+$').firstMatch(pair);
    if (match == null || !names.add(match[1]!)) {
      return false;
    }
  }
  return names.contains('sso');
}

Stream<AIStreamEvent> sendGrokWeb({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() cookie,
  required String model,
  required String query,
  void Function()? onUnauthorized,
}) {
  if (!grokModes.contains(model) || query.trim().isEmpty) {
    throw const FormatException();
  }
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
      if (!validGrokCookie(session)) {
        throw const LlmConnectorAuthenticationRequired();
      }
      const origin = 'https://grok.com';
      final response = await client.post<ResponseBody>(
        '$grokBase/conversations/new',
        data: {
          'temporary': true,
          'modeId': model,
          'message': query,
          'fileAttachments': [],
          'imageAttachments': [],
          'disableSearch': true,
          'enableImageGeneration': false,
          'returnImageBytes': false,
          'enableImageStreaming': false,
          'imageGenerationCount': 0,
          'disableMemory': true,
          'sendFinalMetadata': true,
          'isAsyncChat': false,
          'disableSelfHarmShortCircuit': false,
        },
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
            'Accept': 'application/x-ndjson, application/json',
          },
        ),
      );
      final stream = response.data?.stream;
      final type = response.headers['content-type'];
      if (token.isCancelled ||
          response.statusCode != 200 ||
          type == null ||
          type.length != 1 ||
          !const {
            'application/json',
            'application/x-ndjson',
            'application/jsonl',
          }.contains(type.single.split(';').first.trim().toLowerCase())) {
        await stream?.listen(null).cancel();
        check();
        if (response.statusCode == 401) {
          onUnauthorized?.call();
          throw const LlmConnectorAuthenticationRequired();
        }
        throw const FormatException();
      }
      await for (final event in decodeGrokWeb(stream!)) {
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
      throw StateError('Grok query failed');
    }
  }

  return events();
}
