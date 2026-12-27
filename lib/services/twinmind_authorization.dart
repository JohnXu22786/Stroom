import 'dart:convert';

import 'package:http/http.dart' as http;

import 'llm_oauth_flow.dart';
import 'website_grant.dart';

class TwinMindAuthorization {
  final String project;
  final String apiKey;
  const TwinMindAuthorization(this.project, this.apiKey);

  bool get configured => project.isNotEmpty && apiKey.isNotEmpty;

  Future<WebsiteGrant> renew(http.Client client, String stored) async {
    if (!configured) throw const LlmOAuthFlowException();
    final input = jsonDecode(stored);
    if (input is! Map || input['project'] != project ||
        input['subject'] is! String || input['refresh'] is! String) {
      throw const WebsiteReauthorization();
    }
    final request = http.Request('POST', Uri.https(
        'securetoken.googleapis.com', '/v1/token', {'key': apiKey}))
      ..bodyFields = {'grant_type': 'refresh_token', 'refresh_token': input['refresh'] as String};
    final result = await exchangeWebsiteGrant(client, request);
    final data = result.data;
    final error = data['error'];
    if (result.status == 400 && error is Map &&
        const {'TOKEN_EXPIRED', 'USER_DISABLED', 'USER_NOT_FOUND', 'INVALID_REFRESH_TOKEN'}
            .contains(error['message'])) throw const WebsiteReauthorization();
    final access = data['id_token'];
    final refresh = data['refresh_token'] ?? input['refresh'];
    if (result.status != 200 || access is! String || refresh is! String ||
        refresh.isEmpty) throw const LlmOAuthFlowException();
    final claims = websiteJwtClaims(access);
    if (claims == null || claims['aud'] != project ||
        claims['iss'] != 'https://securetoken.google.com/$project' ||
        claims['sub'] != input['subject'] || claims['exp'] is! int ||
        websiteJwtExpired(access, skew: 30)) throw const WebsiteReauthorization();
    return WebsiteGrant(access, jsonEncode({
      'project': project, 'subject': claims['sub'], 'refresh': refresh,
    }));
  }

  // Explicit two-field import. Never infer a refresh grant from an opaque token.
  String importGrant(String input) {
    final data = jsonDecode(input);
    if (!configured || data is! Map || data['id_token'] is! String ||
        data['refresh_token'] is! String || (data['refresh_token'] as String).trim().isEmpty) {
      throw const LlmOAuthFlowException();
    }
    final claims = websiteJwtClaims(data['id_token'] as String);
    if (claims == null || claims['aud'] != project ||
        claims['iss'] != 'https://securetoken.google.com/$project' ||
        claims['sub'] is! String || (claims['sub'] as String).isEmpty) {
      throw const LlmOAuthFlowException();
    }
    return jsonEncode({'project': project, 'subject': claims['sub'], 'refresh': data['refresh_token']});
  }
}
