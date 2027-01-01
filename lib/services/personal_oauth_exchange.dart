import 'dart:convert';

import 'package:dio/dio.dart';

import 'google_desktop_clients.dart';
import 'ultra_token_proof.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_service.dart';
import 'llm_oauth_flow.dart';

/// Native installed clients with PKCE and an explicit provider registration.
abstract class PersonalOAuthExchange
    implements
        PersonalInferenceAdapter,
        PersonalCallbackExchange,
        RenewablePersonalGrant {
  @override
  final String clientId;
  final Dio http;
  PersonalOAuthExchange(this.clientId, this.http);

  Future<Response<Map>> inspectResponse(Future<Response<Map>> request) async {
    try {
      final response = await request;
      if (response.statusCode == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      return response;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      rethrow;
    }
  }

  String get desktopClientSecret => '';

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
        'gemini' =>
          'openid https://www.googleapis.com/auth/userinfo.email https://www.googleapis.com/auth/cloud-platform',
        _ => throw const LlmAccountConnectorException(),
      };

  @override
  Future<String> exchange(String code, String verifier, Uri redirect) =>
      throw const LlmAccountConnectorException();

  @override
  Future<String> exchangeCallback(
    LlmOAuthAuthorizationAttempt attempt,
    String code, {
    String? clientSecret,
  }) async {
    final uri = attempt.authorizationUri;
    if (uri.origin != authorizationEndpoint.origin ||
        uri.path != authorizationEndpoint.path ||
        uri.queryParameters['client_id'] != clientId ||
        uri.queryParameters['scope'] != scope ||
        code.isEmpty) {
      throw const LlmAccountConnectorException();
    }
    return _exchange({
      'grant_type': 'authorization_code',
      'client_id': clientId,
      'redirect_uri': attempt.redirectUri.toString(),
      'code': code,
      'code_verifier': attempt.codeVerifier,
      if (provider == 'gemini' &&
          clientSecret != null &&
          clientSecret.isNotEmpty)
        'client_secret': clientSecret,
      if (provider == 'claude') 'state': attempt.state,
    });
  }

  @override
  Future<String> renewIfExpired(String credential) async {
    final grant = jsonDecode(credential);
    if (grant['provider'] != provider || grant['client_id'] != clientId) {
      throw const LlmAccountConnectorException();
    }
    final refresh = grant['refresh_token'];
    final expires = DateTime.parse(grant['expires_at']);
    final now = DateTime.now().toUtc();
    if (refresh == null && !expires.isAfter(now)) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (refresh == null ||
        expires.isAfter(now.add(const Duration(minutes: 1)))) {
      return credential;
    }
    if (refresh is! String || refresh.trim().isEmpty) {
      throw const LlmAccountConnectorException();
    }
    return _exchange({
      'grant_type': 'refresh_token',
      'client_id': clientId,
      'refresh_token': refresh,
      if (provider == 'claude') 'scope': scope,
      if (provider == 'gemini' && grant['client_secret'] is String)
        'client_secret': grant['client_secret'],
    }, previous: grant as Map);
  }

  Future<String> _exchange(Map<String, String> fields, {Map? previous}) async {
    final claude = provider == 'claude';
    final ultra = provider == 'google-ultra';
    final registration = ultra &&
            desktopClientSecret.isEmpty &&
            clientId == GoogleDesktopClients.ultraId
        ? await UltraTokenProof.registration(http)
            .timeout(const Duration(seconds: 5))
        : desktopClientSecret;
    final proof = ultra && (previous == null || previous['proof'] != null)
        ? UltraTokenProof(previous?['proof'] as Map?)
        : null;
    late Response<Object?> response;
    for (var attempt = 0; attempt < 2; attempt++) {
      response = await http.postUri<Object?>(
        claude
            ? Uri.https('platform.claude.com', '/v1/oauth/token')
            : UltraTokenProof.endpoint,
        data: {
          if (!claude && registration.isNotEmpty) 'client_secret': registration,
          ...fields,
        },
        options: Options(
          headers: {
            if (proof != null)
              'DPoP': proof.sign(authorizationCode: fields['code'])
          },
          followRedirects: false,
          validateStatus: (status) =>
              status == 200 ||
              status == 400 ||
              (proof != null && status == 401),
          contentType: claude
              ? Headers.jsonContentType
              : Headers.formUrlEncodedContentType,
        ),
      );
      if (proof == null) break;
      final nonce = response.headers.value('DPoP-Nonce');
      if (nonce == null || nonce.isEmpty || nonce.length > 4096) break;
      proof.nonce = nonce;
      final error = response.data;
      if (!const {400, 401}.contains(response.statusCode) ||
          error is! Map ||
          error['error'] != 'use_dpop_nonce') break;
    }
    final data = response.data;
    if (fields['grant_type'] == 'refresh_token' &&
        response.statusCode == 400 &&
        data is Map &&
        data['error'] == 'invalid_grant') {
      throw const LlmConnectorAuthenticationRequired();
    }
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
    final refresh = data['refresh_token'] ?? fields['refresh_token'];
    if (refresh != null && (refresh is! String || refresh.trim().isEmpty)) {
      throw const LlmAccountConnectorException();
    }
    return jsonEncode({
      if (proof != null) 'proof': proof.stored,
      if (refresh != null) 'refresh_token': refresh,
      if (fields.containsKey('client_secret'))
        'client_secret': fields['client_secret'],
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
