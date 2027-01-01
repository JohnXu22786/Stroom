import 'dart:convert';

import 'package:http/http.dart' as http;

import 'llm_oauth_flow.dart';
import 'website_grant.dart';

class TwinMindAuthorization {
  final String project;
  final String apiKey;
  const TwinMindAuthorization(this.project, this.apiKey);

  bool get configured => project.isNotEmpty && apiKey.isNotEmpty;

  // The previous ID token may have expired. Its claims only constrain the
  // replacement returned by the token endpoint, never authorize a request.
  bool matchesPrevious(String previous, WebsiteGrant replacement) {
    final next = jsonDecode(replacement.stored);
    if (next is! Map ||
        next['project'] != project ||
        next['subject'] is! String ||
        (next['subject'] as String).isEmpty) return false;
    if (previous.startsWith('{')) {
      final old = jsonDecode(previous);
      return old is Map &&
          old['project'] == project &&
          old['subject'] == next['subject'];
    }
    final claims = websiteJwtClaims(previous);
    return claims != null &&
        claims['aud'] == project &&
        claims['iss'] == 'https://securetoken.google.com/$project' &&
        claims['sub'] == next['subject'];
  }

  Future<WebsiteGrant> renew(http.Client client, String stored) async {
    if (!configured) throw const LlmOAuthFlowException();
    final input = jsonDecode(stored);
    if (input is! Map ||
        input['project'] != project ||
        input['subject'] is! String ||
        input['refresh'] is! String) {
      throw const WebsiteReauthorization();
    }
    return _exchange(client, input['refresh'] as String,
        subject: input['subject'] as String);
  }

  Future<WebsiteGrant> connect(http.Client client, String raw) async {
    final input = jsonDecode(raw);
    if (!configured || input is! Map) throw const LlmOAuthFlowException();
    if (input.containsKey('id_token')) return renew(client, importGrant(raw));
    final refresh = input['refresh_token'];
    if (input.length != 1 || refresh is! String)
      throw const LlmOAuthFlowException();
    return _exchange(client, refresh);
  }

  Future<WebsiteGrant> _exchange(http.Client client, String previous,
      {String? subject}) async {
    if (previous.isEmpty ||
        previous.length > 16384 ||
        RegExp(r'\s').hasMatch(previous)) {
      throw const LlmOAuthFlowException();
    }
    final request = http.Request('POST',
        Uri.https('securetoken.googleapis.com', '/v1/token', {'key': apiKey}))
      ..bodyFields = {'grant_type': 'refresh_token', 'refresh_token': previous};
    final result = await exchangeWebsiteGrant(client, request);
    final data = result.data;
    final error = data['error'];
    if (result.status == 400 &&
        error is Map &&
        const {
          'TOKEN_EXPIRED',
          'USER_DISABLED',
          'USER_NOT_FOUND',
          'INVALID_REFRESH_TOKEN'
        }.contains(error['message'])) throw const WebsiteReauthorization();
    final access = data['id_token'];
    final refresh = data['refresh_token'] ?? previous;
    if (result.status != 200 ||
        access is! String ||
        refresh is! String ||
        refresh.isEmpty) throw const LlmOAuthFlowException();
    final claims = websiteJwtClaims(access);
    // An unusable replacement does not prove the stored grant was revoked.
    if (claims == null ||
        claims['aud'] is! String ||
        claims['iss'] is! String ||
        claims['sub'] is! String ||
        (claims['sub'] as String).isEmpty) {
      throw const LlmOAuthFlowException();
    }
    if (claims['aud'] != project ||
        claims['iss'] != 'https://securetoken.google.com/$project' ||
        (subject != null && claims['sub'] != subject) ||
        (data.containsKey('user_id') && data['user_id'] != claims['sub'])) {
      throw const WebsiteReauthorization();
    }
    if (claims['exp'] is! int || websiteJwtExpired(access, skew: 30)) {
      throw const LlmOAuthFlowException();
    }
    return WebsiteGrant(
        access,
        jsonEncode({
          'project': project,
          'subject': claims['sub'],
          'refresh': refresh,
        }));
  }

  // Explicit two-field import. Never infer a refresh grant from an opaque token.
  String importGrant(String input) {
    final data = jsonDecode(input);
    if (!configured ||
        data is! Map ||
        data['id_token'] is! String ||
        data['refresh_token'] is! String ||
        (data['refresh_token'] as String).trim().isEmpty) {
      throw const LlmOAuthFlowException();
    }
    final claims = websiteJwtClaims(data['id_token'] as String);
    if (claims == null ||
        claims['aud'] != project ||
        claims['iss'] != 'https://securetoken.google.com/$project' ||
        claims['sub'] is! String ||
        (claims['sub'] as String).isEmpty) {
      throw const LlmOAuthFlowException();
    }
    return jsonEncode({
      'project': project,
      'subject': claims['sub'],
      'refresh': data['refresh_token']
    });
  }
}
