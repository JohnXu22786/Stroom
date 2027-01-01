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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.providerJsonSizePositive),
        ),
      );
      return false;
    }

    // Validate custom params
    final seenNames = <String>{};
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.providerCustomParamRequired,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return false;
      }
      // 点号分段名（provider.only）不允许空段。
      if (!isValidParamName(pn)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.providerParamNameInvalid(pn),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return false;
      }
      if (!seenNames.add(pn)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.providerParamAlreadyExists(pn),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return false;
      }
      // JSON 类型的默认值必须是合法 JSON
      if (param.type == 'json' && param.defaultValue.trim().isNotEmpty) {
        try {
          jsonDecode(param.defaultValue.trim());
        } catch (_) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .providerParamInvalidJson(pn, param.defaultValue),
              ),
              behavior: SnackBarBehavior.floating,
            ),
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
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  AppLocalizations.of(context)!
                      .providerParamOptionsRequired(pn),
                ),
              ),
            );
            return false;
          }
          final number = double.tryParse(value);
          if (number == null || !number.isFinite) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  AppLocalizations.of(context)!
                      .providerParamInvalidNumber(pn, value),
                ),
              ),
            );
            return false;
          }
        }
      }
    }

    // Validate reasoning params
    for (final param in _reasoningParams) {
      if (param.isReasoningToggle || param.isEffortParam) continue;
      if (param.type == 'boolean') continue;
      if (param.paramName.trim().isNotEmpty && param.options.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.modelReasoningOptionsRequired,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return false;
      }
    }

    for (final param in _reasoningParams) {
      final error = param.validationError;
      if (error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.providerReasoningError(error),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return false;
      }
    }

    // Duplicate name check
    for (final param in _reasoningParams) {
      final pn = param.paramName.trim();
      if (pn.isEmpty) continue;
      if (!seenNames.add(pn)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.providerParamNameConflict(pn),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return false;
      }
    }

    // Validate maxTokens：开关开启但未填写 = 无效死配置（与模型页
    // 校验一致——开关显示开启但请求侧永不发送，用户被误导）
    final maxTokensStr = _maxTokensController.text.trim();
    if (_enableMaxTokens && maxTokensStr.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.providerMaxTokensMissing),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return false;
    }
    if (maxTokensStr.isNotEmpty) {
      final maxTokens = int.tryParse(maxTokensStr);
      if (maxTokens == null || maxTokens <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.providerMaxTokensPositive,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return false;
      }
    }

    // Validate seed
    final seedStr = _seedController.text.trim();
    if (seedStr.isNotEmpty) {
      if (int.tryParse(seedStr) == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.providerSeedInteger),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return false;
      }
    } else if (_enableSeed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.modelSeedRequired),
          behavior: SnackBarBehavior.floating,
        ),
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
