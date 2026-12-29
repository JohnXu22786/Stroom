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
    http.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      calls.add(request);
      expect(request.followRedirects, isFalse);
      final data = switch (request.uri.path) {
        '/v1/userinfo' => {'sub': 'subject'},
        '/v1internal:loadCodeAssist' => {
          if (assigned) 'cloudaicompanionProject': {'id': 'project'},
        },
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
    assigned = true;
    final access = await adapter.inspect(grant(adapter.provider));
    expect(access.models.single.upstreamModelId, 'gemini-chat');
    expect(calls.last.data, {'project': 'project'});
    expect(calls.last.uri.host, 'cloudcode-pa.googleapis.com');
  });
}
