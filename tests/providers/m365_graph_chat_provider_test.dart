import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stroom/providers/m365_graph_chat_provider.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';
import 'package:stroom/services/m365_graph_auth.dart';

import 'package:stroom/services/llm_credential_store.dart';

class _Credentials implements LlmCredentialStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

void main() {
  const tenant = '11111111-1111-4111-8111-111111111111';
  const id = '22222222-2222-4222-8222-222222222222';
  for (final mode in [
    'restart',
    'sync',
    'stream',
    'queued',
    'tenant',
    'withdraw',
    'late',
    'cancel',
    'media',
    'tools',
    'blank',
    'model',
  ]) {
    test('organizational Graph provider $mode', () async {
      final redirect = Uri.parse('http://127.0.0.1:51234/auth/callback');
      final attempt = startGraphChatAuthorization(
        tenantId: tenant,
        clientId: id,
        redirectUri: redirect,
        allowRenewal: mode == 'restart',
      );
      GraphChatGrant? grant = await exchangeGraphChatCode(
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'access_token': 'mock',
              'refresh_token': 'refresh',
              'token_type': 'Bearer',
              'expires_in': 3600,
              'scope': graphChatPermissions.join(' '),
            }),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
        attempt,
        redirect.replace(
          queryParameters: {'state': attempt.state, 'code': 'mock'},
        ),
      );
      final dio = Dio();
      addTearDown(dio.close);
      final token = CancelToken();
      final sent = <RequestOptions>[];
      const prompt = 'system: demo\n\nuser: hello';
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) {
            sent.add(r);
            final create = sent.length == 1;
            if ((create && mode == 'withdraw') || (!create && mode == 'late'))
              grant = null;
            if (mode == 'cancel') token.cancel();
            final streaming = !create && mode != 'sync';
            final payload = jsonEncode(
              create
                  ? {'id': id, 'status': 'active', 'turnCount': 0}
                  : {
                      'id': id,
                      'state': 'active',
                      'turnCount': 1,
                      'messages': [
                        for (final text in [prompt, 'reply'])
                          {
                            'id': text,
                            'text': text,
                            '@odata.type': '#microsoft.graph.copilotConversationResponseMessage',
                          },
                      ],
                    },
            );
            final code = create ? 201 : 200;
            h.resolve(
              Response<ResponseBody>(
                requestOptions: r,
                statusCode: code,
                headers: Headers.fromMap({
                  'content-type': [
                    streaming ? 'text/event-stream' : 'application/json',
                  ],
                }),
                data: ResponseBody.fromString(
                  streaming ? 'data: $payload\n\n' : payload,
                  code,
                ),
              ),
            );
          },
        ),
      );
      final credentials = _Credentials();
      GraphAccountSession session() => GraphAccountSession(
        store: credentials,
        accountId: 'org',
        tenantId: tenant,
        clientId: id,
      );
      if (mode == 'restart') await session().save(grant!);
      final provider = mode == 'restart'
          ? await M365GraphChatProvider.fromSession(
              session: session(),
              client: dio,
              timeZone: 'UTC',
              authorizationClient: MockClient((request) async {
                expect(request.bodyFields['refresh_token'], 'refresh');
                return http.Response(
                  jsonEncode({
                    'access_token': 'mock',
                    'token_type': 'Bearer',
                    'expires_in': 3600,
                    'scope': graphChatPermissions.join(' '),
                  }),
                  200,
                  headers: {'content-type': 'application/json'},
                );
              }),
            )
          : M365GraphChatProvider(
              client: dio,
              tenantId: mode == 'tenant' ? id : tenant,
              timeZone: 'UTC',
              currentGrant: () => grant,
            );
      final messages = [
        {'role': 'user', 'content': mode == 'blank' ? ' ' : 'hello'},
      ];
      if (mode == 'queued') {
        final authorized = grant;
        grant = null;
        final queued = provider.chatStream(messages);
        grant = authorized;
        await expectLater(
          queued,
          emitsError(isA<LlmConnectorAuthenticationRequired>()),
        );
        expect(sent, isEmpty);
        return;
      }
      final result = mode == 'sync'
          ? provider.chat(messages, system: 'demo')
          : provider
                .chatStream(
                  messages,
                  system: 'demo',
                  cancelToken: token,
                  model: mode == 'model' ? 'other' : null,
                  tools: mode == 'tools'
                      ? [
                          {'type': 'function'},
                        ]
                      : null,
                  extraParams: mode == 'media'
                      ? {
                          'modalities': ['audio'],
                        }
                      : null,
                )
                .map((e) => e.text)
                .join();
      if (mode == 'sync' || mode == 'stream' || mode == 'restart') {
        expect(await result, 'reply');
        expect(sent, hasLength(2));
        expect(sent.last.data['message']['text'], prompt);
        expect(
          sent.last.uri.pathSegments.last,
          mode == 'sync' ? 'chat' : 'chatOverStream',
        );
      } else {
        await expectLater(
          result,
          throwsA(switch (mode) {
            'tenant' ||
            'withdraw' ||
            'late' => isA<LlmConnectorAuthenticationRequired>(),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            _ => isA<FormatException>(),
          }),
        );
        expect(
          sent,
          hasLength(switch (mode) {
            'withdraw' || 'cancel' => 1,
            'late' => 2,
            _ => 0,
          }),
        );
      }
    });
  }
}
