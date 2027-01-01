import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_stream_event.dart';
import '../providers/account_sse.dart';

const innerAiBase = 'https://platformapi.innerai.com/api/v1';
const innerAiChatOrigin = 'https://chatapi.innerai.com';

String? innerAiToken(String cookie) =>
    RegExp(r'^token=([a-zA-Z0-9._~-]+)$').firstMatch(cookie)?.group(1);

/// Inner.ai website protocol from OmniRoute d1ba822. The callback supplies
/// only the authorized token value and confirms the account on every call.
class InnerAiChat {
  InnerAiChat(this._dio, this._token, this._credential);
  final Dio _dio;
  final CancelToken _token;
  final Future<String> Function() _credential;
  static const _platform = innerAiBase;

  Future<Options> _options(
    String expected, {
    String? email,
    bool stream = false,
  }) async {
    if (_token.isCancelled) throw StateError('Inner.ai cancelled');
    if (await _credential() != expected ||
        !RegExp(r'^[a-zA-Z0-9._~-]+$').hasMatch(expected)) {
      throw StateError('Invalid Inner.ai account');
    }
    return Options(
      followRedirects: false,
      validateStatus: (s) => s == 200,
      responseType: stream ? ResponseType.stream : ResponseType.json,
      headers: {
        'Cookie': 'token=$expected',
        'USER-TOKEN': expected,
        if (email != null) 'USER-EMAIL': email,
        if (stream) 'Accept': 'text/event-stream',
      },
    );
  }

  Future<({String email, Map<String, String> models})> _catalog(
    String expected,
  ) async {
    final profile = (await _dio.get<Object?>(
      '$_platform/users/profile',
      options: await _options(expected),
      cancelToken: _token,
    ))
        .data;
    if (profile is! Map) throw StateError('Invalid Inner.ai profile');
    final emails = {
      for (final o in [
        profile,
        profile['data'],
        profile['user'],
        profile['profile'],
      ])
        if (o is Map && o['email'] != null) o['email'],
    };
    final email = emails.length == 1 ? emails.single : null;
    if (email is! String || !RegExp(r'^[!-?A-~]+@[!-?A-~]+$').hasMatch(email)) {
      throw StateError('Invalid Inner.ai identity');
    }
    final catalog = (await _dio.get<Object?>(
      '$_platform/ai_models',
      options: await _options(expected, email: email),
      cancelToken: _token,
    ))
        .data;
    final rows =
        catalog is Map ? catalog['data'] ?? catalog['ai_models'] : catalog;
    if (rows is! List) throw StateError('Invalid Inner.ai models');
    final models = <String, String>{};
    for (final row in rows.whereType<Map>()) {
      if (row['enable'] != true ||
          row['visible'] != true ||
          [
            'unavailable_api',
            'pro_only',
            'ultra_only',
          ].any((key) => row.containsKey(key) && row[key] != false)) {
        continue;
      }
      final categories = row['ai_model_categories'];
      if (categories is! List ||
          !categories.whereType<Map>().any(
                (c) =>
                    (c['unique_identifier'] ?? c['name'])
                        .toString()
                        .toLowerCase() ==
                    'text',
              )) {
        continue;
      }
      final id = row['id'], model = row['llm_model'];
      if (id is! String ||
          id.trim().isEmpty ||
          model is! String ||
          model.trim().isEmpty ||
          models.containsKey(model)) {
        throw StateError('Ambiguous Inner.ai model');
      }
      models[model] = id;
    }
    if (models.isEmpty) throw StateError('No eligible Inner.ai models');
    return (email: email, models: models);
  }

  Future<List<String>> models() async =>
      (await _catalog(await _credential())).models.keys.toList();

  Stream<AIStreamEvent> send(String model, String prompt) async* {
    if (prompt.trim().isEmpty) throw ArgumentError('Empty Inner.ai input');
    final expected = await _credential();
    final catalog = await _catalog(expected);
    final id = catalog.models[model];
    if (id == null) throw StateError('Unavailable Inner.ai model');
    final reply = await _dio.post<ResponseBody>(
      '$innerAiChatOrigin/chat',
      options: await _options(expected, email: catalog.email, stream: true),
      cancelToken: _token,
      data: {
        'message': prompt,
        'session_id': const Uuid().v4(),
        'context_type': 'no_context',
        'ai_model': {'id': id, 'llm_model': model},
        'is_extension': false,
        'env': 'production',
        'temporary': true,
        'use_web_search': false,
        'knowledge_list': [],
      },
    );
    if (reply.headers
            .value('content-type')
            ?.split(';')
            .first
            .trim()
            .toLowerCase() !=
        'text/event-stream') {
      await reply.data?.stream.listen(null).cancel();
      throw StateError('Invalid Inner.ai response');
    }
    yield* AccountSse.innerAi.decode(reply.data!.stream);
  }
}
