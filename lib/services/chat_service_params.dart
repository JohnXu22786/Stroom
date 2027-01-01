part of 'chat_service.dart';

/// Sentinel value used to mark a custom param that should be omitted from
/// the request body (e.g. because its JSON value failed to parse). Distinct
/// from null, which is a legitimate value to send for some params.
class _OmittedSentinel {
  const _OmittedSentinel();
}

/// Single shared instance of the sentinel (used by tests for type matching).
const _OmittedSentinel _kOmittedSentinelInstance = _OmittedSentinel();

extension _ChatServiceParamsExt on ChatService {
  /// Returns the effective temperature considering assistant overrides.
  /// Priority: assistant > model > provider（供应商级是兜底默认值，
  /// 与 top_p 等参数的层级一致——此前供应商面板的温度开关保存后从未
  /// 发送，属死配置）。Returns null when no temperature toggle is enabled
  /// (assistant, model or provider).
  double? get _effectiveTemperature {
    final assistant = _assistantSettings;
    final assistantOverrides = assistant == null
        ? null
        : Map<String, Map<String, dynamic>>.from(assistant.llmParamOverrides);
    if (assistant != null && assistant.enableTemperature) {
      _mergeLegacyAssistantParameter(
        assistantOverrides!,
        'temperature',
        assistant.temperature,
      );
    }
    final assistantLayer = assistantOverrides == null
        ? null
        : {'llmParamOverrides': assistantOverrides};
    final resolved = resolveLlmParameter(
      parameter: 'temperature',
      enabledKey: 'enableTemperature',
      valueKey: 'temperature',
      layers: [
        _providerConfig?.typeConfig,
        _modelConfig?.typeConfig,
        assistantLayer,
      ],
    );
    final value = resolved.value;
    return resolved.enabled == true && value is num ? value.toDouble() : null;
  }

  /// Returns the effective maxTokens considering assistant overrides.
  /// Priority: assistant > model > provider. Returns null when no
  /// max_tokens toggle is enabled (assistant, model or provider).
  int? get _effectiveMaxTokens {
    final assistant = _assistantSettings;
    final assistantOverrides = assistant == null
        ? null
        : Map<String, Map<String, dynamic>>.from(assistant.llmParamOverrides);
    if (assistant != null && assistant.enableMaxTokens) {
      _mergeLegacyAssistantParameter(
        assistantOverrides!,
        'max_tokens',
        assistant.maxTokens,
      );
    }
    final assistantLayer = assistantOverrides == null
        ? null
        : {'llmParamOverrides': assistantOverrides};
    final model = _modelConfig?.typeConfig;
    final resolved = resolveLlmParameter(
      parameter: 'max_tokens',
      enabledKey: 'enableMaxTokens',
      valueKey: 'maxTokens',
      layers: [
        _providerConfig?.typeConfig,
        if (model != null)
          {
            ...model,
            if (!model.containsKey('maxTokens') && model['context'] is num)
              'maxTokens': model['context'],
          },
        assistantLayer,
      ],
    );
    final value = resolved.value;
    return resolved.enabled == true && value is num ? value.toInt() : null;
  }

