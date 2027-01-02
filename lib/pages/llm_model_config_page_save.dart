part of 'llm_model_config_page.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _SaveExt on _LlmModelConfigPageState {
  // ===================================================================
  // 保存
  // ===================================================================

  void _save() {
    final modelId = _modelIdController.text.trim();
    if (modelId.isEmpty) {
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.modelIdRequired),
        kind: IslandFeedbackKind.warning,
      );
      return;
    }

    final contextStr = _contextController.text.trim();
    if (contextStr.isEmpty) {
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.modelContextReq),
        kind: IslandFeedbackKind.warning,
      );
      return;
    }
    final contextValue = int.tryParse(contextStr);
    if (contextValue == null || contextValue <= 0) {
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.modelContextPositive),
        kind: IslandFeedbackKind.warning,
      );
      return;
    }

    // 先同步勾选块到工作副本（勾选/排序是保存内容的一部分，验证
    // 必须基于同步后的 options——例如全部取消勾选后 options 为空，
    // 验证会拦截空值参数）。
    _syncEffortOptionsFromBlocks();
    _syncAdditionalOptionsFromBlocks();
    _syncCustomParamOptionsFromBlocks();

    // 验证自定义参数：参数名和值（选项或默认值）不能为空，参数名不能
    // 重复，且 JSON 类型的默认值必须是合法 JSON
    final existingNames = [
      ...?widget.provider?.customParams,
      ...?widget.model?.customParams
    ].map((p) => p.paramName.trim()).toSet();
    final seenNames = <String>{...llmBuiltinNames.difference(existingNames)};
    for (int i = 0; i < _customParams.length; i++) {
      final param = _customParams[i];
      final name = param.paramName.trim();
      // boolean 类型无参数值（聊天/请求默认发送 true），只需参数名
      final hasValue = param.type == 'boolean' ||
          (param.type == 'json'
              ? param.defaultValue.trim().isNotEmpty
              : param.options.any((o) => o.trim().isNotEmpty) ||
                  param.defaultValue.trim().isNotEmpty);
      if (name.isEmpty || !hasValue) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.modelCustomParamRequired,
          ),
          kind: IslandFeedbackKind.warning,
        );
        return;
      }
      // 点号分段名（provider.only）不允许空段（.only / provider. /
      // provider..only 会在请求构建时产生空键或嵌套错误）。
      if (!isValidParamName(name)) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.modelParamNameInvalid(name),
          ),
          kind: IslandFeedbackKind.warning,
        );
        return;
      }
      if (!seenNames.add(name)) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.modelParamDuplicate(name),
          ),
          kind: IslandFeedbackKind.warning,
        );
        return;
      }
      if (param.type == 'number') {
        final values =
            param.options.isNotEmpty ? param.options : [param.defaultValue];
        final valueLabel = param.options.isNotEmpty
            ? AppLocalizations.of(context)!.assistantValue
            : AppLocalizations.of(context)!.modelParamDefaultValue;
        for (final value in values) {
          final parsed = double.tryParse(value.trim());
          if (parsed == null || !parsed.isFinite) {
            StroomFeedback.show(
              context,
              content: Text(
                AppLocalizations.of(context)!
                    .modelParamFinite(name, valueLabel, value),
              ),
              kind: IslandFeedbackKind.warning,
            );
            return;
          }
        }
      }
      // JSON 类型的默认值必须是合法 JSON
      if (param.type == 'json' && param.defaultValue.trim().isNotEmpty) {
        try {
          jsonDecode(param.defaultValue.trim());
        } catch (_) {
          StroomFeedback.show(
            context,
            content: Text(
              AppLocalizations.of(context)!
                  .modelParamJsonInvalid(name, param.defaultValue),
            ),
            kind: IslandFeedbackKind.warning,
          );
          return;
        }
      }
    }

    // 验证推理参数（全量：页面工作副本即最终保存内容）
    // Check 2: 附加推理参数（非力度、非布尔）若填写了参数名，必须至少
    // 有一个选项值。推理力度参数例外：勾选块允许全部取消；布尔类型
    // 无参数值（聊天面板提供开/关切换）。
    for (int i = 0; i < _reasoningParams.length; i++) {
      final param = _reasoningParams[i];
      if (param.isReasoningToggle) continue;
      if (param.isEffortParam) continue;
      if (param.type == 'boolean') continue;
      if (param.paramName.trim().isNotEmpty && param.options.isEmpty) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.modelReasoningOptionsRequired,
          ),
          kind: IslandFeedbackKind.warning,
        );
        return;
      }
    }

    // Check 3: Validate each param individually
    for (int i = 0; i < _reasoningParams.length; i++) {
      final param = _reasoningParams[i];
      final error = param.validationError;
      if (error != null) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.modelReasoningError(error),
          ),
          kind: IslandFeedbackKind.error,
        );
        return;
      }
    }

    // Check 4: Duplicate name check across reasoning params
    final reasoningSeenNames = <String>{};
    for (int i = 0; i < _reasoningParams.length; i++) {
      final name = _reasoningParams[i].paramName.trim();
      if (name.isEmpty) {
        continue; // Empty names are caught by validationError above
      }
      if (!reasoningSeenNames.add(name)) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.modelReasoningDuplicate(name),
          ),
          kind: IslandFeedbackKind.warning,
        );
        return;
      }
    }

    // Check 4: Cross-check duplicate names between reasoning params and custom params
    // 若模型自定义参数与推理参数重名，请求构建中自定义参数会覆盖推理参数
    // 的值，聊天面板上的推理开关形同虚设 → 保存时拦截。
    for (final param in _reasoningParams) {
      final name = param.paramName.trim();
      if (name.isEmpty) continue;
      if (seenNames.contains(name)) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.modelReasoningCustomDuplicate(name),
          ),
          kind: IslandFeedbackKind.warning,
        );
        return;
      }
    }

    setState(() => _isSaving = true);

    var name = _nameController.text.trim();
    if (name.isEmpty && modelId.isNotEmpty) {
      name = modelId;
    }

    // Build typeConfig with context and all LLM-specific params (with toggles)
    final typeConfig = <String, dynamic>{'context': contextValue};
    final connectivityTest = widget.model?.typeConfig['connectivityTest'];
    if (connectivityTest != null) {
      // This opaque request template belongs to the provider connectivity
      // probe. Editing ordinary model parameters must not discard it.
      typeConfig['connectivityTest'] = connectivityTest;
    }

    // Only include enabled params
    if (_enableTemperature) {
      typeConfig['temperature'] = _temperature;
    }
    if (_enableTopP) {
      typeConfig['topP'] = _topP;
    }
    if (_enableFrequencyPenalty) {
      typeConfig['frequencyPenalty'] = _frequencyPenalty;
    }
    if (_enablePresencePenalty) {
      typeConfig['presencePenalty'] = _presencePenalty;
    }

    // Always save toggle states so they persist
    typeConfig['enableTemperature'] = _enableTemperature;
    typeConfig['enableTopP'] = _enableTopP;
    typeConfig['enableFrequencyPenalty'] = _enableFrequencyPenalty;
    typeConfig['enablePresencePenalty'] = _enablePresencePenalty;
    typeConfig['enableMaxTokens'] = _enableMaxTokens;
    typeConfig['enableSeed'] = _enableSeed;

    final overrideChanges = <String, Map<String, dynamic>>{};
    void change(String name, String field, dynamic value) {
      overrideChanges.putIfAbsent(name, () => <String, dynamic>{})[field] =
          value;
    }

    // Preserve an existing legacy model's effective choices when it first
    // enters the sparse override format. New models begin with an empty layer.
    if (widget.model != null &&
        !hasLlmParamOverrideLayer(widget.model!.typeConfig)) {
      for (final entry in const <(String, String, String)>[
        ('temperature', 'enableTemperature', 'temperature'),
        ('top_p', 'enableTopP', 'topP'),
        ('frequency_penalty', 'enableFrequencyPenalty', 'frequencyPenalty'),
        ('presence_penalty', 'enablePresencePenalty', 'presencePenalty'),
        ('max_tokens', 'enableMaxTokens', 'maxTokens'),
        ('seed', 'enableSeed', 'seed'),
      ]) {
        final old = widget.model!.typeConfig;
        if (old[entry.$2] != true) continue;
        if (old.containsKey(entry.$2)) {
          change(entry.$1, 'enabled', old[entry.$2]);
        }
        if (old.containsKey(entry.$3)) {
          change(entry.$1, 'value', old[entry.$3]);
        }
      }
    }
    if (widget.model != null &&
        !hasLlmParamOverrideLayer(widget.model!.typeConfig)) {
      for (final param in widget.model!.customParams) {
        if (param.paramName.trim().isNotEmpty &&
            !(widget.provider?.customParams
                    .any((p) => p.paramName == param.paramName) ??
                false)) {
          change(param.paramName, 'enabled', true);
        }
      }
      for (final param in widget.model!.reasoningParams) {
        if (param.paramName.trim().isNotEmpty &&
            _upstreamReasoning(param)?.enabled != param.enabled) {
          change(param.paramName, 'enabled', param.enabled);
        }
      }
    }
    for (final param in _customParams) {
      if (param.paramName.trim().isNotEmpty &&
          !_initialCustomParams.contains(param) &&
          !_initialLlmParamOverrides.containsKey(param.paramName)) {
        change(param.paramName, 'enabled', _customParamEnabled[param] ?? false);
      }
    }
    for (final param in _editedCustomParamEnabled) {
      if (param.paramName.trim().isNotEmpty) {
        change(param.paramName, 'enabled', _customParamEnabled[param] ?? false);
      }
    }
    for (final param in _reasoningParams) {
      if (param.paramName.trim().isNotEmpty &&
          (!_initialReasoningParams.contains(param) ||
              _editedLlmParamFields.contains('${param.paramName}.enabled') ||
              _initialParamSnapshots[param]?.enabled != param.enabled)) {
        change(param.paramName, 'enabled', param.enabled);
      }
    }
    for (final marker in _editedLlmParamFields) {
      final split = marker.lastIndexOf('.');
      final name = marker.substring(0, split);
      final field = marker.substring(split + 1);
      final value = switch (name) {
        'temperature' => field == 'enabled' ? _enableTemperature : _temperature,
        'top_p' => field == 'enabled' ? _enableTopP : _topP,
        'frequency_penalty' =>
          field == 'enabled' ? _enableFrequencyPenalty : _frequencyPenalty,
        'presence_penalty' =>
          field == 'enabled' ? _enablePresencePenalty : _presencePenalty,
        'max_tokens' => field == 'enabled'
            ? _enableMaxTokens
            : int.tryParse(_maxTokensController.text.trim()),
        'seed' => field == 'enabled'
            ? _enableSeed
            : int.tryParse(_seedController.text.trim()),
        _ => null,
      };
      if (value != null) change(name, field, value);
    }
    typeConfig[kLlmParamOverridesKey] = mergeLlmParamOverrides(
      _initialLlmParamOverrides,
      overrideChanges,
    );
    final mergedOverrides =
        typeConfig[kLlmParamOverridesKey] as Map<String, dynamic>;
    for (final marker in _resetLlmParamFields) {
      if (_editedLlmParamFields.contains(marker)) continue;
      final split = marker.lastIndexOf('.');
      final name = marker.substring(0, split);
      final field = marker.substring(split + 1);
      final entry = mergedOverrides[name];
      if (entry is Map) {
        entry.remove(field);
        if (entry.isEmpty) mergedOverrides.remove(name);
      }
    }

    // Parse optional maxTokens
    final maxTokensStr = _maxTokensController.text.trim();
    if (maxTokensStr.isNotEmpty) {
      final maxTokens = int.tryParse(maxTokensStr);
      if (maxTokens == null || maxTokens <= 0) {
        StroomFeedback.show(
          context,
          content: Text(AppLocalizations.of(context)!.modelMaxTokensPositive),
          kind: IslandFeedbackKind.warning,
        );
        setState(() => _isSaving = false);
        return;
      }
      typeConfig['maxTokens'] = maxTokens;
    } else if (_enableMaxTokens) {
      // If enabled but empty, show error
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.modelUnsavedMaxTokens),
        kind: IslandFeedbackKind.warning,
      );
      setState(() => _isSaving = false);
      return;
    }

    // Parse optional seed
    final seedStr = _seedController.text.trim();
    if (seedStr.isNotEmpty) {
      final seed = int.tryParse(seedStr);
      if (seed == null) {
        StroomFeedback.show(
          context,
          content: Text(AppLocalizations.of(context)!.modelSeedInteger),
          kind: IslandFeedbackKind.warning,
        );
        setState(() => _isSaving = false);
        return;
      }
      typeConfig['seed'] = seed;
    } else if (_enableSeed) {
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.modelSeedRequired),
        kind: IslandFeedbackKind.warning,
      );
      setState(() => _isSaving = false);
      return;
    }

    final result = ModelConfig(
      id: widget.model?.id,
      name: name,
      modelId: modelId,
      typeConfig: typeConfig,
      customParams: _customParams.map((p) => p.copy()).toList(),
      // 全量保存工作副本（页面显示什么就保存什么）
      reasoningParams: _reasoningParams.map((p) => p.copy()).toList(),
      endpointType: _overrideEndpointType ? _endpointType : null,
    );

    Navigator.pop(context, result);
  }

  /// 把力度勾选块同步到力度参数工作副本：
  /// 勾选的值按块顺序写入 [ReasoningParam.options]（全取消 = 空列表），
  /// 完整块顺序写入 [ReasoningParam.optionOrder]（含未勾选的候选值，
  /// 跨重启保留拖动/添加顺序）。
  /// 仅对 string/number 类型生效：json 类型的值由大输入框直接维护，
  /// boolean 类型无参数值（清空 options，聊天面板提供开/关切换）。
  /// 幂等，保存前与 _hasUnsavedChanges 比较前调用。
  void _syncEffortOptionsFromBlocks() {
    final effort = _effortReasoningParam;
    if (effort == null) return;
    if (effort.type == 'json') {
      if (effort.optionOrder.isNotEmpty) effort.optionOrder = const [];
      return;
    }
    if (effort.type == 'boolean') {
      if (effort.options.isNotEmpty) effort.options = const [];
      if (effort.optionOrder.isNotEmpty) effort.optionOrder = const [];
      return;
    }
    final selected = _effortBlockValues
        .where((v) => _effortSelectedValues.contains(v))
        .toList();
    if (jsonEncode(effort.options) != jsonEncode(selected)) {
      effort.options = selected;
    }
    final blockOrder = List.of(_effortBlockValues);
    if (jsonEncode(effort.optionOrder) != jsonEncode(blockOrder)) {
      effort.optionOrder = blockOrder;
    }
  }
}
