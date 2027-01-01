import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/llm_account.dart';
import 'llm_connector_service.dart';
import 'personal_oauth_exchange.dart';
import 'personal_sse.dart';

/// The per-user endpoint is independent of Code Assist and paid API projects.
class PersonalGoogleUltra extends PersonalOAuthExchange {
  PersonalGoogleUltra(
      super.clientId, super.http, this.desktopClientSecret, this.version);

  @override
  final String desktopClientSecret;
  final String version;
  @override
  String get provider => 'google-ultra';
  @override
  Uri get authorizationEndpoint =>
      Uri.https('accounts.google.com', '/o/oauth2/v2/auth');
  @override
  String get scope => 'openid https://www.googleapis.com/auth/userinfo.email '
      'https://www.googleapis.com/auth/generative-language.peruserquota';

  static const _host = 'generativelanguage.googleapis.com';
  static const catalog = {
    'gemini-4-hydrogen',
    'gemini-4-carbon',
    'gemini-4-neon',
    'gemini-3.5-flash-lite',
    'gemini-flash-lite-latest',
  };

  ({String token, DateTime expires}) _grant(String credential) {
    final data = jsonDecode(credential);
    if (data is! Map ||
        data['client_id'] != clientId ||
        data['provider'] != provider) {
      throw const LlmAccountConnectorException();
    }
    final token = data['access_token'];
    final expires = DateTime.tryParse('${data['expires_at']}');
    if (token is! String ||
        token.isEmpty ||
        RegExp(r'\s').hasMatch(token) ||
        expires == null ||
        !expires.isAfter(DateTime.now())) {
      throw const LlmAccountConnectorException();
    }
    return (token: token, expires: expires);
  }

  Map<String, String> _headers(String token) => {
        'Authorization': 'Bearer $token',
        'x-goog-api-client': version,
        'User-Agent': version,
      };

  @override
  Future<PersonalAccess> inspect(String credential) async {
    final grant = _grant(credential);
    final options =
        Options(headers: _headers(grant.token), followRedirects: false);
    final identity = await inspectResponse(http.getUri<Map>(
      Uri.https('openidconnect.googleapis.com', '/v1/userinfo'),
      options: options,
    ));
    final subject = identity.data?['sub'];
    if (identity.statusCode != 200 ||
        subject is! String ||
        subject.trim().isEmpty) {
      throw const LlmAccountConnectorException();
    }
    final access = await inspectResponse(http.getUri<Map>(
      Uri.https(_host, '/v1alpha:getUsagePerUserQuota'),
      options: options,
    ));
    final remaining = num.tryParse('${access.data?['remainingPercentage']}');
    if (access.statusCode != 200 ||
        remaining == null ||
        !remaining.isFinite ||
        remaining < 0 ||
        remaining > 100) {
      throw const LlmAccountConnectorException();
    }
    return PersonalAccess(
      subject: subject,
      expiresAt: grant.expires,
      personalInference: true,
      models: [
        for (final id in catalog)
          LlmUpstreamModel(
            id: id,
            upstreamModelId: id,
            displayName: id,
            config: const {'catalogSource': 'provider_model_registry'},
            capabilities: const {
              'chat': true,
              'streaming': true,
              'vision': true,
              'tools': true
            },
          ),
      ],
    );
  }

