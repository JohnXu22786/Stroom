import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/deepseek_chat_request.dart';
import 'package:stroom/services/deepseek_personal_adapter.dart';
import 'package:stroom/services/personal_sse.dart';
import 'package:stroom/services/kimi_personal_adapter.dart';
import 'package:stroom/models/llm_account.dart';
import 'package:stroom/models/ai_stream_event.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/llm_routed_chat_provider.dart';
import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/claude_cli_service.dart';
import 'package:stroom/services/google_cli_service.dart';
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/llm_account_migration_service.dart';
import 'package:stroom/services/llm_chat_runtime.dart';
import 'package:stroom/services/llm_connector_http_client.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/auggie_cli_service.dart';
import 'package:stroom/services/codex_app_server_service.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/services/llm_model_group_provider.dart';
import 'package:stroom/services/llm_provider_preset_catalog.dart';
import 'package:stroom/services/llm_routing_service.dart';
import '../fixtures/vertex_service_account.dart';

class _KimiFixture extends _PersonalFixture with KimiPersonalAdapter {
  _KimiFixture({this.status}) : super('moonshot');
  final int? status;
  @override
  Dio openKimiClient(String credential) {
    expect(credential, 'private-moonshot');
    final client = Dio();
    client.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests++;
      expect(request.uri.host, 'www.kimi.ai');
      if (status == 200) {
        final payload = utf8.encode(jsonEncode({
          'error': {'code': 'unauthenticated', 'message': credential},
        }));
        const headers = {
          'content-type': ['application/connect+json']
        };
        return handler.resolve(Response<ResponseBody>(
          requestOptions: request,
          statusCode: 200,
          headers: Headers.fromMap(headers),
          data: ResponseBody.fromBytes(
              [2, 0, 0, 0, payload.length, ...payload], 200,
              headers: headers),
        ));
      }
      if (status != null) {
        return handler.reject(DioException(
          requestOptions: request,
          message: credential,
          response: Response(requestOptions: request, statusCode: status),
        ));
      }
      final data = request.data as Uint8List;
      final json = jsonDecode(utf8.decode(data.sublist(5)));
      expect(json['message']['blocks'][0]['text']['content'], 'hello');
      final reply = utf8.encode(
          '{"op":"set","mask":"block.text","block":{"text":{"content":"reply"}}}');
      const headers = {
        'content-type': ['application/connect+json']
      };
      handler.resolve(Response(
        requestOptions: request,
        statusCode: 200,
        headers: Headers.fromMap(headers),
        data: ResponseBody.fromBytes([
          0,
          0,
          0,
          0,
          reply.length,
          ...reply,
          2,
          0,
          0,
          0,
          2,
          123,
          125,
        ], 200, headers: headers),
      ));
    }));
    return client;
  }
}

class _DeepSeekFixture extends _PersonalFixture with DeepSeekPersonalAdapter {
  final bool resolved;
  String? corruptFrame;
  final flags = <(bool, bool)>[];
  _DeepSeekFixture({this.reject, this.resolved = false}) : super('deepseek');
  final String? reject;
  final operations = <String>[];

  @override
  Map<String, DeepSeekChatMode> deepSeekModesFor(String credential) {
    expect(credential, 'private-deepseek');
    return _PersonalFixture.deepSeekModes;
  }

  @override
  Dio openDeepSeekClient(String credential, CancelToken? cancelToken) {
    expect(credential, 'private-deepseek');
    const data =
        'data: {"p":"response/fragments","v":{"type":"ANSWER","content":"reply"}}\n\ndata: {"p":"response/status","v":"FINISHED"}\n\n';
    final frame = corruptFrame;
    final transport = frame == 'json-limit'
        ? _SseAdapter(['{"code":40002}'],
            contentType: 'application/json', captureBody: true)
        : _SseAdapter([
            frame == 'blank'
                ? data.replaceFirst('reply', '  ')
                : frame == 'truncated'
                    ? data.substring(0, data.lastIndexOf('data:'))
                    : frame == 'empty'
                        ? ''
                        : frame == 'status-only'
                            ? data.substring(
                                data.indexOf('data: {"p":"response/status"'))
                            : frame == 'thinking-only'
                                ? data.replaceFirst('ANSWER', 'THINK')
                                : frame == null
                                    ? data
                                    : data.replaceFirst(
                                        'data: {"p":"response/status"',
                                        'data: $frame\n\ndata: {"p":"response/status"'),
          ], captureBody: true);
    final client = Dio()..httpClientAdapter = transport;
    var created = 0;
    client.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      final operation = options.uri.pathSegments.last;
      operations.add(operation);
      if (operation == reject) {
        if (resolved) {
          return handler
              .resolve(Response(requestOptions: options, statusCode: 401));
        }
        return handler.reject(DioException(
          requestOptions: options,
          message: credential,
          response: Response(requestOptions: options, statusCode: 401),
        ));
      }
      if (options.uri.path == '/api/v0/chat_session/create') {
        expect(options.uri.origin, 'https://chat.deepseek.com');
        expect(options.followRedirects, isFalse);
        expect(options.data, isEmpty);
        if (frame == 'create-limit' || frame == 'create-auth') {
          return handler.resolve(Response(
              requestOptions: options,
              statusCode: 200,
              data: {'code': frame == 'create-auth' ? 40003 : 40002}));
        }
        created++;
        return handler
            .resolve(Response(requestOptions: options, statusCode: 200, data: {
          'data': {
            'biz_data': {
              'chat_session': {'id': 'session-$requests'}
            }
          }
        }));
      }
      expect(created, 1);
      expect(options.followRedirects, isFalse);
      expect(options.uri.origin, 'https://chat.deepseek.com');
      if (options.uri.path == '/api/v0/chat_session/delete') {
        expect(options.cancelToken, isNot(same(cancelToken)));
        expect(options.data, {'chat_session_id': 'session-$requests'});
        if (reject == 'completion') {
          return handler
              .resolve(Response(requestOptions: options, statusCode: 200));
        }
        expect(transport.requestCount, 1);
        final payload = jsonDecode(transport.lastBody!);
        expect(payload['chat_session_id'], 'session-$requests');
        expect(payload['model_type'], 'expert');
        flags.add((payload['thinking_enabled'], payload['search_enabled']));
        expect(payload['prompt'], 'hello');
        expect(payload.containsKey('messages'), isFalse);
        requests++;
        return handler
            .resolve(Response(requestOptions: options, statusCode: 200));
      }
      expect(options.uri.path, '/api/v0/chat/completion');
      handler.next(options);
    }));
    return client;
  }
}

abstract class _PersonalFixture implements PersonalInferenceAdapter {
  _PersonalFixture(this.provider);
  static const deepSeekModes = {'mock-expert': DeepSeekChatMode.expert};
  String get modelId => switch (provider) {
        'moonshot' => 'k3',
        'deepseek' => deepSeekModes.keys.single,
        _ => 'fixture-model',
      };
  bool audioRevoked = false;
  bool visionRevoked = false;
  bool toolsRevoked = false;
  bool get tools =>
      !toolsRevoked && (provider == 'claude' || provider == 'gemini');
  @override
  final String provider;
  @override
  Uri get authorizationEndpoint => provider == 'gemini'
      ? Uri.https('accounts.google.com', '/o/oauth2/v2/auth')
      : Uri.https('$provider.invalid', '/authorize');
  @override
  String get clientId => 'test-$provider';
  @override
  String get scope => provider == 'gemini'
      ? 'https://www.googleapis.com/auth/cloud-platform'
      : 'fixture';
  @override
  Future<String> exchange(String code, String verifier, Uri redirect) async {
    expect(code, 'test-code');
    expect(verifier.length, greaterThanOrEqualTo(43));
    expect(redirect.path, expectedCallbackPath);
    final delay = nextExchange;
    nextExchange = null;
    await delay?.call();
    return 'private-$provider';
  }

  String expectedCallbackPath = '/auth/callback';
  Future<void> Function()? nextExchange;
  Future<void> Function()? nextInspection;
  bool offline = false;
  bool reuseLocalId = false;
  String? refreshedModel;
  bool entitled = true;
  bool expired = false;
  String subject = 'member';
  int requests = 0;
  @override
  Future<PersonalAccess> inspect(String credential) async {
    expect(credential, 'private-$provider');
    if (offline) throw StateError('network unavailable');
    final result = PersonalAccess(
      subject: subject,
      personalInference: entitled,
      expiresAt: DateTime.now().toUtc().add(Duration(hours: expired ? -1 : 1)),
      models: [
        LlmUpstreamModel(
          id: reuseLocalId ? 'local' : refreshedModel ?? 'local',
          upstreamModelId: refreshedModel ?? modelId,
          displayName: 'Fixture',
          capabilities: {
            'chat': true,
            'streaming': true,
            'tools': tools,
            if (provider == 'gemini') 'audio': !audioRevoked,
            if (provider == 'claude' || provider == 'gemini')
              'vision': !visionRevoked,
          },
        ),
      ],
    );
    final delay = nextInspection;
    nextInspection = null;
    await delay?.call();
    return result;
  }
}

class _FailingSseFixture extends _SseFixture {
  _FailingSseFixture(super.provider, this.failEndpoint);
  final bool failEndpoint;
  int resolved = 0;
  int opened = 0;

  @override
  Uri personalEndpoint(String credential, String model) {
    resolved++;
    if (failEndpoint) throw StateError(credential);
    return super.personalEndpoint(credential, model);
  }

  @override
  Dio openPersonalClient(String credential) {
    opened++;
    throw StateError(credential);
  }
}

class _LateDenial extends _SseFixture {
  _LateDenial(super.provider, {this.success = false, this.heartbeat = false});
  final bool heartbeat;
  final bool success;
  Object? captured;
  final sent = Completer<void>();
  final release = Completer<void>();

  @override
  Dio openPersonalClient(String credential) => Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) async {
      captured = request.data;
      if (heartbeat) {
        Stream<Uint8List> chunks() async* {
          yield Uint8List.fromList(utf8.encode(': ping\n\n'));
          await release.future;
          yield Uint8List.fromList(utf8.encode('data: {}\n\n'));
        }

        handler.resolve(Response<ResponseBody>(
            requestOptions: request,
            statusCode: 200,
            headers: Headers.fromMap({
              'content-type': ['text/event-stream']
            }),
            data: ResponseBody(chunks(), 200)));
        return;
      }
      sent.complete();
      await release.future;
      if (success) {
        handler.resolve(Response<ResponseBody>(
            requestOptions: request,
            statusCode: 200,
            headers: Headers.fromMap({
              'content-type': ['text/event-stream']
            }),
            data: ResponseBody.fromString('data: {}\n\n', 200)));
        return;
      }
      handler.reject(DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: 401)));
    }));
}

class _SseFixture extends _PersonalFixture with PersonalSseAdapter {
  _SseFixture(super.provider);
  bool errorEvent = false;
  bool truncated = false;
  bool replay = false;
  String? invalidInput;
  bool lateFailure = false;
  static const candidateFailures = {
    'blocked':
        'data: {"promptFeedback":{"blockReason":"SAFETY","blockReasonMessage":"private-demo"}}\n\n',
    'bad-list': 'data: {"candidates":{"private":"private-demo"}}\n\n',
    'other-index':
        'data: {"candidates":[{"index":1,"content":{"parts":[{"functionCall":{"name":"lookup","args":{}}}]}}]}\n\n',
    'missing-first':
        'data: {"candidates":[null,{"content":{"parts":[{"text":"other"}]}}]}\n\n',
  };
  static const streamFailures = {
    'scalar-error': 'data: {"error":"failed"}\n\n',
    'array-frame': 'data: []\n\n',
    'type-error': 'data: {"error":{"type":"private-demo"}}\n\n',
    'object-error':
        'data: {"error":{"message":"private-demo","code":"private-demo"}}\n\n',
    'broken-json': 'data: {broken\n\n',
  };

  @override
  Uri personalEndpoint(String credential, String model) {
    expect(credential, 'private-$provider');
    expect(model, modelId);
    return Uri.https('$provider.invalid', '/$model');
  }

  @override
  Dio openPersonalClient(String credential) {
    expect(credential, 'private-$provider');
    final model = modelId;
    final data = switch (provider) {
      'claude' =>
        'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"reply"}}\n\ndata: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t","name":"lookup","input":{"q":"demo"}}}\n\ndata: {"type":"content_block_stop","index":1}\n\ndata: {"type":"message_delta","delta":{"stop_reason":"tool_use"}}\n\ndata: {"type":"message_stop"}\n\n',
      'gemini' =>
        'data: {"candidates":[{"content":{"parts":[{"text":"reply"},{"functionCall":{"name":"lookup","args":{"q":"demo"}}}]},"finishReason":"STOP"}]}\n\n',
      _ => throw StateError('Unexpected fixture'),
    };
    final failure = invalidInput == null
        ? null
        : streamFailures[invalidInput] ?? candidateFailures[invalidInput];
    final transport = _SseAdapter([
      if (invalidInput == 'stream-limit')
        provider == 'claude'
            ? 'event: error\ndata: {"type":"error","error":{"type":"rate_limit_error","message":"private-demo"}}\n\n'
            : 'data: {"error":{"code":429,"status":"RESOURCE_EXHAUSTED","message":"private-demo"}}\n\n',
      if (errorEvent) 'event: error\ndata: {}\n\n',
      if (failure != null && !lateFailure) failure,
      if (failure != null)
        data
      else if (invalidInput == 'missing-block')
        data.replaceRange(data.indexOf('data: {"type":"content_block_start"'),
            data.indexOf('data: {"type":"message_delta"'), '')
      else if (invalidInput == 'max_tokens' || invalidInput == 'end_turn')
        data.replaceFirst(
            '"stop_reason":"tool_use"', '"stop_reason":"$invalidInput"')
      else if (invalidInput == 'text-only')
        provider == 'claude'
            ? '${data.split('\n\n').first}\n\ndata: {"type":"message_stop"}\n\n'
            : 'data: {"candidates":[{"content":{"parts":[{"text":"reply"}]},"finishReason":"STOP"}]}\n\n'
      else if (invalidInput == 'empty-answer')
        provider == 'claude'
            ? 'data: {"type":"message_stop"}\n\n'
            : 'data: {"candidates":[{"content":{"parts":[{"text":"  "}]},"finishReason":"STOP"}]}\n\n'
      else if (invalidInput == 'missing-name')
        data.replaceFirst('"name":"lookup",', '')
      else if (invalidInput == 'blank-name')
        data.replaceFirst('"name":"lookup"', '"name":"  "')
      else if (invalidInput == 'numeric-name')
        data.replaceFirst('"name":"lookup"', '"name":42')
      else if (invalidInput == 'omitted')
        data
            .replaceFirst(',"args":{"q":"demo"}', '')
            .replaceFirst('{"text":"reply"},', '')
      else if (provider == 'gemini' && invalidInput != null)
        data.replaceFirst('"args":{"q":"demo"}', '"args":$invalidInput')
      else if (invalidInput == 'initial')
        data.replaceFirst('"input":{"q":"demo"}', '"input":[]')
      else if (invalidInput != null)
        (invalidInput == '  {}  '
                ? data.replaceFirst('"text":"reply"', '"text":""')
                : data)
            .replaceFirst(
                'data: {"type":"content_block_stop"',
                'data: ${jsonEncode({
                      'type': 'content_block_delta',
                      'index': 1,
                      'delta': {
                        'type': 'input_json_delta',
                        'partial_json':
                            invalidInput == 'non-string' ? 42 : invalidInput
                      }
                    })}\n\ndata: {"type":"content_block_stop"')
      else if (truncated)
        data
            .replaceFirst('data: {"type":"message_stop"}', '')
            .replaceFirst(',"finishReason":"STOP"', '')
      else
        data,
      if (replay) data,
      if (failure != null && lateFailure) failure,
    ], captureBody: true);
    final client = Dio()..httpClientAdapter = transport;
    client.interceptors
        .add(InterceptorsWrapper(onResponse: (response, handler) {
      expect(response.requestOptions.followRedirects, isFalse);
      expect(response.requestOptions.uri.host, '$provider.invalid');
      final payload = jsonDecode(transport.lastBody!);
      final tool = payload['tools'].single;
      if (provider == 'claude') {
        expect(payload['model'], model);
        expect(tool['name'], 'lookup');
        expect(tool['input_schema']['type'], 'object');
      } else {
        final declaration = tool['functionDeclarations'].single;
        expect(declaration['name'], 'lookup');
        expect(declaration['parameters']['type'], 'object');
      }
      if (invalidInput == 'http-limit') response.statusCode = 429;
      requests++;
      handler.next(response);
    }));
    return client;
  }
}

