import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../l10n/app_localizations.dart';
import '../models/assistant.dart';
import '../models/local_skill.dart';
import '../providers/assistant_provider.dart';
import '../providers/capability_permissions_provider.dart';
import '../providers/provider_config.dart';
import '../services/builtin_skills.dart';
import '../services/capability_permissions.dart';
import '../services/skill_library.dart';
import '../widgets/constrained_text.dart';
import 'assistant_capabilities_dialog.dart';
import 'assistant/skill_picker.dart';
import 'mcp_server_config_page.dart';
import 'tools_pane.dart';

IconData _skillIcon(LocalSkill skill) => switch (skill.id) {
      kIntelligentUiCapabilityId => Icons.dashboard_customize_outlined,
      kChemicalStructureSkillId => Icons.science_outlined,
      _ => Icons.menu_book_outlined,
    };

class CapabilitiesPage extends ConsumerStatefulWidget {
  const CapabilitiesPage({super.key, this.initialTools = false, this.onBack});
  final bool initialTools;
  final VoidCallback? onBack;

  @override
  ConsumerState<CapabilitiesPage> createState() => _CapabilitiesPageState();
}

class _CapabilitiesPageState extends ConsumerState<CapabilitiesPage>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initialTools ? 1 : 0,
  );
  final _search = TextEditingController();
  List<LocalSkill> _skills = const [];
  CapabilityPermissions _permissions = const CapabilityPermissions();
  String _selectedSkillId = kIntelligentUiCapabilityId;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTabChanged);
    _load();
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<Object>([
        SkillLibrary.instance.list(),
        CapabilityPermissionStore.instance.read(),
      ]);
      if (!mounted) return;
      setState(() {
        _skills = results[0] as List<LocalSkill>;
        _permissions = results[1] as CapabilityPermissions;
        if (!BuiltinSkills.contains(_selectedSkillId) &&
            !_skills.any((skill) => skill.id == _selectedSkillId)) {
          _selectedSkillId = kIntelligentUiCapabilityId;
        }
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<bool> _save(CapabilityPermissions value) async {
    try {
      await CapabilityPermissionStore.instance.write(value);
      if (!mounted) return false;
      setState(() => _permissions = value);
      ref.read(capabilityPermissionsRevisionProvider.notifier).state++;
      return true;
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
      return false;
    }
  }

  Future<bool> _setSkillGlobalEnabled(String id, bool enabled) async {
    final disabled = Set<String>.from(_permissions.disabledSkillIds);
    enabled ? disabled.remove(id) : disabled.add(id);
    return _save(_permissions.copyWith(disabledSkillIds: disabled));
  }

  Future<void> _createSkill() async {
    final skill = await SkillPicker.create(context);
    if (skill == null || !mounted) return;
    await _load();
    if (!mounted || !_skills.any((item) => item.id == skill.id)) return;
    setState(() => _selectedSkillId = skill.id);
    ref.read(capabilityPermissionsRevisionProvider.notifier).state++;
  }

  Future<void> _runSkillAction(String action, LocalSkill skill) async {
    await SkillPicker.manage(context, initialAction: action, skillId: skill.id);
    await _load();
    if (mounted) {
      ref.read(capabilityPermissionsRevisionProvider.notifier).state++;
    }
  }

  Future<void> _runLibraryAction(String action) async {
    await SkillPicker.manage(context, initialAction: action);
    await _load();
    if (mounted) {
      ref.read(capabilityPermissionsRevisionProvider.notifier).state++;
    }
  }

  LocalSkill _skillFor(String id) =>
      BuiltinSkills.lookup(id) ?? _skills.firstWhere((skill) => skill.id == id);

  void _openSkill(String id, {required bool wide}) {
    setState(() => _selectedSkillId = id);
    if (wide) return;
    Navigator.of(context)
        .push<void>(
          MaterialPageRoute(
            builder: (_) => _SkillDetailScreen(
              skill: _skillFor(id),
              permissions: _permissions,
              onGlobalChanged: (enabled) => _setSkillGlobalEnabled(id, enabled),
              onAction: _runSkillAction,
            ),
          ),
        )
        .then((_) => _load());
  }

  Future<void> _manageAssistantPermissions() => showDialog<void>(
        context: context,
        builder: (_) => const AssistantCapabilitiesDialog(),
      );

  Future<void> _addMcpServer() async {
    final entry = ref
        .read(providerEntriesProvider)
        .entries
        .where((item) => item.type == 'mcp')
        .firstOrNull;
    if (entry == null) return;
    await showMcpServerConfigDialog(
      context: context,
      entryId: entry.id,
      configIndex: -1,
    );
  }

  Widget _detailPane(String id, {required bool wide}) => _CapabilityDetailPane(
        key: Key('capabilities-detail-' + id),
        skill: _skillFor(id),
        permissions: _permissions,
        wide: wide,
        onGlobalChanged: (enabled) => _setSkillGlobalEnabled(id, enabled),
        onAction: _runSkillAction,
      );

  Widget _section(String value) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          value,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
        ),
      );

  Widget _skillCard({
    required Widget child,
    required bool selected,
    VoidCallback? onTap,
  }) =>
      Card(
        margin: EdgeInsets.zero,
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : Theme.of(context).colorScheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? child : InkWell(onTap: onTap, child: child),
      );

  Widget _personalSkillTile(
    AppLocalizations strings,
    LocalSkill skill, {
    required bool wide,
  }) {
    final cs = Theme.of(context).colorScheme;
    final assistantCount = ref
        .watch(assistantProvider)
        .where(
          (assistant) =>
              _permissions.skillsEnabled &&
              !_permissions.disabledSkillIds.contains(skill.id) &&
              !assistant.deniedSkillIds.contains(skill.id) &&
              (skill.defaultAllAssistants ||
                  assistant.skillIds.contains(skill.id)),
        )
        .length;
    final globallyDisabled = !_permissions.skillsEnabled ||
        _permissions.disabledSkillIds.contains(skill.id);
    return ListTile(
      key: Key('capability-skill-' + skill.id),
      leading: Icon(Icons.menu_book_outlined, color: cs.primary),
      title: Text(skill.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        skill.description.isEmpty
            ? strings.capabilitiesAssistantUsage(assistantCount)
            : skill.description,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _openSkill(skill.id, wide: wide),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: _permissions.allowsSkill(skill.id),
            onChanged: globallyDisabled
                ? null
                : (enabled) => _setSkillGlobalEnabled(skill.id, enabled),
          ),
          PopupMenuButton<String>(
            clipBehavior: Clip.antiAlias,
            tooltip: strings.skillPickerOptions,
            onSelected: (action) => _runSkillAction(action, skill),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(strings.skillEditTitle)),
              PopupMenuItem(
                value: 'export',
                child: Text(strings.skillExportAction),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Text(strings.skillDeleteAction),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final query = _search.text.trim().toLowerCase();
    final skills = _skills
        .where(
          (skill) =>
              query.isEmpty ||
              skill.name.toLowerCase().contains(query) ||
              skill.description.toLowerCase().contains(query),
        )
        .toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        return Scaffold(
          appBar: AppBar(
            leading: widget.onBack == null
                ? null
                : BackButton(onPressed: widget.onBack),
            title: Text(strings.capabilitiesPageTitle),
            actions: [
              if (_tabs.index == 0) ...[
                IconButton(
                  tooltip: strings.skillPickerNew,
                  onPressed: _createSkill,
                  icon: const Icon(Icons.add),
                ),
                PopupMenuButton<String>(
                  clipBehavior: Clip.antiAlias,
                  tooltip: strings.skillPickerOptions,
                  onSelected: _runLibraryAction,
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'import',
                      child: Text(strings.skillImportAction),
                    ),
                    PopupMenuItem(
                      value: 'restore',
                      child: Text(strings.skillRestoreTitle),
                    ),
                  ],
                ),
              ] else ...[
                IconButton(
                  tooltip: strings.providerAddService,
                  onPressed: _addMcpServer,
                  icon: const Icon(Icons.add),
                ),
                if (wide)
                  IconButton(
                    tooltip: strings.capabilitiesManageAssistants,
                    onPressed: _manageAssistantPermissions,
                    icon: const Icon(Icons.manage_accounts_outlined),
                  ),
              ],
            ],
            bottom: TabBar(
              controller: _tabs,
              tabs: [
                Tab(text: strings.capabilitiesSkillsTab),
                Tab(text: strings.capabilitiesToolsTab),
              ],
            ),
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _skillsTab(strings, skills, wide: wide),
                    const ToolsPane(),
                  ],
                ),
          bottomNavigationBar: !wide
              ? SafeArea(
                  minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton.tonalIcon(
                    onPressed: _manageAssistantPermissions,
                    icon: const Icon(Icons.manage_accounts_outlined),
                    label: Text(strings.capabilitiesManageAssistants),
                  ),
                )
              : null,
        );
      },
    );
  }

  Widget _skillsTab(
    AppLocalizations strings,
    List<LocalSkill> skills, {
    required bool wide,
  }) {
    if (!wide) return _skillsList(strings, skills, wide: false);

    return Row(
      children: [
        SizedBox(
          width: 400,
          child: Column(
            children: [
              Expanded(child: _skillsList(strings, skills, wide: true)),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: _manageAssistantPermissions,
                    icon: const Icon(Icons.manage_accounts_outlined),
                    label: Text(strings.capabilitiesManageAssistants),
                  ),
                ),
              ),
            ],
          ),
        ),
        VerticalDivider(
          width: 1,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 608),
              child: _detailPane(_selectedSkillId, wide: true),
            ),
          ),
        ),
      ],
    );
  }

  Widget _skillsList(
    AppLocalizations strings,
    List<LocalSkill> skills, {
    required bool wide,
  }) {
    final cs = Theme.of(context).colorScheme;
    final query = _search.text.trim().toLowerCase();
    String description(LocalSkill skill) =>
        skill.id == kIntelligentUiCapabilityId
            ? strings.capabilitiesIntelligentUiDescription
            : skill.description;
    final builtIns = BuiltinSkills.listings.where(
      (skill) =>
          query.isEmpty ||
          skill.name.toLowerCase().contains(query) ||
          description(skill).toLowerCase().contains(query),
    );
    final visibleBuiltIns = builtIns.toList();

    return ListView(
      key: const Key('capabilities-skills-list'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        if (_error != null)
          MaterialBanner(
            content: Text(_error!),
            actions: [
              TextButton(
                onPressed: () => setState(() => _error = null),
                child: Text(strings.batchDlgCancel),
              ),
            ],
          ),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: strings.skillPickerSearch,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: strings.providerClearSearch,
                    onPressed: () {
                      _search.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.close),
                  ),
            filled: true,
            fillColor: cs.surfaceContainerHigh,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (visibleBuiltIns.isNotEmpty) ...[
          _section(strings.capabilitiesBuiltInSection),
          _skillCard(
            selected: false,
            child: Column(
              children: [
                for (var index = 0;
                    index < visibleBuiltIns.length;
                    index++) ...[
                  if (index > 0)
                    const Divider(height: 1, indent: 16, endIndent: 16),
                  Builder(
                    builder: (context) {
                      final skill = visibleBuiltIns[index];
                      return ListTile(
                        selected: _selectedSkillId == skill.id,
                        selectedTileColor: cs.secondaryContainer,
                        leading: Icon(_skillIcon(skill), color: cs.primary),
                        title: Text(skill.name),
                        subtitle: ConstrainedText(
                          description(skill),
                          maxLines: 2,
                        ),
                        onTap: () => _openSkill(skill.id, wide: wide),
                        trailing: Switch(
                          value: _permissions.allowsSkill(skill.id),
                          onChanged: !_permissions.skillsEnabled
                              ? null
                              : (enabled) =>
                                  _setSkillGlobalEnabled(skill.id, enabled),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        _section(strings.capabilitiesMySkillsSection),
        _skillCard(
          selected: false,
          child: Column(
            children: [
              ListTile(
                title: Text(strings.capabilitiesGlobalSkills),
                subtitle: Text(strings.capabilitiesNewSkillsDefaultAll),
                trailing: Switch(
                  value: _permissions.skillsEnabled,
                  onChanged: (enabled) =>
                      _save(_permissions.copyWith(skillsEnabled: enabled)),
                ),
              ),
              if (skills.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    query.isEmpty
                        ? strings.skillPickerEmpty
                        : strings.skillPickerNoMatches,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              for (var index = 0; index < skills.length; index++) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 16, endIndent: 16),
                _personalSkillTile(strings, skills[index], wide: wide),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SkillDetailScreen extends StatefulWidget {
  const _SkillDetailScreen({
    required this.skill,
    required this.permissions,
    required this.onGlobalChanged,
    required this.onAction,
  });

  final LocalSkill skill;
  final CapabilityPermissions permissions;
  final Future<bool> Function(bool) onGlobalChanged;
  final Future<void> Function(String, LocalSkill) onAction;

  @override
  State<_SkillDetailScreen> createState() => _SkillDetailScreenState();
}

class _SkillDetailScreenState extends State<_SkillDetailScreen> {
  late LocalSkill _skill = widget.skill;
  late CapabilityPermissions _permissions = widget.permissions;

  Future<bool> _changeGlobal(bool enabled) async {
    final saved = await widget.onGlobalChanged(enabled);
    if (!saved || !mounted) return saved;
    final disabled = Set<String>.from(_permissions.disabledSkillIds);
    final id = _skill.id;
    enabled ? disabled.remove(id) : disabled.add(id);
    setState(() {
      _permissions = _permissions.copyWith(disabledSkillIds: disabled);
    });
    return true;
  }

  Future<void> _runAction(String action) async {
    final skill = _skill;
    if (BuiltinSkills.contains(skill.id)) return;
    await widget.onAction(action, skill);
    if (!mounted) return;
    final skills = await SkillLibrary.instance.list();
    final updated = skills.where((item) => item.id == skill.id).firstOrNull;
    if (updated == null) {
      Navigator.pop(context);
    } else {
      setState(() => _skill = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(_skill.name, maxLines: 1),
        actions: [
          if (!BuiltinSkills.contains(_skill.id))
            PopupMenuButton<String>(
              clipBehavior: Clip.antiAlias,
              tooltip: strings.skillPickerOptions,
              onSelected: _runAction,
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(strings.skillEditTitle),
                ),
                PopupMenuItem(
                  value: 'export',
                  child: Text(strings.skillExportAction),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(strings.skillDeleteAction),
                ),
              ],
            ),
        ],
      ),
      body: _CapabilityDetailPane(
        skill: _skill,
        permissions: _permissions,
        wide: false,
        onGlobalChanged: _changeGlobal,
        onAction: (action, _) => _runAction(action),
      ),
    );
  }
}

class _CapabilityDetailPane extends ConsumerWidget {
  const _CapabilityDetailPane({
    super.key,
    required this.skill,
    required this.permissions,
    required this.wide,
    required this.onGlobalChanged,
    required this.onAction,
  });

  final LocalSkill skill;
  final CapabilityPermissions permissions;
  final bool wide;
  final Future<bool> Function(bool) onGlobalChanged;
  final Future<void> Function(String, LocalSkill) onAction;

  String get _id => skill.id;
  bool get _builtIn => BuiltinSkills.contains(_id);
  bool get _defaultAll => _builtIn || skill.defaultAllAssistants;

  bool _assistantAllows(Assistant assistant) {
    if (!permissions.allowsSkill(_id)) return false;
    if (assistant.deniedSkillIds.contains(_id)) return false;
    return _defaultAll || assistant.skillIds.contains(_id);
  }

  Future<void> _changeAssistant(
    BuildContext context,
    WidgetRef ref,
    Assistant assistant,
    bool enabled,
  ) async {
    final skillIds = List<String>.from(assistant.skillIds);
    final deniedSkillIds = Set<String>.from(assistant.deniedSkillIds);
    if (enabled) {
      deniedSkillIds.remove(_id);
      if (!_defaultAll && !skillIds.contains(_id)) {
        skillIds.add(_id);
      }
    } else {
      deniedSkillIds.add(_id);
      if (!_defaultAll) {
        skillIds.remove(_id);
      }
    }
    final saved =
        await ref.read(assistantProvider.notifier).updateAssistantCapabilities(
              id: assistant.id,
              skillIds: skillIds,
              deniedSkillIds: deniedSkillIds,
            );
    if (!context.mounted) return;
    if (saved) {
      ref.read(capabilityPermissionsRevisionProvider.notifier).state++;
    } else {
      StroomFeedback.showText(
        context,
        AppLocalizations.of(context)!.skillOperationFailed,
        kind: IslandFeedbackKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final assistants = ref.watch(assistantProvider);
    final enabledCount = assistants.where(_assistantAllows).length;
    final isGlobalEnabled = permissions.allowsSkill(_id);
    final title = skill.name;

    return ListView(
      key: wide ? const Key('capabilities-detail-pane') : null,
      padding: EdgeInsets.fromLTRB(
        wide ? 32 : 20,
        wide ? 20 : 16,
        wide ? 32 : 20,
        24,
      ),
      children: [
        if (wide) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!_builtIn)
                PopupMenuButton<String>(
                  clipBehavior: Clip.antiAlias,
                  tooltip: strings.skillPickerOptions,
                  onSelected: (action) => onAction(action, skill),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Text(strings.skillEditTitle),
                    ),
                    PopupMenuItem(
                      value: 'export',
                      child: Text(strings.skillExportAction),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(strings.skillDeleteAction),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Card(
          margin: EdgeInsets.zero,
          color: theme.colorScheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            secondary: Icon(
              _skillIcon(skill),
              color: theme.colorScheme.primary,
            ),
            title: Text(strings.capabilitiesGlobalSkills),
            subtitle:
                _builtIn ? null : Text(strings.capabilitiesNewSkillsDefaultAll),
            value: isGlobalEnabled,
            onChanged: permissions.skillsEnabled ? onGlobalChanged : null,
          ),
        ),
        if (_id != kIntelligentUiCapabilityId) ...[
          const SizedBox(height: 20),
          _section(context, strings.skillInstructionsLabel),
          Card(
            margin: EdgeInsets.zero,
            color: theme.colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (skill.description.isNotEmpty) ...[
                    Text(skill.description),
                    if (skill.body.isNotEmpty) const SizedBox(height: 12),
                  ],
                  if (skill.body.isNotEmpty) Text(skill.body),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: _section(context, strings.capabilitiesAssistantScope),
            ),
            Text(
              strings.capabilitiesAssistantUsage(enabledCount),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        Card(
          margin: EdgeInsets.zero,
          color: theme.colorScheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var index = 0; index < assistants.length; index++) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 56, endIndent: 16),
                SwitchListTile(
                  secondary: Text(assistants[index].emoji),
                  title: Text(assistants[index].name),
                  subtitle: Text(
                    _assistantSubtitle(strings, assistants[index]),
                  ),
                  value: _assistantAllows(assistants[index]),
                  onChanged: !isGlobalEnabled
                      ? null
                      : (enabled) => _changeAssistant(
                            context,
                            ref,
                            assistants[index],
                            enabled,
                          ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  String _assistantSubtitle(AppLocalizations strings, Assistant assistant) {
    if (!permissions.allowsSkill(_id))
      return strings.capabilitiesDisabledGlobally;
    if (assistant.deniedSkillIds.contains(_id)) {
      return strings.capabilitiesAssistantDisabled;
    }
    if (!_defaultAll) {
      return assistant.skillIds.contains(_id)
          ? strings.capabilitiesAssistantEnabled
          : strings.capabilitiesAssistantDisabled;
    }
    return strings.capabilitiesAssistantFollowGlobal;
  }

  Widget _section(BuildContext context, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          value,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
        ),
      );
}
