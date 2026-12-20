import 'package:stroom/services/llm_account_migration_service.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/llm_connector_http_client.dart';
import 'package:stroom/services/llm_routing_service.dart';
import 'package:stroom/models/llm_account.dart';
import 'package:stroom/src/ai_gateway/ai_gateway_facade.dart';
import 'package:stroom/providers/llm_routed_chat_provider.dart';

import 'dart:convert';

import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/llm_model_group_provider.dart';
import 'package:stroom/providers/provider_config.dart'
    show ProviderEntry, ProviderEntriesState;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:stroom/services/personal_claude.dart';
import 'package:stroom/services/personal_code_assist.dart';
import 'package:stroom/services/personal_oauth_exchange.dart';

import 'package:stroom/services/llm_oauth_flow.dart';

class _Claude extends PersonalClaude {
  _Claude(Dio http, String client)
    : super(client, http, personalPlans: const {});
  @override
  Dio openTurn(Map<String, String> headers) =>
      http.clone(options: BaseOptions(headers: headers));
}

class _Gemini extends PersonalCodeAssist {
  _Gemini(Dio http, String project)
    : super(
        'client',
        http,
        personalTierIds: const {},
        fallbackProject: project,
        desktopClientSecret: project == 'personal-project'
            ? 'desktop-test'
            : '',
      );
  @override
  Dio openTurn(Map<String, String> headers) =>
      http.clone(options: BaseOptions(headers: headers));
}

