import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/llm_account.dart';
import 'llm_connector_service.dart';
import 'personal_oauth_exchange.dart';
import 'personal_sse.dart';

/// The per-user endpoint is independent of Code Assist and paid API projects.
class PersonalGoogleUltra extends PersonalOAuthExchange {
  PersonalGoogleUltra(super.clientId, super.http, this.desktopClientSecret, this.version);

  @override
  final String desktopClientSecret;
  final String version;
  @override
  String get provider => 'google-ultra';
  @override
  Uri get authorizationEndpoint => Uri.https('accounts.google.com', '/o/oauth2/v2/auth');
  @override
  String get scope => 'openid https://www.googleapis.com/auth/userinfo.email '
      'https://www.googleapis.com/auth/generative-language.peruserquota';

  static const _host = 'generativelanguage.googleapis.com';
  static const catalog = {
    'gemini-4-hydrogen', 'gemini-4-carbon', 'gemini-4-neon',
    'gemini-3.5-flash-lite', 'gemini-flash-lite-latest',
  };

  ({String token, DateTime expires}) _grant(String credential) {
    final data = jsonDecode(credential);
    if (data is! Map || data['client_id'] != clientId || data['provider'] != provider) {
      throw const LlmAccountConnectorException();
    }
    final token = data['access_token'];
    final expires = DateTime.tryParse('${data['expires_at']}');
    if (token is! String || token.isEmpty || RegExp(r'\s').hasMatch(token) ||
        expires == null || !expires.isAfter(DateTime.now())) {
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
    final options = Options(headers: _headers(grant.token), followRedirects: false);
    final identity = await inspectResponse(http.getUri<Map>(
      Uri.https('openidconnect.googleapis.com', '/v1/userinfo'), options: options,
    ));
    final subject = identity.data?['sub'];
    if (identity.statusCode != 200 || subject is! String || subject.trim().isEmpty) {
      throw const LlmAccountConnectorException();
    }
    final access = await inspectResponse(http.getUri<Map>(
      Uri.https(_host, '/v1alpha:getUsagePerUserQuota'), options: options,
    ));
    final remaining = num.tryParse('${access.data?['remainingPercentage']}');
    if (access.statusCode != 200 || remaining == null || !remaining.isFinite ||
        remaining < 0 || remaining > 100) {
      throw const LlmAccountConnectorException();
    }
    return PersonalAccess(
      subject: subject,
      expiresAt: grant.expires,
      personalInference: true,
      models: [
        for (final id in catalog)
          LlmUpstreamModel(
            id: id, upstreamModelId: id, displayName: id,
            config: const {'catalogSource': 'provider_model_registry'},
            capabilities: const {'chat': true, 'streaming': true},
          ),
      ],
    );
  }

  static Map<String, dynamic> request(String model, Map body) {
    final messages = body['messages'];
    if (!catalog.contains(model) || messages is! List ||
        (body['tools'] != null && body['tools'] is! List) ||
        (body['tools'] is List && (body['tools'] as List).isNotEmpty)) {
      throw const InvalidPersonalRequest();
    }
    final system = <String>[];
    final steps = <Map<String, dynamic>>[];
    for (final message in messages) {
      if (message is! Map || message['tool_calls'] != null) throw const InvalidPersonalRequest();
      final content = message['content'];
      final blocks = content is String ? [{'type': 'text', 'text': content}] : content;
      if (blocks is! List || blocks.isEmpty) throw const InvalidPersonalRequest();
      final text = <Map<String, String>>[];
      for (final block in blocks) {
        if (block is! Map || block['type'] != 'text' || block['text'] is! String) {
          throw const InvalidPersonalRequest();
        }
        text.add({'type': 'text', 'text': block['text'] as String});
      }
      final role = message['role'];
      if (role == 'system' || role == 'developer') {
        system.add(text.map((part) => part['text']).join(''));
      } else if (role == 'user' || role == 'assistant') {
        if (role == 'user' && steps.isNotEmpty && steps.last['type'] == 'user_input') {
          (steps.last['content'] as List).addAll(text);
        } else {
          steps.add({'type': role == 'user' ? 'user_input' : 'model_output', 'content': text});
        }
      } else {
        throw const InvalidPersonalRequest();
      }
    }
    if (steps.isEmpty) throw const InvalidPersonalRequest();
    return {
      'model': model, 'input': steps, 'stream': true, 'store': false,
      if (system.isNotEmpty) 'system_instruction': system.join('\n\n'),
      'generation_config': {
        if (body['temperature'] is num) 'temperature': body['temperature'],
        if (body['top_p'] is num) 'top_p': body['top_p'],
        if (body['max_tokens'] is int) 'max_output_tokens': body['max_tokens'],
      },
    };
  }

  @override
  Future<Object> submit(String credential, String model, Object? body, {
    required bool stream, required CancelToken? cancelToken,
  }) async {
    if (!stream || body is! Map) throw const InvalidPersonalRequest();
    final grant = _grant(credential);
    return decodeEvents(personalSse(
      endpoint: Uri.https(_host, '/v1beta/interactions:createPerUserQuota'),
      openClient: () => openTurn(_headers(grant.token)),
      body: request(model, body), cancelToken: cancelToken,
    ));
  }

  static Stream<List<int>> decodeEvents(Stream<List<int>> bytes) async* {
    final output = <int>{};
    var emitted = false;
    await for (final line in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final raw = line.substring(5).trim();
      if (raw.isEmpty) continue;
      if (raw == '[DONE]') break;
      final event = jsonDecode(raw);
      if (event is! Map) throw const FormatException();
      final type = event['event_type'];
      final index = event['index'] ?? 0;
      if (index is! int) throw const FormatException();
      if (type == 'step.start') {
        output.remove(index);
        if (event['step']?['type'] == 'model_output') output.add(index);
      } else if (type == 'step.delta' && output.contains(index)) {
        final delta = event['delta'];
        if (delta is! Map || delta['type'] != 'text') continue;
        final text = delta['text'];
        if (text is! String || text.isEmpty) continue;
        emitted = true;
        final chunk = jsonEncode({'choices': [{'index': 0, 'delta': {'content': text}}]});
        yield utf8.encode('data: $chunk\n\n');
      } else if (type == 'interaction.completed' && emitted &&
          event['interaction']?['status'] != 'failed') {
        yield utf8.encode('data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n');
        return;
      } else if (type == 'error' || type == 'interaction.failed' || event['error'] != null) {
        throw StateError('Ultra interaction failed');
      }
    }
    throw StateError('Incomplete Ultra interaction');
  }
}
