import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stroom/services/kimi_web_authorization.dart';
import 'package:stroom/services/website_grant.dart';
import 'package:stroom/services/llm_provider_preset_catalog.dart';

void main() {
  const previous = '{"subject":"a","refresh_token":"old"}';
  MockClient client(String subject, {int status = 200}) => MockClient((request) async {
    expect(request.url.toString(), 'https://www.kimi.ai/api/auth/token/refresh');
    expect(request.method, 'GET');
    expect(request.followRedirects, isFalse);
    expect(request.headers['Authorization'], 'Bearer old');
    final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': subject, 'exp': 4102444800})));
    return http.Response(jsonEncode({
      'access_token': 'mock.${payload.replaceAll("=", "")}.mock',
      'refresh_token': 'rotated',
    }), status, headers: {'content-type': 'application/json'});
  });

  test('Kimi keeps rotated grant separate from access', () async {
    final grant = await renewKimiWeb(client('a'), previous);
    expect(jsonDecode(grant.stored), {'subject': 'a', 'refresh_token': 'rotated'});
    expect(sameKimiUser(previous, grant), isTrue);
  });
  test('Kimi rejects account changes and distinguishes retry from rejection', () async {
    await expectLater(renewKimiWeb(client('b'), previous), throwsFormatException);
    await expectLater(renewKimiWeb(client('a', status: 401), previous),
        throwsA(isA<WebsiteReauthorization>()));
    await expectLater(renewKimiWeb(client('a', status: 429), previous), throwsFormatException);
  });
  test('manual website imports exclude API and delegated accounts', () {
    expect(manualWebsiteImports, hasLength(13));
    expect(manualWebsiteImports, contains('twinmind'));
    expect(manualWebsiteImports, isNot(contains('uc')));
    expect(manualWebsiteImports, containsAll(['copilot-web', 'notion-web', 'inner-ai']));
    for (final id in ['copilot-m365-web', 'github', 'openai-compatibility', 'v0-web']) {
      expect(manualWebsiteImports, isNot(contains(id)));
    }
  });
}
