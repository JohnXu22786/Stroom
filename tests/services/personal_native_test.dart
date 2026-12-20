import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_oauth_flow.dart';
import 'package:stroom/services/personal_claude.dart';
import 'package:stroom/services/personal_code_assist.dart';
import 'package:stroom/services/personal_oauth_exchange.dart';

class _Claude extends PersonalClaude {
  _Claude(Dio http) : super('client', http, personalPlans: {'personal/pro'});
  @override
  Dio openTurn(Map<String, String> headers) =>
      http.clone(options: BaseOptions(headers: headers));
}

class _Gemini extends PersonalCodeAssist {
  _Gemini(Dio http) : super('client', http, personalTierIds: {'personal'});
  @override
  Dio openTurn(Map<String, String> headers) =>
      http.clone(options: BaseOptions(headers: headers));
}

void main() {
  for (final claude in [true, false]) {
    test('native personal token, models and SSE claude=$claude', () async {
      final dio = Dio();
      final PersonalOAuthExchange adapter = claude
          ? _Claude(dio)
          : _Gemini(dio);
      final attempt = LlmOAuthAuthorizationAttempt.personal(
        redirectUri: Uri.parse('http://127.0.0.1:5321/auth/callback'),
        endpoint: adapter.authorizationEndpoint,
        clientId: adapter.clientId,
        scope: adapter.scope,
      );
      final model = claude ? 'claude-test' : 'gemini-test';
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) {
            expect(r.followRedirects, isFalse);
            if (r.uri.path.endsWith('/token')) {
              expect(r.data['code_verifier'], attempt.codeVerifier);
              expect(r.data['state'], claude ? attempt.state : null);
            } else {
              expect(r.headers['Authorization'], 'Bearer mock');
            }
            if (r.responseType == ResponseType.stream) {
              expect(
                r.uri.host,
                claude ? 'api.anthropic.com' : 'cloudcode-pa.googleapis.com',
              );
              expect(r.data['model'], model);
              if (!claude) expect(r.data['project'], 'personal-project');
              final data = claude ? '{}' : '{"response":{}}';
              h.resolve(
                Response<ResponseBody>(
                  requestOptions: r,
                  statusCode: 200,
                  headers: Headers.fromMap({
                    'content-type': ['text/event-stream'],
                  }),
                  data: ResponseBody.fromString(
                    'data: $data\n\n',
                    200,
                    headers: const {
                      'content-type': ['text/event-stream'],
                    },
                  ),
                ),
              );
              return;
            }
            final Map data = switch (r.uri.path) {
              '/token' ||
              '/v1/oauth/token' => {'access_token': 'mock', 'expires_in': 3600},
              '/api/oauth/profile' => {
                'account': {'uuid': 'id'},
                'organization': {
                  'uuid': 'org',
                  'organization_type': 'personal',
                  'rate_limit_tier': 'pro',
                },
              },
              '/v1/models' => {
                'data': [
                  {'id': model},
                ],
              },
              '/v1/userinfo' => {'sub': 'id'},
              '/v1internal:loadCodeAssist' => {
                'paidTier': {'id': 'personal'},
                'cloudaicompanionProject': 'personal-project',
              },
              '/v1internal:retrieveUserQuota' => {
                'buckets': [
                  {'modelId': model},
                ],
              },
              _ => throw StateError('unexpected path'),
            };
            h.resolve(
              Response<Map>(requestOptions: r, statusCode: 200, data: data),
            );
          },
        ),
      );
      final token = await adapter.exchangeCallback(attempt, 'code');
      expect(
        (await adapter.inspect(token)).models.single.upstreamModelId,
        model,
      );
      final response = await adapter.submit(
        token,
        model,
        <String, dynamic>{'contents': []},
        stream: true,
        cancelToken: null,
      );
      expect(
        await utf8.decoder.bind(response as Stream<List<int>>).join(),
        'data: {}\n\n',
      );
    });
  }
}