void main() {
  for (final id in ['claude', 'gemini']) {
    for (final failEndpoint in [true, false]) {
      test('$id protects grant setup errors, endpoint=$failEndpoint', () async {
        final fixture = _FailingSseFixture(id, failEndpoint);
        final stream = await fixture.submit(
            'private-$id', fixture.modelId, const <String, dynamic>{},
            stream: true, cancelToken: null) as Stream;
        expect(fixture.resolved, 0);
        await expectLater(
            stream.drain<void>(),
            throwsA(isA<StateError>().having(
              (e) => e.toString(),
              'message',
              isNot(contains('private-$id')),
            )));
        expect(fixture.resolved, 1);
        expect(fixture.opened, failEndpoint ? 0 : 1);
      });
    }
  }
  for (final status in [200, 401, 403, 500, null]) {
    test('Kimi grant handles ${status ?? "cancellation"} without replay',
        () async {
      final adapter = _KimiFixture(status: status);
      final token = CancelToken();
      final result = await adapter.submit(
          'private-moonshot',
          'k3',
          const {
            'messages': [
              {'role': 'user', 'content': 'hello'}
            ],
          },
          stream: true,
          cancelToken: token) as Stream;
      if (status == null) token.cancel();
      final matcher = switch (status) {
        null => isA<LlmConnectorRequestCancelled>(),
        200 || 401 => isA<LlmConnectorAuthenticationRequired>(),
        _ => isA<StateError>(),
      };
      await expectLater(
          result.drain<void>(),
          throwsA(allOf(matcher,
              predicate((e) => !e.toString().contains('private-moonshot')))));
      expect(adapter.requests, status == null ? 0 : 1);
    });
  }
  for (final status in [200, 401, 500]) {
    test('personal stream rejection updates account for $status', () async {
      final fixture = _KimiFixture(status: status)..entitled = true;
      final accounts = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
        personalAdapters: [fixture],
      );
      final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
      final account = (await accounts.connectPersonal(
        provider: 'moonshot',
        accountId: 'moonshot',
        displayName: 'Kimi',
        redirectUri: redirect,
        open: (uri) async => redirect.replace(queryParameters: {
          'code': 'test-code',
          'state': uri.queryParameters['state']!,
        }),
      ))!;
      final response = await accounts.submitPersonal(
          account,
          'k3',
          const {
            'model': 'k3',
            'messages': [
              {'role': 'user', 'content': 'hello'}
            ],
          },
          stream: true,
          cancelToken: CancelToken(),
          onRequestSent: null) as Stream;
      await expectLater(
          response.drain<void>(),
          throwsA(status == 500
              ? isA<StateError>()
              : isA<LlmConnectorAuthenticationRequired>()));
      expect(
          (await accounts.getAccount(account.id))!.status,
          status == 500
              ? LlmAccountStatus.ready
              : LlmAccountStatus.needsAttention);
      expect(fixture.requests, 1);
    });
  }
  for (final provider in ['claude', 'gemini', 'deepseek', 'moonshot']) {
    test('$provider rejects error_uri before exchanging a code', () async {
      final fixture = _LateDenial(provider);
      var exchanged = false;
      fixture.nextExchange = () async {
        exchanged = true;
      };
      final accounts = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: _MemoryCredentialStore(),
        personalAdapters: [fixture],
      );
      final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
      await expectLater(
          accounts.connectPersonal(
            provider: provider,
            accountId: provider,
            displayName: provider,
            redirectUri: redirect,
            open: (uri) async => redirect.replace(queryParameters: {
              'code': 'test-code',
              'state': uri.queryParameters['state']!,
              'error_uri': 'https://example.invalid/error',
            }),
          ),
          throwsA(isA<LlmAccountConnectorException>()));
      expect(exchanged, isFalse);
      expect(await accounts.listAccounts(), isEmpty);
    });
    test('$provider can remove one grant after restart without an adapter',
        () async {
      final fixture = switch (provider) {
        'deepseek' => _DeepSeekFixture(),
        'moonshot' => _KimiFixture(),
        _ => _LateDenial(provider),
      };
      final store = _MemoryCredentialStore();
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: store,
        personalAdapters: [fixture],
      );
      final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
      Future<LlmAccount?> connect(String id) => accounts.connectPersonal(
            provider: provider,
            accountId: id,
            displayName: provider,
            redirectUri: redirect,
            open: (uri) async => redirect.replace(queryParameters: {
              'code': 'test-code',
              'state': uri.queryParameters['state']!,
            }),
          );
      final removed = (await connect('removed'))!;
      final retained = (await connect('retained'))!;
      final before = await store.read(retained.credentialRef!);
      expect(before, isNotNull);
      final restarted = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: store,
      );
      expect((await restarted.getAccount(removed.id))!.status,
          LlmAccountStatus.needsAttention);
      await restarted.deleteAccount(removed.id);
      expect(await restarted.getAccount(removed.id), isNull);
      expect(await store.read(removed.credentialRef!), isNull);
      expect(await store.read(retained.credentialRef!), before);
      expect((await accounts.getAccount(retained.id))!.status,
          LlmAccountStatus.ready);
    });
    for (final step in ['browser', 'exchange', 'inspection']) {
      for (final action in ['cancels', 'supersedes']) {
        test('$provider $action pending login during $step', () async {
          final fixture = switch (provider) {
            'deepseek' => _DeepSeekFixture(),
            'moonshot' => _KimiFixture(),
            _ => _LateDenial(provider),
          };
          final store = _MemoryCredentialStore();
          final accounts = LlmAccountConnectorService(
            preferences: _MemoryPreferences(),
            credentialStore: store,
            personalAdapters: [fixture],
          );
          final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
          final token = CancelToken();
          final started = Completer<void>();
          final release = Completer<void>();
          Future<void> stall() {
            started.complete();
            return release.future;
          }

          if (step == 'exchange') fixture.nextExchange = stall;
          if (step == 'inspection') fixture.nextInspection = stall;
          Future<LlmAccount?> login(CancelToken? cancel) =>
              accounts.connectPersonal(
                provider: provider,
                accountId: provider,
                displayName: provider,
                redirectUri: redirect,
                cancelToken: cancel,
                open: (uri) async {
                  if (step == 'browser' && cancel != null) await stall();
                  return redirect.replace(queryParameters: {
                    'code': 'test-code',
                    'state': uri.queryParameters['state']!,
                  });
                },
              );
          final pending = login(token);
          await started.future;
          if (action == 'cancels') {
            token.cancel();
            expect(await pending.timeout(const Duration(seconds: 2)), isNull);
          }
          expect(store.values, isEmpty);
          final retry = (await login(null))!;
          if (action == 'supersedes') {
            release.completeError(StateError('obsolete login'));
            expect(await pending, isNull);
          } else {
            release.complete();
          }
          await Future<void>.delayed(Duration.zero);
          expect(store.values.keys.single, retry.credentialRef);
          expect((await accounts.getAccount(provider))!.credentialRef,
              retry.credentialRef);
        });
      }
    }
    for (final stage in [
      'exchange',
      'inspection',
      'refresh',
      'submit',
      'cancel'
    ]) {
      test('$provider can retry after stalled $stage', () async {
        final fixture = switch (provider) {
          'deepseek' => _DeepSeekFixture(),
          'moonshot' => _KimiFixture(),
          _ => _LateDenial(provider),
        };
        final store = _MemoryCredentialStore();
        final accounts = LlmAccountConnectorService(
          preferences: _MemoryPreferences(),
          credentialStore: store,
          personalAdapters: [fixture],
        );
        final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
        Future<LlmAccount?> connect() => accounts.connectPersonal(
              provider: provider,
              accountId: provider,
              displayName: provider,
              redirectUri: redirect,
              open: (uri) async => redirect.replace(queryParameters: {
                'code': 'test-code',
                'state': uri.queryParameters['state']!,
              }),
            );
        if (stage == 'cancel') {
          final saved = (await connect())!;
          final started = Completer<void>();
          final release = Completer<void>();
          fixture.nextInspection = () {
            started.complete();
            return release.future;
          };
          fixture.expired = true;
          final token = CancelToken();
          final result = accounts.submitPersonal(
              saved, saved.models.first.upstreamModelId, <String, dynamic>{},
              stream: true,
              cancelToken: token,
              onRequestSent: () async => fail('sent after cancellation'));
          await started.future;
          token.cancel();
          await expectLater(result.timeout(const Duration(seconds: 2)),
              throwsA(isA<LlmConnectorRequestCancelled>()));
          release.complete();
          await Future<void>.delayed(Duration.zero);
          expect((await accounts.getAccount(provider))!.status,
              LlmAccountStatus.ready);
          fixture.expired = false;
          expect(await accounts.discoverModels(saved, refreshRemote: true),
              isNotEmpty);
          return;
        }
        final existing =
            stage == 'refresh' || stage == 'submit' ? (await connect())! : null;
        var sent = false;
        Future<Object?> attempt() async {
          if (existing == null) return connect();
          if (stage == 'refresh')
            return accounts.discoverModels(existing, refreshRemote: true);
          return accounts.submitPersonal(existing,
              existing.models.first.upstreamModelId, <String, dynamic>{},
              stream: true, cancelToken: null, onRequestSent: () async {
            sent = true;
          });
        }

        final release = Completer<void>();
        if (stage == 'exchange') {
          fixture.nextExchange = () => release.future;
        } else {
          fixture.nextInspection = () => release.future;
        }
        final stalled = runZoned(attempt,
            zoneSpecification: ZoneSpecification(
              createTimer: (self, parent, zone, duration, callback) =>
                  parent.createTimer(
                zone,
                duration == const Duration(seconds: 30)
                    ? Duration.zero
                    : duration,
                callback,
              ),
            ));
        await expectLater(
            stalled, throwsA(isA<LlmAccountConnectorException>()));
        if (existing != null) {
          expect(await accounts.discoverModels(existing, refreshRemote: true),
              isNotEmpty);
          release.complete();
          await Future<void>.delayed(Duration.zero);
          expect(sent, isFalse);
          expect(store.values.keys.single, existing.credentialRef);
          expect((await accounts.getAccount(provider))!.status,
              LlmAccountStatus.ready);
          return;
        }
        expect(store.values, isEmpty);
        final retry = (await connect())!;
        release.complete();
        await Future<void>.delayed(Duration.zero);
        expect(store.values.keys.single, retry.credentialRef);
      });
    }
    test('$provider denied renewal preserves the original grant', () async {
      final fixture = switch (provider) {
        'deepseek' => _DeepSeekFixture()..entitled = true,
        'moonshot' => _KimiFixture()..entitled = true,
        _ => _LateDenial(provider),
      };
      final store = _MemoryCredentialStore();
      final accounts = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: store,
        personalAdapters: [fixture],
      );
      final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
      Future<LlmAccount?> connect() => accounts.connectPersonal(
            provider: provider,
            accountId: provider,
            displayName: provider,
            redirectUri: redirect,
            open: (uri) async => redirect.replace(queryParameters: {
              'code': 'test-code',
              'state': uri.queryParameters['state']!,
            }),
          );
      final first = (await connect())!;
      final snapshot = Map.of(store.values);
      fixture.entitled = false;
      await expectLater(
          connect(), throwsA(isA<LlmAccountConnectorException>()));
      expect(store.values, snapshot);
      expect((await accounts.getAccount(provider))!.credentialRef,
          first.credentialRef);
      fixture.entitled = true;
      final models = await accounts.discoverModels(first, refreshRemote: true);
      expect(models.single.upstreamModelId, fixture.modelId);
    });
    test('$provider deletion during credential write invalidates renewal',
        () async {
      final fixture = switch (provider) {
        'deepseek' => _DeepSeekFixture()..entitled = true,
        'moonshot' => _KimiFixture()..entitled = true,
        _ => _LateDenial(provider),
      };
      final store = _MemoryCredentialStore();
      final accounts = LlmAccountConnectorService(
        preferences: _MemoryPreferences(),
        credentialStore: store,
        personalAdapters: [fixture],
      );
      final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
      Future<LlmAccount?> connect() => accounts.connectPersonal(
            provider: provider,
            accountId: provider,
            displayName: provider,
            redirectUri: redirect,
            open: (uri) async => redirect.replace(queryParameters: {
              'code': 'test-code',
              'state': uri.queryParameters['state']!,
            }),
          );
      final first = (await connect())!;
      final writing = Completer<void>();
      final release = Completer<void>();
      store.beforeWrite = () async {
        store.beforeWrite = null;
        writing.complete();
        await release.future;
      };
      final renewal = connect();
      await writing.future.timeout(const Duration(seconds: 3));
      final deletion = accounts.deleteAccount(first.id);
      release.complete();
      await expectLater(renewal, throwsA(isA<LlmAccountConnectorException>()));
      await deletion;
      expect(await accounts.getAccount(first.id), isNull);
      expect(store.values, isEmpty);
    });
  }
  for (final provider in ['claude', 'gemini']) {
    for (final mode in ['denial', 'success', 'heartbeat']) {
      test('$provider late turn $mode leaves renewed grant ready', () async {
        final heartbeat = mode == 'heartbeat';
        final success = mode != 'denial';
        final fixture =
            _LateDenial(provider, success: success, heartbeat: heartbeat);
        final accounts = LlmAccountConnectorService(
          preferences: _MemoryPreferences(),
          credentialStore: _MemoryCredentialStore(),
          personalAdapters: [fixture],
        );
        final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
        Future<LlmAccount?> connect() => accounts.connectPersonal(
              provider: provider,
              accountId: provider,
              displayName: provider,
              redirectUri: redirect,
              open: (uri) async => redirect.replace(queryParameters: {
                'code': 'test-code',
                'state': uri.queryParameters['state']!,
              }),
            );
        final first = (await connect())!;
        final message = {'role': 'user', 'content': 'hello'};
        final stream = await accounts.submitPersonal(
            first,
            fixture.modelId,
            <String, dynamic>{
              'messages': [message],
            },
            stream: true,
            cancelToken: CancelToken(), onRequestSent: () async {
          message['content'] = 'changed while authorizing';
        }) as Stream;
        final remaining = heartbeat
            ? stream.skipWhile((chunk) {
                if (fixture.sent.isCompleted) return false;
                fixture.sent.complete();
                return true;
              })
            : stream;
        final failure = expectLater(
            remaining,
            emitsError(success
                ? isA<LlmAccountConnectorException>()
                : isA<LlmConnectorAuthenticationRequired>()));
        await fixture.sent.future.timeout(const Duration(seconds: 3));
        final renewed = (await connect())!;
        expect(renewed.credentialRef, isNot(first.credentialRef));
        fixture.release.complete();
        await failure;
        expect((fixture.captured as Map)['messages'], [
          {'role': 'user', 'content': 'hello'}
        ]);
        final saved = (await accounts.getAccount(provider))!;
        expect(saved.credentialRef, renewed.credentialRef);
        expect(saved.status, LlmAccountStatus.ready);
      });
    }
  }
  for (final operation in ['create', 'completion', 'delete']) {
    for (final resolved in [false, true]) {
      test(
          'DeepSeek 401 during $operation preserves ownership and reply resolved=$resolved',
          () async {
        final fixture = _DeepSeekFixture(reject: operation, resolved: resolved)
          ..entitled = true;
        final accounts = LlmAccountConnectorService(
          preferences: _MemoryPreferences(),
          credentialStore: _MemoryCredentialStore(),
          personalAdapters: [fixture],
        );
        final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
        final account = (await accounts.connectPersonal(
          provider: 'deepseek',
          accountId: 'deepseek',
          displayName: 'DeepSeek',
          redirectUri: redirect,
          open: (uri) async => redirect.replace(queryParameters: {
            'code': 'test-code',
            'state': uri.queryParameters['state']!,
          }),
        ))!;
        final response = await accounts.submitPersonal(
            account,
            fixture.modelId,
            const {
              'messages': [
                {'role': 'user', 'content': 'hello'}
              ],
            },
            stream: true,
            cancelToken: CancelToken(),
            onRequestSent: null) as Stream<List<int>>;
        final reply = response.transform(utf8.decoder).join();
        if (operation == 'delete') {
          expect(await reply, contains('reply'));
        } else {
          await expectLater(
              reply, throwsA(isA<LlmConnectorAuthenticationRequired>()));
        }
        expect(
            fixture.operations,
            operation == 'create'
                ? ['create']
                : ['create', 'completion', 'delete']);
        expect(
            (await accounts.getAccount(account.id))!.status,
            operation == 'delete'
                ? LlmAccountStatus.ready
                : LlmAccountStatus.needsAttention);
      });
    }
  }
  test('DeepSeek rejects a login page without retrying', () async {
    final transport = _SseAdapter(['<html/>'], contentType: 'text/html');
    await expectLater(
      DeepSeekChatRequest.send(
        authorizedClient: Dio()..httpClientAdapter = transport,
        body: const {
          'messages': [
            {'role': 'user', 'content': 'hello'},
          ],
        },
        sessionId: 'test',
        mode: DeepSeekChatMode.standard,
        cancelToken: null,
      ),
      throwsFormatException,
    );
    expect(transport.requestCount, 1);
  });

  test('DeepSeek cancelled completion sends no HTTP request', () async {
    final transport = _SseAdapter([]);
    await expectLater(
      DeepSeekChatRequest.send(
        authorizedClient: Dio()..httpClientAdapter = transport,
        body: const {
          'messages': [
            {'role': 'user', 'content': 'hello'},
          ],
        },
        sessionId: 'test',
        mode: DeepSeekChatMode.standard,
        cancelToken: CancelToken()..cancel(),
      ),
      throwsA(isA<DioException>()),
    );
    expect(transport.requestCount, 0);
  });

  test('Poe refresh and chat use the renewed points grant', () async {
    final dio = Dio();
    final requests = <(String, String?)>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add((
        request.uri.toString(),
        request.headers['Authorization'] as String?
      ));
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: {
        'data': [
          {'id': 'fixture-poe'}
        ],
        'choices': [],
      }));
    }));
    final accounts = LlmAccountConnectorService(
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
      dio: dio,
    );
    final client = LlmConnectorHttpClient(accountService: accounts, dio: dio);
    for (final secret in ['first', 'renewed']) {
      final account = await accounts.saveAccount(
        LlmAccount(
          id: 'points',
          connectorType: 'openai-compatibility',
          displayName: 'Poe',
          authType: 'api_key',
          endpointConfig: const {
            'providerPresetId': 'poe',
            'baseUrl': 'https://api.poe.com/v1/chat/completions',
            'poeExpiresAt': '2099-01-01T00:00:00Z',
          },
        ),
        secret: secret,
      );
      final models =
          await accounts.discoverModels(account, refreshRemote: true);
      await client.request(
          account: account,
          modelId: models.single.upstreamModelId,
          body: const {});
      expect(requests, [
        ('https://api.poe.com/v1/models', 'Bearer $secret'),
        ('https://api.poe.com/v1/chat/completions', 'Bearer $secret'),
      ]);
      requests.clear();
    }
  });

  test('expired Poe grants stop before HTTP submission', () async {
    final transport = _SseAdapter([]);
    final accounts = LlmAccountConnectorService(
      dio: Dio()..httpClientAdapter = transport,
      preferences: _MemoryPreferences(),
      credentialStore: _MemoryCredentialStore(),
    );
    final account = await accounts.saveAccount(
      LlmAccount(
        id: 'expired-poe',
        connectorType: 'openai-compatibility',
        displayName: 'Poe',
        authType: 'api_key',
        endpointConfig: const {
          'providerPresetId': 'poe',
          'baseUrl': 'https://api.poe.com/v1/chat/completions',
          'poeExpiresAt': '2000-01-01T00:00:00Z',
        },
      ),
      secret: 'expired',
    );
    await expectLater(
      accounts.discoverModels(account, refreshRemote: true),
      throwsA(isA<LlmAccountConnectorException>()),
    );
    expect(transport.requestCount, 0);
    final client = LlmConnectorHttpClient(
      accountService: accounts,
      dio: Dio()..httpClientAdapter = transport,
    );
    await expectLater(
      client.request(account: account, modelId: 'test', body: const {}),
      throwsA(isA<LlmConnectorAuthenticationRequired>()),
    );
    expect(transport.requestCount, 0);
  });

  for (final (id, protocol) in [
    ('claude', 'anthropic.messages'),
    ('gemini', 'google.gemini.generate_content'),
    ('deepseek', 'openai.chat_completions'),
    ('moonshot', 'openai.chat_completions'),
  ]) {
    for (final throttle in [
      '',
      if (id == 'deepseek') ...[' JSON throttle', ' create throttle'],
      if (id == 'claude' || id == 'gemini') ' SSE throttle'
    ])
      test('personal grant for $id in Chat and Task Flow$throttle', () async {
        final createLimit = throttle == ' create throttle';
        final jsonLimit = createLimit || throttle == ' JSON throttle';
        final preferences = _MemoryPreferences();
        final fixture = switch (id) {
          'deepseek' => _DeepSeekFixture(),
          'moonshot' => _KimiFixture(),
          _ => _SseFixture(id),
        };
        final modelId = fixture.modelId;
        final accounts = LlmAccountConnectorService(
          preferences: preferences,
          credentialStore: _MemoryCredentialStore(),
          personalAdapters: [fixture],
        );
        fixture.entitled = false;
        final redirect = Uri.parse('http://127.0.0.1:31337/auth/callback');
        Uri? previous;
        Future<LlmAccount?> connect(
                {bool replay = false, bool cancel = false}) =>
            accounts.connectPersonal(
              provider: id,
              accountId: id,
              displayName: id,
              redirectUri: redirect,
              open: (uri) async {
                expect(uri.host, fixture.authorizationEndpoint.host);
                expect(uri.queryParameters['code_challenge_method'], 'S256');
                if (cancel) return null;
                if (replay) return previous;
                return previous = redirect.replace(queryParameters: {
                  'code': 'test-code',
                  'state': uri.queryParameters['state']!,
                });
              },
            );
        expect(await connect(cancel: true), isNull);
        await expectLater(
          connect(),
          throwsA(isA<LlmAccountConnectorException>()),
        );
        expect(await accounts.getAccount(id), isNull);
        fixture.entitled = true;
        await expectLater(connect(replay: true),
            throwsA(isA<LlmAccountConnectorException>()));
        final delayed = Completer<void>();
        final opened = Completer<void>();
        final stale = accounts.connectPersonal(
          provider: id,
          accountId: id,
          displayName: 'stale',
          redirectUri: redirect,
          open: (uri) async {
            opened.complete();
            await delayed.future;
            return redirect.replace(queryParameters: {
              'code': 'test-code',
              'state': uri.queryParameters['state']!,
            });
          },
        );
        await opened.future;
        final account = (await connect())!;
        delayed.complete();
        expect(await stale, isNull);
        expect((await accounts.getAccount(id))!.credentialRef,
            account.credentialRef);
        expect(await accounts.readCredential(id), isNull);
        expect(preferences.values.toString(), isNot(contains('private-')));
        expect(
          (await accounts.discoverModels(
            account,
            refreshRemote: true,
          ))
              .single
              .upstreamModelId,
          modelId,
        );
        final group = LlmModelGroup(
          id: 'group',
          displayName: id,
          members: [
            LlmModelGroupMember(
              accountId: id,
              localModelId: 'local',
              upstreamModelId: modelId,
            ),
          ],
        );
        await accounts.saveModelGroup(group);
        final transport = _SseAdapter([]);
        final runtime = LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: LlmConnectorHttpClient(
            accountService: accounts,
            dio: Dio()..httpClientAdapter = transport,
          ),
        );
        final config = buildLlmModelGroupProviderConfigs(
          accounts: [account],
          groups: [group],
        ).single;
        final entries = ProviderEntriesState(
          entries: [
            ProviderEntry(id: id, type: 'llm', name: id, configs: [config]),
          ],
        );
        final adapter = ChatAdapter(routingRuntime: Future.value(runtime))
          ..configure(entries);
        addTearDown(adapter.dispose);
        final service = adapter.getOrCreateService(
          'flow',
          entriesState: entries,
          modelReference: {
            'configId': config.id,
            'modelId': config.models.single.id,
          },
        );
        final providers = [
          LlmRoutedChatProvider(
            runtime: Future.value(runtime),
            groupId: group.id,
            localModelId: 'local',
            endpointType: protocol,
          ),
          // ignore: invalid_use_of_visible_for_testing_member
          service!.provider!,
        ];
        const messages = [
          {'role': 'user', 'content': 'hello'},
        ];
        for (final provider in providers) {
          final events = await provider
              .chatStream(messages,
                  tools: !fixture.tools
                      ? null
                      : const [
                          {
                            'type': 'function',
                            'function': {
                              'name': 'lookup',
                              'parameters': {'type': 'object'}
                            }
                          },
                        ])
              .toList();
          expect(events.map((e) => e.text).join(), 'reply');
          if (fixture.tools) {
            final call = events
                .expand((event) =>
                    event.toolCalls ?? const <Map<String, dynamic>>[])
                .single;
            if (id == 'claude') {
              expect(call['name'], 'lookup');
              expect(call['input'], {'q': 'demo'});
            } else {
              expect(call['function']['name'], 'lookup');
              expect(jsonDecode(call['function']['arguments']), {'q': 'demo'});
            }
          }
        }
        var expectedRequests = 2;
        if (fixture is _SseFixture) {
          fixture.errorEvent = true;
          for (final provider in providers) {
            await expectLater(
                provider.chatStream(messages, tools: const [
                  {
                    'type': 'function',
                    'function': {
                      'name': 'lookup',
                      'parameters': {'type': 'object'}
                    }
                  },
                ]).toList(),
                throwsA(isA<AiGatewayExecutionException>()));
            expectedRequests++;
          }
          fixture.errorEvent = false;
          for (final (provider, replay) in [
            for (final replay in [false, true])
              for (final provider in providers) (provider, replay),
          ]) {
            fixture.truncated = !replay;
            fixture.replay = replay;
            final calls = <Object>[];
            await expectLater(
                provider.chatStream(messages, tools: const [
                  {
                    'type': 'function',
                    'function': {
                      'name': 'lookup',
                      'parameters': {'type': 'object'}
                    }
                  },
                ]).forEach(
                    (event) => calls.addAll(event.toolCalls ?? const [])),
                throwsA(isA<AiGatewayExecutionException>()));
            expect(calls, isEmpty);
            expectedRequests++;
          }
          fixture.truncated = false;
          fixture.replay = false;
          {
            final invalidInputs = id == 'claude'
                ? ['{', '[]', 'null', 'initial', '  ', 'non-string']
                : ['null', '[]', '"{}"'];
            for (final late in [false, true]) {
              fixture.lateFailure = late;
              for (final frame in [
                ..._SseFixture.streamFailures.keys,
                if (id == 'gemini') ..._SseFixture.candidateFailures.keys
              ]) {
                fixture.invalidInput = frame;
                for (final provider in providers) {
                  final calls = <dynamic>[];
                  await expectLater(
                      provider.chatStream(messages, tools: const [
                        {
                          'type': 'function',
                          'function': {
                            'name': 'lookup',
                            'parameters': {'type': 'object'}
                          }
                        },
                      ]).forEach(
                          (event) => calls.addAll(event.toolCalls ?? const [])),
                      throwsA(isA<AiGatewayExecutionException>().having(
                        (e) => e.code,
                        'code',
                        isNot('private-demo'),
                      )));
                  expect(jsonEncode(provider.lastResponseData),
                      isNot(contains('private-demo')));
                  expect(calls, isEmpty);
                  expectedRequests++;
                }
              }
            }
            fixture.lateFailure = false;
            for (final input in [
              ...invalidInputs,
              if (id == 'claude') ...[
                'max_tokens',
                'end_turn',
                'missing-block'
              ],
              'empty-answer',
              'missing-name',
              'blank-name',
              'numeric-name'
            ]) {
              fixture.invalidInput = input;
              await expectLater(
                  providers.first.chatStream(messages, tools: const [
                    {
                      'type': 'function',
                      'function': {
                        'name': 'lookup',
                        'parameters': {'type': 'object'}
                      }
                    },
                  ]).toList(),
                  throwsA(isA<AiGatewayExecutionException>()));
              expectedRequests++;
            }
            if (id == 'gemini' || id == 'claude') {
              fixture.invalidInput = 'text-only';
              final text =
                  await providers.first.chatStream(messages, tools: const [
                {
                  'type': 'function',
                  'function': {
                    'name': 'lookup',
                    'parameters': {'type': 'object'}
                  }
                },
              ]).toList();
              expect(text.map((e) => e.text).join(), 'reply');
              expectedRequests++;
              fixture.invalidInput = id == 'gemini' ? 'omitted' : '  {}  ';
              final events =
                  await providers.first.chatStream(messages, tools: const [
                {
                  'type': 'function',
                  'function': {
                    'name': 'lookup',
                    'parameters': {'type': 'object'}
                  }
                },
              ]).toList();
              final call = events
                  .expand((event) =>
                      event.toolCalls ?? const <Map<String, dynamic>>[])
                  .single;
              final args = id == 'claude'
                  ? call['input']
                  : jsonDecode(call['function']['arguments']);
              expect(args, <String, dynamic>{});
              expectedRequests++;
            }
            fixture.invalidInput = null;
          }
        }
        if (fixture is _DeepSeekFixture) {
          for (final frame in [
            'blank',
            'truncated',
            'empty',
            'status-only',
            'thinking-only',
            '{"type":"error"}',
            '{"error":"failed"}',
            '{"error":true}',
            '{broken',
            '[]',
            '{}\n\nevent: stream_error\ndata: {}'
          ]) {
            fixture.corruptFrame = frame;
            for (final provider in providers) {
              final before = fixture.operations.length;
              await expectLater(provider.chatStream(messages).toList(),
                  throwsA(isA<AiGatewayExecutionException>()));
              expect(fixture.operations.skip(before),
                  ['create', 'completion', 'delete']);
              expectedRequests++;
            }
          }
          fixture.corruptFrame = null;
          for (final provider in providers) {
            for (final (options, expected)
                in <(Map<String, dynamic>, (bool, bool))>[
              (
                {
                  'thinking': {'type': 'enabled'}
                },
                (true, false)
              ),
              (
                {
                  'thinking': {'type': 'disabled'},
                  'reasoning_effort': 'max'
                },
                (false, false)
              ),
              (
                {
                  'reasoning': {'effort': 'max'}
                },
                (true, false)
              ),
              (
                {
                  'reasoning': {'effort': 'none'}
                },
                (false, false)
              ),
              ({'reasoning_effort': 'max'}, (true, false)),
              ({'thinking': true, 'search': true}, (true, true)),
              ({'reasoning_effort': 'high', 'web_search': true}, (true, true)),
              ({'reasoning_effort': 'none', 'search': 'true'}, (false, false)),
              (
                {
                  'thinking_enabled': false,
                  'thinking': true,
                  'search_enabled': false,
                  'web_search': true
                },
                (false, false)
              ),
            ]) {
              final before = fixture.flags.length;
              await provider
                  .chatStream(messages, extraParams: options)
                  .toList();
              expect(fixture.flags.skip(before).single, expected,
                  reason: '$options');
              expectedRequests++;
            }
            for (final thinking in [true, false]) {
              for (final search in [true, false]) {
                final before = fixture.flags.length;
                await provider.chatStream(messages, extraParams: {
                  'thinking_enabled': thinking,
                  'search_enabled': search,
                }).toList();
                expect(fixture.flags.skip(before).single, (thinking, search));
                expectedRequests++;
              }
            }
          }
        }
        final paid = await accounts.saveAccount(
          LlmAccount(
            id: 'paid',
            displayName: 'API',
            connectorType: id,
            authType: 'api_key',
            status: LlmAccountStatus.ready,
            models: account.models,
          ),
          secret: 'api-key',
        );
        final mixed = LlmModelGroup(
          id: group.id,
          displayName: id,
          members: [
            ...group.members,
            LlmModelGroupMember(
              accountId: paid.id,
              localModelId: 'local',
              upstreamModelId: modelId,
            ),
          ],
        );
        await expectLater(accounts.saveModelGroup(mixed),
            throwsA(isA<LlmAccountConnectorException>()));
        const groupKey = LlmAccountMigrationService.modelGroupsPreferenceKey;
        final original = preferences.values[groupKey]!;
        preferences.values[groupKey] = jsonEncode({
          'version': 1,
          'items': [mixed.toMap()],
        });
        await expectLater(providers.first.chatStream(messages).toList(),
            throwsA(isA<AiGatewayRoutingException>()));
        preferences.values[groupKey] = original;
        fixture.entitled = false;
        await expectLater(
          providers.first.chatStream(messages).toList(),
          throwsA(isA<AiGatewayExecutionException>()),
        );
        expect((await accounts.getAccount(id))!.status,
            LlmAccountStatus.needsAttention);
        fixture.entitled = true;
        await accounts.discoverModels(account);
        expect((await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
        fixture.offline = true;
        await expectLater(accounts.discoverModels(account),
            throwsA(isA<LlmAccountConnectorException>()));
        expect((await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
        fixture.offline = false;
        fixture.nextInspection =
            () async => throw const LlmConnectorAuthenticationRequired();
        await expectLater(accounts.discoverModels(account),
            throwsA(isA<LlmAccountConnectorException>()));
        expect((await accounts.getAccount(id))!.status,
            LlmAccountStatus.needsAttention);
        await accounts.discoverModels(account);
        expect((await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
        if (fixture is _DeepSeekFixture && createLimit) {
          final before = fixture.operations.length;
          fixture.corruptFrame = 'create-auth';
          await expectLater(providers.first.chatStream(messages).toList(),
              throwsA(isA<AiGatewayExecutionException>()));
          expect((await accounts.getAccount(id))!.status,
              LlmAccountStatus.needsAttention);
          await expectLater(providers.last.chatStream(messages).toList(),
              throwsA(isA<AiGatewayRoutingException>()));
          expect(fixture.operations.skip(before), ['create']);
          fixture.corruptFrame = null;
          await accounts.discoverModels(account);
          expect(
              (await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
        }
        final startedRejection = Completer<void>();
        final releaseRejection = Completer<void>();
        fixture.nextInspection = () async {
          startedRejection.complete();
          await releaseRejection.future;
          throw const LlmConnectorAuthenticationRequired();
        };
        final delayedRejection = accounts.discoverModels(account);
        await startedRejection.future;
        await accounts.discoverModels(account);
        releaseRejection.complete();
        await expectLater(
            delayedRejection, throwsA(isA<LlmAccountConnectorException>()));
        expect((await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
        if (fixture is _DeepSeekFixture) {
          final before = fixture.operations.length;
          fixture.corruptFrame = createLimit
              ? 'create-limit'
              : jsonLimit
                  ? 'json-limit'
                  : '{}\n\nevent: hint\ndata: {"type":"error","finish_reason":"rate_limit_reached"}';
          await expectLater(
              providers.first.chatStream(messages).toList(),
              throwsA(jsonLimit
                  ? isA<AiGatewayRoutingException>().having(
                      (e) => e.decisions.map((d) => d.reason),
                      'reasons',
                      contains('request_rateLimited'),
                    )
                  : isA<AiGatewayExecutionException>().having(
                      (e) => e.code,
                      'code',
                      'rate_limit_reached',
                    )));
          if (!createLimit) expectedRequests++;
          await expectLater(providers.last.chatStream(messages).toList(),
              throwsA(isA<AiGatewayRoutingException>()));
          expect(fixture.operations.skip(before),
              createLimit ? ['create'] : ['create', 'completion', 'delete']);
          expect(
              (await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
          fixture.corruptFrame = null;
        }
        if (fixture is _SseFixture) {
          fixture.invalidInput =
              throttle == ' SSE throttle' ? 'stream-limit' : 'http-limit';
          final before = fixture.requests;
          for (final route in providers) {
            await expectLater(
                route.chatStream(messages, tools: const [
                  {
                    'type': 'function',
                    'function': {
                      'name': 'lookup',
                      'parameters': {'type': 'object'}
                    }
                  },
                ]).toList(),
                throwsA(isA<AiGatewayRoutingException>().having(
                  (e) => e.decisions.map((d) => d.reason),
                  'reasons',
                  route == providers.first
                      ? contains('request_rateLimited')
                      : isNotEmpty,
                )));
            expect(jsonEncode(route.lastResponseData),
                isNot(contains('private-demo')));
          }
          expect(fixture.requests, before + 1);
          expectedRequests++;
          expect(
              (await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
          fixture.invalidInput = null;
        }
        final snapshot = Completer<void>();
        final finishOldCatalog = Completer<void>();
        fixture.nextInspection = () {
          snapshot.complete();
          return finishOldCatalog.future;
        };
        final staleCatalog =
            accounts.discoverModels(account, refreshRemote: true);
        await snapshot.future;
        fixture.refreshedModel = 'replacement';
        expect(
            (await accounts.discoverModels(account, refreshRemote: true))
                .single
                .upstreamModelId,
            'replacement');
        finishOldCatalog.complete();
        await expectLater(
            staleCatalog, throwsA(isA<LlmAccountConnectorException>()));
        expect((await accounts.getAccount(id))!.models.single.upstreamModelId,
            'replacement');
        fixture.refreshedModel = null;
        await accounts.discoverModels(account, refreshRemote: true);
        final inspecting = Completer<void>();
        final release = Completer<void>();
        fixture.nextInspection = () {
          inspecting.complete();
          return release.future;
        };
        final earlier = accounts.discoverModels(account);
        await inspecting.future;
        fixture.expired = true;
        await expectLater(accounts.discoverModels(account),
            throwsA(isA<LlmAccountConnectorException>()));
        release.complete();
        await expectLater(
            earlier, throwsA(isA<LlmAccountConnectorException>()));
        expect((await accounts.getAccount(id))!.status,
            LlmAccountStatus.needsAttention);
        await expectLater(
          accounts.discoverModels(account),
          throwsA(isA<LlmAccountConnectorException>()),
        );
        await expectLater(
          connect(),
          throwsA(isA<LlmAccountConnectorException>()),
        );
        expect((await accounts.getAccount(id))!.status,
            LlmAccountStatus.needsAttention);
        final expiring = Completer<void>();
        final finishExpired = Completer<void>();
        fixture.nextInspection = () {
          expiring.complete();
          return finishExpired.future;
        };
        final oldDenial = accounts.discoverModels(account);
        await expiring.future;
        fixture.expired = false;
        await accounts.discoverModels(account);
        finishExpired.complete();
        await expectLater(
            oldDenial, throwsA(isA<LlmAccountConnectorException>()));
        expect((await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
        fixture.subject = 'other';
        await expectLater(
          connect(),
          throwsA(isA<LlmAccountConnectorException>()),
        );
        expect((await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
        await expectLater(accounts.discoverModels(account),
            throwsA(isA<LlmAccountConnectorException>()));
        expect((await accounts.getAccount(id))!.status,
            LlmAccountStatus.needsAttention);
        for (final latestMatches in [true, false]) {
          final started = Completer<void>();
          final release = Completer<void>();
          fixture.nextInspection = () {
            started.complete();
            return release.future;
          };
          final stale = accounts.discoverModels(account);
          await started.future;
          fixture.subject = latestMatches ? 'member' : 'other';
          try {
            if (latestMatches) {
              await accounts.discoverModels(account);
            } else {
              await expectLater(accounts.discoverModels(account),
                  throwsA(isA<LlmAccountConnectorException>()));
            }
          } finally {
            release.complete();
          }
          await expectLater(
              stale, throwsA(isA<LlmAccountConnectorException>()));
          expect(
              (await accounts.getAccount(id))!.status,
              latestMatches
                  ? LlmAccountStatus.ready
                  : LlmAccountStatus.needsAttention);
        }
        fixture.subject = 'member';
        await accounts.discoverModels(account);
        expect((await accounts.getAccount(id))!.status, LlmAccountStatus.ready);
        if (fixture.tools) {
          final before = fixture.requests;
          final image = id == 'claude'
              ? {
                  'messages': [
                    {
                      'role': 'user',
                      'content': [
                        {
                          'type': 'image',
                          'source': {
                            'type': 'base64',
                            'media_type': 'image/png',
                            'data': 'AA=='
                          }
                        }
                      ]
                    }
                  ],
                }
              : {
                  'contents': [
                    {
                      'role': 'user',
                      'parts': [
                        {
                          'inlineData': {
                            'mimeType': 'image/png',
                            'data': 'AA=='
                          }
                        }
                      ]
                    }
                  ],
                };
          await expectLater(
              accounts.submitPersonal(account, modelId, image,
                  stream: true, cancelToken: null, onRequestSent: () async {
                fixture.visionRevoked = true;
              }),
              throwsA(isA<LlmAccountConnectorException>()));
          expect(fixture.visionRevoked, isTrue);
          expect(fixture.requests, before);
          fixture.visionRevoked = false;
          if (id == 'gemini') {
            await expectLater(
                accounts.submitPersonal(
                    account,
                    modelId,
                    const {
                      'contents': [
                        {
                          'role': 'user',
                          'parts': [
                            {
                              'inlineData': {
                                'mimeType': 'image/png',
                                'data': 'AA=='
                              }
                            },
                            {
                              'file_data': {
                                'mime_type': 'audio/wav',
                                'file_uri': 'mock'
                              }
                            },
                          ]
                        },
                      ],
                    },
                    stream: true,
                    cancelToken: null, onRequestSent: () async {
                  fixture.audioRevoked = true;
                }),
                throwsA(isA<LlmAccountConnectorException>()));
            expect(fixture.audioRevoked, isTrue);
            expect(fixture.requests, before);
            fixture.audioRevoked = false;
            for (final output in ['IMAGE', 'AUDIO']) {
              await expectLater(
                  accounts.submitPersonal(
                      account,
                      modelId,
                      {
                        'contents': [
                          {
                            'parts': [
                              {'text': 'hello'}
                            ]
                          }
                        ],
                        'generationConfig': {
                          'responseModalities': ['TEXT', output]
                        },
                      },
                      stream: true,
                      cancelToken: null, onRequestSent: () async {
                    fixture.audioRevoked = output == 'AUDIO';
                    fixture.visionRevoked = output == 'IMAGE';
                  }),
                  throwsA(isA<LlmAccountConnectorException>()));
              expect(fixture.audioRevoked || fixture.visionRevoked, isTrue);
              expect(fixture.requests, before);
              fixture.audioRevoked = fixture.visionRevoked = false;
            }
          }
          for (final key in ['tools', 'functions']) {
            await expectLater(
                accounts.submitPersonal(
                    account,
                    modelId,
                    {
                      key: [
                        {'name': 'lookup'}
                      ],
                    },
                    stream: true,
                    cancelToken: null, onRequestSent: () async {
                  fixture.toolsRevoked = true;
                }),
                throwsA(isA<LlmAccountConnectorException>()));
            expect(fixture.requests, before);
            fixture.toolsRevoked = false;
          }
        }
        var marked = false;
        await expectLater(
          accounts.submitPersonal(
            account,
            modelId,
            const {'model': 'ungranted'},
            stream: true,
            cancelToken: null,
            onRequestSent: () async {
              marked = true;
            },
          ),
          throwsA(isA<InvalidPersonalRequest>()),
        );
        await expectLater(
          accounts.submitPersonal(
            account,
            modelId,
            {
              'messages': [Object()]
            },
            stream: true,
            cancelToken: null,
            onRequestSent: () async {
              marked = true;
            },
          ),
          throwsA(isA<InvalidPersonalRequest>()),
        );
        expect(marked, isFalse);
        expect(fixture.requests, expectedRequests);
        Future<void> checkInvalidation(
            LlmAccount active, Future<void> Function() change) async {
          await expectLater(
            accounts.submitPersonal(
              active,
              modelId,
              const {
                'messages': [
                  {'role': 'user', 'content': 'hello'},
                ],
              },
              stream: true,
              cancelToken: null,
              onRequestSent: change,
            ),
            throwsA(isA<LlmAccountConnectorException>()),
          );
          expect(fixture.requests, expectedRequests);
        }

        await checkInvalidation(account, () async {
          fixture.entitled = false;
        });
        fixture.entitled = true;
        Future<Object> prepareTurn([CancelToken? token]) {
          final body = <String, dynamic>{
            'model': modelId,
            'messages': [
              {'role': 'user', 'content': 'hello'},
            ],
          };
          return accounts.submitPersonal(
            account,
            modelId,
            body,
            stream: true,
            cancelToken: token ?? CancelToken(),
            onRequestSent: () async {
              body['model'] = 'ungranted';
            },
          );
        }

        {
          final token = CancelToken();
          final cancelled = await prepareTurn(token) as Stream;
          token.cancel('private');
          await expectLater(cancelled.drain<void>(),
              throwsA(isA<LlmConnectorRequestCancelled>()));
          expect(fixture.requests, expectedRequests);
          final revoked = await prepareTurn() as Stream;
          fixture.entitled = false;
          await expectLater(revoked.drain<void>(),
              throwsA(isA<LlmAccountConnectorException>()));
          expect(fixture.requests, expectedRequests);
          fixture.entitled = true;
        }
        final pending = await prepareTurn();
        await checkInvalidation(account, () async {
          await connect();
        });
        if (pending is Stream) {
          await expectLater(pending.drain<void>(),
              throwsA(isA<LlmAccountConnectorException>()));
          expect(fixture.requests, expectedRequests);
        }
        await checkInvalidation((await accounts.getAccount(id))!, () async {
          await accounts.deleteAccount(id);
        });
        final renewed = (await connect())!;
        expect(renewed.credentialRef, isNot(account.credentialRef));
        expect(
          await accounts.credentialStore.read(account.credentialRef!),
          isNull,
        );
        final staleTurn = await accounts.submitPersonal(
          renewed,
          modelId,
          <String, dynamic>{
            'model': modelId,
            'messages': [
              {'role': 'user', 'content': 'hello'}
            ],
          },
          stream: true,
          cancelToken: null,
          onRequestSent: null,
        ) as Stream;
        fixture.refreshedModel = 'replacement';
        fixture.reuseLocalId = true;
        await expectLater(accounts.discoverModels(renewed, refreshRemote: true),
            throwsA(isA<LlmAccountConnectorException>()));
        expect((await accounts.getAccount(id))!.models.single.upstreamModelId,
            modelId);
        fixture.reuseLocalId = false;
        await accounts.discoverModels(renewed, refreshRemote: true);
        expect((await accounts.getAccount(id))!.models.single.upstreamModelId,
            'replacement');
        fixture.refreshedModel = null;
        await checkInvalidation(renewed, () async {
          marked = true;
        });
        expect(marked, isFalse);
        // A later entitlement probe cannot restore a removed catalog entry.
        await expectLater(staleTurn.drain<void>(),
            throwsA(isA<LlmAccountConnectorException>()));
        expect(fixture.requests, expectedRequests);
        await accounts.discoverModels(renewed, refreshRemote: true);
        expect((await accounts.getAccount(id))!.models.single.upstreamModelId,
            modelId);
        final disabled = LlmAccountConnectorService(
          preferences: preferences,
          credentialStore: accounts.credentialStore,
        );
        await expectLater(
          disabled.discoverModels(renewed),
          throwsA(isA<LlmAccountConnectorException>()),
        );
        expect(fixture.requests, expectedRequests);
        expect(transport.requestCount, 0);
        final visible = (await runtime.accountManagement.listAccounts())
            .singleWhere((item) => item.id == id);
        const key = LlmAccountMigrationService.accountsPreferenceKey;
        final envelope = jsonDecode(preferences.values[key]!) as Map;
        final record =
            (envelope['items'] as List).singleWhere((item) => item['id'] == id);
        record['remainingQuota'] = LlmMetricObservation.reported(
          42,
          unit: 'credits',
          source: 'test.connector',
          observedAt: DateTime.now().toUtc(),
        ).toMap();
        preferences.values[key] = jsonEncode(envelope);
        final beforePause = (await accounts.getAccount(id))!;
        final paused = await accounts.saveAccount(LlmAccount.fromMap({
          ...beforePause.toMap(),
          'status': 'paused',
          'policy': LlmRoutingPolicy(concurrencyLimit: 2).toMap(),
        }));
        expect(paused.credentialRef, beforePause.credentialRef);
        expect(paused.status, LlmAccountStatus.paused);
        // The default Gemini client uses Google's loopback callback.
        final reconnectPath =
            id == 'gemini' ? '/oauth2callback' : '/auth/callback';
        fixture.expectedCallbackPath = reconnectPath;
        final reconnected = await runtime.oauthAuthorization.authorize(
          visible,
          openExternalAuthorization: (uri, callback, cancel) async {
            final target = Uri.parse(uri.queryParameters['redirect_uri']!);
            expect(target.path, reconnectPath);
            callback.ignore();
            return target.replace(queryParameters: {
              'code': 'test-code',
              'state': uri.queryParameters['state']!,
            });
          },
        );
        fixture.expectedCallbackPath = redirect.path;
        expect(reconnected.authType, 'personal');
        expect(reconnected.id, id);
        final afterRenewal = (await accounts.getAccount(id))!;
        expect(afterRenewal.status, LlmAccountStatus.paused);
        expect(afterRenewal.policy.concurrencyLimit, 2);
        expect(afterRenewal.remainingQuota.value, 42);
        expect(afterRenewal.credentialRef, isNot(paused.credentialRef));
        await expectLater(
          accounts.saveAccount(paused),
          throwsA(isA<LlmAccountConnectorException>()),
        );
        expect(await accounts.readCredential(id), isNull);
        final removed = await accounts.connectPersonal(
          provider: id,
          accountId: id,
          displayName: id,
          redirectUri: redirect,
          open: (uri) async {
            await accounts.deleteAccount(id);
            return redirect.replace(queryParameters: {
              'code': 'test-code',
              'state': uri.queryParameters['state']!,
            });
          },
        );
        expect(removed, isNull);
        expect(
          await accounts.credentialStore.read(renewed.credentialRef!),
          isNull,
        );
        expect(await accounts.getAccount(id), isNull);
      });
  }

  test(
    'admits audited connector pairs exactly as their supplier protocols allow',
    () {
      const expected = {
        'openai.chat_completions': {
          'github',
          'ghe-copilot',
          'gitlab-duo',
          'codebuddy-cn',
          'codebuddy-intl',
          'workbuddy',
          'openference',
          'openference-api',
          'cline',
          'clinepass',
          'trae',
          'cloudflare-ai',
          'aihorde',
          'kilocode',
          'qoder',
          'opencode-go',
          'opencode-zen',
          'kimi-coding',
          'vertex-partner',
        },
        'openai.responses': {
          'github',
          'ghe-copilot',
          'grok-cli',
          'xai-oauth',
          'openference',
          'openference-api',
          'opencode-go',
          'opencode-zen',
          'kimi-coding',
        },
        'anthropic.messages': {
          'github',
          'ghe-copilot',
          'opencode-go',
          'opencode-zen',
          'kimi-coding',
        },
      };

      for (final entry in expected.entries) {
        expect(
          llmRoutedChatSupportedConnectorTypes(entry.key),
          containsAll(entry.value),
          reason: entry.key,
        );
      }
      const auditedConnectors = {
        'github',
        'ghe-copilot',
        'gitlab-duo',
        'codebuddy-cn',
        'codebuddy-intl',
        'workbuddy',
        'openference',
        'openference-api',
        'cline',
        'clinepass',
        'trae',
        'cloudflare-ai',
        'aihorde',
        'kilocode',
        'qoder',
        'grok-cli',
        'xai-oauth',
        'opencode-go',
        'opencode-zen',
        'kimi-coding',
        'vertex-partner',
      };
      for (final protocol in expected.keys) {
        for (final connector in auditedConnectors) {
          final declaredProtocols = supportedApiProtocolsForSupplier(
            builtinDefaultApiProtocolForConnector(connector),
            connectorType: connector,
          );
          final routeSupports = llmRoutedChatSupportedConnectorTypes(
            protocol,
          ).contains(connector);
          expect(
            routeSupports,
            declaredProtocols.contains(protocol),
            reason: '$connector with $protocol',
          );
          expect(routeSupports, expected[protocol]!.contains(connector));
        }
      }
      for (final protocol in const [
        'openai.responses',
        'anthropic.messages',
        'google.gemini.generate_content',
      ]) {
        expect(
          llmRoutedChatSupportedConnectorTypes(protocol),
          isNot(contains('gitlab-duo')),
          reason: 'GitLab Duo does not implement $protocol',
        );
      }
      expect(
        llmRoutedChatSupportedConnectorTypes('openai.responses'),
        isNot(contains('cloudflare-ai')),
      );
      expect(
        llmRoutedChatSupportedConnectorTypes('openai.chat_completions'),
        isNot(contains('antigravity')),
      );
      expect(
        llmRoutedChatSupportedConnectorTypes('google.gemini.generate_content'),
        isNot(contains('antigravity')),
      );
      expect(
        llmRoutedChatSupportedConnectorTypes('unsupported.protocol'),
        isEmpty,
      );
      expect(
        llmRoutedChatSupportedConnectorTypesForModelOverride(null),
        containsAll({'gitlab-duo', 'cloudflare-ai'}),
      );
      expect(
        LlmConnectorRegistry.chatAdapterEndpointType('antigravity'),
        isNull,
      );
      expect(
        LlmConnectorRegistry.chatAdapterEndpointType('gitlab-duo'),
        'openai',
      );
      final antiAccount = AiGatewayAccount(
        id: 'antigravity-route',
        connectorType: 'antigravity',
        authType: 'oauth',
        displayName: 'Antigravity',
        models: [
          AiGatewayUpstreamModel(
            id: 'anti-model',
            upstreamModelId: 'claude-sonnet-4-5',
            displayName: 'Claude Sonnet',
          ),
        ],
      );
      expect(
        () => llmRoutedChatProtocolForAccountModel(
          account: antiAccount,
          upstreamModelId: 'claude-sonnet-4-5',
          endpointType: kAntigravityProtocolId,
        ),
        throwsStateError,
      );
      final accounts = [
        LlmAccount(
          id: 'antigravity-group',
          connectorType: 'antigravity',
          authType: 'oauth',
          displayName: 'Antigravity',
          models: const [
            LlmUpstreamModel(
              id: 'anti-model',
              upstreamModelId: 'claude-sonnet-4-5',
              displayName: 'Claude Sonnet',
              capabilities: {'chat': true},
            ),
          ],
        ),
        LlmAccount(
          id: 'gitlab-duo-group',
          connectorType: 'gitlab-duo',
          authType: 'pat',
          displayName: 'GitLab Duo',
          models: const [
            LlmUpstreamModel(
              id: 'duo-model',
              upstreamModelId: 'duo-chat',
              displayName: 'Duo Chat',
              capabilities: {'chat': true},
            ),
          ],
        ),
      ];
      final groups = [
        LlmModelGroup(
          id: 'antigravity-group',
          displayName: 'Antigravity',
          members: const [
            LlmModelGroupMember(
              accountId: 'antigravity-group',
              localModelId: 'antigravity-model',
              upstreamModelId: 'claude-sonnet-4-5',
            ),
          ],
        ),
        LlmModelGroup(
          id: 'gitlab-duo-group',
          displayName: 'GitLab Duo',
          members: const [
            LlmModelGroupMember(
              accountId: 'gitlab-duo-group',
              localModelId: 'duo-model',
              upstreamModelId: 'duo-chat',
            ),
          ],
        ),
      ];
      final taskFlowConfigs = buildLlmModelGroupProviderConfigs(
        accounts: accounts,
        groups: groups,
      );
      expect(
        taskFlowConfigs.map((config) => config.id),
        isNot(contains('antigravity-group')),
      );
      expect(
        taskFlowConfigs.map((config) => config.apiProtocol),
        ['openai.chat_completions'],
      );
    },
  );

  test(
    'streams a Realtime model through the shared routed chat provider',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final received = <Map<String, dynamic>>[];
      final savedMedia = Completer<Uint8List>();
      var responseCount = 0;
      final serverSubscription = server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((frame) {
          final event = Map<String, dynamic>.from(
            jsonDecode(frame as String) as Map,
          );
          received.add(event);
          if (event['type'] == 'response.create') {
            responseCount++;
            if (responseCount == 2) {
              socket.add(
                jsonEncode({
                  'type': 'response.failed',
                  'event_id': 'evt-error',
                  'response': {
                    'status_details': {
                      'type': 'failed',
                      'error': {
                        'code': 'server_error',
                        'message': 'model is unavailable',
                      },
                    },
                  },
                }),
              );
              return;
            }
            socket.add(
              jsonEncode({
                'type': 'conversation.item.input_audio_transcription.delta',
                'event_id': 'evt-input-transcript-delta',
                'delta': 'hello ',
              }),
            );
            socket.add(
              jsonEncode({
                'type': 'conversation.item.input_audio_transcription.completed',
                'event_id': 'evt-input-transcript-done',
                'transcript': 'hello by voice',
              }),
            );
            socket.add(
              jsonEncode({
                'type': 'response.output_text.delta',
                'event_id': 'evt-text',
                'delta': 'voice reply',
              }),
            );
            socket.add(
              jsonEncode({
                'type': 'response.audio.delta',
                'event_id': 'evt-audio',
                'delta': 'AQIDBA==',
              }),
            );
            socket.add(
              jsonEncode({
                'type': 'response.output_item.added',
                'event_id': 'evt-tool-item',
                'item': {
                  'id': 'item-tool',
                  'type': 'function_call',
                  'call_id': 'call-lookup',
                  'name': 'lookup',
                  'arguments': '',
                },
              }),
            );
            socket.add(
              jsonEncode({
                'type': 'response.function_call_arguments.done',
                'event_id': 'evt-tool-done',
                'item_id': 'item-tool',
                'arguments': '{"q":"x"}',
              }),
            );
            socket.add(
              jsonEncode({'type': 'response.done', 'event_id': 'evt-done'}),
            );
          }
        });
      });
      addTearDown(() async {
        await serverSubscription.cancel();
        await server.close(force: true);
      });

      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'openai-realtime',
          connectorType: 'openai-api',
          authType: 'api_key',
          displayName: 'OpenAI Realtime',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'gpt-realtime-2.1',
              upstreamModelId: 'gpt-realtime-2.1',
              displayName: 'GPT Realtime 2.1',
              capabilities: {'chat': true, 'streaming': true, 'tools': true},
            ),
          ],
        ),
        secret: 'openai-key',
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'openai-realtime-group',
          displayName: 'OpenAI Realtime',
          members: const [
            LlmModelGroupMember(
              accountId: 'openai-realtime',
              localModelId: 'openai-realtime:remote:0',
              upstreamModelId: 'gpt-realtime-2.1',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        realtimeUri: Uri.parse(
          'ws://${server.address.address}:${server.port}/v1/realtime?model=gpt-realtime-2.1',
        ),
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'openai-realtime-group',
        localModelId: 'openai-realtime:remote:0',
        endpointType: 'anthropic.messages',
        apiProtocolOverride: 'anthropic.messages',
        conversationId: 'realtime-conversation',
        saveMediaFile: (fileName, bytes, {stableId}) async {
          if (!savedMedia.isCompleted) savedMedia.complete(bytes);
          return '/test/$fileName';
        },
      );

      final events = await provider
          .chatStream(
            const [
              {'role': 'system', 'content': 'Use plain words.'},
              {'role': 'user', 'content': 'Hello by voice'},
            ],
            system: 'Keep the answer concise.',
            tools: const [
              {
                'type': 'function',
                'function': {
                  'name': 'lookup',
                  'description': 'Look up a value',
                  'parameters': {'type': 'object'},
                },
              },
            ],
          )
          .toList();

      expect(connector.requestedAccountIds, isEmpty);
      expect(events.whereType<AIStreamEvent>().map((event) => event.text), [
        '',
        'voice reply',
        '',
        '',
      ]);
      expect(
        events
            .whereType<AIStreamEvent>()
            .map((event) => event.inputTranscript)
            .whereType<String>(),
        ['hello by voice'],
      );
      final toolCall = events
          .whereType<AIStreamEvent>()
          .singleWhere((event) => event.toolCalls?.isNotEmpty == true)
          .toolCalls!
          .single;
      expect(toolCall['id'], 'call-lookup');
      expect((toolCall['function'] as Map)['name'], 'lookup');
      expect((toolCall['function'] as Map)['arguments'], '{"q":"x"}');
      final audioEvent = events.singleWhere(
        (event) => event.mediaAttachments?.isNotEmpty == true,
      );
      expect(audioEvent.mediaAttachments!.single.fileType, 'audio');
      final savedAudio = await savedMedia.future;
      expect(utf8.decode(savedAudio.sublist(0, 4)), 'RIFF');
      expect(utf8.decode(savedAudio.sublist(8, 12)), 'WAVE');
      expect(
        ByteData.sublistView(savedAudio).getUint32(24, Endian.little),
        24000,
      );
      expect(savedAudio.sublist(44), [1, 2, 3, 4]);
      expect(audioEvent.mediaAttachments!.single.mimeType, 'audio/wav');
      expect(audioEvent.mediaAttachments!.single.fileName, 'audio.wav');
      expect(received.map((event) => event['type']), [
        'session.update',
        'session.update',
        'session.update',
        'conversation.item.create',
        'response.create',
      ]);
      expect((received[1]['session'] as Map)['tool_choice'], 'auto');
      expect(
        (received[2]['session'] as Map)['instructions'],
        'Keep the answer concise.\n\nUse plain words.',
      );
      expect((received.last['response'] as Map)['output_modalities'], [
        'audio',
      ]);
      expect(provider.lastResponseData?['events'], [
        {
          'type': 'conversation.item.input_audio_transcription.delta',
          'event_id': 'evt-input-transcript-delta',
          'delta': 'hello ',
        },
        {
          'type': 'conversation.item.input_audio_transcription.completed',
          'event_id': 'evt-input-transcript-done',
          'transcript': 'hello by voice',
        },
        {
          'type': 'response.output_text.delta',
          'event_id': 'evt-text',
          'delta': 'voice reply',
        },
        {
          'type': 'response.audio.delta',
          'event_id': 'evt-audio',
          'delta': 'AQIDBA==',
        },
        {
          'type': 'response.output_item.added',
          'event_id': 'evt-tool-item',
          'item': {
            'id': 'item-tool',
            'type': 'function_call',
            'call_id': 'call-lookup',
            'name': 'lookup',
            'arguments': '',
          },
        },
        {
          'type': 'response.function_call_arguments.done',
          'event_id': 'evt-tool-done',
          'item_id': 'item-tool',
          'arguments': '{"q":"x"}',
        },
        {'type': 'response.done', 'event_id': 'evt-done'},
      ]);
      expect(provider.lastResponseData?['inputTranscripts'], [
        'hello by voice',
      ]);

      await expectLater(
        provider.chatStream(const [
          {'role': 'user', 'content': 'Use another turn'},
        ]),
        emitsError(
          isA<AiGatewayExecutionException>().having(
            (error) => error.code,
            'provider error code',
            'server_error',
          ),
        ),
      );
      expect(
        (((provider.lastResponseData?['error'] as Map)['response']
            as Map)['status_details'] as Map)['error'],
        {'code': 'server_error', 'message': 'model is unavailable'},
      );
      await expectLater(
        provider.chatStream(const [
          {
            'role': 'user',
            'content': [
              {
                'type': 'image_url',
                'image_url': {'url': 'https://example.test/image.png'},
              },
            ],
          },
        ]),
        emitsError(
          isA<AiGatewayExecutionException>()
              .having(
                (error) => error.code,
                'unsupported capability code',
                'unsupported_capability',
              )
              .having(
                (error) => error.toString(),
                'generic unsupported capability message',
                'This provider capability is not supported by this chat flow.',
              ),
        ),
      );
    },
  );

  test('Qoder Chat route accepts only the source-supported chat protocol', () {
    final account = AiGatewayAccount(
      id: 'qoder-account',
      connectorType: 'qoder',
      authType: 'api_key',
      displayName: 'Qoder',
    );
    expect(
      llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'qwen3.7-max',
        endpointType: 'openai.chat_completions',
      ),
      'openai.chat_completions',
    );
    expect(
      () => llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'qwen3.7-max',
        endpointType: 'openai.chat_completions',
        apiProtocolOverride: 'openai.responses',
      ),
      throwsStateError,
    );
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.responses'),
      isNot(contains('qoder')),
    );
  });
  test('Codex App Server Chat route is Responses-only and credential-free', () {
    final account = AiGatewayAccount(
      id: 'codex-app-server-account',
      connectorType: 'codex-app-server',
      authType: 'none',
      displayName: 'Local Codex CLI',
      endpointConfig: const {'apiProtocol': 'openai.responses'},
    );
    expect(
      llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'gpt-6.1-sol',
        endpointType: 'openai',
      ),
      'openai.responses',
    );
    expect(
      () => llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'gpt-6.1-sol',
        endpointType: 'openai',
        apiProtocolOverride: 'openai.chat_completions',
      ),
      throwsStateError,
    );
    expect(
      LlmConnectorRegistry.isChatAdapterAuthTypeSupported(
        'codex-app-server',
        'api_key',
      ),
      isFalse,
    );
  });

  test(
    'ZCode CLI Chat route is native Chat Completions and credential-free',
    () {
      final account = AiGatewayAccount(
        id: 'zcode-local-account',
        connectorType: 'zcode-cli',
        authType: 'none',
        displayName: 'Local ZCode Coding Plan',
        endpointConfig: const {},
      );
      expect(
        llmRoutedChatProtocolForAccountModel(
          account: account,
          upstreamModelId: 'glm-5.3-flash',
          endpointType: 'openai.chat_completions',
        ),
        'openai.chat_completions',
      );
      expect(
        () => llmRoutedChatProtocolForAccountModel(
          account: account,
          upstreamModelId: 'glm-5.3-flash',
          endpointType: 'openai.chat_completions',
          apiProtocolOverride: 'openai.responses',
        ),
        throwsStateError,
      );
      expect(
        LlmConnectorRegistry.isChatAdapterAuthTypeSupported(
          'zcode-cli',
          'api_key',
        ),
        isFalse,
      );
      expect(
        llmRoutedChatSupportedConnectorTypes('openai.chat_completions'),
        contains('zcode-cli'),
      );
    },
  );

  test(
    'Codex App Server unknown account status is not reported as sign-in',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      final runtime = LlmChatRoutingRuntime(
        accountService: accounts,
        routingService: LlmRoutingService(accountService: accounts),
        codexAppServerService: CodexAppServerService(
          processLauncher: _FakeCodexProcessLauncher(),
          socketConnector: _FakeCodexSocketConnector(
            accountReadResult: {'other': true},
          ),
        ),
      );

      await expectLater(
        runtime.modelDiscovery.testConnection(
          AiGatewayAccount(
            id: 'codex-app-server-account',
            connectorType: 'codex-app-server',
            authType: 'none',
            displayName: 'Local Codex CLI',
          ),
        ),
        throwsA(
          isA<AiGatewayExecutionException>().having(
            (error) => error.kind,
            'unknown account status failure kind',
            AiGatewayFailureKind.transportUnavailable,
          ),
        ),
      );
    },
  );
  Future<ClaudeCliService> fakeClaude(String method) async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/claude');
    await file.writeAsString(r'''#!/bin/sh
set -eu
if echo "$*" | grep -q 'auth status'; then
  echo '{"loggedIn":true,"authMethod":"METHOD","apiProvider":"firstParty"}'
  exit
fi
case " $* " in
  *" --tools  --strict-mcp-config --disable-slash-commands "*) ;;
  *) exit 1;;
esac
grep -Eq 'Say hello|Summarize the task'
echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Local Claude reply"}}}'
echo '{"type":"result","subtype":"success","is_error":false,"result":"Local Claude reply"}'
'''
        .replaceAll('METHOD', method));
    await Process.run('chmod', ['700', file.path]);
    return ClaudeCliService.forTesting(file.path);
  }

  test('Claude CLI rejects API key sign-in', () async {
    final service = await fakeClaude('api_key');
    expect(await service.signedIn(), isFalse);
  }, skip: Platform.isWindows);

  Future<GoogleCliService> fakeGoogle({
    bool unsafe = false,
    bool enterprise = false,
  }) async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/cli');
    await file.writeAsString(r'''#!/bin/sh
set -eu
test -z "${GEMINI_API_KEY:-}${GOOGLE_API_KEY:-}"
case "$*" in
  "login --status") exit 0;;
  *"--agent stroom"*)
    grep -Fq 'tools: []' "$HOME/.gemini/config/agents/stroom.md"
    echo "$*" | grep -Fq 'mcp(*)'
    grep -Eq 'Say hello|Summarize the task'
    echo '{"event":"result","result":{"status":"SUCCESS","response":"Local Gemini reply"}}';;
  *"--admin-policy"*)
    grep -q 'deny' deny.toml
    grep -q 'oauth-personal' .gemini/settings.json
    grep -Eq 'Say hello|Summarize the task'
    echo '{"response":"Local Gemini reply"}';;
  *) exit 1;;
esac
''');
    await Process.run('chmod', ['700', file.path]);
    await Directory('${dir.path}/.gemini').create();
    if (enterprise) {
      await File('${dir.path}/.gemini/settings.json').writeAsString(
        jsonEncode({
          'security': {
            'auth': {
              'selectedType': unsafe ? 'gemini-api-key' : 'oauth-personal',
            },
          },
        }),
      );
    } else if (unsafe) {
      await File('${dir.path}/.gemini/config/hooks.json')
          .create(recursive: true);
    }
    return GoogleCliService.forTesting(file.path, dir.path);
  }

  test('Antigravity rejects a profile with external hooks', () async {
    expect(await (await fakeGoogle(unsafe: true)).signedIn(), isFalse);
  }, skip: Platform.isWindows);

  test('Gemini CLI rejects API key login before sending input', () async {
    final cli = await fakeGoogle(unsafe: true, enterprise: true);
    await expectLater(
      cli.request(
        'gemini-cli',
        'auto',
        {
          'messages': [
            {'role': 'user', 'content': 'Say hello'},
          ],
        },
        false,
        null,
        () async => fail('unsafe profile sent a prompt'),
      ),
      throwsA(isA<AiGatewayExecutionException>()),
    );
  }, skip: Platform.isWindows);

  for (final route in ['claude-cli', 'agy-cli', 'gemini-cli']) {
    test('$route routes Chat and Task Flow through print mode', () async {
      final preferences = _MemoryPreferences();
      final credentials = _MemoryCredentialStore();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: credentials,
      );
      const accountId = 'local-account';
      const groupId = 'local-group';
      const modelId = 'local-model';
      final upstreamModelId =
          route == 'claude-cli' ? 'sonnet' : googleCliModels[route]!.first;
      final account = await accounts.saveAccount(
        LlmAccount(
          id: accountId,
          connectorType: route,
          authType: 'none',
          displayName: 'Local CLI',
          status: LlmAccountStatus.ready,
          models: [
            LlmUpstreamModel(
              id: modelId,
              upstreamModelId: upstreamModelId,
              displayName: 'Sonnet',
              capabilities: {
                'chat': true,
                'streaming': true,
                'textOnly': true,
                'vision': false,
                'audio': false,
                'supportedApiProtocols': ['openai.chat_completions'],
              },
            ),
          ],
        ),
      );
      expect(account.credentialRef, isNull);
      expect(credentials.values, isEmpty);
      final group = LlmModelGroup(
        id: groupId,
        displayName: 'Local CLI',
        members: [
          LlmModelGroupMember(
            accountId: accountId,
            localModelId: modelId,
            upstreamModelId: upstreamModelId,
          ),
        ],
      );
      await accounts.saveModelGroup(group);
      final runtime = LlmChatRoutingRuntime(
        accountService: accounts,
        routingService: LlmRoutingService(
          accountService: accounts,
          stateStore: LlmRoutingStateStore(preferences: preferences),
          concurrency: LlmConcurrencyReservations(),
        ),
        claudeCliService: await fakeClaude('claude.ai'),
        googleCliService: await fakeGoogle(enterprise: route == 'gemini-cli'),
      );
      final chatProvider = LlmRoutedChatProvider(
        runtime: Future.value(runtime),
        groupId: groupId,
        localModelId: modelId,
        endpointType: 'openai',
        apiProtocol: 'openai.chat_completions',
      );
      expect(
        await chatProvider.chat(const [
          {'role': 'user', 'content': 'Say hello.'},
        ]),
        route == 'claude-cli' ? 'Local Claude reply' : 'Local Gemini reply',
      );
      final streamedChat = await chatProvider.chatStream(const [
        {'role': 'user', 'content': 'Say hello.'},
      ]).toList();
      expect(
        streamedChat.map((event) => event.text).join(),
        route == 'claude-cli' ? 'Local Claude reply' : 'Local Gemini reply',
      );

      final config = buildLlmModelGroupProviderConfigs(
        accounts: [account],
        groups: [group],
      ).single;
      final entries = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'claude-task-flow-group',
            type: 'llm',
            name: 'Local CLI',
            configs: [config],
          ),
        ],
      );
      final adapter = ChatAdapter(routingRuntime: Future.value(runtime))
        ..configure(entries);
      addTearDown(adapter.dispose);
      final taskFlowService = adapter.getOrCreateService(
        'claude-task-flow-conversation',
        entriesState: entries,
        modelReference: {
          'configId': config.id,
          'modelId': config.models.single.id,
        },
      );
      // ignore: invalid_use_of_visible_for_testing_member
      expect(taskFlowService?.provider, isA<LlmRoutedChatProvider>());
      expect(
        // ignore: invalid_use_of_visible_for_testing_member
        await taskFlowService!.provider!.chat(const [
          {'role': 'user', 'content': 'Summarize the task.'},
        ]),
        route == 'claude-cli' ? 'Local Claude reply' : 'Local Gemini reply',
      );
    }, skip: Platform.isWindows);
  }

  test(
    'Codex App Server routes Chat and Task Flow through local app-server',
    () async {
      final preferences = _MemoryPreferences();
      final credentials = _MemoryCredentialStore();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: credentials,
      );
      const accountId = 'codex-app-server-local';
      const groupId = 'codex-app-server-group';
      const modelId = 'codex-app-server-model';
      const upstreamModelId = 'gpt-6.1-sol';
      final account = await accounts.saveAccount(
        LlmAccount(
          id: accountId,
          connectorType: 'codex-app-server',
          authType: 'none',
          displayName: 'Local Codex CLI',
          status: LlmAccountStatus.ready,
          endpointConfig: const {'apiProtocol': 'openai.responses'},
          models: const [
            LlmUpstreamModel(
              id: modelId,
              upstreamModelId: upstreamModelId,
              displayName: 'GPT 6.1',
              capabilities: {
                'chat': true,
                'streaming': true,
                'tools': true,
                'reasoning': true,
                'textOnly': true,
                'vision': false,
                'audio': false,
                'supportedApiProtocols': ['openai.responses'],
              },
            ),
          ],
        ),
      );
      expect(account.credentialRef, isNull);
      expect(credentials.values, isEmpty);
      final group = LlmModelGroup(
        id: groupId,
        displayName: 'Local Codex CLI',
        members: const [
          LlmModelGroupMember(
            accountId: accountId,
            localModelId: modelId,
            upstreamModelId: upstreamModelId,
          ),
        ],
      );
      await accounts.saveModelGroup(group);
      final runtime = LlmChatRoutingRuntime(
        accountService: accounts,
        routingService: LlmRoutingService(
          accountService: accounts,
          stateStore: LlmRoutingStateStore(preferences: preferences),
          concurrency: LlmConcurrencyReservations(),
        ),
        codexAppServerService: CodexAppServerService(
          processLauncher: _FakeCodexProcessLauncher(),
          socketConnector: _FakeCodexSocketConnector(),
        ),
      );
      final chatProvider = LlmRoutedChatProvider(
        runtime: Future.value(runtime),
        groupId: groupId,
        localModelId: modelId,
        endpointType: 'openai',
        apiProtocol: 'openai.responses',
      );
      expect(
        await chatProvider.chat(const [
          {'role': 'user', 'content': 'Say hello.'},
        ]),
        'Local Codex reply',
      );
      final streamedChat = await chatProvider.chatStream(const [
        {'role': 'user', 'content': 'Say hello.'},
      ]).toList();
      expect(
        streamedChat.map((event) => event.text).join(),
        'Local Codex reply',
      );

      final config = buildLlmModelGroupProviderConfigs(
        accounts: [account],
        groups: [group],
      ).single;
      final entries = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'codex-task-flow-group',
            type: 'llm',
            name: 'Local Codex CLI',
            configs: [config],
          ),
        ],
      );
      final adapter = ChatAdapter(routingRuntime: Future.value(runtime))
        ..configure(entries);
      addTearDown(adapter.dispose);
      // This is the actual chat selector and send path, not just a projection
      // or a direct provider test. Group configs deliberately have no key/host.
      expect(adapter.availableModels(entries), hasLength(1));
      expect(adapter.isConfigured, isTrue);
      final chatService = adapter.getOrCreateService('interactive-chat');
      // ignore: invalid_use_of_visible_for_testing_member
      expect(chatService?.provider, isA<LlmRoutedChatProvider>());
      // If a send is cancelled during preparation, the override was never
      // consumed by the provider. The next ordinary send must clear it.
      final chatProviderForService =
          // ignore: invalid_use_of_visible_for_testing_member
          chatService!.provider as LlmRoutedChatProvider;
      adapter.getOrCreateService('interactive-chat',
          selectedAccountId: account.id, updateAccountOverride: true);
      expect(chatProviderForService.selectedAccountId, account.id);
      adapter.getOrCreateService('interactive-chat'); // Internal lookup.
      expect(chatProviderForService.selectedAccountId, account.id);
      adapter.getOrCreateService('interactive-chat',
          updateAccountOverride: true);
      expect(chatProviderForService.selectedAccountId, isNull);
      final taskFlowService = adapter.getOrCreateService(
        'codex-task-flow-conversation',
        entriesState: entries,
        modelReference: {
          'configId': config.id,
          'modelId': config.models.single.id,
        },
      );
      // ignore: invalid_use_of_visible_for_testing_member
      expect(taskFlowService?.provider, isA<LlmRoutedChatProvider>());
      expect(
        // ignore: invalid_use_of_visible_for_testing_member
        await taskFlowService!.provider!.chat(const [
          {'role': 'user', 'content': 'Summarize the task.'},
        ]),
        'Local Codex reply',
      );
    },
  );
  test('Auggie Chat and Task Flow use its built-in local CLI route', () async {
    final preferences = _MemoryPreferences();
    final discoveryLauncher = _FakeAuggieCliLauncher()
      ..enqueue(_FakeAuggieCliProcess('Auggie v0.32.0'))
      ..enqueue(_FakeAuggieCliProcess('[auggie-custom-model]'));
    final launcher = _FakeAuggieCliLauncher()
      ..enqueue(_FakeAuggieCliProcess('Chat reply'))
      ..enqueue(_FakeAuggieCliProcess('Task Flow reply'));
    final accountAuggie = AuggieCliService(
      launcher: discoveryLauncher,
      supportsLocalProcess: () => true,
    );
    final gatewayAuggie = AuggieCliService(
      launcher: launcher,
      supportsLocalProcess: () => true,
    );
    final credentials = _MemoryCredentialStore();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: credentials,
      auggieCliService: accountAuggie,
    );
    const accountId = 'auggie-local-account';
    const upstreamModelId = 'auggie-custom-model';
    const localModelId = 'auggie-chat-model';
    const groupId = 'auggie-chat-group';
    final savedAccount = await accounts.saveAccount(
      LlmAccount(
        id: accountId,
        connectorType: 'auggie',
        authType: 'none',
        displayName: 'Auggie local',
        status: LlmAccountStatus.ready,
        models: [
          LlmUpstreamModel(
            id: localModelId,
            upstreamModelId: AuggieCliService.pinnedModels.first.id,
            displayName: 'Sonnet 4.6',
            capabilities: {
              'chat': true,
              'streaming': true,
              'textOnly': true,
              'vision': false,
              'audio': false,
              'tools': false,
              'contextLength': 200000,
              'supportedApiProtocols': ['auggie.cli'],
            },
          ),
        ],
      ),
    );
    expect(savedAccount.credentialRef, isNull);
    expect(credentials.values, isEmpty);
    expect(
      preferences.values[LlmAccountMigrationService.accountsPreferenceKey],
      isNot(contains('credentialRef')),
    );
    await accounts.testAuggieCliConnection(savedAccount);
    expect(discoveryLauncher.calls.single.arguments, ['--version']);
    final discoveredModels = await accounts.discoverModels(
      savedAccount,
      refreshRemote: true,
    );
    expect(
      discoveredModels
          .singleWhere((model) => model.upstreamModelId == upstreamModelId)
          .capabilities['contextLength'],
      200000,
    );
    final customModel = discoveredModels.singleWhere(
      (model) => model.upstreamModelId == upstreamModelId,
    );
    await accounts.saveAccount(
      LlmAccount(
        id: accountId,
        connectorType: 'auggie',
        authType: 'none',
        displayName: 'Auggie local',
        status: LlmAccountStatus.ready,
        models: [customModel],
      ),
    );
    final group = LlmModelGroup(
      id: groupId,
      displayName: 'Auggie local',
      members: [
        LlmModelGroupMember(
          accountId: accountId,
          localModelId: localModelId,
          upstreamModelId: upstreamModelId,
        ),
      ],
    );
    await accounts.saveModelGroup(group);
    final runtime = LlmChatRoutingRuntime(
      accountService: accounts,
      routingService: LlmRoutingService(
        accountService: accounts,
        stateStore: LlmRoutingStateStore(preferences: preferences),
        concurrency: LlmConcurrencyReservations(),
      ),
      auggieCliService: gatewayAuggie,
    );

    expect(
      LlmConnectorRegistry.chatAdapterEndpointType('auggie'),
      'auggie.cli',
    );
    expect(
      LlmConnectorRegistry.isChatAdapterAuthTypeSupported('auggie', 'none'),
      isTrue,
    );
    expect(
      LlmConnectorRegistry.isChatAdapterAuthTypeSupported('auggie', 'api_key'),
      isFalse,
    );
    expect(
      supportedApiProtocolsForSupplier('auggie.cli', connectorType: 'auggie'),
      {'auggie.cli'},
    );
    final chatProvider = LlmRoutedChatProvider(
      runtime: Future.value(runtime),
      groupId: groupId,
      localModelId: localModelId,
      endpointType: 'auggie.cli',
      apiProtocol: 'auggie.cli',
    );
    expect(
      await chatProvider.chat(const [
        {'role': 'user', 'content': 'Say hello.'},
      ]),
      'Chat reply',
    );

    final groupConfig = buildLlmModelGroupProviderConfigs(
      accounts: [(await accounts.getAccount(accountId))!],
      groups: [group],
    ).single;
    expect(groupConfig.apiProtocol, 'auggie.cli');
    final entries = ProviderEntriesState(
      entries: [
        ProviderEntry(
          id: 'auggie-task-flow-group',
          type: 'llm',
          name: 'Auggie Task Flow group',
          configs: [groupConfig],
        ),
      ],
    );
    final adapter = ChatAdapter(routingRuntime: Future.value(runtime))
      ..configure(entries);
    addTearDown(adapter.dispose);
    final taskFlowService = adapter.getOrCreateService(
      'auggie-task-flow-conversation',
      entriesState: entries,
      modelReference: {
        'configId': groupConfig.id,
        'modelId': groupConfig.models.single.id,
      },
    );
    // ignore: invalid_use_of_visible_for_testing_member
    expect(taskFlowService?.provider, isA<LlmRoutedChatProvider>());
    expect(
      // ignore: invalid_use_of_visible_for_testing_member
      await taskFlowService!.provider!.chat(const [
        {'role': 'user', 'content': 'Summarize the task.'},
      ]),
      'Task Flow reply',
    );
    expect(launcher.calls, hasLength(2));
    expect(launcher.calls[0].arguments, [
      '--print',
      '--quiet',
      '--model',
      upstreamModelId,
      '--',
    ]);
    expect(launcher.calls[1].arguments, [
      '--print',
      '--quiet',
      '--model',
      upstreamModelId,
      '--',
    ]);
    expect(discoveryLauncher.calls.first.arguments, ['--version']);
    expect(discoveryLauncher.calls[1].arguments, ['model', 'list']);
    for (final call in launcher.calls) {
      expect(call.arguments, [
        '--print',
        '--quiet',
        '--model',
        upstreamModelId,
        '--',
      ]);
      expect(call.runInShell, isFalse);
      expect(call.workingDirectory, contains('stroom-auggie-'));
    }
  });
  test('GigaChat model protocol defaults and overrides are independent', () {
    final account = AiGatewayAccount(
      id: 'gigachat-account',
      connectorType: 'openai-compatibility',
      authType: 'api_key',
      displayName: 'GigaChat',
      endpointConfig: const {
        'providerPresetId': 'gigachat',
        'apiProtocol': 'openai.chat_completions',
      },
      models: [
        AiGatewayUpstreamModel(
          id: 'GigaChat-2-Max-model',
          upstreamModelId: 'GigaChat-2-Max',
          displayName: 'GigaChat 2 Max',
          config: {'apiProtocolOverride': 'openai.responses'},
        ),
        AiGatewayUpstreamModel(
          id: 'chat-model',
          upstreamModelId: 'GigaChat-2-Pro',
          displayName: 'GigaChat 2 Pro',
          config: {'apiProtocolOverride': 'openai.chat_completions'},
        ),
        AiGatewayUpstreamModel(
          id: 'other-model',
          upstreamModelId: 'other-model',
          displayName: 'Other model',
        ),
      ],
    );

    expect(
      llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'GigaChat-2-Max',
        endpointType: 'openai.chat_completions',
      ),
      'openai.responses',
    );
    expect(
      llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'GigaChat-2-Pro',
        endpointType: 'openai.chat_completions',
      ),
      'openai.chat_completions',
      reason: 'a saved model override can keep a tagged model on Chat',
    );
    expect(
      llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'other-model',
        endpointType: 'openai.chat_completions',
      ),
      'openai.chat_completions',
    );
    expect(
      llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'GigaChat-2-Max',
        endpointType: 'openai.chat_completions',
        apiProtocolOverride: 'openai.chat_completions',
      ),
      'openai.chat_completions',
      reason: 'an explicit selection overrides the pinned Responses default',
    );
  });
  test('UncloseAI Chat route accepts only the source-supported protocol', () {
    final account = AiGatewayAccount(
      id: 'uncloseai-account',
      connectorType: 'uncloseai',
      authType: 'none',
      displayName: 'UncloseAI',
    );
    expect(
      llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'turboderp/Qwen3.8-27B-exl3',
        endpointType: 'openai.chat_completions',
      ),
      'openai.chat_completions',
    );
    expect(
      () => llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'turboderp/Qwen3.8-27B-exl3',
        endpointType: 'openai.chat_completions',
        apiProtocolOverride: 'openai.responses',
      ),
      throwsStateError,
    );
  });
  test(
    'Claude API keys route while legacy OAuth and setup tokens are rejected',
    () async {
      for (final authType in ['api_key', 'oauth', 'setup_token']) {
        final preferences = _MemoryPreferences();
        final accounts = LlmAccountConnectorService(
          preferences: preferences,
          credentialStore: _MemoryCredentialStore(),
        );
        final accountId = 'claude-$authType-account';
        final modelId = 'claude-$authType-model';
        final groupId = 'claude-$authType-group';
        await accounts.saveAccount(
          LlmAccount(
            id: accountId,
            connectorType: 'claude',
            authType: 'api_key',
            displayName: 'Claude $authType',
            status: LlmAccountStatus.ready,
            models: [
              LlmUpstreamModel(
                id: modelId,
                upstreamModelId: 'claude-sonnet-4-6',
                displayName: 'Claude Sonnet',
                capabilities: const {'chat': true, 'streaming': true},
              ),
            ],
          ),
          secret: 'test-api-key',
        );
        await accounts.saveModelGroup(
          LlmModelGroup(
            id: groupId,
            displayName: 'Claude $authType group',
            members: [
              LlmModelGroupMember(
                accountId: accountId,
                localModelId: modelId,
                upstreamModelId: 'claude-sonnet-4-6',
              ),
            ],
          ),
        );
        if (authType != 'api_key') {
          // Simulate an account persisted by an older release: new setup-token
          // accounts are rejected at save time, but legacy records must also
          // be prevented from reaching a connector.
          final key = LlmAccountMigrationService.accountsPreferenceKey;
          final envelope = jsonDecode(preferences.values[key]!) as Map;
          (envelope['items'] as List).single['authType'] = authType;
          preferences.values[key] = jsonEncode(envelope);
        }
        final connector = _FakeConnectorClient(
          accounts,
          responseBody: const {
            'content': [
              {'type': 'text', 'text': 'Claude reply'},
            ],
          },
        );
        final provider = LlmRoutedChatProvider(
          runtime: Future.value(
            LlmChatRoutingRuntime(
              accountService: accounts,
              routingService: LlmRoutingService(
                accountService: accounts,
                stateStore: LlmRoutingStateStore(preferences: preferences),
                concurrency: LlmConcurrencyReservations(),
              ),
              connectorClient: connector,
            ),
          ),
          groupId: groupId,
          localModelId: modelId,
          endpointType: 'anthropic',
        );

        if (authType != 'api_key') {
          await expectLater(
            provider.chat(const [
              {'role': 'user', 'content': 'Hello Claude'},
            ]),
            throwsA(isA<AiGatewayRoutingException>()),
          );
          expect(connector.requestedAccountIds, isEmpty);
          continue;
        }
        final result = await provider.chat(const [
          {'role': 'user', 'content': 'Hello Claude'},
        ]);

        expect(connector.requestedAccountIds, [accountId]);
        expect(connector.requestedModelIds, ['claude-sonnet-4-6']);
        expect(connector.lastNativeFormat, 'anthropic');
        expect(connector.requestBody?['messages'], [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': 'Hello Claude'},
            ],
          },
        ]);
        expect(result, contains('Claude reply'));
      }
    },
  );

  test('routes Google Generative Language accounts through Gemini chat', () {
    expect(
      llmRoutedChatSupportedConnectorTypes('google.gemini.generate_content'),
      containsAll({'gemini', 'aistudio'}),
    );
  });

  test('routes Zed Hosted models through their catalog-declared protocols', () {
    for (final protocol in const [
      'openai.chat_completions',
      'openai.responses',
      'anthropic.messages',
      'google.gemini.generate_content',
    ]) {
      expect(
        llmRoutedChatSupportedConnectorTypes(protocol),
        contains('zed-hosted'),
        reason: protocol,
      );
    }
    final account = AiGatewayAccount(
      id: 'zed-hosted-account',
      connectorType: 'zed-hosted',
      authType: 'oauth',
      displayName: 'Zed Hosted Models',
      models: [
        AiGatewayUpstreamModel(
          id: 'zed-hosted:claude-model',
          upstreamModelId: 'claude-model',
          displayName: 'Claude Model',
          config: const {'apiProtocolOverride': 'anthropic.messages'},
        ),
      ],
    );
    expect(
      llmRoutedChatProtocolForAccountModel(
        account: account,
        upstreamModelId: 'claude-model',
        endpointType: 'openai.chat_completions',
      ),
      'anthropic.messages',
    );
  });

  test(
    'routes tool-capable Zed Hosted models when tools are requested',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'zed-tool-account',
          connectorType: 'zed-hosted',
          authType: 'oauth',
          displayName: 'Zed Hosted Models',
          status: LlmAccountStatus.ready,
          models: [
            LlmUpstreamModel(
              id: 'zed-tool-model',
              upstreamModelId: 'claude-tool-model',
              displayName: 'Claude Tool Model',
              capabilities: const {
                'chat': true,
                'streaming': true,
                'toolCalls': true,
                'tools': true,
                'streamingTools': true,
                'supportedApiProtocols': ['anthropic.messages'],
              },
              config: const {
                'upstreamProvider': 'anthropic',
                'apiProtocolOverride': 'anthropic.messages',
              },
            ),
          ],
        ),
        secret: jsonEncode({'oauth_contract': 'zed-hosted-native-rsa-v1'}),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'zed-tool-group',
          displayName: 'Zed Tool Group',
          members: const [
            LlmModelGroupMember(
              accountId: 'zed-tool-account',
              localModelId: 'zed-tool-model',
              upstreamModelId: 'claude-tool-model',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        streamBody: Stream<List<int>>.value(utf8.encode('data: [DONE]\n\n')),
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'zed-tool-group',
        localModelId: 'zed-tool-model',
        endpointType: 'openai',
      );

      await for (final _ in provider.chatStream(
        const [
          {'role': 'user', 'content': 'look this up'},
        ],
        tools: const [
          {
            'name': 'lookup',
            'description': 'Look up a value.',
            'input_schema': {'type': 'object'},
          },
        ],
      )) {}
      expect(connector.requestedAccountIds, ['zed-tool-account']);
      expect(connector.lastNativeFormat, 'anthropic');
      expect(connector.requestBody?['tools'], isA<List>());
    },
  );

  test('routes Devin accounts only through Devin Connect-RPC', () {
    expect(llmRoutedChatSupportedConnectorTypes('devin.connect_rpc'), {
      'devin',
    });
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.chat_completions'),
      isNot(contains('devin')),
    );
  });

  test('includes account-owned Cursor transport in default Chat selectors', () {
    expect(
      llmRoutedChatSupportedConnectorTypesForModelOverride(null),
      contains('cursor'),
    );
    expect(llmRoutedChatSupportedConnectorTypes('cursor.agent_connect_rpc'), {
      'cursor',
    });
  });

  test('routes Command Code models through each declared HTTP protocol', () {
    for (final protocol in const [
      'openai.chat_completions',
      'openai.responses',
      'anthropic.messages',
    ]) {
      expect(
        llmRoutedChatSupportedConnectorTypes(protocol),
        contains('command-code'),
        reason: protocol,
      );
    }
  });

  test('routes the Devin CLI account only through local ACP', () {
    expect(llmRoutedChatSupportedConnectorTypes('devin.acp'), {
      'devin-cli-agentic',
    });
    expect(
      llmRoutedChatSupportedConnectorTypes('devin.connect_rpc'),
      isNot(contains('devin-cli-agentic')),
    );
  });

  test('invokes a verified Devin OAuth model through routed Chat', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'devin-chat-account',
        connectorType: 'devin',
        authType: 'oauth',
        displayName: 'Devin',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'devin-chat-model',
            upstreamModelId: 'devin/swe-2',
            displayName: 'Devin SWE-2',
            capabilities: {'chat': true, 'streaming': true},
          ),
        ],
      ),
      secret: jsonEncode({
        'session_token': r'devin-session-token$fixture',
        'oauth_contract': 'devin-pkce-v1',
        'auth_kind': 'oauth',
        'user_id': 'devin-user',
        'plan': 'Team',
      }),
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'devin-chat-group',
        displayName: 'Devin group',
        members: const [
          LlmModelGroupMember(
            accountId: 'devin-chat-account',
            localModelId: 'devin-chat-model',
            upstreamModelId: 'devin/swe-2',
          ),
        ],
      ),
    );
    final connector = _FakeConnectorClient(
      accounts,
      responseBody: {
        'choices': [
          {
            'message': {'role': 'assistant', 'content': 'Devin reply'},
          },
        ],
      },
    );
    final runtime = LlmChatRoutingRuntime(
      accountService: accounts,
      routingService: LlmRoutingService(
        accountService: accounts,
        stateStore: LlmRoutingStateStore(preferences: preferences),
        concurrency: LlmConcurrencyReservations(),
      ),
      connectorClient: connector,
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(runtime),
      groupId: 'devin-chat-group',
      localModelId: 'devin-chat-model',
      endpointType: 'devin.connect_rpc',
      apiProtocol: 'devin.connect_rpc',
      conversationId: 'chat-conversation-1',
    );

    expect(
      await provider.chat(const [
        {'role': 'user', 'content': 'hello'},
      ]),
      'Devin reply',
    );
    expect(connector.requestedAccountIds, ['devin-chat-account']);
    expect(connector.requestedModelIds, ['devin/swe-2']);
    expect(connector.requestBody?['conversation_id'], 'chat-conversation-1');
    expect(connector.lastConversationId, 'chat-conversation-1');
    expect(connector.requestBody?['messages'], isNotEmpty);
  });

  test('selects Vertex accounts only for supported Gemini chat protocols', () {
    expect(
      llmRoutedChatSupportedConnectorTypes('google.gemini.generate_content'),
      contains('vertex'),
    );
    expect(
      llmRoutedChatSupportedConnectorTypes('google.gemini.interactions'),
      isNot(contains('vertex')),
      reason: 'Vertex Interactions is not Google Generative Language API',
    );
  });

  test(
    'routes Vertex service-account and API-key groups through Gemini chat',
    () async {
      for (final authType in ['service_account', 'api_key']) {
        final preferences = _MemoryPreferences();
        final accounts = LlmAccountConnectorService(
          preferences: preferences,
          credentialStore: _MemoryCredentialStore(),
        );
        final accountId = 'vertex-$authType';
        final modelId = 'vertex-model-$authType';
        final groupId = 'vertex-group-$authType';
        final credential = authType == 'service_account'
            ? jsonEncode({
                'service_account': kVertexTestServiceAccount,
                'access_token': 'vertex-access-token',
                'expires_at': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
              })
            : 'vertex-api-key';
        await accounts.saveAccount(
          LlmAccount(
            id: accountId,
            connectorType: 'vertex',
            authType: authType,
            displayName: 'Vertex $authType',
            status: LlmAccountStatus.ready,
            endpointConfig: const {
              'projectId': 'vertex-project',
              'location': 'us-central1',
            },
            models: [
              LlmUpstreamModel(
                id: modelId,
                upstreamModelId: 'gemini-2.5-flash',
                displayName: 'Gemini 2.5 Flash',
                capabilities: const {'chat': true, 'streaming': true},
              ),
            ],
          ),
          secret: credential,
        );
        await accounts.saveModelGroup(
          LlmModelGroup(
            id: groupId,
            displayName: 'Vertex $authType group',
            members: [
              LlmModelGroupMember(
                accountId: accountId,
                localModelId: modelId,
                upstreamModelId: 'gemini-2.5-flash',
              ),
            ],
          ),
        );
        final connector = _FakeConnectorClient(
          accounts,
          responseBody: {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'Vertex reply'},
                  ],
                },
              },
            ],
            'usageMetadata': {
              'promptTokenCount': 3,
              'candidatesTokenCount': 2,
              'totalTokenCount': 5,
            },
          },
        );
        final runtime = LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        );

        expect(
          await runtime.modelDiscovery.discoverGroupModels(
            groupId: groupId,
            localModelId: modelId,
            requiredCapabilities: const {'chat'},
          ),
          hasLength(1),
        );
        final provider = LlmRoutedChatProvider(
          runtime: Future.value(runtime),
          groupId: groupId,
          localModelId: modelId,
          endpointType: 'google.gemini.generate_content',
          apiProtocol: 'google.gemini.generate_content',
        );

        expect(
          await provider.chat(const [
            {'role': 'user', 'content': 'hello'},
          ]),
          'Vertex reply',
        );
        expect(connector.requestedAccountIds, [accountId]);
        expect(connector.requestedModelIds, ['gemini-2.5-flash']);
        expect(connector.requestBody, contains('contents'));
      }
    },
  );

  test('custom connectors remain eligible for Anthropic Messages bridge', () {
    expect(
      llmRoutedChatSupportedConnectorTypes('anthropic.messages'),
      contains('openai-compatibility'),
    );
    expect(
      llmRoutedChatSupportedConnectorTypes('anthropic.messages'),
      contains('bedrock'),
    );
  });

  test('Responses bridge excludes native chat-only connectors', () {
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.responses'),
      containsAll({
        'openai-compatibility',
        'openai-api',
        'xai',
        'meta',
        'muse-code',
      }),
    );
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.responses'),
      contains('moonshot'),
    );
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.chat_completions'),
      contains('xai'),
    );
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.chat_completions'),
      isNot(contains('meta')),
    );
  });
  test('UncloseAI is available only through OpenAI Chat Completions', () {
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.chat_completions'),
      contains('uncloseai'),
    );
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.responses'),
      isNot(contains('uncloseai')),
    );
    expect(
      llmRoutedChatSupportedConnectorTypes('anthropic.messages'),
      isNot(contains('uncloseai')),
    );
    expect(
      llmRoutedChatSupportedConnectorTypesForModelOverride(null),
      contains('uncloseai'),
    );
  });
  test(
    'routes an anonymous UncloseAI model through ChatAdapter protocol',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      const accountId = 'uncloseai-chat-account';
      const modelId = 'turboderp/Qwen3.8-27B-exl3';
      await accounts.saveAccount(
        LlmAccount(
          id: accountId,
          connectorType: 'uncloseai',
          authType: 'none',
          displayName: 'UncloseAI',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'uncloseai-chat-model',
              upstreamModelId: modelId,
              displayName: 'Qwen 3.8',
              capabilities: {
                'chat': true,
                'streaming': true,
                'contextLength': 65536,
                'supportedApiProtocols': ['openai.chat_completions'],
              },
            ),
          ],
        ),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'uncloseai-chat-group',
          displayName: 'UncloseAI',
          members: const [
            LlmModelGroupMember(
              accountId: accountId,
              localModelId: 'uncloseai-chat-model',
              upstreamModelId: modelId,
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBody: {
          'choices': [
            {
              'message': {'content': 'UncloseAI reply'},
            },
          ],
        },
      );
      final runtime = LlmChatRoutingRuntime(
        accountService: accounts,
        routingService: LlmRoutingService(
          accountService: accounts,
          stateStore: LlmRoutingStateStore(preferences: preferences),
          concurrency: LlmConcurrencyReservations(),
        ),
        connectorClient: connector,
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(runtime),
        groupId: 'uncloseai-chat-group',
        localModelId: 'uncloseai-chat-model',
        endpointType: 'openai',
        apiProtocol: 'openai.chat_completions',
      );

      expect(
        await provider.chat(const [
          {'role': 'user', 'content': 'hello'},
        ]),
        'UncloseAI reply',
      );
      expect(connector.requestedAccountIds, [accountId]);
      expect(connector.requestedModelIds, [modelId]);
      expect(connector.lastNativeFormat, isNull);
      expect(connector.requestBody?['model'], modelId);
    },
  );

  test(
    'Task Flow b.ai routing replays reasoning and marks cache misses',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      const accountId = 'bai-task-flow-account';
      const upstreamModelId = 'deepseek-reasoner';
      const localModelId = 'bai-task-flow-model';
      await accounts.saveAccount(
        LlmAccount(
          id: accountId,
          connectorType: 'openai-compatibility',
          authType: 'api_key',
          displayName: 'b.ai',
          status: LlmAccountStatus.ready,
          endpointConfig: findLlmOpenAiProviderPreset(
            'bai',
          )!
              .applyToEndpointConfig(const {}),
          models: const [
            LlmUpstreamModel(
              id: localModelId,
              upstreamModelId: upstreamModelId,
              displayName: 'DeepSeek Reasoner',
              capabilities: {
                'chat': true,
                'streaming': true,
                'reasoning': true,
              },
            ),
          ],
        ),
        secret: 'bai-test-key',
      );
      final group = LlmModelGroup(
        id: 'bai-task-flow-group',
        displayName: 'b.ai',
        members: const [
          LlmModelGroupMember(
            accountId: accountId,
            localModelId: localModelId,
            upstreamModelId: upstreamModelId,
          ),
        ],
      );
      await accounts.saveModelGroup(group);
      final groupConfig = buildLlmModelGroupProviderConfigs(
        accounts: [(await accounts.getAccount(accountId))!],
        groups: [group],
      ).single;
      final entries = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'task-flow-bai-group',
            type: 'llm',
            name: 'b.ai task-flow group',
            configs: [groupConfig],
          ),
        ],
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBodies: [
          {
            'choices': [
              {
                'message': {
                  'role': 'assistant',
                  'content': 'previous answer',
                  'reasoning_content': 'source-returned thought',
                },
              },
            ],
          },
          {
            'choices': [
              {
                'message': {'content': 'Task Flow reply'},
              },
            ],
          },
          {
            'choices': [
              {
                'message': {'content': 'cache-miss reply'},
              },
            ],
          },
          {
            'choices': [
              {
                'message': {'content': 'stored-reasoning reply'},
              },
            ],
          },
        ],
      );
      final adapter = ChatAdapter(
        routingRuntime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
      )..configure(entries);
      addTearDown(adapter.dispose);
      final model = groupConfig.models.single;
      final service = adapter.getOrCreateService(
        'task-flow-bai-conversation',
        entriesState: entries,
        modelReference: {'configId': groupConfig.id, 'modelId': model.id},
      );

      // ignore: invalid_use_of_visible_for_testing_member
      final provider = service!.provider!;
      expect(
        await provider.chat(const [
          {'role': 'user', 'content': 'question'},
        ]),
        'previous answer',
      );
      expect(
        await provider.chat(const [
          {'role': 'user', 'content': 'question'},
          {'role': 'assistant', 'content': 'previous answer'},
          {'role': 'user', 'content': 'continue'},
        ]),
        'Task Flow reply',
      );
      final messages = connector.requestBody!['messages'] as List;
      expect(
        (messages[1] as Map)['reasoning_content'],
        'source-returned thought',
      );
      expect(
        await provider.chat(const [
          {'role': 'user', 'content': 'question'},
          {'role': 'assistant', 'content': 'unmatched answer'},
          {'role': 'user', 'content': 'continue'},
        ]),
        'cache-miss reply',
      );
      final cacheMissMessages = connector.requestBody!['messages'] as List;
      expect((cacheMissMessages[1] as Map)['reasoning_content'], ' ');
      expect(
        await provider.chat(const [
          {'role': 'user', 'content': 'question'},
          {
            'role': 'assistant',
            'content': 'stored answer',
            'reasoning_content': 'stored source reasoning',
          },
          {'role': 'user', 'content': 'continue'},
        ]),
        'stored-reasoning reply',
      );
      final storedReasoningMessages =
          connector.requestBody!['messages'] as List;
      expect(
        (storedReasoningMessages[1] as Map)['reasoning_content'],
        'stored source reasoning',
      );
      expect(connector.requestedAccountIds, [
        accountId,
        accountId,
        accountId,
        accountId,
      ]);
      expect(connector.requestedModelIds, [
        upstreamModelId,
        upstreamModelId,
        upstreamModelId,
        upstreamModelId,
      ]);
    },
  );

  test('regional gateway streams GLM tool calls through Messages', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
        preferences: preferences, credentialStore: _MemoryCredentialStore());
    await accounts.saveAccount(
        LlmAccount(
            id: 'regional',
            connectorType: 'glm',
            authType: 'api_key',
            displayName: 'GLM',
            status: LlmAccountStatus.ready,
            models: const [
              LlmUpstreamModel(
                  id: 'local',
                  upstreamModelId: 'glm-5',
                  displayName: 'GLM',
                  capabilities: {
                    'streaming': true,
                    'tools': true,
                    'chat': true
                  })
            ]),
        secret: 'key');
    await accounts.saveModelGroup(
        LlmModelGroup(id: 'group', displayName: 'GLM', members: const [
      LlmModelGroupMember(
          accountId: 'regional',
          localModelId: 'local',
          upstreamModelId: 'glm-5')
    ]));
    final connector = _FakeConnectorClient(accounts,
        streamBody: Stream<List<int>>.value(utf8.encode(
            'data: {"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"call","name":"lookup","input":{}}}\n\n'
            'data: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{}"}}\n\n'
            'data: {"type":"content_block_stop","index":0}\n\n'
            'data: {"type":"message_delta","delta":{"stop_reason":"tool_use"}}\n\n'
            'data: {"type":"message_stop"}\n\n')));
    final provider = LlmRoutedChatProvider(
        runtime: Future.value(LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
                accountService: accounts,
                stateStore: LlmRoutingStateStore(preferences: preferences),
                concurrency: LlmConcurrencyReservations()),
            connectorClient: connector)),
        groupId: 'group',
        localModelId: 'local',
        endpointType: 'openai',
        apiProtocolOverride: 'anthropic.messages');
    final events = await provider.chatStream(const [
      {'role': 'user', 'content': 'lookup'}
    ], tools: const [
      {
        'type': 'function',
        'function': {
          'name': 'lookup',
          'parameters': {'type': 'object'}
        }
      }
    ]).toList();
    expect(connector.lastNativeFormat, 'anthropic');
    expect(connector.requestBody?['model'], 'glm-5');
    expect((connector.requestBody?['tools'] as List).single['name'], 'lookup');
    expect(events.expand((event) => event.toolCalls ?? []).first['id'], 'call');
  });

  test('Qwen Cloud account IDs route only through documented formats', () {
    const qwenAccounts = {'qwen-cloud', 'qwen-cloud-token-plan'};
    for (final protocol in [
      'openai.chat_completions',
      'openai.responses',
      'anthropic.messages',
    ]) {
      expect(
        llmRoutedChatSupportedConnectorTypes(protocol),
        containsAll(qwenAccounts),
        reason: protocol,
      );
    }
    for (final connector in ['glm-cn', 'minimax-cn']) {
      expect(
        llmRoutedChatSupportedConnectorTypes('openai.chat_completions'),
        contains(connector),
      );
      expect(
        llmRoutedChatSupportedConnectorTypes('openai.responses'),
        contains(connector),
      );
    }
  });

  test('Codex OAuth is routable only through the Responses protocol', () {
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.responses'),
      contains('codex'),
    );
    expect(
      llmRoutedChatSupportedConnectorTypes('openai.chat_completions'),
      isNot(contains('codex')),
    );
  });

  test('invokes a Codex OAuth model-group member through Responses', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'codex-route-account',
        connectorType: 'codex',
        authType: 'oauth',
        displayName: 'Codex',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'codex-route-model',
            upstreamModelId: 'gpt-5-codex',
            displayName: 'GPT-5 Codex',
          ),
        ],
      ),
      secret: jsonEncode({'access_token': 'codex-route-token'}),
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'codex-route-group',
        displayName: 'Codex group',
        members: const [
          LlmModelGroupMember(
            accountId: 'codex-route-account',
            localModelId: 'codex-route-model',
            upstreamModelId: 'gpt-5-codex',
          ),
        ],
      ),
    );
    final connector = _FakeConnectorClient(
      accounts,
      responseBody: {
        'output_text': 'Codex reply',
        'output': [
          {
            'type': 'message',
            'role': 'assistant',
            'content': [
              {'type': 'output_text', 'text': 'Codex reply'},
            ],
          },
        ],
      },
    );
    final runtime = LlmChatRoutingRuntime(
      accountService: accounts,
      routingService: LlmRoutingService(
        accountService: accounts,
        stateStore: LlmRoutingStateStore(preferences: preferences),
        concurrency: LlmConcurrencyReservations(),
      ),
      connectorClient: connector,
    );
    expect(
      await runtime.modelDiscovery.discoverGroupModels(
        groupId: 'codex-route-group',
        localModelId: 'codex-route-model',
        requiredCapabilities: const {'chat'},
      ),
      hasLength(1),
    );
    expect(
      await runtime.modelDiscovery.discoverGroupModels(
        groupId: 'codex-route-group',
        localModelId: 'codex-route-model',
        requiredCapabilities: const {'vision'},
      ),
      isEmpty,
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(runtime),
      groupId: 'codex-route-group',
      localModelId: 'codex-route-model',
      endpointType: 'openai',
      apiProtocol: 'openai.responses',
    );

    expect(
      await provider.chat(const [
        {'role': 'user', 'content': 'hello'},
      ]),
      'Codex reply',
    );
    expect(connector.requestedAccountIds, ['codex-route-account']);
    expect(connector.requestedModelIds, ['gpt-5-codex']);
    expect(connector.lastNativeFormat, 'responses');
  });

  test('ChatGPT plan route checks completion before DONE', () async {
    for (final completed in [false, true]) {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'siwc-done-account',
          connectorType: 'codex',
          authType: 'oauth',
          displayName: 'ChatGPT',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'siwc-done-model',
              upstreamModelId: 'gpt-5-codex',
              displayName: 'Codex',
              capabilities: {'chat': true, 'streaming': true},
            ),
          ],
        ),
        secret: jsonEncode({'access_token': 'test-token'}),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'siwc-done-group',
          displayName: 'ChatGPT group',
          members: const [
            LlmModelGroupMember(
              accountId: 'siwc-done-account',
              localModelId: 'siwc-done-model',
              upstreamModelId: 'gpt-5-codex',
            ),
          ],
        ),
      );
      final adapter = _SseAdapter([
        'data: {"type":"response.output_text.delta","delta":"partial"}\n\n',
        if (completed)
          'data: {"type":"response.completed","response":{"status":"completed"}}\n\n',
        'data: [DONE]\n\n',
      ]);
      final dio = Dio()..httpClientAdapter = adapter;
      final runtime = LlmChatRoutingRuntime(
        accountService: accounts,
        routingService: LlmRoutingService(
          accountService: accounts,
          stateStore: LlmRoutingStateStore(preferences: preferences),
          concurrency: LlmConcurrencyReservations(),
        ),
        connectorClient:
            LlmConnectorHttpClient(accountService: accounts, dio: dio),
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(runtime),
        groupId: 'siwc-done-group',
        localModelId: 'siwc-done-model',
        endpointType: 'openai',
        apiProtocol: 'openai.responses',
      );
      final response = provider.chatStream(const [
        {'role': 'user', 'content': 'hello'},
      ]).toList();
      if (completed) {
        final events = await response;
        expect(events.map((event) => event.text).join(), 'partial');
      } else {
        await expectLater(response, throwsA(anything));
      }
      expect(adapter.requestCount, 1);
      expect(adapter.lastRequest?.data['stream'], isTrue);
      expect(adapter.lastRequest?.data['store'], isFalse);
    }
  });

  test(
    'invokes xAI and Meta API keys plus Muse OAuth through Responses',
    () async {
      for (final connectorType in ['xai', 'meta', 'muse-code']) {
        final preferences = _MemoryPreferences();
        final accounts = LlmAccountConnectorService(
          preferences: preferences,
          credentialStore: _MemoryCredentialStore(),
        );
        final accountId = '$connectorType-api-key';
        final localModelId = '$connectorType-model';
        final upstreamModelId = connectorType == 'muse-code'
            ? 'muse-spark-1.3'
            : '$connectorType-upstream-model';
        await accounts.saveAccount(
          LlmAccount(
            id: accountId,
            connectorType: connectorType,
            authType: connectorType == 'muse-code' ? 'oauth' : 'api_key',
            displayName: connectorType,
            status: LlmAccountStatus.ready,
            models: [
              LlmUpstreamModel(
                id: localModelId,
                upstreamModelId: upstreamModelId,
                displayName: upstreamModelId,
                capabilities: const {'chat': true, 'streaming': true},
              ),
              LlmUpstreamModel(
                id: '$connectorType-embedding',
                upstreamModelId: '$connectorType-nonchat-model',
                displayName: '$connectorType embeddings',
                capabilities: const {
                  'supportedGenerationMethods': ['embedContent'],
                },
              ),
              LlmUpstreamModel(
                id: '$connectorType-unlabeled-embedding',
                upstreamModelId: 'text-embedding-3-large',
                displayName: '$connectorType embeddings',
              ),
              LlmUpstreamModel(
                id: '$connectorType-unlabeled-image-generation',
                upstreamModelId: 'grok-2-image-1212',
                displayName: '$connectorType image generation',
              ),
              LlmUpstreamModel(
                id: '$connectorType-chat-disabled',
                upstreamModelId: '$connectorType-chat-disabled-model',
                displayName: '$connectorType non-chat model',
                capabilities: const {'chat': false},
              ),
            ],
          ),
          secret: connectorType == 'muse-code'
              ? jsonEncode({
                  'access_token': 'muse-minted-key',
                  'api_key': 'muse-minted-key',
                  'dca_token': 'dca:muse-device-token',
                })
              : '$connectorType-api-key-secret',
        );
        final groupId = '$connectorType-responses-group';
        final modelGroup = LlmModelGroup(
          id: groupId,
          displayName: '$connectorType group',
          members: [
            LlmModelGroupMember(
              accountId: accountId,
              localModelId: localModelId,
              upstreamModelId: upstreamModelId,
            ),
            LlmModelGroupMember(
              accountId: accountId,
              localModelId: '$connectorType-embedding',
              upstreamModelId: '$connectorType-nonchat-model',
            ),
            LlmModelGroupMember(
              accountId: accountId,
              localModelId: '$connectorType-unlabeled-embedding',
              upstreamModelId: 'text-embedding-3-large',
            ),
            LlmModelGroupMember(
              accountId: accountId,
              localModelId: '$connectorType-unlabeled-image-generation',
              upstreamModelId: 'grok-2-image-1212',
            ),
            LlmModelGroupMember(
              accountId: accountId,
              localModelId: '$connectorType-chat-disabled',
              upstreamModelId: '$connectorType-chat-disabled-model',
            ),
          ],
        );
        await accounts.saveModelGroup(modelGroup);
        final connector = _FakeConnectorClient(
          accounts,
          responseBody: {
            'output_text': '$connectorType reply',
            'output': [
              {
                'type': 'message',
                'role': 'assistant',
                'content': [
                  {'type': 'output_text', 'text': '$connectorType reply'},
                ],
              },
            ],
            'usage': {'input_tokens': 5, 'output_tokens': 2},
          },
        );
        final runtime = LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        );
        expect(
          await runtime.modelDiscovery.discoverGroupModels(
            groupId: groupId,
            localModelId: localModelId,
            requiredCapabilities: const {'chat'},
          ),
          hasLength(1),
          reason: connectorType,
        );
        expect(
          await runtime.modelDiscovery.discoverGroupModels(
            groupId: groupId,
            localModelId: '$connectorType-embedding',
            requiredCapabilities: const {'chat'},
          ),
          isEmpty,
          reason: 'embedding-only models cannot be selected for chat',
        );
        expect(
          await runtime.modelDiscovery.discoverGroupModels(
            groupId: groupId,
            localModelId: '$connectorType-unlabeled-embedding',
            requiredCapabilities: const {'chat'},
          ),
          isEmpty,
          reason: 'known embedding model IDs are not conversational models',
        );
        expect(
          await runtime.modelDiscovery.discoverGroupModels(
            groupId: groupId,
            localModelId: '$connectorType-unlabeled-image-generation',
            requiredCapabilities: const {'chat'},
          ),
          isEmpty,
          reason: 'image generation model IDs are not conversational models',
        );
        expect(
          await runtime.modelDiscovery.discoverGroupModels(
            groupId: groupId,
            localModelId: '$connectorType-chat-disabled',
            requiredCapabilities: const {'chat'},
          ),
          isEmpty,
          reason: 'explicit chat-disabled metadata must be honored',
        );
        expect(
          await runtime.modelDiscovery.discoverGroupModels(
            groupId: groupId,
            localModelId: localModelId,
            requiredCapabilities: const {'vision'},
          ),
          isEmpty,
          reason: 'unadvertised multimodal capabilities remain unavailable',
        );
        final embeddingProvider = LlmRoutedChatProvider(
          runtime: Future.value(runtime),
          groupId: groupId,
          localModelId: '$connectorType-embedding',
          endpointType: 'openai',
          apiProtocol: 'openai.responses',
        );
        await expectLater(
          embeddingProvider.chat(const [
            {'role': 'user', 'content': 'hello'},
          ]),
          throwsA(isA<AiGatewayRoutingException>()),
        );
        final unlabeledEmbeddingProvider = LlmRoutedChatProvider(
          runtime: Future.value(runtime),
          groupId: groupId,
          localModelId: '$connectorType-unlabeled-embedding',
          endpointType: 'openai',
          apiProtocol: 'openai.responses',
        );
        await expectLater(
          unlabeledEmbeddingProvider.chat(const [
            {'role': 'user', 'content': 'hello'},
          ]),
          throwsA(isA<AiGatewayRoutingException>()),
        );
        final imageGenerationProvider = LlmRoutedChatProvider(
          runtime: Future.value(runtime),
          groupId: groupId,
          localModelId: '$connectorType-unlabeled-image-generation',
          endpointType: 'openai',
          apiProtocol: 'openai.responses',
        );
        await expectLater(
          imageGenerationProvider.chat(const [
            {'role': 'user', 'content': 'hello'},
          ]),
          throwsA(isA<AiGatewayRoutingException>()),
        );
        final chatDisabledProvider = LlmRoutedChatProvider(
          runtime: Future.value(runtime),
          groupId: groupId,
          localModelId: '$connectorType-chat-disabled',
          endpointType: 'openai',
          apiProtocol: 'openai.responses',
        );
        await expectLater(
          chatDisabledProvider.chat(const [
            {'role': 'user', 'content': 'hello'},
          ]),
          throwsA(isA<AiGatewayRoutingException>()),
        );
        expect(connector.requestedAccountIds, isEmpty);
        final provider = LlmRoutedChatProvider(
          runtime: Future.value(runtime),
          groupId: groupId,
          localModelId: localModelId,
          endpointType: 'openai',
          apiProtocol: 'openai.responses',
        );

        expect(
          await provider.chat(const [
            {'role': 'user', 'content': 'hello'},
          ]),
          '$connectorType reply',
          reason: connectorType,
        );
        expect(connector.requestedAccountIds, [accountId]);
        expect(connector.requestedModelIds, [upstreamModelId]);
        expect(connector.lastNativeFormat, 'responses');
        expect(connector.requestBody?['model'], upstreamModelId);

        final groupConfig = buildLlmModelGroupProviderConfigs(
          accounts: [(await accounts.getAccount(accountId))!],
          groups: [modelGroup],
        ).single;
        expect(
          groupConfig.models.map((model) => model.id),
          isNot(contains('$connectorType-embedding')),
        );
        expect(
          groupConfig.models.map((model) => model.id),
          isNot(contains('$connectorType-unlabeled-embedding')),
        );
        expect(
          groupConfig.models.map((model) => model.id),
          isNot(contains('$connectorType-unlabeled-image-generation')),
        );
        expect(
          groupConfig.models.map((model) => model.id),
          isNot(contains('$connectorType-chat-disabled')),
        );
        final modelConfig = groupConfig.models.firstWhere(
          (model) => model.id == localModelId,
        );
        final providerEntries = ProviderEntriesState(
          entries: [
            ProviderEntry(
              id: 'task-flow-group',
              type: 'llm',
              name: 'Task Flow group',
              configs: [groupConfig],
            ),
          ],
        );
        final taskFlowConnector = _FakeConnectorClient(
          accounts,
          responseBody: {
            'output': [
              {
                'type': 'message',
                'role': 'assistant',
                'content': [
                  {'type': 'output_text', 'text': 'Task Flow reply'},
                ],
              },
            ],
          },
        );
        final taskFlowAdapter = ChatAdapter(
          routingRuntime: Future.value(
            LlmChatRoutingRuntime(
              accountService: accounts,
              routingService: LlmRoutingService(
                accountService: accounts,
                stateStore: LlmRoutingStateStore(preferences: preferences),
                concurrency: LlmConcurrencyReservations(),
              ),
              connectorClient: taskFlowConnector,
            ),
          ),
        )..configure(providerEntries);
        addTearDown(taskFlowAdapter.dispose);
        final taskFlowService = taskFlowAdapter.getOrCreateService(
          'flow-captured-model',
          entriesState: providerEntries,
          modelReference: {
            'configId': groupConfig.id,
            'modelId': modelConfig.id,
          },
        );
        // Task Flow must preserve its routed provider when resolving the CLI.
        // ignore: invalid_use_of_visible_for_testing_member
        expect(taskFlowService?.provider, isA<LlmRoutedChatProvider>());
        expect(
          // ignore: invalid_use_of_visible_for_testing_member
          await taskFlowService!.provider!.chat(const [
            {'role': 'user', 'content': 'Task Flow prompt'},
          ]),
          'Task Flow reply',
        );
        expect(taskFlowConnector.requestedAccountIds, [accountId]);
        expect(taskFlowConnector.requestedModelIds, [upstreamModelId]);
        expect(taskFlowConnector.lastNativeFormat, 'responses');

        final streamConnector = _FakeConnectorClient(
          accounts,
          streamBody: Stream<List<int>>.value(
            utf8.encode(
              'data: {"type":"response.output_text.delta","delta":"stream "}\n\n'
              'data: {"type":"response.output_text.delta","delta":"reply"}\n\n'
              'data: {"type":"response.completed","response":{"usage":{"input_tokens":1,"output_tokens":2,"total_tokens":3}}}\n\n',
            ),
          ),
        );
        final streamProvider = LlmRoutedChatProvider(
          runtime: Future.value(
            LlmChatRoutingRuntime(
              accountService: accounts,
              routingService: LlmRoutingService(
                accountService: accounts,
                stateStore: LlmRoutingStateStore(preferences: preferences),
                concurrency: LlmConcurrencyReservations(),
              ),
              connectorClient: streamConnector,
            ),
          ),
          groupId: groupId,
          localModelId: localModelId,
          endpointType: 'openai',
          apiProtocol: 'openai.responses',
        );
        final streamedEvents = await streamProvider.chatStream(const [
          {'role': 'user', 'content': 'hello'},
        ]).toList();
        expect(
          streamedEvents.map((event) => event.text).join(),
          'stream reply',
          reason: connectorType,
        );
        expect(streamConnector.lastNativeFormat, 'responses');
        expect(streamConnector.requestBody?['stream'], isTrue);
      }
    },
  );

  test(
    'uses the selected routed account protocol when no model override exists',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      for (final (id, protocol) in [
        ('chat-account', 'openai.chat_completions'),
        ('responses-account', 'anthropic.messages'),
      ]) {
        await accounts.saveAccount(
          LlmAccount(
            id: id,
            connectorType: 'openai-compatibility',
            authType: 'api_key',
            displayName: id,
            status: LlmAccountStatus.ready,
            endpointConfig: {
              'apiProtocol': protocol,
              'baseUrl': 'https://provider.example.test/v1',
            },
            models: const [
              LlmUpstreamModel(
                id: 'local-model',
                upstreamModelId: 'gpt-routed',
                displayName: 'Routed model',
              ),
            ],
          ),
          secret: 'test-api-key',
        );
      }
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'protocol-routing-group',
          displayName: 'Protocol routing group',
          members: const [
            LlmModelGroupMember(
              accountId: 'chat-account',
              localModelId: 'local-model',
              upstreamModelId: 'gpt-routed',
            ),
            LlmModelGroupMember(
              accountId: 'responses-account',
              localModelId: 'local-model',
              upstreamModelId: 'gpt-routed',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBody: {
          'content': [
            {'type': 'text', 'text': 'ok'},
          ],
        },
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'protocol-routing-group',
        localModelId: 'local-model',
        endpointType: 'openai',
        apiProtocol: 'openai.chat_completions',
        selectedAccountId: 'responses-account',
      );

      expect(
        await provider.chat(const [
          {'role': 'user', 'content': 'hello'},
        ]),
        'ok',
      );
      expect(connector.requestedAccountIds, ['responses-account']);
      expect(connector.lastNativeFormat, 'anthropic');
      expect(connector.requestBody, contains('max_tokens'));
    },
  );

  test('non-streaming image output is stored and exposed to callers', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'image-output-account',
        connectorType: 'openai-api',
        authType: 'api_key',
        displayName: 'Image output',
        status: LlmAccountStatus.ready,
        endpointConfig: const {'chatProtocol': 'openai.responses'},
        models: const [
          LlmUpstreamModel(
            id: 'image-output-model',
            upstreamModelId: 'image-upstream',
            displayName: 'Image model',
            capabilities: {'vision': true},
          ),
        ],
      ),
      secret: 'test-api-key',
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'image-output-group',
        displayName: 'Image output',
        members: const [
          LlmModelGroupMember(
            accountId: 'image-output-account',
            localModelId: 'image-output-model',
            upstreamModelId: 'image-upstream',
          ),
        ],
      ),
    );
    final imageBytes = Uint8List.fromList([1, 2, 3]);
    final saved = <Uint8List>[];
    final connector = _FakeConnectorClient(
      accounts,
      responseBody: {
        'output': [
          {
            'type': 'image_generation_call',
            'id': 'image-1',
            'result': base64Encode(imageBytes),
            'mime_type': 'image/png',
          },
        ],
      },
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'image-output-group',
      localModelId: 'image-output-model',
      endpointType: 'openai',
      saveMediaFile: (fileName, payload, {stableId}) async {
        saved.add(payload);
        return 'attachments/$fileName';
      },
    );

    final text = await provider.chat(const [
      {'role': 'user', 'content': 'draw a blue circle'},
    ]);

    expect(text, isEmpty);
    expect(saved, [imageBytes]);
    expect(provider.lastMediaAttachments, hasLength(1));
    expect(provider.lastMediaAttachments.single.fileType, 'image');
    expect(provider.lastMediaAttachments.single.mimeType, 'image/png');
    expect(
      provider.lastMediaAttachments.single.storagePath,
      'attachments/image.png',
    );
  });

  test(
    'streamed audio output is stored and emitted as a media attachment',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'audio-output-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Audio output',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'audio-output-model',
              upstreamModelId: 'audio-upstream',
              displayName: 'Audio model',
            ),
          ],
        ),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'audio-output-group',
          displayName: 'Audio output',
          members: [
            LlmModelGroupMember(
              accountId: 'audio-output-account',
              localModelId: 'audio-output-model',
              upstreamModelId: 'audio-upstream',
            ),
          ],
        ),
      );
      final bytes = Uint8List.fromList([1, 3, 5, 7]);
      final parameterizedImageBytes = Uint8List.fromList([8, 9, 10]);
      final savedMedia = <Uint8List>[];
      final frame = jsonEncode({
        'choices': [
          {
            'index': 0,
            'delta': {
              'audio': {'data': base64Encode(bytes), 'format': 'mp3'},
            },
          },
          {
            'index': 1,
            'delta': {
              'audio': {
                'data': base64Encode(Uint8List.fromList([20, 21])),
                'format': 'mp3',
              },
            },
          },
        ],
      });
      final imageFrame = jsonEncode({
        'type': 'image_generation_call',
        'result': base64Encode(Uint8List.fromList([2, 4, 6])),
        'mime_type': 'image/png',
        'revised_prompt': 'A small blue circle',
      });
      final parameterizedImageFrame = jsonEncode({
        'image_url': {
          'url':
              'data:image/png;charset=utf-8;base64,${base64Encode(parameterizedImageBytes)}',
        },
      });
      final textBeforeImageFrame = jsonEncode({
        'choices': [
          {
            'delta': {'content': 'before image'},
          },
        ],
      });
      final textBeforeAudioFrame = jsonEncode({
        'choices': [
          {
            'delta': {'content': 'before audio'},
          },
        ],
      });
      final textAfterAudioFrame = jsonEncode({
        'choices': [
          {
            'delta': {'content': 'after audio'},
          },
        ],
      });
      final textAfterImageFrame = jsonEncode({
        'choices': [
          {
            'delta': {'content': 'after image'},
          },
        ],
      });
      final secondAudioFrame = jsonEncode({
        'choices': [
          {
            'index': 0,
            'delta': {
              'audio': {
                'data': base64Encode(Uint8List.fromList([5, 6])),
              },
            },
          },
          {
            'index': 1,
            'delta': {
              'audio': {
                'data': base64Encode(Uint8List.fromList([22])),
                'format': 'mp3',
              },
            },
          },
        ],
      });
      final connector = _FakeConnectorClient(
        accounts,
        streamBody: Stream<List<int>>.fromIterable([
          utf8.encode('data: $textBeforeAudioFrame\n\n'),
          utf8.encode('data: $frame\n\n'),
          utf8.encode('data: $textAfterAudioFrame\n\n'),
          utf8.encode('data: $textBeforeImageFrame\n\n'),
          utf8.encode('data: $imageFrame\n\n'),
          utf8.encode('data: $textAfterImageFrame\n\n'),
          utf8.encode('data: $parameterizedImageFrame\n\n'),
          utf8.encode('data: $secondAudioFrame\n\n'),
          utf8.encode('data: [DONE]\n\n'),
        ]),
      );
      final runtime = LlmChatRoutingRuntime(
        accountService: accounts,
        routingService: LlmRoutingService(
          accountService: accounts,
          stateStore: LlmRoutingStateStore(preferences: preferences),
          concurrency: LlmConcurrencyReservations(),
        ),
        connectorClient: connector,
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(runtime),
        groupId: 'audio-output-group',
        localModelId: 'audio-output-model',
        endpointType: 'openai',
        saveMediaFile: (fileName, payload, {stableId}) async {
          savedMedia.add(payload);
          return 'attachments/$fileName';
        },
      );

      final events = await provider.chatStream(const [
        {'role': 'user', 'content': 'make audio'},
      ]).toList();
      final attachments =
          events.expand((event) => event.mediaAttachments ?? const []).toList();

      final beforeImageIndex = events.indexWhere(
        (event) => event.text == 'before image',
      );
      final mediaIndex = events.indexWhere(
        (event) => event.mediaAttachments?.isNotEmpty == true,
      );
      final afterImageIndex = events.indexWhere(
        (event) => event.text == 'after image',
      );
      expect(beforeImageIndex, lessThan(mediaIndex));
      expect(mediaIndex, lessThan(afterImageIndex));
      final beforeAudio = events.firstWhere(
        (event) => event.text == 'before audio',
      );
      final afterAudio = events.firstWhere(
        (event) => event.text == 'after audio',
      );
      final audioEvent = events.firstWhere(
        (event) =>
            event.mediaAttachments?.any((item) => item.fileType == 'audio') ==
            true,
      );
      expect(beforeAudio.contentOrder, lessThan(audioEvent.contentOrder!));
      expect(audioEvent.contentOrder, lessThan(afterAudio.contentOrder!));

      final attachment = attachments.firstWhere(
        (item) => item.fileType == 'audio',
      );
      expect(attachment.fileType, 'audio');
      expect(attachment.mimeType, 'audio/mpeg');
      expect(attachment.storagePath, 'attachments/audio.mp3');
      expect(
        savedMedia.map(base64Encode),
        unorderedEquals([
          base64Encode(Uint8List.fromList([1, 3, 5, 7, 5, 6])),
          base64Encode(Uint8List.fromList([20, 21, 22])),
          base64Encode(Uint8List.fromList([2, 4, 6])),
          base64Encode(parameterizedImageBytes),
        ]),
      );
      expect(attachments, hasLength(4));
      expect(attachments.map((attachment) => attachment.fileType), [
        'image',
        'image',
        'audio',
        'audio',
      ]);
      expect(attachments.map((attachment) => attachment.mimeType), [
        'image/png',
        'image/png',
        'audio/mpeg',
        'audio/mpeg',
      ]);
      expect(
        attachments[2].extraFields['stroom.mediaSource']['metadata']
            ['choiceIndex'],
        0,
      );
      expect(
        attachments[3].extraFields['stroom.mediaSource']['metadata']
            ['choiceIndex'],
        1,
      );
      expect(
        attachments[0].extraFields['stroom.mediaSource']['metadata']
            ['revised_prompt'],
        'A small blue circle',
      );
    },
  );

  test('Responses partial audio is persisted when the stream errors', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'responses-audio-account',
        connectorType: 'openai-api',
        authType: 'api_key',
        displayName: 'Responses audio',
        status: LlmAccountStatus.ready,
        endpointConfig: const {'chatProtocol': 'openai.responses'},
        models: const [
          LlmUpstreamModel(
            id: 'responses-audio-model',
            upstreamModelId: 'gpt-4o-audio',
            displayName: 'Responses audio model',
          ),
        ],
      ),
      secret: 'responses-audio-key',
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'responses-audio-group',
        displayName: 'Responses audio group',
        members: const [
          LlmModelGroupMember(
            accountId: 'responses-audio-account',
            localModelId: 'responses-audio-model',
            upstreamModelId: 'gpt-4o-audio',
          ),
        ],
      ),
    );
    final bytes = Uint8List.fromList([9, 8, 7]);
    final secondAudioBytes = Uint8List.fromList([6, 5, 4]);
    final imageBytes = Uint8List.fromList([4, 5, 6]);
    final partialImageBytes = Uint8List.fromList([1, 2, 3]);
    final partialImage = jsonEncode({
      'type': 'response.image_generation_call.partial_image',
      'item_id': 'image-generation-1',
      'output_index': 0,
      'partial_image_index': 0,
      'partial_image_b64': base64Encode(partialImageBytes),
    });
    final imageItem = {
      'id': 'image-generation-1',
      'type': 'image_generation_call',
      'result': base64Encode(imageBytes),
      'mime_type': 'image/png',
    };
    final imageItemDone = jsonEncode({
      'type': 'response.output_item.done',
      'item': imageItem,
    });
    final responseCompleted = jsonEncode({
      'type': 'response.completed',
      'response': {
        'output': [imageItem],
      },
    });
    final frame = jsonEncode({
      'type': 'response.output_audio.delta',
      'item_id': 'audio-item-1',
      'output_index': 1,
      'content_index': 0,
      'delta': base64Encode(bytes),
      'format': 'wav',
    });
    final secondAudioFrame = jsonEncode({
      'type': 'response.output_audio.delta',
      'item_id': 'audio-item-2',
      'output_index': 2,
      'content_index': 0,
      'delta': base64Encode(secondAudioBytes),
      'format': 'mp3',
    });
    final connector = _FakeConnectorClient(
      accounts,
      streamBody: Stream<List<int>>.multi((controller) {
        controller.add(utf8.encode('data: $partialImage\n\n'));
        controller.add(utf8.encode('data: $imageItemDone\n\n'));
        controller.add(utf8.encode('data: $responseCompleted\n\n'));
        controller.add(utf8.encode('data: $frame\n\n'));
        controller.add(utf8.encode('data: $secondAudioFrame\n\n'));
        controller.addError(StateError('stream failed'));
        controller.close();
      }),
    );
    final runtime = LlmChatRoutingRuntime(
      accountService: accounts,
      routingService: LlmRoutingService(
        accountService: accounts,
        stateStore: LlmRoutingStateStore(preferences: preferences),
        concurrency: LlmConcurrencyReservations(),
      ),
      connectorClient: connector,
    );
    final savedMedia = <String, List<Uint8List>>{};
    var audioSaveAttempts = 0;
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(runtime),
      groupId: 'responses-audio-group',
      localModelId: 'responses-audio-model',
      endpointType: 'openai',
      saveMediaFile: (fileName, payload, {stableId}) async {
        if (fileName == 'audio.wav' && audioSaveAttempts++ == 0) {
          throw StateError('temporary media storage error');
        }
        savedMedia.putIfAbsent(fileName, () => []).add(payload);
        return 'attachments/$fileName';
      },
    );

    final receivedEvents = <dynamic>[];
    try {
      await for (final event in provider.chatStream(const [
        {'role': 'user', 'content': 'make audio'},
      ])) {
        receivedEvents.add(event);
      }
    } catch (_) {
      // The test expects the provider to preserve usable audio before the error.
    }

    final attachments = receivedEvents
        .expand((event) => event.mediaAttachments ?? const [])
        .toList();
    expect(attachments, hasLength(4));
    expect(attachments.map((attachment) => attachment.fileType), [
      'image',
      'image',
      'audio',
      'audio',
    ]);
    expect(attachments.map((attachment) => attachment.mimeType), [
      'image/png',
      'image/png',
      'audio/wav',
      'audio/mpeg',
    ]);
    expect(
      savedMedia['image.png']!.map(base64Encode),
      containsAll([base64Encode(partialImageBytes), base64Encode(imageBytes)]),
    );
    expect(savedMedia['audio.wav']!.single, bytes);
    expect(savedMedia['audio.mp3']!.single, secondAudioBytes);
    expect(
      attachments[2].extraFields['stroom.mediaSource']['metadata']['item_id'],
      'audio-item-1',
    );
    expect(
      attachments[3].extraFields['stroom.mediaSource']['metadata']['item_id'],
      'audio-item-2',
    );
    expect(
      attachments.first.extraFields['stroom.mediaSource']['metadata']
          ['partial_image_index'],
      0,
    );
    expect(audioSaveAttempts, 2);
  });

  test('routing reports when no candidate supports requested modalities', () {
    final error = AiGatewayRoutingException([
      const AiGatewayRouteDecision(
        subjectId: 'account-model',
        reason: 'capability_mismatch',
      ),
    ]);

    expect(error.toString(), contains('support the capabilities required'));
  });

  test('output modality options route to capable members', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    for (final (accountId, supportsAudio) in [
      ('output-text-account', false),
      ('output-audio-account', true),
    ]) {
      await accounts.saveAccount(
        LlmAccount(
          id: accountId,
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: accountId,
          status: LlmAccountStatus.ready,
          models: [
            LlmUpstreamModel(
              id: '$accountId-model',
              upstreamModelId: '$accountId-upstream',
              displayName: accountId,
              capabilities: {'audio': supportsAudio},
            ),
          ],
        ),
      );
    }
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'output-audio-group',
        displayName: 'Output audio routing',
        members: const [
          LlmModelGroupMember(
            accountId: 'output-text-account',
            localModelId: 'output-audio-model',
            upstreamModelId: 'output-text-account-upstream',
          ),
          LlmModelGroupMember(
            accountId: 'output-audio-account',
            localModelId: 'output-audio-model',
            upstreamModelId: 'output-audio-account-upstream',
          ),
        ],
      ),
    );
    final connector = _FakeConnectorClient(accounts);
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'output-audio-group',
      localModelId: 'output-audio-model',
      endpointType: 'openai',
    );

    await provider.chat(
      const [
        {'role': 'user', 'content': 'speak the answer'},
      ],
      extraParams: const {
        'modalities': ['audio'],
      },
    );

    expect(connector.requestedAccountIds, ['output-audio-account']);
  });

  for (final (
        connectorType,
        endpointType,
        upstreamModelId,
        expectedRequestField,
        expectedResponse,
        endpointConfig,
      ) in [
    (
      'openai-compatibility',
      'openai',
      'gpt-routed',
      'messages',
      {
        'choices': [
          {
            'message': {'content': 'ok'},
          },
        ],
      },
      const <String, dynamic>{},
    ),
    (
      'claude',
      'anthropic',
      'claude-routed',
      'messages',
      {
        'content': [
          {'type': 'text', 'text': 'ok'},
        ],
      },
      const <String, dynamic>{},
    ),
    (
      'gemini',
      'google.gemini.generate_content',
      'gemini-routed',
      'contents',
      {
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': 'private reasoning', 'thought': true},
                {'text': 'ok'},
              ],
            },
          },
        ],
      },
      const <String, dynamic>{},
    ),
    (
      'gemini-interactions',
      'google.gemini.interactions',
      'interaction-routed',
      'input',
      {
        'outputs': [
          {
            'type': 'model_output',
            'content': [
              {'type': 'text', 'text': 'ok'},
            ],
          },
        ],
      },
      const <String, dynamic>{},
    ),
    (
      'ollama',
      'ollama.chat',
      'llama-routed',
      'messages',
      {
        'message': {'content': 'ok'},
      },
      const <String, dynamic>{'baseUrl': 'http://localhost:11434'},
    ),
    (
      'openai-api',
      'openai',
      'gpt-response-routed',
      'input',
      {
        'output': [
          {
            'type': 'message',
            'content': [
              {'type': 'output_text', 'text': 'ok'},
            ],
          },
        ],
      },
      const <String, dynamic>{'chatProtocol': 'openai.responses'},
    ),
  ]) {
    test(
      '$endpointType request keeps the routed model over extraParams',
      () async {
        final preferences = _MemoryPreferences();
        final accounts = LlmAccountConnectorService(
          preferences: preferences,
          credentialStore: _MemoryCredentialStore(),
        );
        await accounts.saveAccount(
          LlmAccount(
            id: 'account-$endpointType',
            connectorType: connectorType,
            authType: const {
              'claude',
              'gemini',
              'gemini-interactions',
              'openai-api',
            }.contains(connectorType)
                ? 'api_key'
                : 'none',
            displayName: 'Test account',
            status: LlmAccountStatus.ready,
            endpointConfig: endpointConfig,
            models: [
              LlmUpstreamModel(
                id: 'local-model',
                upstreamModelId: upstreamModelId,
                displayName: 'Routed model',
              ),
            ],
          ),
          secret: const {
            'claude',
            'gemini',
            'gemini-interactions',
            'openai-api',
          }.contains(connectorType)
              ? 'test-api-key'
              : null,
        );
        await accounts.saveModelGroup(
          LlmModelGroup(
            id: 'group-$endpointType',
            displayName: 'Test group',
            members: [
              LlmModelGroupMember(
                accountId: 'account-$endpointType',
                localModelId: 'local-model',
                upstreamModelId: upstreamModelId,
              ),
            ],
          ),
        );
        final connector = _FakeConnectorClient(
          accounts,
          responseBody: expectedResponse,
          responseHeaders: const {
            'x-request-id': ['request-123'],
          },
        );
        final runtime = LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        );
        final provider = LlmRoutedChatProvider(
          runtime: Future.value(runtime),
          groupId: 'group-$endpointType',
          localModelId: 'local-model',
          endpointType: endpointType,
        );

        final answer = await provider.chat(
          connectorType == 'gemini-interactions'
              ? const [
                  {'role': 'user', 'content': 'previous turn'},
                  {'role': 'assistant', 'content': 'previous response'},
                  {'role': 'user', 'content': 'continue'},
                ]
              : const [
                  {'role': 'user', 'content': 'hello'},
                ],
          temperature: 0.3,
          extraParams: {
            'model': 'caller-selected-model',
            if (connectorType == 'claude') ...{
              'thinking': {'type': 'enabled', 'budget_tokens': 1024},
              'temperature': 0.7,
            },
            if (connectorType == 'gemini-interactions')
              'previous_interaction_id': 'interaction-previous',
            if (endpointConfig['chatProtocol'] == 'openai.responses')
              'max_output_tokens': 42,
            if (connectorType == 'ollama') 'options': {'num_ctx': 8192},
          },
        );

        expect(answer, 'ok');
        if (expectedRequestField != 'contents') {
          expect(connector.requestBody?['model'], upstreamModelId);
        }
        expect(connector.requestedModelIds, [upstreamModelId]);
        if (endpointType == 'openai' && connectorType == 'openai-api') {
          expect(connector.lastNativeFormat, 'responses');
        }
        expect(connector.requestBody?[expectedRequestField], isNotNull);
        if (connectorType == 'gemini-interactions') {
          expect(
            connector.requestBody?['previous_interaction_id'],
            'interaction-previous',
          );
          expect(connector.requestBody?['input'], [
            {'type': 'text', 'text': 'continue'},
          ]);
        }
        if (connectorType == 'claude') {
          expect(connector.requestBody?.containsKey('temperature'), isFalse);
        }
        if (endpointConfig['chatProtocol'] == 'openai.responses') {
          expect(connector.requestBody?['max_output_tokens'], 42);
        }
        if (connectorType == 'ollama') {
          expect((connector.requestBody?['options'] as Map?)?['num_ctx'], 8192);
        }
        expect(provider.lastResponseHeaders, {
          'x-request-id': ['request-123'],
        });
      },
    );
  }

  test(
      'Anthropic model group preserves image and tool history through ChatService',
      () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    final account = await accounts.saveAccount(
      LlmAccount(
        id: 'adapter-claude',
        connectorType: 'claude',
        authType: 'api_key',
        displayName: 'Claude',
        status: LlmAccountStatus.ready,
        endpointConfig: const {'apiProtocol': 'anthropic.messages'},
        models: const [
          LlmUpstreamModel(
            id: 'adapter-claude-model',
            upstreamModelId: 'claude-sonnet-4-6',
            displayName: 'Claude',
            capabilities: {
              'chat': true,
              'streaming': true,
              'tools': true,
              'vision': true,
            },
          ),
        ],
      ),
      secret: 'test-key',
    );
    final group = LlmModelGroup(
      id: 'adapter-claude-group',
      displayName: 'Claude group',
      members: const [
        LlmModelGroupMember(
          accountId: 'adapter-claude',
          localModelId: 'adapter-claude-model',
          upstreamModelId: 'claude-sonnet-4-6',
        ),
      ],
    );
    await accounts.saveModelGroup(group);
    Stream<List<int>> responseStream() => Stream<List<int>>.value(utf8.encode(
          'data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"ok"}}\n\n'
          'data: {"type":"message_stop"}\n\n',
        ));
    final connector = _FakeConnectorClient(
      accounts,
      streamBodies: [responseStream(), responseStream()],
    );
    final runtime = LlmChatRoutingRuntime(
      accountService: accounts,
      routingService: LlmRoutingService(
        accountService: accounts,
        stateStore: LlmRoutingStateStore(preferences: preferences),
        concurrency: LlmConcurrencyReservations(),
      ),
      connectorClient: connector,
    );
    final groupConfig = buildLlmModelGroupProviderConfigs(
      accounts: [account],
      groups: [group],
    ).single;
    final entries = ProviderEntriesState(entries: [
      ProviderEntry(
          id: 'llm', type: 'llm', name: 'LLM', configs: [groupConfig]),
    ]);
    final adapter = ChatAdapter(routingRuntime: Future.value(runtime))
      ..configure(entries);
    addTearDown(adapter.dispose);
    final service = adapter.getOrCreateService('claude-conversation')!;
    final image = Attachment(
      fileName: 'image.png',
      mimeType: 'image/png',
      fileType: 'image',
      hash: 'image-hash',
      storagePath: 'unused.png',
      fileSize: 3,
      base64Data: 'AQID',
    );
    await service.sendStreamWithTools('continue', history: [
      ChatMessage(role: 'user', content: 'Look', attachments: [image]),
      ChatMessage(role: 'assistant', content: '', toolCalls: const [
        ToolCallData(
          id: 'call-1',
          name: 'lookup',
          arguments: {'city': 'Paris'},
          status: ToolCallStatus.completed,
          result: '18 degrees',
        ),
      ]),
      ChatMessage(role: 'user', content: 'continue'),
    ]).toList();
    expect(connector.lastNativeFormat, 'anthropic');
    final messages = connector.requestBody!['messages'] as List;
    final serialized = jsonEncode(messages);
    expect(serialized, contains('"type":"image"'));
    expect(serialized, contains('"data":"AQID"'));
    expect(serialized, contains('"type":"tool_use"'));
    expect(serialized, contains('"type":"tool_result"'));
    expect(serialized, contains('18 degrees'));
    final transient = adapter.createTransientServiceForModel(
      entriesState: entries,
      modelId: groupConfig.models.single.modelId,
      providerName: groupConfig.providerName,
    )!;
    expect(
      await transient.sendPrompt(
        systemPrompt: 'Summarize',
        history: [ChatMessage(role: 'user', content: 'hello')],
      ),
      'ok',
    );
    expect(connector.lastNativeFormat, 'anthropic');
    expect(connector.requestBody!['system'], 'Summarize');
  });

  test('Anthropic routed request converts OpenAI tool history', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'tool-history-account',
        connectorType: 'claude',
        authType: 'api_key',
        displayName: 'Tool history account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'tool-history-model',
            upstreamModelId: 'claude-tool-history',
            displayName: 'Claude tools',
            capabilities: {'tools': true},
          ),
        ],
      ),
      secret: 'test-api-key',
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'tool-history-group',
        displayName: 'Tool history group',
        members: const [
          LlmModelGroupMember(
            accountId: 'tool-history-account',
            localModelId: 'tool-history-model',
            upstreamModelId: 'claude-tool-history',
          ),
        ],
      ),
    );
    final connector = _FakeConnectorClient(
      accounts,
      responseBody: const {
        'content': [
          {'type': 'text', 'text': 'It is 18 degrees.'},
        ],
      },
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'tool-history-group',
      localModelId: 'tool-history-model',
      endpointType: 'anthropic',
    );

    await provider.chat(const [
      {
        'role': 'assistant',
        'content': null,
        'tool_calls': [
          {
            'id': 'call-1',
            'type': 'function',
            'function': {'name': 'lookup', 'arguments': '{"city":"Paris"}'},
          },
        ],
      },
      {
        'role': 'tool',
        'tool_call_id': 'call-1',
        'content': '{"temperature":18}',
      },
    ]);

    expect(connector.requestBody?['messages'], [
      {
        'role': 'assistant',
        'content': [
          {
            'type': 'tool_use',
            'id': 'call-1',
            'name': 'lookup',
            'input': {'city': 'Paris'},
          },
        ],
      },
      {
        'role': 'user',
        'content': [
          {
            'type': 'tool_result',
            'tool_use_id': 'call-1',
            'content': '{"temperature":18}',
          },
        ],
      },
    ]);
  });

  test('Anthropic tool-only completion is successful and retained', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'tool-only-account',
        connectorType: 'claude',
        authType: 'api_key',
        displayName: 'Tool-only account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'tool-only-model',
            upstreamModelId: 'claude-tool-only',
            displayName: 'Claude tools',
            capabilities: {'tools': true},
          ),
        ],
      ),
      secret: 'test-api-key',
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'tool-only-group',
        displayName: 'Tool-only group',
        members: const [
          LlmModelGroupMember(
            accountId: 'tool-only-account',
            localModelId: 'tool-only-model',
            upstreamModelId: 'claude-tool-only',
          ),
        ],
      ),
    );
    final toolCall = const {
      'type': 'tool_use',
      'id': 'tool-call-1',
      'name': 'lookup',
      'input': {'city': 'Paris'},
    };
    final connector = _FakeConnectorClient(
      accounts,
      responseBody: {
        'content': [toolCall],
        'stop_reason': 'tool_use',
      },
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'tool-only-group',
      localModelId: 'tool-only-model',
      endpointType: 'anthropic',
    );

    final result = await provider.chat(
      const [
        {'role': 'user', 'content': 'Look up Paris weather.'},
      ],
      extraParams: const {
        'tools': [
          {
            'type': 'function',
            'function': {'name': 'lookup'},
          },
        ],
      },
    );

    expect(result, isEmpty);
    expect(provider.lastResponseData?['content'], [toolCall]);
    expect(provider.lastResponseData?['stop_reason'], 'tool_use');
    expect(connector.requestedAccountIds, ['tool-only-account']);
  });

  test(
    'Anthropic nonstream returned thinking is replayed with its signature',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'anthropic-replay-account',
          connectorType: 'claude',
          authType: 'api_key',
          displayName: 'Anthropic replay account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'anthropic-replay-model',
              upstreamModelId: 'claude-thinking',
              displayName: 'Claude thinking',
              capabilities: {'streaming': true},
            ),
          ],
        ),
        secret: 'test-api-key',
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'anthropic-replay-group',
          displayName: 'Anthropic replay group',
          members: const [
            LlmModelGroupMember(
              accountId: 'anthropic-replay-account',
              localModelId: 'anthropic-replay-model',
              upstreamModelId: 'claude-thinking',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBodies: [
          {
            'content': [
              {
                'type': 'thinking',
                'thinking': 'returned thought',
                'signature': 'source-signature',
              },
              {'type': 'text', 'text': 'answer'},
              {
                'type': 'tool_use',
                'id': 'source-tool-call',
                'name': 'lookup',
                'input': {'city': 'Paris'},
              },
            ],
          },
          {
            'content': [
              {'type': 'text', 'text': 'follow-up'},
            ],
          },
        ],
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'anthropic-replay-group',
        localModelId: 'anthropic-replay-model',
        endpointType: 'anthropic',
        conversationId: 'anthropic-replay-conversation',
      );

      expect(
        await provider.chat(const [
          {'role': 'user', 'content': 'hello'},
        ]),
        'answer',
      );
      await provider.chat(const [
        {'role': 'user', 'content': 'hello'},
        {
          'role': 'assistant',
          'content': 'answer',
          'tool_calls': [
            {
              'id': 'client-tool-call',
              'type': 'function',
              'function': {'name': 'lookup', 'arguments': '{"city":"Paris"}'},
            },
          ],
        },
        {
          'role': 'tool',
          'tool_call_id': 'client-tool-call',
          'content': 'sunny',
        },
        {'role': 'user', 'content': 'continue'},
      ]);

      final assistantBlocks = (connector.requestBody!['messages'] as List)
          .where((message) => (message as Map)['role'] == 'assistant')
          .expand((message) => (message as Map)['content'] as List)
          .whereType<Map>()
          .toList();
      final thinkingBlock = assistantBlocks.firstWhere(
        (block) => block['type'] == 'thinking',
      );
      expect(thinkingBlock['thinking'], 'returned thought');
      expect(thinkingBlock['signature'], 'source-signature');
      expect(
        assistantBlocks.any((block) => block['type'] == 'tool_use'),
        isTrue,
      );
    },
  );

  test(
    'Responses nonstreaming refusal content is returned to the caller',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'responses-refusal',
          connectorType: 'openai-api',
          authType: 'api_key',
          displayName: 'Responses refusal',
          status: LlmAccountStatus.ready,
          endpointConfig: const {'chatProtocol': 'openai.responses'},
          models: const [
            LlmUpstreamModel(
              id: 'responses-refusal-model',
              upstreamModelId: 'gpt-4o',
              displayName: 'GPT-4o',
            ),
          ],
        ),
        secret: 'responses-key',
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'responses-refusal-group',
          displayName: 'Responses refusal group',
          members: const [
            LlmModelGroupMember(
              accountId: 'responses-refusal',
              localModelId: 'responses-refusal-model',
              upstreamModelId: 'gpt-4o',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBody: {
          'output': [
            {
              'type': 'message',
              'role': 'assistant',
              'content': [
                {
                  'type': 'refusal',
                  'refusal': 'I cannot help with that request.',
                },
              ],
            },
          ],
        },
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'responses-refusal-group',
        localModelId: 'responses-refusal-model',
        endpointType: 'openai',
      );

      expect(
        await provider.chat(const [
          {'role': 'user', 'content': 'do this'},
        ]),
        'I cannot help with that request.',
      );
    },
  );

  test('extraParams tools require a tool-capable account', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'no-tools-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'No tools account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'no-tools-model',
            upstreamModelId: 'gpt-no-tools',
            displayName: 'No tools model',
          ),
        ],
      ),
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'no-tools-group',
        displayName: 'No tools group',
        members: const [
          LlmModelGroupMember(
            accountId: 'no-tools-account',
            localModelId: 'no-tools-model',
            upstreamModelId: 'gpt-no-tools',
          ),
        ],
      ),
    );
    final connector = _FakeConnectorClient(accounts);
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'no-tools-group',
      localModelId: 'no-tools-model',
      endpointType: 'openai',
    );

    await expectLater(
      provider.chat(
        const [
          {'role': 'user', 'content': 'hello'},
        ],
        extraParams: const {
          'tools': [
            {
              'type': 'function',
              'function': {'name': 'lookup'},
            },
          ],
        },
      ),
      throwsA(isA<AiGatewayRoutingException>()),
    );
    expect(connector.requestedAccountIds, isEmpty);
  });

  test(
    'routes OpenAI-compatible named providers through the ChatAdapter',
    () async {
      for (final connectorType in [
        'aihorde',
        'moonshot',
        'glm',
        'deepseek',
        'minimax',
        'qwen',
        'glm-cn',
        'minimax-cn',
        'qwen-cloud',
        'qwen-cloud-token-plan',
      ]) {
        final preferences = _MemoryPreferences();
        final credentials = _MemoryCredentialStore();
        final accounts = LlmAccountConnectorService(
          preferences: preferences,
          credentialStore: credentials,
        );
        final accountId = 'account-$connectorType';
        const localModelId = 'local-compatible-model';
        final upstreamModelId = '$connectorType-chat';
        await accounts.saveAccount(
          LlmAccount(
            id: accountId,
            connectorType: connectorType,
            authType: 'api_key',
            displayName: connectorType,
            status: LlmAccountStatus.ready,
            models: [
              LlmUpstreamModel(
                id: localModelId,
                upstreamModelId: upstreamModelId,
                displayName: upstreamModelId,
              ),
            ],
          ),
          secret: '$connectorType-private-key',
        );
        await accounts.saveModelGroup(
          LlmModelGroup(
            id: 'group-$connectorType',
            displayName: connectorType,
            members: [
              LlmModelGroupMember(
                accountId: accountId,
                localModelId: localModelId,
                upstreamModelId: upstreamModelId,
              ),
            ],
          ),
        );
        final connector = _FakeConnectorClient(
          accounts,
          responseBody: {
            'choices': [
              {
                'message': {'content': 'ok'},
              },
            ],
          },
        );
        final provider = LlmRoutedChatProvider(
          runtime: Future.value(
            LlmChatRoutingRuntime(
              accountService: accounts,
              routingService: LlmRoutingService(
                accountService: accounts,
                stateStore: LlmRoutingStateStore(preferences: preferences),
                concurrency: LlmConcurrencyReservations(),
              ),
              connectorClient: connector,
            ),
          ),
          groupId: 'group-$connectorType',
          localModelId: localModelId,
          endpointType: 'openai',
        );

        expect(
          await provider.chat(const [
            {'role': 'user', 'content': 'hello'},
          ]),
          'ok',
          reason: connectorType,
        );
        expect(
            connector.requestedAccountIds,
            [
              accountId,
            ],
            reason: connectorType);
        expect(
            connector.requestedModelIds,
            [
              upstreamModelId,
            ],
            reason: connectorType);
        expect(
          await accounts.readCredential(accountId),
          '$connectorType-private-key',
          reason: connectorType,
        );
      }
    },
  );

  test('featured Chat and Task Flow send streaming tools over HTTP', () async {
    for (final (id, root) in [
      ('azure-ai', 'https://example.openai.azure.com/openai/v1'),
      ('github', 'https://api.githubcopilot.com'),
      ('ollama', 'http://localhost:11434/v1'),
      ('custom', 'https://example.org/gateway/v7'),
      ('claude', 'https://api.anthropic.com/v1'),
      ('deepseek', 'https://api.deepseek.com'),
      ('doubao', 'https://ark.cn-beijing.volces.com/api/v3'),
      ('fireworks', 'https://api.fireworks.ai/inference/v1'),
      ('gemini', 'https://generativelanguage.googleapis.com/v1beta/openai'),
      ('groq', 'https://api.groq.com/openai/v1'),
      ('huggingface', 'https://router.huggingface.co/v1'),
      ('moonshot', 'https://api.moonshot.ai/v1'),
      ('lmstudio', 'http://localhost:1234/v1'),
      ('minimax', 'https://api.minimax.io/v1'),
      ('mistral', 'https://api.mistral.ai/openai/v1'),
      ('openai-api', 'https://api.openai.com/v1'),
      ('openrouter', 'https://openrouter.ai/api/v1'),
      ('qwen', 'https://dashscope.aliyuncs.com/compatible-mode/v1'),
      ('siliconflow', 'https://api.siliconflow.com/v1'),
      ('together', 'https://api.together.ai/v1'),
      ('xai', 'https://api.x.ai/v1'),
      ('glm', 'https://open.bigmodel.cn/api/paas/v4'),
      ('glm', 'https://api.z.ai/api/paas/v4'),
    ]) {
      final modelId = id == 'deepseek' ? 'deepseek-flash' : 'fixture-model';
      final preset =
          llmAccountShortcutPresets[id] ?? findLlmOpenAiProviderPreset(id);
      final configMap = preset?.applyToEndpointConfig({}) ??
          {
            if (id == 'azure-ai') ...{
              'baseUrl': 'https://example.openai.azure.com',
              'azureDeploymentId': modelId,
              'apiVersion': 'v1',
            },
            if (id == 'ollama') 'baseUrl': 'http://localhost:11434',
            if (id == 'custom' || id == 'glm') 'baseUrl': root,
          };
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      final account = await accounts.saveAccount(
        LlmAccount(
          id: id,
          connectorType:
              preset != null || id == 'custom' ? 'openai-compatibility' : id,
          authType: id == 'github'
              ? 'oauth'
              : id == 'ollama'
                  ? 'none'
                  : 'api_key',
          displayName: id,
          status: LlmAccountStatus.ready,
          endpointConfig: configMap,
          models: [
            LlmUpstreamModel(
              id: 'local',
              upstreamModelId: modelId,
              displayName: modelId,
              capabilities: {
                'chat': true,
                'streaming': true,
                'tools': true,
                if (id == 'deepseek') 'vision': true
              },
              config: {'apiProtocolOverride': 'openai.chat_completions'},
            ),
          ],
        ),
        secret: switch (id) {
          'github' => jsonEncode({
              'access_token': 'oauth-token',
              'copilot_token': 'fixture-key',
              'expires_at': '2099-01-01T00:00:00Z',
              'copilot_expires_at': '2099-01-01T00:00:00Z'
            }),
          'ollama' => null,
          _ => 'fixture-key',
        },
      );
      final group = LlmModelGroup(
        id: 'group',
        displayName: id,
        members: [
          LlmModelGroupMember(
            accountId: id,
            localModelId: 'local',
            upstreamModelId: modelId,
          ),
        ],
      );
      await accounts.saveModelGroup(group);
      final transport = _SseAdapter([
        'data: {"choices":[{"delta":{"content":"reply"}}]}\n\n',
        'data: [DONE]\n\n',
      ], captureBody: true);
      final runtime = LlmChatRoutingRuntime(
        accountService: accounts,
        routingService: LlmRoutingService(
          accountService: accounts,
          stateStore: LlmRoutingStateStore(preferences: preferences),
          concurrency: LlmConcurrencyReservations(),
        ),
        connectorClient: LlmConnectorHttpClient(
          accountService: accounts,
          dio: Dio()..httpClientAdapter = transport,
        ),
      );
      final config = buildLlmModelGroupProviderConfigs(
        accounts: [account],
        groups: [group],
      ).single;
      final entries = ProviderEntriesState(entries: [
        ProviderEntry(id: id, type: 'llm', name: id, configs: [config]),
      ]);
      final adapter = ChatAdapter(routingRuntime: Future.value(runtime))
        ..configure(entries);
      addTearDown(adapter.dispose);
      final service = adapter.getOrCreateService(
        'flow',
        entriesState: entries,
        modelReference: {
          'configId': config.id,
          'modelId': config.models.single.id
        },
      );
      final providers = [
        LlmRoutedChatProvider(
          runtime: Future.value(runtime),
          groupId: group.id,
          localModelId: 'local',
          endpointType: 'openai',
          apiProtocolOverride: 'openai.chat_completions',
        ),
        // ignore: invalid_use_of_visible_for_testing_member
        service!.provider!,
      ];
      for (final provider in providers) {
        final content = id == 'deepseek'
            ? const [
                {'type': 'text', 'text': 'hello'},
                {
                  'type': 'image_url',
                  'image_url': {'url': 'data:image/png;base64,AQID'}
                },
              ]
            : 'hello';
        final events = await provider.chatStream([
          {'role': 'user', 'content': content},
        ], tools: const [
          {
            'type': 'function',
            'function': {
              'name': 'lookup',
              'parameters': {'type': 'object'}
            }
          }
        ]).toList();
        expect(events.map((event) => event.text).join(), 'reply');
        final request = transport.lastRequest!;
        expect(request.uri.toString(), '$root/chat/completions', reason: id);
        expect(request.method, 'POST');
        expect(request.headers['Authorization'],
            id == 'azure-ai' || id == 'ollama' ? null : 'Bearer fixture-key',
            reason: id);
        if (id == 'azure-ai') expect(request.headers['api-key'], 'fixture-key');
        final body = jsonDecode(transport.lastBody!);
        expect(body['model'], modelId);
        expect(body['stream'], true);
        expect(body['messages'].last['content'], content);
        expect(body['tools'].single['function']['name'], 'lookup');
      }
      expect(transport.requestCount, 2);
      if (id == 'deepseek') {
        const prompt = [
          {'role': 'user', 'content': 'next'},
        ];
        transport.chunks
          ..clear()
          ..addAll([
            'data: {"p":"response","o":"BATCH","v":[{"p":"response",',
            '"v":{"thinking_enabled":true}}]}\n\n',
            'data: {"v":"why"}\n\n',
            'data: {"p":"response/fragments","v":{"type":"ANSWER",',
            '"content":"yes"}}\n\n',
            'data: {"p":"response/status","v":"FINISHED"}\n\n',
          ]);
        for (final provider in providers) {
          final events = await provider.chatStream(prompt).toList();
          expect(
            events
                .where((e) => e.text.isNotEmpty)
                .map((e) => (e.text, e.isReasoning)),
            [('why', true), ('yes', false)],
          );
        }
        transport.chunks.removeLast();
        for (final provider in providers) {
          final partial = <String>[];
          await expectLater(
            provider
                .chatStream(prompt)
                .forEach((event) => partial.add(event.text)),
            throwsA(isA<AiGatewayExecutionException>()),
          );
          expect(partial, ['why', 'yes']);
        }
        expect(transport.requestCount, 6);
        transport.chunks
            .add('data: {"p":"response/status","v":"FINISHED"}\n\n');
        for (final provider in providers) {
          await expectLater(
            provider.chatStream(prompt, extraParams: const {
              'modalities': ['text', 'image'],
            }).toList(),
            throwsA(isA<AiGatewayExecutionException>()),
          );
          expect(transport.requestCount, 6);
        }
      }
    }
  });

  test('Bedrock Chat and Task Flow preserve explicit Chat selection', () async {
    const modelId = 'openai.gpt-oss-120b-1:0';
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    final account = await accounts.saveAccount(
      LlmAccount(
        id: 'aws',
        connectorType: 'bedrock',
        authType: 'api_key',
        displayName: 'Bedrock',
        status: LlmAccountStatus.ready,
        endpointConfig: const {'region': 'us-east-1'},
        models: const [
          LlmUpstreamModel(
            id: 'local',
            upstreamModelId: modelId,
            displayName: 'GPT OSS',
            capabilities: {'chat': true, 'streaming': true},
            config: {'apiProtocolOverride': 'openai.chat_completions'},
          ),
        ],
      ),
      secret: 'fixture-key',
    );
    final group = LlmModelGroup(
      id: 'group',
      displayName: 'Bedrock group',
      members: const [
        LlmModelGroupMember(
          accountId: 'aws',
          localModelId: 'local',
          upstreamModelId: modelId,
        ),
      ],
    );
    await accounts.saveModelGroup(group);
    final transport = _SseAdapter([
      'data: {"choices":[{"delta":{"content":"reply"}}]}\n\n',
      'data: [DONE]\n\n',
    ]);
    final runtime = LlmChatRoutingRuntime(
      accountService: accounts,
      routingService: LlmRoutingService(
        accountService: accounts,
        stateStore: LlmRoutingStateStore(preferences: preferences),
        concurrency: LlmConcurrencyReservations(),
      ),
      connectorClient: LlmConnectorHttpClient(
        accountService: accounts,
        dio: Dio()..httpClientAdapter = transport,
      ),
    );
    final config = buildLlmModelGroupProviderConfigs(
      accounts: [account],
      groups: [group],
    ).single;
    final entries = ProviderEntriesState(entries: [
      ProviderEntry(id: 'aws', type: 'llm', name: 'AWS', configs: [config]),
    ]);
    final adapter = ChatAdapter(routingRuntime: Future.value(runtime))
      ..configure(entries);
    addTearDown(adapter.dispose);
    final service = adapter.getOrCreateService(
      'flow',
      entriesState: entries,
      modelReference: {
        'configId': config.id,
        'modelId': config.models.single.id
      },
    );
    for (final provider in [
      LlmRoutedChatProvider(
        runtime: Future.value(runtime),
        groupId: group.id,
        localModelId: 'local',
        endpointType: 'openai',
      ),
      // ignore: invalid_use_of_visible_for_testing_member
      service!.provider!,
    ]) {
      final events = await provider.chatStream(const [
        {'role': 'user', 'content': 'hello'},
      ]).toList();
      expect(events.map((event) => event.text).join(), 'reply');
      expect(transport.lastRequest?.uri.path, '/openai/v1/chat/completions');
      expect(transport.lastRequest?.data['model'], modelId);
    }
    expect(transport.requestCount, 2);
  });

  test(
    'routes Bedrock ChatAdapter accounts through the native chat executor',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'bedrock-routed-account',
          connectorType: 'bedrock',
          authType: 'aws_credentials',
          displayName: 'Bedrock ChatAdapter',
          status: LlmAccountStatus.ready,
          endpointConfig: const {'region': 'us-east-1'},
          models: const [
            LlmUpstreamModel(
              id: 'bedrock-routed-model',
              upstreamModelId: 'anthropic.claude-3-5-sonnet',
              displayName: 'Bedrock Claude',
            ),
          ],
        ),
        secret: jsonEncode({
          'accessKeyId': 'AKIDEXAMPLE',
          'secretAccessKey': 'private-aws-secret',
        }),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'bedrock-routed-group',
          displayName: 'Bedrock group',
          members: const [
            LlmModelGroupMember(
              accountId: 'bedrock-routed-account',
              localModelId: 'bedrock-routed-model',
              upstreamModelId: 'anthropic.claude-3-5-sonnet',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBody: const {
          'choices': [
            {
              'message': {'content': 'Bedrock answer'},
            },
          ],
        },
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'bedrock-routed-group',
        localModelId: 'bedrock-routed-model',
        endpointType: 'openai',
      );

      final result = await provider.chat(const [
        {'role': 'user', 'content': 'hello'},
      ]);

      expect(result, 'Bedrock answer');
      expect(connector.lastNativeFormat, isNull);
      expect(connector.requestedAccountIds, ['bedrock-routed-account']);
      expect(connector.requestedModelIds, ['anthropic.claude-3-5-sonnet']);
      expect(connector.requestBody?['messages'], [
        {'role': 'user', 'content': 'hello'},
      ]);
    },
  );

  test('Ollama streaming decodes newline-delimited JSON responses', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'ollama-stream-account',
        connectorType: 'ollama',
        authType: 'none',
        displayName: 'Ollama stream account',
        status: LlmAccountStatus.ready,
        endpointConfig: const {'baseUrl': 'http://localhost:11434'},
        models: const [
          LlmUpstreamModel(
            id: 'ollama-stream-model',
            upstreamModelId: 'llama3',
            displayName: 'Ollama stream model',
            capabilities: {'streaming': true},
          ),
        ],
      ),
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'ollama-stream-group',
        displayName: 'Ollama stream group',
        members: const [
          LlmModelGroupMember(
            accountId: 'ollama-stream-account',
            localModelId: 'ollama-stream-model',
            upstreamModelId: 'llama3',
          ),
        ],
      ),
    );
    final connector = _FakeConnectorClient(
      accounts,
      streamBody: Stream<List<int>>.value(
        utf8.encode(
          '{"message":{"role":"assistant","thinking":"private thought","content":"streamed"},"done":false}\n'
          '{"done":true,"prompt_eval_count":2,"eval_count":3}\n',
        ),
      ),
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'ollama-stream-group',
      localModelId: 'ollama-stream-model',
      endpointType: 'ollama.chat',
    );

    final events = await provider.chatStream(const [
      {'role': 'user', 'content': 'hello'},
    ]).toList();

    expect(
      events
          .where((event) => !event.isReasoning)
          .map((event) => event.text)
          .join(),
      'streamed',
    );
    expect(
      events.where((event) => event.isReasoning).map((event) => event.text),
      ['private thought'],
    );
    expect(events.any((event) => event.usage != null), isTrue);
  });

  test(
    'Anthropic token counting uses its dedicated request contract',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'count-account',
          connectorType: 'claude',
          authType: 'api_key',
          displayName: 'Anthropic token counter',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'count-model',
              upstreamModelId: 'claude-count',
              displayName: 'Claude count model',
            ),
          ],
        ),
        secret: 'test-api-key',
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'count-group',
          displayName: 'Anthropic count group',
          members: [
            LlmModelGroupMember(
              accountId: 'count-account',
              localModelId: 'count-model',
              upstreamModelId: 'claude-count',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBody: const {'input_tokens': 19},
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'count-group',
        localModelId: 'count-model',
        endpointType: 'openai.chat_completions',
        selectedAccountId: 'count-account',
      );

      expect(
        await provider.countTokens(const [
          {'role': 'user', 'content': 'hello'},
        ]),
        19,
      );
      expect(connector.lastNativeFormat, 'count_tokens');
      expect(connector.requestBody, {
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': 'hello'},
            ],
          },
        ],
        'model': 'claude-count',
      });
    },
  );

  test(
    'routed HTTP failures preserve response metadata for diagnostics',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'diagnostic-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Diagnostic account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'diagnostic-model',
              upstreamModelId: 'gpt-diagnostic',
              displayName: 'Diagnostic model',
            ),
          ],
        ),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'diagnostic-group',
          displayName: 'Diagnostic group',
          members: const [
            LlmModelGroupMember(
              accountId: 'diagnostic-account',
              localModelId: 'diagnostic-model',
              upstreamModelId: 'gpt-diagnostic',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        firstRequestError: const _HttpExceptionWithHeaders(
          statusCode: 429,
          code: 'rate_limited',
          headers: {'retry-after': '3'},
        ),
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'diagnostic-group',
        localModelId: 'diagnostic-model',
        endpointType: 'openai',
      );

      await expectLater(
        provider.chat(const [
          {'role': 'user', 'content': 'hello'},
        ]),
        throwsA(isA<AiGatewayRoutingException>()),
      );

      expect(provider.lastResponseStatusCode, 429);
      expect(provider.lastResponseHeaders, {
        'retry-after': ['3'],
      });
    },
  );

  for (final (connectorType, endpointType, errorStream) in [
    (
      'openai-compatibility',
      'openai',
      'data: {"error":{"message":"slow down","code":"rate_limit_exceeded"}}\n\n',
    ),
    (
      'claude',
      'anthropic',
      'data: {"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}\n\n',
    ),
  ]) {
    test(
      '$endpointType stream rate-limit error falls back within its group',
      () async {
        final preferences = _MemoryPreferences();
        final accounts = LlmAccountConnectorService(
          preferences: preferences,
          credentialStore: _MemoryCredentialStore(),
        );
        for (final suffix in ['a', 'b']) {
          await accounts.saveAccount(
            LlmAccount(
              id: '$endpointType-$suffix',
              connectorType: connectorType,
              authType: connectorType == 'claude' ? 'api_key' : 'none',
              displayName: '$endpointType $suffix',
              status: LlmAccountStatus.ready,
              models: [
                LlmUpstreamModel(
                  id: 'stream-fallback-model',
                  upstreamModelId: '$endpointType-$suffix-upstream',
                  displayName: '$endpointType $suffix',
                  capabilities: const {'streaming': true},
                ),
              ],
            ),
            secret: connectorType == 'claude' ? 'test-api-key' : null,
          );
        }
        await accounts.saveModelGroup(
          LlmModelGroup(
            id: 'stream-fallback-$endpointType',
            displayName: 'Stream fallback $endpointType',
            policy: LlmRoutingPolicy(
              fallbackScope: LlmFallbackScope.modelGroup,
            ),
            members: [
              LlmModelGroupMember(
                accountId: '$endpointType-a',
                localModelId: 'stream-fallback-model',
                upstreamModelId: '$endpointType-a-upstream',
              ),
              LlmModelGroupMember(
                accountId: '$endpointType-b',
                localModelId: 'stream-fallback-model',
                upstreamModelId: '$endpointType-b-upstream',
              ),
            ],
          ),
        );
        final successStream = endpointType == 'anthropic'
            ? 'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"fallback"}}\n\n'
                'data: {"type":"message_stop"}\n\n'
            : 'data: {"choices":[{"delta":{"content":"fallback"},"finish_reason":null}]}\n\n'
                'data: [DONE]\n\n';
        final connector = _FakeConnectorClient(
          accounts,
          streamBodies: [
            Stream<List<int>>.value(utf8.encode(errorStream)),
            Stream<List<int>>.value(utf8.encode(successStream)),
          ],
        );
        final provider = LlmRoutedChatProvider(
          runtime: Future.value(
            LlmChatRoutingRuntime(
              accountService: accounts,
              routingService: LlmRoutingService(
                accountService: accounts,
                stateStore: LlmRoutingStateStore(preferences: preferences),
                concurrency: LlmConcurrencyReservations(),
              ),
              connectorClient: connector,
            ),
          ),
          groupId: 'stream-fallback-$endpointType',
          localModelId: 'stream-fallback-model',
          endpointType: endpointType,
        );

        final events = await provider.chatStream(const [
          {'role': 'user', 'content': 'hello'},
        ]).toList();

        expect(connector.requestedAccountIds, [
          '$endpointType-a',
          '$endpointType-b',
        ]);
        expect(events.map((event) => event.text).join(), 'fallback');
      },
    );
  }

  test(
    'Responses response.failed stream event falls back within its group',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      for (final suffix in ['a', 'b']) {
        await accounts.saveAccount(
          LlmAccount(
            id: 'responses-$suffix',
            connectorType: 'openai-api',
            authType: 'api_key',
            displayName: 'Responses $suffix',
            status: LlmAccountStatus.ready,
            endpointConfig: const {'chatProtocol': 'openai.responses'},
            models: [
              LlmUpstreamModel(
                id: 'responses-model',
                upstreamModelId: 'responses-$suffix-upstream',
                displayName: 'Responses $suffix',
                capabilities: const {'streaming': true},
              ),
            ],
          ),
          secret: 'test-api-key',
        );
      }
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'responses-stream-fallback',
          displayName: 'Responses stream fallback',
          policy: LlmRoutingPolicy(fallbackScope: LlmFallbackScope.modelGroup),
          members: const [
            LlmModelGroupMember(
              accountId: 'responses-a',
              localModelId: 'responses-model',
              upstreamModelId: 'responses-a-upstream',
            ),
            LlmModelGroupMember(
              accountId: 'responses-b',
              localModelId: 'responses-model',
              upstreamModelId: 'responses-b-upstream',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        streamBodies: [
          Stream<List<int>>.value(
            utf8.encode(
              'data: {"type":"response.failed","response":{"error":{"code":"rate_limit_exceeded"}}}\n\n',
            ),
          ),
          Stream<List<int>>.value(
            utf8.encode(
              'data: {"type":"response.output_text.delta","delta":"fallback"}\n\n'
              'data: {"type":"response.completed","response":{"usage":{"input_tokens":1,"output_tokens":1}}}\n\n',
            ),
          ),
        ],
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'responses-stream-fallback',
        localModelId: 'responses-model',
        endpointType: 'openai',
      );

      final events = await provider.chatStream(const [
        {'role': 'user', 'content': 'hello'},
      ]).toList();

      expect(connector.requestedAccountIds, ['responses-a', 'responses-b']);
      expect(events.map((event) => event.text).join(), 'fallback');
    },
  );

  test(
    'non-stream OpenAI rate-limit error falls back within its group',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      for (final suffix in ['a', 'b']) {
        await accounts.saveAccount(
          LlmAccount(
            id: 'completion-$suffix',
            connectorType: 'openai-compatibility',
            authType: 'none',
            displayName: 'Completion $suffix',
            status: LlmAccountStatus.ready,
            models: [
              LlmUpstreamModel(
                id: 'completion-local-model',
                upstreamModelId: 'completion-$suffix-upstream',
                displayName: 'Completion $suffix',
              ),
            ],
          ),
        );
      }
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'completion-fallback-group',
          displayName: 'Completion fallback group',
          policy: LlmRoutingPolicy(fallbackScope: LlmFallbackScope.modelGroup),
          members: const [
            LlmModelGroupMember(
              accountId: 'completion-a',
              localModelId: 'completion-local-model',
              upstreamModelId: 'completion-a-upstream',
            ),
            LlmModelGroupMember(
              accountId: 'completion-b',
              localModelId: 'completion-local-model',
              upstreamModelId: 'completion-b-upstream',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBodies: [
          const {
            'error': {'message': 'slow down', 'code': 'rate_limit_exceeded'},
          },
          const {
            'choices': [
              {
                'message': {'content': 'fallback'},
              },
            ],
          },
        ],
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'completion-fallback-group',
        localModelId: 'completion-local-model',
        endpointType: 'openai',
      );

      final result = await provider.chat(const [
        {'role': 'user', 'content': 'hello'},
      ]);

      expect(result, 'fallback');
      expect(connector.requestedAccountIds, ['completion-a', 'completion-b']);
    },
  );

  test(
    'non-stream Anthropic rate-limit error falls back within its group',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      for (final suffix in ['a', 'b']) {
        await accounts.saveAccount(
          LlmAccount(
            id: 'anthropic-completion-$suffix',
            connectorType: 'claude',
            authType: 'api_key',
            displayName: 'Anthropic completion $suffix',
            status: LlmAccountStatus.ready,
            models: [
              LlmUpstreamModel(
                id: 'anthropic-completion-model',
                upstreamModelId: 'claude-completion-$suffix',
                displayName: 'Anthropic completion $suffix',
              ),
            ],
          ),
          secret: 'test-api-key-$suffix',
        );
      }
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'anthropic-completion-fallback-group',
          displayName: 'Anthropic completion fallback group',
          policy: LlmRoutingPolicy(fallbackScope: LlmFallbackScope.modelGroup),
          members: const [
            LlmModelGroupMember(
              accountId: 'anthropic-completion-a',
              localModelId: 'anthropic-completion-model',
              upstreamModelId: 'claude-completion-a',
            ),
            LlmModelGroupMember(
              accountId: 'anthropic-completion-b',
              localModelId: 'anthropic-completion-model',
              upstreamModelId: 'claude-completion-b',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBodies: [
          const {
            'type': 'error',
            'error': {'type': 'rate_limit_error', 'message': 'slow down'},
          },
          const {
            'content': [
              {'type': 'text', 'text': 'fallback'},
            ],
          },
        ],
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'anthropic-completion-fallback-group',
        localModelId: 'anthropic-completion-model',
        endpointType: 'anthropic',
      );

      final result = await provider.chat(const [
        {'role': 'user', 'content': 'hello'},
      ]);

      expect(result, 'fallback');
      expect(connector.requestedAccountIds, [
        'anthropic-completion-a',
        'anthropic-completion-b',
      ]);
    },
  );

  test('OpenAI DONE sentinel cancels a still-open response stream', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'open-stream-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Open stream account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'open-stream-model',
            upstreamModelId: 'gpt-open-stream',
            displayName: 'Open stream model',
            capabilities: {'streaming': true},
          ),
        ],
      ),
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'open-stream-group',
        displayName: 'Open stream group',
        members: const [
          LlmModelGroupMember(
            accountId: 'open-stream-account',
            localModelId: 'open-stream-model',
            upstreamModelId: 'gpt-open-stream',
          ),
        ],
      ),
    );
    var sourceCancelled = false;
    final responseSource = StreamController<List<int>>(
      onCancel: () => sourceCancelled = true,
    );
    final connector = _FakeConnectorClient(
      accounts,
      streamBody: responseSource.stream,
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'open-stream-group',
      localModelId: 'open-stream-model',
      endpointType: 'openai',
    );
    final eventsFuture = provider.chatStream(const [
      {'role': 'user', 'content': 'hello'},
    ]).toList();

    try {
      await Future<void>.delayed(Duration.zero);
      responseSource.add(utf8.encode('data: [DONE]\n\n'));
      final events = await eventsFuture.timeout(const Duration(seconds: 1));

      expect(events, isEmpty);
      expect(sourceCancelled, isTrue);
    } finally {
      await responseSource.close();
      await eventsFuture;
    }
  });

  test(
    'cancelling chat stream stops its request without a caller token',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'cancel-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Cancel account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'cancel-model',
              upstreamModelId: 'gpt-cancel',
              displayName: 'Cancel model',
              capabilities: {'streaming': true},
            ),
          ],
        ),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'cancel-group',
          displayName: 'Cancel group',
          members: [
            LlmModelGroupMember(
              accountId: 'cancel-account',
              localModelId: 'cancel-model',
              upstreamModelId: 'gpt-cancel',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        streamBody: const Stream<List<int>>.empty(),
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'cancel-group',
        localModelId: 'cancel-model',
        endpointType: 'openai',
      );

      final subscription = provider.chatStream(const [
        {'role': 'user', 'content': 'hello'},
      ]).listen((_) {});
      await connector.requestStarted.future;
      await subscription.cancel();

      expect(connector.lastCancelToken, isNotNull);
      expect(connector.lastCancelToken!.isCancelled, isTrue);
    },
  );

  test(
    'chat falls back after a connection error before request dispatch',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      for (final accountId in ['chat-a', 'chat-b']) {
        await accounts.saveAccount(
          LlmAccount(
            id: accountId,
            connectorType: 'openai-compatibility',
            authType: 'none',
            displayName: accountId,
            status: LlmAccountStatus.ready,
            models: [
              LlmUpstreamModel(
                id: '$accountId-model',
                upstreamModelId: '$accountId-upstream',
                displayName: accountId,
              ),
            ],
          ),
        );
      }
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'chat-fallback-group',
          displayName: 'Chat fallback group',
          policy: LlmRoutingPolicy(fallbackScope: LlmFallbackScope.modelGroup),
          members: const [
            LlmModelGroupMember(
              accountId: 'chat-a',
              localModelId: 'chat-local-model',
              upstreamModelId: 'chat-a-upstream',
            ),
            LlmModelGroupMember(
              accountId: 'chat-b',
              localModelId: 'chat-local-model',
              upstreamModelId: 'chat-b-upstream',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        failFirstRequestBeforeSend: true,
      );
      final runtime = LlmChatRoutingRuntime(
        accountService: accounts,
        routingService: LlmRoutingService(
          accountService: accounts,
          stateStore: LlmRoutingStateStore(preferences: preferences),
          concurrency: LlmConcurrencyReservations(),
        ),
        connectorClient: connector,
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(runtime),
        groupId: 'chat-fallback-group',
        localModelId: 'chat-local-model',
        endpointType: 'openai',
      );

      final result = await provider.chat(const [
        {'role': 'user', 'content': 'hello'},
      ]);

      expect(result, 'ok');
      expect(connector.requestedAccountIds, ['chat-a', 'chat-b']);
    },
  );

  test(
    'chat preserves 4xx rate-limit metadata for same-group retry cooldown',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      for (final accountId in ['chat-http-a', 'chat-http-b']) {
        await accounts.saveAccount(
          LlmAccount(
            id: accountId,
            connectorType: 'openai-compatibility',
            authType: 'none',
            displayName: accountId,
            status: LlmAccountStatus.ready,
            models: [
              LlmUpstreamModel(
                id: '$accountId-model',
                upstreamModelId: '$accountId-upstream',
                displayName: accountId,
              ),
            ],
          ),
        );
      }
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'chat-http-fallback-group',
          displayName: 'Chat HTTP fallback group',
          policy: LlmRoutingPolicy(fallbackScope: LlmFallbackScope.modelGroup),
          members: const [
            LlmModelGroupMember(
              accountId: 'chat-http-a',
              localModelId: 'chat-http-local',
              upstreamModelId: 'chat-http-a-upstream',
            ),
            LlmModelGroupMember(
              accountId: 'chat-http-b',
              localModelId: 'chat-http-local',
              upstreamModelId: 'chat-http-b-upstream',
            ),
          ],
        ),
      );
      final now = DateTime.utc(2026, 10, 18, 12);
      final stateStore = LlmRoutingStateStore(
        preferences: preferences,
        clock: () => now,
      );
      final connector = _FakeConnectorClient(
        accounts,
        firstRequestError: const _HttpExceptionWithHeaders(
          statusCode: 400,
          code: 'rate_limit_exceeded',
          headers: {'retry-after': '75'},
        ),
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: stateStore,
              clock: () => now,
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'chat-http-fallback-group',
        localModelId: 'chat-http-local',
        endpointType: 'openai',
      );

      final result = await provider.chat(const [
        {'role': 'user', 'content': 'hello'},
      ]);

      expect(result, 'ok');
      expect(connector.requestedAccountIds, ['chat-http-a', 'chat-http-b']);
      expect(
        (await stateStore.load()).cooldowns['chat-http-a']?.until,
        now.add(const Duration(seconds: 75)),
      );
    },
  );

  test(
    'empty OpenAI choices are reported as a routed request failure',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'empty-response-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Empty response account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'empty-response-model',
              upstreamModelId: 'gpt-empty-response',
              displayName: 'Empty response model',
            ),
          ],
        ),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'empty-response-group',
          displayName: 'Empty response group',
          members: const [
            LlmModelGroupMember(
              accountId: 'empty-response-account',
              localModelId: 'empty-response-model',
              upstreamModelId: 'gpt-empty-response',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBody: const {'choices': []},
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'empty-response-group',
        localModelId: 'empty-response-model',
        endpointType: 'openai',
      );

      await expectLater(
        provider.chat(const [
          {'role': 'user', 'content': 'hello'},
        ]),
        throwsA(isA<AiGatewayExecutionException>()),
      );
      expect(connector.requestedAccountIds, ['empty-response-account']);
    },
  );

  test(
    'missing or empty Anthropic content is a routed request failure',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'anthropic-empty-account',
          connectorType: 'claude',
          authType: 'api_key',
          displayName: 'Anthropic empty response account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'anthropic-empty-model',
              upstreamModelId: 'claude-empty-response',
              displayName: 'Anthropic empty response model',
            ),
          ],
        ),
        secret: 'test-api-key',
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'anthropic-empty-group',
          displayName: 'Anthropic empty response group',
          members: const [
            LlmModelGroupMember(
              accountId: 'anthropic-empty-account',
              localModelId: 'anthropic-empty-model',
              upstreamModelId: 'claude-empty-response',
            ),
          ],
        ),
      );

      for (final responseBody in <Object?>[
        const <String, dynamic>{},
        const <String, dynamic>{'content': []},
        const <String, dynamic>{
          'content': [
            {'type': 'text', 'text': ''},
          ],
        },
      ]) {
        final connector = _FakeConnectorClient(
          accounts,
          responseBody: responseBody,
        );
        final provider = LlmRoutedChatProvider(
          runtime: Future.value(
            LlmChatRoutingRuntime(
              accountService: accounts,
              routingService: LlmRoutingService(
                accountService: accounts,
                stateStore: LlmRoutingStateStore(preferences: preferences),
                concurrency: LlmConcurrencyReservations(),
              ),
              connectorClient: connector,
            ),
          ),
          groupId: 'anthropic-empty-group',
          localModelId: 'anthropic-empty-model',
          endpointType: 'anthropic',
        );

        await expectLater(
          provider.chat(const [
            {'role': 'user', 'content': 'hello'},
          ]),
          throwsA(isA<AiGatewayExecutionException>()),
        );
      }
    },
  );

  test('unknown connection status remains eligible for chat routing', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'unknown-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Unknown account',
        status: LlmAccountStatus.unknown,
        models: const [
          LlmUpstreamModel(
            id: 'unknown-model',
            upstreamModelId: 'gpt-unknown',
            displayName: 'Unknown model',
          ),
        ],
      ),
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'unknown-group',
        displayName: 'Unknown group',
        members: const [
          LlmModelGroupMember(
            accountId: 'unknown-account',
            localModelId: 'unknown-model',
            upstreamModelId: 'gpt-unknown',
          ),
        ],
      ),
    );
    final connector = _FakeConnectorClient(accounts);
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'unknown-group',
      localModelId: 'unknown-model',
      endpointType: 'openai',
    );

    await provider.chat(const [
      {'role': 'user', 'content': 'hello'},
    ]);

    expect(connector.requestBody?['model'], 'gpt-unknown');
  });

  test('streaming chat only selects members with streaming capability',
      () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    for (final (accountId, upstreamModelId, supportsStreaming) in [
      ('non-stream-account', 'gpt-non-stream', false),
      ('stream-account', 'gpt-stream', true),
    ]) {
      await accounts.saveAccount(
        LlmAccount(
          id: accountId,
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: accountId,
          status: LlmAccountStatus.ready,
          models: [
            LlmUpstreamModel(
              id: '$accountId-model',
              upstreamModelId: upstreamModelId,
              displayName: accountId,
              capabilities: {'streaming': supportsStreaming},
            ),
          ],
        ),
      );
    }
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'stream-group',
        displayName: 'Streaming group',
        members: const [
          LlmModelGroupMember(
            accountId: 'non-stream-account',
            localModelId: 'stream-model',
            upstreamModelId: 'gpt-non-stream',
          ),
          LlmModelGroupMember(
            accountId: 'stream-account',
            localModelId: 'stream-model',
            upstreamModelId: 'gpt-stream',
          ),
        ],
      ),
    );
    final connector = _FakeConnectorClient(
      accounts,
      streamBody: Stream<List<int>>.value(
        utf8.encode(
          'data: {"choices":[{"delta":{"content":"ok"},"finish_reason":null}]}\n\n'
          'data: [DONE]\n\n',
        ),
      ),
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'stream-group',
      localModelId: 'stream-model',
      endpointType: 'openai',
    );

    await provider.chatStream(const [
      {'role': 'user', 'content': 'hello'},
    ]).toList();

    expect(connector.requestedAccountIds, ['stream-account']);
    expect(connector.requestBody?['model'], 'gpt-stream');
  });

  test('replays upstream reasoning for a matching routed conversation',
      () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    const models = [
      LlmUpstreamModel(
        id: 'reasoning-replay-model',
        upstreamModelId: 'source-model',
        displayName: 'Reasoning replay model',
        capabilities: {'streaming': true},
      ),
    ];
    const endpointConfig = {
      'apiProtocol': 'openai.chat_completions',
      'baseUrl': 'https://provider.example.test/v1',
    };
    await accounts.saveAccount(
      LlmAccount(
        id: 'reasoning-replay-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Reasoning replay account',
        status: LlmAccountStatus.ready,
        endpointConfig: endpointConfig,
        models: models,
      ),
      secret: 'test-api-key',
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'reasoning-replay-account-b',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Reasoning replay fallback account',
        status: LlmAccountStatus.ready,
        endpointConfig: endpointConfig,
        models: models,
      ),
      secret: 'test-api-key-b',
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'reasoning-replay-group',
        displayName: 'Reasoning replay group',
        members: const [
          LlmModelGroupMember(
            accountId: 'reasoning-replay-account',
            localModelId: 'reasoning-replay-model',
            upstreamModelId: 'source-model',
          ),
          LlmModelGroupMember(
            accountId: 'reasoning-replay-account-b',
            localModelId: 'reasoning-replay-model',
            upstreamModelId: 'source-model',
          ),
        ],
      ),
    );
    final connector = _FakeConnectorClient(
      accounts,
      streamBodies: [
        Stream<List<int>>.fromIterable([
          utf8.encode(
            'data: {"choices":[{"delta":{"reasoning_content":"returned thought"}}]}\n\n',
          ),
          utf8.encode('data: {"choices":[{"delta":{"content":"answer"}}]}\n\n'),
          utf8.encode('data: [DONE]\n\n'),
        ]),
        Stream<List<int>>.fromIterable([
          utf8.encode(
            'data: {"choices":[{"delta":{"content":"follow-up answer"}}]}\n\n',
          ),
          utf8.encode('data: [DONE]\n\n'),
        ]),
      ],
    );
    final routingService = LlmRoutingService(
      accountService: accounts,
      stateStore: LlmRoutingStateStore(preferences: preferences),
      concurrency: LlmConcurrencyReservations(),
    );
    final runtime = Future.value(
      LlmChatRoutingRuntime(
        accountService: accounts,
        routingService: routingService,
        connectorClient: connector,
      ),
    );
    final provider = LlmRoutedChatProvider(
      runtime: runtime,
      groupId: 'reasoning-replay-group',
      localModelId: 'reasoning-replay-model',
      endpointType: 'openai',
      conversationId: 'reasoning-replay-conversation',
    );

    await provider.chatStream(const [
      {'role': 'user', 'content': 'question'},
    ]).toList();
    await accounts.saveAccount(
      LlmAccount(
        id: 'reasoning-replay-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Reasoning replay account',
        status: LlmAccountStatus.paused,
        endpointConfig: endpointConfig,
        models: models,
      ),
    );
    final nextTurnProvider = LlmRoutedChatProvider(
      runtime: runtime,
      groupId: 'reasoning-replay-group',
      localModelId: 'reasoning-replay-model',
      endpointType: 'openai',
      conversationId: 'reasoning-replay-conversation',
    );
    await nextTurnProvider.chatStream(const [
      {'role': 'user', 'content': 'question'},
      {'role': 'assistant', 'content': 'answer'},
      {'role': 'user', 'content': 'follow-up'},
    ]).toList();

    final requestMessages = connector.requestBody!['messages'] as List;
    expect(connector.requestedAccountIds, [
      'reasoning-replay-account',
      'reasoning-replay-account-b',
    ]);
    expect(
      (requestMessages[1] as Map)['reasoning_content'],
      'returned thought',
    );

    final isolatedExecutorConnector = _FakeConnectorClient(
      accounts,
      responseBodies: [
        {
          'choices': [
            {
              'message': {'role': 'assistant', 'content': 'isolated answer'},
            },
          ],
        },
      ],
    );
    final isolatedExecutorProvider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: routingService,
          connectorClient: isolatedExecutorConnector,
        ),
      ),
      groupId: 'reasoning-replay-group',
      localModelId: 'reasoning-replay-model',
      endpointType: 'openai',
      conversationId: 'reasoning-replay-conversation',
    );
    await isolatedExecutorProvider.chat(const [
      {'role': 'user', 'content': 'question'},
      {'role': 'assistant', 'content': 'answer'},
      {'role': 'user', 'content': 'follow-up'},
    ]);
    final isolatedRequestMessages =
        isolatedExecutorConnector.requestBody!['messages'] as List;
    expect(
      (isolatedRequestMessages[1] as Map).containsKey('reasoning_content'),
      isTrue,
    );
  });

  test(
    'replays returned Responses reasoning items in the source scope',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'responses-replay-account',
          connectorType: 'openai-compatibility',
          authType: 'api_key',
          displayName: 'Responses replay account',
          status: LlmAccountStatus.ready,
          endpointConfig: {
            'apiProtocol': 'openai.responses',
            'baseUrl': 'https://provider.example.test/v1',
          },
          models: const [
            LlmUpstreamModel(
              id: 'responses-replay-model',
              upstreamModelId: 'source-model',
              displayName: 'Responses replay model',
              capabilities: {'streaming': true},
            ),
          ],
        ),
        secret: 'test-api-key',
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'responses-replay-group',
          displayName: 'Responses replay group',
          members: const [
            LlmModelGroupMember(
              accountId: 'responses-replay-account',
              localModelId: 'responses-replay-model',
              upstreamModelId: 'source-model',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBodies: [
          {
            'output': [
              {
                'type': 'reasoning',
                'id': 'rs_source_1',
                'encrypted_content': 'opaque-source-payload',
                'summary': [
                  {'type': 'summary_text', 'text': 'returned thought'},
                ],
              },
              {
                'type': 'message',
                'role': 'assistant',
                'content': [
                  {'type': 'output_text', 'text': 'answer'},
                ],
              },
              {
                'type': 'message',
                'role': 'assistant',
                'content': [
                  {'type': 'output_text', 'text': 'second'},
                ],
              },
            ],
          },
          {
            'output': [
              {
                'type': 'message',
                'content': [
                  {'type': 'output_text', 'text': 'follow-up'},
                ],
              },
            ],
          },
        ],
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'responses-replay-group',
        localModelId: 'responses-replay-model',
        endpointType: 'openai.responses',
        conversationId: 'responses-replay-conversation',
      );

      await provider.chat(const [
        {'role': 'user', 'content': 'question'},
      ]);
      await provider.chat(const [
        {'role': 'user', 'content': 'question'},
        {'role': 'assistant', 'content': 'answersecond'},
        {'role': 'user', 'content': 'follow-up'},
      ]);

      final input = connector.requestBody!['input'] as List;
      final reasoningItem = input.whereType<Map>().firstWhere(
            (item) => item['type'] == 'reasoning',
          );
      expect(reasoningItem['id'], 'rs_source_1');
      expect(reasoningItem['encrypted_content'], 'opaque-source-payload');
      final reasoningIndex = input.indexOf(reasoningItem);
      final answerIndex = input.indexWhere(
        (item) =>
            item is Map &&
            item['type'] == 'message' &&
            item['role'] == 'assistant' &&
            item['content'] is List &&
            (item['content'] as List).any(
              (part) => part is Map && part['text'] == 'answer',
            ),
      );
      expect(reasoningIndex, lessThan(answerIndex));
      final secondMessageIndex = input.indexWhere(
        (item) =>
            item is Map &&
            item['type'] == 'message' &&
            item['role'] == 'assistant' &&
            item['content'] is List &&
            (item['content'] as List).any(
              (part) => part is Map && part['text'] == 'second',
            ),
      );
      expect(answerIndex, lessThan(secondMessageIndex));
    },
  );

  test(
    'Gemini generateContent-only models are not routed for streaming',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'gemini-nonstream-account',
          connectorType: 'gemini',
          authType: 'api_key',
          displayName: 'Gemini nonstream account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'gemini-nonstream-model',
              upstreamModelId: 'gemini-text-only',
              displayName: 'Gemini text only',
              capabilities: {
                'supportedGenerationMethods': ['generateContent'],
              },
            ),
          ],
        ),
        secret: 'test-api-key',
      );
      final group = LlmModelGroup(
        id: 'gemini-nonstream-group',
        displayName: 'Gemini nonstream group',
        members: const [
          LlmModelGroupMember(
            accountId: 'gemini-nonstream-account',
            localModelId: 'gemini-nonstream-model',
            upstreamModelId: 'gemini-text-only',
          ),
        ],
      );
      await accounts.saveModelGroup(group);
      final routing = LlmRoutingService(
        accountService: accounts,
        stateStore: LlmRoutingStateStore(preferences: preferences),
        concurrency: LlmConcurrencyReservations(),
      );

      await expectLater(
        routing.execute<String>(
          group: group,
          requestedModelId: 'gemini-nonstream-model',
          requiredCapabilities: const {'chat', 'streaming'},
          request: (candidate, progress) async => candidate.upstreamModelId,
        ),
        throwsA(isA<LlmRoutingUnavailableException>()),
      );
    },
  );

  test(
    'Gemini streamed tool calls and nonstream reasoning retain signatures',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'gemini-signature-account',
          connectorType: 'gemini',
          authType: 'api_key',
          displayName: 'Gemini signature account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'gemini-signature-model',
              upstreamModelId: 'gemini-2.5-pro',
              displayName: 'Gemini 2.5 Pro',
              capabilities: {'streaming': true},
            ),
          ],
        ),
        secret: 'test-api-key',
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'gemini-signature-group',
          displayName: 'Gemini signature group',
          members: const [
            LlmModelGroupMember(
              accountId: 'gemini-signature-account',
              localModelId: 'gemini-signature-model',
              upstreamModelId: 'gemini-2.5-pro',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        responseBodies: [
          {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'streamed call'},
                  ],
                },
              },
            ],
          },
          {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'stream follow-up'},
                  ],
                },
              },
            ],
          },
          {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': 'nonstream thought',
                      'thought': true,
                      'thoughtSignature': 'nonstream-signature',
                    },
                    {'text': 'answer'},
                  ],
                },
              },
            ],
          },
          {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'follow-up'},
                  ],
                },
              },
            ],
          },
          {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'functionCall': {
                        'name': 'lookup',
                        'args': {'q': 'weather'},
                      },
                      'thoughtSignature': 'function-call-signature',
                    },
                    {'text': 'function result'},
                  ],
                },
              },
            ],
          },
          {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'after call'},
                  ],
                },
              },
            ],
          },
        ],
        streamBodies: [
          Stream<List<int>>.value(
            utf8.encode(
              'data: {"candidates":[{"content":{"parts":[{"functionCall":{"name":"lookup","args":{"q":"weather"}},"thoughtSignature":"opaque-signature"}]}}]}\n\n',
            ),
          ),
          Stream<List<int>>.value(
            utf8.encode(
              'data: {"candidates":[{"content":{"parts":[{"text":"done"}]}}]}\n\n',
            ),
          ),
          null,
          null,
          null,
          null,
        ],
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'gemini-signature-group',
        localModelId: 'gemini-signature-model',
        endpointType: 'google.gemini.generate_content',
        conversationId: 'gemini-signature-conversation',
      );

      final events = await provider.chatStream(const [
        {'role': 'user', 'content': 'Look up the weather.'},
      ]).toList();

      expect(
        events.single.toolCalls?.single['thoughtSignature'],
        'opaque-signature',
      );

      await provider.chatStream([
        {'role': 'user', 'content': 'Look up the weather.'},
        {
          'role': 'assistant',
          'content': '',
          'tool_calls': events.single.toolCalls,
        },
        {'role': 'tool', 'tool_call_id': 'call_0', 'content': 'sunny'},
      ]).toList();
      final followUpParts = (connector.requestBody!['contents'] as List).expand(
        (message) => (message['parts'] as List).whereType<Map>(),
      );
      expect(
        followUpParts.any(
          (part) => part['thoughtSignature'] == 'opaque-signature',
        ),
        isTrue,
      );

      await provider.chat(const [
        {'role': 'user', 'content': 'Explain this.'},
      ]);
      await provider.chat(const [
        {'role': 'user', 'content': 'Explain this.'},
        {'role': 'assistant', 'content': 'answer'},
        {'role': 'user', 'content': 'continue'},
      ]);
      final nonstreamFollowUpParts =
          (connector.requestBody!['contents'] as List).expand(
        (message) => (message['parts'] as List).whereType<Map>(),
      );
      final replayedThought = nonstreamFollowUpParts.firstWhere(
        (part) => part['thought'] == true,
      );
      expect(replayedThought['thoughtSignature'], 'nonstream-signature');

      await provider.chat(const [
        {'role': 'user', 'content': 'Look up weather.'},
      ]);
      await provider.chat(const [
        {'role': 'user', 'content': 'Look up weather.'},
        {
          'role': 'assistant',
          'content': 'function result',
          'tool_calls': [
            {
              'id': 'client-call-id',
              'type': 'function',
              'function': {'name': 'lookup', 'arguments': '{"q":"weather"}'},
            },
          ],
        },
        {'role': 'tool', 'tool_call_id': 'client-call-id', 'content': 'sunny'},
        {'role': 'user', 'content': 'now explain'},
      ]);
      final functionCallPart = (connector.requestBody!['contents'] as List)
          .expand((message) => (message['parts'] as List).whereType<Map>())
          .firstWhere((part) => part['functionCall'] is Map);
      expect(functionCallPart['thoughtSignature'], 'function-call-signature');
    },
  );

  test(
    'Gemini preserves text and inline media order within one frame',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'gemini-mixed-content-account',
          connectorType: 'gemini',
          authType: 'api_key',
          displayName: 'Gemini mixed content',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'gemini-mixed-content-model',
              upstreamModelId: 'gemini-2.5-pro',
              displayName: 'Gemini mixed content model',
              capabilities: {'streaming': true},
            ),
          ],
        ),
        secret: 'test-api-key',
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'gemini-mixed-content-group',
          displayName: 'Gemini mixed content',
          members: const [
            LlmModelGroupMember(
              accountId: 'gemini-mixed-content-account',
              localModelId: 'gemini-mixed-content-model',
              upstreamModelId: 'gemini-2.5-pro',
            ),
          ],
        ),
      );
      final bytes = Uint8List.fromList([2, 4, 6]);
      final frame = jsonEncode({
        'candidates': [
          {
            'content': {
              'role': 'model',
              'parts': [
                {'text': 'before'},
                {
                  'inlineData': {
                    'mimeType': 'image/png',
                    'data': base64Encode(bytes),
                  },
                },
                {'text': 'after'},
              ],
            },
          },
        ],
      });
      final connector = _FakeConnectorClient(
        accounts,
        streamBody: Stream<List<int>>.value(utf8.encode('data: $frame\n\n')),
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'gemini-mixed-content-group',
        localModelId: 'gemini-mixed-content-model',
        endpointType: 'google.gemini.generate_content',
        saveMediaFile: (fileName, payload, {stableId}) async =>
            'attachments/$fileName',
      );

      final events = await provider.chatStream(const [
        {'role': 'user', 'content': 'Describe the image.'},
      ]).toList();

      final before = events.firstWhere((event) => event.text == 'before');
      final media = events.firstWhere(
        (event) => event.mediaAttachments?.isNotEmpty == true,
      );
      final after = events.firstWhere((event) => event.text == 'after');
      expect(before.contentOrder, lessThan(media.contentOrder!));
      expect(media.contentOrder, lessThan(after.contentOrder!));
    },
  );

  test('Gemini stream emits fileData media references', () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'gemini-file-reference-account',
        connectorType: 'gemini',
        authType: 'api_key',
        displayName: 'Gemini file reference',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'gemini-file-reference-model',
            upstreamModelId: 'gemini-2.5-pro',
            displayName: 'Gemini file reference model',
            capabilities: {'streaming': true},
          ),
        ],
      ),
      secret: 'test-api-key',
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'gemini-file-reference-group',
        displayName: 'Gemini file reference',
        members: const [
          LlmModelGroupMember(
            accountId: 'gemini-file-reference-account',
            localModelId: 'gemini-file-reference-model',
            upstreamModelId: 'gemini-2.5-pro',
          ),
        ],
      ),
    );
    final frame = jsonEncode({
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              {'text': 'primary answer'},
              {
                'fileData': {
                  'mimeType': 'video/mp4',
                  'fileUri': 'gs://bucket/generated-clip.mp4',
                },
              },
            ],
          },
        },
        {
          'index': 1,
          'content': {
            'role': 'model',
            'parts': [
              {'text': 'alternative answer'},
              {
                'fileData': {
                  'mimeType': 'video/mp4',
                  'fileUri': 'gs://bucket/alternative-clip.mp4',
                },
              },
            ],
          },
        },
      ],
    });
    final connector = _FakeConnectorClient(
      accounts,
      streamBody: Stream<List<int>>.value(utf8.encode('data: $frame\n\n')),
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: LlmRoutingStateStore(preferences: preferences),
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: connector,
        ),
      ),
      groupId: 'gemini-file-reference-group',
      localModelId: 'gemini-file-reference-model',
      endpointType: 'google.gemini.generate_content',
    );

    final events = await provider.chatStream(const [
      {'role': 'user', 'content': 'Create a clip.'},
    ]).toList();

    expect(events.map((event) => event.text).where((text) => text.isNotEmpty), [
      'primary answer',
    ]);
    final attachment =
        events.expand((event) => event.mediaAttachments ?? const []).single;
    expect(attachment.fileType, 'video');
    expect(attachment.mimeType, 'video/mp4');
    expect(attachment.storagePath, 'gs://bucket/generated-clip.mp4');
    expect(
      attachment.extraFields['stroom.mediaReference'],
      'gs://bucket/generated-clip.mp4',
    );
  });

  test(
    'streaming chat skips malformed OpenAI frames and keeps valid output',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'malformed-stream-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Malformed stream account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'malformed-stream-model',
              upstreamModelId: 'gpt-malformed-stream',
              displayName: 'Malformed stream model',
              capabilities: {'streaming': true},
            ),
          ],
        ),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'malformed-stream-group',
          displayName: 'Malformed stream group',
          members: const [
            LlmModelGroupMember(
              accountId: 'malformed-stream-account',
              localModelId: 'malformed-stream-model',
              upstreamModelId: 'gpt-malformed-stream',
            ),
          ],
        ),
      );
      final connector = _FakeConnectorClient(
        accounts,
        streamBody: Stream<List<int>>.value(
          utf8.encode(
            'data: {malformed json}\n\n'
            'data: {"choices":[{"delta":{"content":"survives"},"finish_reason":null}]}\n\n'
            'data: [DONE]\n\n',
          ),
        ),
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'malformed-stream-group',
        localModelId: 'malformed-stream-model',
        endpointType: 'openai',
      );

      final events = await provider.chatStream(const [
        {'role': 'user', 'content': 'hello'},
      ]).toList();

      expect(events.map((event) => event.text).join(), 'survives');
    },
  );

  for (final (
        contentType,
        connectorType,
        endpointType,
        contentBlock,
        requiredCapability,
      ) in [
    (
      'input_image',
      'openai-compatibility',
      'openai',
      <String, dynamic>{
        'type': 'input_image',
        'image_url': 'https://example.test/input.png',
      },
      'vision',
    ),
    (
      'output_image',
      'openai-compatibility',
      'openai',
      <String, dynamic>{
        'type': 'output_image',
        'image_url': 'https://example.test/output.png',
      },
      'vision',
    ),
    (
      'video_url',
      'openai-compatibility',
      'openai',
      <String, dynamic>{
        'type': 'video_url',
        'video_url': {'url': 'https://example.test/video.mp4'},
      },
      'vision',
    ),
    (
      'file',
      'openai-compatibility',
      'openai',
      <String, dynamic>{
        'type': 'file',
        'file': {
          'filename': 'report.pdf',
          'file_data': 'data:application/pdf;base64,cGRm',
        },
      },
      'vision',
    ),
    (
      'document',
      'claude',
      'anthropic',
      <String, dynamic>{
        'type': 'document',
        'source': {
          'type': 'base64',
          'media_type': 'application/pdf',
          'data': 'cGRm',
        },
      },
      'vision',
    ),
    (
      'output_audio',
      'openai-compatibility',
      'openai',
      <String, dynamic>{
        'type': 'output_audio',
        'output_audio': {'data': 'AQID', 'format': 'pcm16'},
      },
      'audio',
    ),
  ]) {
    test(
      '$contentType content routes to a $requiredCapability-capable member',
      () async {
        final preferences = _MemoryPreferences();
        final accounts = LlmAccountConnectorService(
          preferences: preferences,
          credentialStore: _MemoryCredentialStore(),
        );
        for (final (suffix, supportsVision) in [
          ('text', false),
          ('vision', true),
        ]) {
          final accountId = '$contentType-$suffix';
          await accounts.saveAccount(
            LlmAccount(
              id: accountId,
              connectorType: connectorType,
              authType: connectorType == 'claude' ? 'api_key' : 'none',
              displayName: accountId,
              status: LlmAccountStatus.ready,
              models: [
                LlmUpstreamModel(
                  id: '$accountId-model',
                  upstreamModelId: '$accountId-upstream',
                  displayName: accountId,
                  capabilities: {requiredCapability: supportsVision},
                ),
              ],
            ),
            secret: connectorType == 'claude' ? 'test-api-key' : null,
          );
        }
        await accounts.saveModelGroup(
          LlmModelGroup(
            id: 'multimodal-$contentType',
            displayName: 'Multimodal group',
            members: [
              LlmModelGroupMember(
                accountId: '$contentType-text',
                localModelId: 'multimodal-model',
                upstreamModelId: '$contentType-text-upstream',
              ),
              LlmModelGroupMember(
                accountId: '$contentType-vision',
                localModelId: 'multimodal-model',
                upstreamModelId: '$contentType-vision-upstream',
              ),
            ],
          ),
        );
        final connector = _FakeConnectorClient(accounts);
        final provider = LlmRoutedChatProvider(
          runtime: Future.value(
            LlmChatRoutingRuntime(
              accountService: accounts,
              routingService: LlmRoutingService(
                accountService: accounts,
                stateStore: LlmRoutingStateStore(preferences: preferences),
                concurrency: LlmConcurrencyReservations(),
              ),
              connectorClient: connector,
            ),
          ),
          groupId: 'multimodal-$contentType',
          localModelId: 'multimodal-model',
          endpointType: endpointType,
        );

        await provider.chat([
          {
            'role': 'user',
            'content': [contentBlock],
          },
        ]);

        expect(connector.requestedAccountIds, ['$contentType-vision']);
      },
    );
  }

  test('records response cost alongside connector token observations',
      () async {
    final preferences = _MemoryPreferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _MemoryCredentialStore(),
    );
    await accounts.saveAccount(
      LlmAccount(
        id: 'usage-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Usage account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'usage-model',
            upstreamModelId: 'gpt-usage',
            displayName: 'Usage model',
          ),
        ],
      ),
    );
    await accounts.saveModelGroup(
      LlmModelGroup(
        id: 'usage-group',
        displayName: 'Usage group',
        members: const [
          LlmModelGroupMember(
            accountId: 'usage-account',
            upstreamModelId: 'gpt-usage',
            localModelId: 'usage-model',
          ),
        ],
      ),
    );
    final stateStore = LlmRoutingStateStore(preferences: preferences);
    final observedAt = DateTime.utc(2026, 10, 18);
    final runtime = LlmChatRoutingRuntime(
      accountService: accounts,
      routingService: LlmRoutingService(
        accountService: accounts,
        stateStore: stateStore,
        concurrency: LlmConcurrencyReservations(),
      ),
      connectorClient: _FakeConnectorClient(
        accounts,
        responseBody: {
          'choices': [
            {
              'message': {'content': 'ok'},
            },
          ],
          'usage': {'prompt_tokens': 10, 'completion_tokens': 5, 'cost': 0.03},
        },
        observation: LlmConnectorObservation(
          requestUsage: const LlmMetricObservation.reported(
            15,
            unit: 'tokens',
            source: 'openai-compatibility',
          ),
          remainingQuota: LlmMetricObservation.reported(
            250,
            unit: 'credits',
            source: 'test.connector',
            observedAt: observedAt,
          ),
          quotaSignals: {
            'dailyRemainingPercent': LlmMetricObservation.reported(
              75,
              unit: 'percent',
              source: 'test.daily',
              observedAt: observedAt,
            ),
            'weeklyRemainingPercent': LlmMetricObservation.reported(
              40,
              unit: 'percent',
              source: 'test.weekly',
              observedAt: observedAt,
            ),
          },
        ),
      ),
    );
    final provider = LlmRoutedChatProvider(
      runtime: Future.value(runtime),
      groupId: 'usage-group',
      localModelId: 'usage-model',
      endpointType: 'openai',
    );

    await provider.chat(const [
      {'role': 'user', 'content': 'hello'},
    ]);

    final measurements = (await stateStore.load()).events.single.measurements;
    expect(
      measurements.where((item) => item.unit == 'tokens').single.value,
      15,
    );
    expect(measurements.where((item) => item.unit == 'usd').single.value, 0.03);

    Map<String, dynamic> storedAccountRecord() {
      final envelope = jsonDecode(
        preferences.values[LlmAccountMigrationService.accountsPreferenceKey]!,
      ) as Map;
      return Map<String, dynamic>.from(
        (envelope['items'] as List).single as Map,
      );
    }

    final savedAccount = storedAccountRecord();
    expect(savedAccount['remainingQuota']['value'], 250);
    expect(savedAccount['quotaSignals']['dailyRemainingPercent']['value'], 75);
    expect(savedAccount['usageByWindow']['day']['remaining']['value'], 75);
    expect(savedAccount['usageByWindow']['week']['remaining']['value'], 40);

    final unknownProvider = LlmRoutedChatProvider(
      runtime: Future.value(
        LlmChatRoutingRuntime(
          accountService: accounts,
          routingService: LlmRoutingService(
            accountService: accounts,
            stateStore: stateStore,
            concurrency: LlmConcurrencyReservations(),
          ),
          connectorClient: _FakeConnectorClient(accounts),
        ),
      ),
      groupId: 'usage-group',
      localModelId: 'usage-model',
      endpointType: 'openai',
    );
    await unknownProvider.chat(const [
      {'role': 'user', 'content': 'hello'},
    ]);
    final afterUnknownObservation = storedAccountRecord();
    expect(afterUnknownObservation['remainingQuota']['value'], 250);
    expect(
      afterUnknownObservation['quotaSignals']['dailyRemainingPercent']['value'],
      75,
    );
  });

  test(
    'persists quota reported only by the completed SSE observation',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'stream-quota-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Stream quota account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'stream-quota-model',
              upstreamModelId: 'gpt-stream-quota',
              displayName: 'Stream quota model',
              capabilities: {'streaming': true},
            ),
          ],
        ),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'stream-quota-group',
          displayName: 'Stream quota group',
          members: const [
            LlmModelGroupMember(
              accountId: 'stream-quota-account',
              upstreamModelId: 'gpt-stream-quota',
              localModelId: 'stream-quota-model',
            ),
          ],
        ),
      );
      final observedAt = DateTime.utc(2026, 10, 18);
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: _FakeConnectorClient(
              accounts,
              streamBody: Stream<List<int>>.value(
                utf8.encode('data: [DONE]\n\n'),
              ),
              completionObservation: Future.value(
                LlmConnectorObservation(
                  quotaSignals: {
                    'primaryRemainingPercent': LlmMetricObservation.reported(
                      62,
                      unit: 'percent',
                      source: 'test.stream',
                      observedAt: observedAt,
                    ),
                  },
                ),
              ),
            ),
          ),
        ),
        groupId: 'stream-quota-group',
        localModelId: 'stream-quota-model',
        endpointType: 'openai',
      );

      await provider.chatStream(const [
        {'role': 'user', 'content': 'hello'},
      ]).toList();

      final envelope = jsonDecode(
        preferences.values[LlmAccountMigrationService.accountsPreferenceKey]!,
      ) as Map;
      final savedAccount = Map<String, dynamic>.from(
        (envelope['items'] as List).single as Map,
      );
      expect(
        savedAccount['quotaSignals']['primaryRemainingPercent']['value'],
        62,
      );
    },
  );

  test(
    'persists header and completed quota when SSE fails without usage',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'failed-stream-quota-account',
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: 'Failed stream quota account',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'failed-stream-quota-model',
              upstreamModelId: 'gpt-failed-stream-quota',
              displayName: 'Failed stream quota model',
              capabilities: {'streaming': true},
            ),
          ],
        ),
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'failed-stream-quota-group',
          displayName: 'Failed stream quota group',
          members: const [
            LlmModelGroupMember(
              accountId: 'failed-stream-quota-account',
              upstreamModelId: 'gpt-failed-stream-quota',
              localModelId: 'failed-stream-quota-model',
            ),
          ],
        ),
      );
      final observedAt = DateTime.utc(2026, 10, 18);
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: _FakeConnectorClient(
              accounts,
              streamBody: Stream<List<int>>.value(
                utf8.encode(
                  'data: {"error":{"message":"slow down","code":"rate_limit_exceeded"}}\n\n',
                ),
              ),
              observation: LlmConnectorObservation(
                remainingQuota: LlmMetricObservation.reported(
                  320,
                  unit: 'credits',
                  source: 'test.headers',
                  observedAt: observedAt,
                ),
                quotaSignals: {
                  'headerRemainingPercent': LlmMetricObservation.reported(
                    80,
                    unit: 'percent',
                    source: 'test.headers',
                    observedAt: observedAt,
                  ),
                },
              ),
              completionObservation: Future.value(
                LlmConnectorObservation(
                  quotaSignals: {
                    'completedRemainingPercent': LlmMetricObservation.reported(
                      55,
                      unit: 'percent',
                      source: 'test.completed-stream',
                      observedAt: observedAt,
                    ),
                  },
                ),
              ),
            ),
          ),
        ),
        groupId: 'failed-stream-quota-group',
        localModelId: 'failed-stream-quota-model',
        endpointType: 'openai',
      );

      await expectLater(
        provider.chatStream(const [
          {'role': 'user', 'content': 'hello'},
        ]).toList(),
        throwsA(
          isA<AiGatewayRoutingException>().having(
            (error) => error.decisions.map((decision) => decision.reason),
            'decision reasons',
            contains('request_rateLimited'),
          ),
        ),
      );

      final envelope = jsonDecode(
        preferences.values[LlmAccountMigrationService.accountsPreferenceKey]!,
      ) as Map;
      final savedAccount = Map<String, dynamic>.from(
        (envelope['items'] as List).single as Map,
      );
      expect(savedAccount['remainingQuota']['value'], 320);
      expect(
        savedAccount['quotaSignals']['headerRemainingPercent']['value'],
        80,
      );
      expect(
        savedAccount['quotaSignals']['completedRemainingPercent']['value'],
        55,
      );
    },
  );
  test(
    'routes CLOVA accounts through native v3 and maps returned reasoning',
    () async {
      final preferences = _MemoryPreferences();
      final accounts = LlmAccountConnectorService(
        preferences: preferences,
        credentialStore: _MemoryCredentialStore(),
      );
      await accounts.saveAccount(
        LlmAccount(
          id: 'clova-account',
          connectorType: 'clova-studio',
          authType: 'api_key',
          displayName: 'CLOVA Studio',
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'clova-hcx-007',
              upstreamModelId: 'HCX-007',
              displayName: 'HCX-007',
              capabilities: {
                'chat': true,
                'streaming': true,
                'reasoning': true,
                'contextLength': 128000,
                'maxOutputTokens': 32768,
                'supportedApiProtocols': ['clova.studio.chat'],
              },
            ),
          ],
        ),
        secret: 'clova-secret',
      );
      await accounts.saveModelGroup(
        LlmModelGroup(
          id: 'clova-group',
          displayName: 'CLOVA',
          members: const [
            LlmModelGroupMember(
              accountId: 'clova-account',
              localModelId: 'clova-model',
              upstreamModelId: 'HCX-007',
            ),
          ],
        ),
      );
      final clovaFrames = <List<int>>[
        utf8.encode(
          'event: token\ndata: {"message":{"thinkingContent":"trace","content":"answer"}}\n\n',
        ),
        utf8.encode(
          'event: result\ndata: {"status":{"code":"20000"},"result":{"message":{"content":"answer"},"finishReason":"stop","usage":{"promptTokens":4,"completionTokens":2,"totalTokens":6}}}\n\n',
        ),
      ];
      final connector = _FakeConnectorClient(
        accounts,
        streamBodies: [
          Stream<List<int>>.fromIterable(clovaFrames),
          Stream<List<int>>.fromIterable(clovaFrames),
        ],
      );
      final provider = LlmRoutedChatProvider(
        runtime: Future.value(
          LlmChatRoutingRuntime(
            accountService: accounts,
            routingService: LlmRoutingService(
              accountService: accounts,
              stateStore: LlmRoutingStateStore(preferences: preferences),
              concurrency: LlmConcurrencyReservations(),
            ),
            connectorClient: connector,
          ),
        ),
        groupId: 'clova-group',
        localModelId: 'clova-model',
        endpointType: 'openai.chat_completions',
      );

      const messages = [
        {'role': 'user', 'content': 'Explain.'},
      ];
      final completion = await provider.chat(messages);
      expect(completion, 'answer');
      expect(
        ((provider.lastResponseData?['choices'] as List).first
            as Map)['message'],
        containsPair('reasoning_content', 'trace'),
      );
      final events = await provider.chatStream(messages).toList();

      expect(connector.requestedAccountIds, ['clova-account', 'clova-account']);
      expect(connector.requestedModelIds, ['HCX-007', 'HCX-007']);
      expect(connector.lastNativeFormat, 'clova');
      expect(connector.requestBody?['stream'], isTrue);
      expect(connector.requestBody?['messages'], [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': 'Explain.'},
          ],
        },
      ]);
      expect(
        events.where((event) => event.isReasoning).map((event) => event.text),
        ['trace'],
      );
      expect(
        events
            .where((event) => !event.isReasoning && event.text.isNotEmpty)
            .map((event) => event.text),
        ['answer'],
      );
    },
  );
}

