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

/// Selects the local skills enabled for one assistant.
class SkillPicker {
  static Future<List<String>?> show(
    BuildContext context,
    List<String> ids, {
    Set<String>? allowedIds,
    Set<String>? lockedIds,
  }) =>
      showDialog<List<String>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _SkillPickerDialog(
          initialIds: ids,
          allowedIds: allowedIds,
          lockedIds: lockedIds,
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
  const _SkillPickerDialog({
    required this.initialIds,
    this.allowedIds,
    this.lockedIds,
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
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      // The assistant editor binds local IDs only. Built-in access is managed
      // in Capabilities. The composer passes the actual permission set.
      final skills = widget.allowedIds == null
          ? await SkillLibrary.instance.list()
          : await SkillToolService.availableSkills();
      if (!mounted) return;
      setState(() {
        _skills = skills;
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
    final missingIds = _selected
        .where((id) => !_skills.any((skill) => skill.id == id))
        .toList();
    final narrow = MediaQuery.sizeOf(context).width < 640;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      constraints: const BoxConstraints(maxWidth: 600),
      insetPadding: narrow
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(narrow ? 0 : 24),
      ),
      backgroundColor: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SizedBox(
              width: 600,
              height: (size.height - (narrow ? 48 : 96)).clamp(320, 760),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: narrow ? 20 : 28),
                child: Column(
                  children: [
                    SizedBox(
                      height: 64,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(l10n.skillPickerCancel),
                            ),
                          ),
                          Center(
                            child: IgnorePointer(
                              child: Text(
                                l10n.skillPickerTitle,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 18),
                              ),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextButton(
                                  onPressed: () => Navigator.pop(
                                    context,
                                    _selected.toList(),
                                  ),
                                  child: Text(l10n.skillPickerDone),
                                ),
                                if (widget.allowedIds == null)
                                  PopupMenuButton<String>(
                                    clipBehavior: Clip.antiAlias,
                                    tooltip: l10n.skillPickerOptions,
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'manage',
                                        child: Text(l10n.skillPickerManage),
                                      ),
                                    ],
                                    onSelected: (_) => showDialog<void>(
                                      context: context,
                                      builder: (_) =>
                                          _ManageSkillsDialog(skills: _skills),
                                    ).then((_) => _load()),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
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
                            l10n.skillPickerSelected(_selected.length),
                          ),
                        ),
                        if (widget.allowedIds == null)
                          TextButton.icon(
                            onPressed: _create,
                            icon: const Icon(Icons.add),
                            label: Text(l10n.skillPickerNew),
                          ),
                      ],
                    ),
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
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                          color: theme
                                              .colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    )
                                  : ListView.separated(
                                      padding:
                                          const EdgeInsets.only(bottom: 20),
                                      itemCount:
                                          visible.length + missingIds.length,
                                      separatorBuilder: (context, index) =>
                                          const SizedBox(height: 8),
                                      itemBuilder: (_, index) {
                                        if (index < missingIds.length) {
                                          final id = missingIds[index];
                                          return CheckboxListTile(
                                            value: true,
                                            title:
                                                Text(l10n.skillUnavailable(id)),
                                            subtitle: Text(
                                                l10n.skillPickerMissingHelp),
                                            onChanged: widget.lockedIds
                                                        ?.contains(id) ==
                                                    true
                                                ? null
                                                : (_) => setState(
                                                      () =>
                                                          _selected.remove(id),
                                                    ),
                                            controlAffinity:
                                                ListTileControlAffinity
                                                    .trailing,
                                          );
                                        }
                                        final skill =
                                            visible[index - missingIds.length];
                                        final selected =
                                            _selected.contains(skill.id);
                                        return Material(
                                          color: selected
                                              ? theme
                                                  .colorScheme.primaryContainer
                                              : theme.colorScheme
                                                  .surfaceContainerLow,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          clipBehavior: Clip.antiAlias,
                                          child: CheckboxListTile(
                                            value: selected,
                                            onChanged: widget.lockedIds
                                                        ?.contains(skill.id) ==
                                                    true
                                                ? null
                                                : (value) => setState(() {
                                                      if (value ?? false) {
                                                        _selected.add(skill.id);
                                                      } else {
                                                        _selected
                                                            .remove(skill.id);
                                                      }
                                                    }),
                                            title: Text(skill.name),
                                            subtitle: skill.description.isEmpty
                                                ? null
                                                : Text(skill.description),
                                            controlAffinity:
                                                ListTileControlAffinity
                                                    .trailing,
                                          ),
                                        );
                                      },
                                    ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CreateSkillDialog extends StatefulWidget {
  final LocalSkill? skill;
  final bool defaultAllAssistants;
  const _CreateSkillDialog({this.skill, this.defaultAllAssistants = true});
  @override
  State<_CreateSkillDialog> createState() => _CreateSkillDialogState();
}

class _CreateSkillDialogState extends State<_CreateSkillDialog> {
  late final _name = TextEditingController(text: widget.skill?.name ?? '');
  late final _description = TextEditingController(
    text: widget.skill?.description ?? '',
  );
  late final _body = TextEditingController(text: widget.skill?.body ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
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
    return AlertDialog(
      title: Text(
        widget.skill == null ? l10n.skillPickerNew : l10n.skillEditTitle,
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                decoration: InputDecoration(labelText: l10n.skillNameLabel),
              ),
              TextField(
                controller: _description,
                decoration: InputDecoration(
                  labelText: l10n.skillDescriptionLabel,
                ),
              ),
              TextField(
                controller: _body,
                minLines: 5,
                maxLines: 10,
                decoration: InputDecoration(
                  labelText: l10n.skillInstructionsLabel,
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.skillPickerCancel),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(
            widget.skill == null
                ? l10n.skillCreateAction
                : l10n.skillSaveAction,
          ),
        ),
      ],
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
  late List<LocalSkill> _skills = widget.skills;
  bool _busy = false;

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
      final copy = await SkillLibrary.instance.duplicate(skill.id);
      if (mounted) setState(() => _skills = [..._skills, copy]);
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
        content: Text(l10n.skillRestoreConfirm(skills.length)),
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
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.skillPickerManage),
      content: SizedBox(
        width: 460,
        child: _busy
            ? const Center(child: CircularProgressIndicator())
            : _skills.isEmpty
                ? Text(l10n.skillPickerEmpty)
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: _skills.length,
                    itemBuilder: (context, index) {
                      final skill = _skills[index];
                      return ListTile(
                        title: Text(skill.name),
                        subtitle: Text(l10n.skillRevision(skill.revision)),
                        trailing: PopupMenuButton<String>(
                          clipBehavior: Clip.antiAlias,
                          tooltip: l10n.skillPickerOptions,
                          onSelected: (action) {
                            if (action == 'edit') _edit(skill);
                            if (action == 'duplicate') _duplicate(skill);
                            if (action == 'export') _export(skill);
                            if (action == 'delete') _delete(skill);
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text(l10n.skillEditTitle),
                            ),
                            PopupMenuItem(
                              value: 'duplicate',
                              child: Text(l10n.skillDuplicateAction),
                            ),
                            PopupMenuItem(
                              value: 'export',
                              child: Text(l10n.skillExportAction),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(l10n.skillDeleteAction),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _import,
          icon: const Icon(Icons.file_open),
          label: Text(l10n.skillImportAction),
        ),
        TextButton.icon(
          onPressed: _restoreBackup,
          icon: const Icon(Icons.history),
          label: Text(l10n.skillRestoreTitle),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.skillPickerDone),
        ),
      ],
    );
  }
}

class _SkillImportPreviewDialog extends StatelessWidget {
  final SkillImportPreview preview;
  final LocalSkill? conflict;
  const _SkillImportPreviewDialog({
    required this.preview,
    required this.conflict,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.skillImportPreviewTitle),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                preview.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (preview.description.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(preview.description),
              ],
              const Divider(height: 24),
              Text(preview.body),
              if (preview.warnings.isNotEmpty) ...[
                const SizedBox(height: 16),
                for (final warning in preview.warnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('• $warning'),
                  ),
              ],
              if (conflict != null) ...[
                const SizedBox(height: 16),
                Text(
                  l10n.skillImportConflict(preview.name),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.skillPickerCancel),
        ),
        if (conflict == null)
          FilledButton(
            onPressed: () => Navigator.pop(context, 'import'),
            child: Text(l10n.skillImportAction),
          )
        else ...[
          TextButton(
            onPressed: () => Navigator.pop(context, 'copy'),
            child: Text(l10n.skillImportCopyAction),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, 'replace'),
            child: Text(l10n.skillImportReplaceAction),
          ),
        ],
      ],
    );
  }
}
