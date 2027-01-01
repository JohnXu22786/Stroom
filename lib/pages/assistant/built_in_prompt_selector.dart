import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/assistant.dart';
import '../../models/built_in_prompts.dart';
import '../../providers/assistant_provider.dart';
import '../../services/assistant_catalog_service.dart'
    show kDefaultAssistantCatalogUrl;
import 'assistant_remote_source_dialog.dart';

import '../../widgets/constrained_text.dart';

/// Shows a dialog listing all built-in assistant prompts (the assistant
/// "market"). Tapping a card opens a detail panel where the user can review
/// the prompt before importing it as a regular, editable [Assistant].
void showBuiltInPromptSelector(
  BuildContext context,
  WidgetRef ref, {
  Future<void> Function(Assistant assistant)? onGoToChat,
}) {
  showDialog(
    context: context,
    builder: (ctx) => _BuiltInPromptSelectorDialog(onGoToChat: onGoToChat),
  );
}

class _BuiltInPromptSelectorDialog extends ConsumerStatefulWidget {
  final Future<void> Function(Assistant assistant)? onGoToChat;

  const _BuiltInPromptSelectorDialog({this.onGoToChat});

  @override
  ConsumerState<_BuiltInPromptSelectorDialog> createState() =>
      _BuiltInPromptSelectorDialogState();
}

