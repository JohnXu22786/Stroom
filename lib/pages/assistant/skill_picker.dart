import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/app_localizations.dart';
import '../../models/local_skill.dart';
import '../../providers/assistant_provider.dart';
import '../../services/skill_library.dart';
import '../../services/skill_tool_service.dart';
import '../../services/builtin_skills.dart';
import '../../services/capability_permissions.dart';
import '../../widgets/constrained_text.dart';

/// Selects the local skills enabled for one assistant.
class SkillPicker {
  static Future<List<String>?> show(
    BuildContext context,
    List<String> ids, {
    Set<String>? allowedIds,
    Set<String>? lockedIds,
    String? assistantName,
    String? assistantEmoji,
    List<LocalSkill> assistantSkills = const [],
    Future<Set<String>?> Function()? onOpenGlobalSettings,
  }) =>
      showDialog<List<String>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _SkillPickerDialog(
          initialIds: ids,
          allowedIds: allowedIds,
          lockedIds: lockedIds,
          assistantName: assistantName,
          assistantEmoji: assistantEmoji,
          assistantSkills: assistantSkills,
          onOpenGlobalSettings: onOpenGlobalSettings,
        ),
      );

  static Future<LocalSkill?> create(BuildContext context) =>
      showDialog<LocalSkill>(
        context: context,
        builder: (_) => const _CreateSkillDialog(defaultAllAssistants: true),
      );

  static Future<void> manage(
    BuildContext context, {
    String? initialAction,
    String? skillId,
  }) async {
    final skills = await SkillLibrary.instance.list();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _ManageSkillsDialog(
        skills: skills,
        initialAction: initialAction,
        skillId: skillId,
      ),
    );
  }
}

class _SkillPickerDialog extends StatefulWidget {
  final List<String> initialIds;
  final Set<String>? allowedIds;
  final Set<String>? lockedIds;
  final String? assistantName;
  final String? assistantEmoji;
  final List<LocalSkill> assistantSkills;
  final Future<Set<String>?> Function()? onOpenGlobalSettings;
  const _SkillPickerDialog({
    required this.initialIds,
    this.allowedIds,
    this.lockedIds,
    this.assistantName,
    this.assistantEmoji,
    this.assistantSkills = const [],
    this.onOpenGlobalSettings,
  });

  @override
  State<_SkillPickerDialog> createState() => _SkillPickerDialogState();
}

