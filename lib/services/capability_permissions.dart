import 'dart:convert';

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/assistant.dart';
import '../models/local_skill.dart';
import '../providers/provider_config.dart';
import 'builtin_skills.dart';
import 'skill_library.dart';
import 'intelligent_ui_skill.dart';

const String kIntelligentUiCapabilityId = kIntelligentUiSkillId;
const String _capabilitySettingsKey = 'capability_permissions_v1';

/// Persisted global capability gates. Assistant exceptions live on [Assistant]
/// and are intentionally not rewritten when a global gate changes.
class CapabilityPermissions {
  final bool skillsEnabled;
  final Set<String> disabledSkillIds;

  const CapabilityPermissions({
    this.skillsEnabled = true,
    this.disabledSkillIds = const {},
  });

  bool allowsSkill(String id) =>
      skillsEnabled && !disabledSkillIds.contains(id);

  Map<String, Object?> toMap() => {
        'version': 1,
        'skillsEnabled': skillsEnabled,
        'disabledSkillIds': disabledSkillIds.toList()..sort(),
      };

  factory CapabilityPermissions.fromMap(Map<String, dynamic> map) {
    if (map['version'] != 1 ||
        map['skillsEnabled'] is! bool ||
        map['disabledSkillIds'] is! List ||
        (map['disabledSkillIds'] as List).any((id) => id is! String)) {
      return const CapabilityPermissions(skillsEnabled: false);
    }
    return CapabilityPermissions(
      skillsEnabled: map['skillsEnabled'] as bool? ?? true,
      disabledSkillIds:
          (map['disabledSkillIds'] as List?)?.whereType<String>().toSet() ??
              const {},
    );
  }

  CapabilityPermissions copyWith({
    bool? skillsEnabled,
    Set<String>? disabledSkillIds,
  }) =>
      CapabilityPermissions(
        skillsEnabled: skillsEnabled ?? this.skillsEnabled,
        disabledSkillIds: disabledSkillIds ?? this.disabledSkillIds,
      );
}

/// Small storage boundary used by capability UI and request admission checks.
class CapabilityPermissionStore {
  CapabilityPermissionStore._();
  static final instance = CapabilityPermissionStore._();

