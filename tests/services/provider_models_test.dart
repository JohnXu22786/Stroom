import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/llm_account.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/llm_chat_runtime.dart';
import 'package:stroom/services/llm_model_group_provider.dart';
import 'package:stroom/utils/provider_models.dart';

void main() {
  test('synthesizes a Responses selector for a Codex OAuth model group', () {
    final account = LlmAccount(
      id: 'codex-account',
      connectorType: 'codex',
      authType: 'oauth',
      displayName: 'Codex account',
      models: const [
        LlmUpstreamModel(
          id: 'codex-model',
          upstreamModelId: 'gpt-5-codex',
          displayName: 'GPT 5 Codex',
        ),
      ],
    );
    final group = LlmModelGroup(
      id: 'codex-group',
      displayName: 'Codex group',
      members: const [
        LlmModelGroupMember(
          accountId: 'codex-account',
          localModelId: 'codex-model',
          upstreamModelId: 'gpt-5-codex',
        ),
      ],
    );

    final config = buildLlmModelGroupProviderConfigs(
      accounts: [account],
      groups: [group],
    ).single;

    expect(config.id, 'codex-group');
    expect(config.apiProtocol, 'openai.responses');
    expect(
      llmModelGroupMemberReferenceForModelId(config.models.single.modelId),
      (groupId: 'codex-group', localModelId: 'codex-model'),
    );
    expect(llmChatEndpointTypeForConnector(account.connectorType), 'openai');
  });

  test(
    'filters Codex API-key groups while retaining OpenAI API-key groups',
    () {
      final codexApiKey = LlmAccount(
        id: 'codex-api-key',
        connectorType: 'codex',
        authType: 'api_key',
        displayName: 'Legacy Codex API key',
        models: const [
          LlmUpstreamModel(
            id: 'codex-model',
            upstreamModelId: 'gpt-5-codex',
            displayName: 'GPT-5 Codex',
          ),
        ],
      );
      final openAiApiKey = LlmAccount(
        id: 'openai-api-key',
        connectorType: 'openai-api',
        authType: 'api_key',
        displayName: 'OpenAI API key',
        models: const [
          LlmUpstreamModel(
            id: 'openai-model',
            upstreamModelId: 'gpt-4.1',
            displayName: 'GPT-4.1',
          ),
        ],
      );

      final configs = buildLlmModelGroupProviderConfigs(
        accounts: [codexApiKey, openAiApiKey],
        groups: [
          LlmModelGroup(
            id: 'codex-api-key-group',
            displayName: 'Legacy Codex',
            members: const [
              LlmModelGroupMember(
                accountId: 'codex-api-key',
                localModelId: 'codex-model',
                upstreamModelId: 'gpt-5-codex',
              ),
            ],
          ),
          LlmModelGroup(
            id: 'openai-api-key-group',
            displayName: 'OpenAI API',
            members: const [
              LlmModelGroupMember(
                accountId: 'openai-api-key',
                localModelId: 'openai-model',
                upstreamModelId: 'gpt-4.1',
              ),
            ],
          ),
        ],
      );

      expect(configs.map((config) => config.id), ['openai-api-key-group']);
      expect(configs.single.apiProtocol, 'openai.chat_completions');
    },
  );

  test(
      'model-group selector preserves configured protocols independently of connector',
      () {
    final account = LlmAccount(
      id: 'configured-protocol-account',
      connectorType: 'openai-compatibility',
      authType: 'api_key',
      displayName: 'Configured supplier',
      endpointConfig: const {'apiProtocol': 'openai.responses'},
      models: const [
        LlmUpstreamModel(
          id: 'configured-model',
          upstreamModelId: 'gpt-4.1',
          displayName: 'Configured model',
          config: {'apiProtocolOverride': 'anthropic.messages'},
        ),
      ],
    );
    final group = LlmModelGroup(
      id: 'configured-protocol-group',
      displayName: 'Configured model',
      members: const [
        LlmModelGroupMember(
          accountId: 'configured-protocol-account',
          upstreamModelId: 'gpt-4.1',
          localModelId: 'configured-model',
        ),
      ],
    );

    final config = buildLlmModelGroupProviderConfigs(
      accounts: [account],
      groups: [group],
    ).single;

    expect(config.apiProtocol, 'openai.responses');
    expect(config.models.single.apiProtocolOverride, 'anthropic.messages');
  });

  test('Command Code groups preserve supplier and model protocol settings', () {
    final account = LlmAccount(
      id: 'command-code-protocol-account',
      connectorType: 'command-code',
      authType: 'api_key',
      displayName: 'Command Code account',
      endpointConfig: const {'apiProtocol': 'openai.responses'},
      models: const [
        LlmUpstreamModel(
          id: 'claude-model',
          upstreamModelId: 'claude-sonnet-4-6',
          displayName: 'Claude model',
          capabilities: {
            'chat': true,
            'streaming': true,
            'supportedApiProtocols': ['anthropic.messages'],
          },
          config: {'apiProtocolOverride': 'anthropic.messages'},
        ),
      ],
    );
    final group = LlmModelGroup(
      id: 'command-code-model-group',
      displayName: 'Claude model',
      members: const [
        LlmModelGroupMember(
          accountId: 'command-code-protocol-account',
          upstreamModelId: 'claude-sonnet-4-6',
          localModelId: 'claude-model',
        ),
      ],
    );

    final config = buildLlmModelGroupProviderConfigs(
      accounts: [account],
      groups: [group],
    ).single;

    expect(config.apiProtocol, 'openai.responses');
    expect(config.models.single.apiProtocolOverride, 'anthropic.messages');
  });

  test(
    'selectors expose stable groups while old model references still resolve',
    () {
      final account = LlmAccount(
        id: 'legacy-account',
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Legacy provider',
        status: LlmAccountStatus.ready,
        models: [
          LlmUpstreamModel(
            id: 'legacy-local-model',
            upstreamModelId: 'gpt-4o',
            displayName: 'GPT-4o',
            capabilities: {'streaming': true},
            config: const {'id': 'legacy-local-model', 'modelId': 'gpt-4o'},
          ),
        ],
      );
      final groupId = stableLlmModelGroupId(account.id, 'legacy-local-model');
      final group = LlmModelGroup(
        id: groupId,
        displayName: 'GPT-4o',
        members: const [
          LlmModelGroupMember(
            accountId: 'legacy-account',
            upstreamModelId: 'gpt-4o',
            localModelId: 'legacy-local-model',
          ),
        ],
      );
      final legacyConfig = ProviderConfigItem(
        id: account.id,
        providerName: account.displayName,
        host: 'https://legacy.example.test/v1',
        key: 'legacy-secret',
        models: [
          ModelConfig(
            id: 'legacy-local-model',
            name: 'GPT-4o',
            modelId: 'gpt-4o',
          ),
        ],
      );
      final groupConfig = buildLlmModelGroupProviderConfigs(
        accounts: [account],
        groups: [group],
      ).single;
      final customGroupConfig = buildLlmModelGroupProviderConfigs(
        accounts: [account],
        groups: [
          LlmModelGroup(
            id: 'custom-group',
            displayName: 'Preferred group',
            members: group.members,
          ),
        ],
      ).single;
      expect(groupConfig.providerName, account.displayName);
      expect(customGroupConfig.providerName, 'Preferred group');
      expect(customGroupConfig.models.single.name, 'GPT-4o');
      final state = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'llm',
            type: 'llm',
            name: 'LLM',
            configs: [legacyConfig, groupConfig],
          ),
        ],
      );

      final selected = flattenProviderModels(state, 'llm');
      expect(selected, hasLength(1));
      expect(selected.single.config.id, groupId);
      expect(selected.single.model.id, 'legacy-local-model');
      expect(selected.single.config.host, isEmpty);
      expect(selected.single.config.key, isEmpty);
      expect(
        resolveProviderModel(state, 'llm', {
          'configId': account.id,
          'modelId': 'legacy-local-model',
        })?.config,
        same(groupConfig),
      );
      expect(
        resolveProviderModel(state, 'llm', {
          'configId': groupId,
          'modelId': 'legacy-local-model',
        })?.config,
        same(groupConfig),
      );
      expect(flattenProviderModels(state, 'ocr'), isEmpty);
    },
  );

  test('group projection records reachable Anthropic protocols per model', () {
    const localModelId = 'shared-local-model';
    final openAi = LlmAccount(
      id: 'openai-member',
      connectorType: 'openai-compatibility',
      authType: 'api_key',
      displayName: 'OpenAI member',
      endpointConfig: const {'apiProtocol': 'openai.chat_completions'},
      models: const [
        LlmUpstreamModel(
          id: 'openai-model',
          upstreamModelId: 'gpt-compatible',
          displayName: 'OpenAI model',
          capabilities: {'streaming': true},
        ),
      ],
    );
    final claude = LlmAccount(
      id: 'claude-member',
      connectorType: 'claude',
      authType: 'api_key',
      displayName: 'Claude member',
      models: const [
        LlmUpstreamModel(
          id: 'claude-model',
          upstreamModelId: 'claude-sonnet',
          displayName: 'Claude model',
          capabilities: {'streaming': true},
        ),
      ],
    );
    final config = buildLlmModelGroupProviderConfigs(
      accounts: [openAi, claude],
      groups: [
        LlmModelGroup(
          id: 'mixed-protocol-group',
          displayName: 'Mixed protocol group',
          members: const [
            LlmModelGroupMember(
              accountId: 'openai-member',
              localModelId: localModelId,
              upstreamModelId: 'gpt-compatible',
            ),
            LlmModelGroupMember(
              accountId: 'claude-member',
              localModelId: localModelId,
              upstreamModelId: 'claude-sonnet',
            ),
          ],
        ),
      ],
    ).single;

    expect(config.apiProtocol, 'openai.chat_completions');
    expect(
      config
          .models.single.legacyFields[kLlmModelGroupMayUseAnthropicConfigField],
      isTrue,
    );
  });

  test(
    'legacy chat selector remains when its stable group lacks streaming',
    () {
      const accountId = 'legacy-non-streaming-account';
      const localModelId = 'legacy-non-streaming-model';
      final account = LlmAccount(
        id: accountId,
        connectorType: 'openai-compatibility',
        authType: 'api_key',
        displayName: 'Legacy provider',
        models: const [
          LlmUpstreamModel(
            id: localModelId,
            upstreamModelId: 'legacy-upstream-model',
            displayName: 'Legacy model',
          ),
        ],
      );
      final legacyConfig = ProviderConfigItem(
        id: accountId,
        providerName: account.displayName,
        host: 'https://legacy.example.test/v1',
        key: 'legacy-secret',
        models: [
          ModelConfig(
            id: localModelId,
            name: 'Legacy model',
            modelId: 'legacy-upstream-model',
          ),
        ],
      );
      final groupConfig = buildLlmModelGroupProviderConfigs(
        accounts: [account],
        groups: [
          LlmModelGroup(
            id: stableLlmModelGroupId(accountId, localModelId),
            displayName: 'Legacy model',
            members: const [
              LlmModelGroupMember(
                accountId: accountId,
                localModelId: localModelId,
                upstreamModelId: 'legacy-upstream-model',
              ),
            ],
          ),
        ],
      ).single;
      final state = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'llm',
            type: 'llm',
            name: 'LLM',
            configs: [legacyConfig, groupConfig],
          ),
        ],
      );

      final selectors = flattenProviderModels(state, 'llm');

      expect(
          groupConfig.models.single.legacyFields['stroomLlmModelCapabilities'],
          {
            'vision': false,
            'streaming': false,
          });
      expect(
        selectors.any(
          (option) =>
              option.config.id == accountId && option.model.id == localModelId,
        ),
        isTrue,
      );
      expect(
        selectors.any((option) => option.config.id == groupConfig.id),
        isFalse,
      );
    },
  );

  test('legacy selectors remain when their stable group lost the alias', () {
    const accountId = 'legacy-alias-account';
    const removedLocalModelId = 'removed-anchor-model';
    const remainingLocalModelId = 'remaining-alias-model';
    final account = LlmAccount(
      id: accountId,
      connectorType: 'openai-compatibility',
      authType: 'api_key',
      displayName: 'Legacy provider',
      models: const [
        LlmUpstreamModel(
          id: remainingLocalModelId,
          upstreamModelId: 'remaining-upstream-model',
          displayName: 'Remaining model',
          capabilities: {'streaming': true},
        ),
      ],
    );
    final legacyConfig = ProviderConfigItem(
      id: accountId,
      providerName: 'Legacy provider',
      host: 'https://legacy.example.test/v1',
      key: 'legacy-secret',
      models: [
        ModelConfig(
          id: removedLocalModelId,
          name: 'Removed model',
          modelId: 'removed-upstream-model',
        ),
      ],
    );
    final staleAnchorGroup = LlmModelGroup(
      id: stableLlmModelGroupId(accountId, removedLocalModelId),
      displayName: 'Legacy group',
      members: const [
        LlmModelGroupMember(
          accountId: accountId,
          localModelId: remainingLocalModelId,
          upstreamModelId: 'remaining-upstream-model',
        ),
      ],
    );
    final state = ProviderEntriesState(
      entries: [
        ProviderEntry(
          id: 'llm',
          type: 'llm',
          name: 'LLM',
          configs: [
            legacyConfig,
            ...buildLlmModelGroupProviderConfigs(
              accounts: [account],
              groups: [staleAnchorGroup],
            ),
          ],
        ),
      ],
    );

    final selected = flattenProviderModels(state, 'llm');

    expect(
      selected.any(
        (option) =>
            option.config.id == accountId &&
            option.model.id == removedLocalModelId,
      ),
      isTrue,
    );
  });

  test(
    'OCR selector exposes groups with at least one vision capable member',
    () {
      final textOnly = LlmAccount(
        id: 'text-only',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Text only',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'text-only-model',
            upstreamModelId: 'text-model',
            displayName: 'Text model',
          ),
        ],
      );
      final vision = LlmAccount(
        id: 'vision',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Vision',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'vision-model',
            upstreamModelId: 'vision-model',
            displayName: 'Vision model',
            capabilities: {'vision': true},
          ),
        ],
      );
      final groups = [
        LlmModelGroup(
          id: 'vision-group',
          displayName: 'Vision group',
          members: const [
            LlmModelGroupMember(
              accountId: 'text-only',
              localModelId: 'ocr-model',
              upstreamModelId: 'text-model',
            ),
            LlmModelGroupMember(
              accountId: 'vision',
              localModelId: 'ocr-model',
              upstreamModelId: 'vision-model',
            ),
          ],
        ),
        LlmModelGroup(
          id: 'text-only-group',
          displayName: 'Text-only group',
          members: const [
            LlmModelGroupMember(
              accountId: 'text-only',
              localModelId: 'text-model',
              upstreamModelId: 'text-model',
            ),
          ],
        ),
      ];
      final state = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'llm',
            type: 'llm',
            name: 'LLM',
            configs: buildLlmModelGroupProviderConfigs(
              accounts: [textOnly, vision],
              groups: groups,
            ),
          ),
        ],
      );

      expect(
        flattenProviderModels(
          state,
          'ocr',
        ).map((option) => option.config.id).toList(),
        ['vision-group'],
      );
    },
  );

  test(
    'selector capabilities follow the first upstream model selected by routing',
    () {
      const duplicateUpstreamId = 'shared-upstream-model';
      final account = LlmAccount(
        id: 'duplicate-model-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Duplicate model account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'first-local-model',
            upstreamModelId: duplicateUpstreamId,
            displayName: 'First text model',
          ),
          LlmUpstreamModel(
            id: 'second-local-model',
            upstreamModelId: duplicateUpstreamId,
            displayName: 'Second vision model',
            capabilities: {'vision': true},
          ),
        ],
      );
      final group = LlmModelGroup(
        id: 'duplicate-upstream-group',
        displayName: 'Duplicate upstream group',
        members: const [
          LlmModelGroupMember(
            accountId: 'duplicate-model-account',
            localModelId: 'second-local-model',
            upstreamModelId: duplicateUpstreamId,
          ),
        ],
      );
      final config = buildLlmModelGroupProviderConfigs(
        accounts: [account],
        groups: [group],
      ).single;
      final alias = config.models.single;
      final state = ProviderEntriesState(
        entries: [
          ProviderEntry(id: 'llm', type: 'llm', name: 'LLM', configs: [config]),
        ],
      );

      expect(llmModelConfigSupportsCapability(alias, 'vision'), isFalse);
      expect(flattenProviderModels(state, 'ocr'), isEmpty);
    },
  );

  test(
    'OCR selector shadows migrated legacy rows but resolves old references',
    () {
      const sourceConfigId = 'legacy-ocr-provider';
      const localModelId = 'ocr-model';
      const upstreamModelId = 'gpt-4o';
      final account = LlmAccount(
        id: llmOcrAccountIdForConfig(sourceConfigId),
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Legacy OCR account',
        models: const [
          LlmUpstreamModel(
            id: localModelId,
            upstreamModelId: upstreamModelId,
            displayName: 'Vision model',
            capabilities: {'vision': true},
          ),
        ],
      );
      final group = LlmModelGroup(
        id: llmOcrModelGroupIdForConfig(sourceConfigId, localModelId),
        displayName: 'Vision model',
        members: [
          LlmModelGroupMember(
            accountId: account.id,
            localModelId: localModelId,
            upstreamModelId: upstreamModelId,
          ),
        ],
      );
      final legacyConfig = ProviderConfigItem(
        id: sourceConfigId,
        providerName: 'Legacy OCR provider',
        host: 'https://legacy.example.test/v1',
        key: 'legacy-secret',
        models: [
          ModelConfig(
            id: localModelId,
            name: 'Vision model',
            modelId: upstreamModelId,
          ),
        ],
      );
      final groupConfig = buildLlmModelGroupProviderConfigs(
        accounts: [account],
        groups: [group],
      ).single;
      final state = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'ocr',
            type: 'ocr',
            name: 'OCR',
            configs: [legacyConfig],
          ),
          ProviderEntry(
            id: 'llm',
            type: 'llm',
            name: 'LLM',
            configs: [groupConfig],
          ),
        ],
      );

      final selectable = flattenProviderModels(state, 'ocr');
      expect(selectable, hasLength(1));
      expect(selectable.single.config.id, group.id);
      expect(
        resolveProviderModel(state, 'ocr', {
          'configId': sourceConfigId,
          'modelId': localModelId,
        })?.config,
        same(legacyConfig),
      );
    },
  );

  test(
    'chat selector requires a streaming member but keeps non-stream groups',
    () {
      final accounts = [
        for (final (accountId, streaming) in [
          ('streaming-capable', true),
          ('streaming-disabled', false),
          ('streaming-unknown', null),
        ])
          LlmAccount(
            id: accountId,
            connectorType: 'openai-compatibility',
            authType: 'none',
            displayName: accountId,
            models: [
              LlmUpstreamModel(
                id: 'local-model',
                upstreamModelId: '$accountId-model',
                displayName: accountId,
                capabilities:
                    streaming == null ? const {} : {'streaming': streaming},
              ),
            ],
          ),
      ];
      final groups = [
        for (final account in accounts)
          LlmModelGroup(
            id: '${account.id}-group',
            displayName: account.id,
            members: [
              LlmModelGroupMember(
                accountId: account.id,
                localModelId: 'local-model',
                upstreamModelId: '${account.id}-model',
              ),
            ],
          ),
      ];
      final configs = buildLlmModelGroupProviderConfigs(
        accounts: accounts,
        groups: groups,
      );
      final state = ProviderEntriesState(
        entries: [
          ProviderEntry(id: 'llm', type: 'llm', name: 'LLM', configs: configs),
        ],
      );

      expect(
        flattenProviderModels(
          state,
          'llm',
        ).map((option) => option.config.id).toList(),
        ['streaming-capable-group'],
      );
      final unavailableConfig = configs.singleWhere(
        (config) => config.id == 'streaming-unknown-group',
      );
      expect(
        llmModelConfigSupportsCapability(
          unavailableConfig.models.single,
          'streaming',
        ),
        isFalse,
      );
      expect(
        resolveProviderModel(state, 'llm', {
          'configId': unavailableConfig.id,
          'modelId': 'local-model',
        })?.config,
        same(unavailableConfig),
      );
    },
  );

  test(
    'old references route through the stable group even when the legacy key remains',
    () {
      const accountId = 'local-account';
      const localModelId = 'local-model';
      final account = LlmAccount(
        id: accountId,
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Local endpoint',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: localModelId,
            upstreamModelId: 'local-chat-model',
            displayName: 'Local model',
          ),
        ],
      );
      final groupId = stableLlmModelGroupId(accountId, localModelId);
      final groupConfig = buildLlmModelGroupProviderConfigs(
        accounts: [account],
        groups: [
          LlmModelGroup(
            id: groupId,
            displayName: 'Local model',
            members: const [
              LlmModelGroupMember(
                accountId: accountId,
                upstreamModelId: 'local-chat-model',
                localModelId: localModelId,
              ),
            ],
          ),
        ],
      ).single;
      final state = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'llm',
            type: 'llm',
            name: 'LLM',
            configs: [
              ProviderConfigItem(
                id: accountId,
                providerName: account.displayName,
                host: 'http://localhost:1234/v1',
                key: 'legacy-key',
                models: [
                  ModelConfig(
                    id: localModelId,
                    name: 'Local model',
                    modelId: 'local-chat-model',
                  ),
                ],
              ),
              groupConfig,
            ],
          ),
        ],
      );

      final resolved = resolveProviderModel(state, 'llm', {
        'configId': accountId,
        'modelId': localModelId,
      });
      expect(resolved?.config, same(groupConfig));
    },
  );

  test(
    'stable group keeps its legacy model ID after anchor account removal',
    () {
      const anchorAccountId = 'deleted-anchor';
      const localModelId = 'legacy-local-model';
      final group = LlmModelGroup(
        id: stableLlmModelGroupId(anchorAccountId, localModelId),
        displayName: 'Legacy display name',
        legacyModelId: 'old-upstream-model',
        legacyProviderName: 'Original provider name',
        members: const [
          LlmModelGroupMember(
            accountId: 'fallback-account',
            localModelId: localModelId,
            upstreamModelId: 'new-upstream-model',
          ),
        ],
      );
      final fallback = LlmAccount(
        id: 'fallback-account',
        connectorType: 'openai-compatibility',
        authType: 'none',
        displayName: 'Fallback account',
        status: LlmAccountStatus.ready,
        models: const [
          LlmUpstreamModel(
            id: 'fallback-local-model',
            upstreamModelId: 'new-upstream-model',
            displayName: 'New upstream model',
          ),
        ],
      );

      final config = buildLlmModelGroupProviderConfigs(
        accounts: [fallback],
        groups: [group],
      ).single;

      expect(config.models.single.id, localModelId);
      expect(config.models.single.modelId, 'old-upstream-model');
      expect(config.providerName, 'Original provider name');
      expect(
        resolveProviderModel(
          ProviderEntriesState(
            entries: [
              ProviderEntry(
                id: 'llm',
                type: 'llm',
                name: 'LLM',
                configs: [config],
              ),
            ],
          ),
          'llm',
          {'configId': anchorAccountId, 'modelId': localModelId},
        )?.config.providerName,
        'Original provider name',
      );
    },
  );

  test('only the stable anchor alias keeps the legacy model identity', () {
    const anchorAccountId = 'multi-alias-anchor';
    const legacyLocalModelId = 'legacy-local-model';
    const secondaryLocalModelId = 'secondary-local-model';
    final account = LlmAccount(
      id: anchorAccountId,
      connectorType: 'openai-compatibility',
      authType: 'none',
      displayName: 'Current account name',
      models: const [
        LlmUpstreamModel(
          id: legacyLocalModelId,
          upstreamModelId: 'old-upstream-model',
          displayName: 'Legacy model',
          capabilities: {'vision': true},
        ),
        LlmUpstreamModel(
          id: secondaryLocalModelId,
          upstreamModelId: 'old-upstream-model',
          displayName: 'Secondary model',
        ),
      ],
    );
    final groupId = stableLlmModelGroupId(anchorAccountId, legacyLocalModelId);
    final group = LlmModelGroup(
      id: groupId,
      displayName: 'Multi-alias group',
      legacyModelId: 'old-upstream-model',
      legacyProviderName: 'Original provider name',
      members: const [
        LlmModelGroupMember(
          accountId: anchorAccountId,
          localModelId: legacyLocalModelId,
          upstreamModelId: 'old-upstream-model',
        ),
        LlmModelGroupMember(
          accountId: anchorAccountId,
          localModelId: secondaryLocalModelId,
          upstreamModelId: 'old-upstream-model',
        ),
      ],
    );

    final config = buildLlmModelGroupProviderConfigs(
      accounts: [account],
      groups: [group],
    ).single;
    final legacyAlias = config.models.singleWhere(
      (model) => model.id == legacyLocalModelId,
    );
    final secondaryAlias = config.models.singleWhere(
      (model) => model.id == secondaryLocalModelId,
    );

    expect(config.providerName, 'Original provider name');
    expect(legacyAlias.modelId, 'old-upstream-model');
    expect(secondaryAlias.modelId, isNot('old-upstream-model'));
    expect(llmModelConfigSupportsCapability(legacyAlias, 'vision'), isTrue);
    expect(
      llmModelConfigSupportsCapability(secondaryAlias, 'vision'),
      isTrue,
      reason:
          'routing resolves both aliases through the first shared upstream model',
    );
    expect({
      (config.providerName, legacyAlias.modelId),
      (config.providerName, secondaryAlias.modelId),
    }, hasLength(2));
  });

  test('OCR exposes an aggregated vision fallback behind another protocol', () {
    final anthropic = LlmAccount(
      id: 'anthropic-anchor',
      connectorType: 'claude',
      authType: 'api_key',
      displayName: 'Anthropic anchor',
      models: const [
        LlmUpstreamModel(
          id: 'claude-model',
          upstreamModelId: 'claude-3-7-sonnet',
          displayName: 'Claude model',
        ),
      ],
    );
    final openAiVision = LlmAccount(
      id: 'openai-vision-fallback',
      connectorType: 'openai-compatibility',
      authType: 'none',
      displayName: 'OpenAI vision fallback',
      models: const [
        LlmUpstreamModel(
          id: 'vision-model',
          upstreamModelId: 'gpt-4o',
          displayName: 'Vision model',
          capabilities: {'vision': true},
        ),
      ],
    );
    final state = ProviderEntriesState(
      entries: [
        ProviderEntry(
          id: 'llm',
          type: 'llm',
          name: 'LLM',
          configs: buildLlmModelGroupProviderConfigs(
            accounts: [anthropic, openAiVision],
            groups: [
              LlmModelGroup(
                id: 'mixed-vision-group',
                displayName: 'Mixed protocol group',
                members: const [
                  LlmModelGroupMember(
                    accountId: 'anthropic-anchor',
                    localModelId: 'ocr-model',
                    upstreamModelId: 'claude-3-7-sonnet',
                  ),
                  LlmModelGroupMember(
                    accountId: 'openai-vision-fallback',
                    localModelId: 'ocr-model',
                    upstreamModelId: 'gpt-4o',
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    expect(
      flattenProviderModels(
        state,
        'ocr',
      ).map((option) => option.config.id).toList(),
      ['mixed-vision-group'],
    );
  });
}
