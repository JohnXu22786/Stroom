import 'dart:convert';

import 'package:dio/dio.dart';

import 'llm_connector_service.dart';
import 'llm_oauth_flow.dart';

/// Native public clients only. The registration belongs to this application.
abstract class PersonalOAuthExchange
    implements PersonalInferenceAdapter, PersonalCallbackExchange {
  @override
  final String clientId;
  final Dio http;
  PersonalOAuthExchange(this.clientId, this.http);

  Dio openTurn(Map<String, String> headers) =>
      Dio(BaseOptions(headers: headers));

  @override
  Uri get authorizationEndpoint => switch (provider) {
    'claude' => Uri.https('claude.ai', '/oauth/authorize'),
    'gemini' => Uri.https('accounts.google.com', '/o/oauth2/v2/auth'),
    _ => throw const LlmAccountConnectorException(),
  };

  @override
  String get scope => switch (provider) {
    'claude' => 'user:profile user:inference',
    'gemini' => 'openid https://www.googleapis.com/auth/userinfo.email https://www.googleapis.com/auth/cloud-platform',
    _ => throw const LlmAccountConnectorException(),
  };

  @override
  Future<String> exchange(String code, String verifier, Uri redirect) =>
      throw const LlmAccountConnectorException();

  @override
  Future<String> exchangeCallback(
    LlmOAuthAuthorizationAttempt attempt,
    String code,
  ) async {
    final uri = attempt.authorizationUri;
    if (uri.origin != authorizationEndpoint.origin ||
        uri.path != authorizationEndpoint.path ||
        uri.queryParameters['client_id'] != clientId ||
        uri.queryParameters['scope'] != scope ||
        code.isEmpty) {
      throw const LlmAccountConnectorException();
    }
    final claude = provider == 'claude';
    final response = await http.postUri<Object?>(
      claude
          ? Uri.https('platform.claude.com', '/v1/oauth/token')
          : Uri.https('oauth2.googleapis.com', '/token'),
      data: {
        'grant_type': 'authorization_code',
        'client_id': clientId,
        'redirect_uri': attempt.redirectUri.toString(),
        'code': code,
        'code_verifier': attempt.codeVerifier,
        if (claude) 'state': attempt.state,
      },
      options: Options(
        followRedirects: false,
        contentType: claude
            ? Headers.jsonContentType
            : Headers.formUrlEncodedContentType,
      ),
    );
    final data = response.data;
    if (response.statusCode != 200 || data is! Map || data['error'] != null) {
      throw const LlmAccountConnectorException();
    }
    final token = data['access_token'];
    final lifetime = data['expires_in'];
    final granted = data['scope'];
    if (token is! String ||
        token.isEmpty ||
        RegExp(r'\s').hasMatch(token) ||
        lifetime is! int ||
        lifetime <= 0 ||
        (granted != null &&
            (granted is! String ||
                !granted.split(' ').toSet().containsAll(scope.split(' '))))) {
      throw const LlmAccountConnectorException();
    }
    return jsonEncode({
      'provider': provider,
      'client_id': clientId,
      'access_token': token,
      'expires_at': DateTime.now()
          .toUtc()
          .add(Duration(seconds: lifetime))
          .toIso8601String(),
    });
  }
}