  /// Build extraParams map from typeConfig and customParams for the API call.
  /// Merges provider-level and model-level standard LLM params + [ProviderParam]s
  /// with assistant-level [CustomParameter]s.
  /// Rule: ALL enabled params from provider AND model are used.
  ///       If duplicate names, model's value wins.
  /// Assistant-level params take final precedence.
  /// Reasoning toggle params from both layers are sent only when [reasoning]
  /// is true. Additional reasoning params are also sent only when [reasoning]
  /// is true and a value was selected for them.
  ///
  /// Custom params with invalid JSON values are omitted from the result (and
  /// NOT sent as quoted strings). The omission is logged so the user can
  /// find the offending config in the model settings page.
  Map<String, dynamic> _buildExtraParams({
    bool reasoning = false,
    Map<String, String> reasoningParamValues = const {},
    Map<String, String>? customParamValues,
  }) {
    final result = <String, dynamic>{};
    // frequency_penalty, presence_penalty and seed belong to Chat Completions.
    // Keep custom params untouched, but don't synthesize these built-ins for
    // protocols whose official APIs reject them.
    final includeOpenAiOnlyParams =
        _protocol.name != 'responses' && _protocol.name != 'anthropic';
    final providerFlatJsonMaps = <String>{};
    final providerJsonMaps = <String>{};
    final providerNestedParamNames = <String>{};
    final retainedCustomParamValues = <String, dynamic>{};
    final assistant = _assistantSettings;
    final assistantParamOverrides = assistant == null
        ? null
        : Map<String, Map<String, dynamic>>.from(assistant.llmParamOverrides);
    if (assistant != null) {
      final legacyAssistantParams = <String, (bool, Object?)>{
        'top_p': (assistant.enableTopP, assistant.topP),
        'frequency_penalty': (
          assistant.enableFrequencyPenalty,
          assistant.frequencyPenalty,
        ),
        'presence_penalty': (
          assistant.enablePresencePenalty,
          assistant.presencePenalty,
        ),
        'seed': (assistant.enableSeed, assistant.seed),
      };
      for (final entry in legacyAssistantParams.entries) {
        if (entry.value.$1) {
          _mergeLegacyAssistantParameter(
            assistantParamOverrides!,
            entry.key,
            entry.value.$2,
          );
        }
      }
    }
    final assistantParamLayer = assistantParamOverrides == null
        ? null
        : {'llmParamOverrides': assistantParamOverrides};

    void addResolvedParameter(
      String parameter,
      String enabledKey,
      String valueKey, {
      bool openAiOnly = false,
      bool integer = false,
    }) {
      if (openAiOnly && !includeOpenAiOnlyParams) return;
      final resolved = resolveLlmParameter(
        parameter: parameter,
        enabledKey: enabledKey,
        valueKey: valueKey,
        layers: [
          _providerConfig?.typeConfig,
          _modelConfig?.typeConfig,
          assistantParamLayer,
        ],
      );
      final value = resolved.value;
      if (resolved.enabled != true || value is! num) return;
      result[parameter] = integer ? value.toInt() : value.toDouble();
    }

    String? reasoningSelectionFor(ReasoningParam parameter) {
      final name = parameter.paramName;
      if (parameter.isEffortParam &&
          standardEffortKeys.contains(name) &&
          reasoningParamValues.containsKey(name) &&
          assistant?.llmParamOverrides.containsKey(name) == true) {
        // The active provider maps the canonical effort to its own wire path.
        return null;
      }
      final providerOverrides =
          _providerConfig?.typeConfig['llmParamOverrides'];
      final modelOverrides = _modelConfig?.typeConfig['llmParamOverrides'];
      final providerOverride =
          providerOverrides is Map ? providerOverrides[name] : null;
      final modelOverride = modelOverrides is Map ? modelOverrides[name] : null;
      final assistantOverride = assistant?.llmParamOverrides[name];
      final resolved = resolveLlmParameter(
        parameter: name,
        enabledKey: 'enabled',
        valueKey: 'value',
        layers: [
          if (providerOverride is Map)
            {
              'llmParamOverrides': {name: providerOverride}
            },
          if (modelOverride is Map)
            {
              'llmParamOverrides': {name: modelOverride}
            },
          if (assistantOverride != null)
            {
              'llmParamOverrides': {name: assistantOverride}
            },
        ],
      );
      if (resolved.enabled == false) return null;
      if (resolved.value != null) return resolved.value.toString();
      return reasoningParamValues[name];
    }

    // Discover explicit empty JSON parents across both custom-param layers
    // before applying either layer. Provider and model params are assembled
    // separately below, but an invalid descendant in either layer must not
    // erase a valid `{}` parent from the other layer.
    final emptyJsonParents = <String>{};
    for (final customParams in [
      _providerConfig?.customParams,
      _modelConfig?.customParams,
    ]) {
      if (customParams == null) continue;
      for (final cp in customParams) {
        if (cp.type != 'json') continue;
        try {
          final value = ChatService.parseJsonValue(cp.defaultValue);
          if (value is Map && value.isEmpty) {
            emptyJsonParents.add(cp.paramName);
          }
        } on FormatException {
          // Invalid JSON is handled and logged by the normal coercion path.
        }
      }
    }

    // 1. Provider-level params first (defaults)
    // 配置值可能为 null（UI 保存路径的残留/损坏数据）：as num 强转
    // 会抛 TypeError 让整次请求失败，统一判空跳过。
    if (_providerConfig != null) {
      // Provider-level custom params
      // 点号参数名（如 `provider.only`）展开为嵌套 JSON，
      // 与推理参数的 setNestedParam 语义一致。
      _setCustomParams(
        result,
        _providerConfig.customParams,
        emptyJsonParents: emptyJsonParents,
        source: 'provider',
        flatJsonMapNames: providerFlatJsonMaps,
        jsonMapNames: providerJsonMaps,
        preserveNestedParamNames: providerNestedParamNames,
        customParamValues: customParamValues,
        llmParamOverrides: _providerConfig.typeConfig['llmParamOverrides'],
        retainedCustomParamValues: retainedCustomParamValues,
      );
      providerNestedParamNames.addAll(
        _providerConfig.customParams
            .map((param) => param.paramName)
            .where((name) => name.contains('.')),
      );

      // Provider-level reasoning params:
      // - The reasoning toggle (isReasoningToggle=true) is sent only when
      //   reasoning is on. When off, omission lets the API use its default.
      // - Additional reasoning params are only sent when reasoning is ON
      //   and a value was selected for them AND the param is usable
      //   ([ReasoningParam.isUsable]): a name-only param (no options,
      //   non-boolean) has no selectable value in the panel — a map entry
      //   for it can only be stale, so it must not be sent (sending the
      //   param name itself would inject garbage into the request body).
      //   注意：供应商层的运行时开关以「已选值是否存在」为准（聊天面板
      //   切换通过写入/移除参数值生效，不修改共享的供应商配置对象），
      //   因此这里不检查 rp.enabled。
      ReasoningParam? providerToggleParam;
      final providerExtraParams = <ReasoningParam>[];
      for (final rp in _providerConfig.reasoningParams) {
        if (rp.isReasoningToggle) {
          providerToggleParam = rp;
        } else {
          providerExtraParams.add(rp);
        }
      }

      if (reasoning &&
          providerToggleParam != null &&
          providerToggleParam.isFilledToggle) {
        // boolean 类型开关没有开/关值（输入框隐藏）：空值按
        // 'true'/'false' 发送。
        final onValue = providerToggleParam.onValue;
        final offValue = providerToggleParam.offValue;
        final toggleValue = reasoning
            ? ((onValue?.trim().isNotEmpty ?? false) ? onValue! : 'true')
            : ((offValue?.trim().isNotEmpty ?? false) ? offValue! : 'false');
        ChatService._setReasoningParam(
          result,
          providerToggleParam,
          toggleValue,
          source: 'provider',
        );
        providerNestedParamNames.add(providerToggleParam.paramName);
      }

      if (reasoning) {
        // 模型有自己的力度参数时，供应商的力度参数被模型版本遮蔽
        // （合并视图与面板均不显示它）：跳过——陈旧值会注入请求且
        // UI 无法清除。
        final hasModelEffort =
            findEffortParam(_modelConfig!.reasoningParams) != null;
        for (final rp in providerExtraParams) {
          if (rp.paramName.trim().isEmpty) continue;
          if (hasModelEffort && rp.isEffortParam) continue;
          // 模型有同名参数时，合并视图以模型版本为准（模型参数在前，
          // 供应商同名参数被遮蔽）：由模型循环负责发送，这里跳过。
          if (_modelConfig.reasoningParams
              .any((m) => m.paramName == rp.paramName)) {
            continue;
          }
          // 不可用参数（仅参数名、无选项值、非布尔）没有可选值，面板
          // 开关不可用；map 中即使残留旧值也不得发送（UI 无法再选择它）。
          if (!rp.isUsable) continue;
          final selectedValue = reasoningSelectionFor(rp);
          if (selectedValue != null && selectedValue.isNotEmpty) {
            ChatService._setReasoningParam(
              result,
              rp,
              selectedValue,
              source: 'provider',
            );
            providerNestedParamNames.add(rp.paramName);
          }
        }
      }
    }

    // 2. Model-level params (override provider params on name collision)
    // 同 provider 层：null/非 num 值判空跳过，避免 TypeError 整请求失败。
    // Model-level custom params
    // 点号参数名（如 `provider.only`）展开为嵌套 JSON。
    _setCustomParams(
      result,
      _modelConfig!.customParams,
      emptyJsonParents: emptyJsonParents,
      source: 'model',
      replaceFlatJsonMapNames: providerFlatJsonMaps,
      jsonMapNames: providerJsonMaps,
      preserveNestedParamNames: providerNestedParamNames,
      customParamValues: customParamValues,
      llmParamOverrides: _modelConfig.typeConfig['llmParamOverrides'],
      retainedCustomParamValues: retainedCustomParamValues,
    );

    // Model-level reasoning params:
    // - The reasoning toggle param (isReasoningToggle=true) is sent only
    //   when reasoning is on; when off it is omitted.
    //   If the toggle fields are all empty, skip it entirely (no toggle configured).
    // - Additional reasoning params (isReasoningToggle=false) are only sent
    //   when reasoning is ON and the param's own enabled flag is set.
    //   They send the selected value from reasoningParamValues.
    // 位置在助手层之前：同名冲突时按「供应商 < 模型 < 助手」的层级规则，
    // 助手层自定义参数/设置拥有最终优先级（见下方注释）。
    ReasoningParam? toggleParam;
    final extraParams = <ReasoningParam>[];
    for (final rp in _modelConfig.reasoningParams) {
      if (rp.isReasoningToggle) {
        toggleParam = rp;
      } else {
        extraParams.add(rp);
      }
    }

    // Only send reasoning toggle if it exists AND is filled (has a paramName)
    if (reasoning && toggleParam != null && toggleParam.isFilledToggle) {
      // boolean 类型开关没有开/关值（输入框隐藏）：空值按
      // 'true'/'false' 发送。
      final onValue = toggleParam.onValue;
      final offValue = toggleParam.offValue;
      final toggleValue = reasoning
          ? ((onValue?.trim().isNotEmpty ?? false) ? onValue! : 'true')
          : ((offValue?.trim().isNotEmpty ?? false) ? offValue! : 'false');
      ChatService._setReasoningParam(
        result,
        toggleParam,
        toggleValue,
        source: 'model',
      );
    }

    // Additional reasoning params: only sent when global toggle is ON.
    // 运行时开关以「已选值是否存在」为准（聊天面板切换通过写入/移除
    // 参数值生效）：有已选值即发送，不再检查配置里的 enabled 标记——
    // 该标记只是新建参数的默认状态，面板激活后以已选值为准，且激活
    // 状态能跨重启保留（旧行为下重启后已激活参数会静默失效）。
    if (reasoning) {
      for (final rp in extraParams) {
        if (rp.paramName.trim().isEmpty) continue;
        // 不可用参数（仅参数名、无选项值、非布尔）没有可选值，面板
        // 开关不可用；map 中即使残留旧值也不得发送（UI 无法再选择它）。
        if (!rp.isUsable) continue;
        final selectedValue = reasoningSelectionFor(rp);
        if (selectedValue != null && selectedValue.isNotEmpty) {
          ChatService._setReasoningParam(
            result,
            rp,
            selectedValue,
            source: 'model',
          );
        }
      }
    }

    if (reasoning && assistant != null) {
      for (final rp in assistant.reasoningParams) {
        if (rp.isReasoningToggle || rp.isEffortParam || !rp.isUsable) continue;
        final selected = reasoningSelectionFor(rp);
        if (selected != null && selected.isNotEmpty) {
          ChatService._setReasoningParam(result, rp, selected,
              source: 'assistant');
        }
      }
    }

    // Assistant-level custom params (override model-level on name collision)
    // 点号参数名同样展开为嵌套 JSON。
    if (_assistantCustomParams != null) {
      for (final cp in _assistantCustomParams!) {
        if (cp.name.trim().isEmpty) continue;
        final override = assistant?.llmParamOverrides[cp.name];
        if (override != null && override['enabled'] == false) {
          setNestedParam(result, cp.name, const _OmittedSentinel());
          continue;
        }
        final overrideValue = override != null && override.containsKey('value')
            ? override['value']
            : null;
        final value = ChatService._coerceAssistantCustomParam(
          overrideValue == null
              ? cp
              : CustomParameter(
                  name: cp.name,
                  type: cp.type,
                  value: overrideValue,
                ),
        );
        setNestedParam(
          result,
          cp.name,
          value,
        );
      }
    }

    // Assistant sparse overrides can target provider/model custom params even
    // when the assistant has no separate CustomParameter row for that name.
    if (assistant != null) {
      final customDefinitions = <String, CustomParam>{
        for (final param in [
          ...?_providerConfig?.customParams,
          ..._modelConfig.customParams,
        ])
          param.paramName: param,
      };
      for (final entry in assistant.llmParamOverrides.entries) {
        if (_assistantCustomParams?.any((param) => param.name == entry.key) ??
            false) {
          continue;
        }
        final definition = customDefinitions[entry.key];
        final override = entry.value;
        if (definition == null) continue;
        if (override['enabled'] == false) {
          setNestedParam(result, entry.key, const _OmittedSentinel());
        } else if (override['enabled'] == true &&
            !override.containsKey('value') &&
            retainedCustomParamValues.containsKey(entry.key)) {
          setNestedParam(
            result,
            entry.key,
            retainedCustomParamValues[entry.key],
          );
        } else if (override.containsKey('value')) {
          final rawValue = override['value'];
          final value = definition.type == 'json' && rawValue is! String
              ? rawValue
              : ChatService._coerceCustomParam(
                  entry.key,
                  definition.type,
                  rawValue?.toString() ?? '',
                  source: 'assistant',
                );
          setNestedParam(result, entry.key, value);
        }
      }
    }

    // Session selections are the final, complete custom-parameter layer. Apply
    // them after sparse configuration resolution so neither an upper-layer
    // toggle nor a retained inherited value can override the current session.
    if (customParamValues != null) {
      final customTypes = <String, String>{
        for (final param in [
          ...?_providerConfig?.customParams,
          ..._modelConfig.customParams,
        ])
          param.paramName: param.type,
        for (final param in _assistantCustomParams ?? const <CustomParameter>[])
          param.name: param.type,
      };
      final orderedCustomTypes = customTypes.entries.toList()
        ..sort(
          (a, b) => a.key.split('.').length.compareTo(
                b.key.split('.').length,
              ),
        );
      for (final entry in orderedCustomTypes) {
        final selected = customParamValues[entry.key];
        if (selected == null) {
          setNestedParam(result, entry.key, const _OmittedSentinel());
        } else {
          final value = ChatService._coerceCustomParam(
            entry.key,
            entry.value,
            selected,
            source: 'session',
          );
          setNestedParam(
            result,
            entry.key,
            value,
            replaceExistingMap:
                entry.value == 'json' && !entry.key.contains('.'),
          );
        }
      }
    }

    addResolvedParameter('top_p', 'enableTopP', 'topP');
    addResolvedParameter(
      'frequency_penalty',
      'enableFrequencyPenalty',
      'frequencyPenalty',
      openAiOnly: true,
    );
    addResolvedParameter(
      'presence_penalty',
      'enablePresencePenalty',
      'presencePenalty',
      openAiOnly: true,
    );
    addResolvedParameter(
      'seed',
      'enableSeed',
      'seed',
      openAiOnly: true,
      integer: true,
    );

    return ChatService._stripOmitted(result);
  }

