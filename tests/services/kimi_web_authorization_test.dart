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
  test('legacy scope excludes official APIs, M365 and retained web services', () {
    for (final id in ['uc', 'venice-web', 'adapta-web', 'copilot-web', 'syntx', 'promptql', 'chatplayground']) {
      expect(legacyWebsite(id, 'session_token', null), isTrue);
    }
    for (final host in ['app.notion.com', 'gateway.meta.ai', 'platformapi.innerai.com',
      'huggingface.co', 'hyperagent.com', 't3.chat']) {
      expect(legacyWebsite('custom-openai-endpoint', 'cookie', 'https://$host/api'), isTrue);
      expect(legacyWebsite('custom-openai-endpoint', 'api_key', 'https://$host/api'), isFalse);
    }
    expect(legacyWebsite('copilot-m365-web', 'session_token', null), isFalse);
    expect(legacyWebsite('custom-openai-endpoint', 'cookie', 'https://v0.dev/api'), isFalse);
  });
}
