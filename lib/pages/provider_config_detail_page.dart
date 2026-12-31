import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/provider_config.dart';
import '../utils/model_order.dart';
import '../utils/provider_model_identity.dart';
import 'asr_model_config_page.dart';
import 'llm_model_config_page.dart';
import 'model_config_page.dart';
import 'ocr_model_config_page.dart';
import 'simple_model_config_page.dart';
import 'provider_connection_setup.dart';
import 'provider_settings_panel.dart';
import '../widgets/constrained_text.dart';
import '../widgets/provider_surfaces/provider_surfaces.dart';
import 'media_provider_setup_page.dart';

class ProviderConfigDetailPage extends ConsumerStatefulWidget {
  final String entryId;
  final int configIndex; // -1 for new config
  final String? initialModelConfigId;
  final bool initialAddModel;
  final String? initialProviderName;
  final String? initialHost;
  final String? initialEndpointType;
  final String? initialCredentialConnector;

  const ProviderConfigDetailPage({
    super.key,
    required this.entryId,
    required this.configIndex,
    this.initialModelConfigId,
    this.initialAddModel = false,
    this.initialProviderName,
    this.initialHost,
    this.initialEndpointType,
    this.initialCredentialConnector,
  });

  @override
  ConsumerState<ProviderConfigDetailPage> createState() =>
      _ProviderConfigDetailPageState();
}

