part of 'chat_composer_widget.dart';

Future<void> _reasoningEffortPreferenceWrite = Future<void>.value();

void _persistGlobalReasoningEffort(String value) {
  _reasoningEffortPreferenceWrite =
      _reasoningEffortPreferenceWrite.catchError((Object _) {}).then((_) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('global_reasoning_effort', value);
  });
}

extension _ChatComposerPanelsExt on ChatComposerWidgetState {
  // ═══════════════════════════════════════════════════════════════
  // Settings panels
  // ═══════════════════════════════════════════════════════════════

  void _showModelPanel() {
    showModelPanel(
      context: context,
      models: widget.modelNames,
      modelIdentities: widget.modelIdentities,
      selectedModelIndex: widget.selectedModelIndex,
      onModelSelected: widget.onModelSelected,
      onModelIdentitySelected: widget.onModelIdentitySelected,
      onModelsReordered: widget.onModelsReordered,
      onModelIdentitiesReordered: widget.onModelIdentitiesReordered,
    );
  }

  void _showToolsPanel() {
    showToolsPanel(
      context: context,
      tools: widget.mcpTools,
      enabledTools: widget.enabledTools,
      onToolToggle: (toolName, enabled) {
        final current = Set<String>.from(widget.enabledTools);
        if (enabled) {
          current.add(toolName);
        } else {
          current.remove(toolName);
        }
        widget.onEnabledToolsChanged(current);
      },
    );
  }