  static Map<String, dynamic> request(String model, Map body) {
    final messages = body['messages'];
    final rawTools = body['tools'] ?? const [];
    if (!catalog.contains(model) || messages is! List || rawTools is! List) {
      throw const InvalidPersonalRequest();
    }
    final tools = <Map<String, dynamic>>[];
    for (final tool in rawTools) {
      final fn = tool is Map ? tool['function'] : null;
      if (fn is! Map ||
          fn['name'] is! String ||
          fn['name'].isEmpty ||
          (fn['parameters'] != null && fn['parameters'] is! Map))
        throw const InvalidPersonalRequest();
      tools.add({
        'type': 'function',
        'name': fn['name'],
        if (fn['description'] is String) 'description': fn['description'],
        if (fn['parameters'] is Map) 'parameters': fn['parameters'],
      });
    }
    final choice = body['tool_choice'];
    final named = choice is Map ? (choice['function']?['name']) : null;
    if (choice != null &&
        !const {'none', 'auto', 'required'}.contains(choice) &&
        !tools.any((fn) => fn['name'] == named))
      throw const InvalidPersonalRequest();
    final system = <String>[];
    final steps = <Map<String, dynamic>>[];
    final names = <String, String>{};
    for (final message in messages) {
      if (message is! Map) throw const InvalidPersonalRequest();
      final content = message['content'];
      final calls = message['tool_calls'] ?? const [];
      if (calls is! List ||
          (calls.isNotEmpty && message['role'] != 'assistant')) {
        throw const InvalidPersonalRequest();
      }
      if (message['role'] == 'tool') {
        final id = message['tool_call_id'];
        final name = names.remove(id);
        if (name == null || content is! String)
          throw const InvalidPersonalRequest();
        Object? result = content;
        if (content.trimLeft().startsWith('{') ||
            content.trimLeft().startsWith('[')) {
          try {
            result = jsonDecode(content);
          } on FormatException {/* Keep plain text. */}
        }
        steps.add({
          'type': 'function_result',
          'call_id': id,
          'name': name,
          'result': result
        });
        continue;
      }
      final blocks = content is String
          ? [
              {'type': 'text', 'text': content}
            ]
          : content ?? const [];
      if (blocks is! List || (blocks.isEmpty && calls.isEmpty))
        throw const InvalidPersonalRequest();
      final text = <Map<String, String>>[];
      for (final block in blocks) {
        if (block is Map &&
            block['type'] == 'image_url' &&
            message['role'] == 'user') {
          final image = block['image_url'];
          final url = image is Map ? image['url'] : null;
          final match = url is String
              ? RegExp(
                  r'^data:(image/(?:png|jpeg|webp|heic|heif|gif|bmp|tiff));base64,([A-Za-z0-9+/]+=*)$',
                ).firstMatch(url)
              : null;
          if (match == null) throw const InvalidPersonalRequest();
          try {
            base64Decode(match[2]!);
          } on FormatException {
            throw const InvalidPersonalRequest();
          }
          text.add(
              {'type': 'image', 'mime_type': match[1]!, 'data': match[2]!});
          continue;
        }
        if (block is! Map ||
            block['type'] != 'text' ||
            block['text'] is! String) {
          throw const InvalidPersonalRequest();
        }
        text.add({'type': 'text', 'text': block['text'] as String});
      }
      final role = message['role'];
      if (role == 'system' || role == 'developer') {
        system.add(text.map((part) => part['text']).join(''));
      } else if (role == 'user' || role == 'assistant') {
        if (role == 'user' &&
            steps.isNotEmpty &&
            steps.last['type'] == 'user_input') {
          (steps.last['content'] as List).addAll(text);
        } else if (text.isNotEmpty) {
          steps.add({
            'type': role == 'user' ? 'user_input' : 'model_output',
            'content': text
          });
        }
        for (final call in calls) {
          final id = call is Map ? call['id'] : null;
          final fn = call is Map ? call['function'] : null;
          if (id is! String ||
              id.isEmpty ||
              names.containsKey(id) ||
              fn is! Map ||
              fn['name'] is! String ||
              fn['name'].isEmpty) throw const InvalidPersonalRequest();
          final raw = fn['arguments'];
          final Object? arguments;
          try {
            arguments = raw is String ? jsonDecode(raw) : raw;
          } on FormatException {
            throw const InvalidPersonalRequest();
          }
          if (arguments is! Map) throw const InvalidPersonalRequest();
          names[id] = fn['name'];
          final signature =
              call['extra_content']?['google']?['thought_signature'];
          if (signature is String && signature.isNotEmpty) {
            steps.add({'type': 'thought', 'signature': signature});
          }
          steps.add({
            'type': 'function_call',
            'id': id,
            'name': fn['name'],
            'arguments': arguments
          });
        }
      } else {
        throw const InvalidPersonalRequest();
      }
    }
    if (steps.isEmpty || names.isNotEmpty) throw const InvalidPersonalRequest();
    final lite = model.contains('flash-lite');
    final carbon = model == 'gemini-4-carbon';
    final allowed = {
      'low',
      'medium',
      'high',
      if (lite) 'minimal',
      if (!lite && !carbon) 'xhigh'
    };
    final effort = body['reasoning_effort'];
    final level = allowed.contains(effort)
        ? effort
        : lite
            ? 'low'
            : carbon
                ? 'medium'
                : 'high';
    return {
      'model': model,
      'input': steps,
      'stream': true,
      'store': false,
      if (system.isNotEmpty) 'system_instruction': system.join('\n\n'),
      if (tools.isNotEmpty) 'tools': tools,
      'generation_config': {
        'thinking_level': level,
        'thinking_summaries': 'auto',
        if (tools.isNotEmpty && choice != null)
          'tool_choice': {
            'allowed_tools': {
              'mode': named != null || choice == 'required' ? 'any' : choice,
              if (named != null) 'tools': [named],
            }
          },
        if (body['temperature'] is num) 'temperature': body['temperature'],
        if (body['top_p'] is num) 'top_p': body['top_p'],
        if (body['max_tokens'] is int) 'max_output_tokens': body['max_tokens'],
      },
    };
  }

