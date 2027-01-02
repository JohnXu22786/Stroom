import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/builtin_skills.dart';
import 'package:stroom/services/capability_permissions.dart';
import 'package:stroom/services/skill_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
  });

  test('corrupt provider records cannot reopen tools', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = CapabilityPermissionStore.instance;
    await prefs.setString('provider_entries', '{');
    expect(await store.isToolGloballyEnabled('web_search'), isFalse);
    expect(await store.isToolGloballyEnabled('http_search'), isFalse);
    expect(
      await store.isToolGloballyEnabled('remote', mcpConfigId: 'c'),
      isFalse,
    );
  });

  test(
    'global skill gate preserves legacy bindings and grants new skills',
    () async {
      final library = SkillLibrary.instance;
      final legacy = await library.create(
        name: 'Legacy skill',
        description: 'Legacy skill skill fixture.',
        body: 'Existing instructions',
        defaultAllAssistants: false,
      );
      final added = await library.create(
        name: 'New skill',
        description: 'New skill skill fixture.',
        body: 'New guidance',
      );
      final boundAssistant = Assistant(
        name: 'Assistant',
        prompt: '',
        skillIds: [legacy.id],
      );
      final store = CapabilityPermissionStore.instance;

      expect(await store.allowedSkillIdsFor(boundAssistant), {
        legacy.id,
        added.id,
        kIntelligentUiCapabilityId,
        kChemicalStructureSkillId,
      });
      final off = (await store.read()).copyWith(skillsEnabled: false);
      await store.write(off);
      expect(await store.allowedSkillIdsFor(boundAssistant), isEmpty);
    },
  );

  test(
    'built-in Intelligent UI is granted by default and follows gates',
    () async {
      final store = CapabilityPermissionStore.instance;
      const owned = LocalSkill(
        id: 'assistant:local:owned',
        name: 'Owned',
        description: '',
        body: 'Private instructions',
      );
      final assistant = Assistant(
        name: 'Assistant',
        prompt: '',
        skills: [owned],
        skillIds: [owned.id],
      );
      expect(
        await store.allowedSkillIdsFor(assistant),
        contains(kIntelligentUiCapabilityId),
      );
      expect(
        await store.allowedSkillIdsFor(
          assistant.copyWith(deniedSkillIds: {kIntelligentUiCapabilityId}),
        ),
        isNot(contains(kIntelligentUiCapabilityId)),
      );
      await store.write(
        (await store.read()).copyWith(
          disabledSkillIds: {kIntelligentUiCapabilityId, owned.id},
        ),
      );
      expect(
        await store.allowedSkillIdsFor(assistant),
        isNot(contains(kIntelligentUiCapabilityId)),
      );
      expect(
          await store.allowedSkillIdsFor(assistant), isNot(contains(owned.id)));
    },
  );

  test('malformed and unsupported global settings fail closed', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = CapabilityPermissionStore.instance;
    await prefs.setString('capability_permissions_v1', '{bad json');
    expect((await store.read()).skillsEnabled, isFalse);
    await prefs.setString(
      'capability_permissions_v1',
      jsonEncode({'version': 9, 'skillsEnabled': true, 'disabledSkillIds': []}),
    );
    expect((await store.read()).skillsEnabled, isFalse);
  });

  test(
    'tool-time authorization re-reads persisted assistant exceptions',
    () async {
      final store = CapabilityPermissionStore.instance;
      final skill = await SkillLibrary.instance.create(
        name: 'Loadable',
        description: 'Loadable skill fixture.',
        body: 'Current instructions',
      );
      final assistant = Assistant(
        id: 'current-assistant',
        name: 'Current assistant',
        prompt: '',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('assistants', jsonEncode([assistant.toMap()]));
      expect(
        await store.allowsSkillForAssistantId(assistant.id, skill.id),
        isTrue,
      );

      await prefs.setString(
        'assistants',
        jsonEncode([
          assistant.copyWith(deniedSkillIds: {skill.id}).toMap(),
        ]),
      );
      expect(
        await store.allowsSkillForAssistantId(assistant.id, skill.id),
        isFalse,
      );
    },
  );

  test(
    'tool authorization uses MCP config IDs and current global gates',
    () async {
      final config = ProviderConfigItem(
        id: 'actual-mcp-config-id',
        providerName: 'Research server',
        groupId: builtinMcpServicesGroupId,
        models: [
          ModelConfig(
            name: 'Research server',
            modelId: 'research-server',
            typeConfig: {'transport': 'sse', 'url': 'https://example.test'},
          ),
        ],
      );
      final entry = ProviderEntry(
        id: 'mcp-entry-id-is-not-the-service-id',
        type: 'mcp',
        name: 'MCP',
        configs: [config],
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('provider_entries', jsonEncode([entry.toMap()]));
      await prefs.setString(
        'mcp_provider_groups',
        jsonEncode(
          builtinMcpProviderGroups.map((group) => group.toMap()).toList(),
        ),
      );
      final assistant = Assistant(
        id: 'mcp-tool-assistant',
        name: 'MCP tool assistant',
        prompt: '',
        deniedMcpServiceIds: {entry.id},
      );
      await prefs.setString('assistants', jsonEncode([assistant.toMap()]));
      final store = CapabilityPermissionStore.instance;
      final placeholderToolName = mcpPlaceholderToolNamesByConfigId(
        entry.configs,
      ).values.single;

      expect(
        await store.allowsToolForAssistantId(assistant.id, placeholderToolName),
        isTrue,
        reason: 'service exceptions are keyed by ProviderConfigItem.id',
      );

      await prefs.setString(
        'assistants',
        jsonEncode([
          assistant.copyWith(deniedMcpServiceIds: {config.id}).toMap(),
        ]),
      );
      expect(
        await store.allowsToolForAssistantId(
          assistant.id,
          'research_read',
          mcpConfigId: config.id,
        ),
        isFalse,
      );

      await prefs.setString('assistants', jsonEncode([assistant.toMap()]));
      final disabledConfig = config.copy()..enabled = false;
      await prefs.setString(
        'provider_entries',
        jsonEncode([
          ProviderEntry(
            id: entry.id,
            type: entry.type,
            name: entry.name,
            configs: [disabledConfig],
          ).toMap(),
        ]),
      );
      expect(
        await store.allowsToolForAssistantId(
          assistant.id,
          'research_read',
          mcpConfigId: config.id,
        ),
        isFalse,
        reason: 'a stale request cannot use a globally disabled MCP config',
      );
    },
  );
}