class _FakeAuggieCliCall {
  final List<String> arguments;
  final bool runInShell;
  final String? workingDirectory;

  const _FakeAuggieCliCall(
    this.arguments,
    this.runInShell,
    this.workingDirectory,
  );
}

class _FakeAuggieCliLauncher implements AuggieCliProcessLauncher {
  final calls = <_FakeAuggieCliCall>[];
  final _processes = <AuggieCliProcess>[];

  void enqueue(AuggieCliProcess process) => _processes.add(process);

  @override
  Future<AuggieCliProcess> start(
    List<String> arguments, {
    required bool runInShell,
    String? workingDirectory,
  }) async {
    calls.add(_FakeAuggieCliCall(arguments, runInShell, workingDirectory));
    return _processes.removeAt(0);
  }
}

class _FakeAuggieCliProcess implements AuggieCliProcess {
  final String output;

  const _FakeAuggieCliProcess(this.output);

  @override
  Stream<List<int>> get stdout => Stream.value(utf8.encode(output));

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  Future<int> get exitCode async => 0;

  @override
  void writeStdin(List<int> bytes) {}

  @override
  Future<void> closeStdin() async {}

  @override
  Future<void> terminate({bool force = false}) async {}

  @override
  Future<void> dispose() async {}
}

class _FakeConnectorClient extends LlmConnectorHttpClient {
  _FakeConnectorClient(
    LlmAccountConnectorService accountService, {
    this.realtimeUri,
    this.responseBody,
    this.responseBodies,
    this.responseHeaders = const {},
    this.streamBody,
    this.streamBodies,
    LlmConnectorObservation? observation,
    this.completionObservation,
    this.failFirstRequestBeforeSend = false,
    this.firstRequestError,
  })  : observation = observation ?? LlmConnectorObservation(),
        super(accountService: accountService);

