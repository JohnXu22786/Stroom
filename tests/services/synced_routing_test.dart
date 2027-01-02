import 'dart:async';

import 'package:stroom/ai_gateway/ai_gateway_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_adapter.dart';

void main() {
  group('ChatAdapter synced routing identity', () {
    late ChatAdapter adapter;
    late ProviderEntriesState entries;
    late ProviderConfigItem firstConfig;
    late ProviderConfigItem secondConfig;

    setUp(() {
      firstConfig = ProviderConfigItem(
        id: 'group-config-one',
        providerName: 'Gateway group one',
        groupId: 'group-one',
        legacyFields: const {'stroomLlmModelGroupId': 'group-one'},
        models: [
          ModelConfig(
            id: 'model-one',
            name: 'Model one',
            modelId: 'upstream-one',
            legacyFields: const {
              'stroomLlmModelCapabilities': {'streaming': true},
            },
          ),
        ],
      );
      secondConfig = ProviderConfigItem(
        id: 'group-config-two',
        providerName: 'Gateway group two',
        groupId: 'group-two',
        legacyFields: const {'stroomLlmModelGroupId': 'group-two'},
        models: [
          ModelConfig(
            id: 'model-two',
            name: 'Model two',
            modelId: 'upstream-two',
            legacyFields: const {
              'stroomLlmModelCapabilities': {'streaming': true},
            },
          ),
        ],
      );
      entries = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'synced-groups',
            type: 'llm',
            name: 'Synced groups',
            configs: [firstConfig, secondConfig],
          ),
        ],
      );
      adapter = ChatAdapter(routingRuntime: Completer<AiGatewayFacade>().future)
        ..configure(entries);
    });

    tearDown(() => adapter.dispose());

    test('selection identity follows the selected group model', () {
      expect(adapter.routedModelIdentityForAssistant(null, entries), (
        'group-one',
        'model-one',
        'openai.chat_completions',
      ));

      adapter.selectModel(entries, 1, 0);

      expect(adapter.routedModelIdentityForAssistant(null, entries), (
        'group-two',
        'model-two',
        'openai.chat_completions',
      ));
      expect(adapter.selectedProviderModelReference, {
        'configId': 'group-config-two',
        'modelId': 'model-two',
      });
    });

    test('assistant-bound identity does not follow the global selection', () {
      adapter.selectModel(entries, 1, 0);
      final assistant = Assistant(
        id: 'bound-assistant',
        name: 'Bound assistant',
        prompt: '',
        modelId: 'upstream-one',
      );

      expect(adapter.routedModelIdentityForAssistant(assistant, entries), (
        'group-one',
        'model-one',
        'openai.chat_completions',
      ));
      expect(adapter.routedModelIdentityForAssistant(null, entries), (
        'group-two',
        'model-two',
        'openai.chat_completions',
      ));
    });
  });
}