class _SkillPickerDialogState extends State<_SkillPickerDialog> {
  final _search = TextEditingController();
  late final Set<String> _selected = widget.initialIds
      .where(
        (id) => widget.allowedIds == null || widget.allowedIds!.contains(id),
      )
      .toSet();
  List<LocalSkill> _skills = const [];
  CapabilityPermissions _permissions = const CapabilityPermissions();
  late Set<String> _lockedIds;
  bool _loading = true;
  bool _hasLoadedInventory = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _lockedIds = Set<String>.from(widget.lockedIds ?? const {});
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      // Both assistant editors and the composer use the registered built-ins;
      // the composer additionally limits rows to the current allowed IDs.
      final results = await Future.wait<Object>([
        widget.allowedIds == null
            ? SkillLibrary.instance.list()
            : SkillToolService.availableSkills(),
        CapabilityPermissionStore.instance.read(),
      ]);
      final skills = results[0] as List<LocalSkill>;
      if (!mounted) return;
      setState(() {
        final previousIds = _skills.map((skill) => skill.id).toSet();
        _skills = [
          ...BuiltinSkills.listings,
          ...skills.where((skill) => !BuiltinSkills.contains(skill.id)),
          ...widget.assistantSkills,
        ];
        // A newly created default-all skill should join this assistant's draft
        // when returning from Manage. Do not apply this on the initial load:
        // that would erase a saved per-assistant opt-out.
        if (_hasLoadedInventory && widget.assistantName != null) {
          _selected.addAll(
            _skills
                .where(
                  (skill) =>
                      skill.defaultAllAssistants &&
                      !previousIds.contains(skill.id),
                )
                .map((skill) => skill.id),
          );
        }
        _hasLoadedInventory = true;
        _permissions = results[1] as CapabilityPermissions;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _create() async {
    if (widget.allowedIds != null) return;
    final skill = await showDialog<LocalSkill>(
      context: context,
      builder: (_) => const _CreateSkillDialog(defaultAllAssistants: false),
    );
    if (skill != null && mounted) {
      setState(() {
        _skills = [..._skills, skill];
        _selected.add(skill.id);
      });
    }
  }

  bool _isGloballyAvailable(LocalSkill skill) =>
      _permissions.allowsSkill(skill.id);

  Future<void> _inspect(LocalSkill skill, AppLocalizations l10n) async {
    final isAssistantOnly =
        widget.assistantSkills.any((item) => item.id == skill.id);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(skill.name),
        content: SingleChildScrollView(child: SelectableText(skill.body)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.skillPickerCancel),
          ),
          if (isAssistantOnly)
            FilledButton.tonal(
              onPressed: () async {
                final names = (await SkillLibrary.instance.list())
                    .map((item) => item.name.toLowerCase())
                    .toSet();
                var name = '${skill.name} copy';
                var suffix = 2;
                while (names.contains(name.toLowerCase())) {
                  name = '${skill.name} copy $suffix';
                  suffix++;
                }
                await SkillLibrary.instance.create(
                  name: name,
                  description: skill.description,
                  body: skill.body,
                  defaultAllAssistants: false,
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: Text(l10n.skillDuplicateAction),
            ),
        ],
      ),
    );
  }

  int get _effectiveSelectedCount => _selected
      .where(
        (id) =>
            _permissions.allowsSkill(id) &&
            _skills.any((skill) => skill.id == id) &&
            (widget.allowedIds == null || widget.allowedIds!.contains(id)),
      )
      .length;

