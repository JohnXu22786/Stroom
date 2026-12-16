import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stroom/services/openrouter_auth.dart';

void main() {
  late OpenRouterAuth attempt;
  late Uri callback;
  setUp(() {
    attempt = OpenRouterAuth(51423);
    callback = Uri.parse(
      attempt.authorizationUri.queryParameters['callback_url']!,
    );
  });

  test('exchanges a bound code once with the original PKCE verifier', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://openrouter.ai/api/v1/auth/keys');
      expect(request.followRedirects, isFalse);
      final data = jsonDecode(request.body);
      expect(data['code'], 'sample');
      expect(data['code_challenge_method'], 'S256');
      final verifier = data['code_verifier'] as String;
      expect(attempt.authorizationUri.toString(), isNot(contains(verifier)));
      expect(
        attempt.authorizationUri.queryParameters['code_challenge'],
        base64Url
            .encode(sha256.convert(utf8.encode(verifier)).bytes)
            .replaceAll('=', ''),
      );
      return http.Response('{"key":"example"}', 200);
    });
    final result = callback.replace(query: 'code=sample');
    final pending = attempt.exchange(result, client);
    await expectLater(attempt.exchange(result, client), throwsStateError);
    expect(await pending, 'example');
  });

  test(
    'rejects mismatched and ambiguous callbacks before network access',
    () async {
      final client = MockClient((_) async => fail('unexpected exchange'));
      for (final uri in [
        callback.replace(host: 'example.org', query: 'code=a'),
        callback.replace(path: '/other', query: 'code=a'),
        callback.replace(query: 'code=a&code=b'),
        callback.replace(query: 'error=denied&code=a'),
      ]) {
        await expectLater(attempt.exchange(uri, client), throwsFormatException);
      }
    },
  );

  test(
    'does not surface a malformed response containing sensitive data',
    () async {
      final client = MockClient((_) async => http.Response('private', 200));
      await expectLater(
        attempt.exchange(callback.replace(query: 'code=a'), client),
        throwsA(
          isA<StateError>().having(
            (e) => e.toString(),
            'message',
            isNot(contains('private')),
          ),
        ),
      );
    },
  );
}