  final Uri? realtimeUri;
  final Object? responseBody;
  final List<Object?>? responseBodies;
  final Map<String, List<String>> responseHeaders;
  final Object? streamBody;
  final List<Object?>? streamBodies;
  final LlmConnectorObservation observation;
  final Future<LlmConnectorObservation>? completionObservation;
  final bool failFirstRequestBeforeSend;
  final LlmConnectorHttpException? firstRequestError;
  Map<String, dynamic>? requestBody;
  final requestedAccountIds = <String>[];
  final requestedModelIds = <String>[];
  final requestStarted = Completer<void>();
  CancelToken? lastCancelToken;
  String? lastNativeFormat;
  String? lastConversationId;

  @override
  Future<AiGatewayRealtimeSession> connectRealtime({
    required AiGatewayAccount account,
    required String modelId,
    CancelToken? cancelToken,
  }) {
    final uri = realtimeUri;
    if (uri == null) throw StateError('No Realtime test endpoint configured.');
    final providerId = AiGatewayRealtimeProtocol.providerForModel(
      account.connectorType,
      modelId,
    );
    if (providerId == null) {
      throw StateError('Unsupported test Realtime model.');
    }
    return AiGatewayRealtimeProtocol.connect(
      AiGatewayRealtimeConnectionOptions(
        providerId: providerId,
        uri: uri,
        headers: const {},
      ),
    );
  }

