part of 'provider_settings_panel.dart';

extension _ProviderSettingsPanelSaveExt on _ProviderSettingsPanelState {
  bool _validate() {
    final name = _nameController.text.trim();
    final host = _hostController.text.trim();
    final key = _keyController.text.trim();

    final credentialAvailable =
        key.isNotEmpty || _reusedAccountName != null || _isMediaProvider;
    if (name.isEmpty || host.isEmpty || !credentialAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.providerRequiredFields),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return false;
    }

    if (_isAsrType && _uploadMethod != AudioUploadMethod.url) {
      final maxFileSizeMb = double.tryParse(_maxFileSizeController.text.trim());
      if (maxFileSizeMb == null ||
          !maxFileSizeMb.isFinite ||
          maxFileSizeMb <= 0) {
        _showMaxFileSizeError();
        return false;
      }
      _maxFileSizeMb = maxFileSizeMb;
    }

    if (_isOcrType &&
        _ocrRequestSizeBudgetController.text.trim().isNotEmpty &&
        ocrRequestSizeBudgetBytesFromMib(
              _ocrRequestSizeBudgetController.text,
            ) ==
            null) {
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.providerJsonSizePositive),
        kind: IslandFeedbackKind.warning,
      );
      return false;
    }
    if (_isOcrType && _ocrImageProcessingMode == 'custom') {
      final dimension = int.tryParse(_ocrImageMaxDimensionController.text);
      final quality = int.tryParse(_ocrImageQualityController.text);
      if (dimension == null ||
          dimension <= 0 ||
          quality == null ||
          quality < 1 ||
          quality > 100) {
        StroomFeedback.show(
          context,
          content: Text(dimension == null || dimension <= 0
              ? '${AppLocalizations.of(context)!.ocrImageCustomDimension} · ${AppLocalizations.of(context)!.assistantSchemaPositiveInteger}'
              : '${AppLocalizations.of(context)!.ocrImageCustomQuality} · 1–100'),
          kind: IslandFeedbackKind.warning,
        );
        return false;
      }
    }

    // Validate custom params
    final existingNames =
        widget.config.customParams.map((p) => p.paramName.trim()).toSet();
    final seenNames = <String>{
      if (_isLlmType) ...llmBuiltinNames.difference(existingNames)
    };
    for (final param in _customParams) {
      final pn = param.paramName.trim();
      // boolean 类型无参数值（聊天/请求默认发送 true），只需参数名
      final hasValue =
          param.type == 'boolean' ||
          (param.type == 'json'
              ? param.defaultValue.trim().isNotEmpty
              : param.options.isNotEmpty
              ? param.options.first.trim().isNotEmpty
              : param.defaultValue.trim().isNotEmpty);
      if (pn.isEmpty || !hasValue) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.providerCustomParamRequired,
          ),
          kind: IslandFeedbackKind.warning,
        );
        return false;
      }
      // 点号分段名（provider.only）不允许空段。
      if (!isValidParamName(pn)) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.providerParamNameInvalid(pn),
          ),
          kind: IslandFeedbackKind.warning,
        );
        return false;
      }
      if (!seenNames.add(pn)) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.providerParamAlreadyExists(pn),
          ),
          kind: IslandFeedbackKind.warning,
        );
        return false;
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
                  .providerParamInvalidJson(pn, param.defaultValue),
            ),
            kind: IslandFeedbackKind.warning,
          );
          return false;
        }
      }
      if (param.type == 'number') {
        final values = param.options.isNotEmpty
            ? param.options
            : [param.defaultValue];
        for (final value in values) {
          if (value.trim().isEmpty) {
            StroomFeedback.show(
              context,
              content: Text(
                AppLocalizations.of(context)!.providerParamOptionsRequired(pn),
              ),
              kind: IslandFeedbackKind.warning,
            );
            return false;
          }
          final number = double.tryParse(value);
          if (number == null || !number.isFinite) {
            StroomFeedback.show(
              context,
              content: Text(
                AppLocalizations.of(context)!
                    .providerParamInvalidNumber(pn, value),
              ),
              kind: IslandFeedbackKind.warning,
            );
            return false;
          }
        }
      }
    }

    for (final param in _reasoningParams.where((p) => p.isEffortParam)) {
      final order = _reasoningOptionOrder[param] ?? param.options;
      final names = order.map((v) => v.trim()).toSet();
      if (names.contains('') || names.length != order.length) {
        StroomFeedback.show(context,
            content: Text(AppLocalizations.of(context)!
                .providerParamOptionsRequired(param.paramName)),
            kind: IslandFeedbackKind.warning);
        return false;
      }
    }
    // Validate reasoning params
    for (final param in _reasoningParams) {
      if (param.isReasoningToggle || param.isEffortParam) continue;
      if (param.type == 'boolean') continue;
      if (param.paramName.trim().isNotEmpty && param.options.isEmpty) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.modelReasoningOptionsRequired,
          ),
          kind: IslandFeedbackKind.warning,
        );
        return false;
      }
    }

    for (final param in _reasoningParams) {
      final error = param.validationError;
      if (error != null) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.providerReasoningError(error),
          ),
          kind: IslandFeedbackKind.error,
        );
        return false;
      }
    }

    // Duplicate name check
    for (final param in _reasoningParams) {
      final pn = param.paramName.trim();
      if (pn.isEmpty) continue;
      if (!seenNames.add(pn)) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.providerParamNameConflict(pn),
          ),
          kind: IslandFeedbackKind.warning,
        );
        return false;
      }
    }

    // Validate maxTokens：开关开启但未填写 = 无效死配置（与模型页
    // 校验一致——开关显示开启但请求侧永不发送，用户被误导）
    final maxTokensStr = _maxTokensController.text.trim();
    if (_enableMaxTokens && maxTokensStr.isEmpty) {
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.providerMaxTokensMissing),
        kind: IslandFeedbackKind.warning,
      );
      return false;
    }
    if (maxTokensStr.isNotEmpty) {
      final maxTokens = int.tryParse(maxTokensStr);
      if (maxTokens == null || maxTokens <= 0) {
        StroomFeedback.show(
          context,
          content: Text(
            AppLocalizations.of(context)!.providerMaxTokensPositive,
          ),
          kind: IslandFeedbackKind.warning,
        );
        return false;
      }
    }

    // Validate seed
    final seedStr = _seedController.text.trim();
    if (seedStr.isNotEmpty) {
      if (int.tryParse(seedStr) == null) {
        StroomFeedback.show(
          context,
          content: Text(AppLocalizations.of(context)!.providerSeedInteger),
          kind: IslandFeedbackKind.warning,
        );
        return false;
      }
    } else if (_enableSeed) {
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.modelSeedRequired),
        kind: IslandFeedbackKind.warning,
      );
      return false;
    }

    return true;
  }

  ProviderConfigItem _buildConfig() {
    final typeConfig = <String, dynamic>{};
    if (widget.config.models.isEmpty) {
      final connectivityTest = widget.config.typeConfig['connectivityTest'];
      if (connectivityTest is Map) {
        typeConfig['connectivityTest'] = Map<String, dynamic>.from(
          connectivityTest,
        );
      }
    }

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

    typeConfig['enableTemperature'] = _enableTemperature;
    typeConfig['enableTopP'] = _enableTopP;
    typeConfig['enableFrequencyPenalty'] = _enableFrequencyPenalty;
    typeConfig['enablePresencePenalty'] = _enablePresencePenalty;
    typeConfig['enableMaxTokens'] = _enableMaxTokens;
    typeConfig['enableSeed'] = _enableSeed;

    final maxTokensStr = _maxTokensController.text.trim();
    if (maxTokensStr.isNotEmpty) {
      typeConfig['maxTokens'] = int.parse(maxTokensStr);
    }

    final seedStr = _seedController.text.trim();
    if (seedStr.isNotEmpty) {
      typeConfig['seed'] = int.tryParse(seedStr);
    }

    final llmOverrides = _initialLlmParamOverrides;
    final overrideChanges = <String, Map<String, dynamic>>{};
    void change(String name, String field, dynamic value) {
      overrideChanges.putIfAbsent(name, () => <String, dynamic>{})[field] =
          value;
    }

    // Preserve any legacy provider choices when migrating this provider to
    // the sparse layer. A newly-created provider keeps an explicit empty map.
    if (_isLlmType && !hasLlmParamOverrideLayer(widget.config.typeConfig)) {
      for (final entry in const <(String, String, String)>[
        ('temperature', 'enableTemperature', 'temperature'),
        ('top_p', 'enableTopP', 'topP'),
        ('frequency_penalty', 'enableFrequencyPenalty', 'frequencyPenalty'),
        ('presence_penalty', 'enablePresencePenalty', 'presencePenalty'),
        ('max_tokens', 'enableMaxTokens', 'maxTokens'),
        ('seed', 'enableSeed', 'seed'),
      ]) {
        final old = widget.config.typeConfig;
        if (old.containsKey(entry.$2)) {
          change(entry.$1, 'enabled', old[entry.$2]);
        }
        if (old.containsKey(entry.$3)) {
          change(entry.$1, 'value', old[entry.$3]);
        }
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
    if (_isLlmType) {
      for (final param in _customParams) {
        if (param.paramName.trim().isEmpty) continue;
        if (!_initialCustomParamNames.contains(param.paramName)) {
          change(
              param.paramName, 'enabled', _customParamEnabled[param] ?? false);
        } else if (!hasLlmParamOverrideLayer(widget.config.typeConfig)) {
          change(param.paramName, 'enabled', true);
        }
      }
      for (final param in _editedCustomParamEnabled) {
        if (param.paramName.trim().isNotEmpty) {
          change(
              param.paramName, 'enabled', _customParamEnabled[param] ?? false);
        }
      }
      for (final param in _reasoningParams) {
        if (param.paramName.trim().isNotEmpty) {
          change(param.paramName.trim(), 'enabled', param.enabled);
        }
      }
      typeConfig[kLlmParamOverridesKey] =
          mergeLlmParamOverrides(llmOverrides, overrideChanges);
    } else if (hasLlmParamOverrideLayer(widget.config.typeConfig)) {
      typeConfig[kLlmParamOverridesKey] = llmOverrides;
    }

    // ASR upload settings
    if (_isAsrType) {
      typeConfig['uploadMethod'] = _uploadMethod.name;
      typeConfig['maxFileSizeMb'] = _maxFileSizeMb;
      typeConfig['preprocessing'] = _preprocessing;
      typeConfig['chunking'] = _chunking;
      typeConfig['compression'] = _compression;
      typeConfig['fallbackMethod'] = _fallbackMethod;
    }

    if (_isOcrType && _ocrRequestSizeBudgetController.text.trim().isNotEmpty) {
      typeConfig['requestSizeBudgetBytes'] = ocrRequestSizeBudgetBytesFromMib(
        _ocrRequestSizeBudgetController.text,
      );
    }
    if (_isOcrType) {
      typeConfig['ocrImageProcessingMode'] = _ocrImageProcessingMode;
      if (_ocrImageProcessingMode == 'custom') {
        typeConfig['ocrImageMaxDimension'] =
            int.tryParse(_ocrImageMaxDimensionController.text) ?? 2048;
        typeConfig['ocrImageQuality'] =
            int.tryParse(_ocrImageQualityController.text) ?? 90;
      }
    }

    for (final param in _reasoningParams) {
      final order = _reasoningOptionOrder[param];
      final visible = _reasoningVisibleOptions[param];
      if (param.isEffortParam &&
          order != null &&
          visible != null &&
          param.type != 'boolean' &&
          param.type != 'json') {
        param.optionOrder = List<String>.from(order);
        param.options = order.where(visible.contains).toList();
      }
    }

    // 保存前规范化：boolean 类型无参数值（清空 options，与模型页一致）
    for (final p in _customParams) {
      if (p.type == 'boolean') {
        p.options.clear();
        p.defaultValue = '';
      }
    }
    for (final p in _reasoningParams) {
      if (p.type == 'boolean' && p.options.isNotEmpty) {
        p.options.clear();
      }
    }

    return ProviderConfigItem(
      id: widget.config.id,
      providerName: _nameController.text.trim(),
      groupId: widget.config.groupId,
      host: _hostController.text.trim(),
      key: _keyController.text.trim(),
      models: widget.config.models.map((m) => m.copy()).toList(),
      typeConfig: typeConfig,
      customParams: _customParams
          .map((p) => p.copy()..paramName = p.paramName.trim())
          .toList(),
      reasoningParams: _reasoningParams.map((p) => p.copy()).toList(),
      endpointType: _endpointType,
      enabled: widget.config.enabled,
    );
  }
}