  @override
  Future<Object> submit(
    String credential,
    String model,
    Object? body, {
    required bool stream,
    required CancelToken? cancelToken,
  }) async {
    if (!stream || body is! Map) throw const InvalidPersonalRequest();
    final grant = _grant(credential);
    return decodeEvents(personalSse(
      endpoint: Uri.https(_host, '/v1beta/interactions:createPerUserQuota'),
      openClient: () => openTurn(_headers(grant.token)),
      body: request(model, body),
      cancelToken: cancelToken,
    ));
  }

  static Stream<List<int>> decodeEvents(Stream<List<int>> bytes) async* {
    final output = <int>{};
    final calls = <int, Map<String, dynamic>>{};
    String? signature;
    List<int> chunk(Map delta) {
      final value = jsonEncode({
        'choices': [
          {'index': 0, 'delta': delta}
        ]
      });
      return utf8.encode('data: $value\n\n');
    }

    var emitted = false;
    await for (final line
        in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final raw = line.substring(5).trim();
      if (raw.isEmpty) continue;
      if (raw == '[DONE]') break;
      final event = jsonDecode(raw);
      if (event is! Map || event['error'] != null)
        throw const FormatException();
      final type = event['event_type'];
      final index = event['index'] ?? 0;
      if (index is! int) throw const FormatException();
      if (type == 'step.start') {
        output.remove(index);
        final step = event['step'];
        if (step is! Map) throw const FormatException();
        if (step['type'] == 'model_output') output.add(index);
        if (step['type'] == 'thought' && step['signature'] is String)
          signature = step['signature'];
        if (step['type'] == 'function_call') {
          if (calls.containsKey(index) ||
              step['name'] is! String ||
              step['name'].isEmpty) {
            throw const FormatException();
          }
          final id = step['id'] ?? 'call_${calls.length}';
          if (id is! String || id.isEmpty) throw const FormatException();
          calls[index] = {
            'index': calls.length,
            'id': id,
            'type': 'function',
            if (signature != null)
              'extra_content': {
                'google': {'thought_signature': signature}
              },
            'function': <String, dynamic>{
              'name': step['name'],
              'arguments': step['arguments']
            },
            'parts': StringBuffer(),
          };
        }
      } else if (type == 'step.delta' &&
          event['delta']?['type'] == 'thought_signature') {
        signature = event['delta']['signature'] as String;
      } else if (type == 'step.delta' &&
          event['delta']?['type'] == 'arguments_delta') {
        final call = calls[index];
        final part = event['delta']['arguments'];
        if (call == null || part is! String) throw const FormatException();
        (call['parts'] as StringBuffer).write(part);
      } else if (type == 'step.delta' && output.contains(index)) {
        final delta = event['delta'];
        if (delta is! Map || delta['type'] != 'text') continue;
        final text = delta['text'];
        if (text is! String || text.isEmpty) continue;
        emitted = true;
        yield chunk({'content': text});
      } else if (type == 'interaction.completed' &&
          (emitted || calls.isNotEmpty) &&
          const {null, 'completed'}.contains(event['interaction']?['status']) &&
          event['error'] == null) {
        for (final call in calls.values) {
          final parts = call.remove('parts') as StringBuffer;
          final args = parts.isEmpty
              ? call['function']['arguments'] ?? {}
              : jsonDecode(parts.toString());
          if (args is! Map) throw const FormatException();
          call['function']['arguments'] = jsonEncode(args);
        }
        if (calls.isNotEmpty)
          yield chunk({'tool_calls': calls.values.toList()});
        final reason = calls.isEmpty ? 'stop' : 'tool_calls';
        yield utf8.encode(
            'data: {"choices":[{"index":0,"delta":{},"finish_reason":"$reason"}]}\n\ndata: [DONE]\n\n');
        return;
      } else if (type == 'error' ||
          type == 'interaction.failed' ||
          event['error'] != null) {
        throw StateError('Ultra interaction failed');
      }
    }
    throw StateError('Incomplete Ultra interaction');
  }
}
