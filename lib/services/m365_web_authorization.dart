import 'dart:convert';

import 'package:http/http.dart' as http;

import 'llm_oauth_flow.dart';
import 'm365_web.dart';
import 'website_grant.dart';

/// Only for a public client with delegated Substrate permissions.
class M365WebAuthorization {
  final String tenant;
  final String clientId;
  const M365WebAuthorization(this.tenant, this.clientId);

  static final _guid = RegExp(
    r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$',
    caseSensitive: false,
  );
  bool get configured =>
      _guid.hasMatch(tenant) &&
      _guid.hasMatch(clientId) &&
      tenant.toLowerCase() != '9188040d-6c67-4c5b-b112-36a304b66dad';

  static const _scope = 'https://substrate.office.com/M365Chat.Read '
      'https://substrate.office.com/sydney.readwrite offline_access';

  Future<WebsiteGrant?> authorize(
      http.Client client, Uri redirect, Future<Uri?> Function(Uri) open) async {
    if (!configured) throw const LlmOAuthFlowException();
    final attempt = LlmOAuthAuthorizationAttempt.nativePkce(
      redirectUri: redirect,
      endpoint: Uri.https(
          'login.microsoftonline.com', '/$tenant/oauth2/v2.0/authorize'),
      clientId: clientId,
      scope: _scope,
    );
    final callback = await open(attempt.authorizationUri);
    if (callback == null) return null;
    final result = attempt.consumeCallback(callback);
    return _exchange(client, {
      'grant_type': 'authorization_code',
      'code': result.code,
      'redirect_uri': redirect.toString(),
      'code_verifier': attempt.codeVerifier,
    });
  }

  Future<WebsiteGrant> renew(http.Client client, String stored) async {
    final data = jsonDecode(stored);
    if (!configured ||
        data is! Map ||
        data['client'] != clientId ||
        data['tenant'] != tenant ||
        data['subject'] is! String ||
        data['refresh'] is! String ||
        (data['refresh'] as String).isEmpty) {
      throw const WebsiteReauthorization();
    }
    return _exchange(
        client,
        {
          'grant_type': 'refresh_token',
          'refresh_token': data['refresh'] as String,
        },
        subject: data['subject'] as String);
  }

  Future<WebsiteGrant> _exchange(http.Client client, Map<String, String> fields,
      {String? subject}) async {
    final request = http.Request('POST',
        Uri.https('login.microsoftonline.com', '/$tenant/oauth2/v2.0/token'))
      ..followRedirects = false
      ..bodyFields = {'client_id': clientId, 'scope': _scope, ...fields};
    final result = await exchangeWebsiteGrant(client, request);
    final data = result.data;
    if (result.status == 400 &&
        const {'invalid_grant', 'interaction_required', 'consent_required'}
            .contains(data['error'])) throw const WebsiteReauthorization();
    final access = data['access_token'];
    final refresh = data['refresh_token'] ?? fields['refresh_token'];
    if (result.status != 200 ||
        data['token_type'] != 'Bearer' ||
        access is! String ||
        refresh is! String ||
        refresh.trim().isEmpty) {
      throw const LlmOAuthFlowException();
    }
    final claims = websiteJwtClaims(access);
    if (claims == null || claims['exp'] is! int || websiteJwtExpired(access)) {
      throw const LlmOAuthFlowException();
    }
    final route = m365Route(access);
    if (route == null ||
        !route.toLowerCase().endsWith('@${tenant.toLowerCase()}') ||
        (subject != null && route != subject))
      throw const WebsiteReauthorization();
    return WebsiteGrant(
        access,
        jsonEncode({
          'client': clientId,
          'tenant': tenant,
          'subject': route,
          'refresh': refresh,
        }));
  }
}