  @override
  Future<LlmConnectorResponse> request({
    required LlmAccount account,
    required String modelId,
    required Object? body,
    String? conversationId,
    bool stream = false,
    String? nativeFormat,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    Future<void> Function()? onRequestSent,
    Duration? connectTimeout,
    Duration? sendTimeout,
    Duration? receiveTimeout,
  }) async {
    requestedAccountIds.add(account.id);
    requestedModelIds.add(modelId);
    lastNativeFormat = nativeFormat;
    lastConversationId = conversationId;
    lastCancelToken = cancelToken;
    if (!requestStarted.isCompleted) requestStarted.complete();
    requestBody = Map<String, dynamic>.from(body! as Map);
    if (failFirstRequestBeforeSend && requestedAccountIds.length == 1) {
      throw const LlmConnectorHttpException(code: 'connection_error');
    }
    await onRequestSent?.call();
    if (requestedAccountIds.length == 1 && firstRequestError != null) {
      throw firstRequestError!;
    }
    final requestStreamBody = streamBodies == null
        ? streamBody
        : streamBodies![requestedAccountIds.length - 1];
    final response = responseBodies == null
        ? responseBody ??
            (account.connectorType == 'claude'
                ? {
                    'content': [
                      {'type': 'text', 'text': 'ok'},
                    ],
                  }
                : {
                    'choices': [
                      {
                        'message': {'content': 'ok'},
                      },
                    ],
                  })
        : responseBodies![requestedAccountIds.length - 1];
    return LlmConnectorResponse(
      statusCode: 200,
      headers: responseHeaders,
      body: stream ? requestStreamBody : response,
      observation: observation,
      completedObservation: stream ? completionObservation : null,
    );
  }
}

