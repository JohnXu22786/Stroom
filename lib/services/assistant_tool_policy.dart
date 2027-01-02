import '../models/assistant.dart';
import '../models/local_skill.dart';
import '../providers/provider_config.dart';
import 'chat_adapter.dart' show kMcpSearchToolNames;
import 'chat_service.dart';
import 'http_tool_service.dart';
import 'todo_tool_service.dart';
import 'web_search_service.dart';
import 'skill_tool_service.dart';
import 'builtin_skills.dart';

bool assistantAllowsTool(
  Assistant? assistant,
  String toolName, {
  String? mcpConfigId,
}) =>
    assistant == null ||
    (!assistant.deniedToolNames.contains(toolName) &&
        (mcpConfigId == null ||
            !assistant.deniedMcpServiceIds.contains(mcpConfigId)));

bool toolIsGloballyAvailable(
  String toolName,
  ProviderEntriesState entries, {
  String? mcpConfigId,
}) {
  final resolvedConfigId =
      mcpConfigId ?? mcpConfigIdForToolName(toolName, entries);
  if (resolvedConfigId != null) {
    return isMcpConfigEnabledById(entries, resolvedConfigId);
  }
  return !disabledMcpToolNames(entries).contains(toolName);
}

class AssistantSkillSelection {
  final List<String> skillIds;
  final Set<String> deniedSkillIds;

  const AssistantSkillSelection({
    required this.skillIds,
    required this.deniedSkillIds,
  });
}

AssistantSkillSelection reconcileAssistantSkillSelection({
  required Assistant assistant,
  required List<LocalSkill> skills,
  required List<String> selectedSkillIds,
  required Set<String> lockedSkillIds,
}) {
  final skillsById = {for (final skill in skills) skill.id: skill};
  final selectedIds = selectedSkillIds.toSet();
  final nextSkillIds = <String>{
    ...assistant.skillIds.where(
      (id) =>
          lockedSkillIds.contains(id) &&
          !BuiltinSkills.contains(id) &&
          skillsById[id]?.defaultAllAssistants != true,
    ),
  };
  for (final id in selectedIds) {
    if (!BuiltinSkills.contains(id) &&
        skillsById[id]?.defaultAllAssistants != true) {
      nextSkillIds.add(id);
    }
  }

  final deniedSkillIds = Set<String>.from(assistant.deniedSkillIds);
  deniedSkillIds.removeAll(selectedIds.difference(lockedSkillIds));
  for (final skill in skills.where((item) => item.defaultAllAssistants)) {
    if (lockedSkillIds.contains(skill.id)) continue;
    if (selectedIds.contains(skill.id)) {
      deniedSkillIds.remove(skill.id);
    } else {
      deniedSkillIds.add(skill.id);
    }
  }

  return AssistantSkillSelection(
    skillIds: nextSkillIds.toList(),
    deniedSkillIds: deniedSkillIds,
  );
}

Set<String> supportedAssistantToolNames(ProviderEntriesState entries) {
  final names = <String>{
    ...ChatService.getRegisteredToolDefinitions().map((tool) => tool.name),
    ...HttpToolService.toolDefinitions.map((tool) => tool.name),
    ...TodoToolService.toolDefinitions.map((tool) => tool.name),
    ...WebSearchService.toolDefinitions.map((tool) => tool.name),
    kLoadSkillToolName,
    ...kMcpSearchToolNames,
  };
  for (final entry in entries.entries.where((entry) => entry.type == 'mcp')) {
    names.addAll(mcpPlaceholderToolNamesByConfigId(entry.configs).values);
  }
  names.addAll(disabledMcpToolNames(entries));
  return names;
}
