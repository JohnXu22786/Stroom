import 'dart:convert';

import 'package:http/http.dart' as http;

import 'llm_connector_authentication.dart';

class PromptQlModel {
  final String reference;
  final String label;
  final String _configId;
  final String routeId;
  PromptQlModel._(this.reference, this.label, this._configId, String project)
      : routeId = base64Url.encode(
          utf8.encode(jsonEncode([project, reference, _configId])),
        );
}

/// One authenticated project per client. Protocol reference: OmniRoute d1ba822.
/// The caller owns the authorized HTTP client and its lifetime. No browser
/// session is imported and discovery never falls back to a static catalog.
class PromptQlChat {
  final http.Client _client;
  final String? _token;

  /// Local scope checks only. The playground validates the credential.
  static String projectFor(String token) {
    try {
      if (token.length <= 16384 &&
          RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$')
              .hasMatch(token)) {
        final body = jsonDecode(
          utf8.decode(
            base64Url.decode(base64Url.normalize(token.split('.')[1])),
          ),
        );
        if (body
            case {
              'iss': 'enrich-token',
              'exp': int exp,
              'https://promptql.hasura.io': {'x-hasura-project-id': String id},
            }) {
          if (exp > DateTime.now().millisecondsSinceEpoch ~/ 1000 + 30 &&
              id.isNotEmpty &&
              id == id.trim() &&
              (!body.containsKey('project_id') || body['project_id'] == id) &&
              (!body.containsKey('projectId') || body['projectId'] == id)) {
            return id;
          }
        }
      }
    } on FormatException {
      // Keep parser excerpts out of user-facing errors.
    }
    throw const LlmConnectorAuthenticationRequired();
  }

  PromptQlChat.playground(this._client, String token)
      : _token = token,
        projectId = projectFor(token),
        pollInterval = const Duration(seconds: 1),
        maxPolls = 90;
  final String projectId;
  final Duration pollInterval;
  final int maxPolls;
  int _generation = 0;
  List<PromptQlModel> _catalog = const [];
  PromptQlChat(
    this._client, {
    required this.projectId,
    this.pollInterval = const Duration(seconds: 1),
    this.maxPolls = 90,
  }) : _token = null;