class _HttpExceptionWithHeaders extends LlmConnectorHttpException {
  const _HttpExceptionWithHeaders({
    required super.statusCode,
    required super.code,
    required super.headers,
  });
}

class _MemoryPreferences implements LlmAccountPreferences {
  final Map<String, String> values = {};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<bool> remove(String key) async => values.remove(key) != null;

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }
}

class _MemoryCredentialStore implements LlmCredentialStore {
  final values = <String, String>{};

  @override
  Future<void> delete(String reference) async {
    values.remove(reference);
  }

  @override
  Future<String?> read(String reference) async => values[reference];

  Future<void> Function()? beforeWrite;

  @override
  Future<void> write(String reference, String value) async {
    await beforeWrite?.call();
    values[reference] = value;
  }
}

class _FakeCodexProcessLauncher implements CodexAppServerProcessLauncher {
  @override
  Future<CodexAppServerProcess> start(CodexAppServerLaunch launch) async =>
      _FakeCodexProcess();
}

class _FakeCodexProcess implements CodexAppServerProcess {
  final _exitCode = Completer<int>();

  @override
  Stream<List<int>> get stdout => const Stream.empty();

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  Future<int> get exitCode => _exitCode.future;

  @override
  Future<void> terminate({bool force = false}) async {
    if (!_exitCode.isCompleted) _exitCode.complete(0);
  }
}

