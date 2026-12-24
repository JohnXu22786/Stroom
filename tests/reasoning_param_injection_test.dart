import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/ai_stream_event.dart';
import 'package:stroom/providers/chat_api_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_service.dart';

/// Mock provider that captures the request body for inspection.
class _MockProvider extends BaseChatProvider {
  @override
  Map<String, dynamic>? lastRequestBody;

  @override
  String get name => 'Mock';

  @override
  List<String> get supportedModelIds => [];

  @override
  Map<String, dynamic> get defaultParams => {
        'model': 'test',
        'max_tokens': 4096,
        'temperature': 0.7,
      };

  @override
  Future<String> chat(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = 'medium',
    CancelToken? cancelToken,
    Map<String, dynamic>? extraParams,
    String? system,
  }) async {
    throw UnimplementedError();
  }

  @override
  Stream<AIStreamEvent> chatStream(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = 'medium',
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? extraParams,
    CancelToken? cancelToken,
    String? system,
  }) async* {
    lastRequestBody = {
      'model': model ?? defaultParams['model'],
      'messages': messages,
      'max_tokens': maxTokens ?? defaultParams['max_tokens'],
      'temperature': temperature ?? defaultParams['temperature'],
      'stream': true,
      if (extraParams != null) ...extraParams,
    };
    yield AIStreamEvent('');
  }
}

void main() {
  group('reasoning params with ReasoningParam model', () {
    test('provider effort params work without injecting a reasoning toggle',
        () async {
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
      );
      final providerConfig = ProviderConfigItem(
        providerName: 'Test provider',
        reasoningParams: [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'high'],
          ),
          ReasoningParam(
            paramName: 'thinking.budget',
            options: ['1024', '4096'],
          ),
        ],
      );
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream(
        'Hi',
        history: [],
        reasoning: true,
        reasoningParamValues: {
          'reasoning_effort': 'high',
          'thinking.budget': '4096',
        },
      )) {}

      final body = provider.lastRequestBody!;
      expect(body['reasoning_effort'], 'high');
      expect(body['thinking'], {'budget': '4096'});
    });

    test('reasoning toggle sends onValue when global toggle is ON', () async {
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _
          in service.sendStream('Hi', history: [], reasoning: true)) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      expect(body!['thinking']['type'], 'enabled');
    });

    test('reasoning toggle is omitted when global toggle is OFF', () async {
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _
          in service.sendStream('Hi', history: [], reasoning: false)) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      expect(body!.containsKey('thinking'), isFalse);
    });

    test(
        'additional enabled params sent with selected values when reasoning ON',
        () async {
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'reasoning_effort',
            options: ['low', 'medium', 'high'],
            enabled: true,
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _ in service.sendStream('Hi',
          history: [],
          reasoning: true,
          reasoningParamValues: {
            'reasoning_effort': 'high',
          })) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      // Toggle always sent
      expect(body!['thinking']['type'], 'enabled');
      // Enabled additional param sent
      expect(body['reasoning_effort'], 'high');
    });

    test(
        'config-disabled param with a selected value is sent (panel activation '
        'is the runtime on/off)', () async {
      // 配置里的 enabled 只是新建参数的默认状态；聊天面板切换通过
      // 写入/移除已选值生效，因此有已选值即发送（激活状态可跨重启保留）。
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'reasoning_effort',
            options: ['low', 'medium', 'high'],
            enabled: false,
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _ in service.sendStream('Hi',
          history: [],
          reasoning: true,
          reasoningParamValues: {
            'reasoning_effort': 'high',
          })) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      // Toggle always sent
      expect(body!['thinking']['type'], 'enabled');
      // Panel-activated param IS sent (value present)
      expect(body['reasoning_effort'], 'high');
    });

    test('additional params not sent when global toggle is OFF', () async {
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'reasoning_effort',
            options: ['low', 'medium', 'high'],
            enabled: true,
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _ in service.sendStream('Hi',
          history: [],
          reasoning: false,
          reasoningParamValues: {
            'reasoning_effort': 'high',
          })) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      // Disabled toggle and additional reasoning params are omitted.
      expect(body!.containsKey('thinking'), isFalse);
      // Additional params NOT sent when global toggle is OFF
      expect(body.containsKey('reasoning_effort'), false);
    });

    test('empty reasoning params sends nothing extra', () async {
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _
          in service.sendStream('Hi', history: [], reasoning: true)) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      expect(body!.containsKey('thinking'), false);
    });

    test(
        'name-only effort param (no options) is NOT sent even with a stale '
        'value in the map', () async {
      // 模型删除全部选项后，map 中残留的旧值不得注入请求：面板开关
      // 已显示灰色不可用，请求必须与之保持一致。
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: [],
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _ in service.sendStream('Hi',
          history: [],
          reasoning: true,
          reasoningParamValues: {
            'reasoning_effort': 'high', // stale value from before
          })) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      // Toggle still sent (it is usable)
      expect(body!['thinking']['type'], 'enabled');
      // Stale effort value NOT sent
      expect(body.containsKey('reasoning_effort'), false);
    });

    test(
        'boolean effort param with empty options IS sent (switch is the '
        'value)', () async {
      // 布尔类型无选项值但开关即值：与面板可用状态一致，值照常发送。
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'thinking.enabled',
            isEffortParam: true,
            type: 'boolean',
            options: [],
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _ in service.sendStream('Hi',
          history: [],
          reasoning: true,
          reasoningParamValues: {
            'thinking.enabled': 'true',
          })) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      expect(body!['thinking']['type'], 'enabled');
      expect(body['thinking']['enabled'], true);
    });

    test('supports Anthropic thinking format via reasoning selections',
        () async {
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Claude',
        modelId: 'claude-sonnet-4-6',
        typeConfig: {'context': 128000},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'thinking.budget_tokens',
            options: ['10000', '20000', '32000'],
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _ in service.sendStream('Hi',
          history: [],
          reasoning: true,
          reasoningParamValues: {
            'thinking.budget_tokens': '10000',
          })) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      expect(body!['thinking']['type'], 'enabled');
      expect(body['thinking']['budget_tokens'], '10000');
    });

    test('supports Google Gemini deep nesting format via reasoning selections',
        () async {
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Gemini',
        modelId: 'gemini-3-pro',
        typeConfig: {'context': 128000},
        reasoningParams: [
          ReasoningParam(
            paramName: 'config.thinkingConfig.thinkingLevel',
            isReasoningToggle: true,
            onValue: 'HIGH',
            offValue: 'LOW',
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _ in service.sendStream('Hi',
          history: [], reasoning: true, reasoningParamValues: {})) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      expect(body!['config']['thinkingConfig']['thinkingLevel'], 'HIGH');
    });

    test('single-value options (e.g. only max) work correctly', () async {
      final provider = _MockProvider();
      final modelConfig = ModelConfig(
        name: 'Test',
        modelId: 'test-model',
        typeConfig: {'context': 4096},
        reasoningParams: [
          ReasoningParam(
            paramName: 'thinking.type',
            isReasoningToggle: true,
            onValue: 'enabled',
            offValue: 'disabled',
          ),
          ReasoningParam(
            paramName: 'thinking.budget_tokens',
            options: ['max'],
            enabled: true,
          ),
        ],
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      await for (final _ in service.sendStream('Hi',
          history: [],
          reasoning: true,
          reasoningParamValues: {
            'thinking.budget_tokens': 'max',
          })) {}

      final body = provider.lastRequestBody;
      expect(body, isNotNull);
      expect(body!['thinking']['type'], 'enabled');
      expect(body['thinking']['budget_tokens'], 'max');
    });
  });
}