  void _showReasoningPanel() {
    final reasoningEnabled = ref.read(reasoningEnabledProvider);
    final reasoningEffortEnabled = ref.read(reasoningEffortEnabledProvider);
    final reasoningParamValues = ref.read(reasoningParamValuesProvider);
    final effortParam = findEffortParam(widget.reasoningParams);
    // 推理参数「可用」判定（与面板 hasParams 一致，见 ReasoningParam.isUsable）：
    // 已填写的开关参数、有选项值的参数、布尔类型参数。仅参数名
    // （无选项值、非布尔）不算。
    final hasUsableParams = widget.reasoningParams.any((p) => p.isUsable);
    // 力度参数不可用（仅参数名、无选项值、非布尔）时：开关既不可用，
    // 残留的已选值与开启标记也应一并清除——否则面板显示关闭但请求
    // 仍会发送该值（自愈：刷新持久化的 per-model 设置）。
    final effortUnusable = effortParam != null && !effortParam.isUsable;
    var panelParamValues = reasoningParamValues;
    if (effortUnusable &&
        ((reasoningParamValues[effortParam.paramName]?.isNotEmpty ?? false) ||
            reasoningEffortEnabled)) {
      panelParamValues = Map<String, String>.from(reasoningParamValues)
        ..remove(effortParam.paramName);
      ref.read(reasoningParamValuesProvider.notifier).state = panelParamValues;
      ref.read(reasoningEffortEnabledProvider.notifier).state = false;
    }
    // 无任何可用推理参数时，推理开关状态也无意义：一并关闭（与面板
    // 的灰色不可用开关一致，避免残留开启标记在参数恢复后悄悄生效）。
    if (!hasUsableParams && reasoningEnabled) {
      ref.read(reasoningEnabledProvider.notifier).state = false;
    }
    showReasoningPanel(
      context: context,
      reasoningEnabled: reasoningEnabled && hasUsableParams,
      reasoningEffortEnabled: effortUnusable ? false : reasoningEffortEnabled,
      reasoningParamSelections: panelParamValues,
      reasoningParams: widget.reasoningParams,
      onReasoningToggle: (value) {
        final toggle = widget.reasoningParams
            .where((p) => p.isReasoningToggle)
            .firstOrNull;
        if (toggle != null)
          widget.onParameterEdit?.call(toggle.paramName, {'enabled': value});
        ref.read(reasoningEnabledProvider.notifier).state = value;
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setBool('reasoning_enabled', value),
        );
      },
      onReasoningEffortToggle: (value) {
        if (effortParam != null)
          widget.onParameterEdit
              ?.call(effortParam.paramName, {'enabled': value});
        ref.read(reasoningEffortEnabledProvider.notifier).state = value;
        // Keep the active effort in sync with the toggle. The remembered
        // value is retained separately and restored only when still valid.
        final current =
            Map<String, String>.from(ref.read(reasoningParamValuesProvider));
        if (value) {
          final remembered = ref.read(reasoningEffortMemoryProvider);
          if (effortParam != null &&
              effortParam.isUsable &&
              effortParam.options.contains(remembered)) {
            current[effortParam.paramName] = remembered;
            ref.read(reasoningParamValuesProvider.notifier).state = current;
            ref.read(reasoningEffortProvider.notifier).state = remembered;
          } else {
            if (effortParam != null) {
              current.remove(effortParam.paramName);
              ref.read(reasoningParamValuesProvider.notifier).state = current;
            }
            ref.read(reasoningEffortProvider.notifier).state = '';
          }
        } else {
          if (effortParam != null &&
              current.remove(effortParam.paramName) != null) {
            ref.read(reasoningParamValuesProvider.notifier).state = current;
          }
          ref.read(reasoningEffortProvider.notifier).state = '';
        }
        // Keep reasoningEffortProvider in sync with the map so the two
        // sources of truth can't diverge after an off→on cycle (requests
        // use the map; this string is persisted alongside it).
        if (value && effortParam != null) {
          final mapValue = current[effortParam.paramName];
          if (mapValue != null && mapValue.isNotEmpty) {
            ref.read(reasoningEffortProvider.notifier).state = mapValue;
          } else {
            ref.read(reasoningEffortProvider.notifier).state = '';
          }
        }
      },
      onReasoningParamChanged: (paramName, value) {
        final current = Map<String, String>.from(
          ref.read(reasoningParamValuesProvider),
        );
        current[paramName] = value;
        ref.read(reasoningParamValuesProvider.notifier).state = current;
        // Sync reasoningEffortProvider when an effort param changes
        // so the effort value is available for API calls (chat_page sends
        // it via ChatAdapter.sendStreamWithTools).
        if (effortParam != null && paramName == effortParam.paramName) {
          ref.read(reasoningEffortProvider.notifier).state = value;
          ref.read(reasoningEffortMemoryProvider.notifier).state = value;
          _persistGlobalReasoningEffort(value);
        }
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString('reasoning_params', current.toString()),
        );
      },
    );
  }

  void _showCustomParamsPanel() {
    Map<String, String> defaultValues() => {
          for (final param in widget.customParams)
            if (param.paramName.trim().isNotEmpty &&
                (param.type == 'json'
                    ? param.defaultValue.trim().isNotEmpty
                    : param.options.isNotEmpty ||
                        (param.optionOrder.isEmpty &&
                            param.defaultValue.trim().isNotEmpty) ||
                        param.type == 'boolean'))
              param.paramName: param.type == 'json'
                  ? param.defaultValue
                  : param.options.isNotEmpty
                      ? param.options.first
                      : param.optionOrder.isEmpty &&
                              param.defaultValue.trim().isNotEmpty
                          ? param.defaultValue
                          : 'true',
        };
    final storedCustomValues = ref.read(customParamValuesProvider);
    final customParamValues = Map<String, String>.from(
      storedCustomValues ?? widget.resolvedCustomSelections ?? defaultValues(),
    );
    var normalizedJsonValues = false;
    for (final param in widget.customParams.where((p) => p.type == 'json')) {
      if (customParamValues.containsKey(param.paramName)) {
        if (param.defaultValue.trim().isEmpty) {
          customParamValues.remove(param.paramName);
          normalizedJsonValues = true;
        } else if (customParamValues[param.paramName] != param.defaultValue) {
          customParamValues[param.paramName] = param.defaultValue;
          normalizedJsonValues = true;
        }
      }
    }
    // Once the panel opens, store the visible defaults as its runtime state;
    // subsequent switches then form the complete set sent with requests.
    if (storedCustomValues == null || normalizedJsonValues) {
      ref.read(customParamValuesProvider.notifier).state =
          Map<String, String>.from(customParamValues);
    }
    showCustomReasoningParamsPanel(
      context: context,
      reasoningEnabled: ref.read(reasoningEnabledProvider),
      reasoningParamSelections: ref.read(reasoningParamValuesProvider),
      reasoningParams: widget.reasoningParams,
      onReasoningParamChanged: (paramName, value) {
        widget.onParameterEdit?.call(paramName, {'value': value});
        final current = Map<String, String>.from(
          ref.read(reasoningParamValuesProvider),
        );
        current[paramName] = value;
        ref.read(reasoningParamValuesProvider.notifier).state = current;
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString('reasoning_params', current.toString()),
        );
      },
      onCustomParamToggle: (ReasoningParam param, enabled) {
        widget.onParameterEdit?.call(param.paramName, {'enabled': enabled});
        final current = Map<String, String>.from(
          ref.read(reasoningParamValuesProvider),
        );
        if (enabled) {
          if (param.options.isNotEmpty) {
            current.putIfAbsent(param.paramName, () => param.options.first);
          } else if (param.type == 'boolean') {
            current[param.paramName] = 'true';
          }
        } else {
          current.remove(param.paramName);
        }
        ref.read(reasoningParamValuesProvider.notifier).state = current;
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString('reasoning_params', current.toString()),
        );
      },
      configuredCustomParams: widget.customParams,
      configuredCustomParamSelections: customParamValues,
      onConfiguredCustomParamChanged: (paramName, value) {
        widget.onParameterEdit?.call(paramName, {'value': value});
        final current = Map<String, String>.from(
          ref.read(customParamValuesProvider) ?? customParamValues,
        );
        current[paramName] = value;
        ref.read(customParamValuesProvider.notifier).state = current;
      },
      onConfiguredCustomParamToggle: (param, enabled) {
        widget.onParameterEdit?.call(param.paramName, {'enabled': enabled});
        if (param.paramName.trim().isEmpty) return;
        final current = Map<String, String>.from(
          ref.read(customParamValuesProvider) ?? customParamValues,
        );
        if (enabled) {
          if (param.type == 'json' && param.defaultValue.trim().isNotEmpty) {
            current[param.paramName] = param.defaultValue;
          } else {
            final options = param.optionOrder.isNotEmpty
                ? param.optionOrder
                : param.options;
            if (options.isNotEmpty) {
              if (!options.contains(current[param.paramName])) {
                current[param.paramName] = options.first;
              }
            } else if (param.type == 'boolean') {
              current[param.paramName] = 'true';
            } else if (param.defaultValue.trim().isNotEmpty) {
              current[param.paramName] = param.defaultValue;
            }
          }
        } else {
          current.remove(param.paramName);
        }
        ref.read(customParamValuesProvider.notifier).state = current;
      },
    );
  }
}