void main() {
  test('Claude rejects a repeated model cursor without a partial catalog', () async {
    final http = Dio();
    var pages = 0;
    http.interceptors.add(InterceptorsWrapper(onRequest: (r, handler) {
      final profile = r.uri.path == '/api/oauth/profile';
      if (!profile) pages++;
      handler.resolve(Response<Map>(requestOptions: r, statusCode: 200, data: profile
          ? {
              'account': {'uuid': 'id'},
              'organization': {'uuid': 'org', 'organization_type': 'claude_max', 'rate_limit_tier': 'max'},
            }
          : {
              'data': [{'id': 'claude-test'}],
              'last_id': 'claude-test',
              'has_more': true,
            }));
    }));
    final grant = jsonEncode({
      'provider': 'claude', 'client_id': 'test', 'access_token': 'mock',
      'expires_at': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
    });
    await expectLater(_Claude(http, 'test').inspect(grant),
        throwsA(isA<LlmAccountConnectorException>()));
    expect(pages, 2);
  });
  for (final id in [
    'personal',
    'free-tier',
    'legacy-tier',
    'standard-tier',
    'unmapped',
  ]) {
    test('Gemini currentTier mapping $id', () async {
      String? creditType;
      var managed = false;
      final dio = Dio();
      var quota = false;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) {
            final data = switch (r.uri.path) {
              '/v1/userinfo' => {'sub': 'id'},
              '/v1internal:loadCodeAssist' => {
                'currentTier': {
                  'id': id,
                  if (managed) 'userDefinedCloudaicompanionProject': true,
                  if (creditType != null)
                    'availableCredits': [
                      {'creditType': creditType, 'creditAmount': '0'},
                    ],
                },
                'cloudaicompanionProject': 'example-project',
              },
              '/v1internal:retrieveUserQuota' => {
                'buckets': [
                  {'modelId': 'gemini-test'},
                ],
              },
              _ => throw StateError('unexpected endpoint'),
            };
            quota = r.uri.path.endsWith(':retrieveUserQuota');
            h.resolve(
              Response<Map>(requestOptions: r, statusCode: 200, data: data),
            );
          },
        ),
      );
      final grant = jsonEncode({
        'provider': 'gemini',
        'client_id': 'client',
        'access_token': 'mock',
        'expires_at': DateTime.utc(2099).toIso8601String(),
      });
      Future<PersonalAccess> inspect(Set<String> tiers) => PersonalCodeAssist(
        'client',
        dio,
        personalTierIds: tiers,
      ).inspect(grant);
      await expectLater(
        inspect({}),
        throwsA(isA<LlmAccountConnectorException>()),
      );
      expect(quota, isFalse);
      creditType = 'CREDIT_TYPE_UNSPECIFIED';
      await expectLater(
        inspect({}),
        throwsA(isA<LlmAccountConnectorException>()),
      );
      creditType = 'GOOGLE_ONE_AI';
      managed = true;
      await expectLater(
        inspect({}),
        throwsA(isA<LlmAccountConnectorException>()),
      );
      managed = false;
      if (id == 'personal' || id == 'unmapped') {
        expect(
          (await inspect({})).models.single.upstreamModelId,
          'gemini-test',
        );
      } else {
        await expectLater(
          inspect({}),
          throwsA(isA<LlmAccountConnectorException>()),
        );
        expect(quota, isFalse);
      }
      if (id == 'personal') creditType = null;
      final result = inspect({
        'personal',
        'free-tier',
        'legacy-tier',
        'standard-tier',
      });
      if (id == 'personal') {
        expect((await result).models.single.upstreamModelId, 'gemini-test');
      } else {
        await expectLater(result, throwsA(isA<LlmAccountConnectorException>()));
      }
      expect(quota, id == 'personal');
    });
  }
  for (final (claude, fallback, custom) in [
    (true, false, false),
    (true, true, false),
    (false, false, true),
    (false, true, false),
    (false, true, true),
  ]) {
    test('personal SSE claude=$claude fallback=$fallback custom=$custom', () async {
      final dio = Dio();
      final builtin = claude && fallback;
      final client = builtin
          ? LlmOAuthAuthorizationAttempt.claudeCodeClientId
          : 'client';
      final PersonalOAuthExchange adapter = claude
          ? _Claude(dio, client)
          : _Gemini(dio, fallback && !custom ? 'personal-project' : '');
      late String state, challenge;
      var calls = 0;
      var renewals = 0;
      int? rejection;
      String? rejectedPath;
      final model = claude ? 'claude-test' : 'gemini-test';
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) {
            calls++;
            if (r.uri.path == rejectedPath) {
              h.reject(DioException.badResponse(statusCode: rejection!,
                requestOptions: r, response: Response<Map>(requestOptions: r,
                  statusCode: rejection)));
              return;
            }
            if (r.uri.path.endsWith('/token')) {
              expect(
                r.data['client_secret'],
                custom
                    ? 'runtime-test'
                    : (!claude && fallback ? 'desktop-test' : null),
              );
            }
            if (r.uri.path.endsWith(':loadCodeAssist')) {
              final requested = r.data['cloudaicompanionProject'];
              expect(r.data['metadata']['duetProject'], requested);
              if (!custom && !fallback) {
                expect(r.data.containsKey('cloudaicompanionProject'), isFalse);
                expect(r.data['metadata'].containsKey('duetProject'), isFalse);
              } else if (!custom || renewals > 0) {
                expect(requested, fallback ? 'personal-project' : 'ignored-project');
              }
            }
            if (r.uri.path.endsWith(':retrieveUserQuota')) {
              expect(r.data['project'], 'personal-project');
            }
            expect(r.followRedirects, isFalse);
            if (r.uri.path.endsWith('/token') &&
                r.data['grant_type'] == 'refresh_token') {
              renewals++;
              if (rejection != null) {
                h.resolve(Response(requestOptions: r, statusCode: rejection,
                  data: {'error': rejection == 400 ? 'invalid_grant' : 'temporarily_unavailable'}));
                return;
              }
              expect(r.data['refresh_token'], 'first');
              expect(r.data['scope'], claude ? 'user:profile user:inference' : null);
              h.resolve(
                Response(
                  requestOptions: r,
                  statusCode: 200,
                  data: {
                    'access_token': 'renewed',
                    'expires_in': 3600,
                    if (claude) 'refresh_token': 'second',
                  },
                ),
              );
              return;
            }
            if (r.uri.path.endsWith('/token')) {
              final verifier = r.data['code_verifier'] as String;
              expect(
                base64Url
                    .encode(sha256.convert(ascii.encode(verifier)).bytes)
                    .replaceAll('=', ''),
                challenge,
              );
              expect(r.data['state'], claude ? state : null);
            } else {
              expect(
                r.headers['Authorization'],
                renewals == 0 ? 'Bearer mock' : 'Bearer renewed',
              );
            }
            if (r.responseType == ResponseType.stream) {
              expect(
                r.uri.host,
                claude ? 'api.anthropic.com' : 'cloudcode-pa.googleapis.com',
              );
              expect(r.data['model'], model);
              if (!claude) expect(r.data['project'], 'personal-project');
              final data = claude
                  ? '{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"answer"}}\n\ndata: {"type":"message_stop"}'
                  : '{"response":{"candidates":[{"content":{"parts":[{"text":"answer"}]},"finishReason":"STOP"}]}}';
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
                  'organization_type': 'claude_pro',
                  'rate_limit_tier': 'pro',
                },
              },
              '/v1/models' when r.uri.queryParameters['after_id'] == 'other' => {
                'data': [{'id': model}, {'id': model}],
                'has_more': false,
              },
              '/v1/models' => {
                'data': [{'id': 'other'}],
                'last_id': 'other',
                'has_more': true,
              },
              '/v1/userinfo' => {'sub': 'id'},
              '/v1internal:loadCodeAssist' => {
                'paidTier': {'id': 'personal'},
                if (!fallback) 'cloudaicompanionProject': 'personal-project',
              },
              '/v1internal:retrieveUserQuota' => {
                'buckets': [
                  {'modelId': model},
                  {'modelId': model},
                  {'modelId': 'gemini-embedding-001'},
                  {'modelId': 'gemini-2.5-flash-preview-tts'},
                  {'modelId': 'gemini-2.5-flash-native-audio-preview'},
                  {'modelId': 'gemini-live-2.5-flash-preview'},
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
      final prefs = _MemoryPreferences();
      final store = _MemoryCredentials();
      LlmAccountConnectorService build() => LlmAccountConnectorService(
        preferences: prefs,
        credentialStore: store,
        dio: dio,
        personalAdapters: [if (builtin) adapter],
        personalFactories: {
          adapter.provider: (id) {
            expect(id, client);
            return adapter;
          },
        },
      );
      final redirect = Uri.parse(
        builtin
            ? 'http://localhost:54545/callback'
            : 'http://127.0.0.1:5321/auth/callback',
      );
      expect(build().needsPersonalClient(adapter.provider), !builtin);
      var prompts = 0;
      var opened = 0;
      Future<LlmAccount?> login(bool cancel) => build().connectPersonal(
        personalClientId: builtin ? null : client,
        personalClientSecret: custom ? 'runtime-test' : null,
        requestPersonalProject: () async {
          prompts++;
          expect(custom && fallback, isTrue);
          if (cancel) return null;
          return 'personal-project';
        },
        fallbackProject: custom && !fallback ? 'ignored-project' : null,
        provider: adapter.provider,
        accountId: 'personal',
        displayName: 'Test',
        redirectUri: redirect,
        open: (url) async {
          opened++;
          expect(url.queryParameters.containsKey('client_secret'), isFalse);
          expect(url.queryParameters['code'], builtin ? 'true' : null);
          expect(url.queryParameters['redirect_uri'], redirect.toString());
          if (builtin)
            expect(url.queryParameters['scope'], 'user:profile user:inference');
          expect(url.queryParameters['access_type'], claude ? null : 'offline');
          expect(url.queryParameters['prompt'], claude ? null : 'consent');
          state = url.queryParameters['state']!;
          challenge = url.queryParameters['code_challenge']!;
          expect(url.queryParameters['code_challenge_method'], 'S256');
          return redirect.replace(
            queryParameters: {'state': state, 'code': 'code'},
          );
        },
      );
      if (custom && fallback) {
        expect(await login(true), isNull);
        expect(store.values, isEmpty);
        expect(await build().listAccounts(), isEmpty);
      }
      final saved = await login(false);
      expect(prompts, custom && fallback ? 2 : 0);
      expect(opened, custom && fallback ? 2 : 1);
      expect(prefs.values.toString(), isNot(contains('mock')));
      final accounts = build();
      final restored = (await accounts.getAccount(saved!.id))!;
      final local = restored.models.single;
      expect(local.upstreamModelId, model);
      final group = LlmModelGroup(
        id: 'group',
        displayName: 'Group',
        members: [
          LlmModelGroupMember(
            accountId: restored.id,
            localModelId: local.id,
            upstreamModelId: model,
          ),
        ],
      );
      await accounts.saveModelGroup(group);
      final runtime = LlmChatRoutingRuntime(
        accountService: accounts,
        connectorClient: LlmConnectorHttpClient(
          accountService: accounts,
          dio: dio,
        ),
        routingService: LlmRoutingService(
          accountService: accounts,
          stateStore: LlmRoutingStateStore(preferences: prefs),
          concurrency: LlmConcurrencyReservations(),
        ),
      );
      final route = LlmRoutedChatProvider(
        runtime: Future.value(runtime),
        groupId: group.id,
        localModelId: local.id,
        endpointType: claude
            ? 'anthropic.messages'
            : 'google.gemini.generate_content',
      );
      final events = route.chatStream(const [
        {'role': 'user', 'content': 'hello'},
      ]);
      expect(await events.map((event) => event.text).join(), 'answer');
      final config = buildLlmModelGroupProviderConfigs(
        accounts: [restored],
        groups: [group],
      ).single;
      final entries = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'custom',
            type: 'llm',
            name: 'Custom',
            configs: [config],
          ),
        ],
      );
      final taskAdapter = ChatAdapter(routingRuntime: Future.value(runtime))
        ..configure(entries);
      addTearDown(taskAdapter.dispose);
      expect(taskAdapter.availableModels(entries), hasLength(1));
      final service = taskAdapter.getOrCreateService(
        'personal-task',
        entriesState: entries,
        modelReference: {
          'configId': config.id,
          'modelId': config.models.single.id,
        },
      );
      // ignore: invalid_use_of_visible_for_testing_member
      final task = service!.provider!.chatStream(const [
        {'role': 'user', 'content': 'hello'},
      ]);
      expect(await task.map((event) => event.text).join(), 'answer');
      for (final path in claude ? ['/api/oauth/profile', '/v1/models'] :
          ['/v1/userinfo', '/v1internal:loadCodeAssist', '/v1internal:retrieveUserQuota']) {
        rejectedPath = path;
        for (final status in [403, 401]) {
          rejection = status;
          await expectLater(accounts.discoverModels(restored, refreshRemote: true),
              throwsA(isA<LlmAccountConnectorException>()));
          expect((await accounts.getAccount(restored.id))!.status,
              status == 401 ? LlmAccountStatus.needsAttention : LlmAccountStatus.ready);
        }
        rejectedPath = null;
        rejection = null;
        await accounts.discoverModels(restored, refreshRemote: true);
        expect((await accounts.getAccount(restored.id))!.status, LlmAccountStatus.ready);
      }
      final beforeExpiry = calls;
      final key = restored.credentialRef!;
      final savedSecret = jsonDecode(store.values[key]!);
      final grant = jsonDecode(savedSecret['credential']);
      grant['expires_at'] = DateTime.utc(2000).toIso8601String();
      savedSecret['credential'] = jsonEncode(grant);
      store.values[key] = jsonEncode(savedSecret);
      final expiredService = build();
      await expectLater(expiredService.discoverModels(restored, refreshRemote: true),
          throwsA(isA<LlmAccountConnectorException>()));
      expect((await expiredService.getAccount(restored.id))!.status,
          LlmAccountStatus.needsAttention);
      expect(calls, beforeExpiry);
      final now = DateTime.now().toUtc();
      grant['expires_at'] = now.add(const Duration(seconds: 30)).toIso8601String();
      final valid = jsonEncode(grant);
      expect(await adapter.renewIfExpired(valid), valid);
      grant['refresh_token'] = 'first';
      grant['expires_at'] = now.add(const Duration(minutes: 5)).toIso8601String();
      final fresh = jsonEncode(grant);
      expect(await adapter.renewIfExpired(fresh), fresh);
      expect(renewals, 0);
      if (!fallback) {
        grant['expires_at'] = now.add(const Duration(seconds: 30)).toIso8601String();
      } else {
        grant['expires_at'] = DateTime.utc(2000).toIso8601String();
      }
      savedSecret['credential'] = jsonEncode(grant);
      store.values[key] = jsonEncode(savedSecret);
      final refreshed = build();
      for (final status in [503, 400]) {
        rejection = status;
        await expectLater(refreshed.discoverModels(restored, refreshRemote: true),
            throwsA(isA<LlmAccountConnectorException>()));
        expect(store.values[key], jsonEncode(savedSecret));
        expect((await refreshed.getAccount(restored.id))!.status,
            status == 400 ? LlmAccountStatus.needsAttention : LlmAccountStatus.ready);
      }
      rejection = null;
      renewals = 0;
      await Future.wait([
        for (var i = 0; i < 2; i++)
          refreshed.discoverModels(restored, refreshRemote: true),
      ]);
      expect(renewals, 1);
      expect((await refreshed.getAccount(restored.id))!.status, LlmAccountStatus.ready);
      final updated = jsonDecode(jsonDecode(store.values[key]!)['credential']);
      expect(updated['refresh_token'], claude ? 'second' : 'first');
      expect(updated['access_token'], 'renewed');
      expect(store.values.toString(), isNot(contains('desktop-test')));
      expect(prefs.values.toString(), isNot(contains('desktop-test')));
      expect(prefs.values.toString(), isNot(contains('runtime-test')));
      expect(updated['client_secret'], custom ? 'runtime-test' : null);
      final settings = await build().personalLoginSettings(
        restored.id,
        adapter.provider,
      );
      expect(settings, {
        'personalClientId': client,
        if (custom)
          'googleCloudProjectId': fallback
              ? 'personal-project'
              : 'ignored-project',
      });
      expect(
        await build().personalLoginSettings('another', adapter.provider),
        isEmpty,
      );
      final previous = store.values[key]!;
      store.values[key] = jsonEncode({
        ...jsonDecode(previous) as Map,
        'account': 'other',
      });
      expect(
        await build().personalLoginSettings(restored.id, adapter.provider),
        isEmpty,
      );
      store.values[key] = previous;
      renewals = 0;
      final signedIn = await build().connectPersonal(
        personalClientId: settings['personalClientId'],
        fallbackProject: settings['googleCloudProjectId'],
        provider: adapter.provider,
        accountId: restored.id,
        displayName: 'Test',
        redirectUri: redirect,
        open: (url) async {
          expect(url.queryParameters['client_id'], client);
          state = url.queryParameters['state']!;
          challenge = url.queryParameters['code_challenge']!;
          return redirect.replace(
            queryParameters: {'state': state, 'code': 'code'},
          );
        },
      );
      expect(signedIn!.id, restored.id);
      expect(
        await build().personalLoginSettings(restored.id, adapter.provider),
        settings,
      );
    });
  }
}

class _MemoryPreferences implements LlmAccountPreferences {
  final Map<String, String> values = {};
  String? failNextWriteKey;

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }

  @override
  Future<bool> setString(String key, String value) async {
    if (failNextWriteKey == key) {
      failNextWriteKey = null;
      return false;
    }
    values[key] = value;
    return true;
  }
}

class _MemoryCredentials implements LlmCredentialStore {
  final Map<String, String> values = {};
  bool failNextWriteAfterPersist = false;

  @override
  Future<void> delete(String reference) async {
    values.remove(reference);
  }

  @override
  Future<String?> read(String reference) async {
    final value = values[reference];
    final hook = afterRead;
    afterRead = null;
    await hook?.call();
    return value;
  }

  Future<void> Function()? afterRead;

  @override
  Future<void> write(String reference, String secret) async {
    values[reference] = secret;
    if (failNextWriteAfterPersist) {
      failNextWriteAfterPersist = false;
      throw StateError('simulated partial credential-store write');
    }
  }
}
