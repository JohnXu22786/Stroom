import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/conol_stream.dart';
import 'llm_output_modalities.dart';

const conolBase = 'https://conol.ai/api';
typedef ConolHeaders = Future<Map<String, String>> Function();

String conolPrompt(Map body) {
  requireTextOutput(body);
  bool hasFiles(Map fields) =>
      const ['attachments', 'files', 'ref_file_ids'].any((key) {
        final value = fields[key];
        return value != null && (value is! List || value.isNotEmpty);
      });
  final messages = body['messages'];
  if (messages is! List ||
      hasFiles(body) ||
      body['functions'] != null ||
      body['tool_choice'] != null ||
      (body['tools'] != null &&
          (body['tools'] is! List || body['tools'].isNotEmpty))) {
    throw const FormatException('Expected Conol text');
  }
  final turns = <String>[];
  var user = false;
  for (final m in messages) {
    if (m is! Map ||
        !const {
          'user',
          'system',
          'developer',
          'assistant',
        }.contains(m['role']) ||
        m['content'] is! String ||
        hasFiles(m) ||
        m['tool_calls'] != null ||
        m['function_call'] != null) {
      throw const FormatException('Unsupported Conol message');
    }
    if (m['role'] == 'user') user = true;
    turns.add(
      messages.length == 1 ? m['content'] : '${m['role']}: ${m['content']}',
    );
  }
  if (!user) throw const FormatException('Missing user message');
  return turns.join('\n\n');
}

/// Only use account-provided models. Static candidates cannot prove access.
Future<Map<String, Set<String>>> discoverConolModels(
  Dio client,
  CancelToken token, {
  ConolHeaders? headers,
}) async {
  final response = await client.get<Object?>(
    'https://conol.ai/api/agent-servers',
    cancelToken: token,
    options: Options(followRedirects: false, headers: await headers?.call()),
  );
  final root = response.data;
  final servers = root is Map ? root['agentServers'] ?? root['servers'] : root;
  final server = servers is List ? servers.whereType<Map>().firstOrNull : null;
  final caps = server?['capabilities'];
  final agents = caps is Map ? caps['agents'] : null;
  final candidates = agents is List ? agents.whereType<Map>() : const <Map>[];
  final agent =
      candidates.where((a) => a['name'] == caps['defaultAgent']).firstOrNull ??
          candidates.firstOrNull;
  final models = agent?['models'] ?? server?['models'];
  final catalog = <String, Set<String>>{};
  if (response.statusCode == 200 && models is List) {
    for (final item in models) {
      final id = item is Map
          ? item['id'] ?? item['modelId'] ?? item['value'] ?? item['name']
          : item;
      if (id is! String || id.trim().isEmpty) continue;
      final efforts = item is Map ? item['efforts'] : null;
      catalog.putIfAbsent(
        id,
        () =>
            efforts is List ? efforts.whereType<String>().toSet() : <String>{},
      );
    }
  }
  if (catalog.isEmpty) throw StateError('Missing Conol catalog');
  return catalog;
}

/// A single text turn in a fresh Conol session. No cross-account bindings.
Stream<AIStreamEvent> sendConol({
  required Dio authorizedClient,
  required String prompt,
  required CancelToken cancelToken,
  String timezone = 'UTC',
  String? model,
  String? effort,
  ConolHeaders? headers,
}) async* {
  if (prompt.trim().isEmpty) throw const FormatException('Empty Conol prompt');
  if (model != null || effort != null) {
    final catalog = await discoverConolModels(
      authorizedClient,
      cancelToken,
      headers: headers,
    );
    if (!catalog.containsKey(model) ||
        (effort != null && !catalog[model]!.contains(effort))) {
      throw StateError('Unavailable Conol selection');
    }
  }
  const root = 'https://conol.ai/api/sessions';
  Future<Response<Object?>> post(String url, Map<String, Object?> body) async {
    final response = await authorizedClient.post<Object?>(
      url,
      data: body,
      cancelToken: cancelToken,
      options: Options(followRedirects: false, headers: await headers?.call()),
    );
    if ((response.statusCode ?? 0) ~/ 100 != 2) {
      throw StateError('Conol submission failed');
    }
    return response;
  }

  final created = await post(root, {
    'source': {'type': 'home'},
    'messages': [],
    'timezone': timezone,
  });
  final data = created.data;
  final id = data is Map ? data['sessionId'] : null;
  if (id is! String || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
    throw StateError('Invalid Conol session');
  }
  if (model != null) {
    for (final settings in <Map<String, Object?>>[
      {'modelPreset': 'pro', 'hasImageHistory': false},
      {'agentModel': model, 'agentEffort': null},
      if (effort != null) {'agentEffort': effort},
    ]) {
      final ack = (await post('$root/$id/model', settings)).data;
      if (ack is! Map || ack['ok'] != true || ack['modelDowngraded'] == true) {
        throw StateError('Conol model change failed');
      }
    }
  }
  final url = '$root/$id/messages';
  await post(url, {
    'messages': [
      {'type': 'text', 'content': prompt},
    ],
    'timezone': timezone,
  });
  final response = await authorizedClient.get<ResponseBody>(
    '$url?logDeltas=1',
    cancelToken: cancelToken,
    options: Options(
      followRedirects: false,
      responseType: ResponseType.stream,
      headers: {
        ...?await headers?.call(),
        'Accept': 'text/event-stream, application/x-ndjson',
      },
    ),
  );
  final media = response.headers
      .value('content-type')
      ?.split(';')
      .first
      .trim()
      .toLowerCase();
  final stream = response.data?.stream;
  if (response.statusCode != 200 ||
      stream == null ||
      !const {'text/event-stream', 'application/x-ndjson'}.contains(media)) {
    await stream?.listen(null).cancel();
    throw StateError('Expected Conol response stream');
  }
  yield* decodeConol(stream.cast<List<int>>());
}
