import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/venice_web_stream.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

/// Routing metadata only. Venice authenticates the token.
String veniceSubject(String jwt) {
  try {
    final parts = jwt.split('.');
    if (jwt.length <= 16384 &&
        parts.length == 3 &&
        parts.every((p) => RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(p))) {
      final data = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (data is Map) {
        final id = data['sub'];
        final exp = data['exp'];
        if (id is String &&
            id.trim().isNotEmpty &&
            exp is int &&
            exp > DateTime.now().millisecondsSinceEpoch ~/ 1000) {
          return id;
        }
      }
    }
  } on FormatException {
    /* Do not expose tokens. */
  }
  throw const LlmConnectorAuthenticationRequired();
}

Stream<AIStreamEvent> sendVeniceWeb({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() credential,
  required String model,
  required Set<String> grantedModels,
  required List<Map<String, String>> messages,
  void Function()? onUnauthorized,
}) {
  if (model.trim().isEmpty ||
      !grantedModels.contains(model) ||
      messages.isEmpty ||
      messages.last['role'] != 'user' ||
      messages.any(
        (m) =>
            m.length != 2 ||
            !const {'user', 'assistant', 'system'}.contains(m['role']) ||
            (m['content'] ?? '').trim().isEmpty,
      )) {
    throw const FormatException();
  }
  final prompt = messages.map((m) => Map<String, String>.of(m)).toList();
  void check() {
    if (token.isCancelled) {
      throw const LlmConnectorRequestCancelled();
    }
  }

  Stream<AIStreamEvent> events() async* {
    check();
    try {
      final jwt = await credential();
      check();
      final userId = veniceSubject(jwt);
      final random = Random.secure();
      const origin = 'https://venice.ai';
      final response = await client.post<ResponseBody>(
        'https://outerface.venice.ai/api/inference/chat',
        cancelToken: token,
        data: {
          'modelId': model,
          'prompt': prompt,
          'reasoning': false,
          'temperature': 0.7,
          'topP': 0.9,
          'requestId': List.generate(
            7,
            (_) => random.nextInt(36).toRadixString(36),
          ).join(),
          'userId': userId,
          'simpleMode': false,
          'includeVeniceSystemPrompt': false,
          'webEnabled': false,
          'webScrapeEnabled': false,
          'xSearchEnabled': false,
          'conversationType': 'text',
          'enableLargeContextChat': false,
          'isCharacter': false,
          'clientProcessingTime': 0,
        },
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          contentType: 'application/json',
          headers: {
            'Origin': origin,
            'Referer': '$origin/',
            'Authorization': 'Bearer $jwt',
            'x-venice-request-timestamp-ms': DateTime.now()
                .millisecondsSinceEpoch
                .toString(),
            'x-venice-version': 'interface@web',
            'x-venice-middleface-version': 'outerface@web',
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
            'text/html',
          }.contains(type.single.split(';').first.trim().toLowerCase())) {
        await stream?.listen(null).cancel();
        check();
        if (response.statusCode == 401) {
          onUnauthorized?.call();
          throw const LlmConnectorAuthenticationRequired();
        }
        throw const FormatException();
      }
      await for (final event in decodeVeniceWeb(stream!)) {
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
      throw StateError('Venice query failed');
    }
  }

  return events();
}
