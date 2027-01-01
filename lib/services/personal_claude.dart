import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/llm_account.dart';
import 'llm_connector_service.dart';
import 'personal_oauth_exchange.dart';
import 'personal_sse.dart';

/// An explicit plan list overrides the built-in personal organization types.
class PersonalClaude extends PersonalOAuthExchange with PersonalSseAdapter {
  PersonalClaude(super.clientId, super.http, {required this.personalPlans});
  final Set<String> personalPlans;
  @override
  String get provider => 'claude';
  static const _host = 'api.anthropic.com';

  ({Map<String, String> headers, DateTime expiry}) _grant(String credential) {
    final data = jsonDecode(credential);
    if (data is! Map ||
        data['provider'] != provider ||
        data['client_id'] != clientId) {
      throw const LlmAccountConnectorException();
    }
    final expiry = DateTime.parse(data['expires_at']);
    if (!expiry.isAfter(DateTime.now())) {
      throw const LlmAccountConnectorException();
    }
    final String token = data['access_token'];
    return (
      headers: {
        'Authorization': 'Bearer $token',
        'anthropic-version': '2023-06-01',
        'anthropic-beta': 'oauth-2025-04-20',
      },
      expiry: expiry,
    );
  }

  @override
  Future<PersonalAccess> inspect(String credential) async {
    final grant = _grant(credential);
    Future<Map> read(String path, {String? after}) async {
      final response = await inspectResponse(http.getUri<Map>(
        Uri.https(_host, path, after == null ? null : {'after_id': after}),
        options: Options(headers: grant.headers, followRedirects: false),
      ));
      if (response.statusCode != 200 ||
          response.data == null ||
          response.data!['error'] != null) {
        throw const LlmAccountConnectorException();
      }
      return response.data!;
    }

    final profile = await read('/api/oauth/profile');
    final account = profile['account'];
    final org = profile['organization'];
    if (account is! Map || org is! Map) {
      throw const LlmAccountConnectorException();
    }
    final id = account['uuid'];
    final orgId = org['uuid'];
    final type = org['organization_type'];
    final tier = org['rate_limit_tier'];
    if (id is! String ||
        id.trim().isEmpty ||
        orgId is! String ||
        orgId.trim().isEmpty ||
        type is! String ||
        tier is! String ||
        tier.trim().isEmpty ||
        (personalPlans.isEmpty
            ? !const {'claude_pro', 'claude_max'}.contains(type)
            : !personalPlans.contains('$type/$tier'))) {
      throw const LlmAccountConnectorException();
    }
    final models = <LlmUpstreamModel>[];
    final seen = <String>{};
    final cursors = <String>{};
    String? after;
    while (true) {
      final page = await read('/v1/models', after: after);
      final rows = page['data'];
      if (rows is! List) throw const LlmAccountConnectorException();
      for (final row in rows.whereType<Map>()) {
        final model = row['id'];
        if (model is! String || !model.startsWith('claude-')) continue;
        if (!seen.add(model)) continue;
        models.add(
          LlmUpstreamModel(
            id: model,
            upstreamModelId: model,
            displayName:
                row['display_name'] is String ? row['display_name'] : model,
            capabilities: const {'chat': true, 'streaming': true},
          ),
        );
      }
      if (page['has_more'] != true) break;
      final cursor = page['last_id'];
      if (cursor is! String ||
          cursor.trim().isEmpty ||
          !cursors.add(cursor) ||
          cursors.length >= 100) {
        throw const LlmAccountConnectorException();
      }
      after = cursor;
    }
    final access = PersonalAccess(
      subject: jsonEncode([id, orgId]),
      personalInference: true,
      expiresAt: grant.expiry,
      models: models,
    );
    access.validate();
    return access;
  }

  @override
  Uri personalEndpoint(String credential, String model) =>
      Uri.https(_host, '/v1/messages', {'beta': 'true'});
  @override
  Dio openPersonalClient(String credential) =>
      openTurn(_grant(credential).headers);
}
