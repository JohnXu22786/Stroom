import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/personal_code_assist.dart';
import 'package:stroom/services/personal_google_ultra.dart';
import 'package:stroom/services/ultra_token_proof.dart';

void main() {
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

  test('Ultra retains the key and rotates the refresh token and nonce', () async {
    final http = Dio();
    final proof = UltraTokenProof(null);
    var calls = 0;
    http.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      expect(request.uri, UltraTokenProof.endpoint);
      final parts = (request.headers['DPoP'] as String).split('.');
      dynamic decode(String part) => jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(part))));
      expect(decode(parts.first)['jwk']['d'], isNull);
      expect(decode(parts[1])['nonce'], calls == 0 ? null : 'retry');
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
