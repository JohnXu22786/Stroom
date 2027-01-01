part of 'llm_model_config_page.dart';
// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _CustomParamsExt on _LlmModelConfigPageState {
  // ===================================================================
  // 自定义参数
  // ===================================================================

  void _restoreCustomParam(int index, CustomParam upstream) {
    setState(() {
      final param = _customParams[index];
      final name = upstream.paramName.trim();
      param
        ..type = upstream.type
        ..inheritOptions = true
        ..typeDefaultOverridden = false
        ..defaultValue = upstream.defaultValue
        ..options = List.of(upstream.options)
        ..optionOrder = List.of(upstream.optionOrder);
      if (param.type != 'boolean' &&
          param.type != 'json' &&
          param.options.isEmpty &&
          param.defaultValue.isNotEmpty) {
        param.options.add(param.defaultValue);
        param.defaultValue = '';
      }
      _customParamBlockValues[param] =
          {...param.optionOrder, ...param.options}.toList();
      _customParamSelectedValues[param] = param.options.toSet();
      _customParamEnabled[param] =
          readLlmParamOverrides(widget.provider!.typeConfig)[name]?['enabled']
                  as bool? ??
              true;
      _editedCustomParamEnabled.remove(param);
      _resetLlmParamFields.addAll({'$name.enabled', '$name.value'});
      _validateJsonField(index, param);
    });
  }

  void _addCustomParam() {
    setState(() {
      final param = CustomParam(paramName: '', defaultValue: '');
      _customParams.insert(0, param);
      _customParamEnabled[param] = false;
      // 注册勾选块状态（新参数：空勾选集合 + 空块列表）
      _customParamSelectedValues[param] = {};
      _customParamBlockValues[param] = [];
      _providerCustomParamValues[param] = [];
      // Shift existing error keys by +1 since a new param was inserted at 0
      final newErrors = <int, String?>{};
      for (final entry in _jsonErrors.entries) {
        newErrors[entry.key + 1] = entry.value;
      }
      _jsonErrors
        ..clear()
        ..addAll(newErrors);
    });
  }

  void _removeCustomParam(int index) {
    setState(() {
      final removed = _customParams.removeAt(index);
      _editedCustomParamEnabled.remove(removed);
      _initialLlmParamOverrides.remove(removed.paramName.trim());
      _jsonErrors.remove(index);
      // Shift indices after removal
      final newErrors = <int, String?>{};
      for (final entry in _jsonErrors.entries) {
        final newKey = entry.key > index ? entry.key - 1 : entry.key;
        newErrors[newKey] = entry.value;
      }
      _jsonErrors
        ..clear()
        ..addAll(newErrors);
    });
  }

  void _validateJsonField(int index, CustomParam param) {
    if (param.type == 'json' && param.defaultValue.trim().isNotEmpty) {
      try {
        jsonDecode(param.defaultValue.trim());
        _jsonErrors.remove(index);
      } catch (e) {
        _jsonErrors[index] = formatJsonError(param.defaultValue.trim(), e);
      }
    } else {
      _jsonErrors.remove(index);
    }
  }

  bool _jsonParamHasError(int index) => _jsonErrors.containsKey(index);
}