class _BuiltInPromptSelectorDialogState
    extends ConsumerState<_BuiltInPromptSelectorDialog> {
  /// Synchronous creation is guarded by source identity to prevent duplicate
  /// accessibility or keyboard activation during a route transition.
  final Set<String> _creatingPromptIds = {};
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _category = 'all';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _importPrompt(BuiltInPrompt prompt) async {
    if (_creatingPromptIds.contains(prompt.id)) return;
    final existing = ref
        .read(assistantProvider)
        .where((assistant) => assistant.builtInPromptId == prompt.id)
        .firstOrNull;
    if (existing != null) return;
    _creatingPromptIds.add(prompt.id);
    try {
      final assistant =
          await ref.read(assistantProvider.notifier).createBuiltInAssistant(
                name: prompt.name,
                prompt: prompt.prompt,
                emoji: prompt.emoji,
                description: prompt.description,
                builtInPromptId: prompt.id,
              );
      if (assistant == null) {
        _showAddFailure();
        return;
      }
      _showAddedFeedback(assistant);
    } catch (_) {
      _showAddFailure();
    } finally {
      if (mounted) {
        setState(() => _creatingPromptIds.remove(prompt.id));
      } else {
        _creatingPromptIds.remove(prompt.id);
      }
    }
  }

  /// Opens the detail panel for a prompt. Tapping the small card no longer
  /// imports the prompt directly — the user reviews it here first.
  void _showPromptDetail(BuiltInPrompt prompt, {Assistant? existing}) {
    showDialog(
      context: context,
      builder: (ctx) => _PromptDetailDialog(
        prompt: prompt,
        existing: existing,
        onAdd: (name) async {
          if (_creatingPromptIds.contains(prompt.id)) return false;
          final route = ModalRoute.of(ctx);
          _creatingPromptIds.add(prompt.id);
          try {
            final assistant = await ref
                .read(assistantProvider.notifier)
                .createBuiltInAssistant(
                  name: name,
                  prompt: prompt.prompt,
                  emoji: prompt.emoji,
                  description: prompt.description,
                  // A copy is an independently editable assistant. Keep the
                  // source ID only on the original so the market's Added
                  // action continues to locate that source unambiguously.
                  builtInPromptId: existing == null ? prompt.id : null,
                );
            if (assistant == null) {
              if (!ctx.mounted || route?.isCurrent != true) {
                _showAddFailure();
              }
              return false;
            }
            // If the user dismissed the preview during the save, leave the
            // route stack alone. A still-mounted outgoing route is not safe
            // to pop because its market dialog may already be current. The
            // market still owns the messenger and can provide confirmation.
            if (!ctx.mounted || route?.isCurrent != true) {
              _showAddedFeedback(assistant);
              return true;
            }
            Navigator.of(ctx).pop();
            _showAddedFeedback(assistant);
            return true;
          } catch (_) {
            if (!ctx.mounted || route?.isCurrent != true) {
              _showAddFailure();
            }
            return false;
          } finally {
            _creatingPromptIds.remove(prompt.id);
          }
        },
      ),
    );
  }

  void _openExisting(BuiltInPrompt prompt) {
    final existing = ref
        .read(assistantProvider)
        .where((assistant) => assistant.builtInPromptId == prompt.id)
        .firstOrNull;
    if (existing == null) return;
    final onGoToChat = widget.onGoToChat;
    if (onGoToChat == null) {
      _showPromptDetail(prompt, existing: existing);
      return;
    }
    Navigator.of(context).pop();
    onGoToChat(existing);
  }

  void _showAddedFeedback(Assistant assistant) {
    if (!mounted) return;
    final messenger = _messengerKey.currentState;
    messenger?.removeCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          stringsFor(context).builtInPromptAddedSnackbar(assistant.name),
        ),
        action: widget.onGoToChat == null
            ? null
            : SnackBarAction(
                label: stringsFor(context).assistantGoToChat,
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onGoToChat!(assistant);
                },
              ),
      ),
    );
  }

  void _showAddFailure() {
    if (!mounted) return;
    _messengerKey.currentState?.showSnackBar(
      SnackBar(content: Text(stringsFor(context).builtInPromptAddFailed)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final prompts = localizedBuiltInPrompts(strings);
    final assistants = ref.watch(assistantProvider);
    final existingAssistants = <String, Assistant>{};
    for (final assistant in assistants) {
      final id = assistant.builtInPromptId;
      if (id != null) existingAssistants.putIfAbsent(id, () => assistant);
    }
    final size = MediaQuery.sizeOf(context);
    final panelHeight = (size.height - 48).clamp(0.0, 900.0).toDouble();
    final panelWidth = (size.width - 48).clamp(0.0, 720.0).toDouble();

    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (context) {
          final panel = SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip:
                            MaterialLocalizations.of(context).backButtonTooltip,
                        onPressed: () {
                          final tabs = DefaultTabController.of(context);
                          if (tabs.index == 1) {
                            tabs.animateTo(0);
                          } else {
                            Navigator.of(context).pop();
                          }
                        },
                        icon: const Icon(Icons.arrow_back),
                      ),
                      Expanded(
                        child: ConstrainedText(
                          strings.assistantAddTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        tooltip: strings.builtInPromptClose,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: TabBar(
                      dividerColor: Colors.transparent,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicatorPadding: const EdgeInsets.all(3),
                      indicator: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      labelColor: cs.onPrimary,
                      unselectedLabelColor: cs.onSurfaceVariant,
                      tabs: [
                        Tab(
                          child: _AssistantSourceTab(
                            icon: Icons.storefront_outlined,
                            label: strings.assistantBuiltInTab,
                          ),
                        ),
                        Tab(
                          child: _AssistantSourceTab(
                            icon: Icons.link,
                            label: strings.assistantImportTab,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _BuiltInPromptList(
                        prompts: prompts,
                        existingAssistants: existingAssistants,
                        query: _query,
                        category: _category,
                        searchController: _searchController,
                        onQueryChanged: (query) =>
                            setState(() => _query = query),
                        onCategoryChanged: (category) =>
                            setState(() => _category = category),
                        creatingPromptIds: _creatingPromptIds,
                        onPromptTap: _showPromptDetail,
                        onPromptAdd: _importPrompt,
                        onPromptOpenExisting: _openExisting,
                      ),
                      _AssistantImportTab(
                        onImport: (url, autoUpdate, reviewSafety, directFile) =>
                            showAssistantRemoteSourceDialog(
                          context,
                          ref,
                          initialUrl: url,
                          initialAutoUpdate: autoUpdate,
                          initialReviewSafety: reviewSafety,
                          autoLoadCatalog: false,
                          mode: directFile
                              ? AssistantRemoteImportMode.directFile
                              : AssistantRemoteImportMode.catalog,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );

          final scaffold = ScaffoldMessenger(
            key: _messengerKey,
            child: Scaffold(backgroundColor: cs.surface, body: panel),
          );
          if (size.width < 600) {
            return Dialog.fullscreen(
              backgroundColor: cs.surface,
              child: scaffold,
            );
          }

          return Dialog(
            backgroundColor: cs.surface,
            insetPadding: const EdgeInsets.all(24),
            child: SizedBox(
              width: panelWidth,
              height: panelHeight,
              child: scaffold,
            ),
          );
        },
      ),
    );
  }
}

AppLocalizations stringsFor(BuildContext context) =>
    AppLocalizations.of(context)!;

class _AssistantSourceTab extends StatelessWidget {
  final IconData icon;
  final String label;

  const _AssistantSourceTab({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: ConstrainedText(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
}

class _BuiltInPromptList extends StatelessWidget {
  final List<BuiltInPrompt> prompts;
  final Map<String, Assistant> existingAssistants;
  final String query;
  final String category;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onCategoryChanged;
  final Set<String> creatingPromptIds;
  final void Function(BuiltInPrompt prompt, {Assistant? existing}) onPromptTap;
  final void Function(BuiltInPrompt prompt) onPromptAdd;
  final void Function(BuiltInPrompt prompt) onPromptOpenExisting;

  const _BuiltInPromptList({
    required this.prompts,
    required this.existingAssistants,
    required this.query,
    required this.category,
    required this.searchController,
    required this.onQueryChanged,
    required this.onCategoryChanged,
    required this.creatingPromptIds,
    required this.onPromptTap,
    required this.onPromptAdd,
    required this.onPromptOpenExisting,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final normalizedQuery = query.trim().toLowerCase();
    final filtered = prompts.where((prompt) {
      if (normalizedQuery.isNotEmpty &&
          !'${prompt.name} ${prompt.description}'.toLowerCase().contains(
                normalizedQuery,
              )) {
        return false;
      }
      return category == 'all' || prompt.category == category;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: TextField(
            controller: searchController,
            onChanged: onQueryChanged,
            decoration: InputDecoration(
              hintText: strings.builtInPromptSearch,
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: colorScheme.surfaceContainerHighest.withValues(
                alpha: .55,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              ('all', strings.builtInPromptCategoryAll),
              ('programming', strings.builtInPromptCategoryProgramming),
              ('languages', strings.builtInPromptCategoryLanguages),
              ('writing', strings.builtInPromptCategoryWriting),
              ('learning', strings.builtInPromptCategoryLearning),
            ]
                .map(
                  (entry) => Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: FilterChip(
                      label: Text(entry.$2),
                      selected: category == entry.$1,
                      onSelected: (_) => onCategoryChanged(entry.$1),
                      showCheckmark: true,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            itemCount: filtered.length,
            separatorBuilder: (context, index) =>
                const Divider(height: 1, indent: 16, endIndent: 8),
            itemBuilder: (context, index) {
              final prompt = filtered[index];
              final isAdding = creatingPromptIds.contains(prompt.id);
              final existingAssistant = existingAssistants[prompt.id];
              return _BuiltInPromptRow(
                prompt: prompt,
                alreadyAdded: existingAssistant != null,
                isAdding: isAdding,
                onTap: isAdding
                    ? null
                    : () => onPromptTap(prompt, existing: existingAssistant),
                onAdd: isAdding || existingAssistant != null
                    ? null
                    : () => onPromptAdd(prompt),
                onOpenExisting: existingAssistant == null
                    ? null
                    : () => onPromptOpenExisting(prompt),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _BuiltInPromptRow extends StatelessWidget {
  final BuiltInPrompt prompt;
  final bool alreadyAdded;
  final bool isAdding;
  final VoidCallback? onTap;
  final VoidCallback? onAdd;
  final VoidCallback? onOpenExisting;

  const _BuiltInPromptRow({
    required this.prompt,
    required this.alreadyAdded,
    required this.isAdding,
    required this.onTap,
    required this.onAdd,
    required this.onOpenExisting,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(prompt.emoji, style: const TextStyle(fontSize: 26)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedText(
                    prompt.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                  ),
                  if (prompt.description.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    ConstrainedText(
                      prompt.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            if (isAdding)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              )
            else
              alreadyAdded
                  ? TextButton.icon(
                      onPressed: onOpenExisting,
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: ConstrainedText(
                        strings.builtInPromptAlreadyAdded,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: onAdd,
                      icon: const Icon(Icons.add, size: 18),
                      label: ConstrainedText(
                        strings.builtInPromptAdd,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(48, 48),
                      ),
                    ),
          ],
        ),
      ),
    );
  }
}

class _AssistantImportTab extends StatefulWidget {
  final void Function(
    String url,
    bool autoUpdate,
    bool reviewSafety,
    bool directFile,
  ) onImport;

  const _AssistantImportTab({required this.onImport});

  @override
  State<_AssistantImportTab> createState() => _AssistantImportTabState();
}

class _AssistantImportTabState extends State<_AssistantImportTab> {
  final _urlController = TextEditingController(
    text: kDefaultAssistantCatalogUrl,
  );
  bool _autoUpdate = false;
  bool _reviewSafety = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.assistantImportTab,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Text(
            strings.assistantImportHint,
            style: Theme.of(context)
                .textTheme
                .bodyLarge
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              label: ConstrainedText(
                strings.assistantImportUrlLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              hintText: 'https://',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: strings.assistantImportUrlLabel,
                onPressed: () {
                  _urlController.clear();
                  setState(() {});
                },
                icon: const Icon(Icons.close),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.assistantImportAutomaticUpdates),
            subtitle: Text(strings.assistantImportAutomaticUpdatesHint),
            value: _autoUpdate,
            onChanged: (value) => setState(() => _autoUpdate = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.assistantImportSafetyReview),
            subtitle: Text(strings.assistantImportSafetyReviewHint),
            value: _reviewSafety,
            onChanged: (value) => setState(() => _reviewSafety = value),
          ),
          FilledButton.icon(
            onPressed: _urlController.text.trim().isEmpty
                ? null
                : () => widget.onImport(
                      _urlController.text.trim(),
                      _autoUpdate,
                      _reviewSafety,
                      false,
                    ),
            icon: const Icon(Icons.link),
            label: ConstrainedText(
              strings.assistantImportLoadCatalog,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 8),
          const Divider(height: 24),
          Text(
            strings.assistantImportFileSection,
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _urlController.text.trim().isEmpty
                ? null
                : () => widget.onImport(
                      _urlController.text.trim(),
                      _autoUpdate,
                      _reviewSafety,
                      true,
                    ),
            icon: const Icon(Icons.upload_file),
            label: ConstrainedText(
              strings.assistantImportFileAction,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Detail panel for a built-in prompt: name, full description, the prompt
/// text and the import action. Opened by tapping a card — importing happens
/// from here or from the card's 添加 button.
class _PromptDetailDialog extends StatefulWidget {
  final BuiltInPrompt prompt;
  final Assistant? existing;
  final Future<bool> Function(String name) onAdd;

  const _PromptDetailDialog({
    required this.prompt,
    required this.existing,
    required this.onAdd,
  });

  @override
  State<_PromptDetailDialog> createState() => _PromptDetailDialogState();
}

class _PromptDetailDialogState extends State<_PromptDetailDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.existing?.name ?? widget.prompt.name,
  );
  final _formKey = GlobalKey<FormState>();
  bool _submitted = false;
  String? _submitError;

  Future<void> _submit() async {
    if (_submitted || !_formKey.currentState!.validate()) return;
    setState(() {
      _submitted = true;
      _submitError = null;
    });
    try {
      final added = await widget.onAdd(_nameController.text.trim());
      if (!added && mounted) {
        setState(() {
          _submitted = false;
          _submitError = AppLocalizations.of(context)!.builtInPromptAddFailed;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitted = false;
          _submitError = AppLocalizations.of(context)!.builtInPromptAddFailed;
        });
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final prompt = widget.prompt;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          prompt.emoji,
                          style: const TextStyle(fontSize: 26),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          prompt.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: strings.builtInPromptClose,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        strings.assistantNameLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? strings.taskFlowUiNameRequired
                        : null,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    strings.builtInPromptDescriptionHeading,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    prompt.description,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.builtInPromptSystemPromptHeading,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: strings.builtInPromptView,
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => _PromptViewerDialog(prompt: prompt),
                        ),
                        icon: const Icon(Icons.open_in_full),
                      ),
                    ],
                  ),
                  _PromptTextContainer(prompt: prompt, maxHeight: 240),
                  const SizedBox(height: 16),
                  if (_submitError != null) ...[
                    Text(
                      _submitError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  FilledButton.icon(
                    onPressed: _submitted ? null : _submit,
                    icon: _submitted
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add),
                    label: Text(
                      widget.existing == null
                          ? strings.builtInPromptAddAssistant
                          : strings.builtInPromptCreateCopy,
                    ),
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

/// Styled, scrollable container that shows a prompt's full text.
class _PromptTextContainer extends StatelessWidget {
  final BuiltInPrompt prompt;
  final double maxHeight;

  const _PromptTextContainer({required this.prompt, required this.maxHeight});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? cs.surfaceContainerHighest : cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.3)),
      ),
      child: SingleChildScrollView(
        child: Text(
          prompt.prompt,
          style: TextStyle(fontSize: 12.5, height: 1.5, color: cs.onSurface),
        ),
      ),
    );
  }
}

class _PromptViewerDialog extends StatelessWidget {
  final BuiltInPrompt prompt;

  const _PromptViewerDialog({required this.prompt});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Row(
        children: [
          Text(prompt.emoji, style: const TextStyle(fontSize: 20)),
          const SizedBox(width: 8),
          Expanded(
            child: ConstrainedText(
              strings.builtInPromptViewerTitle(prompt.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: _PromptTextContainer(prompt: prompt, maxHeight: 360),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.builtInPromptClose),
        ),
      ],
    );
  }
}

/// Read-only viewer for a prompt's full system prompt text.
