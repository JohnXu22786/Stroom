import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:stroom/models/built_in_prompts.dart';
import 'package:stroom/models/remote_assistant_catalog.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/locale_provider.dart';
import 'package:stroom/services/assistant_update_service.dart';

class _FailingAssistantCorruptBackupStore
    extends InMemorySharedPreferencesStore {
  _FailingAssistantCorruptBackupStore(Map<String, Object> data)
      : super.withData(data);

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (key.startsWith('flutter.assistants_corrupt_')) {
      return Future<bool>.value(false);
    }
    return super.setValue(valueType, key, value);
  }
}

class _FailingAssistantWriteStore extends InMemorySharedPreferencesStore {
  _FailingAssistantWriteStore(Map<String, Object> data) : super.withData(data);

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (key == 'flutter.assistants') return Future<bool>.value(false);
    return super.setValue(valueType, key, value);
  }
}

void main() {
  group('AssistantModel', () {
    test('official catalog identity survives persistence', () {
      final assistant = Assistant(
        name: 'Official',
        prompt: 'Prompt',
        official: true,
        officialCatalogId: 'stroom.official',
        remoteVersion: '2.0.0',
      );
      final restored = Assistant.fromMap(assistant.toMap());
      expect(restored.official, isTrue);
      expect(restored.officialCatalogId, 'stroom.official');
      expect(restored.remoteVersion, '2.0.0');
    });
    test('built-in prompt identity survives persistence and edits', () {
      final assistant = Assistant(
        name: 'Translated name',
        prompt: 'Prompt',
        builtInPromptId: 'english_teacher',
      );
      final restored = Assistant.fromMap(assistant.toMap());

      expect(restored.builtInPromptId, 'english_teacher');
      expect(restored.copyWith(name: 'Renamed').builtInPromptId,
          'english_teacher');
    });
    test('assistant capability exceptions survive save and reload', () {
      final original = Assistant(
        name: 'Capability test',
        prompt: 'Prompt',
        skillIds: const ['legacy-skill'],
        deniedSkillIds: const {'skill-a'},
        deniedToolNames: const {'write_file'},
        deniedMcpServiceIds: const {'service-a'},
      );
      final restored = Assistant.fromMap(original.toMap());
      expect(restored.skillIds, ['legacy-skill']);
      expect(restored.deniedSkillIds, {'skill-a'});
      expect(restored.deniedToolNames, {'write_file'});
      expect(restored.deniedMcpServiceIds, {'service-a'});
    });
    test('settings serialization round-trip', () {
      final original = AssistantSettings(
        temperature: 0.7,
        enableTemperature: true,
        topP: 0.9,
        enableTopP: true,
        maxTokens: 2048,
        enableMaxTokens: true,
        streamOutput: false,
        enableWebSearch: true,
        customParameters: [
          CustomParameter(name: 'top_k', type: 'number', value: 40),
          CustomParameter(name: 'verbose', type: 'boolean', value: true),
        ],
        reasoningParams: [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            enabled: false,
            options: const ['low', 'high'],
          ),
        ],
        llmParamOverrides: {
          'temperature': {'enabled': false},
          'my_option': {'value': 'custom'},
        },
      );

      final map = original.toMap();
      final restored = AssistantSettings.fromMap(map);

      expect(restored.temperature, 0.7);
      expect(restored.enableTemperature, true);
      expect(restored.topP, 0.9);
      expect(restored.enableTopP, true);
      expect(restored.maxTokens, 2048);
      expect(restored.enableMaxTokens, true);
      expect(restored.streamOutput, false);
      expect(restored.enableWebSearch, true);
      expect(restored.customParameters.length, 2);
      expect(restored.customParameters[0].name, 'top_k');
      expect(restored.customParameters[1].name, 'verbose');
      expect(restored.reasoningParams.single.paramName, 'reasoning_effort');
      expect(restored.reasoningParams.single.options, ['low', 'high']);
      expect(restored.llmParamOverrides['temperature']?['enabled'], false);
      expect(restored.llmParamOverrides['my_option']?['value'], 'custom');
    });

    test('settings defaults round-trip', () {
      final original = AssistantSettings.defaults();
      final map = original.toMap();
      final restored = AssistantSettings.fromMap(map);

      expect(restored.temperature, original.temperature);
      expect(restored.topP, original.topP);
      expect(restored.maxTokens, original.maxTokens);
      expect(restored.streamOutput, original.streamOutput);
      expect(restored.enableWebSearch, original.enableWebSearch);
    });

    test('settings fromMap ignores legacy reasoningEffort field', () {
      // Legacy data that still has reasoningEffort in the map
      final map = <String, dynamic>{
        'temperature': 0.7,
        'topP': 0.9,
        'reasoningEffort': 'high',
      };
      final restored = AssistantSettings.fromMap(map);
      // Should load without error and reasoningEffort should not exist
      expect(restored.temperature, 0.7);
      expect(restored.topP, 0.9);
    });

    test('settings toMap does not include reasoningEffort', () {
      // Use a fully non-default settings to verify the field is truly absent
      final settings = AssistantSettings(
        temperature: 0.7,
        enableTemperature: true,
        topP: 0.9,
        enableTopP: true,
        maxTokens: 2048,
        enableMaxTokens: true,
        streamOutput: false,
        enableWebSearch: true,
        maxToolCalls: 30,
        enableMaxToolCalls: true,
        frequencyPenalty: 0.5,
        enableFrequencyPenalty: true,
        presencePenalty: 0.3,
        enablePresencePenalty: true,
        seed: 777,
        enableSeed: true,
      );
      final map = settings.toMap();
      expect(
        map.containsKey('reasoningEffort'),
        isFalse,
        reason:
            'reasoningEffort should be removed from AssistantSettings toMap',
      );
    });

    // ========================================================================
    // 工具结果截断（maxToolOutputChars / enableMaxToolOutputChars）
    // ========================================================================

    test('tool output truncation defaults: 5000 字符、默认开启', () {
      final s = AssistantSettings.defaults();
      expect(s.maxToolOutputChars, 5000);
      expect(s.enableMaxToolOutputChars, isTrue);
    });

    test('tool output truncation round-trip', () {
      final original = AssistantSettings(
        maxToolOutputChars: 8000,
        enableMaxToolOutputChars: true,
      );
      final restored = AssistantSettings.fromMap(original.toMap());
      expect(restored.maxToolOutputChars, 8000);
      expect(restored.enableMaxToolOutputChars, isTrue);
    });

    test('tool output truncation disabled round-trip', () {
      final original = AssistantSettings(
        maxToolOutputChars: 1234,
        enableMaxToolOutputChars: false,
      );
      final restored = AssistantSettings.fromMap(original.toMap());
      expect(restored.maxToolOutputChars, 1234);
      expect(
        restored.enableMaxToolOutputChars,
        isFalse,
        reason: '关闭截断必须跨序列化存活（保存"不截断"后不能复活为截断）',
      );
    });

    test(
      'legacy settings map without truncation fields defaults to on+5000',
      () {
        // 旧数据没有这两个字段：默认开启、5000 字符（与构造默认一致）。
        final map = <String, dynamic>{'temperature': 0.7, 'topP': 0.9};
        final restored = AssistantSettings.fromMap(map);
        expect(restored.maxToolOutputChars, 5000);
        expect(restored.enableMaxToolOutputChars, isTrue);
      },
    );

    test('copyWith updates truncation fields without touching others', () {
      final base = AssistantSettings();
      final updated = base.copyWith(
        maxToolOutputChars: 3000,
        enableMaxToolOutputChars: false,
      );
      expect(updated.maxToolOutputChars, 3000);
      expect(updated.enableMaxToolOutputChars, isFalse);
      expect(updated.temperature, base.temperature);
      expect(updated.maxToolCalls, base.maxToolCalls);
    });

    test('assistant toMap/fromMap round-trip', () {
      final settings = AssistantSettings(
        temperature: 0.5,
        enableTemperature: true,
        topP: 0.8,
        enableTopP: true,
        maxTokens: 1024,
        enableMaxTokens: true,
        streamOutput: true,
        enableWebSearch: false,
        customParameters: [],
      );

      final original = Assistant(
        name: '测试助手',
        prompt: '你是一个有用的助手。',
        emoji: '🤖',
        description: '一个测试用助手',
        settings: settings,
        modelId: 'provider1::model1',
      );

      final map = original.toMap();
      final restored = Assistant.fromMap(map);

      expect(restored.id, original.id);
      expect(restored.name, '测试助手');
      expect(restored.prompt, '你是一个有用的助手。');
      expect(restored.emoji, '🤖');
      expect(restored.description, '一个测试用助手');
      expect(restored.modelId, 'provider1::model1');
      expect(restored.settings.temperature, 0.5);
      expect(restored.settings.enableTemperature, true);
      expect(restored.settings.topP, 0.8);
    });

    test('assistant with null modelId round-trip', () {
      final original = Assistant(
        name: 'No model',
        prompt: 'Test',
        modelId: null,
      );

      final map = original.toMap();
      final restored = Assistant.fromMap(map);

      expect(restored.modelId, isNull);
      expect(restored.name, 'No model');
    });

    test('custom parameter different types serialization', () {
      final params = [
        CustomParameter(name: 'str_param', type: 'string', value: 'hello'),
        CustomParameter(name: 'num_param', type: 'number', value: 42),
        CustomParameter(name: 'bool_param', type: 'boolean', value: false),
      ];

      for (final p in params) {
        final map = p.toMap();
        final restored = CustomParameter.fromMap(map);
        expect(restored.name, p.name);
        expect(restored.type, p.type);
        expect(restored.value, p.value);
      }
    });

    test('fromMap handles missing settings gracefully', () {
      final map = <String, dynamic>{
        'id': 'test-1',
        'name': 'Legacy',
        'prompt': 'Hello',
      };

      final assistant = Assistant.fromMap(map);
      expect(assistant.settings.temperature, 1.0);
      expect(assistant.settings.streamOutput, true);
    });

    // ========================================================================
    // Avatar: emoji only (image avatar feature removed)
    // ========================================================================

    test('assistant with custom emoji works', () {
      final original = Assistant(name: '表情助手', prompt: '你好', emoji: '😊');

      final map = original.toMap();
      final restored = Assistant.fromMap(map);

      expect(restored.emoji, '😊');
    });

    test('assistant fromMap handles legacy data gracefully', () {
      final map = <String, dynamic>{
        'id': 'legacy-1',
        'name': '旧助手',
        'prompt': '你好',
        'emoji': '🧠',
        'avatarType': 'image',
        'avatarUrl': 'https://example.com/old.png',
      };

      final assistant = Assistant.fromMap(map);
      // Legacy avatarType and avatarUrl should be ignored, emoji takes precedence
      expect(assistant.emoji, '🧠');
    });

    test('assistant toMap does not include avatarType field', () {
      final original = Assistant(name: '助手', prompt: '你好', emoji: '😊');

      final map = original.toMap();
      expect(map.containsKey('avatarType'), false);
      expect(map.containsKey('avatarUrl'), false);
    });

    // ========================================================================
    // Extended params (frequencyPenalty, presencePenalty, seed)
    // ========================================================================

    test('extended params serialization round-trip', () {
      final original = AssistantSettings(
        frequencyPenalty: 0.5,
        enableFrequencyPenalty: true,
        presencePenalty: 0.3,
        enablePresencePenalty: true,
        seed: 42,
        enableSeed: true,
      );

      final map = original.toMap();
      final restored = AssistantSettings.fromMap(map);

      expect(restored.frequencyPenalty, 0.5);
      expect(restored.enableFrequencyPenalty, true);
      expect(restored.presencePenalty, 0.3);
      expect(restored.enablePresencePenalty, true);
      expect(restored.seed, 42);
      expect(restored.enableSeed, true);
    });

    test('extended params defaults round-trip', () {
      final original = AssistantSettings.defaults();
      final map = original.toMap();
      final restored = AssistantSettings.fromMap(map);

      expect(restored.frequencyPenalty, 0.0);
      expect(restored.enableFrequencyPenalty, false);
      expect(restored.presencePenalty, 0.0);
      expect(restored.enablePresencePenalty, false);
      expect(restored.seed, isNull);
      expect(restored.enableSeed, false);
    });

    test('settings with null seed round-trips correctly', () {
      final original = AssistantSettings(seed: null, enableSeed: false);
      final map = original.toMap();
      final restored = AssistantSettings.fromMap(map);

      expect(restored.seed, isNull);
      expect(restored.enableSeed, false);
    });

    test('settings with explicit seed round-trips correctly', () {
      final original = AssistantSettings(seed: 12345, enableSeed: true);
      final map = original.toMap();
      final restored = AssistantSettings.fromMap(map);

      expect(restored.seed, 12345);
      expect(restored.enableSeed, true);
    });

    test('copyWith can explicitly clear seed without disabling it', () {
      final original = AssistantSettings(seed: 12345, enableSeed: true);

      final unchanged = original.copyWith();
      final cleared = original.copyWith(clearSeed: true);

      expect(unchanged.seed, 12345);
      expect(cleared.seed, isNull);
      expect(cleared.enableSeed, isTrue);
    });

    test('complete settings with extended params serialization', () {
      final original = AssistantSettings(
        temperature: 0.7,
        enableTemperature: true,
        topP: 0.9,
        enableTopP: true,
        maxTokens: 2048,
        enableMaxTokens: true,
        streamOutput: false,
        enableWebSearch: true,
        maxToolCalls: 30,
        enableMaxToolCalls: true,
        frequencyPenalty: 0.5,
        enableFrequencyPenalty: true,
        presencePenalty: 0.3,
        enablePresencePenalty: true,
        seed: 777,
        enableSeed: true,
        customParameters: [
          CustomParameter(name: 'top_k', type: 'number', value: 40),
        ],
      );

      final map = original.toMap();
      final restored = AssistantSettings.fromMap(map);

      expect(restored.frequencyPenalty, 0.5);
      expect(restored.enableFrequencyPenalty, true);
      expect(restored.presencePenalty, 0.3);
      expect(restored.enablePresencePenalty, true);
      expect(restored.seed, 777);
      expect(restored.enableSeed, true);
      expect(restored.temperature, 0.7);
      expect(restored.customParameters.length, 1);
    });
  });

  group('BuiltInPrompt', () {
    test('every built-in prompt has required fields', () {
      for (final p in builtInPrompts) {
        expect(p.name, isNotEmpty, reason: 'Prompt name must not be empty');
        expect(p.prompt, isNotEmpty, reason: 'Prompt text must not be empty');
        expect(p.emoji, isNotEmpty, reason: 'Prompt emoji must not be empty');
        // description is optional (can be empty)
      }
    });

    test('builtInPrompts have unique names', () {
      final names = builtInPrompts.map((p) => p.name).toList();
      expect(
        names.toSet().length,
        names.length,
        reason: 'Each built-in prompt must have a unique name',
      );
    });
  });

  group('AssistantProvider', () {
    test('saving an editor draft rejects a stale assistant revision', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();
      final created = notifier.createAssistant(
        name: 'Original',
        prompt: 'Original prompt',
      );
      final current = created.copyWith(
        name: 'Changed elsewhere',
        updatedAt: DateTime.utc(2025),
      );
      notifier.state = [current];

      final saved = await notifier.saveAssistantDraft(
        current.copyWith(name: 'Stale editor'),
        expectedUpdatedAt: created.updatedAt,
      );

      expect(saved, isFalse);
      expect(notifier.state.single.name, 'Changed elsewhere');
    });

    test('failed editor writes restore the previous assistant', () async {
      SharedPreferences.setMockInitialValues({});
      final original = Assistant(
        id: 'editor-write-failure',
        name: 'Original',
        prompt: 'Saved prompt',
      );
      final store = _FailingAssistantWriteStore({
        'flutter.assistants': jsonEncode([original.toMap()]),
      });
      final previousStore = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = store;
      try {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(assistantProvider.notifier);
        await notifier.ready;
        final current = notifier.state.single;
        final saved = await notifier.saveAssistantDraft(
          current.copyWith(
            name: 'Unsaved name',
            updatedAt: DateTime.utc(2025),
          ),
          expectedUpdatedAt: current.updatedAt,
          expectedAssistant: current,
        );

        expect(saved, isFalse);
        expect(notifier.state.single.name, 'Original');
      } finally {
        SharedPreferencesStorePlatform.instance = previousStore;
      }
    });

    test('capability updates persist skill bindings and roll back on failure',
        () async {
      SharedPreferences.setMockInitialValues({});
      final original = Assistant(
        id: 'capability-update',
        name: 'Capabilities',
        prompt: '',
        skillIds: const ['legacy-skill'],
        deniedToolNames: const {'write_file'},
      );
      final notifier = AssistantsNotifier()..state = [original];

      final saved = await notifier.updateAssistantCapabilities(
        id: original.id,
        skillIds: const ['legacy-skill', 'another-legacy-skill'],
        deniedSkillIds: const {'private-skill'},
        deniedToolNames: const {'write_file', 'delete_file'},
        deniedMcpServiceIds: const {'mcp-config-id'},
      );

      expect(saved, isTrue);
      expect(notifier.state.single.skillIds, [
        'legacy-skill',
        'another-legacy-skill',
      ]);
      expect(notifier.state.single.deniedSkillIds, {'private-skill'});
      expect(
          notifier.state.single.deniedToolNames, {'write_file', 'delete_file'});
      expect(notifier.state.single.deniedMcpServiceIds, {'mcp-config-id'});
      final persisted = jsonDecode(
        (await SharedPreferences.getInstance()).getString('assistants')!,
      ) as List;
      expect(
        Assistant.fromMap(Map<String, dynamic>.from(persisted.single)).skillIds,
        ['legacy-skill', 'another-legacy-skill'],
      );

      final failedStore = _FailingAssistantWriteStore({
        'flutter.assistants': jsonEncode([original.toMap()]),
      });
      final previousStore = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = failedStore;
      try {
        final failingNotifier = AssistantsNotifier()..state = [original];
        final failed = await failingNotifier.updateAssistantCapabilities(
          id: original.id,
          skillIds: const ['lost-update'],
          deniedSkillIds: const {'new-deny'},
          deniedToolNames: const {},
          deniedMcpServiceIds: const {},
        );

        expect(failed, isFalse);
        expect(identical(failingNotifier.state.single, original), isTrue);
      } finally {
        SharedPreferencesStorePlatform.instance = previousStore;
      }
    });

    test(
      'deletes official and custom assistants',
      () async {
        SharedPreferences.setMockInitialValues({});
        final notifier = AssistantsNotifier();
        notifier.loadFromJson(
          jsonEncode([
            Assistant(
              id: 'official-local-id',
              name: 'Official',
              prompt: 'Prompt',
              official: true,
              officialCatalogId: 'stroom.official',
            ).toMap(),
            Assistant(
              id: 'custom-id',
              name: 'Custom',
              prompt: 'Prompt',
            ).toMap(),
          ]),
        );

        expect(await notifier.deleteAssistant('official-local-id'), isTrue);
        expect(notifier.state.map((assistant) => assistant.id), [
          'custom-id',
        ]);
        final persisted = jsonDecode(
          (await SharedPreferences.getInstance()).getString('assistants')!,
        ) as List;
        expect(
          Assistant.fromMap(Map<String, dynamic>.from(persisted.single)).id,
          'custom-id',
        );
        expect(await notifier.deleteAssistant('custom-id'), isTrue);
        expect(notifier.state, isEmpty);
      },
    );
    test('recovers valid rows and backs up malformed assistant data', () async {
      final validAssistant = Assistant(
        id: 'recoverable-assistant',
        name: 'Recoverable assistant',
        prompt: 'Keep this prompt',
      );
      final originalJson = jsonEncode([
        validAssistant.toMap(),
        {
          'id': 'malformed-assistant',
          'name': 'Malformed assistant',
          'prompt': 'Bad row',
          'settings': 'not a map',
        },
      ]);
      SharedPreferences.setMockInitialValues({'assistants': originalJson});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(assistantProvider.notifier);
      await notifier.ready;

      expect(notifier.state, hasLength(1));
      expect(notifier.state.single.id, validAssistant.id);
      expect(notifier.state.single.prompt, validAssistant.prompt);

      final prefs = await SharedPreferences.getInstance();
      final backupKeys = prefs
          .getKeys()
          .where((key) => key.startsWith('assistants_corrupt_'))
          .toList();
      expect(backupKeys, hasLength(1));
      expect(prefs.getString(backupKeys.single), originalJson);
      final savedAssistants =
          jsonDecode(prefs.getString('assistants')!) as List;
      expect(savedAssistants, hasLength(1));
      expect(savedAssistants.single['id'], validAssistant.id);
    });

    test(
      'does not overwrite malformed assistant data when backup fails',
      () async {
        final validAssistant = Assistant(
          id: 'recoverable-assistant',
          name: 'Recoverable assistant',
          prompt: 'Keep this prompt',
        );
        final originalJson = jsonEncode([
          validAssistant.toMap(),
          {
            'id': 'malformed-assistant',
            'name': 'Malformed assistant',
            'prompt': 'Bad row',
            'settings': 'not a map',
          },
        ]);
        SharedPreferences.setMockInitialValues({});
        final previousStore = SharedPreferencesStorePlatform.instance;
        final store = _FailingAssistantCorruptBackupStore({
          'flutter.assistants': originalJson,
        });
        SharedPreferencesStorePlatform.instance = store;
        try {
          final container = ProviderContainer();
          addTearDown(container.dispose);

          final notifier = container.read(assistantProvider.notifier);
          await notifier.ready;

          expect(notifier.state, hasLength(1));
          expect(notifier.state.single.id, validAssistant.id);

          final storedValues = await store.getAllWithPrefix('flutter.');
          expect(storedValues['flutter.assistants'], originalJson);
          expect(
            storedValues.keys.where(
              (key) => key.startsWith('flutter.assistants_corrupt_'),
            ),
            isEmpty,
          );
        } finally {
          SharedPreferencesStorePlatform.instance = previousStore;
        }
      },
    );

    test(
      'seeds a localized default assistant for the selected locale',
      () async {
        for (final locale in [
          (
            'en_US',
            'General Assistant',
            "You are a helpful AI assistant. Answer the user's questions clearly and helpfully.",
          ),
          ('zh_CN', '通用助手', '你是一个有帮助的AI助手。请用中文回答用户的问题。'),
        ]) {
          SharedPreferences.setMockInitialValues({
            localePreferenceKey: locale.$1,
          });
          final container = ProviderContainer();
          addTearDown(container.dispose);

          final notifier = container.read(assistantProvider.notifier);
          await notifier.ready;

          expect(notifier.state, hasLength(1));
          expect(notifier.state.single.name, locale.$2);
          expect(notifier.state.single.prompt, locale.$3);
          final prefs = await SharedPreferences.getInstance();
          final saved =
              (jsonDecode(prefs.getString('assistants')!) as List).single;
          expect(saved['name'], locale.$2);
          expect(saved['prompt'], locale.$3);
        }
      },
    );

    test('keeps a stored assistant name and prompt unchanged', () async {
      final stored = Assistant(
        id: 'stored-assistant',
        name: 'User assistant',
        prompt: 'User-authored prompt',
      );
      SharedPreferences.setMockInitialValues({
        localePreferenceKey: 'zh_CN',
        'assistants': jsonEncode([stored.toMap()]),
      });
      final prefs = await SharedPreferences.getInstance();
      final originalJson = prefs.getString('assistants');
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(assistantProvider.notifier);
      await notifier.ready;

      expect(notifier.state.single.id, stored.id);
      expect(notifier.state.single.name, stored.name);
      expect(notifier.state.single.prompt, stored.prompt);
      expect(prefs.getString('assistants'), originalJson);
    });

    test('updateAssistantDefaults preserves assistant-owned skills', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      final a1 = notifier.createAssistant(name: '助手1', prompt: 'P1');
      final skill = LocalSkill(
        id: 'assistant:local:one',
        name: 'Owned skill',
        description: '',
        body: 'Private instructions',
      );
      notifier.state = [
        a1.copyWith(skills: [skill], previousRemoteSkills: [skill])
      ];
      notifier.updateAssistantDefaults(
        id: a1.id,
        defaultModelName: 'gpt-4o | OpenAI',
        defaultModelId: 'gpt-4o',
        defaultProviderName: 'OpenAI',
        defaultToolNames: {'web_search'},
      );
      notifier.updateAssistantDefaults(
        id: a1.id,
        defaultModelName: null,
        defaultModelId: null,
        defaultProviderName: null,
        defaultToolNames: {},
      );

      final updated = notifier.state.firstWhere((a) => a.id == a1.id);
      expect(updated.defaultModelName, isNull);
      expect(updated.defaultModelId, isNull);
      expect(updated.defaultProviderName, isNull);
      expect(updated.defaultToolNames, isEmpty);
      expect(updated.skills.single.id, skill.id);
      expect(updated.previousRemoteSkills!.single.id, skill.id);
    });

    test(
      'updateRemoteAssistant preserves local defaults and stores rollback',
      () async {
        SharedPreferences.setMockInitialValues({});
        final notifier = AssistantsNotifier();
        final local = notifier.createAssistant(
          name: 'Old remote assistant',
          prompt: 'Old prompt',
          defaultModelName: 'gpt-4o | OpenAI',
          defaultModelId: 'gpt-4o',
          defaultProviderName: 'OpenAI',
          defaultToolNames: {'web_search'},
          remoteUpdatePolicy: 'manual',
          remoteSecurityReview: true,
        );
        notifier.state = [
          local.copyWith(remoteMetadata: {'author': 'Old'})
        ];
        final definition = RemoteAssistantDefinition.parse('''
        {
          "schemaVersion": 1,
          "id": "remote-assistant",
          "name": "Updated remote assistant",
          "version": "2.0.0",
          "prompt": "Updated prompt",
          "settings": {"temperature": 0.2},
          "defaultModelName": "remote-model",
          "defaultToolNames": [],
          "author": "New"
        }
      ''');
        final replacement = AssistantUpdateService.replacementFromDefinition(
          definition,
        );

        await notifier.updateRemoteAssistant(
          localId: local.id,
          replacement: replacement,
          remoteVersion: '2.0.0',
          remoteFileUrl: 'https://example.com/assistant.json',
          remoteFormat: 'json',
          remoteSha256: 'abc123',
        );

        final updated = notifier.state.single;
        expect(updated.id, local.id);
        expect(updated.name, 'Old remote assistant');
        expect(updated.prompt, 'Updated prompt');
        expect(updated.defaultModelName, 'gpt-4o | OpenAI');
        expect(updated.defaultModelId, 'gpt-4o');
        expect(updated.defaultProviderName, 'OpenAI');
        expect(updated.defaultToolNames, {'web_search'});
        expect(updated.settings.temperature, 1.0);
        expect(updated.previousPrompt, 'Old prompt');
        expect(updated.previousRemoteVersion, isNull);
        expect(updated.remoteSha256, 'abc123');
        expect(updated.remoteUpdatePolicy, 'manual');
        expect(updated.remoteSecurityReview, isTrue);
        expect(updated.remoteMetadata, {'author': 'New'});
        expect(updated.previousRemoteMetadata, {'author': 'Old'});

        expect(await notifier.restoreRemoteAssistant(local.id), isTrue);
        final restored = notifier.state.single;
        expect(restored.prompt, 'Old prompt');
        expect(restored.remoteVersion, isNull);
        expect(restored.remotePromptFingerprint, isNull);
        expect(restored.remoteSha256, isNull);
        expect(restored.remoteFileUrl, isNull);
        expect(restored.remoteFormat, isNull);
        expect(restored.defaultModelId, 'gpt-4o');
        expect(restored.defaultToolNames, {'web_search'});
        expect(restored.remoteMetadata, {'author': 'Old'});
      },
    );

    test('update subscription persists and rolls back failed writes', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();
      final assistant = notifier.createAssistant(
        name: 'Remote',
        prompt: 'Prompt',
        remoteUpdatePolicy: 'off',
      );

      expect(
          await notifier.setRemoteUpdatePolicy(assistant.id, 'notify'), isTrue);
      expect(notifier.state.single.remoteUpdatePolicy, 'notify');
      final stored = (jsonDecode(
        (await SharedPreferences.getInstance()).getString('assistants')!,
      ) as List)
          .single as Map<String, dynamic>;
      expect(stored['remoteUpdatePolicy'], 'notify');

      final failing = AssistantsNotifier(persistOverride: (_) async => false);
      failing.state = [assistant];
      expect(
          await failing.setRemoteUpdatePolicy(assistant.id, 'notify'), isFalse);
      expect(failing.state.single.remoteUpdatePolicy, 'off');
    });

    test('catalog skill IDs keep enabled and disabled selections on update',
        () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();
      const oldEnabled = LocalSkill(
        id: 'old-version-enabled',
        name: 'Research',
        description: 'Research sources',
        body: 'Old body',
      );
      const oldDisabled = LocalSkill(
        id: 'old-version-disabled',
        name: 'Writing',
        description: 'Writing style',
        body: 'Old writing body',
      );
      const nextEnabled = LocalSkill(
        id: 'stable-enabled',
        name: 'Research',
        description: 'Research sources',
        body: 'Updated body',
      );
      const nextDisabled = LocalSkill(
        id: 'old-version-disabled',
        name: 'Writing v2',
        description: 'Writing style',
        body: 'Updated writing body',
      );
      final local = notifier.createAssistant(
        name: 'Remote',
        prompt: 'Old prompt',
        skills: [oldEnabled, oldDisabled],
        skillIds: [oldEnabled.id],
        remoteCatalogUrl: 'https://example.com/catalog.json',
        remoteAssistantId: 'remote',
        remoteVersion: '1.0.0',
        remoteFileUrl: 'https://example.com/v1/assistant.json',
      );

      expect(
        await notifier.updateRemoteAssistant(
          localId: local.id,
          replacement: Assistant(
            name: 'Remote',
            prompt: 'New prompt',
            skills: [nextEnabled, nextDisabled],
          ),
          remoteVersion: '2.0.0',
          remoteFileUrl: 'https://example.com/v2/assistant.json',
          remoteFormat: 'json',
          remoteSha256: 'sha-new',
        ),
        isTrue,
      );

      expect(notifier.state.single.skillIds, ['stable-enabled']);
    });

    test('confirmed bundled update applies candidate metadata', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();
      final local = notifier.createAssistant(
        name: 'Old name',
        description: 'Old description',
        emoji: '🤖',
        prompt: 'Old prompt',
      );
      const oldSkill = LocalSkill(
        id: 'assistant:local:old',
        name: 'Old',
        description: '',
        body: 'Old body',
      );
      const newSkill = LocalSkill(
        id: 'assistant:local:new',
        name: 'New',
        description: '',
        body: 'New body',
      );
      notifier.state = [
        local.copyWith(
          skills: [oldSkill],
          skillIds: [],
          remoteMetadata: {'author': 'Old'},
          official: true,
          pendingOfficialName: 'New name',
          pendingOfficialDescription: 'New description',
          pendingOfficialEmoji: '🧭',
          pendingOfficialSha256: 'digest-2',
          pendingOfficialPrompt: 'New prompt',
          pendingOfficialSkills: [newSkill],
          pendingOfficialMetadata: {'author': 'New'},
          pendingOfficialVersion: '2.0.0',
        ),
      ];

      expect(await notifier.applyPendingOfficialUpdate(local.id), isTrue);
      final updated = notifier.state.single;
      expect(updated.name, 'New name');
      expect(updated.description, 'New description');
      expect(updated.emoji, '🧭');
      expect(updated.prompt, 'New prompt');
      expect(updated.remoteVersion, '2.0.0');
      expect(updated.remoteSha256, 'digest-2');
      expect(updated.pendingOfficialPrompt, isNull);
      expect(updated.skills.single.id, newSkill.id);
      expect(updated.skillIds, [newSkill.id]);
      expect(updated.remoteMetadata, {'author': 'New'});
      expect(updated.previousRemoteSkills!.single.id, oldSkill.id);
      expect(updated.previousRemoteSkillIds, isEmpty);
      expect(updated.previousRemoteMetadata, {'author': 'Old'});
      expect(await notifier.restoreRemoteAssistant(local.id), isTrue);
      expect(notifier.state.single.skills.single.id, oldSkill.id);
      expect(notifier.state.single.skillIds, isEmpty);
      expect(notifier.state.single.remoteMetadata, {'author': 'Old'});
    });

    test('bundled update can apply without a published digest', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();
      final local = notifier.createAssistant(
        name: 'Official',
        prompt: 'Old prompt',
        official: true,
        remoteSha256: 'old-digest-metadata',
      );
      notifier.state = [
        local.copyWith(
          pendingOfficialPrompt: 'New prompt',
          pendingOfficialVersion: '2.0.0',
          pendingOfficialSha256: null,
        ),
      ];

      expect(await notifier.applyPendingOfficialUpdate(local.id), isTrue);
      expect(notifier.state.single.prompt, 'New prompt');
      expect(notifier.state.single.remoteVersion, '2.0.0');
      expect(notifier.state.single.remoteSha256, isNull);
    });

    test(
      'official rollback remembers the update version to suppress',
      () async {
        SharedPreferences.setMockInitialValues({});
        final notifier = AssistantsNotifier();
        final local = notifier.createAssistant(
          name: 'Official',
          prompt: 'Version one',
          official: true,
          remoteVersion: '1.0.0',
          remotePromptFingerprint: AssistantUpdateService.promptFingerprint(
            'Version one',
          ),
        );
        await notifier.updateRemoteAssistant(
          localId: local.id,
          replacement: Assistant(name: 'Official', prompt: 'Version two'),
          remoteVersion: '2.0.0',
          remoteFileUrl: 'https://example.com/official.json',
          remoteFormat: 'json',
          remoteSha256: 'sha-2',
        );

        expect(await notifier.restoreRemoteAssistant(local.id), isTrue);
        expect(notifier.state.single.prompt, 'Version one');
        expect(notifier.state.single.suppressedOfficialVersion, '2.0.0');
      },
    );

    test('source refresh rollback restores the original source', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();
      final local = notifier.createAssistant(
        name: 'Original name',
        description: 'Original description',
        emoji: '🤖',
        prompt: 'Original prompt',
        remoteFileUrl: 'https://example.com/old.json',
        remoteVersion: '1.0.0',
        remoteFormat: 'json',
        remoteSha256: 'sha-old',
        remoteExtensions: {'owner': 'old'},
      );
      const oldSkill = LocalSkill(
        id: 'assistant:source:old',
        name: 'Old',
        description: '',
        body: 'Old body',
      );
      const disabledSkill = LocalSkill(
        id: 'assistant:source:disabled',
        name: 'Disabled',
        description: '',
        body: 'Disabled body',
      );
      const newSkill = LocalSkill(
        id: 'assistant:source:new',
        name: 'New',
        description: '',
        body: 'New body',
      );
      notifier.state = [
        local.copyWith(
          skills: [oldSkill, disabledSkill],
          skillIds: [oldSkill.id],
          remoteMetadata: {'author': 'Old publisher'},
        ),
      ];
      expect(
        await notifier.refreshRemoteAssistantSource(
          localId: local.id,
          replacement: Assistant(
            name: 'New name',
            description: 'New description',
            emoji: '🧭',
            prompt: 'New prompt',
            skills: [oldSkill, disabledSkill, newSkill],
            remoteMetadata: {'author': 'New publisher'},
          ),
          remoteVersion: '2.0.0',
          remoteFileUrl: 'https://example.com/new.md',
          remoteFormat: 'markdown',
          remoteSha256: 'sha-new',
          remoteExtensions: {'owner': 'new'},
        ),
        isTrue,
      );
      final refreshed = notifier.state.single;
      expect(refreshed.remoteMetadata, {'author': 'New publisher'});
      expect(refreshed.skillIds, [oldSkill.id, newSkill.id]);
      expect(refreshed.skillIds, isNot(contains(disabledSkill.id)));
      notifier.updateAssistantDefaults(
        id: local.id,
        defaultModelName: 'new local model',
        defaultToolNames: {'web_search'},
      );
      expect(await notifier.restoreRemoteAssistant(local.id), isTrue);
      final restored = notifier.state.single;
      expect(restored.prompt, 'Original prompt');
      expect(restored.name, 'Original name');
      expect(restored.description, 'Original description');
      expect(restored.emoji, '🤖');
      expect(restored.remoteVersion, '1.0.0');
      expect(restored.remoteFileUrl, 'https://example.com/old.json');
      expect(restored.remoteFormat, 'json');
      expect(restored.remoteSha256, 'sha-old');
      expect(restored.remoteExtensions, {'owner': 'old'});
      expect(restored.skills.map((skill) => skill.id).toList(),
          [oldSkill.id, disabledSkill.id]);
      expect(restored.skillIds, [oldSkill.id]);
      expect(restored.remoteMetadata, {'author': 'Old publisher'});
      expect(restored.defaultModelName, 'new local model');
      expect(Assistant.fromMap(restored.toMap()).remoteExtensions, {
        'owner': 'old',
      });
    });

    test('updateAssistantDefaults stores the absolute model identity', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      final a1 = notifier.createAssistant(name: '助手1', prompt: 'P1');
      notifier.updateAssistantDefaults(
        id: a1.id,
        defaultModelName: 'gpt-4o | OpenAI',
        defaultModelId: 'gpt-4o',
        defaultProviderName: 'OpenAI',
      );

      final updated = notifier.state.firstWhere((a) => a.id == a1.id);
      expect(updated.defaultModelName, 'gpt-4o | OpenAI');
      expect(updated.defaultModelId, 'gpt-4o');
      expect(updated.defaultProviderName, 'OpenAI');
    });

    test('updateAssistantSettings updates only settings', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      final assistant = notifier.createAssistant(name: '助手', prompt: 'Test');

      notifier.updateAssistantSettings(
        assistantId: assistant.id,
        temperature: 0.3,
        enableTemperature: true,
        enableWebSearch: true,
      );

      final updated = notifier.state.firstWhere((a) => a.id == assistant.id);
      expect(updated.settings.temperature, 0.3);
      expect(updated.settings.enableTemperature, true);
      expect(updated.settings.enableWebSearch, true);
      // Other settings should remain default
      expect(updated.settings.topP, 1.0);
      expect(updated.settings.maxTokens, 4096);
    });

    test('updateAssistantDefaults updates only the target assistant', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      final a1 = notifier.createAssistant(name: '助手1', prompt: 'P1');
      final a2 = notifier.createAssistant(name: '助手2', prompt: 'P2');

      notifier.updateAssistantDefaults(
        id: a1.id,
        defaultModelName: 'gpt-4o | OpenAI',
        defaultToolNames: {'web_search'},
      );

      final updated = notifier.state.firstWhere((a) => a.id == a1.id);
      expect(updated.defaultModelName, 'gpt-4o | OpenAI');
      expect(updated.defaultToolNames, {'web_search'});

      // The other assistant is untouched
      final other = notifier.state.firstWhere((a) => a.id == a2.id);
      expect(other.defaultModelName, isNull);
      expect(other.defaultToolNames, isNull);
    });

    test('updateAssistantDefaults can return to never-configured (null)', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      final a1 = notifier.createAssistant(name: '助手1', prompt: 'P1');
      notifier.updateAssistantDefaults(
        id: a1.id,
        defaultModelName: 'gpt-4o | OpenAI',
        defaultToolNames: {'web_search'},
      );
      notifier.updateAssistantDefaults(
        id: a1.id,
        defaultModelName: null,
        clearDefaultToolNames: true,
      );

      final updated = notifier.state.firstWhere((a) => a.id == a1.id);
      expect(updated.defaultModelName, isNull);
      expect(
        updated.defaultToolNames,
        isNull,
        reason: 'clearDefaultToolNames 使助手回到"从未配置"（null）状态，'
            '新话题重新自动启用全部工具',
      );
    });

    test('updateAssistantSettings with extended params', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      final assistant = notifier.createAssistant(name: '助手', prompt: '你好');

      notifier.updateAssistantSettings(
        assistantId: assistant.id,
        frequencyPenalty: 0.5,
        enableFrequencyPenalty: true,
        presencePenalty: 0.3,
        enablePresencePenalty: true,
        seed: 42,
        enableSeed: true,
      );

      final updated = notifier.state.firstWhere((a) => a.id == assistant.id);
      expect(updated.settings.frequencyPenalty, 0.5);
      expect(updated.settings.enableFrequencyPenalty, true);
      expect(updated.settings.presencePenalty, 0.3);
      expect(updated.settings.enablePresencePenalty, true);
      expect(updated.settings.seed, 42);
      expect(updated.settings.enableSeed, true);

      // Other settings should remain default
      expect(updated.settings.temperature, 1.0);
      expect(updated.settings.topP, 1.0);
    });

    test('updateAssistantSettings can clear seed while keeping it enabled', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      final assistant = notifier.createAssistant(
        name: '助手',
        prompt: '你好',
        settings: AssistantSettings(seed: 42, enableSeed: true),
      );

      notifier.updateAssistantSettings(
        assistantId: assistant.id,
        clearSeed: true,
      );

      final updated = notifier.state.firstWhere((a) => a.id == assistant.id);
      expect(updated.settings.seed, isNull);
      expect(updated.settings.enableSeed, isTrue);
    });

    test('updateAssistantSettings with customParameters', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      final assistant = notifier.createAssistant(name: '助手', prompt: '你好');

      final customParams = [
        CustomParameter(name: 'top_k', type: 'number', value: 40),
        CustomParameter(name: 'verbose', type: 'boolean', value: true),
      ];

      notifier.updateAssistantSettings(
        assistantId: assistant.id,
        customParameters: customParams,
      );

      final updated = notifier.state.firstWhere((a) => a.id == assistant.id);
      expect(updated.settings.customParameters.length, 2);
      expect(updated.settings.customParameters[0].name, 'top_k');
      expect(updated.settings.customParameters[0].value, 40);
      expect(updated.settings.customParameters[1].name, 'verbose');
      expect(updated.settings.customParameters[1].value, true);
    });

    test('loadFromJson restores saved assistants', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      final a1 = notifier.createAssistant(name: '助手1', prompt: 'P1');
      final a2 = notifier.createAssistant(name: '助手2', prompt: 'P2');

      // Simulate saving and loading
      final json = notifier.toJson();
      final notifier2 = AssistantsNotifier();
      notifier2.loadFromJson(json);

      expect(notifier2.state.length, 2);
      expect(notifier2.state[0].name, '助手1');
      expect(notifier2.state[1].name, '助手2');
      // IDs should match
      expect(notifier2.state[0].id, a1.id);
      expect(notifier2.state[1].id, a2.id);
    });

    test('reorderAssistant moves the item and persists the order', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      notifier.createAssistant(name: '助手1', prompt: 'P1');
      notifier.createAssistant(name: '助手2', prompt: 'P2');
      notifier.createAssistant(name: '助手3', prompt: 'P3');

      // onReorderItem 语义：from 移除后插入到 to。
      notifier.reorderAssistant(0, 2);

      expect(notifier.state.map((a) => a.name).toList(), ['助手2', '助手3', '助手1']);

      // 顺序持久化：重新加载后仍是重排后的顺序
      final prefs = await SharedPreferences.getInstance();
      final json = prefs.getString('assistants');
      expect(json, isNotNull);
      final decoded = (jsonDecode(json!) as List).cast<Map<String, dynamic>>();
      expect((decoded[0]['name'] as String), '助手2');
      expect((decoded[2]['name'] as String), '助手1');
    });

    test('toJson produces valid JSON array', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      notifier.createAssistant(name: '助手1', prompt: 'P1');
      notifier.createAssistant(name: '助手2', prompt: 'P2');

      final json = notifier.toJson();
      expect(json, startsWith('['));
      expect(json, endsWith(']'));

      // Verify it's valid JSON by parsing
      final decoded = jsonDecode(json) as List;
      expect(decoded.length, 2);
      expect(decoded[0]['name'], '助手1');
      expect(decoded[1]['name'], '助手2');
    });

    test('toJson does not include avatarType field', () {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();

      notifier.createAssistant(name: '助手', prompt: '你好', emoji: '😊');

      final json = notifier.toJson();
      final decoded = jsonDecode(json) as List;
      expect(decoded[0].containsKey('avatarType'), false);
      expect(decoded[0].containsKey('avatarUrl'), false);
    });
  });

  // ========================================================================
  // 助手默认值：新建话题的默认模型 + 默认启用工具
  // ========================================================================
  group('Assistant conversation defaults', () {
    test('defaults survive toMap/fromMap round-trip', () {
      final original = Assistant(
        name: '助手',
        prompt: '你好',
        defaultModelName: 'gpt-4o | OpenAI',
        defaultModelId: 'gpt-4o',
        defaultProviderName: 'OpenAI',
        defaultToolNames: {'web_search', 'todowrite'},
      );

      final map = original.toMap();
      final restored = Assistant.fromMap(map);

      expect(restored.defaultModelName, 'gpt-4o | OpenAI');
      // 绝对身份（供应商 + 模型ID）与显示名一起持久化：重命名后仍可解析。
      expect(restored.defaultModelId, 'gpt-4o');
      expect(restored.defaultProviderName, 'OpenAI');
      expect(restored.defaultToolNames, {'web_search', 'todowrite'});
    });

    test('absolute model fields omitted from map when empty', () {
      final assistant = Assistant(
        name: '助手',
        prompt: '你好',
        defaultModelName: 'gpt-4o | OpenAI',
        defaultModelId: '',
        defaultProviderName: '',
      );
      final map = assistant.toMap();
      expect(map.containsKey('defaultModelId'), isFalse);
      expect(map.containsKey('defaultProviderName'), isFalse);
    });

    test(
      'legacy assistant map with only display name parses with null ids',
      () {
        final map = <String, dynamic>{
          'id': 'legacy-1',
          'name': '旧助手',
          'prompt': '你好',
          'defaultModelName': 'gpt-4o | OpenAI',
        };

        final assistant = Assistant.fromMap(map);
        expect(assistant.defaultModelName, 'gpt-4o | OpenAI');
        expect(assistant.defaultModelId, isNull);
        expect(assistant.defaultProviderName, isNull);
      },
    );

    test('configured-empty tool set round-trips as non-null empty', () {
      final original = Assistant(
        name: '助手',
        prompt: '你好',
        defaultModelName: null,
        defaultToolNames: {},
      );

      final map = original.toMap();
      final restored = Assistant.fromMap(map);

      expect(restored.defaultModelName, isNull);
      expect(
        restored.defaultToolNames,
        isNotNull,
        reason: '配置过但全关（空集合）必须与"从未配置"（null）区分，'
            '否则新话题会退回自动启用全部工具',
      );
      expect(restored.defaultToolNames, isEmpty);
    });

    test('unconfigured tool set round-trips as null', () {
      final original = Assistant(name: '助手', prompt: '你好');

      final map = original.toMap();
      final restored = Assistant.fromMap(map);

      expect(restored.defaultToolNames, isNull);
    });

    test('fromMap migrates legacy todoread default to todowrite', () {
      // 旧版本把 todo 拆成 todowrite / todoread；合并后显式配置过
      // todoread 的助手默认工具集必须迁移为新工具名，否则该助手下
      // 新建的话题里 todo 工具会静默失效。
      final legacyMap = <String, dynamic>{
        'id': 'legacy-assistant',
        'name': '旧助手',
        'prompt': '你好',
        'defaultToolNames': ['todoread', 'web_search'],
      };

      final assistant = Assistant.fromMap(legacyMap);
      expect(assistant.defaultToolNames, {'todowrite', 'web_search'});
    });

    test('fromMap leaves already-migrated todowrite default untouched', () {
      final map = <String, dynamic>{
        'id': 'new-assistant',
        'name': '新助手',
        'prompt': '你好',
        'defaultToolNames': ['todowrite', 'web_search'],
      };

      final assistant = Assistant.fromMap(map);
      expect(assistant.defaultToolNames, {'todowrite', 'web_search'});
    });

    test('legacy assistant map without new fields parses with defaults', () {
      final map = <String, dynamic>{
        'id': 'legacy-1',
        'name': '旧助手',
        'prompt': '你好',
      };

      final assistant = Assistant.fromMap(map);
      expect(assistant.defaultModelName, isNull);
      expect(assistant.defaultToolNames, isNull);
    });
  });

  group('Conversation assistantId', () {
    test('conversation fromMap restores assistantId', () {
      final map = <String, dynamic>{
        'id': 'conv-1',
        'title': '话题',
        'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
        'messages': <dynamic>[],
        'isPinned': false,
        'sortOrder': 0,
        'assistantId': 'assistant-456',
      };

      final conv = Conversation.fromMap(map);
      expect(conv.assistantId, 'assistant-456');
    });

    test('conversation toMap includes assistantId when set', () {
      final conv = Conversation(title: '话题', assistantId: 'assistant-789');

      final map = conv.toMap();
      expect(map['assistantId'], 'assistant-789');
    });

    test('conversation toMap omits assistantId when null (legacy)', () {
      final conv = Conversation(title: '话题');

      final map = conv.toMap();
      expect(map.containsKey('assistantId'), false);
    });

    test(
      'legacy conversation (no assistantId) fromMap returns null assistantId',
      () {
        final map = <String, dynamic>{
          'id': 'conv-1',
          'title': '旧话题',
          'createdAt': DateTime.now().toIso8601String(),
          'updatedAt': DateTime.now().toIso8601String(),
          'messages': <dynamic>[],
          'isPinned': false,
          'sortOrder': 0,
        };

        final conv = Conversation.fromMap(map);
        expect(conv.assistantId, isNull);
      },
    );
  });

  group('Migration: old conversations with null assistantId', () {
    test(
      'migration assigns default assistant id to old conversations',
      () async {
        SharedPreferences.setMockInitialValues({});

        // Pre-populate with a default assistant
        final defaultAssistant = Assistant(
          name: '默认助手',
          prompt: '你是一个有帮助的AI助手。',
        );
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'assistants',
          jsonEncode([defaultAssistant.toMap()]),
        );

        // Pre-populate with legacy conversations (no assistantId)
        final legacyConversations = [
          Conversation(title: '旧对话1'),
          Conversation(title: '旧对话2'),
        ];
        await prefs.setString(
          'conversations',
          jsonEncode(legacyConversations.map((c) => c.toMap()).toList()),
        );

        // Run migration
        final migrated = await migrateConversationsFromPrefs(prefs);

        // After migration, conversations should have assistantId
        expect(migrated, isNotNull);
        expect(migrated!.length, 2);
        for (final conv in migrated) {
          expect(conv.assistantId, isNotNull);
          expect(conv.assistantId, defaultAssistant.id);
        }

        // Also verify persisted data
        final conversationsJson = prefs.getString('conversations');
        final conversations = (jsonDecode(conversationsJson!) as List)
            .cast<Map<String, dynamic>>();
        expect(conversations[0]['assistantId'], defaultAssistant.id);
        expect(conversations[1]['assistantId'], defaultAssistant.id);
      },
    );

    test(
      'migration does not touch conversations that already have assistantId',
      () async {
        SharedPreferences.setMockInitialValues({});

        final defaultAssistant = Assistant(
          name: '默认助手',
          prompt: '你是一个有帮助的AI助手。',
        );
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'assistants',
          jsonEncode([defaultAssistant.toMap()]),
        );

        // Pre-populate with conversations that already have assistantId
        final existingConversations = [
          Conversation(title: '新对话1', assistantId: 'existing-a1'),
          Conversation(title: '新对话2', assistantId: 'existing-a2'),
        ];
        await prefs.setString(
          'conversations',
          jsonEncode(existingConversations.map((c) => c.toMap()).toList()),
        );

        // Run migration
        await migrateConversationsFromPrefs(prefs);

        // Verify assistant IDs preserved
        final conversationsJson = prefs.getString('conversations');
        final conversations = (jsonDecode(conversationsJson!) as List)
            .cast<Map<String, dynamic>>();
        expect(conversations[0]['assistantId'], 'existing-a1');
        expect(conversations[1]['assistantId'], 'existing-a2');
      },
    );

    test(
      'migration is idempotent — running twice produces same result',
      () async {
        SharedPreferences.setMockInitialValues({});

        final defaultAssistant = Assistant(
          name: '默认助手',
          prompt: '你是一个有帮助的AI助手。',
        );
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'assistants',
          jsonEncode([defaultAssistant.toMap()]),
        );

        // Pre-populate with a legacy conversation
        await prefs.setString(
          'conversations',
          jsonEncode([Conversation(title: '旧对话').toMap()]),
        );

        // First run
        final migrated1 = await migrateConversationsFromPrefs(prefs);
        expect(migrated1, isNotNull);
        expect(migrated1!.first.assistantId, defaultAssistant.id);

        // Second run — should return null (already migrated)
        final migrated2 = await migrateConversationsFromPrefs(prefs);
        expect(migrated2, isNull);

        // Verify data is still correct in prefs
        final conversationsJson = prefs.getString('conversations');
        final conversations = (jsonDecode(conversationsJson!) as List)
            .cast<Map<String, dynamic>>();
        expect(conversations.length, 1);
        expect(conversations[0]['assistantId'], defaultAssistant.id);
      },
    );

    test(
        'migration creates default assistant when none exists and migrates conversations',
        () async {
      SharedPreferences.setMockInitialValues({localePreferenceKey: 'zh_CN'});
      final prefs = await SharedPreferences.getInstance();

      // Pre-populate with legacy conversations (no assistantId)
      final legacyConversations = [
        Conversation(title: '旧对话1'),
        Conversation(title: '旧对话2'),
      ];
      await prefs.setString(
        'conversations',
        jsonEncode(legacyConversations.map((c) => c.toMap()).toList()),
      );

      // No assistants in prefs — migration should create the default assistant
      final result = await migrateConversationsFromPrefs(prefs);
      expect(result, isNotNull);
      expect(result!.length, 2);
      for (final conv in result) {
        expect(conv.assistantId, isNotNull);
      }

      // Verify the default assistant was created in prefs
      final assistantsJson = prefs.getString('assistants');
      expect(assistantsJson, isNotNull);
      final assistants =
          (jsonDecode(assistantsJson!) as List).cast<Map<String, dynamic>>();
      expect(assistants.length, 1);
      expect(assistants[0]['name'], '通用助手');

      // Verify conversations have the new assistant's ID
      final conversationsJson = prefs.getString('conversations');
      final conversations =
          (jsonDecode(conversationsJson!) as List).cast<Map<String, dynamic>>();
      expect(conversations[0]['assistantId'], assistants[0]['id']);
      expect(conversations[1]['assistantId'], assistants[0]['id']);

      // Verify the guard flag is set
      expect(prefs.getBool('migrated_old_conversations'), isTrue);
    });

    test('migration uses English for a new default assistant', () async {
      SharedPreferences.setMockInitialValues({localePreferenceKey: 'en_US'});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'conversations',
        jsonEncode([Conversation(title: 'Legacy conversation').toMap()]),
      );

      await migrateConversationsFromPrefs(prefs);

      final assistants = (jsonDecode(prefs.getString('assistants')!) as List)
          .cast<Map<String, dynamic>>();
      expect(assistants.single['name'], 'General Assistant');
      expect(
        assistants.single['prompt'],
        "You are a helpful AI assistant. Answer the user's questions clearly and helpfully.",
      );
    });

    test(
      'migration creates default assistant with expected properties',
      () async {
        SharedPreferences.setMockInitialValues({localePreferenceKey: 'zh_CN'});
        final prefs = await SharedPreferences.getInstance();

        await prefs.setString(
          'conversations',
          jsonEncode([Conversation(title: '旧对话').toMap()]),
        );

        await migrateConversationsFromPrefs(prefs);

        final assistantsJson = prefs.getString('assistants');
        final assistants =
            (jsonDecode(assistantsJson!) as List).cast<Map<String, dynamic>>();
        expect(assistants.length, 1);
        expect(assistants[0]['name'], '通用助手');
        expect(assistants[0]['emoji'], '🤖');
        expect(assistants[0]['description'], '');
        expect(assistants[0]['prompt'], '你是一个有帮助的AI助手。请用中文回答用户的问题。');
      },
    );

    test(
      'migration does not duplicate default assistant when one already exists',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        // Pre-populate with an existing assistant
        const existingAssistantId = 'existing-001';
        final existingAssistant = Assistant(
          id: existingAssistantId,
          name: '我的助手',
          prompt: '你好',
          emoji: '😊',
          description: '已有助手',
        );
        await prefs.setString(
          'assistants',
          jsonEncode([existingAssistant.toMap()]),
        );

        // Pre-populate with legacy conversations
        await prefs.setString(
          'conversations',
          jsonEncode([Conversation(title: '旧对话').toMap()]),
        );

        await migrateConversationsFromPrefs(prefs);

        // Verify only ONE assistant exists (no duplicate)
        final assistantsJson = prefs.getString('assistants');
        final assistants =
            (jsonDecode(assistantsJson!) as List).cast<Map<String, dynamic>>();
        expect(assistants.length, 1);
        expect(assistants[0]['id'], existingAssistantId);
        expect(assistants[0]['name'], existingAssistant.name);
        expect(assistants[0]['prompt'], existingAssistant.prompt);

        // Verify conversation was migrated to the existing assistant
        final conversationsJson = prefs.getString('conversations');
        final conversations = (jsonDecode(conversationsJson!) as List)
            .cast<Map<String, dynamic>>();
        expect(conversations[0]['assistantId'], existingAssistantId);
      },
    );

    test('migration returns null when already migrated', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('migrated_old_conversations', true);

      final result = await migrateConversationsFromPrefs(prefs);
      expect(result, isNull);
    });
  });
}