  Widget _skillGroup(List<Widget> tiles, ThemeData theme) => Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var index = 0; index < tiles.length; index++) ...[
              if (index > 0)
                const Divider(height: 1, indent: 16, endIndent: 16),
              tiles[index],
            ],
          ],
        ),
      );

  Widget _skillTile(LocalSkill skill, AppLocalizations l10n) {
    final selected = _selected.contains(skill.id);
    final globallyAvailable = _isGloballyAvailable(skill);
    final subtitle = BuiltinSkills.contains(skill.id)
        ? !globallyAvailable
            ? l10n.capabilitiesDisabledGlobally
            : selected
                ? l10n.capabilitiesAssistantFollowGlobal
                : l10n.capabilitiesAssistantDisabled
        : skill.description;
    final locked = !globallyAvailable || _lockedIds.contains(skill.id);
    return SwitchListTile(
      value: selected && globallyAvailable,
      secondary: IconButton(
        tooltip: skill.name,
        icon: const Icon(Icons.info_outline),
        onPressed: () => _inspect(skill, l10n),
      ),
      onChanged: locked
          ? null
          : (value) => setState(() {
                if (value) {
                  _selected.add(skill.id);
                } else {
                  _selected.remove(skill.id);
                }
              }),
      title: Text(skill.name),
      subtitle:
          subtitle.isEmpty ? null : ConstrainedText(subtitle, maxLines: 2),
      controlAffinity: ListTileControlAffinity.trailing,
    );
  }

  Future<void> _openGlobalSettings() async {
    final refreshedLockedIds = await widget.onOpenGlobalSettings?.call();
    await _load();
    if (refreshedLockedIds != null && mounted) {
      setState(() => _lockedIds = refreshedLockedIds);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final query = _search.text.trim().toLowerCase();
    final visible = _skills
        .where(
          (skill) =>
              (widget.allowedIds == null ||
                  widget.allowedIds!.contains(skill.id)) &&
              (query.isEmpty ||
                  skill.name.toLowerCase().contains(query) ||
                  skill.description.toLowerCase().contains(query)),
        )
        .toList();
    final builtinSkills =
        visible.where((skill) => BuiltinSkills.contains(skill.id)).toList();
    final customSkills =
        visible.where((skill) => !BuiltinSkills.contains(skill.id)).toList();
    final assistantOwnedIds =
        widget.assistantSkills.map((skill) => skill.id).toSet();
    final assistantOnlySkills = customSkills
        .where((skill) => assistantOwnedIds.contains(skill.id))
        .toList();
    final sharedSkills = customSkills
        .where((skill) => !assistantOwnedIds.contains(skill.id))
        .toList();
    final missingIds = _selected
        .where((id) => !_skills.any((skill) => skill.id == id))
        .toList();
    final narrow = MediaQuery.sizeOf(context).width < 648;
    final size = MediaQuery.sizeOf(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final dialogContent = SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: SizedBox(
            width: narrow ? double.infinity : 600,
            height: (size.height - (narrow ? keyboardInset + 48 : 96)).clamp(
              0.0,
              760.0,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: narrow ? 20 : 28),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: l10n.skillPickerCancel,
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ConstrainedText(
                          l10n.skillPickerTitle,
                          maxLines: 1,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (narrow)
                        IconButton.filled(
                          tooltip: l10n.skillPickerDone,
                          onPressed: () =>
                              Navigator.pop(context, _selected.toList()),
                          icon: const Icon(Icons.check),
                        )
                      else
                        FilledButton(
                          onPressed: () =>
                              Navigator.pop(context, _selected.toList()),
                          child: Text(l10n.skillPickerDone),
                        ),
                    ],
                  ),
                  if (widget.assistantName != null) ...[
                    const SizedBox(height: 8),
                    Material(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.secondaryContainer,
                              child: Text(widget.assistantEmoji ?? '✨'),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ConstrainedText(
                                    widget.assistantName!,
                                    maxLines: 1,
                                  ),
                                  ConstrainedText(
                                    l10n.skillPickerSelected(
                                      _effectiveSelectedCount,
                                    ),
                                    maxLines: 1,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (widget.allowedIds == null)
                              narrow
                                  ? IconButton(
                                      tooltip: l10n.skillPickerManage,
                                      onPressed: () => showDialog<void>(
                                        context: context,
                                        builder: (_) => _ManageSkillsDialog(
                                          skills: _skills,
                                        ),
                                      ).then((_) => _load()),
                                      icon: const Icon(Icons.settings_outlined),
                                    )
                                  : TextButton.icon(
                                      onPressed: () => showDialog<void>(
                                        context: context,
                                        builder: (_) => _ManageSkillsDialog(
                                          skills: _skills,
                                        ),
                                      ).then((_) => _load()),
                                      icon: const Icon(Icons.settings_outlined),
                                      label: Text(l10n.skillPickerManage),
                                    ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: l10n.skillPickerSearch,
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerHigh,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          builtinSkills.isNotEmpty
                              ? l10n.capabilitiesBuiltInSection
                              : l10n.capabilitiesMySkillsSection,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      if (widget.onOpenGlobalSettings != null &&
                          BuiltinSkills.listings.any(
                            (skill) => !_permissions.allowsSkill(skill.id),
                          ))
                        TextButton.icon(
                          onPressed: _openGlobalSettings,
                          icon: const Icon(Icons.settings_outlined),
                          label: Text(l10n.capabilitiesSettingsTitle),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(_error!),
                                    TextButton(
                                      onPressed: _load,
                                      child: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              )
                            : visible.isEmpty && missingIds.isEmpty
                                ? Center(
                                    child: Text(
                                      _skills.isEmpty
                                          ? l10n.skillPickerEmpty
                                          : l10n.skillPickerNoMatches,
                                      textAlign: TextAlign.center,
                                      style:
                                          theme.textTheme.bodyMedium?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  )
                                : ListView(
                                    padding: const EdgeInsets.only(bottom: 20),
                                    children: [
                                      if (builtinSkills.isNotEmpty)
                                        _skillGroup([
                                          for (final skill in builtinSkills)
                                            _skillTile(skill, l10n),
                                        ], theme),
                                      if (sharedSkills.isNotEmpty ||
                                          missingIds.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsetsDirectional
                                              .fromSTEB(
                                            4,
                                            16,
                                            4,
                                            4,
                                          ),
                                          child: Align(
                                            alignment: AlignmentDirectional
                                                .centerStart,
                                            child: Text(
                                              l10n.capabilitiesMySkillsSection,
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                color:
                                                    theme.colorScheme.primary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (assistantOnlySkills.isNotEmpty) ...[
                                        Padding(
                                          padding: const EdgeInsetsDirectional
                                              .fromSTEB(
                                            4,
                                            16,
                                            4,
                                            4,
                                          ),
                                          child: Align(
                                            alignment: AlignmentDirectional
                                                .centerStart,
                                            child: Text(
                                              '${widget.assistantName ?? l10n.assistantSkillsTitle} · ${l10n.assistantSkillsTitle}',
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                color:
                                                    theme.colorScheme.primary,
                                              ),
                                            ),
                                          ),
                                        ),
                                        _skillGroup([
                                          for (final skill
                                              in assistantOnlySkills)
                                            _skillTile(skill, l10n),
                                        ], theme),
                                      ],
                                      if (sharedSkills.isNotEmpty ||
                                          missingIds.isNotEmpty)
                                        _skillGroup([
                                          for (final id in missingIds)
                                            SwitchListTile(
                                              value: true,
                                              title: Text(
                                                  l10n.skillUnavailable(id)),
                                              subtitle: Text(
                                                l10n.skillPickerMissingHelp,
                                              ),
                                              onChanged: _lockedIds.contains(id)
                                                  ? null
                                                  : (_) => setState(
                                                        () => _selected
                                                            .remove(id),
                                                      ),
                                              controlAffinity:
                                                  ListTileControlAffinity
                                                      .trailing,
                                            ),
                                          for (final skill in sharedSkills)
                                            _skillTile(skill, l10n),
                                        ], theme),
                                    ],
                                  ),
                  ),
                  if (widget.allowedIds == null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _create,
                        icon: const Icon(Icons.add),
                        label: Text(l10n.skillPickerNew),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (narrow) return Dialog.fullscreen(child: dialogContent);
    return Dialog(
      constraints: const BoxConstraints(maxWidth: 600),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: theme.colorScheme.surface,
      child: dialogContent,
    );
  }
}

class _CreateSkillDialog extends StatefulWidget {
  final LocalSkill? skill;
  final bool defaultAllAssistants;
  final String initialName;
  final String initialDescription;
  final String initialBody;
  const _CreateSkillDialog({
    this.skill,
    this.defaultAllAssistants = true,
    this.initialName = '',
    this.initialDescription = '',
    this.initialBody = '',
  });
  @override
  State<_CreateSkillDialog> createState() => _CreateSkillDialogState();
}

class _CreateSkillDialogState extends State<_CreateSkillDialog> {
  late final _name = TextEditingController(
    text: widget.skill?.name ?? widget.initialName,
  );
  late final _description = TextEditingController(
    text: widget.skill?.description ?? widget.initialDescription,
  );
  late final _body = TextEditingController(
    text: widget.skill?.body ?? widget.initialBody,
  );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_description.text.trim().isEmpty) {
      setState(() {
        _error = null;
      });
      return;
    }
    try {
      final existing = widget.skill;
      final skill = existing == null
          ? await SkillLibrary.instance.create(
              name: _name.text,
              description: _description.text,
              body: _body.text,
              defaultAllAssistants: widget.defaultAllAssistants,
            )
          : await SkillLibrary.instance.update(
              existing.id,
              name: _name.text,
              description: _description.text,
              body: _body.text,
            );
      if (mounted) Navigator.pop(context, skill);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final descriptionMissing = _description.text.trim().isEmpty;
    final narrow = MediaQuery.sizeOf(context).width < 608;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      constraints: BoxConstraints(
        maxWidth: 560,
        maxHeight: narrow
            ? (size.height - MediaQuery.viewInsetsOf(context).bottom).clamp(
                0.0,
                size.height,
              )
            : size.height,
      ),
      insetPadding: narrow
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(narrow ? 0 : 28),
      ),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SizedBox(
            width: narrow ? double.infinity : 560,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                mainAxisSize: narrow ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: l10n.skillPickerCancel,
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.skill == null
                              ? l10n.skillPickerNew
                              : l10n.skillEditTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  Flexible(
                    fit: narrow ? FlexFit.tight : FlexFit.loose,
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          TextField(
                            controller: _name,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: InputDecoration(
                              label: ConstrainedText(
                                l10n.skillNameLabel,
                                maxLines: 1,
                              ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _description,
                            onChanged: (_) => setState(() {
                              _error = null;
                            }),
                            textCapitalization: TextCapitalization.sentences,
                            minLines: 2,
                            maxLines: 4,
                            decoration: InputDecoration(
                              label: ConstrainedText(
                                '${l10n.skillDescriptionLabel} *',
                                maxLines: 1,
                              ),
                              errorText: descriptionMissing
                                  ? l10n.skillDescriptionRequired
                                  : null,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _body,
                            minLines: 7,
                            maxLines: 14,
                            decoration: InputDecoration(
                              label: ConstrainedText(
                                l10n.skillInstructionsLabel,
                                maxLines: 1,
                              ),
                              alignLabelWithHint: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Material(
                                color: Theme.of(context)
                                    .colorScheme
                                    .errorContainer,
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(
                                    _error!,
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onErrorContainer,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(l10n.skillPickerCancel),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: descriptionMissing ? null : _save,
                        child: Text(
                          widget.skill == null
                              ? l10n.skillCreateAction
                              : l10n.skillSaveAction,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ManageSkillsDialog extends ConsumerStatefulWidget {
  final List<LocalSkill> skills;
  final String? initialAction;
  final String? skillId;
  const _ManageSkillsDialog({
    required this.skills,
    this.initialAction,
    this.skillId,
  });

  @override
  ConsumerState<_ManageSkillsDialog> createState() =>
      _ManageSkillsDialogState();
}

class _ManageSkillsDialogState extends ConsumerState<_ManageSkillsDialog> {
  late List<LocalSkill> _skills = widget.skills
      .where((skill) => !BuiltinSkills.contains(skill.id))
      .toList();
  final _search = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialAction == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final skill =
          _skills.where((item) => item.id == widget.skillId).firstOrNull;
      switch (widget.initialAction) {
        case 'edit':
          if (skill != null) _edit(skill);
          break;
        case 'export':
          if (skill != null) _export(skill);
          break;
        case 'delete':
          if (skill != null) _delete(skill);
          break;
        case 'import':
          _import();
          break;
        case 'restore':
          _restoreBackup();
          break;
      }
    });
  }

  Future<void> _edit(LocalSkill skill) async {
    final updated = await showDialog<LocalSkill>(
      context: context,
      builder: (_) => _CreateSkillDialog(skill: skill),
    );
    if (updated == null || !mounted) return;
    setState(() {
      _skills = [
        for (final item in _skills)
          if (item.id == updated.id) updated else item,
      ];
    });
  }

  Future<void> _duplicate(LocalSkill skill) async {
    try {
      final names = (await SkillLibrary.instance.list())
          .map((item) => item.name.toLowerCase())
          .toSet();
      final baseName = '${skill.name} copy';
      var name = baseName;
      var suffix = 2;
      while (names.contains(name.toLowerCase())) {
        name = '$baseName $suffix';
        suffix++;
      }
      if (!mounted) return;
      final copy = await showDialog<LocalSkill>(
        context: context,
        builder: (_) => _CreateSkillDialog(
          defaultAllAssistants: skill.defaultAllAssistants,
          initialName: name,
          initialDescription: skill.description,
          initialBody: skill.body,
        ),
      );
      if (copy != null && mounted) {
        setState(() => _skills = [..._skills, copy]);
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _delete(LocalSkill skill) async {
    final references = ref
        .read(assistantProvider)
        .where(
          (assistant) =>
              !assistant.deniedSkillIds.contains(skill.id) &&
              (skill.defaultAllAssistants ||
                  assistant.skillIds.contains(skill.id)),
        )
        .toList();
    final l10n = AppLocalizations.of(context)!;
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.skillDeleteTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                references.isEmpty
                    ? l10n.skillDeleteConfirm(skill.name)
                    : l10n.skillDeleteReferenced(skill.name),
              ),
              if (references.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final assistant in references)
                  Text('${assistant.emoji} ${assistant.name}'),
                const SizedBox(height: 12),
                Text(l10n.skillDeleteUnlinkNotice),
              ],
              const SizedBox(height: 8),
              Text(l10n.skillBackupSafetyNotice),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.skillPickerCancel),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.skillDeleteAction),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await SkillLibrary.instance.delete(skill.id);
      if (mounted) {
        setState(() => _skills.removeWhere((item) => item.id == skill.id));
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _import() async {
    try {
      final result = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['md'],
      );
      if (result == null || !mounted) return;
      final bytes = await result.readAsBytes();
      if (!mounted) return;
      final preview = SkillLibrary.parseSkillMarkdown(
        utf8.decode(bytes, allowMalformed: false),
      );
      final conflict = _skills
          .where(
            (item) => item.name.toLowerCase() == preview.name.toLowerCase(),
          )
          .firstOrNull;
      final action = await showDialog<String>(
        context: context,
        builder: (_) =>
            _SkillImportPreviewDialog(preview: preview, conflict: conflict),
      );
      if (action == null || !mounted) return;
      setState(() => _busy = true);
      LocalSkill saved;
      if (action == 'replace' && conflict != null) {
        saved = await SkillLibrary.instance.update(
          conflict.id,
          name: preview.name,
          description: preview.description,
          body: preview.body,
        );
      } else {
        var name = preview.name;
        if (action == 'copy') {
          var suffix = 2;
          while (_skills.any(
            (item) => item.name.toLowerCase() == name.toLowerCase(),
          )) {
            name = '${preview.name} $suffix';
            suffix++;
          }
        }
        saved = await SkillLibrary.instance.create(
          name: name,
          description: preview.description,
          body: preview.body,
        );
      }
      if (mounted) {
        setState(() {
          _skills = [
            for (final item in _skills)
              if (item.id == saved.id) saved else item,
            if (!_skills.any((item) => item.id == saved.id)) saved,
          ];
          _busy = false;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _busy = false);
      _showError(error);
    }
  }

  Future<void> _export(LocalSkill skill) async {
    try {
      final bytes = Uint8List.fromList(
        utf8.encode(SkillLibrary.toSkillMarkdown(skill)),
      );
      final safeName = skill.name.replaceAll(
        RegExp(r'[<>:"/\\|?*\x00-\x1F]'),
        '_',
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              name: '$safeName.SKILL.md',
              mimeType: 'text/markdown',
            ),
          ],
          subject: skill.name,
        ),
      );
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _restoreBackup() async {
    final l10n = AppLocalizations.of(context)!;
    final keys = await SkillLibrary.instance.backupKeys();
    if (!mounted) return;
    if (keys.isEmpty) {
      _showError(l10n.skillNoBackup);
      return;
    }
    final selectedKey = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.skillRestoreTitle),
        content: SizedBox(
          width: 420,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: keys.length,
            itemBuilder: (_, index) => ListTile(
              title: Text(l10n.skillBackupEntry(index + 1)),
              subtitle: Text(
                keys[index].substring('local_skill_library_backup_'.length),
              ),
              onTap: () => Navigator.pop(context, keys[index]),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.skillPickerCancel),
          ),
        ],
      ),
    );
    if (selectedKey == null || !mounted) return;
    final skills = await SkillLibrary.instance.readBackup(selectedKey);
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.skillRestoreConfirmTitle),
        content: SizedBox(
          width: 480,
          height: (MediaQuery.sizeOf(context).height * .5).clamp(180, 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.skillRestoreConfirm(skills.length)),
              const SizedBox(height: 12),
              Expanded(
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: skills.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, index) => ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(skills[index].name),
                      subtitle: Text(
                        l10n.skillRevision(skills[index].revision),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.skillPickerCancel),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.skillRestoreTitle),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await SkillLibrary.instance.restoreBackup(selectedKey);
      if (mounted) setState(() => _skills = skills);
    } catch (error) {
      _showError(error);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.skillOperationFailed),
        content: SingleChildScrollView(child: Text(error.toString())),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(AppLocalizations.of(context)!.skillPickerDone),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final query = _search.text.trim().toLowerCase();
    final visibleSkills = _skills
        .where(
          (skill) =>
              skill.name.toLowerCase().contains(query) ||
              skill.description.toLowerCase().contains(query),
        )
        .toList();
    final narrow = MediaQuery.sizeOf(context).width < 668;
    final height = MediaQuery.sizeOf(context).height;
    return Dialog(
      constraints: narrow
          ? BoxConstraints.tight(MediaQuery.sizeOf(context))
          : const BoxConstraints(maxWidth: 620),
      insetPadding: narrow
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(narrow ? 0 : 28),
      ),
      child: SafeArea(
        child: SizedBox(
          width: double.infinity,
          height: (narrow
                  ? height - MediaQuery.paddingOf(context).vertical
                  : height - 80)
              .clamp(320, 820),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              narrow ? 18 : 24,
              8,
              narrow ? 18 : 24,
              16,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: l10n.skillPickerDone,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.skillPickerManage,
                            style: theme.textTheme.titleLarge,
                          ),
                          Text(
                            '${_skills.length}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: l10n.skillPickerSearch,
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerHigh,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(28),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.file_open, size: 18),
                      label: Text(l10n.skillImportAction),
                      onPressed: _import,
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.history, size: 18),
                      label: Text(l10n.skillRestoreTitle),
                      onPressed: _restoreBackup,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _busy
                      ? const Center(child: CircularProgressIndicator())
                      : visibleSkills.isEmpty
                          ? Center(
                              child: Text(
                                _skills.isEmpty
                                    ? l10n.skillPickerEmpty
                                    : l10n.skillPickerNoMatches,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            )
                          : ListView(
                              padding: const EdgeInsets.only(bottom: 12),
                              children: [
                                Material(
                                  color: theme.colorScheme.surfaceContainerLow,
                                  borderRadius: BorderRadius.circular(16),
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                    children: [
                                      for (var index = 0;
                                          index < visibleSkills.length;
                                          index++) ...[
                                        if (index > 0)
                                          const Divider(
                                            height: 1,
                                            indent: 16,
                                            endIndent: 8,
                                          ),
                                        Builder(
                                          builder: (context) {
                                            final skill = visibleSkills[index];
                                            return ListTile(
                                              contentPadding:
                                                  const EdgeInsets.fromLTRB(
                                                16,
                                                8,
                                                8,
                                                8,
                                              ),
                                              title: ConstrainedText(
                                                skill.name,
                                                maxLines: 1,
                                              ),
                                              subtitle: Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 4,
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    if (skill
                                                        .description.isNotEmpty)
                                                      ConstrainedText(
                                                        skill.description,
                                                        maxLines: 2,
                                                      ),
                                                    const SizedBox(height: 4),
                                                    ConstrainedText(
                                                      l10n.skillRevision(
                                                        skill.revision,
                                                      ),
                                                      maxLines: 1,
                                                      style: theme
                                                          .textTheme.labelSmall
                                                          ?.copyWith(
                                                        color: theme.colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              trailing: PopupMenuButton<String>(
                                                clipBehavior: Clip.antiAlias,
                                                tooltip:
                                                    l10n.skillPickerOptions,
                                                onSelected: (action) {
                                                  if (action == 'edit') {
                                                    _edit(skill);
                                                  }
                                                  if (action == 'duplicate') {
                                                    _duplicate(skill);
                                                  }
                                                  if (action == 'export') {
                                                    _export(skill);
                                                  }
                                                  if (action == 'delete') {
                                                    _delete(skill);
                                                  }
                                                },
                                                itemBuilder: (_) => [
                                                  PopupMenuItem(
                                                    value: 'edit',
                                                    child: Text(
                                                      l10n.skillEditTitle,
                                                    ),
                                                  ),
                                                  PopupMenuItem(
                                                    value: 'duplicate',
                                                    child: Text(
                                                      l10n.skillDuplicateAction,
                                                    ),
                                                  ),
                                                  PopupMenuItem(
                                                    value: 'export',
                                                    child: Text(
                                                      l10n.skillExportAction,
                                                    ),
                                                  ),
                                                  PopupMenuItem(
                                                    value: 'delete',
                                                    child: Text(
                                                      l10n.skillDeleteAction,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final skill = await showDialog<LocalSkill>(
                        context: context,
                        builder: (_) => const _CreateSkillDialog(),
                      );
                      if (skill != null && mounted) {
                        setState(() => _skills = [..._skills, skill]);
                      }
                    },
                    icon: const Icon(Icons.add),
                    label: Text(l10n.skillPickerNew),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SkillImportPreviewDialog extends StatefulWidget {
  final SkillImportPreview preview;
  final LocalSkill? conflict;
  const _SkillImportPreviewDialog({
    required this.preview,
    required this.conflict,
  });

  @override
  State<_SkillImportPreviewDialog> createState() =>
      _SkillImportPreviewDialogState();
}

class _SkillImportPreviewDialogState extends State<_SkillImportPreviewDialog> {
  String _choice = 'copy';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final narrow = MediaQuery.sizeOf(context).width < 668;
    return Dialog(
      constraints: narrow
          ? BoxConstraints.tight(MediaQuery.sizeOf(context))
          : const BoxConstraints(maxWidth: 620),
      insetPadding: narrow
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(narrow ? 0 : 28),
      ),
      child: SafeArea(
        child: SizedBox(
          width: double.infinity,
          height: (MediaQuery.sizeOf(context).height - 48).clamp(320, 740),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: l10n.skillPickerCancel,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.skillImportPreviewTitle,
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                Material(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  child: ListTile(
                    leading: Icon(
                      Icons.description_outlined,
                      color: theme.colorScheme.primary,
                    ),
                    title: Text(widget.preview.name),
                    subtitle: widget.preview.description.isEmpty
                        ? null
                        : Text(widget.preview.description),
                  ),
                ),
                if (widget.conflict != null) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      l10n.skillImportConflict(widget.preview.name),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  RadioGroup<String>(
                    groupValue: _choice,
                    onChanged: (value) => setState(() => _choice = value!),
                    child: Column(
                      children: [
                        RadioListTile<String>(
                          value: 'copy',
                          title: Text(l10n.skillImportCopyAction),
                        ),
                        RadioListTile<String>(
                          value: 'replace',
                          title: Text(l10n.skillImportReplaceAction),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Expanded(
                  child: Material(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.preview.body),
                          if (widget.preview.warnings.isNotEmpty) ...[
                            const Divider(height: 24),
                            for (final warning in widget.preview.warnings)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Text('• $warning'),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(l10n.skillPickerCancel),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.pop(
                        context,
                        widget.conflict == null ? 'import' : _choice,
                      ),
                      child: Text(
                        widget.conflict == null
                            ? l10n.skillImportAction
                            : _choice == 'replace'
                                ? l10n.skillImportReplaceAction
                                : l10n.skillImportCopyAction,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
