part of 'chat_service_request_test.dart';

void chatServiceRequestGroup4() {
  group('OpenAICompatibleChatProvider.buildBody - parameter ordering', () {
    late OpenAICompatibleChatProvider provider;

    setUp(() {
      provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.com/v1/chat/completions',
        apiKey: 'sk-test-key',
        name: 'Test Provider',
      );
    });

    test('extraParams spread at the END of body', () {
      final body = provider.buildBody(
        [
          {'role': 'user', 'content': 'Hi'}
        ],
        model: 'test-model',
        maxTokens: 1024,
        temperature: 0.5,
        stream: true,
        extraParams: {
          'custom_param': 'value1',
          'top_p': 0.9,
        },
      );

      final keys = body.keys.toList();
      final modelIdx = keys.indexOf('model');
      final messagesIdx = keys.indexOf('messages');
      final maxTokensIdx = keys.indexOf('max_tokens');
      final streamIdx = keys.indexOf('stream');
      final customParamIdx = keys.indexOf('custom_param');
      final topPIdx = keys.indexOf('top_p');

      // custom_param and top_p should come after standard params
      expect(customParamIdx, greaterThan(modelIdx));
      expect(customParamIdx, greaterThan(messagesIdx));
      expect(customParamIdx, greaterThan(maxTokensIdx));
      expect(topPIdx, greaterThan(streamIdx));
    });

    test('extraParams keys override standard params (by key name)', () {
      // If an extraParam has the same key as a standard param,
      // the extraParam value wins (since it's spread after)
      final body = provider.buildBody(
        [
          {'role': 'user', 'content': 'Hi'}
        ],
        model: 'test-model',
        temperature: 0.5,
        extraParams: {
          'temperature': 0.9, // override
        },
      );

      expect(body['temperature'], equals(0.9),
          reason: 'extraParams spread at end should override standard params');
    });
  });

  group('ChatService setAssistantSettings integration', () {
    test(
        'assistant settings override model temperature when enableTemperature is true',
        () async {
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {
          'context': 4096,
          'enableTemperature': true,
          'temperature': 0.3,
        },
      );

      final provider = _CapturingProvider();
      final service = ChatService(provider: provider, modelConfig: modelConfig);
      service.setAssistantSettings(AssistantSettings(
        enableTemperature: true,
        temperature: 0.9,
      ));

      final events = <dynamic>[];
      provider.reset();
      await for (final event in service.sendStream('Hi', history: [])) {
        events.add(event);
      }

      // Assistant override should take precedence over model config
      expect(provider.capturedTemperature, closeTo(0.9, 0.001));
    });

    test(
        'assistant settings do NOT send max_tokens when enableMaxTokens is false',
        () async {
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {
          'context': 4096,
          'enableMaxTokens': false,
        },
      );

      final provider = _CapturingProvider();
      final service = ChatService(provider: provider, modelConfig: modelConfig);
      service.setAssistantSettings(AssistantSettings(
        enableMaxTokens: false,
        maxTokens: 1024,
      ));

      final events = <dynamic>[];
      provider.reset();
      await for (final event in service.sendStream('Hi', history: [])) {
        events.add(event);
      }

      // Neither model nor assistant has max_tokens enabled - should be null
      expect(provider.capturedMaxTokens, isNull,
          reason:
              'max_tokens should be null when both model and assistant toggles are OFF');
    });
  });

  test('built-in generation params are protocol-aware in generated bodies',
      () async {
    Future<Map<String, dynamic>> bodyFor(
      String endpointType, {
      ChatProtocol? protocol,
    }) async {
      final providerConfig = ProviderConfigItem(
        providerName: 'Test',
        endpointType: endpointType,
        customParams: [
          CustomParam(paramName: 'vendor_mode', defaultValue: 'enabled'),
        ],
        typeConfig: {
          'frequencyPenalty': 0.2,
          'enableFrequencyPenalty': true,
          'presencePenalty': 0.1,
          'enablePresencePenalty': true,
          'seed': 123,
          'enableSeed': true,
          'topP': 0.8,
          'enableTopP': true,
        },
      );
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test model',
        typeConfig: {
          'frequencyPenalty': 0.4,
          'enableFrequencyPenalty': true,
          'presencePenalty': 0.3,
          'enablePresencePenalty': true,
          'seed': 456,
          'enableSeed': true,
          'topP': 0.9,
          'enableTopP': true,
        },
      );
      final capture = _ParamCaptureProvider();
      final service = ChatService(
        provider: capture,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
        endpointType: endpointType,
        protocol: protocol,
      );
      await for (final _ in service.sendStream('Hi', history: [])) {}

      final extraParams = capture.capturedExtraParams;
      final effectiveEndpointType = protocol?.name ?? endpointType;
      if (effectiveEndpointType == 'anthropic') {
        return AnthropicChatProvider(
          baseUrl: 'https://api.example.test/v1/messages',
          apiKey: 'test-key',
        ).buildBody(const [], model: 'test-model', extraParams: extraParams);
      }
      return OpenAICompatibleChatProvider(
        baseUrl: effectiveEndpointType == 'responses'
            ? 'https://api.example.test/v1/responses'
            : 'https://api.example.test/v1/chat/completions',
        apiKey: 'test-key',
        endpointType: effectiveEndpointType,
      ).buildBody(const [], model: 'test-model', extraParams: extraParams);
    }

    for (final endpointType in ['responses', 'anthropic']) {
      final body = await bodyFor(endpointType);
      expect(body['top_p'], 0.9, reason: '$endpointType keeps supported top_p');
      expect(body['vendor_mode'], 'enabled',
          reason: '$endpointType keeps explicit custom provider params');
      for (final key in ['frequency_penalty', 'presence_penalty', 'seed']) {
        expect(body, isNot(contains(key)),
            reason: '$endpointType must omit unsupported $key');
      }
    }

    final chatCompletionsBody = await bodyFor('openai');
    expect(chatCompletionsBody['top_p'], 0.9);
    expect(chatCompletionsBody['frequency_penalty'], 0.4);
    expect(chatCompletionsBody['presence_penalty'], 0.3);
    expect(chatCompletionsBody['seed'], 456);

    final overriddenResponsesBody = await bodyFor(
      'openai',
      protocol: const ResponsesProtocol(),
    );
    for (final key in ['frequency_penalty', 'presence_penalty', 'seed']) {
      expect(overriddenResponsesBody, isNot(contains(key)));
    }
  });

  test('disabled provider and model built-in params are omitted', () async {
    final providerConfig = ProviderConfigItem(
      providerName: 'Test',
      endpointType: 'openai',
      typeConfig: {
        'topP': 0.7,
        'enableTopP': false,
        'frequencyPenalty': 0.2,
        'enableFrequencyPenalty': false,
        'presencePenalty': 0.3,
        'enablePresencePenalty': false,
        'seed': 123,
        'enableSeed': false,
      },
    );
    final modelConfig = ModelConfig(
      modelId: 'test-model',
      name: 'Test model',
      typeConfig: {
        'topP': 0.8,
        'frequencyPenalty': 0.4,
        'presencePenalty': 0.5,
        'seed': 456,
      },
    );
    final capture = _ParamCaptureProvider();
    final service = ChatService(
      provider: capture,
      modelConfig: modelConfig,
      providerConfig: providerConfig,
    );

    await for (final _ in service.sendStream('Hi', history: [])) {}

    for (final key in [
      'top_p',
      'frequency_penalty',
      'presence_penalty',
      'seed'
    ]) {
      expect(capture.capturedExtraParams, isNot(contains(key)),
          reason: 'disabled provider/model built-in $key must be omitted');
    }
  });

  // ====================================================================
  // From chat_service_extra_params_test.dart
  // ====================================================================

  group('ChatService._buildExtraParams - LLM params from typeConfig', () {
    late _ParamCaptureProvider provider;
    late ModelConfig modelConfig;

    setUp(() {
      provider = _ParamCaptureProvider();
    });

    test(
        'includes temperature, top_p, frequency_penalty, presence_penalty, seed from typeConfig',
        () async {
      modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {
          'context': 8192,
          'temperature': 0.5,
          'enableTemperature': true,
          'topP': 0.95,
          'enableTopP': true,
          'frequencyPenalty': 0.2,
          'enableFrequencyPenalty': true,
          'presencePenalty': 0.1,
          'enablePresencePenalty': true,
          'seed': 12345,
          'enableSeed': true,
        },
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      final events = <dynamic>[];
      await for (final event in service.sendStream('Hi', history: [])) {
        events.add(event);
      }

      expect(provider.capturedExtraParams, isNotNull);
      expect(provider.capturedExtraParams!['top_p'], closeTo(0.95, 0.001));
      expect(provider.capturedExtraParams!['frequency_penalty'],
          closeTo(0.2, 0.001));
      expect(provider.capturedExtraParams!['presence_penalty'],
          closeTo(0.1, 0.001));
      expect(provider.capturedExtraParams!['seed'], equals(12345));
    });

    test('top_p defaults to not present when not in typeConfig', () async {
      modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {
          'context': 4096,
          'temperature': 0.7,
        },
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      final events = <dynamic>[];
      await for (final event in service.sendStream('Hi', history: [])) {
        events.add(event);
      }

      expect(provider.capturedExtraParams, isNotNull);
      expect(provider.capturedExtraParams!.containsKey('top_p'), isFalse);
      expect(provider.capturedExtraParams!.containsKey('frequency_penalty'),
          isFalse);
      expect(provider.capturedExtraParams!.containsKey('presence_penalty'),
          isFalse);
      expect(provider.capturedExtraParams!.containsKey('seed'), isFalse);
    });

    test(
        'temperature is read from typeConfig and passed directly when toggle is on',
        () async {
      modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {
          'context': 4096,
          'enableTemperature': true,
          'temperature': 0.3,
        },
      );

      final service = ChatService(provider: provider, modelConfig: modelConfig);

      final events = <dynamic>[];
      await for (final event in service.sendStream('Hi', history: [])) {
        events.add(event);
      }

      // Temperature is passed directly when toggle is on, not via extraParams
      expect(provider.capturedTemperature, closeTo(0.3, 0.001));
    });
  });

  // ====================================================================
  // From chat_service_provider_json_param_test.dart
  // ====================================================================

  group('Provider-level JSON custom param serialization', () {
    test(
        'provider-level JSON custom param with complex nested JSON is sent as raw object',
        () async {
      // Simulate what a user would configure for an OpenRouter provider
      // where they need to pass: {"order": ["deepinfra", "stepfun/fp8"]}
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        host: 'https://openrouter.ai/api/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(
            paramName: 'provider',
            defaultValue: '{"order": ["deepinfra", "stepfun/fp8"]}',
            type: 'json',
          ),
        ],
      );

      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
      );

      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      // Check that extraParams contains the parsed Map
      final extraParams = provider.capturedExtraParams;
      expect(extraParams, isNotNull);
      expect(extraParams!['provider'], isA<Map>(),
          reason: 'provider should be a Map in extraParams');
      expect((extraParams['provider'] as Map)['order'], isA<List>(),
          reason: 'provider.order should be a List in extraParams');
      expect((extraParams['provider'] as Map)['order'],
          equals(['deepinfra', 'stepfun/fp8']),
          reason: 'provider.order should contain the correct values');

      // Check that the jsonEncode'd body has the raw JSON object
      final jsonBody = provider.capturedJsonBody;
      expect(jsonBody, isNotNull);

      final parsedBody = jsonDecode(jsonBody!) as Map<String, dynamic>;
      final providerField = parsedBody['provider'];
      expect(providerField, isA<Map>(),
          reason:
              'provider should be a Map in the final JSON body, not a String');
      expect((providerField as Map)['order'], isA<List>(),
          reason: 'provider.order should be a List in the final JSON body');
      expect(providerField['order'], equals(['deepinfra', 'stepfun/fp8']));

      // CRITICAL: Ensure the value is NOT a string
      expect(providerField is String, isFalse,
          reason: 'provider MUST NOT be a string in the JSON body');
    });

    test('provider-level JSON param with provider field override still works',
        () async {
      // Test that using custom param name "provider" works correctly
      // even though it's a common field name
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        host: 'https://openrouter.ai/api/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(
            paramName: 'provider',
            defaultValue: '{"order": ["DeepInfra", "StepFun"]}',
            type: 'json',
          ),
        ],
      );

      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
      );

      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final jsonBody = provider.capturedJsonBody;
      expect(jsonBody, isNotNull);

      final parsedBody = jsonDecode(jsonBody!) as Map<String, dynamic>;
      final providerField = parsedBody['provider'];
      expect(providerField, isA<Map>(),
          reason:
              'provider should be a Map in the final JSON body, not a String');
      expect((providerField as Map)['order'], equals(['DeepInfra', 'StepFun']));
    });

    test('both provider-level and model-level JSON params work together',
        () async {
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        host: 'https://openrouter.ai/api/v1',
        key: 'sk-test',
        customParams: [
          CustomParam(
            paramName: 'provider',
            defaultValue: '{"order": ["deepinfra", "stepfun/fp8"]}',
            type: 'json',
          ),
        ],
      );

      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'response_format',
            defaultValue: '{"type": "json_object"}',
            type: 'json',
          ),
        ],
      );

      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final jsonBody = provider.capturedJsonBody;
      expect(jsonBody, isNotNull);

      final parsedBody = jsonDecode(jsonBody!) as Map<String, dynamic>;

      // Check provider field
      final providerField = parsedBody['provider'];
      expect(providerField, isA<Map>(),
          reason: 'provider should be a Map in the final JSON body');
      expect((providerField as Map)['order'],
          equals(['deepinfra', 'stepfun/fp8']));

      // Check response_format field
      final responseFormat = parsedBody['response_format'];
      expect(responseFormat, isA<Map>(),
          reason: 'response_format should be a Map in the final JSON body');
      expect((responseFormat as Map)['type'], equals('json_object'));
    });

    test('model JSON object overrides provider JSON object with same name',
        () async {
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        customParams: [
          CustomParam(
            paramName: 'options',
            defaultValue: '{"mode":"provider","provider_only":true}',
            type: 'json',
          ),
          CustomParam(
            paramName: 'fallback',
            defaultValue: '{"mode":"provider"}',
            type: 'json',
          ),
        ],
      );
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'options',
            defaultValue: '{"mode":"model","model_only":true}',
            type: 'json',
          ),
          CustomParam(
            paramName: 'fallback',
            defaultValue: '["model"]',
            type: 'json',
          ),
        ],
      );
      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final parsedBody = jsonDecode(provider.capturedJsonBody!) as Map;
      expect(
        parsedBody['options'],
        equals({'mode': 'model', 'model_only': true}),
      );
      expect(parsedBody['fallback'], equals(['model']));
    });

    test('model string overrides provider JSON object with same name',
        () async {
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        customParams: [
          CustomParam(
            paramName: 'options',
            defaultValue: '{"mode":"provider"}',
            type: 'json',
          ),
        ],
      );
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(paramName: 'options', defaultValue: 'model-value'),
        ],
      );
      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final parsedBody = jsonDecode(provider.capturedJsonBody!) as Map;
      expect(parsedBody['options'], equals('model-value'));
    });

    test('model number overrides provider JSON object with same name',
        () async {
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        customParams: [
          CustomParam(
            paramName: 'options',
            defaultValue: '{"mode":"provider"}',
            type: 'json',
          ),
        ],
      );
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'options',
            defaultValue: '7.5',
            type: 'number',
          ),
        ],
      );
      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final parsedBody = jsonDecode(provider.capturedJsonBody!) as Map;
      expect(parsedBody['options'], equals(7.5));
    });

    test('model boolean overrides provider JSON object with same name',
        () async {
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        customParams: [
          CustomParam(
            paramName: 'options',
            defaultValue: '{"mode":"provider"}',
            type: 'json',
          ),
        ],
      );
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
        customParams: [
          CustomParam(
            paramName: 'options',
            defaultValue: 'true',
            type: 'boolean',
          ),
        ],
      );
      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final parsedBody = jsonDecode(provider.capturedJsonBody!) as Map;
      expect(parsedBody['options'], isTrue);
    });

    test(
        'dotted provider param before JSON object preserves object fields and wins collisions',
        () async {
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        customParams: [
          CustomParam(
            paramName: 'provider.sort',
            defaultValue: 'path-value',
          ),
          CustomParam(
            paramName: 'provider',
            defaultValue:
                '{"sort":"object-value","order":["deepinfra"],"allow_fallbacks":true}',
            type: 'json',
          ),
        ],
      );
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
      );
      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final providerField = provider.capturedExtraParams!['provider'] as Map;
      expect(providerField['sort'], equals('path-value'));
      expect(providerField['order'], equals(['deepinfra']));
      expect(providerField['allow_fallbacks'], isTrue);
    });

    test(
        'JSON object before dotted provider param preserves object fields and lets path win collisions',
        () async {
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        customParams: [
          CustomParam(
            paramName: 'provider',
            defaultValue:
                '{"sort":"object-value","order":["deepinfra"],"allow_fallbacks":true}',
            type: 'json',
          ),
          CustomParam(
            paramName: 'provider.sort',
            defaultValue: 'path-value',
          ),
        ],
      );
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
      );
      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final providerField = provider.capturedExtraParams!['provider'] as Map;
      expect(providerField['sort'], equals('path-value'));
      expect(providerField['order'], equals(['deepinfra']));
      expect(providerField['allow_fallbacks'], isTrue);
    });

    test(
        'nested JSON provider parent before dotted descendant preserves both fields',
        () async {
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        customParams: [
          CustomParam(
            paramName: 'provider.sort',
            defaultValue: '{"direction":"asc","enabled":true}',
            type: 'json',
          ),
          CustomParam(
            paramName: 'provider.sort.direction',
            defaultValue: 'desc',
          ),
        ],
      );
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
      );
      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final providerField = provider.capturedExtraParams!['provider'] as Map;
      final sort = providerField['sort'] as Map;
      expect(sort['direction'], equals('desc'));
      expect(sort['enabled'], isTrue);
    });

    test(
        'dotted provider descendant before nested JSON parent preserves both fields',
        () async {
      final providerConfig = ProviderConfigItem(
        providerName: 'OpenRouter',
        customParams: [
          CustomParam(
            paramName: 'provider.sort.direction',
            defaultValue: 'desc',
          ),
          CustomParam(
            paramName: 'provider.sort',
            defaultValue: '{"direction":"asc","enabled":true}',
            type: 'json',
          ),
        ],
      );
      final modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 4096},
      );
      final provider = _ProviderJsonBodyCapture();
      final service = ChatService(
        provider: provider,
        modelConfig: modelConfig,
        providerConfig: providerConfig,
      );

      await for (final _ in service.sendStream('Hi', history: [])) {}

      final providerField = provider.capturedExtraParams!['provider'] as Map;
      final sort = providerField['sort'] as Map;
      expect(sort['direction'], equals('desc'));
      expect(sort['enabled'], isTrue);
    });
  });
}
