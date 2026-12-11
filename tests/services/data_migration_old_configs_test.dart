import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/data_migration_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DataMigrationOldConfigs.fixNullIdsInProviderEntries', () {
    test('non-array provider_entries is quarantined and reset to empty list',
        () async {
      // 顶层损坏：`as List` 强转会中断修复；必须隔离原始数据并重置，
      // 否则 ProviderEntry 解析持续闪退。
      SharedPreferences.setMockInitialValues({
        'provider_entries': '{"not": "an array"}',
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.fixNullIdsInProviderEntries(prefs);

      expect(prefs.getString('provider_entries'), '[]');
      final corruptKeys = prefs
          .getKeys()
          .where((k) => k.startsWith('provider_entries_corrupt_'))
          .toList();
      expect(corruptKeys, isNotEmpty);
      expect(
        corruptKeys.any((k) => prefs.getString(k) == '{"not": "an array"}'),
        isTrue,
      );
    });

    test('fixes null/empty ids and types without crashing on bad field types',
        () async {
      // 字段值类型损坏（id 为 int）：`as String?` 强转会中断整个修复。
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([
          {'id': 123, 'type': null, 'name': 'Bad', 'configs': []},
          {'id': '', 'type': 'llm', 'name': 'Empty', 'configs': []},
          {'id': 'ok', 'type': 'tts', 'name': 'OK', 'configs': []},
        ]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.fixNullIdsInProviderEntries(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      expect(entries, hasLength(3));
      // 两条损坏条目都被修复（id 非空、type 非空），没有中断。
      for (final e in entries) {
        final m = e as Map<String, dynamic>;
        expect(m['id'], isA<String>());
        expect(m['id'], isNotEmpty);
        expect(m['type'], isA<String>());
        expect(m['type'], isNotEmpty);
      }
    });

    test('assigns missing IDs without colliding with existing IDs', () async {
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([
          {'type': 'tts', 'name': 'Missing ID'},
          {'id': 'migrated_tts_0', 'type': 'tts', 'name': 'Existing ID'},
        ]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.fixNullIdsInProviderEntries(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final ids = entries
          .map((entry) => (entry as Map<String, dynamic>)['id'] as String)
          .toList();
      expect(ids[1], 'migrated_tts_0');
      expect(ids[0], isNot('migrated_tts_0'));
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('persists provider cleanup when malformed entries are filtered',
        () async {
      final validEntry = {'id': 'kept', 'type': 'tts'};
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([null, validEntry]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.fixNullIdsInProviderEntries(prefs);

      expect(
        jsonDecode(prefs.getString('provider_entries')!),
        [validEntry],
      );
    });
  });

  group('DataMigrationOldConfigs.migrateOldChatConfigs', () {
    test('quarantines malformed mixed entries before migrating valid configs',
        () async {
      final legacyConfigs = [
        {
          'providerName': 'Recoverable provider',
          'host': 'https://legacy.example.com',
          'key': 'legacy-key',
          'models': [
            {'modelId': 'legacy-model'},
          ],
        },
        null,
        'malformed entry',
      ];
      final rawLegacyConfigs = jsonEncode(legacyConfigs);
      SharedPreferences.setMockInitialValues({
        'chat_configs': rawLegacyConfigs,
        'chat_selected_config_id': 'legacy-selection',
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final quarantinedKeys = prefs
          .getKeys()
          .where((key) => key.startsWith('chat_configs_corrupt_'))
          .toList();
      expect(quarantinedKeys, hasLength(1));
      expect(prefs.getString(quarantinedKeys.single), rawLegacyConfigs);
      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final migratedConfig =
          ((entries.single as Map<String, dynamic>)['configs'] as List).single
              as Map<String, dynamic>;
      expect(migratedConfig['providerName'], 'Recoverable provider');
      expect(prefs.getString('chat_configs'), isNull);
      expect(prefs.getString('chat_selected_config_id'), isNull);
    });

    test('valid legacy config migration does not create a corruption backup',
        () async {
      SharedPreferences.setMockInitialValues({
        'chat_configs': jsonEncode([
          {
            'providerName': 'Valid provider',
            'host': 'https://legacy.example.com',
            'key': 'legacy-key',
            'models': [
              {'modelId': 'legacy-model'},
            ],
          },
        ]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      expect(
        prefs.getKeys().where((key) => key.startsWith('chat_configs_corrupt_')),
        isEmpty,
      );
      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final migratedConfig =
          ((entries.single as Map<String, dynamic>)['configs'] as List).single
              as Map<String, dynamic>;
      expect(migratedConfig['providerName'], 'Valid provider');
      expect(prefs.getString('chat_configs'), isNull);
    });

    test('non-array chat_configs is dropped without crashing', () async {
      SharedPreferences.setMockInitialValues({
        'chat_configs': '{"not": "an array"}',
        'chat_selected_config_id': 'x',
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      expect(prefs.getString('chat_configs'), isNull,
          reason: '损坏的旧配置必须被清理，避免每次启动重复解析');
      expect(prefs.getString('chat_selected_config_id'), isNull);
    });

    test('corrupt existing provider_entries is quarantined before overwrite',
        () async {
      // 回归：chat_configs 存在时迁移会重写 provider_entries ——
      // 现有数据已损坏（非数组）时必须先隔离再覆盖。
      SharedPreferences.setMockInitialValues({
        'provider_entries': '{"not": "an array"}',
        'chat_configs': jsonEncode([
          {
            'providerName': 'Old',
            'host': '',
            'key': '',
            'models': [
              {'modelId': 'm1', 'temperature': 0.5},
            ],
          },
        ]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final corruptKeys = prefs
          .getKeys()
          .where((k) => k.startsWith('provider_entries_corrupt_'))
          .toList();
      expect(corruptKeys, isNotEmpty, reason: '覆盖前必须隔离原始损坏数据');
      expect(
        corruptKeys.any((k) => prefs.getString(k) == '{"not": "an array"}'),
        isTrue,
      );
      // 迁移结果正常写入。
      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      expect(entries, isNotEmpty);
    });

    test('malformed non-built-in LLM entry does not discard legacy configs',
        () async {
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([
          {
            'id': 'corrupt_llm',
            'type': 'llm',
            'name': 'Corrupt LLM',
            'configs': [
              {
                'customParams': [
                  {
                    'paramName': 'legacy_param',
                    'options': [123]
                  },
                ],
              },
            ],
          },
        ]),
        'chat_configs': jsonEncode([
          {
            'providerName': 'Legacy provider',
            'host': 'https://legacy.example.com',
            'key': 'legacy-key',
            'models': [
              {'modelId': 'legacy-model', 'temperature': 0.5},
            ],
          },
        ]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final migrated = entries
          .whereType<Map<String, dynamic>>()
          .firstWhere((entry) => entry['id'] == 'migrated_llm');
      final configs = migrated['configs'] as List;
      final provider = configs.single as Map<String, dynamic>;
      expect(provider['providerName'], 'Legacy provider');
      expect(provider['key'], 'legacy-key');
      expect(
        ((provider['models'] as List).single
            as Map<String, dynamic>)['modelId'],
        'legacy-model',
      );
      expect(prefs.getString('chat_configs'), isNull);
    });

    test('merges legacy model settings into a usable LLM entry', () async {
      final existingConfig = {
        'id': 'existing_config',
        'providerName': 'Legacy provider',
        'host': 'https://legacy.example.com',
        'key': 'legacy-key',
        'models': [
          {
            'modelId': 'legacy-model',
            'typeConfig': {
              'temperature': 0.2,
              'customSetting': 0.2,
            },
          },
        ],
      };
      Map<String, dynamic> legacyConfig(double temperature) => {
            'providerName': 'Legacy provider',
            'host': 'https://legacy.example.com',
            'key': 'legacy-key',
            'models': [
              {
                'modelId': 'legacy-model',
                'temperature': temperature,
                'typeConfig': {'customSetting': temperature},
              },
            ],
          };
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([
          {
            'id': 'existing_llm',
            'type': 'llm',
            'name': 'Custom LLM',
            'configs': [existingConfig],
          },
        ]),
        'chat_configs': jsonEncode([
          legacyConfig(0.2),
          legacyConfig(0.7),
          legacyConfig(0.7),
        ]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final llmEntry = entries
          .whereType<Map<String, dynamic>>()
          .singleWhere((entry) => entry['id'] == 'existing_llm');
      final configs = llmEntry['configs'] as List;
      expect(configs, hasLength(3));
      final temperatures = configs.map((config) {
        final model = ((config as Map<String, dynamic>)['models'] as List)
            .single as Map<String, dynamic>;
        return (model['typeConfig'] as Map<String, dynamic>)['temperature'];
      });
      expect(temperatures, orderedEquals([0.2, 0.2, 0.7]));
      final customSettings = configs.map((config) {
        final model = ((config as Map<String, dynamic>)['models'] as List)
            .single as Map<String, dynamic>;
        return (model['typeConfig'] as Map<String, dynamic>)['customSetting'];
      });
      expect(customSettings, orderedEquals([0.2, 0.2, 0.7]));
      final supportStream = configs.map((config) {
        final model = ((config as Map<String, dynamic>)['models'] as List)
            .single as Map<String, dynamic>;
        return model['supportStream'] ?? false;
      });
      expect(supportStream, orderedEquals([false, true, true]));
      expect(prefs.getString('chat_configs'), isNull);
    });

    test('normalizes legacy top-level LLM model settings before merging',
        () async {
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([
          {
            'id': 'existing_llm',
            'type': 'llm',
            'name': 'Legacy LLM',
            'providerName': 'Legacy provider',
            'host': 'https://legacy.example.com',
            'key': 'legacy-key',
            'models': [
              {
                'modelId': 'legacy-model',
                'temperature': 0.2,
                'typeConfig': {'context': 4000},
              },
            ],
          },
        ]),
        'chat_configs': jsonEncode([
          {
            'providerName': 'Legacy provider',
            'host': 'https://legacy.example.com',
            'key': 'legacy-key',
            'models': [
              {'modelId': 'legacy-model', 'temperature': 0.2},
            ],
          },
          {
            'providerName': 'Legacy provider',
            'host': 'https://legacy.example.com',
            'key': 'legacy-key',
            'models': [
              {'modelId': 'legacy-model', 'temperature': 0.7},
            ],
          },
        ]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final llmEntry = entries
          .whereType<Map<String, dynamic>>()
          .singleWhere((entry) => entry['id'] == 'existing_llm');
      final configs = llmEntry['configs'] as List;
      expect(configs, hasLength(3));
      final temperatures = configs.map((config) {
        final model = ((config as Map<String, dynamic>)['models'] as List)
            .single as Map<String, dynamic>;
        return (model['typeConfig'] as Map<String, dynamic>)['temperature'];
      });
      expect(temperatures, orderedEquals([0.2, 0.2, 0.7]));
      expect(
        ((configs.first as Map<String, dynamic>)['models'] as List)
            .single['typeConfig']['context'],
        4000,
      );
      expect(prefs.getString('chat_configs'), isNull);
    });

    test('migrates per-model context/maxTokens into typeConfig', () async {
      // 回归：旧数据把压缩阈值挂在 model 上，不迁移则自动压缩静默失效。
      SharedPreferences.setMockInitialValues({
        'chat_configs': jsonEncode([
          {
            'providerName': 'Old',
            'host': '',
            'key': '',
            'models': [
              {
                'modelId': 'm1',
                'maxTokens': 4000,
                'temperature': 0.5,
                'typeConfig': {'customSetting': 'carry-forward'},
              },
            ],
          },
        ]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final migrated =
          (entries.first as Map<String, dynamic>)['configs'] as List;
      final models = (migrated.first as Map<String, dynamic>)['models'] as List;
      final typeConfig =
          (models.first as Map<String, dynamic>)['typeConfig'] as Map;
      expect(typeConfig['context'], 4000);
      expect(typeConfig['customSetting'], 'carry-forward');
    });

    test('merges safe credential metadata into an exact existing config',
        () async {
      SharedPreferences.setMockInitialValues({
        'provider_entries': jsonEncode([
          {
            'id': 'existing-llm',
            'type': 'llm',
            'name': 'Existing providers',
            'configs': [
              {
                'id': 'existing-config',
                'providerName': 'Exact provider',
                'host': 'https://api.example.test',
                'key': '',
                'models': [
                  {
                    'name': 'Exact model',
                    'modelId': 'model-id',
                    'supportStream': true,
                  },
                ],
              },
            ],
          },
        ]),
        'chat_configs': jsonEncode([
          {
            'providerName': 'Exact provider',
            'host': 'https://api.example.test',
            'key': '',
            'credentialRef': 'safe-credential-reference',
            'publicKey': 'safe-public-key-metadata',
            'models': [
              {'modelId': 'model-id', 'name': 'Exact model'},
            ],
          },
        ]),
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final config =
          (((entries.single as Map)['configs'] as List).single as Map);
      expect(config['credentialRef'], 'safe-credential-reference');
      expect(config['publicKey'], 'safe-public-key-metadata');
      expect(prefs.getString('chat_configs'), isNull);
    });

    test('rejects conflicting credential metadata without deleting source',
        () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'id': 'existing-config',
              'providerName': 'Exact provider',
              'host': 'https://api.example.test',
              'key': '',
              'credentialRef': 'existing-reference',
              'models': [
                {'name': 'Exact model', 'modelId': 'model-id'},
              ],
            },
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Exact provider',
          'host': 'https://api.example.test',
          'key': '',
          'credentialRef': 'conflicting-reference',
          'models': [
            {'modelId': 'model-id'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await expectLater(
        DataMigrationOldConfigs.migrateOldChatConfigs(prefs),
        throwsA(isA<Exception>()),
      );

      expect(prefs.getString('provider_entries'), existing);
      expect(prefs.getString('chat_configs'), legacy);
    });

    test(
        'rejects legacy inline keys for a config with a secure credential reference',
        () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'id': 'existing-config',
              'providerName': 'Referenced provider',
              'host': 'https://referenced.example.test',
              'key': '',
              'credentialRef': 'existing-reference',
              'models': [
                {'name': 'Model', 'modelId': 'model-id'},
              ],
            },
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Referenced provider',
          'host': 'https://referenced.example.test',
          'key': 'sk_legacy_config_must_not_rotate_reference',
          'models': [
            {'modelId': 'model-id'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await expectLater(
        DataMigrationOldConfigs.migrateOldChatConfigs(prefs),
        throwsA(isA<Exception>()),
      );

      expect(prefs.getString('provider_entries'), existing);
      expect(prefs.getString('chat_configs'), legacy);
    });

    test('rejects conflicting duplicate legacy configs without an LLM entry',
        () async {
      final legacy = jsonEncode([
        {
          'providerName': 'Duplicate provider',
          'host': 'https://duplicate.example.test',
          'key': 'sk_first_duplicate_legacy_key',
          'models': [
            {'modelId': 'same-model'},
          ],
        },
        {
          'providerName': 'Duplicate provider',
          'host': 'https://duplicate.example.test',
          'key': 'sk_second_duplicate_legacy_key',
          'models': [
            {'modelId': 'same-model'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({'chat_configs': legacy});
      final prefs = await SharedPreferences.getInstance();

      await expectLater(
        DataMigrationOldConfigs.migrateOldChatConfigs(prefs),
        throwsA(isA<Exception>()),
      );

      expect(prefs.getString('provider_entries'), isNull);
      expect(prefs.getString('chat_configs'), legacy);
    });

    test('preserves credential metadata from a deduplicated legacy config',
        () async {
      final legacy = jsonEncode([
        {
          'providerName': 'Duplicate provider',
          'host': 'https://duplicate.example.test',
          'key': '',
          'models': [
            {'modelId': 'same-model'},
          ],
        },
        {
          'providerName': 'Duplicate provider',
          'host': 'https://duplicate.example.test',
          'key': '',
          'credentialRef': 'safe-reference',
          'publicKey': 'safe-public-key',
          'models': [
            {'modelId': 'same-model'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({'chat_configs': legacy});
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final configs = (entries.single as Map)['configs'] as List;
      expect(configs, hasLength(1));
      expect((configs.single as Map)['credentialRef'], 'safe-reference');
      expect((configs.single as Map)['publicKey'], 'safe-public-key');
    });

    test('rejects attaching a secure reference to an existing inline key',
        () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'id': 'existing-config',
              'providerName': 'Referenced provider',
              'host': 'https://referenced.example.test',
              'key': 'sk_existing_inline_key',
              'models': [
                {'modelId': 'model-id'},
              ],
            },
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Referenced provider',
          'host': 'https://referenced.example.test',
          'key': '',
          'credentialRef': 'incoming-reference',
          'models': [
            {'modelId': 'model-id'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await expectLater(
        DataMigrationOldConfigs.migrateOldChatConfigs(prefs),
        throwsA(isA<Exception>()),
      );

      expect(prefs.getString('provider_entries'), existing);
      expect(prefs.getString('chat_configs'), legacy);
    });

    test('preserves credential metadata when an existing config has no models',
        () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'providerName': 'Empty models provider',
              'host': 'https://empty-models.example.test',
              'key': '',
              'models': [],
            },
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Empty models provider',
          'host': 'https://empty-models.example.test',
          'key': '',
          'credentialRef': 'empty-models-reference',
          'models': [],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final configs = ((entries.single as Map)['configs'] as List);
      expect((configs.single as Map)['credentialRef'], 'empty-models-reference');
    });

    test('uses a model name when the legacy model ID is empty', () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'providerName': 'Same provider',
              'host': 'https://same.example.test',
              'key': 'sk_existing_model_a',
              'models': [
                {'modelId': '', 'name': 'Model A'}
              ]
            }
          ]
        }
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Same provider',
          'host': 'https://same.example.test',
          'key': 'sk_incoming_model_b',
          'models': [
            {'modelId': '', 'name': 'Model B'}
          ]
        }
      ]);
      SharedPreferences.setMockInitialValues(
          {'provider_entries': existing, 'chat_configs': legacy});
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final configs =
          ((jsonDecode(prefs.getString('provider_entries')!) as List).single
              as Map)['configs'] as List;
      expect(configs, hasLength(2));
      final firstModel = ((configs[0] as Map)['models'] as List).single as Map;
      final secondModel = ((configs[1] as Map)['models'] as List).single as Map;
      expect(firstModel['modelId'], '');
      expect(firstModel['name'], 'Model A');
      expect(secondModel['modelId'], 'Model B');
      expect(secondModel['name'], 'Model B');
    });

    test('does not identity-match legacy configs without stable model IDs',
        () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'providerName': 'Same provider',
              'host': 'https://same.example.test',
              'key': 'sk_existing_unidentified_model',
              'models': [
                {'modelId': '', 'name': ''}
              ]
            }
          ]
        }
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Same provider',
          'host': 'https://same.example.test',
          'key': 'sk_incoming_unidentified_model',
          'models': [
            {'modelId': '', 'name': ''}
          ]
        }
      ]);
      SharedPreferences.setMockInitialValues(
          {'provider_entries': existing, 'chat_configs': legacy});
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final configs =
          ((jsonDecode(prefs.getString('provider_entries')!) as List).single
              as Map)['configs'] as List;
      expect(configs, hasLength(2));
    });

    test('checks every legacy LLM entry before appending a merged config',
        () async {
      final existing = jsonEncode([
        {
          'id': 'first-llm',
          'type': 'llm',
          'name': 'First LLM entry',
          'configs': [
            {
              'providerName': 'Unrelated provider',
              'host': 'https://unrelated.example.test',
              'key': 'sk_unrelated_existing_key',
              'models': [
                {'modelId': 'unrelated-model'}
              ]
            }
          ]
        },
        {
          'id': 'second-llm',
          'type': 'llm',
          'name': 'Second LLM entry',
          'configs': [
            {
              'providerName': 'Matching provider',
              'host': 'https://matching.example.test',
              'key': 'sk_existing_matching_key',
              'models': [
                {'modelId': 'matching-model'}
              ]
            }
          ]
        }
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Matching provider',
          'host': 'https://matching.example.test',
          'key': 'sk_conflicting_matching_key',
          'models': [
            {'modelId': 'matching-model'}
          ]
        }
      ]);
      SharedPreferences.setMockInitialValues(
          {'provider_entries': existing, 'chat_configs': legacy});
      final prefs = await SharedPreferences.getInstance();

      await expectLater(DataMigrationOldConfigs.migrateOldChatConfigs(prefs),
          throwsA(isA<Exception>()));

      expect(prefs.getString('provider_entries'), existing);
      expect(prefs.getString('chat_configs'), legacy);
    });

    test(
        'preserves top-level LLM config when chat configs cannot be merged safely',
        () async {
      final existing = jsonEncode([
        {
          'id': 'existing-legacy-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'providerName': 'Existing top-level provider',
          'host': 'https://existing-top-level.example.test',
          'key': 'sk_existing_top_level_provider_key',
          'models': [
            {'modelId': 'existing-model'},
          ],
        },
        {
          'id': 'another-existing-legacy-llm',
          'type': 'llm',
          'name': 'Another existing provider',
          'providerName': 'Another top-level provider',
          'host': 'https://another-existing-top-level.example.test',
          'key': 'sk_another_existing_top_level_provider_key',
          'models': [
            {'modelId': 'another-existing-model'},
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Incoming provider',
          'host': 'https://incoming.example.test',
          'key': 'sk_incoming_legacy_provider_key',
          'models': [
            {'modelId': 'incoming-model'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await expectLater(
        DataMigrationOldConfigs.migrateOldChatConfigs(prefs),
        throwsA(isA<Exception>()),
      );

      expect(prefs.getString('provider_entries'), existing);
      expect(prefs.getString('chat_configs'), legacy);
    });

    test('keeps migrated configs with their matching top-level LLM entries',
        () async {
      final existing = jsonEncode([
        {
          'id': 'first-llm',
          'type': 'llm',
          'name': 'First provider',
          'providerName': 'First provider',
          'host': 'https://first.example.test',
          'key': '',
          'models': [
            {'modelId': 'first-model'},
          ],
        },
        {
          'id': 'second-llm',
          'type': 'llm',
          'name': 'Second provider',
          'providerName': 'Second provider',
          'host': 'https://second.example.test',
          'key': '',
          'models': [
            {'modelId': 'second-model'},
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'First provider',
          'host': 'https://first.example.test',
          'key': '',
          'models': [
            {'modelId': 'first-model'},
          ],
        },
        {
          'providerName': 'Second provider',
          'host': 'https://second.example.test',
          'key': '',
          'models': [
            {'modelId': 'second-model'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final first = entries.whereType<Map<String, dynamic>>().singleWhere(
            (entry) => entry['id'] == 'first-llm',
          );
      final second = entries.whereType<Map<String, dynamic>>().singleWhere(
            (entry) => entry['id'] == 'second-llm',
          );
      expect(
        (first['configs'] as List)
            .cast<Map<String, dynamic>>()
            .every((config) => config['providerName'] == 'First provider'),
        isTrue,
      );
      expect(
        (second['configs'] as List)
            .cast<Map<String, dynamic>>()
            .every((config) => config['providerName'] == 'Second provider'),
        isTrue,
      );
      expect(prefs.getString('chat_configs'), isNull);
    });

    test('does not duplicate configs already represented in another LLM entry',
        () async {
      final existing = jsonEncode([
        {
          'id': 'modern-llm',
          'type': 'llm',
          'name': 'Modern provider',
          'configs': [
            {
              'providerName': 'Modern provider',
              'host': 'https://modern.example.test',
              'key': '',
              'models': [
                {'modelId': 'modern-model', 'supportStream': true},
              ],
            },
          ],
        },
        {
          'id': 'legacy-llm',
          'type': 'llm',
          'name': 'Legacy provider',
          'providerName': 'Legacy provider',
          'host': 'https://legacy.example.test',
          'key': '',
          'models': [
            {'modelId': 'legacy-model'},
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Legacy provider',
          'host': 'https://legacy.example.test',
          'key': '',
          'models': [
            {'modelId': 'legacy-model'},
          ],
        },
        {
          'providerName': 'Modern provider',
          'host': 'https://modern.example.test',
          'key': '',
          'models': [
            {'modelId': 'modern-model'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final modern = entries.whereType<Map<String, dynamic>>().singleWhere(
            (entry) => entry['id'] == 'modern-llm',
          );
      final promotedLegacy = entries.whereType<Map<String, dynamic>>().singleWhere(
            (entry) => entry['id'] == 'legacy-llm',
          );
      expect(modern['configs'], hasLength(1));
      expect(promotedLegacy['configs'], hasLength(1));
      expect(
        (((promotedLegacy['configs'] as List).single as Map)['providerName']),
        'Legacy provider',
      );
    });

    test('replaces empty credential metadata with incoming values', () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'providerName': 'Empty metadata provider',
              'host': 'https://empty-metadata.example.test',
              'key': '',
              'credentialRef': '',
              'publicKey': '',
              'models': [
                {'modelId': 'same-model', 'supportStream': true},
              ],
            },
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Empty metadata provider',
          'host': 'https://empty-metadata.example.test',
          'key': '',
          'credentialRef': 'incoming-reference',
          'publicKey': 'incoming-public-key',
          'models': [
            {'modelId': 'same-model'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final config = (((entries.single as Map)['configs'] as List).single as Map);
      expect(config['credentialRef'], 'incoming-reference');
      expect(config['publicKey'], 'incoming-public-key');
    });

    test('replaces invalid credential metadata with incoming values', () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'providerName': 'Invalid metadata provider',
              'host': 'https://invalid-metadata.example.test',
              'key': '',
              'credentialRef': 7,
              'publicKey': false,
              'models': [
                {'modelId': 'same-model', 'supportStream': true},
              ],
            },
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Invalid metadata provider',
          'host': 'https://invalid-metadata.example.test',
          'key': '',
          'credentialRef': 'valid-reference',
          'publicKey': 'valid-public-key',
          'models': [
            {'modelId': 'same-model'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final config = (((entries.single as Map)['configs'] as List).single as Map);
      expect(config['credentialRef'], 'valid-reference');
      expect(config['publicKey'], 'valid-public-key');
    });

    test('retains model settings when merging credential metadata', () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'providerName': 'Settings provider',
              'host': 'https://settings.example.test',
              'key': '',
              'models': [
                {
                  'modelId': 'same-model',
                  'typeConfig': {'temperature': 0.2},
                },
              ],
            },
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Settings provider',
          'host': 'https://settings.example.test',
          'key': '',
          'credentialRef': 'settings-reference',
          'models': [
            {
              'modelId': 'same-model',
              'temperature': 0.8,
            },
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final configs = ((entries.single as Map)['configs'] as List)
          .cast<Map<String, dynamic>>();
      final migrated = configs.singleWhere((config) {
        final model = (config['models'] as List).single as Map;
        return (model['typeConfig'] as Map)['temperature'] == 0.8;
      });
      expect(migrated['credentialRef'], 'settings-reference');
    });

    test('preserves a legacy model name when the model ID already matches',
        () async {
      final existing = jsonEncode([
        {
          'id': 'existing-llm',
          'type': 'llm',
          'name': 'Existing providers',
          'configs': [
            {
              'providerName': 'Named model provider',
              'host': 'https://named-model.example.test',
              'key': '',
              'models': [
                {
                  'modelId': 'same-model',
                  'name': 'Existing name',
                  'supportStream': true,
                },
              ],
            },
          ],
        },
      ]);
      final legacy = jsonEncode([
        {
          'providerName': 'Named model provider',
          'host': 'https://named-model.example.test',
          'key': '',
          'models': [
            {
              'modelId': 'same-model',
              'name': 'Legacy name',
              'supportStream': true,
            },
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'provider_entries': existing,
        'chat_configs': legacy,
      });
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final configs = ((entries.single as Map)['configs'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        configs.any((config) =>
            ((config['models'] as List).single as Map)['name'] == 'Legacy name'),
        isTrue,
      );
    });

    test('does not deduplicate legacy configs with different model names',
        () async {
      final legacy = jsonEncode([
        {
          'providerName': 'Duplicate provider',
          'host': 'https://duplicate.example.test',
          'key': '',
          'models': [
            {'modelId': 'same-model', 'name': 'First name'},
          ],
        },
        {
          'providerName': 'Duplicate provider',
          'host': 'https://duplicate.example.test',
          'key': '',
          'models': [
            {'modelId': 'same-model', 'name': 'Second name'},
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({'chat_configs': legacy});
      final prefs = await SharedPreferences.getInstance();

      await DataMigrationOldConfigs.migrateOldChatConfigs(prefs);

      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      final configs = ((entries.single as Map)['configs'] as List)
          .cast<Map<String, dynamic>>();
      expect(configs, hasLength(2));
      expect(
        configs.map((config) =>
            ((config['models'] as List).single as Map)['name']),
        ['First name', 'Second name'],
      );
    });
  });
}