  Future<CapabilityPermissions> read() async {
    final raw = (await SharedPreferences.getInstance()).getString(
      _capabilitySettingsKey,
    );
    if (raw == null || raw.isEmpty) return const CapabilityPermissions();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return CapabilityPermissions.fromMap(decoded);
      }
    } catch (_) {
      // A malformed preference must not reopen access while storage is bad.
      return const CapabilityPermissions(skillsEnabled: false);
    }
    return const CapabilityPermissions(skillsEnabled: false);
  }

  Future<void> write(CapabilityPermissions value) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(value.toMap());
    if (!await prefs.setString(_capabilitySettingsKey, raw) ||
        prefs.getString(_capabilitySettingsKey) != raw) {
      throw StateError('Could not save capability permissions.');
    }
  }

  Future<Set<String>> allowedSkillIdsFor(Assistant assistant) async {
    final permissions = await read();
    if (!permissions.skillsEnabled) return const {};
    final skills = await SkillLibrary.instance.list();
    return {
      ...assistant.skills
          .where(
            (skill) =>
                assistant.skillIds.contains(skill.id) &&
                !permissions.disabledSkillIds.contains(skill.id) &&
                !assistant.deniedSkillIds.contains(skill.id),
          )
          .map((skill) => skill.id),
      ...skills
          .where(
            (skill) =>
                !permissions.disabledSkillIds.contains(skill.id) &&
                !assistant.deniedSkillIds.contains(skill.id) &&
                (skill.defaultAllAssistants ||
                    assistant.skillIds.contains(skill.id)),
          )
          .map((skill) => skill.id),
      for (final skill in BuiltinSkills.listings)
        if (permissions.allowsSkill(skill.id) &&
            !assistant.deniedSkillIds.contains(skill.id))
          skill.id,
    };
  }

  Future<bool> allowsSkillFor(Assistant assistant, String id) async =>
      (await allowedSkillIdsFor(assistant)).contains(id);

  /// Re-reads the persisted assistant and global gates at tool execution time,
  /// so a long-lived stream cannot rely on stale permission snapshots.
  Future<bool> allowsSkillForAssistantId(String assistantId, String id) async {
    final assistant = await _readAssistant(assistantId);
    if (assistant?.skills.any((skill) => skill.id == id) == true) {
      final permissions = await read();
      return permissions.skillsEnabled &&
          !permissions.disabledSkillIds.contains(id) &&
          assistant!.skillIds.contains(id) &&
          !assistant.deniedSkillIds.contains(id);
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('assistants');
    if (raw == null || raw.isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return false;
      final row = decoded
          .whereType<Map>()
          .where((item) => item['id'] == assistantId)
          .firstOrNull;
      if (row == null) return false;
      return await allowsSkillFor(
        Assistant.fromMap(Map<String, dynamic>.from(row)),
        id,
      );
    } catch (_) {
      return false;
    }
  }

  Future<List<LocalSkill>> skillsForAssistantId(String assistantId) async =>
      (await _readAssistant(assistantId))?.skills ?? const [];

  Future<bool> allowsToolForAssistantId(
    String assistantId,
    String name, {
    String? mcpConfigId,
  }) async {
    final assistant = await _readAssistant(assistantId);
    if (assistant == null || assistant.deniedToolNames.contains(name)) {
      return false;
    }
    final entries = await _readProviderEntries();
    final resolvedConfigId = entries == null
        ? mcpConfigId
        : mcpConfigId ?? mcpConfigIdForToolName(name, entries);
    if (!await isToolGloballyEnabled(
      name,
      mcpConfigId: resolvedConfigId,
      entries: entries,
    )) {
      return false;
    }
    return resolvedConfigId == null ||
        !assistant.deniedMcpServiceIds.contains(resolvedConfigId);
  }

  /// Checks the current global service/tool switches at execution time.
  /// [mcpConfigId] is supplied by the live MCP route when a discovered tool
  /// name cannot be resolved from its placeholder name alone.
  Future<bool> isToolGloballyEnabled(
    String name, {
    String? mcpConfigId,
    ProviderEntriesState? entries,
  }) async {
    final current = entries ?? await _readProviderEntries();
    if (current == null) {
      // A live manager can publish tools before the first preference
      // write. Distinguish an absent record from a malformed one.
      try {
        final prefs = await SharedPreferences.getInstance();
        return !prefs.containsKey('provider_entries') &&
            !prefs.containsKey('mcp_provider_groups') &&
            !(prefs.getStringList('disabled_builtin_tool_names') ?? const [])
                .contains(name);
      } on MissingPluginException {
        // No preference backend is registered. Keep in-memory manager gates.
        return true;
      } catch (_) {
        return false;
      }
    }
    final resolvedConfigId =
        mcpConfigId ?? mcpConfigIdForToolName(name, current);
    if (resolvedConfigId != null) {
      return isMcpConfigEnabledById(current, resolvedConfigId);
    }
    return !disabledMcpToolNames(current).contains(name);
  }

  Future<ProviderEntriesState?> _readProviderEntries() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawEntries = prefs.getString('provider_entries');
      if (rawEntries == null) return null;
      final decodedEntries = jsonDecode(rawEntries);
      if (decodedEntries is! List) return null;
      final entries = decodedEntries
          .whereType<Map>()
          .map((row) => ProviderEntry.fromMap(Map<String, dynamic>.from(row)))
          .toList(growable: false);

      var groups = builtinMcpProviderGroups;
      final rawGroups = prefs.getString('mcp_provider_groups');
      if (rawGroups != null && rawGroups.isNotEmpty) {
        final decodedGroups = jsonDecode(rawGroups);
        if (decodedGroups is! List) return null;
        groups = decodedGroups
            .whereType<Map>()
            .map(
              (row) => McpProviderGroup.fromMap(Map<String, dynamic>.from(row)),
            )
            .toList(growable: false);
      }
      return ProviderEntriesState(
        entries: entries,
        mcpGroups: groups,
        disabledBuiltinToolNames:
            prefs.getStringList('disabled_builtin_tool_names')?.toSet() ??
                const {},
      );
    } catch (_) {
      // Corrupt global service settings must not keep an old route usable.
      return null;
    }
  }

  Future<Assistant?> _readAssistant(String assistantId) async {
    final raw = (await SharedPreferences.getInstance()).getString('assistants');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final row = decoded
          .whereType<Map>()
          .where((item) => item['id'] == assistantId)
          .firstOrNull;
      return row == null
          ? null
          : Assistant.fromMap(Map<String, dynamic>.from(row));
    } catch (_) {
      return null;
    }
  }
}
