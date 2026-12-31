import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/assistant.dart';
import '../../models/remote_assistant_catalog.dart';
import '../../providers/assistant_provider.dart';
import '../../providers/chat_manager_provider.dart';
import '../../providers/locale_provider.dart' show appLocalizationsForLocale;
import '../../providers/provider_config.dart';
import '../../services/assistant_catalog_service.dart';
import '../../services/assistant_prompt_safety_review.dart';
import '../../services/chat_adapter.dart' show resolveModelRef;
import '../../services/assistant_tool_policy.dart';
import 'assistant_schema_info_dialog.dart';

import '../../widgets/constrained_text.dart';

enum AssistantRemoteImportMode { catalog, directFile }

void showAssistantRemoteSourceDialog(
  BuildContext context,
  WidgetRef ref, {
  String initialUrl = '',
  bool initialAutoUpdate = false,
  bool initialReviewSafety = false,
  bool autoLoadCatalog = true,
  AssistantRemoteImportMode mode = AssistantRemoteImportMode.catalog,
  AssistantCatalogService Function()? serviceFactory,
}) {
  showDialog<void>(
    context: context,
    builder: (context) => _AssistantRemoteSourceDialog(
      ref: ref,
      initialUrl: initialUrl,
      initialAutoUpdate: initialAutoUpdate,
      initialReviewSafety: initialReviewSafety,
      autoLoadCatalog: autoLoadCatalog,
      mode: mode,
      serviceFactory: serviceFactory,
    ),
  );
}

class _AssistantRemoteSourceDialog extends StatefulWidget {
  final WidgetRef ref;
  final String initialUrl;
  final bool initialAutoUpdate;
  final bool initialReviewSafety;
  final bool autoLoadCatalog;
  final AssistantRemoteImportMode mode;
  final AssistantCatalogService Function()? serviceFactory;

  const _AssistantRemoteSourceDialog({
    required this.ref,
    required this.initialUrl,
    required this.initialAutoUpdate,
    required this.initialReviewSafety,
    required this.autoLoadCatalog,
    required this.mode,
    required this.serviceFactory,
  });

  @override
  State<_AssistantRemoteSourceDialog> createState() =>
      _AssistantRemoteSourceDialogState();
}

