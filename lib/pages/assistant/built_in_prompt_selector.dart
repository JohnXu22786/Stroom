import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/assistant.dart';
import '../../models/built_in_prompts.dart';
import '../../providers/assistant_provider.dart';
import '../../services/assistant_catalog_service.dart';
import '../../services/assistant_update_service.dart';
import 'assistant_official_market_tab.dart';

import '../../widgets/constrained_text.dart';

/// Shows a dialog listing all built-in assistant prompts (the assistant
/// "market"). Tapping a card opens a detail panel where the user can review
/// the prompt before importing it as a regular, editable [Assistant].
void showBuiltInPromptSelector(
  BuildContext context,
  WidgetRef ref, {
  Future<void> Function(Assistant assistant)? onGoToChat,
  AssistantCatalogService Function()? serviceFactory,
}) {
  showDialog(
    context: context,
    builder: (ctx) => _BuiltInPromptSelectorDialog(
      onGoToChat: onGoToChat,
      serviceFactory: serviceFactory,
    ),
  );
}

class _BuiltInPromptSelectorDialog extends ConsumerStatefulWidget {
  final Future<void> Function(Assistant assistant)? onGoToChat;
  final AssistantCatalogService Function()? serviceFactory;

  const _BuiltInPromptSelectorDialog({this.onGoToChat, this.serviceFactory});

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
      if (!mounted) return;
      if (widget.onGoToChat != null) Navigator.of(context).pop();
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
  Future<void> _showPromptDetail(
    BuiltInPrompt prompt, {
    Assistant? existing,
  }) async {
    await showDialog(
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
            if (!mounted) return true;
            if (widget.onGoToChat != null) Navigator.of(context).pop();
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

  void _showLocalTemplates() {
    final strings = AppLocalizations.of(context)!;
    final prompts = localizedBuiltInPrompts(strings);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) {
          final existing = <String, Assistant>{};
          for (final assistant in ref.watch(assistantProvider)) {
            final id = assistant.builtInPromptId;
            if (id != null) existing.putIfAbsent(id, () => assistant);
          }
          return Dialog(
            child: SizedBox(
              width: 640,
              height: MediaQuery.sizeOf(context).height * .8,
              child: Column(
                children: [
                  ListTile(
                    title: Text(strings.assistantMarketLocalTemplates),
                    trailing: IconButton(
                      tooltip: strings.builtInPromptClose,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                  Expanded(
                    child: _BuiltInPromptList(
                      prompts: prompts,
                      existingAssistants: existing,
                      query: _query,
                      category: _category,
                      searchController: _searchController,
                      onQueryChanged: (value) {
                        setState(() => _query = value);
                        updateDialog(() {});
                      },
                      onCategoryChanged: (value) {
                        setState(() => _category = value);
                        updateDialog(() {});
                      },
                      creatingPromptIds: _creatingPromptIds,
                      onPromptTap: (prompt, {existing}) async {
                        await _showPromptDetail(prompt, existing: existing);
                        updateDialog(() {});
                      },
                      onPromptAdd: (prompt) async {
                        await _importPrompt(prompt);
                        updateDialog(() {});
                      },
                      onPromptOpenExisting: _openExisting,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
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
                        tooltip: strings.assistantMarketLocalTemplates,
                        onPressed: _showLocalTemplates,
                        icon: const Icon(Icons.article_outlined),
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
                      OfficialAssistantMarketTab(
                        onGoToChat: widget.onGoToChat,
                        serviceFactory: widget.serviceFactory,
                      ),
                      _AssistantImportTab(
                        onGoToChat: widget.onGoToChat,
                        serviceFactory: widget.serviceFactory,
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

class _AssistantImportTab extends ConsumerStatefulWidget {
  final Future<void> Function(Assistant assistant)? onGoToChat;
  final AssistantCatalogService Function()? serviceFactory;

  const _AssistantImportTab({this.onGoToChat, this.serviceFactory});

  @override
  ConsumerState<_AssistantImportTab> createState() =>
      _AssistantImportTabState();
}

class _AssistantImportTabState extends ConsumerState<_AssistantImportTab> {
  final _urlController = TextEditingController();
  DownloadedRemoteAssistant? _preview;
  String? _previewUrl;
  String? _error;
  bool _loading = false;
  bool _subscribedToUpdates = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final uri = Uri.tryParse(_urlController.text.trim());
    final validUrl =
        !kIsWeb && uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {
              _preview = null;
              _previewUrl = null;
              _error = null;
            }),
            decoration: InputDecoration(
              label: ConstrainedText(
                strings.assistantImportDirectFileUrlLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              hintText: 'https://',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              suffixIcon: IconButton(
                tooltip: _urlController.text.trim().isEmpty
                    ? strings.assistantImportPasteLink
                    : MaterialLocalizations.of(context).deleteButtonTooltip,
                onPressed: _urlController.text.trim().isEmpty
                    ? () async {
                        final data = await Clipboard.getData('text/plain');
                        final pasted = data?.text?.trim();
                        if (pasted == null || pasted.isEmpty || !mounted) {
                          return;
                        }
                        _urlController.text = pasted;
                        setState(() {
                          _preview = null;
                          _previewUrl = null;
                          _error = null;
                        });
                      }
                    : () {
                        _urlController.clear();
                        setState(() {
                          _preview = null;
                          _previewUrl = null;
                          _error = null;
                        });
                      },
                icon: Icon(
                  _urlController.text.trim().isEmpty
                      ? Icons.content_paste
                      : Icons.close,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            kIsWeb
                ? strings.assistantImportWebLimit
                : strings.assistantImportPasteHelp,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => _showFormatGuide(context),
              child: Text(strings.assistantImportFormatGuide),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: colorScheme.error)),
          ],
          if (_preview != null &&
              _previewUrl == _urlController.text.trim()) ...[
            const SizedBox(height: 16),
            _DirectAssistantPreview(
              remote: _preview!,
              subscribeToUpdates: _subscribedToUpdates,
              onSubscribeChanged: (value) =>
                  setState(() => _subscribedToUpdates = value),
            ),
          ],
          const SizedBox(height: 8),
          FilledButton(
            onPressed: !validUrl || _loading
                ? null
                : (_preview == null ? _previewAssistant : _addAssistant),
            child: _loading
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    _preview == null
                        ? strings.assistantImportPreviewAssistant
                        : strings.assistantMarketAddAssistant,
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _previewAssistant() async {
    if (_loading) return;
    final url = _urlController.text.trim();
    setState(() {
      _loading = true;
      _error = null;
      _preview = null;
    });
    final service = widget.serviceFactory?.call() ?? AssistantCatalogService();
    try {
      final remote = await service.fetchDirectAssistant(url);
      if (mounted && url == _urlController.text.trim()) {
        setState(() {
          _preview = remote;
          _previewUrl = url;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      service.close();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addAssistant() async {
    final strings = AppLocalizations.of(context)!;
    final remote = _preview;
    if (remote == null ||
        _previewUrl != _urlController.text.trim() ||
        _loading) {
      return;
    }
    final definition = remote.definition;
    final existing = ref
        .read(assistantProvider)
        .where(
          (assistant) => isSameRemoteAssistantSource(
            assistant,
            assistantId: definition.id,
            catalogUrl: null,
            fileUrl: remote.fileUrl,
          ),
        )
        .firstOrNull;
    if (existing != null) {
      final comparison = existing.remoteVersion == null
          ? null
          : AssistantUpdateService.compareVersions(
              existing.remoteVersion!,
              definition.version,
            );
      if (comparison == null || comparison >= 0) {
        setState(() => _error = strings.assistantImportAlreadyCurrent);
        return;
      }
      final update = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(strings.assistantImportReviewUpdate),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${existing.remoteVersion} → ${definition.version}'),
                  const SizedBox(height: 12),
                  Text(
                    strings.assistantImportCurrentPrompt,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  SelectableText(existing.prompt),
                  const SizedBox(height: 12),
                  Text(
                    '${strings.assistantImportCurrentSkills} (${existing.skills.length})',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (existing.skills.isEmpty)
                    Text(strings.assistantImportNoSkills)
                  else
                    for (final skill in existing.skills) ...[
                      Text(
                        skill.name,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      SelectableText(skill.body),
                    ],
                  const SizedBox(height: 12),
                  Text(
                    strings.assistantImportNewPrompt,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  SelectableText(definition.prompt),
                  const SizedBox(height: 12),
                  Text(
                    '${strings.assistantImportNewSkills} (${definition.skills.length})',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (definition.skills.isEmpty)
                    Text(strings.assistantImportNoSkills)
                  else
                    for (final skill in definition.skills) ...[
                      Text(
                        skill.name,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      SelectableText(skill.body),
                    ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.actionCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.assistantImportUpdateAction),
            ),
          ],
        ),
      );
      if (update != true || !mounted) return;
      final replacement = definition.toAssistant();
      setState(() => _loading = true);
      final saved = await ref
          .read(assistantProvider.notifier)
          .refreshRemoteAssistantSource(
            localId: existing.id,
            replacement: replacement,
            remoteVersion: definition.version,
            remoteFileUrl: remote.fileUrl,
            remoteFormat: remote.format,
            remoteSha256: remote.sha256,
            remoteExtensions: definition.extensions,
          );
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (saved) {
          _preview = null;
          _previewUrl = null;
        }
        if (!saved) {
          _error = strings.assistantImportUpdateFailed;
        }
      });
      if (saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.assistantImportUpdateAction)),
        );
      }
      return;
    }
    setState(() => _loading = true);
    try {
      final importedAssistant = definition.toAssistant();
      final assistant = ref.read(assistantProvider.notifier).createAssistant(
            name: importedAssistant.name,
            description: importedAssistant.description,
            emoji: importedAssistant.emoji,
            prompt: importedAssistant.prompt,
            skills: importedAssistant.skills,
            skillIds: importedAssistant.skillIds,
            remoteMetadata: importedAssistant.remoteMetadata,
            remoteFileUrl: remote.fileUrl,
            remoteAssistantId: definition.id,
            remoteVersion: definition.version,
            remoteFormat: remote.format,
            remoteSha256: remote.sha256,
            remoteUpdatePolicy: _subscribedToUpdates ? 'notify' : 'off',
            remoteExtensions: definition.extensions,
          );
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(strings.assistantImportAdded)));
        if (widget.onGoToChat != null) {
          Navigator.of(context).pop();
          await widget.onGoToChat!(assistant);
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    }
  }

  void _showFormatGuide(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    const example =
        '---\nschemaVersion: 1\nid: example.tutor\nname: Study tutor\nversion: "1.0.0"\ndescription: Guide students through problems\nemoji: "📚"\nskills:\n  - id: example.hinting\n    name: Hinting\n    description: Give one hint at a time\n    body: |\n      Ask the student to explain their thinking. Give one small hint and wait.\n---\nAsk the student to explain their thinking. Give one hint at a time.';
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.assistantImportFormatTitle),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _AssistantFormatGuideStep(
                number: '1',
                title: strings.assistantImportStep1Title,
                description: strings.assistantImportStep1Description,
              ),
              const SizedBox(height: 10),
              _AssistantFormatGuideStep(
                number: '2',
                title: strings.assistantImportStep2Title,
                description: strings.assistantImportStep2Description,
              ),
              const SizedBox(height: 10),
              _AssistantFormatGuideStep(
                number: '3',
                title: strings.assistantImportStep3Title,
                description: strings.assistantImportStep3Description,
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const SelectableText(example),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(const ClipboardData(text: example));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(strings.assistantImportExampleCopied)),
              );
            },
            icon: const Icon(Icons.copy),
            label: Text(strings.assistantImportCopyExample),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(strings.builtInPromptClose),
          ),
        ],
      ),
    );
  }
}

class _AssistantFormatGuideStep extends StatelessWidget {
  final String number;
  final String title;
  final String description;

  const _AssistantFormatGuideStep({
    required this.number,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(radius: 13, child: Text(number)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(description),
              ],
            ),
          ),
        ],
      );
}

class _DirectAssistantPreview extends StatelessWidget {
  final DownloadedRemoteAssistant remote;
  final bool subscribeToUpdates;
  final ValueChanged<bool> onSubscribeChanged;

  const _DirectAssistantPreview({
    required this.remote,
    required this.subscribeToUpdates,
    required this.onSubscribeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final definition = remote.definition;
    final skills = definition.skills;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Text(definition.emoji, style: const TextStyle(fontSize: 28)),
          title: Text(definition.name),
          subtitle: Text(
            '${Uri.parse(remote.fileUrl).host} · v${definition.version}',
          ),
        ),
        if (definition.description.isNotEmpty) Text(definition.description),
        const SizedBox(height: 12),
        Text(
          strings.assistantMarketPromptPreview,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Text(definition.prompt, maxLines: 4, overflow: TextOverflow.ellipsis),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(strings.assistantImportFullPrompt),
                content: SizedBox(
                  width: 520,
                  child: SingleChildScrollView(
                    child: SelectableText(definition.prompt),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(strings.builtInPromptClose),
                  ),
                ],
              ),
            ),
            child: Text(strings.assistantImportSeeFullPrompt),
          ),
        ),
        if (skills.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              '${strings.assistantImportSkillsLabel} (${skills.length})',
            ),
            children: [
              for (final skill in skills)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(skill.name),
                  subtitle: Text(skill.description),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(skill.name),
                      content: SingleChildScrollView(
                        child: SelectableText(skill.body),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(strings.builtInPromptClose),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(strings.assistantImportSubscribeTitle),
          subtitle: Text(strings.assistantImportSubscribeDescription),
          value: subscribeToUpdates,
          onChanged: onSubscribeChanged,
        ),
      ],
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
