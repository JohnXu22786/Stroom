import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/personal_code_assist.dart';

void main() {
  test('Antigravity requires its own grant and lists available project models', () async {
    final http = Dio();
    final calls = <RequestOptions>[];
    var assigned = false;
    Map onboard(RequestOptions request) {
      expect(request.data['tier_id'], 'free-tier');
      assigned = true;
      return {'done': true};
    }
    http.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      calls.add(request);
      expect(request.followRedirects, isFalse);
      final data = switch (request.uri.path) {
        '/v1/userinfo' => {'sub': 'subject'},
        '/v1internal:loadCodeAssist' => {
          'allowedTiers': [{'id': 'free-tier', 'isDefault': true}],
          if (assigned) 'cloudaicompanionProject': {'id': 'project'},
        },
        '/v1internal:onboardUser' => onboard(request),
        '/v1internal:fetchAvailableModels' => {
          'models': {'gemini-chat': {}, 'old': {}, 'gemini-image': {}},
          'deprecatedModelIds': {'old': {}},
        },
        _ => throw StateError('Unexpected request'),
      };
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: data));
    }));
    final adapter = PersonalAntigravity('app', http, 'secret');
    String grant(String provider) => jsonEncode({
      'provider': provider, 'client_id': 'app', 'access_token': 'token',
      'expires_at': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
    });
    await expectLater(adapter.inspect(grant('antigravity')), throwsA(isA<LlmAccountConnectorException>()));
    expect(calls, isEmpty);
    await expectLater(adapter.inspect(grant(adapter.provider)), throwsA(isA<PersonalProjectRequired>()));
    expect(assigned, isFalse);
    final access = await adapter.inspectLogin(grant(adapter.provider), () => true);
    expect(assigned, isTrue);
    await adapter.inspect(grant(adapter.provider));
    expect(calls.where((call) => call.uri.path.endsWith(':onboardUser')), hasLength(1));
    expect(access.models.single.upstreamModelId, 'gemini-chat');
    expect(calls.last.data, {'project': 'project'});
    expect(calls.last.uri.host, 'cloudcode-pa.googleapis.com');
  });
}
