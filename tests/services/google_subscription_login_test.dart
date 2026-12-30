import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/google_desktop_clients.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/llm_oauth_flow.dart';
import 'package:stroom/services/personal_code_assist.dart';
import 'package:stroom/services/personal_google_ultra.dart';
import 'package:stroom/services/ultra_token_proof.dart';

void main() {
  test('Code Assist and Antigravity validate their own callback targets', () {
    final gemini = PersonalCodeAssist('app', Dio(), personalTierIds: const {});
    final ag = PersonalAntigravity('app', Dio(), 'fixture');
    final first = Uri.parse('http://127.0.0.1:33333/oauth2callback');
    final second = Uri.parse('http://localhost:51121/oauth-callback');
    Uri start(PersonalCodeAssist adapter, Uri target) => LlmOAuthAuthorizationAttempt.personal(
      redirectUri: target,
      endpoint: adapter.authorizationEndpoint,
      clientId: adapter.clientId,
      scope: adapter.scope,
    ).redirectUri;
    expect(start(gemini, first), first);
    expect(start(ag, second), second);
    expect(() => start(ag, first), throwsA(isA<LlmOAuthFlowException>()));
    expect(() => start(gemini, second), throwsA(isA<LlmOAuthFlowException>()));
    expect(() => start(ag, second.replace(port: 51122)), throwsA(isA<LlmOAuthFlowException>()));
  });

  test('Ultra uses its registered loopback only', () {
    final adapter = PersonalGoogleUltra(GoogleDesktopClients.ultraId, Dio(), '', 'version');
    LlmOAuthAuthorizationAttempt start(Uri redirect) => LlmOAuthAuthorizationAttempt.personal(
      redirectUri: redirect,
      endpoint: adapter.authorizationEndpoint,
      clientId: adapter.clientId,
      scope: adapter.scope,
    );
    final redirect = Uri.parse('http://127.0.0.1:8787/oauth2callback');
    final params = start(redirect).authorizationUri.queryParameters;
    expect(params['redirect_uri'], redirect.toString());
    expect(params['access_type'], 'offline');
    expect(params['code_challenge_method'], 'S256');
    for (final invalid in [redirect.replace(port: 8788), redirect.replace(path: '/auth/callback'),
        redirect.replace(host: 'example.org')]) {
      expect(() => start(invalid), throwsA(isA<LlmOAuthFlowException>()));
    }
  });

  test('Ultra accepts only the pinned desktop registration', () async {
    final http = Dio();
    var id = 'unrecognized';
    final fixture = 'GOCSPX-${List.filled(24, 'x').join()}';
    http.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      expect(request.uri, Uri.https('portal.nousresearch.com',
          '/api/oauth/gemini-auth/desktop-config'));
      expect(request.followRedirects, isFalse);
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(request.data, isNull);
      handler.resolve(Response<ResponseBody>(
        requestOptions: request,
        statusCode: 200,
        data: ResponseBody.fromString(jsonEncode({
          'client_id': id, 'client_secret': fixture,
        }), 200),
      ));
    }));
    await expectLater(UltraTokenProof.registration(http),
        throwsA(isA<LlmAccountConnectorException>()));
    id = GoogleDesktopClients.ultraId;
    expect(id, isNotEmpty);
    expect(await UltraTokenProof.registration(http), fixture);
  });

  test('only interactive Gemini enrollment requests a managed project', () async {
    final http = Dio();
    var enrolled = false;
    http.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      if (request.uri.path.endsWith(':onboardUser')) {
        expect(enrolled, isFalse);
        expect(request.data.containsKey('cloudaicompanionProject'), isFalse);
        enrolled = true;
      }
      final data = switch (request.uri.path) {
        '/v1/userinfo' => {'sub': 'subject'},
        '/v1internal:loadCodeAssist' => {
          'allowedTiers': [{'id': 'managed', 'isDefault': true}],
          if (enrolled) 'paidTier': {'id': 'paid'},
          if (enrolled) 'cloudaicompanionProject': {'id': 'managed-project'},
        },
        '/v1internal:onboardUser' => {'done': true},
        '/v1internal:retrieveUserQuota' => {'buckets': [{'modelId': 'gemini-chat'}]},
        _ => throw StateError('unexpected request'),
      };
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: data));
    }));
    final adapter = PersonalCodeAssist('client', http, personalTierIds: {'paid'}, fallbackProject: '');
    final grant = jsonEncode({
      'client_id': 'client', 'provider': 'gemini', 'access_token': 'access',
      'expires_at': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
    });
    await expectLater(adapter.inspect(grant), throwsException);
    expect(enrolled, isFalse);
    await adapter.inspectLogin(grant, () => true);
    expect(enrolled, isTrue);
    await adapter.inspect(grant);
  });

  test('Ultra binds the exchange proof to the authorization code', () async {
    final http = Dio();
    final adapter = PersonalGoogleUltra('client', http, 'registration', 'version');
    final attempt = LlmOAuthAuthorizationAttempt.personal(
      redirectUri: Uri.parse('http://127.0.0.1:4242/auth/callback'),
      endpoint: adapter.authorizationEndpoint, clientId: adapter.clientId, scope: adapter.scope,
    );
    http.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      final payload = (request.headers['DPoP'] as String).split('.')[1];
      final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(payload))));
      // SHA-256 of the UTF-8 test vector 'abc', base64url without padding.
      expect(claims['jti'], 'ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0');
      handler.resolve(Response(requestOptions: request, statusCode: 200,
          data: {'access_token': 'access', 'expires_in': 3600}));
    }));
    final grant = jsonDecode(await adapter.exchangeCallback(attempt, 'abc'));
    expect(grant.containsKey('code'), isFalse);
  });

  test('Ultra retains the key and rotates the refresh token and nonce', () async {
    final http = Dio();
    final proof = UltraTokenProof(null);
    final identifiers = <String>{};
    var calls = 0;
    http.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      expect(request.uri, UltraTokenProof.endpoint);
      final parts = (request.headers['DPoP'] as String).split('.');
      dynamic decode(String part) => jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(part))));
      expect(decode(parts.first)['jwk']['d'], isNull);
      expect(decode(parts[1])['nonce'], calls == 0 ? null : 'retry');
      expect(identifiers.add(decode(parts[1])['jti'] as String), isTrue);
      final retry = calls++ == 0;
      handler.resolve(Response(requestOptions: request, statusCode: retry ? 400 : 200,
          headers: Headers.fromMap({'DPoP-Nonce': [retry ? 'retry' : 'next']}),
          data: retry ? {'error': 'use_dpop_nonce'} : {
            'access_token': 'updated', 'refresh_token': 'rotated', 'expires_in': 3600,
          }));
    }));
    final adapter = PersonalGoogleUltra('client', http, 'registration', 'version');
    final renewed = jsonDecode(await adapter.renewIfExpired(jsonEncode({
      'provider': 'google-ultra', 'client_id': 'client', 'expires_at': '2020-01-01T00:00:00Z',
      'refresh_token': 'original', 'proof': proof.stored,
    })));
    expect(calls, 2);
    expect(renewed['refresh_token'], 'rotated');
    expect(renewed['proof']['nonce'], 'next');
    expect(renewed['proof']['key'], proof.stored['key']);
  });
}