  void _mergeLegacyAssistantParameter(
    Map<String, Map<String, dynamic>> overrides,
    String parameter,
    Object? legacyValue,
  ) {
    final override = overrides.putIfAbsent(parameter, () => {});
    override.putIfAbsent('enabled', () => true);
    override.putIfAbsent('value', () => legacyValue);
  }

  /// 自定义参数的生效值：
  /// - json 类型始终用 defaultValue（大输入框/全屏编辑的内容）；
  /// - string/number 优先第一个选项，其次 defaultValue；
  /// - boolean 无参数值，默认发送 'true'（配置了即开启）。
  static String _customParamEffectiveValue(CustomParam cp) {
    if (cp.type == 'json') return cp.defaultValue;
    if (cp.options.isNotEmpty) return cp.options.first;
    if (cp.defaultValue.trim().isNotEmpty) return cp.defaultValue;
    if (cp.type == 'boolean') return 'true';
    return '';
  }

  /// Apply a layer's custom params while ensuring JSON objects are present
  /// before any dotted children beneath them. This lets those children merge
  /// into the object regardless of saved order; their later assignment
  /// through [setNestedParam] retains the documented nested-path-wins policy.
  void _setCustomParams(
    Map<String, dynamic> result,
    List<CustomParam> customParams, {
    required Set<String> emptyJsonParents,
    required String source,
    Set<String>? flatJsonMapNames,
    Set<String>? replaceFlatJsonMapNames,
    Set<String>? jsonMapNames,
    required Set<String> preserveNestedParamNames,
    Map<String, String>? customParamValues,
    dynamic llmParamOverrides,
    required Map<String, dynamic> retainedCustomParamValues,
  }) {
    if (source == 'model') {
      preserveNestedParamNames.addAll(
        customParams
            .map((param) => param.paramName)
            .where((name) => name.contains('.')),
      );
    }

    bool isJsonParent(CustomParam param) =>
        param.type == 'json' &&
        customParams.any(
          (other) => other.paramName.startsWith('${param.paramName}.'),
        );

    final jsonParents = customParams.where(isJsonParent).toList()
      ..sort(
        (a, b) => a.paramName.split('.').length.compareTo(
              b.paramName.split('.').length,
            ),
      );
    final orderedParams = [
      ...jsonParents,
      ...customParams.where((param) => !isJsonParent(param)),
    ];
    for (final cp in orderedParams) {
      if (cp.paramName.trim().isEmpty) continue;

      final sparseOverrides =
          llmParamOverrides is Map ? llmParamOverrides : null;
      final hasSparseOverrideMap = llmParamOverrides is Map;
      final sparseOverride = sparseOverrides?[cp.paramName];
      if (hasSparseOverrideMap && sparseOverride is! Map) {
        // A sparse layer without this parameter leaves the lower layer intact.
        continue;
      }
      if (sparseOverride is Map && sparseOverride['enabled'] == false) {
        final explicitValue = sparseOverride['value'];
        if (explicitValue != null) {
          retainedCustomParamValues[cp.paramName] =
              ChatService._coerceCustomParam(
            cp.paramName,
            cp.type,
            cp.type == 'json' && explicitValue is! String
                ? jsonEncode(explicitValue)
                : explicitValue.toString(),
            source: source,
          );
        } else if (!retainedCustomParamValues.containsKey(cp.paramName)) {
          final inheritedValue = _nestedParameterValue(result, cp.paramName);
          retainedCustomParamValues[cp.paramName] =
              inheritedValue is _OmittedSentinel
                  ? ChatService._coerceCustomParam(
                      cp.paramName,
                      cp.type,
                      _customParamEffectiveValue(cp),
                      source: source,
                    )
                  : inheritedValue;
        }
        setNestedParam(
          result,
          cp.paramName,
          const _OmittedSentinel(),
          replaceExistingMap: cp.type == 'json' && !cp.paramName.contains('.'),
        );
        continue;
      }
      if (sparseOverride is Map &&
          !sparseOverride.containsKey('value') &&
          customParamValues?.containsKey(cp.paramName) != true) {
        // Enabled independently at this layer; retain the lower layer value.
        if (sparseOverride['enabled'] == true &&
            retainedCustomParamValues.containsKey(cp.paramName)) {
          setNestedParam(
            result,
            cp.paramName,
            retainedCustomParamValues[cp.paramName],
          );
        }
        continue;
      }

      // A null map preserves the historic config-default behavior. Once the
      // user changes a custom parameter in the composer, the map becomes the
      // complete enabled/value set and absent names are intentionally off.
      if (customParamValues != null &&
          !customParamValues.containsKey(cp.paramName)) {
        // Mask a dotted path from an already-applied JSON parent (or a
        // provider default) so an off switch really removes it from the body.
        setNestedParam(
          result,
          cp.paramName,
          const _OmittedSentinel(),
          replaceExistingMap: cp.type == 'json' && !cp.paramName.contains('.'),
        );
        continue;
      }
      if (source == 'model' &&
          cp.options.isEmpty &&
          cp.optionOrder.isNotEmpty &&
          (cp.type == 'string' || cp.type == 'number') &&
          customParamValues == null) {
        // An explicit saved option order distinguishes an intentional
        // all-unchecked selection from legacy params that have no options.
        // Replace any provider-layer value with an omission marker so the
        // inherited default is removed from the final request as well.
        final nestedValues = _nestedParamValues(
          result,
          cp.paramName,
          preserveNestedParamNames,
        );
        setNestedParam(
          result,
          cp.paramName,
          nestedValues.isEmpty ? const _OmittedSentinel() : nestedValues,
          replaceExistingMap: jsonMapNames?.contains(cp.paramName) == true,
        );
        continue;
      }
      final sparseValue =
          sparseOverride is Map && sparseOverride.containsKey('value')
              ? sparseOverride['value']
              : null;
      final defaultValue = sparseValue == null
          ? _customParamEffectiveValue(cp)
          : cp.type == 'json'
              ? jsonEncode(sparseValue)
              : sparseValue.toString();
      final value = ChatService._coerceCustomParam(
        cp.paramName,
        cp.type,
        customParamValues?[cp.paramName] ?? defaultValue,
        source: source,
      );
      final hasEmptyJsonParent = emptyJsonParents.any(
        (parent) => cp.paramName.startsWith('$parent.'),
      );
      if (value is _OmittedSentinel && hasEmptyJsonParent) {
        // Do not let an invalid descendant turn an explicitly configured `{}`
        // into a wrapper that _stripOmitted would mistake for an all-invalid
        // branch and remove.
        continue;
      }
      setNestedParam(
        result,
        cp.paramName,
        value,
        replaceExistingMap:
            replaceFlatJsonMapNames?.contains(cp.paramName) == true &&
                (cp.type == 'json' ||
                    !customParams.any(
                      (other) => other.paramName.startsWith('${cp.paramName}.'),
                    )),
      );
      if (cp.type == 'json' && value is Map && value.isEmpty) {
        emptyJsonParents.add(cp.paramName);
      }
      if (cp.type == 'json' && value is Map) {
        jsonMapNames?.add(cp.paramName);
      }
      if (cp.type == 'json' &&
          value is Map &&
          !cp.paramName.contains('.') &&
          !customParams.any(
            (other) => other.paramName.startsWith('${cp.paramName}.'),
          )) {
        // A model JSON object may replace a provider JSON object with the same
        // flat key. Maps assembled from dotted descendants keep nested-path
        // precedence and are deliberately excluded.
        flatJsonMapNames?.add(cp.paramName);
      }
    }
  }
}

Map<String, dynamic> _nestedParamValues(
  Map<String, dynamic> params,
  String parent,
  Set<String> nestedParamNames,
) {
  dynamic parentValue = params;
  for (final part in parent.split('.')) {
    if (parentValue is Map && parentValue.containsKey(part)) {
      parentValue = parentValue[part];
    } else {
      return {};
    }
  }
  if (parentValue is! Map) return {};

  final retained = <String, dynamic>{};
  for (final name in nestedParamNames) {
    if (!name.startsWith('$parent.')) continue;
    final relativeName = name.substring(parent.length + 1);
    dynamic value = parentValue;
    var found = true;
    for (final part in relativeName.split('.')) {
      if (value is Map && value.containsKey(part)) {
        value = value[part];
      } else {
        found = false;
        break;
      }
    }
    if (found && value is! _OmittedSentinel) {
      setNestedParam(retained, relativeName, value);
    }
  }
  return retained;
}

dynamic _nestedParameterValue(Map<String, dynamic> params, String name) {
  dynamic value = params;
  for (final part in name.split('.')) {
    if (value is! Map || !value.containsKey(part)) {
      return const _OmittedSentinel();
    }
    value = value[part];
  }
  return value;
}
