import 'dart:convert';

import 'package:dio/dio.dart';

import 'chatplayground_text.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

enum ChatPlaygroundEndpoint { azure, lmsys }

/// The caller supplies a verified bot mapping and an account-scoped client.
Future<String> sendChatPlayground({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() credential,
  required ChatPlaygroundEndpoint endpoint,
  required String botId,
  required String model,
  required List<Map<String, String>> messages,
}) async {
  const base = 'https://app.chatplayground.ai/api';
  void check() {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  check();
  final body = chatPlaygroundRequest(
    botId: botId,
    model: model,
    messages: messages,
  );
  try {
    final secret = await credential();
    check();
    if (secret.isEmpty || secret.contains(RegExp(r'\s'))) {
      throw const LlmConnectorAuthenticationRequired();
    }
    Options options(ResponseType type) => Options(
      responseType: type,
      contentType: type == ResponseType.stream
          ? 'text/plain;charset=UTF-8'
          : null,
      headers: {
        'Authorization': 'Bearer $secret',
        'Origin': 'https://app.chatplayground.ai',
        'Referer': 'https://app.chatplayground.ai/',
      },
      followRedirects: false,
      validateStatus: (_) => true,
    );
    void validate(int? status) {
      check();
      if (status == 401) throw const LlmConnectorAuthenticationRequired();
      if (status != 200) throw const FormatException();
    }

    final catalog = await client.get<Object?>(
      '$base/models',
      cancelToken: token,
      options: options(ResponseType.json),
    );
    validate(catalog.statusCode);
    final raw = catalog.data;
    final rows = raw is Map ? raw['data'] ?? raw['models'] : raw;
    final bot = (rows as List).whereType<Map>().singleWhere(
      (row) => row['botId'] == botId,
    );
    if (bot['modelName'] != model ||
        bot['group'] != 'chat' ||
        (bot.containsKey('active') && bot['active'] != true) ||
        (bot.containsKey('premiumOnly') && bot['premiumOnly'] != false) ||
        (bot.containsKey('endpoint') && bot['endpoint'] != endpoint.name)) {
      throw const FormatException();
    }
    final current = await credential();
    check();
    if (current != secret) throw const LlmConnectorAuthenticationRequired();
    final reply = await client.post<ResponseBody>(
      '$base/chat/${endpoint.name}',
      data: jsonEncode(body),
      cancelToken: token,
      options: options(ResponseType.stream),
    );
    final stream = reply.data?.stream;
    if (token.isCancelled ||
        reply.statusCode != 200 ||
        reply.headers
                .value('content-type')
                ?.split(';')
                .first
                .trim()
                .toLowerCase() !=
            'text/plain') {
      await stream?.listen(null).cancel();
      validate(reply.statusCode);
      throw const FormatException();
    }
    final text = await chatPlaygroundText(
      stream!,
      chatId: body['chatId']! as String,
    );
    check();
    return text;
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } catch (error) {
    check();
    if (error is DioException && error.response?.statusCode == 401) {
      throw const LlmConnectorAuthenticationRequired();
    }
    throw StateError('ChatPlayground request failed');
  }
}
