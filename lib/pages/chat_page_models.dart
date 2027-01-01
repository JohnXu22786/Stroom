part of 'chat_page.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatPageModelsExt on _ChatPageState {
  Assistant? _assistantForNextRequest() {
    final conversationId = ref.read(activeConversationIdProvider);
    final conversation = conversationId == null
        ? null
        : ref
            .read(conversationsProvider)
            .where((item) => item.id == conversationId)
            .firstOrNull;
    return resolveAssistantForSend(
      conversationAssistantId: conversation?.assistantId,
      sessionAssistant: ref.read(selectedAssistantProvider),
      assistants: ref.read(assistantProvider),
    );
  }

  (String, String, String)? _effectiveRoutedModelIdentity() =>
      _adapter.routedModelIdentityForAssistant(
        _assistantForNextRequest(),
        ref.read(providerEntriesProvider),
      );

  String? get _effectiveNextRequestAccountName {
    final conversationId = ref.read(activeConversationIdProvider);
    if (conversationId == null ||
        _nextRequestAccountConversationId != conversationId ||
        _nextRequestAccountModelIdentity != _effectiveRoutedModelIdentity()) {
      return null;
    }
    return _nextRequestAccountName;
  }

  Future<void> _chooseAccountOverride() async {
    final conversationId = ref.read(activeConversationIdProvider);
    final entriesState = ref.read(providerEntriesProvider);
    final assistant = _assistantForNextRequest();
    final modelIdentity = _effectiveRoutedModelIdentity();
    if (modelIdentity == null) return;
    final accounts = await _adapter.routedAccountChoicesForAssistant(
      assistant,
      entriesState,
    );
    if (!mounted ||
        accounts.isEmpty ||
        ref.read(activeConversationIdProvider) != conversationId ||
        _effectiveRoutedModelIdentity() != modelIdentity) {
      return;
    }
    final currentAccountId =
        _nextRequestAccountConversationId == conversationId &&
                _nextRequestAccountModelIdentity == modelIdentity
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
        _effectiveRoutedModelIdentity() != modelIdentity) {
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
          selectedAccount == null ? null : modelIdentity;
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

  Future<void> _reloadModelOrder() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final names = prefs.getStringList('model_order');
      final identities = prefs.getStringList('model_order_identities');
      if (listEquals(names, _savedModelOrder) &&
          listEquals(identities, _savedModelIdentityOrder))
        return;
      setState(() {
        _savedModelOrder = names;
        _savedModelIdentityOrder = identities;
        _recalculateSelectedModelIndex();
      });
    } catch (e) {
      debugPrint('Failed to reload model order: $e');
    }
  }

  void _navigateToProviderConfig() {
    final entriesState = ref.read(providerEntriesProvider);
    final llmEntry = entriesState.entries
        .where((e) => e.type == 'llm')
        .firstOrNull;
    if (llmEntry != null) {
      Navigator.of(context, rootNavigator: true)
          .push(
        MaterialPageRoute(
          builder: (_) => ProviderConfigPage(entryId: llmEntry.id),
        ),
      )
          .then((_) async {
        if (!mounted) return;
        await _reloadModelOrder();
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

    // Model switching only restores settings. It never writes the inherited
    // state into the previous model's shared snapshot.

    final model = models[idx];
    final selectedName = model.displayName;
    final previousRoutedModelIdentity = _effectiveRoutedModelIdentity();
    _adapter.selectModel(entriesState, model.configIndex, model.modelIndex);
    setState(() {
      _selectedModelIndex = idx;
      if (_effectiveRoutedModelIdentity() != previousRoutedModelIdentity) {
        _resetNextRequestAccount();
      }
    });
    // Persist the choice for THIS conversation so the user's switch survives
    // re-entry, without affecting other conversations. 同时记录绝对身份
    // （模型ID + 供应商名）：显示名重命名后该记录仍能解析回同一模型。
    final convId = ref.read(activeConversationIdProvider);
    if (convId != null) {
      ref
          .read(conversationsProvider.notifier)
          .updateLastUsedModel(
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
    _adapter.selectModel(entriesState, model.configIndex, model.modelIndex);
    setState(() => _selectedModelIndex = displayIdx);
    _applyRememberedEffortForCurrentModel();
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

  /// Applies the global choice synchronously after an adapter model switch.
  /// This closes the window before the asynchronous per-model preference read
  /// completes, without writing any preference during restoration.
  void _applyRememberedEffortForCurrentModel() {
    final effortParam = findEffortParam(_adapter.reasoningParams);
    // The target model's saved toggle state is restored asynchronously below.
    // Keep effort inactive until that read finishes so a send during the
    // transition cannot use the remembered value for a model whose toggle is
    // saved off. The global value is still ready to restore if that model's
    // per-model settings enable it.
    ref.read(reasoningEffortEnabledProvider.notifier).state = false;
    ref.read(reasoningEffortProvider.notifier).state = '';
    final values = Map<String, String>.from(
      ref.read(reasoningParamValuesProvider),
    );
    if (effortParam != null) {
      values.remove(effortParam.paramName);
      ref.read(reasoningParamValuesProvider.notifier).state = values;
    }
  }

  /// Stable per-model settings key, with display names retained as a legacy
  /// fallback when reading settings saved by older versions.
  String _modelSettingsKey(AvailableModel model) =>
      providerModelIdentity(model.providerConfigId, model.modelId);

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
      final legacyNamesByConfig = legacyProviderNamesByConfig([
        ...savedIdentityAliases,
        ...savedIdentityOrder,
      ]);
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
    final models = _adapter.availableModels(entriesState);
    final convId = ref.read(activeConversationIdProvider);
    final conv = convId != null
        ? ref
            .read(conversationsProvider)
            .where((c) => c.id == convId)
            .firstOrNull
        : null;

    // 1. Per-conversation model record (user choice or seeded assistant
    // default) — absolute identity first, display name as legacy fallback.
    final perConvName = perConversationModelToRestore(
      lastUsedModelName: conv?.lastUsedModelName,
      lastUsedModelId: conv?.lastUsedModelId,
      lastUsedProviderName: conv?.lastUsedProviderName,
      lastUsedProviderConfigId: conv?.lastUsedProviderConfigId,
      availableModels: models,
    );
    if (perConvName != null) {
      _selectModelByName(
        perConvName,
        modelId: conv?.lastUsedModelId,
        providerName: conv?.lastUsedProviderName,
        providerConfigId: conv?.lastUsedProviderConfigId,
      );
      return;
    }

    // 2. Assistant default model — conversation has no own record, so the
    // assistant's CURRENT default applies (rule: 没有专门设置 → 助手默认).
    if (conv?.assistantId != null) {
      final assistant = ref
          .read(assistantProvider)
          .where((a) => a.id == conv!.assistantId)
          .firstOrNull;
      if (assistant != null) {
        final assistantDefault = perConversationModelToRestore(
          lastUsedModelName: assistant.defaultModelName,
          lastUsedModelId: assistant.defaultModelId,
          lastUsedProviderName: assistant.defaultProviderName,
          availableModels: models,
        );
        if (assistantDefault != null) {
          _selectModelByName(
            assistantDefault,
            modelId: assistant.defaultModelId,
            providerName: assistant.defaultProviderName,
          );
          return;
        }
      }
    }

    // 3. First model in the display list (rule: 助手没有设置 → 列表第一个).
    _selectFirstDisplayModel();
  }

  void _scheduleParameterRefresh() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final prefs = _parameterPrefs;
      if (prefs != null) _restorePerModelSettings(prefs, _selectedModelIndex);
    });
  }

  ChatParameterState _parameters(String? id) {
    final model = _getCurrentAvailableModel();
    final assistant = resolveAssistantForSend(
        conversationAssistantId: ref
            .read(conversationsProvider)
            .where((c) => c.id == id)
            .firstOrNull
            ?.assistantId,
        sessionAssistant: ref.read(selectedAssistantProvider),
        assistants: ref.read(assistantProvider));
    return ChatParameterState(
      provider: _adapter.providerParameters,
      model: _adapter.modelConfig?.typeConfig ?? const {},
      definitions: _adapter.customParams,
      reasoningDefinitions: _adapter.reasoningParams,
      assistant: assistant?.settings,
      edits: model == null
          ? const {}
          : _parameterEdits.read(id, _modelSettingsKey(model)),
      remembered: ref.read(reasoningEffortMemoryProvider),
    );
  }

  void _restorePerModelSettings(SharedPreferences prefs, int index) {
    if (!mounted ||
        index != _selectedModelIndex ||
        _getCurrentAvailableModel() == null) return;
    if (_parameterPrefs == null) {
      _parameterPrefs = prefs;
      _parameterEdits.load(prefs.getString('conversation_model_chat_settings'));
      // Preserve the stable-name backup. Legacy snapshots have no chat ID
      // or user-edit provenance; applying them to an arbitrary chat is unsafe.
      if (prefs.containsKey('per_model_chat_settings'))
        _loadPerModelSettingsMap(prefs);
      if (ref.read(reasoningEffortMemoryProvider).isEmpty) {
        ref.read(reasoningEffortMemoryProvider.notifier).state =
            prefs.getString('global_reasoning_effort') ?? '';
      }
    }
    final view = _parameters(ref.read(activeConversationIdProvider));
    ref.read(reasoningEnabledProvider.notifier).state = view.thinking;
    ref.read(reasoningEffortEnabledProvider.notifier).state =
        view.effortEnabled;
    ref.read(reasoningEffortProvider.notifier).state = view.effort;
    ref.read(reasoningParamValuesProvider.notifier).state =
        view.reasoningValues;
    ref.read(customParamValuesProvider.notifier).state = view.selected;
    setState(() {});
  }

    final allSettings = _loadPerModelSettingsMap(prefs);
    final modelSettings =
        allSettings[_modelSettingsKey(model)] ?? allSettings[model.displayName];
    if (modelSettings case {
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
      ref.read(reasoningEffortProvider.notifier).state =
          effortParam != null &&
              (reasoningValues[effortParam.paramName]?.isNotEmpty ?? false)
          ? reasoningValues[effortParam.paramName]!
          : 'medium';
      ref.read(reasoningParamValuesProvider.notifier).state = reasoningValues;
    }
    final savedCustomValues = modelSettings is Map
        ? modelSettings['customParamValues']
        : null;
    ref
        .read(customParamValuesProvider.notifier)
        .state = savedCustomValues is Map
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
      final currentValue = normalized[currentEffort?.paramName];
      if (currentValue != null &&
          currentEffort != null &&
          currentEffort.options.contains(currentValue)) {
        ref.read(reasoningEffortProvider.notifier).state = currentValue;
      }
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
    final legacyNamesByConfig = legacyProviderNamesByConfig([
        ...?prefs.getStringList(providerModelIdentityAliasesPreferenceKey),
        ...?prefs.getStringList('model_order_identities'),
    ]);
    final migratedKeys = <String>{};
    var changed = false;
    for (final model in models) {
      final stableKey = _modelSettingsKey(model);
      if (settings.containsKey(stableKey)) continue;
      final uniqueDisplayName =
          models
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

  /// Chat composer rendered below the chat list, in the Column flow.
  Widget _buildComposer({
    required String? activeId,
    required String currentDraftText,
    required List<Attachment> currentDraftAttachments,
  }) {
    final assistants = ref.watch(assistantProvider);
    final conversationAssistantId = activeId == null
        ? null
        : ref
            .watch(conversationsProvider)
            .where((conversation) => conversation.id == activeId)
            .firstOrNull
            ?.assistantId;
    final composerAssistant = resolveAssistantForSend(
      conversationAssistantId: conversationAssistantId,
      sessionAssistant: ref.watch(selectedAssistantProvider),
      assistants: assistants,
    );
    final entriesState = ref.watch(providerEntriesProvider);
    final composerSkillIds = composerAssistant == null
        ? const <String>[]
        : ref
                  .watch(
                    effectiveAssistantSkillIdsProvider(composerAssistant.id),
                  )
                  .asData
                  ?.value
                  .toList() ??
              const <String>[];
    final composerTools = _adapter
        .getAllToolDefinitions()
        .where((tool) {
          final configId =
              _adapter.mcpConfigIdForToolName(tool.name) ??
          mcpConfigIdForToolName(tool.name, entriesState);
      return assistantAllowsTool(
            composerAssistant,
            tool.name,
            mcpConfigId: configId,
          ) &&
          toolIsGloballyAvailable(
            tool.name,
            entriesState,
            mcpConfigId: configId,
          );
        })
        .toList(growable: false);
    return ChatComposerWidget(
      key: _composerStateKey,
      conversationId: activeId,
      assistantId: composerAssistant?.id,
      skillIds: composerSkillIds,
      assistantSkills: composerAssistant?.skills ?? const [],
      initialDraftText: currentDraftText,
      initialDraftAttachments: currentDraftAttachments,
      initialDraftInlineReferences: activeId == null
          ? const []
          : ref
                  .read(conversationsProvider)
                  .where((c) => c.id == activeId)
                  .firstOrNull
                  ?.draftInlineReferences ??
              const [],
      onSend: _onMessageSend,
      onPreviewAttachment: _showAttachmentPreview,
      canSubmit: () =>
          mounted &&
          !_isModifyingHistory &&
          activeId == ref.read(activeConversationIdProvider) &&
          (activeId == null || !_pendingSendConvIds.contains(activeId)),
      onStop: _stopStreaming,
      onSendWithSkillIds: (text, attachments, skillIds) async {
        final result = await _onMessageSend(
          text,
          attachments,
          manualSkillIds: skillIds,
        );
        return result != null &&
            !result.cancelled &&
            !result.failed &&
            result.assistantMessage?.isError != true;
      },
      onSendWithReferences: (text, attachments, skillIds, toolNames, inlineReferences) async {
        final result = await _onMessageSend(
          text,
          attachments,
          manualSkillIds: skillIds,
          referencedToolNames: toolNames,
          inlineReferences: inlineReferences,
        );
        return result != null &&
            !result.cancelled &&
            !result.failed &&
            result.assistantMessage?.isError != true;
      },
      mcpTools: composerTools
          .where((tool) {
            final configId =
                _adapter.mcpConfigIdForToolName(tool.name) ??
                mcpConfigIdForToolName(tool.name, entriesState);
            return configId != null && tool.name != kLoadSkillToolName;
          })
          .toList(growable: false),
      enabledTools: const {},
      onEnabledToolsChanged: (_) {},
      availableModels: _orderedAvailableModels(
        ref.watch(providerEntriesProvider),
      ),
      modelNames: _getModelNames(),
      modelIdentities: _getModelIdentities(),
      selectedModelIndex: _selectedModelIndex,
      onAccountOverrideTap: _effectiveRoutedModelIdentity() != null
          ? _chooseAccountOverride
          : null,
      accountOverrideName: _effectiveNextRequestAccountName,
      onModelSelected: _onModelSelected,
      onModelIdentitySelected: _onModelIdentitySelected,
      onModelsReordered: _onModelsReordered,
      onModelIdentitiesReordered: _onModelIdentitiesReordered,
      reasoningParams: view.reasoning,
      customParams: view.custom,
      resolvedCustomSelections: view.selected,
      editingMessageId: _editingMessageId,
      editingMessageText: _editingMessageText,
      editingMessageAttachments: _editingMessageAttachments,
      editingReferencedSkillIds: _editingReferencedSkillIds,
      editingInlineReferences: _editingInlineReferences,
      editingReferencedSkillNames: _editingReferencedSkillNames,
      editingManualSkillContentSnapshots: _editingManualSkillContentSnapshots,
      editingReferencedToolNames: _editingReferencedToolNames,
      onEditSendWithReferences: _handleEditSend,
      onEditCancel: _handleEditCancel,
      showEditWarningOnEntry: _showEditWarningOnEntry,
      editWarningArmCount: _editWarningArmCount,
    );
  }
}
