import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/assistant.dart';
import '../../models/remote_assistant_catalog.dart';
import '../../providers/assistant_provider.dart';
import '../../services/assistant_catalog_service.dart';

/// The official tab is backed by the published HTTPS catalog. A cached copy is
/// shown first so installed assistants remain reachable while offline.
class OfficialAssistantMarketTab extends ConsumerStatefulWidget {
  final Future<void> Function(Assistant assistant)? onGoToChat;
  final AssistantCatalogService Function()? serviceFactory;

  const OfficialAssistantMarketTab({
    super.key,
    this.onGoToChat,
    this.serviceFactory,
  });

  @override
  ConsumerState<OfficialAssistantMarketTab> createState() =>
      _OfficialAssistantMarketTabState();
}

class _OfficialAssistantMarketTabState
    extends ConsumerState<OfficialAssistantMarketTab> {
  RemoteAssistantCatalog? _catalog;
  String? _error;
  bool _loading = false;
  String _query = '';
  int _generation = 0;
  late final TextEditingController _search = TextEditingController();

  AppLocalizations get _strings => AppLocalizations.of(context)!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _generation++;
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    final service = widget.serviceFactory?.call() ?? AssistantCatalogService();
    try {
      final cached = await service.loadCachedCatalog(
        kOfficialAssistantCatalogUrl,
      );
      if (!mounted || generation != _generation) return;
      if (cached != null) setState(() => _catalog = cached);
      final fresh = await service.fetchCatalog(kOfficialAssistantCatalogUrl);
      if (!mounted || generation != _generation) return;
      setState(() => _catalog = fresh);
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = '$error');
      }
    } finally {
      service.close();
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _open(
    RemoteAssistantCatalogEntry entry,
    Assistant? existing,
  ) async {
    if (existing != null) {
      if (widget.onGoToChat != null) {
        Navigator.of(context).pop();
        await widget.onGoToChat!(existing);
      }
      return;
    }
    final service = widget.serviceFactory?.call() ?? AssistantCatalogService();
    DownloadedRemoteAssistant remote;
    try {
      remote = await service.fetchCatalogEntry(
        catalogUrl: kOfficialAssistantCatalogUrl,
        entry: entry,
      );
    } catch (error) {
      if (mounted) _showError('$error');
      return;
    } finally {
      service.close();
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) =>
          _OfficialAssistantPreview(remote: remote, onAdd: () => _add(remote)),
    );
  }

  Future<void> _add(DownloadedRemoteAssistant remote) async {
    final definition = remote.definition;
    final importedAssistant = definition.toAssistant();
    final existing = ref
        .read(assistantProvider)
        .where(
          (assistant) => isSameRemoteAssistantSource(
            assistant,
            assistantId: definition.id,
            catalogUrl: kOfficialAssistantCatalogUrl,
          ),
        )
        .firstOrNull;
    if (existing != null) return;
    final created = ref
        .read(assistantProvider.notifier)
        .createAssistant(
          name: importedAssistant.name,
          description: importedAssistant.description,
          emoji: importedAssistant.emoji,
          prompt: importedAssistant.prompt,
          skills: importedAssistant.skills,
          skillIds: importedAssistant.skillIds,
          remoteMetadata: importedAssistant.remoteMetadata,
          remoteCatalogUrl: kOfficialAssistantCatalogUrl,
          remoteFileUrl: remote.fileUrl,
          remoteAssistantId: definition.id,
          remoteVersion: definition.version,
          remoteFormat: remote.format,
          remoteSha256: remote.sha256,
          remoteUpdatePolicy: 'off',
          remoteExtensions: definition.extensions,
          official: true,
          officialCatalogId: definition.id,
        );
    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_strings.assistantMarketAdded),
          action: widget.onGoToChat == null
              ? null
              : SnackBarAction(
                  label: _strings.assistantMarketGoToChat,
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onGoToChat!(created);
                  },
                ),
        ),
      );
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: _strings.assistantMarketRetry,
          onPressed: _load,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assistants = ref.watch(assistantProvider);
    final entries =
        (_catalog?.assistants ?? const <RemoteAssistantCatalogEntry>[])
            .where(
              (entry) => '${entry.name} ${entry.description}'
                  .toLowerCase()
                  .contains(_query.toLowerCase()),
            )
            .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: TextField(
            controller: _search,
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              hintText: _strings.assistantMarketSearchOfficial,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? IconButton(
                      tooltip: _strings.assistantMarketRefreshCatalog,
                      onPressed: _loading ? null : _load,
                      icon: _loading
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh),
                    )
                  : IconButton(
                      tooltip: MaterialLocalizations.of(context)
                          .deleteButtonTooltip,
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
        ),
        if (_error != null && _catalog != null)
          MaterialBanner(
            content: Text(_strings.assistantMarketCachedFailure),
            actions: [
              TextButton(
                onPressed: _loading ? null : _load,
                child: Text(_strings.assistantMarketRetry),
              ),
            ],
          ),
        if (_loading && _catalog == null)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (_error != null && _catalog == null)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_strings.assistantMarketUnavailable),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh),
                    label: Text(_strings.assistantMarketRetry),
                  ),
                ],
              ),
            ),
          )
        else if (entries.isEmpty)
          Expanded(
            child: Center(child: Text(_strings.assistantMarketNoMatches)),
          )
        else
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              itemCount: entries.length,
              separatorBuilder: (_, _) => const Divider(height: 1, indent: 16),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final existing = assistants
                    .where(
                      (assistant) => isSameRemoteAssistantSource(
                        assistant,
                        assistantId: entry.id,
                        catalogUrl: kOfficialAssistantCatalogUrl,
                      ),
                    )
                    .firstOrNull;
                return ListTile(
                  leading: Text(
                    entry.emoji,
                    style: const TextStyle(fontSize: 26),
                  ),
                  title: Text(entry.name),
                  subtitle: Text(
                    '${entry.description}\n${_strings.versionNumberLabel} ${entry.version}',
                  ),
                  isThreeLine: true,
                  trailing: existing != null
                      ? Icon(
                          Icons.check_circle_outline,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : Icon(
                          Icons.chevron_right,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  onTap: () => _open(entry, existing),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _OfficialAssistantPreview extends StatelessWidget {
  final DownloadedRemoteAssistant remote;
  final Future<void> Function() onAdd;

  const _OfficialAssistantPreview({required this.remote, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final definition = remote.definition;
    final skills = definition.skills;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(definition.emoji, style: const TextStyle(fontSize: 30)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          definition.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          '${Uri.parse(remote.fileUrl).host} · v${definition.version}',
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (definition.description.isNotEmpty)
                Text(definition.description),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  children: [
                    Text(
                      strings.assistantMarketPromptPreview,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    SelectableText(definition.prompt),
                    if (skills.isNotEmpty)
                      ExpansionTile(
                        title: Text(
                          '${strings.assistantImportSkillsLabel} (${skills.length})',
                        ),
                        children: [
                          for (final skill in skills)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    skill.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                  if (skill.description.isNotEmpty)
                                    Text(skill.description),
                                  SelectableText(skill.body),
                                ],
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: () => onAdd(),
                icon: const Icon(Icons.add),
                label: Text(strings.assistantMarketAddAssistant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