class _AssistantRemoteSourceDialogState
    extends State<_AssistantRemoteSourceDialog> {
  late final TextEditingController _urlController;
  final _urlHintStates = MaterialStatesController();
  RemoteAssistantCatalog? _catalog;
  String? _catalogSourceUrl;
  int _catalogRequestGeneration = 0;
  bool _loadingCatalog = false;
  bool _busy = false;
  late bool _autoUpdate;
  late bool _reviewSafety;
  bool _dismissed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.initialUrl);
    _autoUpdate = widget.initialAutoUpdate;
    _reviewSafety = widget.initialReviewSafety;
    if (widget.initialUrl.isNotEmpty &&
        widget.autoLoadCatalog &&
        widget.mode == AssistantRemoteImportMode.catalog) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadCatalog();
      });
    }
  }

  bool get _isZh => Localizations.localeOf(context).languageCode == 'zh';

  bool get _canContinueImport => mounted && !_dismissed;

  @override
  void dispose() {
    _urlController.dispose();
    _urlHintStates.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    final requestGeneration = ++_catalogRequestGeneration;
    final catalogUrl = _normalizeCatalogUrl(_urlController.text);
    setState(() {
      _busy = true;
      _loadingCatalog = true;
      _error = null;
    });
    final service = widget.serviceFactory?.call() ?? AssistantCatalogService();
    try {
      final cached = await service.loadCachedCatalog(catalogUrl);
      if (!mounted || requestGeneration != _catalogRequestGeneration) return;
      if (cached != null) {
        setState(() {
          _catalog = cached;
          _catalogSourceUrl = catalogUrl;
          _busy = false;
        });
      }
      final catalog = await service.fetchCatalog(catalogUrl);
      if (!mounted || requestGeneration != _catalogRequestGeneration) return;
      setState(() {
        _catalog = catalog;
        _catalogSourceUrl = catalogUrl;
      });
    } catch (error) {
      if (mounted && requestGeneration == _catalogRequestGeneration) {
        setState(() => _error = '$error');
      }
    } finally {
      service.close();
      if (mounted && requestGeneration == _catalogRequestGeneration) {
        setState(() {
          _busy = false;
          _loadingCatalog = false;
        });
      }
    }
  }

  Future<void> _importDirectFile() async {
    await _performImport(() async {
      final service =
          widget.serviceFactory?.call() ?? AssistantCatalogService();
      try {
        return await service.fetchDirectAssistant(_urlController.text);
      } finally {
        service.close();
      }
    }, catalogUrl: null);
  }

  Future<void> _importEntry(RemoteAssistantCatalogEntry entry) async {
    final catalogUrl = _catalogSourceUrl;
    if (catalogUrl == null ||
        catalogUrl != _normalizeCatalogUrl(_urlController.text) ||
        !(_catalog?.assistants.contains(entry) ?? false)) {
      return;
    }
    await _performImport(() async {
      final service =
          widget.serviceFactory?.call() ?? AssistantCatalogService();
      try {
        return await service.fetchCatalogEntry(
          catalogUrl: catalogUrl,
          entry: entry,
        );
      } finally {
        service.close();
      }
    }, catalogUrl: catalogUrl);
  }

  Future<void> _performImport(
    Future<DownloadedRemoteAssistant> Function() download, {
    required String? catalogUrl,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var imported = false;
    try {
      final remote = await download();
      if (!_canContinueImport) return;
      final definition = remote.definition;

      final refs = widget.ref.read(providerEntriesProvider);
      final adapter = widget.ref.read(chatStreamManagerProvider).adapter;
      final models = adapter.availableModels(refs);
      final defaultModel = resolveModelRef(
        models: models,
        modelId: definition.defaultModelId,
        providerName: definition.defaultProviderName,
        displayName: definition.defaultModelName,
      );
      final defaultTools = supportedAssistantToolNames(refs);
      final requestedTools = definition.defaultToolNames;
      if (requestedTools != null && !defaultTools.containsAll(requestedTools)) {
        final unknown = requestedTools.difference(defaultTools).join(', ');
        throw FormatException('Unsupported Stroom tool name(s): $unknown');
      }
      final validRequestedTools = requestedTools;

      if (_reviewSafety) {
        final review = await AssistantPromptSafetyReview.review(
          adapter: adapter,
          entriesState: refs,
          assistantId: definition.id,
          prompt: definition.prompt,
          settings: definition.settings.toMap(),
        );
        if (!_canContinueImport) return;
        if (!review.approved) {
          throw FormatException(
            '${_isZh ? '安全审查未通过' : 'Safety review rejected this assistant'}: ${review.reason}',
          );
        }
      }

      final replacement = Assistant(
        name: definition.name,
        description: definition.description,
        emoji: definition.emoji,
        prompt: definition.prompt,
        settings: definition.settings,
        defaultModelName: defaultModel?.displayName,
        defaultModelId: defaultModel?.modelId,
        defaultProviderName: defaultModel?.providerName,
        defaultToolNames: validRequestedTools,
      );
      final existing = widget.ref.read(assistantProvider).where((assistant) {
        return isSameRemoteAssistantSource(
          assistant,
          assistantId: definition.id,
          catalogUrl: catalogUrl,
          fileUrl: remote.fileUrl,
        );
      }).firstOrNull;
      if (existing == null) {
        widget.ref
            .read(assistantProvider.notifier)
            .createAssistant(
              name: replacement.name,
              description: replacement.description,
              emoji: replacement.emoji,
              prompt: replacement.prompt,
              settings: replacement.settings,
              defaultModelName: replacement.defaultModelName,
              defaultModelId: replacement.defaultModelId,
              defaultProviderName: replacement.defaultProviderName,
              defaultToolNames: replacement.defaultToolNames,
              remoteCatalogUrl: catalogUrl,
              remoteFileUrl: remote.fileUrl,
              remoteAssistantId: definition.id,
              remoteVersion: definition.version,
              remoteFormat: remote.format,
              remoteSha256: remote.sha256,
              remoteUpdatePolicy: _autoUpdate ? 'automatic' : 'manual',
              remoteSecurityReview: _reviewSafety,
              remoteExtensions: definition.extensions,
            );
      } else {
        final saved = await widget.ref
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
        if (!saved) throw StateError('Could not save refreshed assistant.');
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      setState(() => _busy = false);
      Navigator.of(context).pop();
      imported = true;
      messenger.showSnackBar(
        SnackBar(content: Text(_isZh ? '助手已接入' : 'Assistant added')),
      );
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted && !imported) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings =
        AppLocalizations.of(context) ??
        appLocalizationsForLocale(Localizations.maybeLocaleOf(context));
    return AlertDialog(
      title: PopScope<void>(
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) _dismissed = true;
        },
        child: ConstrainedText(
          widget.mode == AssistantRemoteImportMode.directFile
              ? strings.assistantImportDirectFileTitle
              : strings.assistantRemoteCatalogTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                hint: 'https://…/catalog.json',
                child: TextField(
                  controller: _urlController,
                  statesController: _urlHintStates,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    label: ConstrainedText(
                      widget.mode == AssistantRemoteImportMode.directFile
                          ? strings.assistantImportDirectFileUrlLabel
                          : strings.assistantImportUrlLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    hint: ExcludeSemantics(
                      child: ConstrainedInputHint(
                        'https://…/catalog.json',
                        statesController: _urlHintStates,
                      ),
                    ),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _isZh ? '参数格式说明' : 'Parameter reference',
                      icon: const Icon(Icons.info_outline),
                      onPressed: () => showAssistantSchemaInfoDialog(
                        context,
                        supportedToolNames: supportedAssistantToolNames(
                          widget.ref.read(providerEntriesProvider),
                        ),
                      ),
                    ),
                  ),
                  onChanged: (_) {
                    _catalogRequestGeneration++;
                    setState(() {
                      if (_loadingCatalog) {
                        _busy = false;
                        _loadingCatalog = false;
                      }
                      _catalog = null;
                      _catalogSourceUrl = null;
                      _error = null;
                    });
                  },
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_isZh ? '自动更新' : 'Automatic updates'),
                subtitle: Text(
                  _isZh ? '关闭时进入该助手的对话选择页再提醒更新。' : 'When off, check and notify on the assistant topic page.',
                ),
                value: _autoUpdate,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _autoUpdate = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _isZh
                      ? '使用内置安全审查 agent'
                      : 'Review with the built-in safety agent',
                ),
                subtitle: Text(
                  _isZh ? '首次接入及每次更新前审查提示词；会发送给当前配置的首个 LLM，可能产生 API 用量。' : 'Reviews imports and updates using the first configured LLM; this may incur API usage.',
                ),
                value: _reviewSafety,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _reviewSafety = value),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: colorScheme.error)),
              ],
              if (_catalog != null &&
                  widget.mode == AssistantRemoteImportMode.catalog) ...[
                const Divider(height: 24),
                Text(
                  '${_isZh ? '目录' : 'Catalog'}: ${_catalog!.catalogId}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final entry in _catalog!.assistants)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Text(
                      entry.emoji,
                      style: const TextStyle(fontSize: 24),
                    ),
                    title: Text(entry.name),
                    subtitle: Text('${entry.description}\n${entry.version}'),
                    isThreeLine: true,
                    trailing: IconButton(
                      tooltip: _isZh ? '接入' : 'Add',
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: _busy ? null : () => _importEntry(entry),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: ConstrainedText(
            _isZh ? '关闭' : 'Close',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (widget.mode == AssistantRemoteImportMode.directFile)
          FilledButton.icon(
            onPressed: _busy || _urlController.text.trim().isEmpty
                ? null
                : _importDirectFile,
            icon: const Icon(Icons.download),
            label: ConstrainedText(
              strings.assistantImportDirectFileAction,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          )
        else
          FilledButton.icon(
            onPressed: _loadingCatalog || _urlController.text.trim().isEmpty
                ? null
                : _loadCatalog,
            icon: _loadingCatalog
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download),
            label: ConstrainedText(
              strings.assistantImportLoadCatalog,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}

String _normalizeCatalogUrl(String value) => value.trim();
