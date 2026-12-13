import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/data_migration_service.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/task_flow/models/io_type.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/utils/web_file_store.dart';

import '../fixtures/legacy_upgrade_fixtures.dart';

class _FixtureCredentialStore implements LlmCredentialStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String reference) async => values[reference];

  @override
  Future<void> write(String reference, String secret) async {
    values[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    values.remove(reference);
  }
}

Future<void> _expectLegacyContent(
  String releaseTag,
  _FixtureCredentialStore credentials,
) async {
  // Exercise the same provider loader used after startup, including model ID
  // repair and conversion from legacy provider settings to account records.
  final providerNotifier = ProviderEntriesNotifier(
    credentialStore: credentials,
  );
  await providerNotifier.load();
  final loadedEntry = providerNotifier.state.entries.firstWhere(
    (entry) => entry.id == 'fixture-provider-entry',
  );
  final loadedConfig = loadedEntry.configs.firstWhere(
    (config) => config.id == 'fixture-provider',
  );
  expect(
    loadedConfig.id,
    'fixture-provider',
    reason: '$releaseTag loaded provider',
  );
  expect(
    loadedConfig.models.single.id,
    'fixture-model',
    reason: '$releaseTag loaded model',
  );

  final prefs = await SharedPreferences.getInstance();
  final providerRows = jsonDecode(prefs.getString('provider_entries')!) as List;
  final provider = ProviderEntry.fromMap(
    Map<String, dynamic>.from(
      providerRows.singleWhere(
        (row) => (row as Map)['id'] == 'fixture-provider-entry',
      ) as Map,
    ),
  );
  expect(provider.id, 'fixture-provider-entry', reason: '$releaseTag provider');
  final providerConfig = provider.configs.firstWhere(
    (config) => config.id == 'fixture-provider',
  );
  expect(
    providerConfig.id,
    'fixture-provider',
    reason: '$releaseTag provider config',
  );
  expect(
    providerConfig.models.single.id,
    'fixture-model',
    reason: '$releaseTag model',
  );
  expect(
    providerConfig.models.single.modelId,
    'fixture-model-v1',
    reason: '$releaseTag upstream model ID',
  );

  final accountsEnvelope =
      jsonDecode(prefs.getString('llm_accounts_v1')!) as Map;
  final accounts = accountsEnvelope['items'] as List;
  final account = Map<String, dynamic>.from(accounts.single as Map);
  expect(
    account['id'],
    'fixture-provider',
    reason: '$releaseTag migrated account',
  );
  final accountModels = account['models'] as List;
  expect(
    (accountModels.single as Map)['id'],
    'fixture-model',
    reason: '$releaseTag migrated local model identity',
  );
  expect(
    (accountModels.single as Map)['upstreamModelId'],
    'fixture-model-v1',
    reason: '$releaseTag migrated upstream model identity',
  );

  final assistantRows = jsonDecode(prefs.getString('assistants')!) as List;
  final assistant = Assistant.fromMap(
    Map<String, dynamic>.from(assistantRows.single as Map),
  );
  expect(assistant.id, 'fixture-assistant', reason: '$releaseTag assistant');
  final hasRemoteFields =
      LegacyUpgradeFixtures.releaseTags.indexOf(releaseTag) >= 4;
  expect(
    assistant.remoteAssistantId,
    hasRemoteFields ? 'fixture-catalog-entry' : isNull,
    reason: '$releaseTag assistant catalog identity',
  );
  final availableLlm = availableLlmModels(providerNotifier.state);
  final restoredAssistantDefault = perConversationModelRestore(
    lastUsedModelName: assistant.defaultModelName,
    lastUsedModelId: assistant.defaultModelId,
    lastUsedProviderName: assistant.defaultProviderName,
    availableModels: availableLlm,
  );
  expect(
    restoredAssistantDefault.displayName,
    'Synthetic model | Synthetic provider',
    reason: '$releaseTag assistant default model identity',
  );

  final conversations = jsonDecode(prefs.getString('conversations')!) as List;
  final rawConversation = Map<String, dynamic>.from(
    conversations.single as Map,
  );
  final restoredConversationModel = perConversationModelRestore(
    lastUsedModelName: rawConversation['lastUsedModelName'] as String?,
    lastUsedModelId: rawConversation['lastUsedModelId'] as String?,
    lastUsedProviderName: rawConversation['lastUsedProviderName'] as String?,
    availableModels: availableLlm,
  );
  expect(
    restoredConversationModel.displayName,
    'Synthetic model | Synthetic provider',
    reason: '$releaseTag conversation model identity',
  );
  final rawMessage = Map<String, dynamic>.from(
    (rawConversation['messages'] as List).single as Map,
  );
  final message = ChatMessage.fromMap(rawMessage);
  expect(
    message.content,
    'Synthetic persisted response',
    reason: '$releaseTag reconstructed text',
  );
  expect(
    message.reasoningContent,
    'Synthetic reasoning',
    reason: '$releaseTag reconstructed reasoning',
  );
  expect(
    message.attachments.single.storagePath,
    LegacyUpgradeFixtures.attachmentPath,
    reason: '$releaseTag attachment metadata',
  );
  expect(
    rawMessage['createdAt'],
    '2026-01-01T00:00:00.000Z',
    reason: '$releaseTag message timestamp',
  );
  final rawRequestMessages =
      (((rawMessage['rawRequest'] as Map)['body'] as Map)['messages'] as List);
  expect(
    (rawRequestMessages.first as Map)['content'],
    LegacyUpgradeFixtures.isV052OrLater(releaseTag)
        ? '[previous message content omitted]'
        : 'Synthetic historical input',
    reason: '$releaseTag raw request compaction',
  );
  expect(
    prefs.getString('active_conversation_id'),
    rawConversation['id'],
    reason: '$releaseTag selected conversation',
  );

  final modelSettings =
      jsonDecode(prefs.getString('per_model_chat_settings')!) as Map;
  expect(
    modelSettings[LegacyUpgradeFixtures.modelSettingsKey(
      releaseTag,
    )]['reasoningEffort'],
    'medium',
    reason: '$releaseTag per-model settings',
  );
  final hasLocaleSetting = LegacyUpgradeFixtures.isV052OrLater(releaseTag);
  expect(
    prefs.getString('app_locale_override'),
    hasLocaleSetting ? 'en_US' : isNull,
    reason: '$releaseTag locale setting',
  );

  final flowRows = jsonDecode(
    String.fromCharCodes((await WebFileStore.read('task_flows/flows.json'))!),
  ) as List;
  final flow = TaskFlowDefinition.fromMap(
    Map<String, dynamic>.from(flowRows.single as Map),
  );
  final params = flow.blocks.single.params;
  expect(flow.id, 'fixture-flow', reason: '$releaseTag task flow');
  expect(flow.blocks.single.possibleOutputTypes, [
    IOType.audio,
  ], reason: '$releaseTag flow output');
  expect(
    flow.blocks.single.catCatchResourceSelectionPolicy,
    'automatic',
    reason: '$releaseTag flow resource selection',
  );
  expect(
    LegacyUpgradeFixtures.usesNewCatCatchParams(releaseTag)
        ? params['outputPolicy']
        : params['audioOutput'],
    LegacyUpgradeFixtures.usesNewCatCatchParams(releaseTag) ? 'audio' : true,
    reason: '$releaseTag persisted CatCatch parameter shape',
  );
  expect(
    await WebFileStore.read(LegacyUpgradeFixtures.attachmentPath),
    LegacyUpgradeFixtures.attachmentBytes,
    reason: '$releaseTag attachment bytes',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    AppLogService.disableFileLogging();
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    WebFileStore.enableTestMode();
  });

  tearDown(() {
    WebFileStore.disableTestMode();
  });

  test(
    'in-place upgrades preserve persisted data from every v0.5.x tag',
    () async {
      for (final releaseTag in LegacyUpgradeFixtures.releaseTags) {
        SharedPreferences.setMockInitialValues(
          LegacyUpgradeFixtures.preferences(releaseTag),
        );
        await WebFileStore.write(
          'task_flows/flows.json',
          utf8.encode(jsonEncode(LegacyUpgradeFixtures.taskFlows(releaseTag))),
        );
        await WebFileStore.write(
          LegacyUpgradeFixtures.attachmentPath,
          Uint8List.fromList(LegacyUpgradeFixtures.attachmentBytes),
        );

        final result = await DataMigrationService.migrateDataFormatIfNeeded(
          onlyParts: {
            DataMigrationService.partChat,
            DataMigrationService.partSettings,
            DataMigrationService.partTasks,
          },
        );
        expect(result.needsMigration, isFalse, reason: releaseTag);

        final credentials = _FixtureCredentialStore();
        await _expectLegacyContent(releaseTag, credentials);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString('data_format_version'),
          isNull,
          reason: '$releaseTag uses per-part version metadata',
        );
        final partVersions = await DataMigrationService.getStoredPartVersions();
        expect(
          partVersions[DataMigrationService.partChat],
          1,
          reason: '$releaseTag chat format version',
        );
        expect(
          partVersions[DataMigrationService.partSettings],
          2,
          reason: '$releaseTag settings format version',
        );
        expect(
          partVersions[DataMigrationService.partTasks],
          2,
          reason: '$releaseTag task format version',
        );
      }
    },
  );

  test(
    'old v0.5.x ZIP restores settings, chat attachments, and task flows',
    () async {
      for (final releaseTag in LegacyUpgradeFixtures.releaseTags) {
        SharedPreferences.setMockInitialValues({});
        final credentials = _FixtureCredentialStore();
        await BackupService.restoreFromBytesForTest(
          LegacyUpgradeFixtures.zip(releaseTag),
          credentialStore: credentials,
          selection: const BackupSelection(
            pictures: false,
            audio: false,
            videos: false,
            texts: false,
            ankiData: false,
            browserCookies: false,
          ),
        );

        await _expectLegacyContent(releaseTag, credentials);
        final partVersions = await DataMigrationService.getStoredPartVersions();
        expect(
          partVersions[DataMigrationService.partChat],
          1,
          reason: '$releaseTag restored chat format version',
        );
        expect(
          partVersions[DataMigrationService.partSettings],
          2,
          reason: '$releaseTag restored settings format version',
        );
        expect(
          partVersions[DataMigrationService.partTasks],
          2,
          reason: '$releaseTag restored task format version',
        );
      }
    },
  );

  test('migrates fixture credentials for duplicate model names and preserves paused accounts', () async {
    const firstSecret = 'sk_fixture_first_account_secret';
    const secondSecret = 'sk_fixture_second_account_secret';
    final fixture = LegacyUpgradeFixtures.preferences('v0.5.6');
    final entries = jsonDecode(fixture['provider_entries']! as String) as List;
    final entry = Map<String, dynamic>.from(entries.first as Map);
    final configs = (entry['configs'] as List)
        .map((config) => Map<String, dynamic>.from(config as Map))
        .toList();
    configs.single['key'] = firstSecret;
    configs.single['customParams'] = [
      {
        'paramName': 'seed',
        'defaultValue': 'saved',
        'legacyParamExtension': 'keep',
      },
    ];
    configs.single['models'] = [
      ...configs.single['models'] as List,
      {
        'id': 'fixture-model-duplicate',
        'name': 'Synthetic model',
        'modelId': 'fixture-model-v1',
        'typeConfig': {'context': 4096},
        'supportStream': true,
      },
    ];
    configs.add({
      ...configs.single,
      'id': 'fixture-provider-2',
      'key': secondSecret,
    });
    entry['configs'] = configs;
    entries[0] = entry;
    fixture['provider_entries'] = jsonEncode(entries);
    fixture['llm_accounts_v1'] = jsonEncode({
      'version': 1,
      'items': [
        {
          'id': 'fixture-provider',
          'status': 'paused',
          'authType': 'oauth',
          'credentialRef': 'stroom.llm.credential.fixture-provider',
          'policy': {'customRoutingExtension': 'preserve'},
          'models': [],
        },
      ],
    });
    SharedPreferences.setMockInitialValues(fixture);
    final credentials = _FixtureCredentialStore()
      ..values['stroom.llm.credential.fixture-provider'] = firstSecret;

    final notifier = ProviderEntriesNotifier(credentialStore: credentials);
    await notifier.load();

    final prefs = await SharedPreferences.getInstance();
    final availableLlm = availableLlmModels(notifier.state);
    final conversation = Map<String, dynamic>.from(
      (jsonDecode(prefs.getString('conversations')!) as List).single as Map,
    );
    final assistant = Assistant.fromMap(
      Map<String, dynamic>.from(
        (jsonDecode(prefs.getString('assistants')!) as List).single as Map,
      ),
    );
    for (final reference in [
      perConversationModelRestore(
        lastUsedModelName: conversation['lastUsedModelName'] as String?,
        lastUsedModelId: conversation['lastUsedModelId'] as String?,
        lastUsedProviderName: conversation['lastUsedProviderName'] as String?,
        availableModels: availableLlm,
      ),
      perConversationModelRestore(
        lastUsedModelName: assistant.defaultModelName,
        lastUsedModelId: assistant.defaultModelId,
        lastUsedProviderName: assistant.defaultProviderName,
        availableModels: availableLlm,
      ),
    ]) {
      expect(reference.hasSavedReference, isTrue);
      expect(
        reference.displayName,
        isNull,
        reason: 'legacy duplicate model identity must require reselection',
      );
    }

    expect(credentials.values.values.toSet(), {firstSecret, secondSecret});
    final migratedEntries =
        jsonDecode(prefs.getString('provider_entries')!) as List;
    final migratedConfigs = ((migratedEntries.first as Map)['configs'] as List)
        .cast<Map>();
    expect(migratedConfigs, hasLength(2));
    expect(
      migratedConfigs.every((config) => !config.containsKey('key')),
      isTrue,
    );
    final accountRows =
        ((jsonDecode(prefs.getString('llm_accounts_v1')!) as Map)['items']
                as List)
            .cast<Map>();
    final firstAccount = accountRows.singleWhere(
      (row) => row['id'] == 'fixture-provider',
    );
    expect(firstAccount['status'], 'paused');
    expect(firstAccount['authType'], 'oauth');
    expect(firstAccount['policy']['customRoutingExtension'], 'preserve');
    expect(
      firstAccount['endpointConfig']['customParams']
          .single['legacyParamExtension'],
      'keep',
    );
    for (final (configId, secret) in [
      ('fixture-provider', firstSecret),
      ('fixture-provider-2', secondSecret),
    ]) {
      final config = migratedConfigs.singleWhere(
        (row) => row['id'] == configId,
      );
      final account = accountRows.singleWhere((row) => row['id'] == configId);
      expect(config['credentialRef'], account['credentialRef']);
      expect(credentials.values[account['credentialRef']], secret);
    }
    final groups =
        ((jsonDecode(prefs.getString('llm_model_groups_v1')!) as Map)['items']
                as List)
            .cast<Map>();
    expect(groups, hasLength(4));
    expect(groups.map((group) => group['id']).toSet(), hasLength(4));
    expect(prefs.getString('llm_account_migration_v1'), contains('complete'));
  });
}
