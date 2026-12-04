import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/chat_event.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/llm_account.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/providers/llm_routed_chat_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/llm_account_migration_service.dart';
import 'package:stroom/services/llm_chat_runtime.dart';
import 'package:stroom/services/llm_connector_http_client.dart';
import 'package:stroom/services/llm_connector_service.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/services/llm_routing_service.dart';

class _Preferences implements LlmAccountPreferences {
  final values = <String, String>{};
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

class _Credentials implements LlmCredentialStore {
  final values = <String, String>{};
  @override
  Future<void> delete(String reference) async => values.remove(reference);
  @override
  Future<String?> read(String reference) async => values[reference];
  @override
  Future<void> write(String reference, String value) async {
    values[reference] = value;
  }
}

class _Connector extends LlmConnectorHttpClient {
  _Connector(LlmAccountConnectorService accountService)
      : super(accountService: accountService);
  final accountIds = <String>[];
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
    accountIds.add(account.id);
    await onRequestSent?.call();
    final frame = accountIds.length == 1
        ? 'data: {"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{}"}}]},"finish_reason":null}]}\n\n'
            'data: {"choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}\n\n'
        : 'data: {"choices":[{"index":0,"delta":{"content":"done"},"finish_reason":null}]}\n\n';
    return LlmConnectorResponse(
      statusCode: 200,
      headers: const {},
      body: Stream<List<int>>.value(utf8.encode('$frame' 'data: [DONE]\n\n')),
      observation: LlmConnectorObservation(),
    );
  }
}

void main() {
  test('account choice covers tool requests and clears for the next turn',
      () async {
    final preferences = _Preferences();
    final accounts = LlmAccountConnectorService(
      preferences: preferences,
      credentialStore: _Credentials(),
    );
    for (final id in ['a', 'b']) {
      await accounts.saveAccount(
        LlmAccount(
          id: id,
          connectorType: 'openai-compatibility',
          authType: 'none',
          displayName: id,
          status: LlmAccountStatus.ready,
          models: const [
            LlmUpstreamModel(
              id: 'model',
              upstreamModelId: 'upstream',
              displayName: 'model',
              capabilities: {'chat': true, 'streaming': true, 'tools': true},
            ),
          ],
        ),
      );
    }
    await accounts.saveModelGroup(LlmModelGroup(
      id: 'group',
      displayName: 'group',
      members: const [
        LlmModelGroupMember(
            accountId: 'a', localModelId: 'model', upstreamModelId: 'upstream'),
        LlmModelGroupMember(
            accountId: 'b', localModelId: 'model', upstreamModelId: 'upstream'),
      ],
    ));
    final connector = _Connector(accounts);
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
      groupId: 'group',
      localModelId: 'model',
      endpointType: 'openai',
    );
    final service = ChatService(
      provider: provider,
      modelConfig: ModelConfig(name: 'model', modelId: 'upstream'),
    );
    addTearDown(service.dispose);
    const tool = ToolDefinition(
      name: 'lookup',
      description: 'lookup',
      parameters: {'type': 'object', 'properties': {}},
    );
    ChatService.registerTool(tool, (_) => 'result');
    service.selectRoutedAccountForNextRequest('b');
    final events = await service.sendStreamWithTools(
      'first',
      history: [ChatMessage(role: 'user', content: 'first')],
      tools: [tool],
    ).toList();
    expect(events.whereType<ToolCallStartEvent>(), hasLength(1));
    expect(connector.accountIds, ['b', 'b']);

    await service.sendStreamWithTools(
      'second',
      history: [ChatMessage(role: 'user', content: 'second')],
    ).toList();
    expect(connector.accountIds, ['b', 'b', 'a']);
  });
}
