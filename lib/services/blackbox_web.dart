import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_stream_event.dart';
import 'llm_connector_cancellation.dart';

const blackboxBase = 'https://app.blackbox.ai/api';
const blackboxModel = 'blackbox-default';

({String cookie, String validation})? blackboxSession(String value) {
  final parts = value.split(';').map((e) => e.trim()).toList();
  if (parts.length != 2) return null;
  final cookies = parts.where(
    (p) => RegExp(r'^(?:__Secure-)?next-auth[.]session-token=\S+$').hasMatch(p),
  );
  final validation = parts.where((p) => RegExp(r'^validated=\S+$').hasMatch(p));
  if (cookies.length != 1 || validation.length != 1) return null;
  return (cookie: cookies.single, validation: validation.single.substring(10));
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
      validateStatus: (s) => s == 200,
      headers: {
        'Cookie': session.cookie,
        'Origin': 'https://app.blackbox.ai',
        'Referer': 'https://app.blackbox.ai/chat/$id',
      },
    ),
    data: {
      'messages': messages,
      'id': id,
      'validated': session.validation,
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
