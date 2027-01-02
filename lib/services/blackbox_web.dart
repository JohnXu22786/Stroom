import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_stream_event.dart';
import 'llm_connector_cancellation.dart';

const blackboxBase = 'https://app.blackbox.ai/api';
const blackboxModel = 'blackbox-default';

({String cookie, String validation})? blackboxSession(String value) {
  final parts = value.split(';').map((e) => e.trim()).toList();
  if (parts.length > 2) return null;
  final cookies = parts.where(
    (p) => RegExp(r'^(?:__Secure-)?next-auth[.]session-token=\S+$').hasMatch(p),
  );
  final validation = parts.where((p) => RegExp(r'^validated=\S+$').hasMatch(p));
  if (cookies.length != 1 || validation.length != parts.length - 1) return null;
  return (
    cookie: cookies.single,
    validation: validation.isEmpty ? '' : validation.single.substring(10)
  );
}

// OmniRoute blackbox-web.ts generates a fresh UUID per request when unset.
String blackboxValidation(
  String saved, {
  String configured =
      const String.fromEnvironment('BLACKBOX_WEB_VALIDATED_TOKEN'),
}) {
  if (configured.trim().isNotEmpty) return configured.trim();
  return saved.isEmpty ? const Uuid().v4() : saved;
}

Stream<AIStreamEvent> sendBlackbox({
  required Dio client,
  required String secret,
  required CancelToken token,
  required List<Map<String, String>> messages,
}) async* {
  final session = blackboxSession(secret);
  if (session == null) throw const FormatException();
  final id = const Uuid().v4();
  final response = await client.post<ResponseBody>(
    '$blackboxBase/chat',
    cancelToken: token,
    options: Options(
      followRedirects: false,
      responseType: ResponseType.stream,
      validateStatus: (s) => s == 200 || s == 403,
      headers: {
        'Cookie': session.cookie,
        'Origin': 'https://app.blackbox.ai',
        'Referer': 'https://app.blackbox.ai/chat/$id',
      },
    ),
    data: {
      'messages': messages,
      'id': id,
      'validated': blackboxValidation(session.validation),
      'userSelectedModel': null,
      'userSelectedAgent': 'VscodeAgent',
      'codeModelMode': true,
      'maxTokens': 1024,
      'isMemoryEnabled': false,
      'imageGenerationMode': false,
      'codeInterpreterMode': false,
      'deepSearchMode': false,
      'webSearchModePrompt': false,
    },
  );
  final stream = response.data!.stream;
  if (response.statusCode == 403) {
    final error = <int>[];
    await for (final chunk in cancellableResponse(stream, token)) {
      if (error.length + chunk.length > 65536) break;
      error.addAll(chunk);
    }
    final message = utf8.decode(error, allowMalformed: true).toLowerCase();
    if (message.contains('invalid validated') ||
        message.contains('validation token') ||
        message.contains('invalid token')) {
      // A rejected request field does not imply the account needs a new login.
      throw const FormatException();
    }
    throw DioException.badResponse(
        statusCode: 403,
        requestOptions: response.requestOptions,
        response: response);
  }
  if (response.statusCode != 200 ||
      response.headers
              .value('content-type')
              ?.split(';')
              .first
              .trim()
              .toLowerCase() !=
          'text/plain') {
    await stream.listen(null).cancel();
    throw const FormatException();
  }
  final bytes = <int>[];
  await for (final chunk in cancellableResponse(stream, token)) {
    if (bytes.length + chunk.length > 8 * 1024 * 1024)
      throw const FormatException();
    bytes.addAll(chunk);
  }
  final text = utf8.decode(bytes).trim();
  if (text.isEmpty || text.toLowerCase().contains('invalid validated token'))
    throw const FormatException();
  yield AIStreamEvent(text);
}