  Future<Map> _request(
    String name,
    String query,
    Map<String, Object> variables,
  ) async {
    final request = http.Request(
      'POST',
      Uri.https(
        'data.prompt.ql.app',
        '/promptql/playground-v2-hge/v1/graphql',
      ),
    )
      ..followRedirects = false
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'operationName': name,
        'query': query,
        'variables': variables,
      });
    final token = _token;
    if (token != null) {
      if (projectFor(token) != projectId) {
        throw const LlmConnectorAuthenticationRequired();
      }
      request.headers['authorization'] = 'Bearer $token';
    }
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      if (const {200, 400, 403}.contains(response.statusCode)) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        final errors = body is Map ? body['errors'] : null;
        if (errors is List &&
            errors.any((error) {
              final extensions = error is Map ? error['extensions'] : null;
              return extensions is Map &&
                  const {'invalid-jwt', 'UNAUTHENTICATED'}
                      .contains(extensions['code']);
            })) {
          throw const LlmConnectorAuthenticationRequired();
        }
        if (response.statusCode == 200 &&
            body is Map &&
            errors == null &&
            body['data'] is Map) {
          return body['data'] as Map;
        }
      }
    } on LlmConnectorAuthenticationRequired {
      rethrow;
    } on Exception {
      // Parser and transport exceptions can include private response fragments.
      throw StateError('PromptQL request failed');
    }
    throw StateError('PromptQL request failed');
  }

  Future<List<PromptQlModel>> models() async {
    final generation = ++_generation;
    _catalog = const [];
    final models = await _fetchModels();
    if (generation != _generation) throw StateError('Stale PromptQL catalog');
    return _catalog = models;
  }

  Future<List<PromptQlModel>> _fetchModels() async {
    final data = await _request('FetchLlmConfigs', '''query FetchLlmConfigs {
      llm_config(where:{deleted_at:{_is_null:true}},order_by:{display_label:asc}) {
        id model_reference display_label
      }
    }''', {});
    final models = <PromptQlModel>[];
    final seen = <String>{};
    if (data['llm_config'] case List rows) {
      for (final row in rows) {
        if (row
            case {
              'id': String id,
              'model_reference': String reference,
              'display_label': String label,
            }) {
          if (id.trim().isEmpty ||
              reference.trim().isEmpty ||
              !seen.add(reference)) {
            throw StateError('Invalid PromptQL model');
          }
          models.add(PromptQlModel._(reference, label, id, projectId));
        }
      }
    }
    if (models.isEmpty) {
      throw StateError('PromptQL catalog unavailable');
    }
    return List.unmodifiable(models);
  }

  Future<String> complete(
    PromptQlModel model,
    String text, {
    bool Function()? cancelled,
  }) async {
    void check() {
      if (cancelled?.call() == true || !_catalog.contains(model)) {
        throw StateError('Inactive PromptQL selection');
      }
    }

    check();
    if (projectId.trim().isEmpty || text.trim().isEmpty) {
      throw ArgumentError('Missing project or message');
    }
    // Keep parallel turns independent. Only explicit refresh replaces selections.
    final current = await _fetchModels();
    check();
    if (!current.any(
      (m) => m.reference == model.reference && m._configId == model._configId,
    )) {
      throw StateError('PromptQL model changed');
    }
    final data = await _request(
      'StartThreadWithModel',
      r'''mutation StartThreadWithModel($message:String!,$projectId:String!,$llmConfigId:String!) {
      start_thread(message:$message,projectId:$projectId,llmConfigId:$llmConfigId,timezone:"UTC",roomless:true){
        thread_id thread_events {thread_event_id event_data}
      }
    }''',
      {'message': text, 'projectId': projectId, 'llmConfigId': model._configId},
    );
    check();
    if (data['start_thread']
        case {
          'thread_id': String thread,
          'thread_events': List initial,
        }) {
      var cursor = BigInt.zero;
      String? read(List rows) {
        String? answer;
        for (final row in rows) {
          if (row is! Map) throw StateError('Invalid PromptQL event');
          final id = BigInt.tryParse(row['thread_event_id'].toString());
          if (id == null || id <= cursor) {
            throw StateError('Invalid PromptQL cursor');
          }
          cursor = id;
          if (row['event_data'] case {'AgentMessage': final agent}) {
            final result = _answer(agent);
            if (result == null) continue;
            if (answer != null) throw StateError('Ambiguous PromptQL response');
            answer = result;
          }
        }
        return answer;
      }

      var result = read(initial);
      for (var poll = 0; result == null && poll < maxPolls; poll++) {
        await Future<void>.delayed(pollInterval);
        check();
        final batch = await _request(
          'QueryThreadEvents',
          r'''query QueryThreadEvents($thread_id:uuid!,$after_event_id:bigint!){
          thread_events(where:{thread_id:{_eq:$thread_id},thread_event_id:{_gt:$after_event_id}},order_by:{thread_event_id:asc}){thread_event_id event_data}
        }''',
          {'thread_id': thread, 'after_event_id': cursor.toString()},
        );
        check();
        if (batch['thread_events'] is! List) {
          throw StateError('Invalid PromptQL batch');
        }
        result = read(batch['thread_events'] as List);
      }
      if (result != null) return result;
    }
    throw StateError('Incomplete PromptQL response');
  }

  static String? _answer(Object? node) {
    final candidates = <String>[];
    String? structured(Object? value) {
      if (value case {'final_response': {'message': String text}}
          when text.trim().isNotEmpty) {
        return text;
      }
      if (value case {'response_text': String raw}) candidates.add(raw);
      final children = value is Map
          ? value.values
          : value is List
              ? value
              : const [];
      for (final child in children) {
        final result = structured(child);
        if (result != null) return result;
      }
      return null;
    }

    final message = structured(node);
    if (message != null) return message;
    final tag = RegExp(r'</?final_response>', caseSensitive: false);
    String? answer;
    for (final raw in candidates) {
      final tags = tag.allMatches(raw).take(3).toList();
      if (tags.isEmpty) continue;
      if (answer != null ||
          tags.length != 2 ||
          raw[tags.first.start + 1] == '/' ||
          raw[tags.last.start + 1] != '/') {
        throw StateError('Invalid PromptQL response tags');
      }
      answer = raw.substring(tags.first.end, tags.last.start).trim();
      if (answer.isEmpty) throw StateError('Empty PromptQL response');
    }
    return answer;
  }
}
