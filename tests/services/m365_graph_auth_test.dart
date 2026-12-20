import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:stroom/services/m365_graph_http.dart';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_oauth_flow.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/m365_graph_auth.dart';

import 'package:stroom/services/llm_credential_store.dart';

class _Store implements LlmCredentialStore {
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
  const client = '22222222-2222-4222-8222-222222222222';
  final redirect = Uri.parse('http://127.0.0.1:51234/auth/callback');
  LlmOAuthAuthorizationAttempt start({
    String directory = tenant,
    String app = client,
    Uri? target,
  }) => startGraphChatAuthorization(
    tenantId: directory,
    clientId: app,
    redirectUri: target ?? redirect,
  );
  for (final scenario in [
    'default',
    'restart',
    'rotate',
    'revoke',
    'reuse',
    'malformed',
  ]) {
    test('Graph renewal $scenario', () async {
      final attempt = startGraphChatAuthorization(
        tenantId: tenant,
        clientId: client,
        redirectUri: redirect,
        allowRenewal: scenario != 'default',
      );
      expect(
        attempt.authorizationUri.queryParameters['scope']!
            .split(' ')
            .contains('offline_access'),
        scenario != 'default',
      );
      final sent = <http.Request>[];
      final mock = MockClient((request) async {
        sent.add(request);
        return http.Response(
          jsonEncode({
            'token_type': 'Bearer',
            'expires_in': 3600,
            'access_token': 'access-${sent.length}',
            'scope': sent.length > 1 && scenario == 'revoke'
                ? 'Chat.Read'
                : graphChatPermissions.join(' '),
            if (sent.length == 1)
              'refresh_token': 'first'
            else if (scenario != 'reuse')
              'refresh_token': scenario == 'malformed' ? '' : 'next',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final grant = await exchangeGraphChatCode(
        mock,
        attempt,
        redirect.replace(
          queryParameters: {'state': attempt.state, 'code': 'mock'},
        ),
      );
      final denied = throwsA(isA<LlmOAuthFlowException>());
      if (scenario == 'restart') {
        final store = _Store();
        GraphAccountSession session([String directory = tenant]) =>
            GraphAccountSession(
              store: store,
              accountId: 'work',
              tenantId: directory,
              clientId: client,
            );
        final login = session();
        expect(
          await login.authorize(
            client: mock,
            redirectUri: redirect,
            open: (_) async => null,
          ),
          isFalse,
        );
        expect(store.values, isEmpty);
        sent.clear();
        expect(
          await login.authorize(
            client: mock,
            redirectUri: redirect,
            open: (url) async {
              expect(url.queryParameters['scope'], contains('offline_access'));
              return redirect.replace(
                queryParameters: {
                  'state': url.queryParameters['state']!,
                  'code': 'mock',
                },
              );
            },
          ),
          isTrue,
        );
        expect(store.values.values.single, 'first');
        await expectLater(session(client).restore(mock), denied);
        final restored = session();
        await Future.wait([restored.restore(mock), restored.restore(mock)]);
        expect(sent.length, 2);
        expect(restored.current!.accessToken, 'access-2');
        expect(store.values.values.single, 'next');
        await restored.disconnect();
        expect(store.values, isEmpty);
        await expectLater(restored.restore(mock), denied);
        return;
      }
      if (scenario == 'default') {
        expect(grant.canRenew, isFalse);
        await expectLater(grant.renew(mock), denied);
        expect(sent, hasLength(1));
        return;
      }
      expect(grant.canRenew, isTrue);
      Future<void> rejectOldGrant() async {
        final dio = Dio();
        addTearDown(dio.close);
        var requests = 0;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests++;
              handler.resolve(
                Response(requestOptions: options, statusCode: 401),
              );
            },
          ),
        );
        await expectLater(
          createM365GraphConversation(dio, token: CancelToken(), grant: grant),
          throwsA(isA<LlmConnectorAuthenticationRequired>()),
        );
        expect(requests, 0);
      }

      if (scenario == 'revoke' || scenario == 'malformed') {
        await expectLater(grant.renew(mock), denied);
        expect(grant.canRenew, isFalse);
        await rejectOldGrant();
        return;
      }
      final first = grant.renew(mock);
      expect(grant.isUsable, isFalse);
      await expectLater(grant.renew(mock), denied);
      final fresh = await first;
      await rejectOldGrant();
      expect(fresh.isUsable, isTrue);
      expect(fresh.accessToken, 'access-2');
      await fresh.renew(mock);
      expect(sent, hasLength(3));
      expect(sent[1].bodyFields['refresh_token'], 'first');
      expect(
        sent.last.bodyFields['refresh_token'],
        scenario == 'rotate' ? 'next' : 'first',
      );
      for (final request in sent.skip(1)) {
        expect(request.url, sent.first.url);
        expect(request.bodyFields['grant_type'], 'refresh_token');
        expect(request.bodyFields['client_id'], client);
        expect(request.bodyFields.containsKey('code'), isFalse);
        expect(request.followRedirects, isFalse);
      }
    });
  }
  for (final mode in [
    'ok',
    'qualified',
    'expired',
    'redirect',
    'partial',
    'error',
    'oversize',
    'wrong state',
    'bad token',
  ]) {
    test('Graph exchange $mode', () async {
      final attempt = start();
      final callback = redirect.replace(
        queryParameters: {
          'state': mode == 'wrong state' ? 'wrong' : attempt.state,
          'code': 'mock+code',
        },
      );
      final sent = <http.Request>[];
      final mock = MockClient((req) async {
        sent.add(req);
        return http.Response(
          jsonEncode({
            'access_token': mode == 'bad token'
                ? 'private demo'
                : 'private-demo',
            'expires_in': mode == 'expired' ? 0 : 3600,
            'token_type': 'Bearer',
            'scope': mode == 'partial'
                ? 'Chat.Read'
                : mode == 'qualified'
                ? attempt.authorizationUri.queryParameters['scope']
                : graphChatPermissions.join(' '),
            if (mode == 'error') 'error': 'private-demo',
            if (mode == 'oversize') 'padding': 'x' * 65536,
          }),
          mode == 'redirect' ? 307 : 200,
          headers: {'content-type': 'application/json'},
        );
      });
      final result = exchangeGraphChatCode(mock, attempt, callback);
      if (mode == 'ok' || mode == 'qualified') {
        final grant = await result;
        expect(grant.tenantId, tenant);
        expect(grant.accessToken, 'private-demo');
        expect(grant.expiresAt.isAfter(DateTime.now()), isTrue);
        expect(grant.toString(), isNot(contains('private-demo')));
        final dio = Dio();
        addTearDown(dio.close);
        final requests = <RequestOptions>[];
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests.add(options);
              handler.resolve(
                Response(requestOptions: options, statusCode: 401),
              );
            },
          ),
        );
        final denied = throwsA(isA<LlmConnectorAuthenticationRequired>());
        await expectLater(
          createM365GraphConversation(dio, token: CancelToken(), grant: grant),
          denied,
        );
        await expectLater(
          sendM365GraphTurn(
            dio,
            token: CancelToken(),
            grant: grant,
            conversationId: client,
            expectedTurn: 1,
            prompt: 'mock',
            timeZone: 'UTC',
          ),
          denied,
        );
        await dio.get<void>('https://example.invalid/');
        expect(requests, hasLength(3));
        for (final req in requests.take(2)) {
          expect(req.uri.origin, 'https://graph.microsoft.com');
          expect(req.headers['Authorization'], 'Bearer private-demo');
          expect(req.followRedirects, isFalse);
        }
        expect(requests.last.headers.containsKey('Authorization'), isFalse);
      } else {
        await expectLater(result, throwsA(isA<LlmOAuthFlowException>()));
      }
      await expectLater(
        exchangeGraphChatCode(mock, attempt, callback),
        throwsA(isA<LlmOAuthFlowException>()),
      );
      if (mode == 'wrong state') {
        expect(sent, isEmpty);
        return;
      }
      final req = sent.single;
      expect(
        req.url.toString(),
        'https://login.microsoftonline.com/$tenant/oauth2/v2.0/token',
      );
      expect(req.method, 'POST');
      expect(req.followRedirects, isFalse);
      expect(req.bodyFields, {
        'client_id': client,
        'code': 'mock+code',
        'code_verifier': attempt.codeVerifier,
        'redirect_uri': redirect.toString(),
        'grant_type': 'authorization_code',
        'scope': attempt.authorizationUri.queryParameters['scope'],
      });
    });
  }
  test('Graph uses scoped native PKCE and consumes a callback once', () {
    final attempt = start();
    final uri = attempt.authorizationUri;
    expect(uri.origin, 'https://login.microsoftonline.com');
    expect(uri.path, '/$tenant/oauth2/v2.0/authorize');
    final query = uri.queryParameters;
    expect(query['client_id'], client);
    expect(query['redirect_uri'], redirect.toString());
    expect(query['response_type'], 'code');
    expect(query['code_challenge_method'], 'S256');
    expect(
      query['code_challenge'],
      isNot(start().authorizationUri.queryParameters['code_challenge']),
    );
    expect(
      query['scope']!.split(' '),
      unorderedEquals(
        [
          'Sites.Read.All',
          'Mail.Read',
          'People.Read.All',
          'OnlineMeetingTranscript.Read.All',
          'Chat.Read',
          'ChannelMessage.Read.All',
          'ExternalItem.Read.All',
        ].map((s) => 'https://graph.microsoft.com/$s'),
      ),
    );
    final callback = redirect.replace(
      queryParameters: {'state': query['state']!, 'code': 'mock'},
    );
    expect(attempt.consumeCallback(callback).code, 'mock');
    expect(
      () => attempt.consumeCallback(callback),
      throwsA(isA<LlmOAuthFlowException>()),
    );
  });
  test('rejects wrong state, remote callbacks and invalid registrations', () {
    final error = throwsA(isA<LlmOAuthFlowException>());
    expect(
      () => start().consumeCallback(
        redirect.replace(query: 'state=wrong&code=mock'),
      ),
      error,
    );
    expect(() => start(target: redirect.replace(host: 'example.com')), error);
    expect(() => start(app: 'bad'), error);
    for (final id in [
      'common',
      'consumers',
      'organizations',
      '../',
      '9188040D-6C67-4C5B-B112-36A304B66DAD',
    ]) {
      expect(() => start(directory: id), error);
    }
  });
}