class _ProviderConfigDetailPageState
    extends ConsumerState<ProviderConfigDetailPage> {
  final _providerNameController = TextEditingController();
  final _hostController = TextEditingController();
  final _keyController = TextEditingController();

  /// 新建配置保存后指向的已持久化配置索引。新建配置会插入到
  /// `configs[0]`，保存后将其设为 0，让页面从"新建"模式切换到
  /// 该供应商的模型列表视图——而不是返回供应商列表页。
  int? _savedConfigIndex;

  /// 当前生效的配置索引：新建配置保存前为 [ProviderConfigDetailPage.configIndex]
  /// （-1），保存后为新配置的索引（0）。
  int get _configIndex => _savedConfigIndex ?? widget.configIndex;

  bool get _isExistingConfig => _configIndex >= 0;
  final List<ModelConfig> _pendingModels = [];
  ProviderCredentialCandidate? _selectedReusableCredential;

  /// 保存的全局模型顺序（SharedPreferences `model_order`，全部 LLM 模型
  /// 显示名的合并顺序）。对话页面模型选择面板与这里共享同一份顺序：
  /// 本页显示"去掉其它供应商后的剩余顺序"，拖动排序时写回全局顺序。
  List<String>? _savedModelOrder;
  List<String>? _savedModelIdentityOrder;
  List<String> _savedModelIdentityAliases = const [];

  /// 模型显示名与聊天面板一致："模型名 | 供应商名"。
  String _modelDisplayName(ModelConfig model, String providerName) {
    return '${model.name.isNotEmpty ? model.name : model.modelId}'
        ' | $providerName';
  }

  String _modelIdentity(ModelConfig model, String providerConfigId) =>
      providerModelIdentity(providerConfigId, model.modelId);

  /// 是否启用模型拖动排序（仅 LLM 已有配置：聊天面板的模型选择只展示
  /// LLM 模型，其它类型没有可同步的全局顺序，保持普通列表）。
  bool get _enableModelReorder => _isExistingConfig && _entry?.type == 'llm';

  /// 模型列表的显示顺序：LLM 配置按全局保存顺序过滤出本配置的子序列，
  /// 未保存过顺序时与存储顺序一致。
  List<ModelConfig> get _displayModels {
    final models = _models;
    if (!_enableModelReorder) return models;
    final config = _config;
    if (config == null) return models;

    final identities = _savedModelIdentityOrder;
    if (identities != null && identities.isNotEmpty) {
      final legacyNamesByConfig = legacyProviderNamesByConfig([
        ..._savedModelIdentityAliases,
        ...identities,
      ]);
      final records = <({ModelConfig model, ProviderConfigItem config})>[
        for (final providerConfig in _entry?.configs ?? [config])
          for (final model in providerConfig.models)
            (model: model, config: providerConfig),
      ];
      final currentRecords = records
          .where((record) => record.config.id == config.id)
          .toList();
      final hasSavedIdentity = currentRecords.any((record) {
        return identities.any(
          (savedIdentity) => providerModelIdentityMatchesInModels(
            savedIdentity: savedIdentity,
            model: record,
            models: records,
            configId: (candidate) => candidate.config.id,
            providerName: (candidate) => candidate.config.providerName,
            modelId: (candidate) => candidate.model.modelId,
            legacyNamesByConfig: legacyNamesByConfig,
          ),
        );
      });
      final orderedModels =
          orderProviderModelsByIdentity(
                models: records,
                savedIdentities: identities,
                configId: (record) => record.config.id,
                providerName: (record) => record.config.providerName,
                modelId: (record) => record.model.modelId,
                legacyAliases: _savedModelIdentityAliases,
              )
              .where((record) => record.config.id == config.id)
              .map((record) => record.model)
              .toList();
      if (orderedModels.isNotEmpty && hasSavedIdentity) {
        return orderedModels;
      }
    }

    final names = models
        .map((m) => _modelDisplayName(m, config.providerName))
        .toList();
    final orderedNames = applySavedOrder(names, _savedModelOrder);
    // 按名字逐个配对回模型对象（处理重名：每个名字按出现顺序消费）
    final remaining = List<ModelConfig>.of(models);
    final ordered = <ModelConfig>[];
    for (final name in orderedNames) {
      final i = remaining.indexWhere(
        (m) => _modelDisplayName(m, config.providerName) == name,
      );
      if (i >= 0) ordered.add(remaining.removeAt(i));
    }
    ordered.addAll(remaining);
    return ordered;
  }

  ProviderEntry? get _entry {
    final state = ref.read(providerEntriesProvider);
    try {
      return state.entries.firstWhere((e) => e.id == widget.entryId);
    } catch (_) {
      return null;
    }
  }

  ProviderConfigItem? get _config {
    final entry = _entry;
    if (entry == null) return null;
    if (_configIndex >= 0 && _configIndex < entry.configs.length) {
      return entry.configs[_configIndex];
    }
    return null;
  }

  ProviderEntry _entryWithConfigs(
    ProviderEntry entry,
    List<ProviderConfigItem> configs,
  ) => ProviderEntry(
    id: entry.id,
    type: entry.type,
    name: entry.name,
    configs: configs,
    enabled: entry.enabled,
    legacyFields: entry.legacyFields,
  );

  void _showSaveFailure() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('保存失败，供应商配置未更新')));
  }

  Future<bool> _saveModelUpdate(ProviderEntry updated) async {
    try {
      await ref
          .read(providerEntriesProvider.notifier)
          .update(updated.id, updated, requirePersistence: true);
      return true;
    } catch (_) {
      _showSaveFailure();
      return false;
    }
  }

  List<ModelConfig> get _models =>
      _isExistingConfig ? (_config?.models ?? []) : _pendingModels;

  @override
  void initState() {
    super.initState();
    _loadConfig();
    _loadSavedModelOrder();
    // For new configs, open the settings panel immediately
    if (!_isExistingConfig) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openSettingsPanel();
      });
    }
    final initialModelConfigId = widget.initialModelConfigId;
    if (initialModelConfigId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final displayIndex = _displayModels.indexWhere(
          (model) => model.id == initialModelConfigId,
        );
        if (displayIndex >= 0) _editModel(displayIndex);
      });
    }
    if (widget.initialAddModel) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _addModel();
      });
    }
  }

  /// 加载对话页面保存的全局模型顺序（拖动排序的持久化数据）。
  Future<void> _loadSavedModelOrder() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      // 若用户已在加载完成前拖动过（_savedModelOrder 已被拖动写入），
      // 不要用旧的持久化值覆盖内存中的新顺序。
      if (_savedModelOrder != null) return;
      final savedIdentities = prefs.getStringList('model_order_identities');
      final savedAliases =
          prefs.getStringList(providerModelIdentityAliasesPreferenceKey) ??
          const <String>[];
      final configs = _entry?.configs ?? const <ProviderConfigItem>[];
      final records = <({ModelConfig model, ProviderConfigItem config})>[
        for (final providerConfig in configs)
          for (final model in providerConfig.models)
            (model: model, config: providerConfig),
      ];
      List<String>? normalizedIdentities = savedIdentities;
      var aliases = savedAliases;
      if (savedIdentities != null && savedIdentities.isNotEmpty) {
        aliases = providerModelIdentityAliases([
          ...savedAliases,
          ...savedIdentities,
        ]);
        if (jsonEncode(aliases) != jsonEncode(savedAliases)) {
          await prefs.setStringList(
            providerModelIdentityAliasesPreferenceKey,
            aliases,
          );
        }
        final legacyNamesByConfig = legacyProviderNamesByConfig([
          ...aliases,
          ...savedIdentities,
        ]);
        final hasMatchingIdentity = records.any((record) {
          return savedIdentities.any(
            (identity) => providerModelIdentityMatchesInModels(
              savedIdentity: identity,
              model: record,
              models: records,
              configId: (candidate) => candidate.config.id,
              providerName: (candidate) => candidate.config.providerName,
              modelId: (candidate) => candidate.model.modelId,
              legacyNamesByConfig: legacyNamesByConfig,
            ),
          );
        });
        if (hasMatchingIdentity) {
          final normalized = normalizeProviderModelIdentityOrder(
            models: records,
            savedIdentities: savedIdentities,
            configId: (record) => record.config.id,
            providerName: (record) => record.config.providerName,
            modelId: (record) => record.model.modelId,
            legacyAliases: aliases,
          );
          normalizedIdentities = normalized;
          if (jsonEncode(normalized) != jsonEncode(savedIdentities)) {
            await prefs.setStringList('model_order_identities', normalized);
          }
        }
      }
      setState(() {
        _savedModelOrder = prefs.getStringList('model_order');
        _savedModelIdentityOrder = normalizedIdentities;
        _savedModelIdentityAliases = aliases;
      });
    } catch (e) {
      debugPrint('Failed to load model_order: $e');
    }
  }

  void _loadConfig() {
    final config = _config;
    if (config != null) {
      _providerNameController.text = config.providerName;
      _hostController.text = config.host;
      _keyController.text = config.key;
    } else {
      _providerNameController.text = widget.initialProviderName ?? '';
      _hostController.text = widget.initialHost ?? '';
    }
  }

  @override
  void dispose() {
    _providerNameController.dispose();
    _hostController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  /// Open the provider settings panel for editing basic info + params
  Future<void> _openSettingsPanel() async {
    final entry = _entry;
    if (entry == null) return;
    final editingConfigId = _isExistingConfig ? _config?.id : null;

    if (const {'ocr', 'asr', 'tts'}.contains(entry.type) &&
        editingConfigId != null) {
      await showMediaProviderConfigEditor(
        context: context,
        entryId: entry.id,
        providerType: entry.type,
        configId: editingConfigId,
      );
      if (!mounted) return;
      final latestIndex =
          _entry?.configs.indexWhere(
            (config) => config.id == editingConfigId,
          ) ??
          -1;
      if (latestIndex >= 0) _savedConfigIndex = latestIndex;
      _loadConfig();
      setState(() {});
      return;
    }

    // Build a ProviderConfigItem from current state (including pending models for new configs)
    final currentConfig = _isExistingConfig && _config != null
        ? _config!.copy()
        : ProviderConfigItem(
            providerName: _providerNameController.text,
            host: _hostController.text,
            key: _keyController.text,
            models: _pendingModels.map((m) => m.copy()).toList(),
            // Seed all recommended ASR options for newly created providers.
            typeConfig: entry.type == 'asr'
                ? {
                    'chunking': 'silence',
                    'compression': 'flac',
                    'fallbackMethod': 'all',
                  }
                : {},
            endpointType: widget.initialEndpointType ?? 'openai',
            reasoningParams: entry.type == 'llm'
                ? defaultLlmProviderReasoningParams()
                : const [],
          );

    List<ProviderCredentialCandidate> reusableCredentials = const [];
    if (!_isExistingConfig && widget.initialCredentialConnector != null) {
      final probe = currentConfig.copy();
      if (probe.host.trim().isEmpty) {
        probe.host =
            'https://api.openai.com${mediaModuleEndpointPath(entry.type)}';
      }
      try {
        reusableCredentials = await ref
            .read(providerEntriesProvider.notifier)
            .eligibleServiceCredentialCandidates(
              entryId: entry.id,
              target: probe,
              targetConnectorType: widget.initialCredentialConnector!,
            );
      } catch (_) {
        reusableCredentials = const [];
      }
    }
    if (!mounted) return;

    final result = !_isExistingConfig && entry.type == 'llm'
        ? await showProviderConnectionSetup(
            context: context,
            config: currentConfig,
          )
        : await showProviderSettingsPanel(
            context: context,
            config: currentConfig,
            providerType: entry.type,
            reusableAccountCount: reusableCredentials.length,
            onReuseCredential: reusableCredentials.isEmpty
                ? null
                : () => _chooseReusableCredential(entry, reusableCredentials),
          );

    if (result != null && mounted) {
      if (result.key.trim().isNotEmpty) _selectedReusableCredential = null;
      try {
        final currentState = ref.read(providerEntriesProvider);
        ProviderEntry? currentEntry;
        for (final candidate in currentState.entries) {
          if (candidate.id == entry.id) {
            currentEntry = candidate;
            break;
          }
        }
        if (currentEntry == null) {
          throw StateError('Provider entry was removed before save.');
        }

        final configs = currentEntry.configs.map((c) => c.copy()).toList();
        var savedConfigIndex = _configIndex;
        var savedByCredentialApi = false;
        if (_isExistingConfig) {
          final configId = editingConfigId;
          if (configId == null) {
            throw StateError('Provider config was removed before save.');
          }
          savedConfigIndex = configs.indexWhere(
            (config) => config.id == configId,
          );
          if (savedConfigIndex < 0) {
            throw StateError('Provider config was removed before save.');
          }
          final existingConfig = configs[savedConfigIndex];
          final preservedCredentialFields = <String, dynamic>{
            for (final key in [
              'credentialOrigin',
              'credentialConnector',
              'credentialConnectorType',
              'credentialOwnerType',
              'providerConnectorType',
            ])
              if (existingConfig.typeConfig.containsKey(key))
                key: existingConfig.typeConfig[key],
          };
          configs[savedConfigIndex] = result.copy()
            ..credentialRef = existingConfig.credentialRef
            ..typeConfig = {
              ...existingConfig.typeConfig,
              ...result.typeConfig,
              ...preservedCredentialFields,
            }
            ..legacyFields.addAll(existingConfig.legacyFields);
          if (existingConfig.credentialRef == null &&
              result.key.trim().isNotEmpty) {
            final connector =
                existingConfig.typeConfig['providerConnectorType'] as String? ??
                (_providerOrigin(result.host) == 'https://api.openai.com' &&
                        result.host.trim().endsWith(
                          mediaModuleEndpointPath(currentEntry.type),
                        )
                    ? 'openai-api'
                    : 'openai-compatibility');
            final officialEndpoint =
                'https://api.openai.com${mediaModuleEndpointPath(currentEntry.type)}';
            final trustedOpenAiEndpoint =
                result.host.trim().replaceFirst(RegExp(r'/+$'), '') ==
                    officialEndpoint &&
                connector == 'openai-api';
            final approved =
                trustedOpenAiEndpoint ||
                await _confirmCredentialDestination(
                  'Credentials will be sent to',
                  result.host,
                );
            if (!approved) return;

            final edited = configs[savedConfigIndex];
            final stagedConfig = ProviderConfigItem(
              providerName: edited.providerName,
              groupId: edited.groupId,
              host: edited.host,
              enabled: edited.enabled,
              models: edited.models.map((model) => model.copy()).toList(),
              typeConfig: Map<String, dynamic>.from(edited.typeConfig),
              customParams: edited.customParams
                  .map((item) => item.copy())
                  .toList(),
              reasoningParams: edited.reasoningParams
                  .map((item) => item.copy())
                  .toList(),
              endpointType: edited.endpointType,
              apiProtocol: edited.apiProtocol,
              legacyFields: Map<String, dynamic>.from(edited.legacyFields),
            );
            final savedCredential = await ref
                .read(providerEntriesProvider.notifier)
                .addServiceCredential(
                  entryId: currentEntry.id,
                  config: stagedConfig,
                  connectorType: connector,
                  secret: result.key,
                  allowUntrustedDestination: true,
                );
            result.key = '';
            configs[savedConfigIndex] = await ref
                .read(providerEntriesProvider.notifier)
                .linkServiceCredentialCandidate(
                  entryId: currentEntry.id,
                  config: edited,
                  credentialReference: savedCredential.credentialRef!,
                  targetConnectorType: connector,
                  allowDifferentOrigin: false,
                );
            savedByCredentialApi = true;
          }
        } else {
          final selectedCredential = _selectedReusableCredential;
          final needsOriginApproval =
              selectedCredential != null &&
              _providerOrigin(result.host) != selectedCredential.origin;
          final allowDifferentOrigin = needsOriginApproval
              ? await _confirmCredentialDestination(
                  selectedCredential.origin,
                  result.host,
                )
              : false;
          if (needsOriginApproval && !allowDifferentOrigin) return;
          final configWithModels = result.copy()
            ..models = result.models.isNotEmpty
                ? result.models.map((model) => model.copy()).toList()
                : _pendingModels.map((model) => model.copy()).toList();
          configWithModels.credentialRef = null;
          if (widget.initialCredentialConnector != null &&
              widget.initialProviderName != null &&
              widget.initialProviderName!.isNotEmpty) {
            configWithModels.typeConfig['providerConnectorType'] =
                widget.initialCredentialConnector;
          }
          final targetConnector = widget.initialCredentialConnector;
          if (selectedCredential != null && targetConnector != null) {
            final linkedConfig = await ref
                .read(providerEntriesProvider.notifier)
                .linkServiceCredentialCandidate(
                  entryId: currentEntry.id,
                  config: configWithModels,
                  credentialReference: selectedCredential.reference,
                  targetConnectorType: targetConnector,
                  allowDifferentOrigin:
                      _providerOrigin(result.host) != selectedCredential.origin,
                  createIfMissing: true,
                );
            configs.insert(0, linkedConfig);
            savedByCredentialApi = true;
          } else if (result.key.trim().isNotEmpty && targetConnector != null) {
            final officialEndpoint =
                'https://api.openai.com${mediaModuleEndpointPath(currentEntry.type)}';
            final trustedOpenAiEndpoint =
                result.host.trim().replaceFirst(RegExp(r'/+$'), '') ==
                    officialEndpoint &&
                targetConnector == 'openai-api';
            final approved =
                trustedOpenAiEndpoint ||
                await _confirmCredentialDestination(
                  'Credentials will be sent to',
                  result.host,
                );
            if (!approved) return;
            final saved = await ref
                .read(providerEntriesProvider.notifier)
                .addServiceCredential(
                  entryId: currentEntry.id,
                  config: configWithModels,
                  connectorType: targetConnector,
                  secret: result.key,
                  allowUntrustedDestination: true,
                );
            configs.insert(0, saved);
            savedByCredentialApi = true;
            result.key = '';
          } else {
            configs.insert(0, configWithModels);
          }
          savedConfigIndex = 0;
        }
        if (_isExistingConfig) {
          final currentConfig = configs[savedConfigIndex];
          final reference = currentConfig.credentialRef;
          final connector =
              currentConfig.typeConfig['credentialConnector'] as String? ??
              currentConfig.typeConfig['credentialConnectorType'] as String?;
          final original = _config;
          if (reference != null &&
              connector != null &&
              original != null &&
              _providerOrigin(original.host) != _providerOrigin(result.host)) {
            final approved = await _confirmCredentialDestination(
              original.host,
              result.host,
            );
            if (!approved) return;
            configs[savedConfigIndex] = await ref
                .read(providerEntriesProvider.notifier)
                .linkServiceCredentialCandidate(
                  entryId: currentEntry.id,
                  config: currentConfig,
                  credentialReference: reference,
                  targetConnectorType: connector,
                  allowDifferentOrigin: true,
                );
          }
        }
        final updated = ProviderEntry(
          id: currentEntry.id,
          type: currentEntry.type,
          name: currentEntry.name,
          configs: configs,
          enabled: currentEntry.enabled,
          legacyFields: currentEntry.legacyFields,
        );
        if (_isExistingConfig && result.key.trim().isNotEmpty) {
          final existing = configs[savedConfigIndex];
          if (existing.credentialRef != null) {
            final confirmed = await _confirmCredentialRotation(
              currentEntry.id,
              existing,
            );
            if (!confirmed) return;
            await ref
                .read(providerEntriesProvider.notifier)
                .rotateServiceCredential(
                  entryId: currentEntry.id,
                  configId: existing.id,
                  secret: result.key,
                  confirmSharedRotation: true,
                );
            configs[savedConfigIndex] = existing.copy()..key = '';
            result.key = '';
          }
        }
        if (!savedByCredentialApi || _isExistingConfig) {
          await ref
              .read(providerEntriesProvider.notifier)
              .update(currentEntry.id, updated, requirePersistence: true);
        }
        if (!mounted) return;
        _providerNameController.text = result.providerName;
        _hostController.text = result.host;
        _keyController.text = result.key;
        setState(() {
          if (!_isExistingConfig) _savedConfigIndex = savedConfigIndex;
        });
      } catch (_) {
        _showSaveFailure();
      }
    }
  }

  Future<({String accountName, String host})?> _chooseReusableCredential(
    ProviderEntry entry,
    List<ProviderCredentialCandidate> candidates,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final selected = await showProviderAccountPicker(
      context: context,
      accounts: [
        for (final candidate in candidates)
          ProviderReusableAccount(
            id: candidate.reference,
            name: candidate.displayName,
            authSummary: l10n.providerSurfacesApiKey,
          ),
      ],
    );
    if (selected == null) return null;
    final candidate = candidates
        .where((item) => item.reference == selected.id)
        .firstOrNull;
    if (candidate == null) return null;
    _selectedReusableCredential = candidate;
    return (
      accountName: candidate.displayName,
      host: '${candidate.origin}${mediaModuleEndpointPath(entry.type)}',
    );
  }

  String? _providerOrigin(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}${uri.hasPort ? ':${uri.port}' : ''}';
  }

  Future<bool> _confirmCredentialDestination(
    String source,
    String target,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.providerApiUrlLabel),
            content: Text('$source\n→\n$target'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(l10n.batchDlgCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(l10n.mermaidSaveButton),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<bool> _confirmCredentialRotation(
    String entryId,
    ProviderConfigItem config,
  ) async {
    final reference = config.credentialRef;
    final impact = reference == null
        ? const <
            ({String entryId, String entryType, String configId, String name})
          >[]
        : ref
              .read(providerEntriesProvider.notifier)
              .credentialImpact(reference)
              .where(
                (item) => item.entryId != entryId || item.configId != config.id,
              )
              .toList();
    final message = impact.isEmpty
        ? '${config.host}\n\n${AppLocalizations.of(context)!.providerSurfacesApiKey}'
        : '${config.host}\n\n${impact.map((item) => item.name).join('\n')}';
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(AppLocalizations.of(context)!.providerSurfacesApiKey),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(AppLocalizations.of(context)!.batchDlgCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(AppLocalizations.of(context)!.mermaidSaveButton),
              ),
            ],
          ),
        ) ??
        false;
  }

  // ----------------------------------------------------------------
  // 模型管理
  // ----------------------------------------------------------------

  Future<void> _addModel() async {
    final entry = _entry;
    if (entry == null) return;
    final selectedConfigId = _isExistingConfig ? _config?.id : null;

    final style =
        ProviderTypeRegistry.get(entry.type)?.modelConfigStyle ??
        ModelConfigStyle.tts;

    switch (style) {
      case ModelConfigStyle.llm:
        {
          final result = await Navigator.push<ModelConfig>(
            context,
            MaterialPageRoute(
              builder: (_) => LlmModelConfigPage(provider: _config),
            ),
          );
          if (result != null && mounted) {
            await _insertModelResult(
              result,
              selectedConfigId: selectedConfigId,
            );
          }
          break;
        }
      case ModelConfigStyle.asr:
        {
          final result = await Navigator.push<ModelConfig>(
            context,
            MaterialPageRoute(builder: (_) => const AsrModelConfigPage()),
          );
          if (result != null && mounted) {
            await _insertModelResult(
              result,
              selectedConfigId: selectedConfigId,
            );
          }
          break;
        }
      case ModelConfigStyle.ocr:
        {
          final providerRequestSizeBudget =
              _config?.typeConfig['requestSizeBudgetBytes'];
          final result = await Navigator.push<ModelConfig>(
            context,
            MaterialPageRoute(
              builder: (_) => OcrModelConfigPage(
                providerRequestSizeBudgetBytes:
                    providerRequestSizeBudget is num &&
                        providerRequestSizeBudget > 0
                    ? providerRequestSizeBudget.toInt()
                    : null,
              ),
            ),
          );
          if (result != null && mounted) {
            await _insertModelResult(
              result,
              selectedConfigId: selectedConfigId,
            );
          }
          break;
        }
      case ModelConfigStyle.simple:
        {
          final result = await Navigator.push<ModelConfig>(
            context,
            MaterialPageRoute(builder: (_) => const SimpleModelConfigPage()),
          );
          if (result != null && mounted) {
            await _insertModelResult(
              result,
              selectedConfigId: selectedConfigId,
            );
          }
          break;
        }
      case ModelConfigStyle.tts:
        {
          final result = await Navigator.push<ModelConfig>(
            context,
            MaterialPageRoute(
              builder: (_) => ModelConfigPage(
                entryId: widget.entryId,
                configIndex: _configIndex >= 0 ? _configIndex : 0,
                modelIndex: -1,
              ),
            ),
          );
          if (mounted) {
            if (result is ModelConfig) {
              _pendingModels.insert(0, result);
            }
            ref.invalidate(providerEntriesProvider);
            setState(() {});
          }
          break;
        }
    }
  }

  /// 插入 LLM/Simple 类型的模型结果（共用逻辑）
  Future<void> _insertModelResult(
    ModelConfig result, {
    String? selectedConfigId,
  }) async {
    final currentEntry = _entry;
    if (currentEntry == null) {
      _showSaveFailure();
      return;
    }
    if (_isExistingConfig) {
      final configIndex = selectedConfigId == null
          ? -1
          : currentEntry.configs.indexWhere(
              (config) => config.id == selectedConfigId,
            );
      if (configIndex < 0) {
        _showSaveFailure();
        return;
      }
      var configs = currentEntry.configs.map((c) => c.copy()).toList();
      configs[configIndex].models = [...configs[configIndex].models, result];
      final updated = _entryWithConfigs(currentEntry, configs);
      if (!await _saveModelUpdate(updated)) return;
    } else {
      _pendingModels.insert(0, result);
    }
    if (mounted) setState(() {});
  }

  Future<void> _editModel(int modelIndex) async {
    final entry = _entry;
    if (entry == null) return;
    final editingConfigId = _isExistingConfig ? _config?.id : null;

    final style =
        ProviderTypeRegistry.get(entry.type)?.modelConfigStyle ??
        ModelConfigStyle.tts;

    switch (style) {
      case ModelConfigStyle.llm:
        {
          if (_isExistingConfig) {
            final config = _config;
            if (config == null ||
                modelIndex < 0 ||
                modelIndex >= config.models.length) {
              return;
            }

            final result = await Navigator.push<ModelConfig>(
              context,
              MaterialPageRoute(
                builder: (_) => LlmModelConfigPage(
                  model: config.models[modelIndex].copy(),
                  provider: config,
                ),
              ),
            );
            if (result != null && mounted) {
              await _updateModelInConfig(
                modelIndex,
                result,
                configId: editingConfigId,
              );
            }
          } else {
            if (modelIndex < 0 || modelIndex >= _pendingModels.length) return;
            final result = await Navigator.push<ModelConfig>(
              context,
              MaterialPageRoute(
                builder: (_) => LlmModelConfigPage(
                  model: _pendingModels[modelIndex].copy(),
                  provider: _config,
                ),
              ),
            );
            if (result != null && mounted) {
              _pendingModels[modelIndex] = result;
              if (mounted) setState(() {});
            }
          }
          break;
        }
      case ModelConfigStyle.asr:
        {
          if (_isExistingConfig) {
            final config = _config;
            if (config == null ||
                modelIndex < 0 ||
                modelIndex >= config.models.length) {
              return;
            }

            final result = await Navigator.push<ModelConfig>(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    AsrModelConfigPage(model: config.models[modelIndex].copy()),
              ),
            );
            if (result != null && mounted) {
              await _updateModelInConfig(
                modelIndex,
                result,
                configId: editingConfigId,
              );
            }
          } else {
            if (modelIndex < 0 || modelIndex >= _pendingModels.length) return;
            final result = await Navigator.push<ModelConfig>(
              context,
              MaterialPageRoute(
                builder: (_) => AsrModelConfigPage(
                  model: _pendingModels[modelIndex].copy(),
                ),
              ),
            );
            if (result != null && mounted) {
              _pendingModels[modelIndex] = result;
              if (mounted) setState(() {});
            }
          }
          break;
        }
      case ModelConfigStyle.ocr:
        {
          final providerRequestSizeBudget =
              _config?.typeConfig['requestSizeBudgetBytes'];
          if (_isExistingConfig) {
            final config = _config;
            if (config == null ||
                modelIndex < 0 ||
                modelIndex >= config.models.length) {
              return;
            }

            final result = await Navigator.push<ModelConfig>(
              context,
              MaterialPageRoute(
                builder: (_) => OcrModelConfigPage(
                  model: config.models[modelIndex].copy(),
                  providerRequestSizeBudgetBytes:
                      providerRequestSizeBudget is num &&
                          providerRequestSizeBudget > 0
                      ? providerRequestSizeBudget.toInt()
                      : null,
                ),
              ),
            );
            if (result != null && mounted) {
              await _updateModelInConfig(
                modelIndex,
                result,
                configId: editingConfigId,
              );
            }
          } else {
            if (modelIndex < 0 || modelIndex >= _pendingModels.length) return;
            final result = await Navigator.push<ModelConfig>(
              context,
              MaterialPageRoute(
                builder: (_) => OcrModelConfigPage(
                  model: _pendingModels[modelIndex].copy(),
                  providerRequestSizeBudgetBytes:
                      providerRequestSizeBudget is num &&
                          providerRequestSizeBudget > 0
                      ? providerRequestSizeBudget.toInt()
                      : null,
                ),
              ),
            );
            if (result != null && mounted) {
              _pendingModels[modelIndex] = result;
              if (mounted) setState(() {});
            }
          }
          break;
        }
      case ModelConfigStyle.simple:
        {
          if (_isExistingConfig) {
            final config = _config;
            if (config == null ||
                modelIndex < 0 ||
                modelIndex >= config.models.length) {
              return;
            }

            final result = await Navigator.push<ModelConfig>(
              context,
              MaterialPageRoute(
                builder: (_) => SimpleModelConfigPage(
                  model: config.models[modelIndex].copy(),
                ),
              ),
            );
            if (result != null && mounted) {
              await _updateModelInConfig(
                modelIndex,
                result,
                configId: editingConfigId,
              );
            }
          } else {
            if (modelIndex < 0 || modelIndex >= _pendingModels.length) return;
            final result = await Navigator.push<ModelConfig>(
              context,
              MaterialPageRoute(
                builder: (_) => SimpleModelConfigPage(
                  model: _pendingModels[modelIndex].copy(),
                ),
              ),
            );
            if (result != null && mounted) {
              _pendingModels[modelIndex] = result;
              if (mounted) setState(() {});
            }
          }
          break;
        }
      case ModelConfigStyle.tts:
        {
          if (_isExistingConfig) {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ModelConfigPage(
                  entryId: widget.entryId,
                  configIndex: _configIndex,
                  modelIndex: modelIndex,
                ),
              ),
            );
            if (mounted) {
              ref.invalidate(providerEntriesProvider);
              setState(() {});
            }
          } else {
            if (modelIndex < 0 || modelIndex >= _pendingModels.length) return;
            final result = await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ModelConfigPage(
                  entryId: widget.entryId,
                  configIndex: -1,
                  modelIndex: -1,
                  initialModel: _pendingModels[modelIndex].copy(),
                ),
              ),
            );
            if (result is ModelConfig && mounted) {
              _pendingModels[modelIndex] = result;
              if (mounted) setState(() {});
            }
          }
          break;
        }
    }
  }

  /// 更新 LLM/Simple 类型在已有配置中的模型（共用逻辑）
  Future<void> _updateModelInConfig(
    int modelIndex,
    ModelConfig result, {
    required String? configId,
  }) async {
    final currentEntry = _entry;
    if (currentEntry == null || configId == null) {
      _showSaveFailure();
      return;
    }
    var configs = currentEntry.configs.map((c) => c.copy()).toList();
    final configIndex = configs.indexWhere((config) => config.id == configId);
    if (configIndex < 0) {
      _showSaveFailure();
      return;
    }
    final models = configs[configIndex].models;
    if (modelIndex < 0 || modelIndex >= models.length) {
      _showSaveFailure();
      return;
    }
    models[modelIndex] = result;
    final updated = _entryWithConfigs(currentEntry, configs);
    if (!await _saveModelUpdate(updated)) return;
    if (mounted) setState(() {});
  }

  /// 拖动排序模型：把本配置在全局顺序中的子序列替换为拖动后的新顺序，
  /// 其它供应商的模型保持原位，并写回 SharedPreferences `model_order`
  /// （与对话页面模型选择面板共享的同一份顺序）。
  Future<void> _reorderModels(int oldIndex, int newIndex) async {
    // onReorderItem 的 newIndex 已是移除后的索引，直接使用
    final config = _config;
    if (config == null) return;

    final models = _displayModels;
    if (oldIndex < 0 ||
        oldIndex >= models.length ||
        newIndex < 0 ||
        newIndex > models.length) {
      return;
    }
    final reordered = List<ModelConfig>.of(models);
    final item = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, item);

    // 计算新的全局顺序：以全部 LLM 模型的当前合并顺序为基准
    final entriesState = ref.read(providerEntriesProvider);
    final llmEntry = entriesState.entries
        .where((e) => e.type == 'llm')
        .firstOrNull;
    final allNames = <String>[];
    if (llmEntry != null) {
      for (final c in llmEntry.configs) {
        for (final m in c.models) {
          allNames.add(_modelDisplayName(m, c.providerName));
        }
      }
    }
    final currentGlobal = applySavedOrder(allNames, _savedModelOrder);
    final thisProviderSet = config.models
        .map((m) => _modelDisplayName(m, config.providerName))
        .toSet();
    final newThisOrder = reordered
        .map((m) => _modelDisplayName(m, config.providerName))
        .toList();
    final newGlobal = rebuildGlobalOrder(
      currentGlobal: currentGlobal,
      inProvider: thisProviderSet,
      newProviderOrder: newThisOrder,
    );

    final allIdentities = <String>[];
    final allModelRecords =
        <({ModelConfig model, ProviderConfigItem config})>[];
    if (llmEntry != null) {
      for (final c in llmEntry.configs) {
        for (final m in c.models) {
          allModelRecords.add((model: m, config: c));
          allIdentities.add(_modelIdentity(m, c.id));
        }
      }
    }
    final currentGlobalIdentities = <String>[];
    final savedIdentities = _savedModelIdentityOrder;
    if (savedIdentities != null && savedIdentities.isNotEmpty) {
      currentGlobalIdentities.addAll(
        orderProviderModelsByIdentity(
          models: allModelRecords,
          savedIdentities: savedIdentities,
          configId: (record) => record.config.id,
          providerName: (record) => record.config.providerName,
          modelId: (record) => record.model.modelId,
          legacyAliases: _savedModelIdentityAliases,
        ).map((record) => _modelIdentity(record.model, record.config.id)),
      );
    } else {
      final remainingNames = List<String>.of(allNames);
      final remainingIdentities = List<String>.of(allIdentities);
      for (final name in currentGlobal) {
        final index = remainingNames.indexOf(name);
        if (index >= 0) {
          currentGlobalIdentities.add(remainingIdentities.removeAt(index));
          remainingNames.removeAt(index);
        }
      }
      currentGlobalIdentities.addAll(remainingIdentities);
    }
    final thisProviderIdentities = config.models
        .map((m) => _modelIdentity(m, config.id))
        .toSet();
    final newProviderIdentityOrder = reordered
        .map((m) => _modelIdentity(m, config.id))
        .toList();
    final newGlobalIdentities = rebuildGlobalOrder(
      currentGlobal: currentGlobalIdentities,
      inProvider: thisProviderIdentities,
      newProviderOrder: newProviderIdentityOrder,
    );

    setState(() {
      _savedModelOrder = newGlobal;
      _savedModelIdentityOrder = newGlobalIdentities;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('model_order', newGlobal);
      await prefs.setStringList('model_order_identities', newGlobalIdentities);
    } catch (e) {
      debugPrint('Failed to persist model_order: $e');
    }
  }

  Future<void> _deleteModel(int modelIndex) async {
    final entry = _entry;
    if (entry == null) {
      _showSaveFailure();
      return;
    }
    final configId = _isExistingConfig ? _config?.id : null;
    if (_isExistingConfig && configId == null) {
      _showSaveFailure();
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.providerDeleteModel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(AppLocalizations.of(context)!.providerDeleteModelConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.batchDlgCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerDelete,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final currentEntry = _entry;
    if (currentEntry == null) {
      _showSaveFailure();
      return;
    }

    if (!_isExistingConfig) {
      if (modelIndex < 0 || modelIndex >= _pendingModels.length) return;
      _pendingModels.removeAt(modelIndex);
      if (mounted) setState(() {});
      return;
    }

    final configs = currentEntry.configs.map((c) => c.copy()).toList();
    final currentConfigIndex = configs.indexWhere(
      (config) => config.id == configId,
    );
    if (currentConfigIndex < 0) {
      _showSaveFailure();
      return;
    }
    final models = configs[currentConfigIndex].models;
    if (modelIndex < 0 || modelIndex >= models.length) {
      _showSaveFailure();
      return;
    }
    models.removeAt(modelIndex);

    final updated = _entryWithConfigs(currentEntry, configs);
    if (!await _saveModelUpdate(updated)) return;
    if (!mounted) return;
    setState(() {});
  }

  // ----------------------------------------------------------------
  // Build
  // ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final entryName = _entry?.name ?? '';
    final title = _isExistingConfig
        ? (_providerNameController.text.isNotEmpty
              ? _providerNameController.text
              : AppLocalizations.of(context)!.providerEditConfig)
        : AppLocalizations.of(context)!.providerCreateNamedConfig(entryName);

    final models = _displayModels;
    final reorderable = _enableModelReorder;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ==========================================================
          // 供应商卡片（参照选择对话页面的顶部card样式）
          // ==========================================================
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.primaryContainer, width: 0.5),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.dns, color: Colors.teal, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _providerNameController.text.isNotEmpty
                            ? _providerNameController.text
                            : AppLocalizations.of(context)!.providerUnnamed,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                      if (_hostController.text.isNotEmpty)
                        ConstrainedText(
                          _hostController.text,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.tune, size: 20),
                  tooltip: AppLocalizations.of(context)!.providerEditSettings,
                  onPressed: () => _openSettingsPanel(),
                ),
              ],
            ),
          ),

          // ==========================================================
          // 模型列表
          // ==========================================================
          _buildSectionHeader(AppLocalizations.of(context)!.providerModelList),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: ConstrainedText(
                AppLocalizations.of(context)!.builtInPromptAdd,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: _addModel,
            ),
          ),
          const SizedBox(height: 8),
          if (models.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  AppLocalizations.of(context)!.providerNoModels,
                  style: TextStyle(color: Colors.grey),
                ),
              ),
            )
          else if (reorderable)
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: models.length,
              onReorderItem: _reorderModels,
              proxyDecorator: (child, index, animation) => Material(
                elevation: 2,
                borderRadius: BorderRadius.circular(8),
                child: child,
              ),
              itemBuilder: (context, i) => _buildModelTile(i),
            )
          else
            ...List.generate(models.length, (i) => _buildModelTile(i)),

          const SizedBox(height: 16),
        ],
      ),
    );
  }

  /// 构建单个模型条目。显示顺序与存储顺序可能不同（LLM 拖动排序后），
  /// 编辑/删除时必须使用存储索引而不是显示索引。
  Widget _buildModelTile(int displayIndex) {
    final displayModels = _displayModels;
    final model = displayModels[displayIndex];
    final config = _config;
    final storageIndex = config != null
        ? config.models.indexOf(model)
        : displayIndex;
    final reorderable = _enableModelReorder;
    final l10n = AppLocalizations.of(context)!;
    final title = model.name.isNotEmpty ? model.name : l10n.providerUnnamed;
    final subtitle = l10n.providerModelId(model.modelId);

    return ListTile(
      key: reorderable
          ? ValueKey('model_${widget.entryId}_${_configIndex}_$displayIndex')
          : null,
      leading: reorderable
          ? ReorderableDragStartListener(
              index: displayIndex,
              child: Icon(Icons.drag_handle, color: Colors.grey),
            )
          : const Icon(Icons.smart_toy),
      title: Tooltip(
        message: title,
        child: ConstrainedText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      subtitle: Tooltip(
        message: subtitle,
        child: ConstrainedText(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: () => _deleteModel(storageIndex),
            tooltip: AppLocalizations.of(context)!.providerDeleteModel,
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
      contentPadding: EdgeInsets.zero,
      onTap: () => _editModel(storageIndex),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