class _FakeCodexSocketConnector implements CodexAppServerSocketConnector {
  final Object? accountReadResult;

  _FakeCodexSocketConnector({this.accountReadResult});

  @override
  Future<CodexAppServerSocket> connect(Uri uri, String capabilityToken) async {
    final socket = _FakeCodexSocket();
    socket.onSend = (message) {
      final frame = jsonDecode(message) as Map<String, dynamic>;
      final method = frame['method'];
      final id = frame['id'];
      if (method == null || id is! int) return;
      switch (method) {
        case 'initialize':
          socket.receive({'jsonrpc': '2.0', 'id': id, 'result': {}});
        case 'account/read':
          socket.receive({
            'jsonrpc': '2.0',
            'id': id,
            'result': accountReadResult ??
                {
                  'account': {'type': 'chatgpt'},
                },
          });
        case 'thread/start':
          socket.receive({
            'jsonrpc': '2.0',
            'id': id,
            'result': {
              'thread': {'id': 'local-thread'},
            },
          });
        case 'turn/start':
          socket.receive({'jsonrpc': '2.0', 'id': id, 'result': {}});
          socket.receive({
            'jsonrpc': '2.0',
            'method': 'item/agentMessage/delta',
            'params': {'delta': 'Local Codex reply'},
          });
          socket.receive({
            'jsonrpc': '2.0',
            'method': 'turn/completed',
            'params': {
              'turn': {
                'status': 'completed',
                'usage': {'input_tokens': 1},
              },
            },
          });
      }
    };
    return socket;
  }
}

class _SseAdapter implements HttpClientAdapter {
  final List<String> chunks;
  final bool captureBody;
  String? lastBody;
  var requestCount = 0;
  RequestOptions? lastRequest;

  final String contentType;
  _SseAdapter(
    this.chunks, {
    this.captureBody = false,
    this.contentType = 'text/event-stream',
  });

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (captureBody) {
      lastBody = await utf8.decoder.bind(requestStream!).join();
    }
    requestCount++;
    lastRequest = options;
    return ResponseBody(
      Stream.fromIterable(
          chunks.map((chunk) => Uint8List.fromList(utf8.encode(chunk)))),
      200,
      headers: {
        'content-type': [contentType]
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeCodexSocket implements CodexAppServerSocket {
  final _incoming = StreamController<Object?>();
  void Function(String message)? onSend;

  @override
  Stream<Object?> get messages => _incoming.stream;

  @override
  void send(String message) => onSend?.call(message);

  void receive(Map<String, dynamic> message) =>
      _incoming.add(jsonEncode(message));

  @override
  Future<void> close() => _incoming.close();
}
