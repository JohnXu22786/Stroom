import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stroom/services/llm_oauth_flow.dart' show LlmOAuthFlowException;
import 'package:stroom/services/m365_web_authorization.dart';
import 'package:stroom/services/twinmind_authorization.dart';
import 'package:stroom/services/website_grant.dart';

String jwt(Map<String, Object> claims) =>
    'e30.${base64Url.encode(utf8.encode(jsonEncode(claims))).replaceAll('=', '')}.sig';

http.Response reply(Map data) => http.Response(jsonEncode(data), 200,
    headers: {'content-type': 'application/json'});

void main() {
  test('expiry hints leave opaque sessions alone', () {
    expect(websiteJwtExpired('opaque'), isFalse);
    expect(websiteJwtExpired(jwt({'exp': 1})), isTrue);
  });

  test('TwinMind binds the initial refresh exchange to its project and user', () async {
    const auth = TwinMindAuthorization('project', 'test');
    var user = 'a';
    var project = 'project';
    final client = MockClient((request) async {
      expect(request.url.host, 'securetoken.googleapis.com');
      expect(request.bodyFields['refresh_token'], 'original');
      return reply({'user_id': user, 'id_token': jwt({
        'sub': 'a', 'aud': project, 'iss': 'https://securetoken.google.com/$project',
        'exp': 4102444800,
      })});
    });
    const input = '{"refresh_token":"original"}';
    final grant = await auth.connect(client, input);
    expect(jsonDecode(grant.stored), {'project': 'project', 'subject': 'a', 'refresh': 'original'});
    String expired(String subject, {String audience = 'project'}) => jwt({
      'sub': subject, 'aud': audience, 'iss': 'https://securetoken.google.com/$audience',
      'exp': 1,
    });
    expect(auth.matchesPrevious(expired('a'), grant), isTrue);
    expect(auth.matchesPrevious(expired('b'), grant), isFalse);
    expect(auth.matchesPrevious(expired('a', audience: 'other'), grant), isFalse);
    expect(auth.matchesPrevious('opaque', grant), isFalse);
    expect(auth.matchesPrevious(grant.stored, grant), isTrue);
    user = 'b';
    await expectLater(auth.connect(client, input), throwsA(isA<WebsiteReauthorization>()));
    user = 'a';
    project = 'another';
    await expectLater(auth.connect(client, input), throwsA(isA<WebsiteReauthorization>()));
  });

  test('TwinMind keeps a grant retryable after unusable replacements', () async {
    const auth = TwinMindAuthorization('project', 'test');
    final stored = jsonEncode({'subject': 'a', 'project': 'project', 'refresh': 'old'});
    final claims = <String, Object>{'sub': 'a', 'aud': 'project',
      'iss': 'https://securetoken.google.com/project'};
    for (final token in ['broken', jwt(claims), jwt({...claims, 'exp': 1})]) {
      final client = MockClient((_) async => reply({'id_token': token}));
      await expectLater(auth.renew(client, stored), throwsA(isA<LlmOAuthFlowException>()));
    }
    final revoked = MockClient((_) async => http.Response(
      jsonEncode({'error': {'message': 'INVALID_REFRESH_TOKEN'}}), 400,
      headers: {'content-type': 'application/json'}));
    await expectLater(auth.renew(revoked, stored), throwsA(isA<WebsiteReauthorization>()));
  });

  test('TwinMind rotation pins the Firebase subject', () async {
    const auth = TwinMindAuthorization('project', 'test');
    String token(String sub) => jwt({
      'sub': sub, 'iss': 'https://securetoken.google.com/project',
      'aud': 'project', 'exp': 4102444800,
    });
    final input = auth.importGrant(jsonEncode({'id_token': token('a'), 'refresh_token': 'old'}));
    var subject = 'a';
    final client = MockClient((request) async {
      expect(request.url.host, 'securetoken.googleapis.com');
      expect(request.followRedirects, isFalse);
      return reply({'id_token': token(subject), 'refresh_token': 'new'});
    });
    final first = await auth.renew(client, input);
    expect(jsonDecode(first.stored)['refresh'], 'new');
    subject = 'b';
    await expectLater(auth.renew(client, first.stored), throwsA(isA<WebsiteReauthorization>()));
  });

  test('Substrate PKCE restores only a matching resource', () async {
    const tenant = '11111111-1111-1111-1111-111111111111';
    const auth = M365WebAuthorization(tenant, '22222222-2222-2222-2222-222222222222');
    final redirect = Uri.parse('http://127.0.0.1:45678/auth/callback');
    var audience = 'https://substrate.office.com';
    final client = MockClient((request) async {
      expect(request.url.host, 'login.microsoftonline.com');
      expect(request.followRedirects, isFalse);
      return reply({
        'access_token': jwt({'aud': audience, 'tid': tenant, 'oid': tenant,
          'scp': 'M365Chat.Read sydney.readwrite', 'exp': 4102444800}),
        'token_type': 'Bearer', 'refresh_token': 'refresh',
      });
    });
    final grant = await auth.authorize(client, redirect, (uri) async => redirect.replace(
        queryParameters: {'state': uri.queryParameters['state']!, 'code': 'sample'}));
    final restored = await auth.renew(client, grant!.stored);
    for (final token in ['broken', jwt({'aud': audience, 'exp': 1})]) {
      final stale = MockClient((_) async => reply({
        'access_token': token, 'token_type': 'Bearer',
      }));
      await expectLater(auth.renew(stale, restored.stored), throwsA(isA<LlmOAuthFlowException>()));
    }
    audience = 'https://graph.microsoft.com';
    await expectLater(auth.renew(client, restored.stored), throwsA(isA<WebsiteReauthorization>()));
  });
}
