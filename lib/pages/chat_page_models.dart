part of 'chat_page.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatPageModelsExt on _ChatPageState {
  void _updateModelSelectionState({
    required String? pendingConversationId,
    required String? unresolvedConversationId,
  }) {
    if (_modelSelectionCheckPendingConversationId == pendingConversationId &&
        _unresolvedModelSelectionConversationId == unresolvedConversationId) {
      return;
    }
    if (_savedModelNoticePending &&
        _savedModelNoticeConversationId != pendingConversationId &&
        _savedModelNoticeConversationId != unresolvedConversationId) {
      final route = _savedModelNoticeRoute;
      _savedModelNoticeRoute = null;
      _savedModelNoticeConversationId = null;
      _savedModelNoticePending = false;
      if (route?.navigator != null) {
        route!.navigator!.removeRoute(route);
      }
    }
    _modelSelectionCheckPendingConversationId = pendingConversationId;
    _unresolvedModelSelectionConversationId = unresolvedConversationId;
    if (mounted) setState(() {});
  }

  void _showSavedModelReselectionNotice(String conversationId) {
    if (_savedModelNoticePending ||
        _unresolvedModelSelectionConversationId != conversationId ||
        ref.read(activeConversationIdProvider) != conversationId ||
        !ref.read(providerEntriesProvider).isLoaded) {
      return;
    }
    _savedModelNoticePending = true;
    _savedModelNoticeConversationId = conversationId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_savedModelNoticeConversationId != conversationId) return;
      if (!mounted) {
        _savedModelNoticePending = false;
        _savedModelNoticeConversationId = null;
        return;
      }
      if (_unresolvedModelSelectionConversationId != conversationId ||
          ref.read(activeConversationIdProvider) != conversationId ||
          !ref.read(providerEntriesProvider).isLoaded) {
        _savedModelNoticePending = false;
        _savedModelNoticeConversationId = null;
        return;
      }
      final route = DialogRoute<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          content: Text(AppLocalizations.of(context)!.reselectModel),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(MaterialLocalizations.of(dialogContext).okButtonLabel),
            ),
          ],
        ),
      );
      _savedModelNoticeRoute = route;
      unawaited(
        Navigator.of(context, rootNavigator: true).push(route).whenComplete(
          () {
            if (identical(_savedModelNoticeRoute, route)) {
              _savedModelNoticeRoute = null;
              _savedModelNoticeConversationId = null;
              _savedModelNoticePending = false;
            }
          },
        ),
      );
    });
  }

  void _configureAdapter() {
    final entriesState = ref.read(providerEntriesProvider);
    _adapter.configure(entriesState);
    _recalculateSelectedModelIndex();
    // configure 把适配器重置到第一个模型；立即按当前对话的记录/助手
    // 默认/列表第一个恢复真实选择，避免供应商配置变更时模型跳变。
    _restoreActiveConversationModel();
    if (mounted) setState(() {});
  }

  /// Recalculates [_selectedModelIndex] based on the adapter's currently
  /// selected model, mapped through the display order (saved drag-sort).
  void _recalculateSelectedModelIndex() {
    final entriesState = ref.read(providerEntriesProvider);
    final models = _orderedAvailableModels(entriesState);
    final idx = models.indexWhere(
      (m) =>
          m.configIndex == _adapter.currentConfigIndex &&
          m.modelIndex == _adapter.currentModelIndex,
    );
    _selectedModelIndex = idx >= 0 ? idx : 0;
  }

  void _navigateToProviderConfig() {
    final entriesState = ref.read(providerEntriesProvider);
    final llmEntry =
        entriesState.entries.where((e) => e.type == 'llm').firstOrNull;
    if (llmEntry != null) {
      Navigator.of(context, rootNavigator: true)
          .push(
        MaterialPageRoute(
          builder: (_) => ProviderConfigPage(entryId: llmEntry.id),
        ),
      )
          .then((_) async {
        if (!mounted) return;
        // 供应商页面的模型列表可能与这里共享拖动排序（model_order），
        // 返回时必须先重新加载保存的顺序，再按新顺序重算选中索引。
        try {
          final prefs = await SharedPreferences.getInstance();
          if (!mounted) return;
          final savedIdentityOrder = prefs.getStringList(
            'model_order_identities',
          );
          final savedOrder = prefs.getStringList('model_order');
          setState(() {
            _savedModelOrder = savedOrder;
            _savedModelIdentityOrder = savedIdentityOrder;
          });
        } catch (e) {
          debugPrint('_navigateToProviderConfig reload order failed: $e');
        }
        if (mounted) _configureAdapter();
      });
    }
  }

  /// Returns the list of model display names for the attachment panel,
  /// ordered according to the user's saved drag-sort order if available.
  List<String> _getModelNames() {
    final entriesState = ref.read(providerEntriesProvider);
    return _orderedAvailableModels(entriesState)
        .map((model) => model.displayName)
        .toList();
  }

  List<String> _getModelIdentities() =>
      _orderedAvailableModels(ref.read(providerEntriesProvider))
          .map(_modelSettingsKey)
          .toList();

  /// Applies the legacy name-based order while retaining every model entry.
  /// The display name is not unique, so each saved occurrence consumes only
  /// one matching model and duplicate labels keep their configured order.
  List<AvailableModel> _orderedAvailableModels(
    ProviderEntriesState entriesState, {
    List<String>? identityOrder,
  }) {
    final remaining = _adapter.availableModels(entriesState).toList();
    final savedIdentities = identityOrder ?? _savedModelIdentityOrder;
    if (savedIdentities != null && savedIdentities.isNotEmpty) {
      final legacyNamesByConfig = legacyProviderNamesByConfig(savedIdentities);
      final hasSavedIdentity = remaining.any((model) {
        return savedIdentities.any(
          (identity) => providerModelIdentityMatchesInModels(
            savedIdentity: identity,
            model: model,
            models: remaining,
            configId: (candidate) => candidate.providerConfigId,
            providerName: (candidate) => candidate.providerName,
            modelId: (candidate) => candidate.modelId,
            legacyNamesByConfig: legacyNamesByConfig,
          ),
        );
      });
      if (hasSavedIdentity) {
        return orderProviderModelsByIdentity(
          models: remaining,
          savedIdentities: savedIdentities,
          configId: (model) => model.providerConfigId,
          providerName: (model) => model.providerName,
          modelId: (model) => model.modelId,
        );
      }
    }

    final savedOrder = _savedModelOrder;
    if (savedOrder == null || savedOrder.isEmpty) return remaining;

    final ordered = <AvailableModel>[];
    for (final name in savedOrder) {
      final index = remaining.indexWhere((model) => model.displayName == name);
      if (index >= 0) ordered.add(remaining.removeAt(index));
    }
    ordered.addAll(remaining);
    return ordered;
  }

  /// Called when model is selected from the attachment panel.
  /// Uses the display-ordered model entry at [idx], preserving identity when
  /// labels repeat. Saves current settings and restores the selected model's.
  void _onModelSelected(int idx) {
    final entriesState = ref.read(providerEntriesProvider);
    final models = _orderedAvailableModels(entriesState);
    if (idx < 0 || idx >= models.length) return;

    // Capture the old model before setState changes _selectedModelIndex.
    final oldModel = _getCurrentAvailableModel();

    // Save current model's settings before switching, using captured identity.
    SharedPreferences.getInstance().then((prefs) {
      try {
        if (oldModel != null) {
          final allSettings = _loadPerModelSettingsMap(prefs);
          allSettings[_modelSettingsKey(oldModel)] = {
            'reasoningEnabled': ref.read(reasoningEnabledProvider),
            'reasoningEffortEnabled': ref.read(reasoningEffortEnabledProvider),
            'reasoningEffort': ref.read(reasoningEffortProvider),
            'reasoningParamValues': ref.read(reasoningParamValuesProvider),
            'customParamValues': ref.read(customParamValuesProvider),
          };
          prefs.setString('per_model_chat_settings', jsonEncode(allSettings));
        }
      } catch (e) {
        debugPrint('_onModelSelectionChanged save settings failed: $e');
      }
    });

    final model = models[idx];
    final selectedName = model.displayName;
    _adapter.selectModel(entriesState, model.configIndex, model.modelIndex);
    final activeConversationId = ref.read(activeConversationIdProvider);
    if (activeConversationId != null &&
        (_unresolvedModelSelectionConversationId == activeConversationId ||
            _modelSelectionCheckPendingConversationId == activeConversationId)) {
      // An explicit user choice resolves both an unavailable saved reference
      // and a deferred assistant/provider lookup. Persisting it below ensures
      // any late restoration pass observes this choice instead of replacing it
      // with a delayed assistant default.
      _updateModelSelectionState(
        pendingConversationId: null,
        unresolvedConversationId: null,
      );
    }
    setState(() {
      _selectedModelIndex = idx;
      _resetNextRequestAccount();
    });
    // Persist the choice for THIS conversation so the user's switch survives
    // re-entry, without affecting other conversations. 同时记录绝对身份
    // （模型ID + 供应商名）：显示名重命名后该记录仍能解析回同一模型。
    final convId = ref.read(activeConversationIdProvider);
    if (convId != null) {
      ref.read(conversationsProvider.notifier).updateLastUsedModel(
            convId,
            selectedName,
            modelId: model.modelId,
            providerName: model.providerName,
            providerConfigId: model.providerConfigId,
          );
    }
    // 不再写全局 selected_model_index（"上次使用"规则已移除）：无记录的
    // 对话回退到助手默认 / 列表第一个，而不是继承其它对话的旧选择。
    SharedPreferences.getInstance().then((prefs) {
      try {
        // Restore the new model's per-model settings
        _restorePerModelSettings(prefs, idx);
      } catch (e) {
        debugPrint('_onModelSelectionChanged save index failed: $e');
      }
    });
  }

  Future<void> _chooseAccountOverride() async {
    final conversationId = ref.read(activeConversationIdProvider);
    final entriesState = ref.read(providerEntriesProvider);
    final selectedModelIdentity =
        _adapter.routedModelIdentityForAssistant(null, entriesState);
    if (selectedModelIdentity == null) return;
    final accounts = await _adapter.routedAccountChoicesForSelectedModel();
    if (!mounted ||
        accounts.isEmpty ||
        ref.read(activeConversationIdProvider) != conversationId ||
        _effectiveRoutedModelIdentity() != selectedModelIdentity) {
      return;
    }
    final currentAccountId =
        _nextRequestAccountConversationId == conversationId &&
                _nextRequestAccountModelIdentity == selectedModelIdentity
            ? _nextRequestAccountId
            : null;
    final selectedAccountId = await showDialog<String>(
      context: context,
      builder: (_) => ChatAccountOverrideDialog(
        accounts: [
          for (final account in accounts)
            ChatAccountOverrideChoice(
              id: account.id,
              name: account.displayName,
              connectorType: account.connectorType,
            ),
        ],
        selectedAccountId: currentAccountId,
      ),
    );
    if (selectedAccountId == null ||
        !mounted ||
        ref.read(activeConversationIdProvider) != conversationId ||
        _effectiveRoutedModelIdentity() != selectedModelIdentity) {
      return;
    }
    final selectedAccount = accounts
        .where((account) => account.id == selectedAccountId)
        .firstOrNull;
    setState(() {
      _nextRequestAccountId = selectedAccount?.id;
      _nextRequestAccountName = selectedAccount?.displayName;
      _nextRequestAccountConversationId =
          selectedAccount == null ? null : conversationId;
      _nextRequestAccountModelIdentity =
          selectedAccount == null ? null : selectedModelIdentity;
    });
  }

  (String, String, String)? _effectiveRoutedModelIdentity() {
    final entriesState = ref.read(providerEntriesProvider);
    return _adapter.routedModelIdentityForAssistant(
      null,
      entriesState,
    );
  }

  void _onModelIdentitySelected(String identity) {
    final index = _getModelIdentities().indexOf(identity);
    if (index >= 0) _onModelSelected(index);
  }

  /// Called when models are reordered by drag-and-drop in the model panel.
  void _onModelsReordered(List<String> reordered) {
    setState(() {
      _savedModelOrder = reordered;
      // Keep the visible selection attached to the adapter's model identity,
      // not to its old display-order index. Config/model indexes distinguish
      // entries even when their display names are duplicated.
      _recalculateSelectedModelIndex();
    });
    SharedPreferences.getInstance().then((prefs) {
      try {
        prefs.setStringList('model_order', reordered);
      } catch (e) {
        debugPrint('_onModelsReordered failed: $e');
      }
    });
  }

  void _onModelIdentitiesReordered(List<String> reorderedIdentities) {
    setState(() {
      _savedModelIdentityOrder = reorderedIdentities;
      _recalculateSelectedModelIndex();
    });
    SharedPreferences.getInstance().then((prefs) {
      try {
        prefs.setStringList('model_order_identities', reorderedIdentities);
      } catch (e) {
        debugPrint('_onModelIdentitiesReordered failed: $e');
      }
    });
  }

  /// Restores the model selection for a conversation by its stored
  /// reference: absolute identity (modelId + providerName) first, display
  /// name as fallback (from [Conversation.lastUsedModelName] and friends).
  void _selectModelByName(
    String modelName, {
    String? modelId,
    String? providerName,
    String? providerConfigId,
  }) {
    final entriesState = ref.read(providerEntriesProvider);
    final models = _adapter.availableModels(entriesState);
    final resolved = resolveModelRef(
      models: models,
      modelId: modelId,
      providerName: providerName,
      providerConfigId: providerConfigId,
      displayName: modelName,
    );
    if (resolved == null) return;
    final displayIdx = _orderedAvailableModels(entriesState).indexWhere(
      (model) =>
          model.configIndex == resolved.configIndex &&
          model.modelIndex == resolved.modelIndex,
    );
    if (displayIdx < 0) return;

    final model = resolved;
    final previousIdentity = _effectiveRoutedModelIdentity();
    _adapter.selectModel(entriesState, model.configIndex, model.modelIndex);
    setState(() {
      _selectedModelIndex = displayIdx;
      if (_effectiveRoutedModelIdentity() != previousIdentity) {
        _resetNextRequestAccount();
      }
    });
    // Restore per-model settings for this model
    SharedPreferences.getInstance().then((prefs) {
      try {
        _restorePerModelSettings(prefs, displayIdx);
      } catch (e) {
        debugPrint('_selectModelByName restore settings failed: $e');
      }
    });
  }

  /// 选择列表中的第一个模型（显示顺序，尊重拖动排序）。
  /// 无任何记录可恢复时的兜底：助手默认缺失 → 列表第一个。
  void _selectFirstDisplayModel() {
    final models = _orderedAvailableModels(ref.read(providerEntriesProvider));
    if (models.isEmpty) return;
    final first = models.first;
    _selectModelByName(
      first.displayName,
      modelId: first.modelId,
      providerName: first.providerName,
      providerConfigId: first.providerConfigId,
    );
  }

  AvailableModel? _getCurrentAvailableModel() {
    final models = _orderedAvailableModels(ref.read(providerEntriesProvider));
    if (_selectedModelIndex >= 0 && _selectedModelIndex < models.length) {
      return models[_selectedModelIndex];
    }
    return null;
  }

  /// Stable per-model settings key, with display names retained as a legacy
  /// fallback when reading settings saved by older versions.
  String _modelSettingsKey(AvailableModel model) =>
      providerModelIdentity(model.providerConfigId, model.modelId);

  void _writeCurrentModelSettings(
    Map<String, dynamic> allSettings,
    AvailableModel model,
  ) {
    allSettings[_modelSettingsKey(model)] = {
      'reasoningEnabled': ref.read(reasoningEnabledProvider),
      'reasoningEffortEnabled': ref.read(reasoningEffortEnabledProvider),
      'reasoningEffort': ref.read(reasoningEffortProvider),
      'reasoningParamValues': ref.read(reasoningParamValuesProvider),
      'customParamValues': ref.read(customParamValuesProvider),
    };
  }

  /// Saves the current reasoning/reasoning-effort/reasoning-param settings
  /// to SharedPreferences, keyed by the current model's stable identity.
  void _saveCurrentModelSettings(SharedPreferences prefs) {
    try {
      final model = _getCurrentAvailableModel();
      if (model == null) return;

      // Load existing per-model settings map
      final allSettings = _loadPerModelSettingsMap(prefs);
      _writeCurrentModelSettings(allSettings, model);
      prefs.setString('per_model_chat_settings', jsonEncode(allSettings));
    } catch (e) {
      debugPrint('_saveCurrentModelSettings failed: $e');
    }
  }

  /// Restores the saved model selection (adapter state + per-model settings)
  /// from SharedPreferences. Also restores drag-sort order.
  ///
  /// This is used both on initial page load and after [_configureAdapter]
  /// resets the adapter state (e.g. when [providerEntriesProvider] changes),
  /// ensuring the adapter and UI stay in sync with the persisted selection.
  ///
  /// 恢复优先级（用户规则，不再有全局"上次使用"索引）：
  /// 1. 对话自身的模型记录（用户在对话内的显式选择，或创建时播种的
  ///    助手默认模型）——按绝对身份（模型ID + 供应商名）解析，显示名
  ///    重命名后仍可解析；旧数据只有显示名时按显示名匹配。
  /// 2. 对话所属助手的默认模型（对话无记录时实时解析）。
  /// 3. 列表第一个模型（显示顺序，尊重拖动排序）。
  void _restoreSavedModelSelection(SharedPreferences prefs) {
    // Restore saved model order (drag-sort persistence) first,
    // so model names resolve correctly.
    final savedOrder = prefs.getStringList('model_order');
    final savedIdentityOrder = prefs.getStringList('model_order_identities');
    final savedIdentityAliases =
        prefs.getStringList(providerModelIdentityAliasesPreferenceKey) ??
            const <String>[];
    final aliasIdentities = providerModelIdentityAliases([
      ...savedIdentityAliases,
      ...?savedIdentityOrder,
    ]);
    if (jsonEncode(aliasIdentities) != jsonEncode(savedIdentityAliases)) {
      prefs.setStringList(
        providerModelIdentityAliasesPreferenceKey,
        aliasIdentities,
      );
    }
    final entriesState = ref.read(providerEntriesProvider);
    final availableModels = _adapter.availableModels(entriesState);
    List<String>? normalizedIdentityOrder = savedIdentityOrder;
    if (savedIdentityOrder != null && savedIdentityOrder.isNotEmpty) {
      final legacyNamesByConfig = legacyProviderNamesByConfig(
        [...savedIdentityAliases, ...savedIdentityOrder],
      );
      final hasMatchingIdentity = availableModels.any((model) {
        return savedIdentityOrder.any(
          (identity) => providerModelIdentityMatchesInModels(
            savedIdentity: identity,
            model: model,
            models: availableModels,
            configId: (candidate) => candidate.providerConfigId,
            providerName: (candidate) => candidate.providerName,
            modelId: (candidate) => candidate.modelId,
            legacyNamesByConfig: legacyNamesByConfig,
          ),
        );
      });
      if (hasMatchingIdentity) {
        normalizedIdentityOrder = normalizeProviderModelIdentityOrder(
          models: availableModels,
          savedIdentities: savedIdentityOrder,
          configId: (model) => model.providerConfigId,
          providerName: (model) => model.providerName,
          modelId: (model) => model.modelId,
        );
        if (jsonEncode(normalizedIdentityOrder) !=
            jsonEncode(savedIdentityOrder)) {
          prefs.setStringList(
            'model_order_identities',
            normalizedIdentityOrder,
          );
        }
      }
    }
    if ((savedOrder?.isNotEmpty ?? false) ||
        (normalizedIdentityOrder?.isNotEmpty ?? false)) {
      setState(() {
        _savedModelOrder = savedOrder;
        _savedModelIdentityOrder = normalizedIdentityOrder;
      });
    }

    _restoreActiveConversationModel();
  }

  /// 为当前活跃对话应用模型选择（不依赖 prefs，供多条恢复路径复用）：
  /// 对话记录 → 助手默认 → 列表第一个。
  void _restoreActiveConversationModel() {
    final entriesState = ref.read(providerEntriesProvider);
    final convId = ref.read(activeConversationIdProvider);
    if (convId != null && !entriesState.isLoaded) {
      _updateModelSelectionState(
        pendingConversationId: convId,
        unresolvedConversationId: null,
      );
      return;
    }
    final models = _adapter.availableModels(entriesState);
    final conv = convId != null
        ? ref
            .read(conversationsProvider)
            .where((c) => c.id == convId)
            .firstOrNull
        : null;

    // 1. Per-conversation model record (user choice or seeded assistant
    // default) — absolute identity first, display name as legacy fallback.
    final perConversationModel = perConversationModelRestore(
      lastUsedModelName: conv?.lastUsedModelName,
      lastUsedModelId: conv?.lastUsedModelId,
      lastUsedProviderName: conv?.lastUsedProviderName,
      lastUsedProviderConfigId: conv?.lastUsedProviderConfigId,
      availableModels: models,
    );
    if (perConversationModel.displayName != null) {
      _updateModelSelectionState(
        pendingConversationId: null,
        unresolvedConversationId: null,
      );
      _selectModelByName(
        perConversationModel.displayName!,
        modelId: conv?.lastUsedModelId,
        providerName: conv?.lastUsedProviderName,
        providerConfigId: conv?.lastUsedProviderConfigId,
      );
      return;
    }
    if (perConversationModel.hasSavedReference) {
      _updateModelSelectionState(
        pendingConversationId: null,
        unresolvedConversationId: conv!.id,
      );
      _showSavedModelReselectionNotice(conv.id);
      return;
    }

    // 2. Assistant default model — conversation has no own record, so the
    // assistant's CURRENT default applies (rule: 没有专门设置 → 助手默认).
    if (conv?.assistantId != null) {
      final assistantLoad = ref.read(assistantInitialLoadProvider);
      if (!assistantLoad.hasValue) {
        _updateModelSelectionState(
          pendingConversationId: conv!.id,
          unresolvedConversationId: null,
        );
        return;
      }
      final assistant = ref
          .read(assistantProvider)
          .where((a) => a.id == conv!.assistantId)
          .firstOrNull;
      if (assistant != null) {
        final assistantDefault = perConversationModelRestore(
          lastUsedModelName: assistant.defaultModelName,
          lastUsedModelId: assistant.defaultModelId,
          lastUsedProviderName: assistant.defaultProviderName,
          availableModels: models,
        );
        if (assistantDefault.displayName != null) {
          _updateModelSelectionState(
            pendingConversationId: null,
            unresolvedConversationId: null,
          );
          _selectModelByName(
            assistantDefault.displayName!,
            modelId: assistant.defaultModelId,
            providerName: assistant.defaultProviderName,
          );
          return;
        }
        if (assistantDefault.hasSavedReference) {
          _updateModelSelectionState(
            pendingConversationId: null,
            unresolvedConversationId: conv!.id,
          );
          _showSavedModelReselectionNotice(conv!.id);
          return;
        }
      }
    }

    // 3. First model in the display list (rule: 助手没有设置 → 列表第一个).
    _updateModelSelectionState(
      pendingConversationId: null,
      unresolvedConversationId: null,
    );
    _selectFirstDisplayModel();
  }

  /// Restores the reasoning/reasoning-effort/reasoning-param settings
  /// for the model at the given display [index].
  void _restorePerModelSettings(SharedPreferences prefs, int index) {
    final models = _orderedAvailableModels(ref.read(providerEntriesProvider));
    if (index < 0 || index >= models.length) return;
    final model = models[index];
    final modelName = model.displayName;

    final allSettings = _loadPerModelSettingsMap(prefs);
    final modelSettings =
        allSettings[_modelSettingsKey(model)] ?? allSettings[model.displayName];
    if (modelSettings
        case {
          'reasoningEnabled': bool re,
          'reasoningEffort': String refEff,
          'reasoningParamValues': Map<String, dynamic> rpv,
        }) {
      ref.read(reasoningEnabledProvider.notifier).state = re;
      // Restore reasoning effort enabled state (with default false)
      final bool ree =
          modelSettings['reasoningEffortEnabled'] as bool? ?? false;
      ref.read(reasoningEffortEnabledProvider.notifier).state = ree;
      // Validate reasoningEffort against known values
      const validEfforts = {'low', 'medium', 'high'};
      ref.read(reasoningEffortProvider.notifier).state =
          validEfforts.contains(refEff) ? refEff : 'medium';
      // Cast from Map<String, dynamic> (jsonDecode result) to Map<String, String>
      ref.read(reasoningParamValuesProvider.notifier).state = rpv.map(
        (k, v) => MapEntry(k, v.toString()),
      );
    } else {
      // No saved settings for this model — activate configured defaults so
      // the composer reflects the parameters that the request sends by default.
      final reasoningParams = _adapter.reasoningParams;
      final reasoningValues = <String, String>{};
      for (final param in reasoningParams) {
        if (!param.enabled || param.isReasoningToggle || !param.isUsable) {
          continue;
        }
        if (param.options.isNotEmpty) {
          reasoningValues[param.paramName] = param.options.first;
        } else if (param.type == 'boolean') {
          reasoningValues[param.paramName] = 'true';
        }
      }
      final effortParam = findEffortParam(reasoningParams);
      final effortEnabled =
          effortParam != null && effortParam.enabled && effortParam.isUsable;
      final reasoningToggle = reasoningParams
          .where((param) => param.isReasoningToggle && param.isFilledToggle)
          .firstOrNull;
      ref.read(reasoningEnabledProvider.notifier).state =
          reasoningToggle?.enabled ?? reasoningValues.isNotEmpty;
      ref.read(reasoningEffortEnabledProvider.notifier).state = effortEnabled;
      ref.read(reasoningEffortProvider.notifier).state = effortParam != null &&
              (reasoningValues[effortParam.paramName]?.isNotEmpty ?? false)
          ? reasoningValues[effortParam.paramName]!
          : 'medium';
      ref.read(reasoningParamValuesProvider.notifier).state = reasoningValues;
    }
    final savedCustomValues =
        modelSettings is Map ? modelSettings['customParamValues'] : null;
    ref.read(customParamValuesProvider.notifier).state = savedCustomValues
            is Map
        ? savedCustomValues.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          )
        : _adapter.customParams.fold<Map<String, String>>(<String, String>{}, (
            values,
            param,
          ) {
            final name = param.paramName;
            if (name.trim().isEmpty) return values;
            final value = param.type == 'json'
                ? param.defaultValue
                : param.options.isNotEmpty
                    ? param.options.first
                    : param.optionOrder.isEmpty &&
                            param.defaultValue.trim().isNotEmpty
                        ? param.defaultValue
                        : param.type == 'boolean'
                            ? 'true'
                            : '';
            if (value.isNotEmpty) values[name] = value;
            return values;
          });

    // Heal sessions where the effort toggle is on but no effort value was
    // ever written to the map (the panel previously only saved explicitly
    // tapped options). Without this, the reasoning chip keeps showing "推理"
    // after restart even though the effort section looks configured.
    // Symmetrically, a leftover effort value with the toggle off is pruned
    // so the request stops sending it.
    // NOTE: custom params are deliberately NOT auto-healed here — writing
    // defaults for them would silently start sending params the user never
    // engaged; the custom params panel writes values on switch interaction.
    // The heal looks up the effort param from the adapter's CURRENT model;
    // skip it when the adapter is not configured for the restored model
    // (its cached reasoning params would belong to a different model).
    final adapterModels = _adapter.availableModels(
      ref.read(providerEntriesProvider),
    );
    final adapterMatchesRestoredModel = adapterModels.any(
      (m) =>
          m.configIndex == _adapter.currentConfigIndex &&
          m.modelIndex == _adapter.currentModelIndex &&
          m.displayName == modelName,
    );
    final restoredValues = ref.read(reasoningParamValuesProvider);
    final normalized = adapterMatchesRestoredModel
        ? ensureEffortValue(
            _adapter.reasoningParams,
            restoredValues,
            effortEnabled: ref.read(reasoningEffortEnabledProvider),
          )
        : restoredValues;
    if (normalized != restoredValues) {
      ref.read(reasoningParamValuesProvider.notifier).state = normalized;
    }
    // 模型当前没有可用推理参数（开关未填满 / 无选项值 / 非布尔）时，
    // 残留的开启标记一并清除：否则每次重启都会重新持久化陈旧状态，
    // 且配置恢复选项后会「悄悄」重新生效（与面板灰色不可用一致）。
    // 以适配器当前模型为准（与 ensureEffortValue 相同的守卫条件）。
    if (adapterMatchesRestoredModel) {
      final currentParams = _adapter.reasoningParams;
      if (!currentParams.any((p) => p.isUsable) &&
          ref.read(reasoningEnabledProvider)) {
        ref.read(reasoningEnabledProvider.notifier).state = false;
      }
      final currentEffort = findEffortParam(currentParams);
      if (currentEffort != null &&
          !currentEffort.isUsable &&
          ref.read(reasoningEffortEnabledProvider)) {
        ref.read(reasoningEffortEnabledProvider.notifier).state = false;
      }
    }
  }

  /// Loads the per-model settings map from SharedPreferences.
  Map<String, dynamic> _loadPerModelSettingsMap(SharedPreferences prefs) {
    final json = prefs.getString('per_model_chat_settings');
    Map<String, dynamic> settings = {};
    if (json != null && json.isNotEmpty) {
      try {
        settings = Map<String, dynamic>.from(jsonDecode(json) as Map);
      } catch (_) {}
    }

    final models = _adapter.availableModels(ref.read(providerEntriesProvider));
    final legacyNamesByConfig = legacyProviderNamesByConfig(
      [
        ...?prefs.getStringList(providerModelIdentityAliasesPreferenceKey),
        ...?prefs.getStringList('model_order_identities'),
      ],
    );
    final migratedKeys = <String>{};
    var changed = false;
    for (final model in models) {
      final stableKey = _modelSettingsKey(model);
      if (settings.containsKey(stableKey)) continue;
      final uniqueDisplayName = models
              .where((candidate) => candidate.displayName == model.displayName)
              .length ==
          1;
      MapEntry<String, dynamic>? legacyEntry;
      for (final entry in settings.entries) {
        if (migratedKeys.contains(entry.key)) continue;
        if ((uniqueDisplayName && entry.key == model.displayName) ||
            providerModelIdentityMatchesInModels(
              savedIdentity: entry.key,
              model: model,
              models: models,
              configId: (candidate) => candidate.providerConfigId,
              providerName: (candidate) => candidate.providerName,
              modelId: (candidate) => candidate.modelId,
              legacyNamesByConfig: legacyNamesByConfig,
            )) {
          legacyEntry = entry;
          break;
        }
      }
      if (legacyEntry != null) {
        settings[stableKey] = legacyEntry.value;
        migratedKeys.add(legacyEntry.key);
        changed = true;
      }
    }
    // Remove migrated aliases so a later load cannot associate the same old
    // key with a different model that now shares its former provider name.
    if (migratedKeys.isNotEmpty) {
      for (final key in migratedKeys) {
        settings.remove(key);
      }
    }
    if (changed) {
      prefs.setString('per_model_chat_settings', jsonEncode(settings));
    }
    return settings;
  }

  /// Persists the current reasoning settings to the current model's slot.
  /// Called when reasoning toggle, effort, or param values change.
  void _persistCurrentReasoningSettings() {
    SharedPreferences.getInstance().then((prefs) {
      _saveCurrentModelSettings(prefs);
    });
  }

  /// Chat composer rendered below the chat list, in the Column flow.
  Widget _buildComposer({
    required String? activeId,
    required String currentDraftText,
    required List<Attachment> currentDraftAttachments,
  }) {
    final modelSelectionUnresolved = activeId != null &&
        (_modelSelectionCheckPendingConversationId == activeId ||
            _unresolvedModelSelectionConversationId == activeId);
    return ChatComposerWidget(
      conversationId: activeId,
      initialDraftText: currentDraftText,
      initialDraftAttachments: currentDraftAttachments,
      onSend: _onMessageSend,
      onStop: _stopStreaming,
      onPreviewAttachment: _showAttachmentPreview,
      mcpTools: _adapter.getAllToolDefinitions(),
      enabledTools: ref.watch(enabledToolNamesProvider),
      onEnabledToolsChanged: (tools) {
        ref.read(enabledToolNamesProvider.notifier).state = tools;
        _saveEnabledToolsToConversation();
      },
      modelNames: _getModelNames(),
      modelIdentities: _getModelIdentities(),
      selectedModelIndex: modelSelectionUnresolved ? -1 : _selectedModelIndex,
      onModelSelected: _onModelSelected,
      onModelIdentitySelected: _onModelIdentitySelected,
      sendBlocked: modelSelectionUnresolved,
      isSendBlocked: () {
        final currentId = ref.read(activeConversationIdProvider);
        return currentId != null &&
            (_modelSelectionCheckPendingConversationId == currentId ||
                _unresolvedModelSelectionConversationId == currentId);
      },
      onBlockedSend: () {
        final currentId = ref.read(activeConversationIdProvider);
        if (currentId != null &&
            _unresolvedModelSelectionConversationId == currentId) {
          _showSavedModelReselectionNotice(currentId);
        }
      },
      onAccountOverrideTap: !modelSelectionUnresolved &&
              _effectiveRoutedModelIdentity() != null
          ? _chooseAccountOverride
          : null,
      accountOverrideName: _nextRequestAccountName,
      onModelsReordered: _onModelsReordered,
      onModelIdentitiesReordered: _onModelIdentitiesReordered,
      reasoningParams: _adapter.reasoningParams,
      customParams: _adapter.customParams,
      editingMessageId: _editingMessageId,
      editingMessageText: _editingMessageText,
      editingMessageAttachments: _editingMessageAttachments,
      onEditSend: _handleEditSend,
      onEditCancel: _handleEditCancel,
      showEditWarningOnEntry: _showEditWarningOnEntry,
      editWarningArmCount: _editWarningArmCount,
    );
  }
}
