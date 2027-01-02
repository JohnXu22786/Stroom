import 'dart:convert';

import 'package:dio/dio.dart';

import 'chatplayground_text.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

enum ChatPlaygroundEndpoint { azure, lmsys }

typedef ChatPlaygroundBot = ({String model, ChatPlaygroundEndpoint endpoint});

String chatPlaygroundRoute(String id, ChatPlaygroundBot bot) => base64Url
    .encode(utf8.encode(jsonEncode([id, bot.model, bot.endpoint.name])));

Stream<String> sendChatPlaygroundRoute({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() credential,
  required String route,
  required List<Map<String, String>> messages,
}) {
  final parts = jsonDecode(utf8.decode(base64Url.decode(route)));
  if (parts is! List || parts.length != 3 || parts.any((p) => p is! String)) {
    throw const FormatException();
  }
  return _streamChatPlayground(
    client: client,
    token: token,
    credential: credential,
    endpoint: ChatPlaygroundEndpoint.values.byName(parts[2]),
    botId: parts[0],
    model: parts[1],
    messages: messages,
    requireExplicitEndpoint: true,
  );
}

/// Only caller-verified mappings may fill in an omitted endpoint.
Map<String, ChatPlaygroundBot> chatPlaygroundCatalog(
  Object? raw, {
  Map<String, ChatPlaygroundBot> verified = const {},
}) {
  final rows = raw is Map ? raw['data'] ?? raw['models'] : raw;
  if (rows is! List) throw const FormatException();
  final seen = <String>{};
  final bots = <String, ChatPlaygroundBot>{};
  for (final row in rows.whereType<Map>()) {
    final id = row['botId'];
    if (id is! String || id.isEmpty || id.trim() != id) continue;
    if (!seen.add(id)) {
      bots.remove(id);
      continue;
    }
    final model = row['modelName'];
    if (model is! String ||
        model.isEmpty ||
        model.trim() != model ||
        row['group'] != 'chat' ||
        (row.containsKey('active') && row['active'] != true) ||
        (row.containsKey('premiumOnly') && row['premiumOnly'] != false)) {
      continue;
    }
    final known = verified[id];
    final endpoint = row.containsKey('endpoint')
        ? ChatPlaygroundEndpoint.values
            .where((e) => e.name == row['endpoint'])
            .firstOrNull
        : known?.endpoint;
    if (endpoint == null) continue;
    final bot = (model: model, endpoint: endpoint);
    if (known == null || known == bot) bots[id] = bot;
  }
  return bots;
}

Future<Map<String, ChatPlaygroundBot>> listChatPlaygroundModels({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() credential,
}) =>
    _withCatalog(client, token, credential, (bots, _, _, _) async => bots);

/// The caller supplies a verified bot mapping and an account-scoped client.
Future<String> sendChatPlayground({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() credential,
  required ChatPlaygroundEndpoint endpoint,
  required String botId,
  required String model,
  required List<Map<String, String>> messages,
  bool requireExplicitEndpoint = false,
}) =>
    _streamChatPlayground(
      client: client,
      token: token,
      credential: credential,
      endpoint: endpoint,
      botId: botId,
      model: model,
      messages: messages,
      requireExplicitEndpoint: requireExplicitEndpoint,
      streaming: false,
    ).join();
Stream<String> _streamChatPlayground({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() credential,
  required ChatPlaygroundEndpoint endpoint,
  required String botId,
  required String model,
  required List<Map<String, String>> messages,
  bool requireExplicitEndpoint = false,
  bool streaming = true,
}) async* {
  if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  final body = chatPlaygroundRequest(
    botId: botId,
    model: model,
    messages: messages,
  );
  final selected = (model: model, endpoint: endpoint);
  body['stream'] = streaming;
  final chunks = await _withCatalog(client, token, credential, (
    bots,
    options,
    validate,
    check,
  ) async {
    if (bots[botId] != selected) throw const FormatException();
    final reply = await client.post<ResponseBody>(
      '$_base/chat/${endpoint.name}',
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
    return chatPlaygroundChunks(stream!, chatId: body['chatId']! as String);
  }, verified: requireExplicitEndpoint ? const {} : {botId: selected});
  try {
    await for (final text in chunks) {
      if (token.isCancelled) throw const LlmConnectorRequestCancelled();
      yield text;
    }
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  } catch (_) {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
    throw StateError('ChatPlayground request failed');
  }
}

const _base = 'https://app.chatplayground.ai/api';
Future<T> _withCatalog<T>(
  Dio client,
  CancelToken token,
  Future<String> Function() credential,
  Future<T> Function(
    Map<String, ChatPlaygroundBot>,
    Options Function(ResponseType),
    void Function(int?),
    void Function(),
  ) use, {
  Map<String, ChatPlaygroundBot> verified = const {},
}) async {
  void check() {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  check();
  try {
    final secret = await credential();
    check();
    if (secret.isEmpty || secret.contains(RegExp(r'\s'))) {
      throw const LlmConnectorAuthenticationRequired();
    }
    Options options(ResponseType type) => Options(
          responseType: type,
          contentType:
              type == ResponseType.stream ? 'text/plain;charset=UTF-8' : null,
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
      '$_base/models',
      cancelToken: token,
      options: options(ResponseType.json),
    );
    validate(catalog.statusCode);
    final bots = chatPlaygroundCatalog(catalog.data, verified: verified);
    final current = await credential();
    check();
    if (current != secret) throw const LlmConnectorAuthenticationRequired();
    return await use(bots, options, validate, check);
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
