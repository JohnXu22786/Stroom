import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/assistant_tool_policy.dart';
import 'package:stroom/services/builtin_skills.dart';
import 'package:stroom/services/intelligent_ui_skill.dart';

void main() {
  test('includes built-in Stroom tools in the accepted tool-name set', () {
    final names = supportedAssistantToolNames(const ProviderEntriesState());

    expect(names, contains('todowrite'));
    expect(names, contains('web_search'));
    expect(names, contains('brave_web_search'));
    expect(names, isNot(contains('third_party_unknown_tool')));
  });

  test('inherited skills become assistant denies without explicit bindings',
      () {
    final inherited = LocalSkill(
      id: 'new-default-skill',
      name: 'Default skill',
      description: '',
      body: 'Instructions',
      defaultAllAssistants: true,
    );
    final assistant = Assistant(name: 'Helper', prompt: '');

    final unchecked = reconcileAssistantSkillSelection(
      assistant: assistant,
      skills: [inherited],
      selectedSkillIds: const [],
      lockedSkillIds: const {},
    );
    expect(unchecked.skillIds, isEmpty);
    expect(unchecked.deniedSkillIds, {inherited.id});

    final rechecked = reconcileAssistantSkillSelection(
      assistant: assistant.copyWith(deniedSkillIds: unchecked.deniedSkillIds),
      skills: [inherited],
      selectedSkillIds: [inherited.id],
      lockedSkillIds: const {},
    );
    expect(rechecked.skillIds, isEmpty);
    expect(rechecked.deniedSkillIds, isEmpty);
  });

  test('built-in selections persist as assistant denies without explicit ids',
      () {
    final assistant = Assistant(
      name: 'Helper',
      prompt: '',
      deniedSkillIds: {kChemicalStructureSkillId},
    );
    final skills = BuiltinSkills.listings.toList();
    final selected = reconcileAssistantSkillSelection(
      assistant: assistant,
      skills: skills,
      selectedSkillIds: [kIntelligentUiSkillId],
      lockedSkillIds: const {},
    );

    expect(selected.skillIds, isEmpty);
    expect(selected.deniedSkillIds, {kChemicalStructureSkillId});

    final lockedOff = reconcileAssistantSkillSelection(
      assistant: assistant,
      skills: skills,
      selectedSkillIds: [kIntelligentUiSkillId, kChemicalStructureSkillId],
      lockedSkillIds: {kChemicalStructureSkillId},
    );
    expect(lockedOff.skillIds, isEmpty);
    expect(lockedOff.deniedSkillIds, {kChemicalStructureSkillId});
  });

  test('legacy selections bind explicitly and locked bindings are preserved',
      () {
    final legacy = LocalSkill(
      id: 'legacy-bound',
      name: 'Legacy skill',
      description: '',
      body: 'Instructions',
    );
    final selectedLegacy = LocalSkill(
      id: 'legacy-selected',
      name: 'Selected legacy skill',
      description: '',
      body: 'Instructions',
    );
    final inherited = LocalSkill(
      id: 'global-locked',
      name: 'Global skill',
      description: '',
      body: 'Instructions',
      defaultAllAssistants: true,
    );
    final assistant = Assistant(
      name: 'Helper',
      prompt: '',
      skillIds: [legacy.id, inherited.id],
      deniedSkillIds: {inherited.id},
    );

    final result = reconcileAssistantSkillSelection(
      assistant: assistant,
      skills: [legacy, selectedLegacy, inherited],
      selectedSkillIds: [selectedLegacy.id],
      lockedSkillIds: {legacy.id, inherited.id},
    );

    expect(result.skillIds.toSet(), {legacy.id, selectedLegacy.id});
    expect(result.deniedSkillIds, {inherited.id});
  });
}
