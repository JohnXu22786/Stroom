import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../models/assistant.dart';
import '../models/local_skill.dart';
import '../providers/assistant_provider.dart';
import '../providers/capability_permissions_provider.dart';
import '../providers/provider_config.dart';
import '../services/assistant_tool_policy.dart';
import '../services/capability_permissions.dart';
import '../services/skill_library.dart';
import '../services/chat_service.dart';

class AssistantCapabilitiesDialog extends ConsumerStatefulWidget {
  const AssistantCapabilitiesDialog({super.key});

  @override
  ConsumerState<AssistantCapabilitiesDialog> createState() =>
      _AssistantCapabilitiesDialogState();
}

class _AssistantCapabilitiesDialogState
    extends ConsumerState<AssistantCapabilitiesDialog> {
  String? _selectedId;
  List<LocalSkill> _skills = const [];
  CapabilityPermissions _global = const CapabilityPermissions();
  List<String> _skillIds = const [];
  Set<String> _deniedSkills = {};
  Set<String> _deniedTools = {};
  Set<String> _deniedServices = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.wait<Object>([
      SkillLibrary.instance.list(),
      CapabilityPermissionStore.instance.read(),
    ]).then((values) {
      if (!mounted) return;
      setState(() {
        _skills = values[0] as List<LocalSkill>;
        _global = values[1] as CapabilityPermissions;
        _loading = false;
      });
    }).catchError((Object error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    });
  }

  void _select(Assistant assistant) {
    final deniedServices = Set<String>.from(assistant.deniedMcpServiceIds);
    final mcpEntry = ref
        .read(providerEntriesProvider)
        .entries
        .where((entry) => entry.type == 'mcp')
        .firstOrNull;
    if (mcpEntry != null && deniedServices.remove(mcpEntry.id)) {
      deniedServices.addAll(mcpEntry.configs.map((config) => config.id));
    }
    setState(() {
      _selectedId = assistant.id;
      _skillIds = List<String>.from(assistant.skillIds);
      _deniedSkills = Set<String>.from(assistant.deniedSkillIds);
      _deniedTools = Set<String>.from(assistant.deniedToolNames);
      _deniedServices = deniedServices;
      _error = null;
    });
  }

  bool _draftSkillAllowed(LocalSkill? skill) {
    final id = skill?.id ?? kIntelligentUiCapabilityId;
    if (!_global.allowsSkill(id) || _deniedSkills.contains(id)) return false;
    return skill == null ||
        skill.defaultAllAssistants ||
        _skillIds.contains(id);
  }

  String _skillStateLabel(AppLocalizations strings, LocalSkill? skill) {
    final id = skill?.id ?? kIntelligentUiCapabilityId;
    if (!_global.allowsSkill(id)) return strings.capabilitiesDisabledGlobally;
    if (_deniedSkills.contains(id))
      return strings.capabilitiesAssistantDisabled;
    if (skill != null && !skill.defaultAllAssistants) {
      return _skillIds.contains(id)
          ? strings.capabilitiesAssistantEnabled
          : strings.capabilitiesAssistantDisabled;
    }
    return strings.capabilitiesAssistantFollowGlobal;
  }

  void _toggleSkill(LocalSkill? skill, bool allowed) {
    final id = skill?.id ?? kIntelligentUiCapabilityId;
    setState(() {
      if (allowed) {
        _deniedSkills.remove(id);
        if (skill != null &&
            !skill.defaultAllAssistants &&
            !_skillIds.contains(id)) {
          _skillIds.add(id);
        }
      } else {
        _deniedSkills.add(id);
        if (skill != null && !skill.defaultAllAssistants) {
          _skillIds.remove(id);
        }
      }
    });
  }

  bool _serviceActive(
    ProviderEntry? entry,
    ProviderConfigItem config,
    ProviderEntriesState state,
  ) =>
      entry != null &&
      entry.enabled &&
      isMcpProviderConfigEnabled(config, state.mcpGroups);

  Future<void> _save(Assistant assistant) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    bool saved;
    try {
      saved = await ref
          .read(assistantProvider.notifier)
          .updateAssistantCapabilities(
            id: assistant.id,
            skillIds: _skillIds,
            deniedSkillIds: _deniedSkills,
            deniedToolNames: _deniedTools,
            deniedMcpServiceIds: _deniedServices,
          );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString();
      });
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (!saved) {
      setState(
        () => _error = AppLocalizations.of(context)!.skillOperationFailed,
      );
      return;
    }
    ref.read(capabilityPermissionsRevisionProvider.notifier).state++;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final assistants = ref.watch(assistantProvider);
    final assistant =
        assistants.where((item) => item.id == _selectedId).firstOrNull;
    final size = MediaQuery.sizeOf(context);
    final width = (size.width - 72).clamp(240.0, 680.0).toDouble();
    final height = (size.height - 160).clamp(200.0, 700.0).toDouble();

    if (assistant == null) {
      return _adaptiveDialog(
        title: Text(strings.capabilitiesManageAssistants),
        content: SizedBox(
          width: width,
          height: height,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: SingleChildScrollView(
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final item in assistants)
                          ListTile(
                            leading: Text(item.emoji),
                            title: Text(item.name),
                            subtitle: Text(
                              strings.capabilitiesAssistantAccessSubtitle,
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _select(item),
                          ),
                      ],
                    ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.skillPickerDone),
          ),
        ],
      );
    }

    final entries = ref.watch(providerEntriesProvider);
    final mcpEntry =
        entries.entries.where((entry) => entry.type == 'mcp').firstOrNull;
    final mcpConfigs = mcpEntry?.configs ?? const <ProviderConfigItem>[];
    final namesByConfigId = mcpPlaceholderToolNamesByConfigId(mcpConfigs);
    final disabledTools = disabledMcpToolNames(entries);
    final discovered = ChatService.mcpClientManager?.discoveredToolConfigIds ??
        const <String, String>{};
    final knownIds = mcpConfigs.map((config) => config.id).toSet();
    final tools = {
      ...supportedAssistantToolNames(entries),
      ...assistant.deniedToolNames,
      for (final route in discovered.entries)
        if (knownIds.contains(route.value)) route.key,
    }.toList()
      ..sort();
    final configIdsByToolName = <String, Set<String>>{
      for (final route in discovered.entries) route.key: {route.value},
    };
    for (final config in mcpConfigs) {
      final name = mcpProviderConfigToolName(
        config,
        placeholderNamesByConfigId: namesByConfigId,
      );
      if (name != null) {
        configIdsByToolName.putIfAbsent(name, () => <String>{}).add(config.id);
      }
    }

    return _adaptiveDialog(
      title: Text(assistant.name),
      content: SizedBox(
        width: width,
        height: height,
        child: ListView(
          children: [
            if (size.width >= 600)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.arrow_back),
                title: Text(strings.capabilitiesManageAssistants),
                onTap: () => setState(() {
                  _selectedId = null;
                  _error = null;
                }),
              ),
            _section(context, strings.capabilitiesSkillsTab),
            _skillTile(skill: null, title: 'Intelligent UI', strings: strings),
            for (final skill in _skills)
              _skillTile(skill: skill, title: skill.name, strings: strings),
            _section(context, strings.capabilitiesMcpServices),
            for (final config in mcpConfigs)
              SwitchListTile(
                key: Key('assistant-mcp-service-' + config.id),
                title: Text(config.providerName),
                subtitle: Text(
                  !_serviceActive(mcpEntry, config, entries)
                      ? strings.capabilitiesDisabledGlobally
                      : _deniedServices.contains(config.id)
                          ? strings.capabilitiesAssistantDisabled
                          : strings.capabilitiesAssistantFollowGlobal,
                ),
                value: _serviceActive(mcpEntry, config, entries) &&
                    !_deniedServices.contains(config.id),
                onChanged: !_serviceActive(mcpEntry, config, entries)
                    ? null
                    : (allowed) => setState(() {
                          if (allowed) {
                            _deniedServices.remove(config.id);
                          } else {
                            _deniedServices.add(config.id);
                          }
                        }),
              ),
            _section(context, strings.capabilitiesToolsTab),
            for (final tool in tools)
              Builder(
                builder: (context) {
                  final serviceIds =
                      configIdsByToolName[tool] ?? const <String>{};
                  final deniedByService = serviceIds.isNotEmpty &&
                      serviceIds.every(_deniedServices.contains);
                  final globallyDisabled = disabledTools.contains(tool) ||
                      (serviceIds.isNotEmpty &&
                          !serviceIds.any(
                            (id) => isMcpConfigEnabledById(entries, id),
                          ));
                  final locked = globallyDisabled || deniedByService;
                  return SwitchListTile(
                    key: Key('assistant-tool-' + tool),
                    title: Text(tool),
                    subtitle: Text(
                      globallyDisabled
                          ? strings.capabilitiesDisabledGlobally
                          : locked || _deniedTools.contains(tool)
                              ? strings.capabilitiesAssistantDisabled
                              : strings.capabilitiesAssistantFollowGlobal,
                    ),
                    value: !locked && !_deniedTools.contains(tool),
                    onChanged: locked
                        ? null
                        : (allowed) => setState(() {
                              if (allowed) {
                                _deniedTools.remove(tool);
                              } else {
                                _deniedTools.add(tool);
                              }
                            }),
                  );
                },
              ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(strings.skillPickerCancel),
        ),
        TextButton(
          onPressed: _saving
              ? null
              : () => setState(() {
                    _deniedSkills.clear();
                    _deniedTools.clear();
                    _deniedServices.clear();
                    _error = null;
                  }),
          child: Text(strings.capabilitiesResetAssistant),
        ),
        FilledButton(
          onPressed: _saving ? null : () => _save(assistant),
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(strings.skillSaveAction),
        ),
      ],
    );
  }

  Widget _adaptiveDialog({
    required Widget title,
    required SizedBox content,
    required List<Widget> actions,
  }) {
    if (MediaQuery.sizeOf(context).width >= 600) {
      return AlertDialog(title: title, content: content, actions: actions);
    }
    final editing = _selectedId != null;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: () {
              if (_saving) return;
              if (!editing) {
                Navigator.of(context).pop();
              } else {
                setState(() {
                  _selectedId = null;
                  _error = null;
                });
              }
            },
          ),
          title: title,
          actions: [if (editing) actions.last, const SizedBox(width: 12)],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                if (editing)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: actions[1],
                  ),
                Expanded(child: content.child!),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _skillTile({
    required LocalSkill? skill,
    required String title,
    required AppLocalizations strings,
  }) {
    final id = skill?.id ?? kIntelligentUiCapabilityId;
    return SwitchListTile(
      key: Key('assistant-skill-' + id),
      title: Text(title),
      subtitle: Text(_skillStateLabel(strings, skill)),
      value: _draftSkillAllowed(skill),
      onChanged: _global.allowsSkill(id)
          ? (allowed) => _toggleSkill(skill, allowed)
          : null,
    );
  }

  Widget _section(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Text(
          text,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
        ),
      );
}
