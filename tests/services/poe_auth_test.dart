import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stroom/services/poe_auth.dart';

void main() {
  test('creates a Poe API key with bound PKCE authorization', () async {
    final auth = PoeAuth(51423, 'public-client');
    final uri = auth.authorizationUri;
    expect(uri.host, 'poe.com');
    expect(uri.path, '/oauth/authorize');
    expect(uri.queryParameters['scope'], 'apikey:create');
    expect(uri.queryParameters['code_challenge_method'], 'S256');
    final callback = Uri.parse(uri.queryParameters['redirect_uri']!).replace(
      queryParameters: {
        'code': 'one-time',
        'state': uri.queryParameters['state']!,
      },
    );
    final result = await auth.exchange(
      callback,
      MockClient((request) async {
        expect(request.url.toString(), 'https://api.poe.com/token');
        final form = request.bodyFields;
        expect(form['grant_type'], 'authorization_code');
        expect(form['client_id'], 'public-client');
        expect(form['code'], 'one-time');
        expect(form['redirect_uri'], uri.queryParameters['redirect_uri']);
        expect(
          uri.queryParameters['code_challenge'],
          base64Url
              .encode(sha256.convert(utf8.encode(form['code_verifier']!)).bytes)
              .replaceAll('=', ''),
        );
        return http.Response(
          '{"api_key":"poe-key","api_key_expires_in":null}',
          200,
        );
      }),
    );
    expect(result, 'poe-key');
  });

  test('expired keys require a fresh authorization attempt', () async {
    Uri callback(PoeAuth attempt) {
      final params = attempt.authorizationUri.queryParameters;
      return Uri.parse(params['redirect_uri']!).replace(
        queryParameters: {'code': 'synthetic', 'state': params['state']!},
      );
    }

    final first = PoeAuth(51423, 'public-client');
    final stale = callback(first);
    final expired = MockClient(
      (_) async =>
          http.Response('{"api_key":"expired","api_key_expires_in":0}', 200),
    );
    await expectLater(first.exchange(stale, expired), throwsStateError);
    final next = PoeAuth(51423, 'public-client');
    var exchanges = 0;
    final renewed = MockClient((_) async {
      exchanges++;
      return http.Response('{"api_key":"fresh","api_key_expires_in":300}', 200);
    });
    await expectLater(first.exchange(stale, renewed), throwsStateError);
    await expectLater(next.exchange(stale, renewed), throwsFormatException);
    expect(await next.exchange(callback(next), renewed), 'fresh');
    expect(exchanges, 1);
  });

  test('rejects forged or reused callbacks without exchanging', () async {
    final auth = PoeAuth(51423, 'public-client');
    final uri = auth.authorizationUri;
    final callback = Uri.parse(uri.queryParameters['redirect_uri']!);
    final client = MockClient((_) async => fail('must not exchange'));
    await expectLater(
      auth.exchange(
        callback.replace(queryParameters: {'code': 'x', 'state': 'forged'}),
        client,
      ),
      throwsFormatException,
    );
    final good = callback.replace(
      queryParameters: {'code': 'x', 'state': uri.queryParameters['state']!},
    );
    await auth.exchange(
      good,
      MockClient((_) async => http.Response('{"api_key":"x"}', 200)),
    );
    await expectLater(auth.exchange(good, client), throwsStateError);
  });
}
