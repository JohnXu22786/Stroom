part of 'llm_model_config_page.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

/// 上下文长度常用备选值（点击输入框时弹出，也可直接输入）。
const List<String> kContextLengthSuggestions = [
  '1024',
  '2048',
  '4096',
  '8192',
  '65536',
  '131072',
  '262144',
  '1048576',
];

extension _BuildSectionsExt on _LlmModelConfigPageState {
  List<Widget> _buildBasicSettingsSection(ColorScheme cs) {
    return [
      // ==========================================================
      // 基本设置
      // ==========================================================
      Text(
        AppLocalizations.of(context)!.assistantBasicTab,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 16,
          color: cs.primary,
        ),
      ),
      const SizedBox(height: 12),

      // 模型名称
      LabeledTextField(
        label: AppLocalizations.of(context)!.modelNameLabel,
        controller: _nameController,
        hintText: AppLocalizations.of(context)!.modelNameHint,
        constrainedHint: true,
      ),
      const SizedBox(height: 16),

      // 模型 ID
      LabeledTextField(
        label: AppLocalizations.of(context)!.modelIdLabel,
        controller: _modelIdController,
        hintText: AppLocalizations.of(context)!.modelIdExample('gpt-4o'),
        required: true,
        constrainedHint: true,
      ),
      const SizedBox(height: 16),

      // 上下文长度
      LabeledTextField(
        label: AppLocalizations.of(context)!.llmContextLength,
        controller: _contextController,
        hintText: AppLocalizations.of(context)!.llmContextHint,
        required: true,
        constrainedHint: true,
        keyboardType: TextInputType.number,
        description: AppLocalizations.of(context)!.llmContextHelp,
        suggestions: kContextLengthSuggestions,
      ),
      const SizedBox(height: 24),
    ];
  }

  List<Widget> _buildReasoningSection(ColorScheme cs) {
    // 外包 KeyedSubtree：reset 还原后重建整个推理区，让输入框
    // 显示还原后的值（TextFormField 的 internal state 不跟随
    // initialValue 更新）。
    return [
      KeyedSubtree(
        key: ValueKey('reasoning-section-$_reasoningResetVersion'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: _buildReasoningSectionInner(cs),
        ),
      ),
    ];
  }

  List<Widget> _buildReasoningSectionInner(ColorScheme cs) {
    return [
      // ==========================================================
      // 推理参数（可开关，每个参数独立控制）
      // ==========================================================
      LlmParamSection(
        title: AppLocalizations.of(context)!.llmReasoningParams,
        children: [
          _buildReasoningToggleSection(cs),
          _buildReasoningEffortSection(cs),
        ],
      ),
      Center(
        child: TextButton.icon(
          icon: const Icon(Icons.add, size: 16),
          label: ConstrainedText(
            AppLocalizations.of(context)!.llmAddReasoningParam,
            style: const TextStyle(fontSize: 13),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: _addReasoningParam,
        ),
      ),

      // 附加推理参数（通过「添加推理参数」按钮添加，拖拽把手排序）
      if (_additionalReasoningParams.isNotEmpty)
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: _additionalReasoningParams.length,
          onReorderItem: _reorderAdditionalParam,
          itemBuilder: (context, i) {
            // 拖拽动画期间 framework 可能用临时索引请求构建，
            // 越界时返回空占位，避免重建过程中的越界崩溃
            final additional = _additionalReasoningParams;
            if (i >= additional.length) {
              return const SizedBox.shrink(key: ValueKey('rlv-placeholder'));
            }
            final param = additional[i];
            return KeyedSubtree(
              // ReorderableListView 要求每个 item 有 key；用实例身份
              // 保证拖拽动画期间 key 稳定
              key: ValueKey('add-param-${identityHashCode(param)}'),
              child: _buildAdditionalReasoningParamCard(param, i, cs),
            );
          },
        ),
      const SizedBox(height: 24),
    ];
  }

  void _resetLlmParam(String name) {
    final providerConfig =
        widget.provider?.typeConfig ?? const <String, dynamic>{};
    final inherited = readLlmParamOverrides(providerConfig);
    dynamic value(String key, String legacyKey, dynamic fallback) =>
        inherited[key]?['value'] ?? providerConfig[legacyKey] ?? fallback;
    bool enabled(String key, String legacyKey) =>
        inherited[key]?['enabled'] as bool? ??
        providerConfig[legacyKey] as bool? ??
        false;
    setState(() {
      switch (name) {
        case 'temperature':
          _temperature = (value(name, 'temperature', 0.7) as num).toDouble();
          _enableTemperature = enabled(name, 'enableTemperature');
        case 'top_p':
          _topP = (value(name, 'topP', 1.0) as num).toDouble();
          _enableTopP = enabled(name, 'enableTopP');
        case 'frequency_penalty':
          _frequencyPenalty =
              (value(name, 'frequencyPenalty', 0.0) as num).toDouble();
          _enableFrequencyPenalty = enabled(name, 'enableFrequencyPenalty');
        case 'presence_penalty':
          _presencePenalty =
              (value(name, 'presencePenalty', 0.0) as num).toDouble();
          _enablePresencePenalty = enabled(name, 'enablePresencePenalty');
        case 'max_tokens':
          _maxTokensController.text = '${value(name, 'maxTokens', 65536)}';
          _enableMaxTokens = enabled(name, 'enableMaxTokens');
        case 'seed':
          _seedController.text = '${value(name, 'seed', '')}';
          _enableSeed = enabled(name, 'enableSeed');
      }
      _editedLlmParamFields.removeWhere((field) => field.startsWith('$name.'));
      _resetLlmParamFields.addAll({'$name.value', '$name.enabled'});
    });
  }

  List<Widget> _buildLlmParamsSection(ColorScheme cs) {
    final strings = AppLocalizations.of(context)!;
    Widget slider(
      double value,
      double min,
      double max,
      int divisions,
      ValueChanged<double> onChanged,
    ) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                value.toStringAsFixed(2),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ],
        );
    return [
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  AppLocalizations.of(context)!.llmCustomEndpointType,
                ),
                subtitle: Text(
                  AppLocalizations.of(context)!.llmInheritEndpointType,
                ),
                value: _overrideEndpointType,
                onChanged: (v) => setState(() => _overrideEndpointType = v),
              ),
              if (_overrideEndpointType)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DropdownButtonFormField<String>(
                    dropdownColor: StroomMenuStyle.surface(context),
                    borderRadius: StroomMenuStyle.borderRadius,
                    isExpanded: true,
                    initialValue: _endpointType,
                    decoration: InputDecoration(
                      label: ConstrainedText(
                        AppLocalizations.of(context)!.providerEndpointTypeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.hub_outlined, color: Colors.blue),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'openai',
                        child: ConstrainedText(
                          AppLocalizations.of(context)!.llmEndpointOpenAi,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'anthropic',
                        child: ConstrainedText(
                          AppLocalizations.of(context)!.llmEndpointAnthropic,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'responses',
                        child: ConstrainedText(
                          AppLocalizations.of(context)!.endpointResponsesApi,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _endpointType = v);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        AppLocalizations.of(context)!.llmEndpointHelp,
        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
      ),
      const SizedBox(height: 12),
      // A legacy custom wire field replaces its matching built-in row.
      LlmParamSection(
        title: strings.providerLlmParams,
        children: [
          if (!_customParams.any((p) => p.paramName.trim() == 'temperature'))
            LlmParamSettingRow(
              flat: true,
              title: strings.modelTemperature,
              subtitle: 'temperature · ${_temperature.toStringAsFixed(2)}',
              enabled: _enableTemperature,
              canReset: _hasLlmParamOverride('temperature'),
              onReset: () => _resetLlmParam('temperature'),
              onEnabledChanged: (v) => setState(() {
                _enableTemperature = v;
                _editedLlmParamFields.add('temperature.enabled');
              }),
              details: slider(
                _temperature,
                0,
                2,
                40,
                (v) => setState(() {
                  _temperature = v;
                  _editedLlmParamFields.add('temperature.value');
                }),
              ),
            ),
          if (!_customParams.any((p) => p.paramName.trim() == 'top_p'))
            LlmParamSettingRow(
              flat: true,
              title: 'Top P',
              subtitle: 'top_p · ${_topP.toStringAsFixed(2)}',
              enabled: _enableTopP,
              canReset: _hasLlmParamOverride('top_p'),
              onReset: () => _resetLlmParam('top_p'),
              onEnabledChanged: (v) => setState(() {
                _enableTopP = v;
                _editedLlmParamFields.add('top_p.enabled');
              }),
              details: slider(
                _topP,
                0,
                1,
                20,
                (v) => setState(() {
                  _topP = v;
                  _editedLlmParamFields.add('top_p.value');
                }),
              ),
            ),
          if (!_customParams.any((p) => p.paramName.trim() == 'max_tokens'))
            LlmParamSettingRow(
              flat: true,
              title: strings.providerMaxOutputTokensLabel,
              subtitle: 'max_tokens · ${_maxTokensController.text}',
              enabled: _enableMaxTokens,
              canReset: _hasLlmParamOverride('max_tokens'),
              onReset: () => _resetLlmParam('max_tokens'),
              onEnabledChanged: (v) => setState(() {
                _enableMaxTokens = v;
                _editedLlmParamFields.add('max_tokens.enabled');
              }),
              details: TextField(
                controller: _maxTokensController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: strings.providerMaxOutputTokensLabel,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => _editedLlmParamFields.add('max_tokens.value'),
              ),
            ),
          if (!_customParams
              .any((p) => p.paramName.trim() == 'frequency_penalty'))
            LlmParamSettingRow(
              flat: true,
              title: strings.llmFrequencyPenaltyLabel,
              subtitle:
                  'frequency_penalty · ${_frequencyPenalty.toStringAsFixed(2)}',
              enabled: _enableFrequencyPenalty,
              canReset: _hasLlmParamOverride('frequency_penalty'),
              onReset: () => _resetLlmParam('frequency_penalty'),
              onEnabledChanged: (v) => setState(() {
                _enableFrequencyPenalty = v;
                _editedLlmParamFields.add('frequency_penalty.enabled');
              }),
              details: slider(
                _frequencyPenalty,
                -2,
                2,
                40,
                (v) => setState(() {
                  _frequencyPenalty = v;
                  _editedLlmParamFields.add('frequency_penalty.value');
                }),
              ),
            ),
          if (!_customParams
              .any((p) => p.paramName.trim() == 'presence_penalty'))
            LlmParamSettingRow(
              flat: true,
              title: strings.llmPresencePenaltyLabel,
              subtitle:
                  'presence_penalty · ${_presencePenalty.toStringAsFixed(2)}',
              enabled: _enablePresencePenalty,
              canReset: _hasLlmParamOverride('presence_penalty'),
              onReset: () => _resetLlmParam('presence_penalty'),
              onEnabledChanged: (v) => setState(() {
                _enablePresencePenalty = v;
                _editedLlmParamFields.add('presence_penalty.enabled');
              }),
              details: slider(
                _presencePenalty,
                -2,
                2,
                40,
                (v) => setState(() {
                  _presencePenalty = v;
                  _editedLlmParamFields.add('presence_penalty.value');
                }),
              ),
            ),
          if (!_customParams.any((p) => p.paramName.trim() == 'seed'))
            LlmParamSettingRow(
              flat: true,
              title: strings.llmSeedLabel,
              subtitle: 'seed · ${_seedController.text}',
              enabled: _enableSeed,
              canReset: _hasLlmParamOverride('seed'),
              onReset: () => _resetLlmParam('seed'),
              onEnabledChanged: (v) => setState(() {
                _enableSeed = v;
                _editedLlmParamFields.add('seed.enabled');
              }),
              details: TextField(
                controller: _seedController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: strings.llmSeedLabel,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => _editedLlmParamFields.add('seed.value'),
              ),
            ),
        ],
      ),
      const SizedBox(height: 24),
    ];
  }

  List<Widget> _buildCustomParamsSection() {
    final cs = Theme.of(context).colorScheme;
    return [
      // ==========================================================
      // 自定义参数（总是发送）
      // ==========================================================
      Row(
        children: [
          Flexible(
            child: ConstrainedText(
              AppLocalizations.of(context)!.chatCustomParameters,
              style: const TextStyle(fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Spacer(),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 148),
            child: TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: ConstrainedText(
                AppLocalizations.of(context)!.assistantAddParameter,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: _addCustomParam,
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
      const SizedBox(height: 8),

      if (_customParams.isEmpty)
        Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Text(
              AppLocalizations.of(context)!.assistantNoCustomParameters,
              style: TextStyle(color: Colors.grey),
            ),
          ),
        )
      else
        ...List.generate(_customParams.length, (i) {
          final param = _customParams[i];
          final name = param.paramName.trim();
          final isDuplicate = name.isNotEmpty &&
              (_customParams.indexWhere((p) => p.paramName.trim() == name) !=
                      i ||
                  // 与推理参数重名（含继承自供应商的）同样拦截：
                  // 自定义参数会覆盖推理参数的值，聊天面板上的推理
                  // 开关会失效（与保存校验一致）。
                  _reasoningParams.any((p) => p.paramName.trim() == name));
          final hasInvalidName = name.isNotEmpty && !isValidParamName(name);
          final upstream = widget.provider?.customParams
              .where((p) => p.paramName.trim() == name)
              .firstOrNull;
          final reset = _resetLlmParamFields.contains('$name.enabled');
          return LlmParamSettingRow(
            flat: true,
            key: ValueKey((param, reset)),
            canReset: upstream != null &&
                (!param.inheritOptions ||
                    param.typeDefaultOverridden ||
                    _editedCustomParamEnabled.contains(param) ||
                    (!reset && _initialLlmParamOverrides.containsKey(name))),
            onReset: upstream == null
                ? null
                : () => _restoreCustomParam(i, upstream),
            title: name.isEmpty
                ? AppLocalizations.of(context)!.assistantParameterName
                : name,
            subtitle:
                '${param.paramName} · ${localizedParamTypeLabel(AppLocalizations.of(context)!, param.paramType)}',
            enabled: _customParamEnabled[param] ?? false,
            initiallyExpanded: !_initialCustomParams.contains(param),
            onEnabledChanged: (value) => setState(() {
              _customParamEnabled[param] = value;
              _resetLlmParamFields.remove('$name.enabled');
              _editedCustomParamEnabled.add(param);
            }),
            details: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: param.paramName,
                        decoration: InputDecoration(
                          label: ConstrainedText(
                            AppLocalizations.of(context)!
                                .assistantParameterName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                          errorText: hasInvalidName
                              ? AppLocalizations.of(context)!
                                  .assistantParameterNameInvalid
                              : isDuplicate
                                  ? AppLocalizations.of(context)!
                                      .modelParamDuplicate(
                                          param.paramName.trim())
                                  : null,
                          errorStyle: const TextStyle(fontSize: 11),
                        ),
                        onChanged: (v) {
                          param.paramName = v;
                          setState(() {});
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    // 类型选择
                    Container(
                      width: 110,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade400),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          dropdownColor: StroomMenuStyle.surface(context),
                          borderRadius: StroomMenuStyle.borderRadius,
                          value:
                              ParamType.values.any((t) => t.value == param.type)
                                  ? param.type
                                  : 'string',
                          isDense: true,
                          isExpanded: true,
                          items: ParamType.values
                              .map(
                                (t) => DropdownMenuItem(
                                  value: t.value,
                                  child: ConstrainedText(
                                    localizedParamTypeLabel(
                                      AppLocalizations.of(context)!,
                                      t,
                                    ),
                                    style: const TextStyle(fontSize: 13),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                param.type = v;
                                param.inheritOptions = false;
                                param.typeDefaultOverridden = true;
                                // 切换到 string/number：注册勾选块状态
                                // 并清空 defaultValue（json 的旧值不应
                                // 在 options 模式下继续发送）
                                if (v == 'string' || v == 'number') {
                                  _customParamSelectedValues.putIfAbsent(
                                    param,
                                    () => param.options.toSet(),
                                  );
                                  _customParamBlockValues.putIfAbsent(
                                    param,
                                    () => List.of(param.options),
                                  );
                                  _providerCustomParamValues.putIfAbsent(
                                    param,
                                    () => const [],
                                  );
                                  param.defaultValue = '';
                                }
                                _validateJsonField(i, param);
                              });
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    // 供应商传递下来的自定义参数不允许删除（只可修改
                    // 值/勾选）；模型自己添加的参数保留删除按钮。
                    if (!_isCustomParamInherited(param))
                      IconButton(
                        icon: Icon(
                          Icons.remove_circle,
                          color: Theme.of(context).colorScheme.error,
                          size: 20,
                        ),
                        onPressed: () => _removeCustomParam(i),
                        tooltip: AppLocalizations.of(context)!.modelParamDelete,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                // 点号参数名（如 provider.only）自动分行展示嵌套结构
                ParamNamePathPreview(name: name),
                // 值区按类型区分（与推理参数同款）：
                // string/number → 选项值胶囊块（可添加多个、删除、
                // 长按排序）；json → 默认参数值输入框；
                // boolean → 无参数值（只有参数名）。
                if (param.type == 'json')
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: param.defaultValue,
                          minLines: 4,
                          maxLines: 8,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                          ),
                          inputFormatters: const [CodeSmartInputFormatter()],
                          decoration: InputDecoration(
                            label: ConstrainedText(
                              AppLocalizations.of(context)!
                                  .modelParamDefaultValue,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            hintText: localizedParamTypeDefaultValueHint(
                              AppLocalizations.of(context)!,
                              param.paramType,
                            ),
                            border: const OutlineInputBorder(),
                            errorBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color: _jsonParamHasError(i)
                                    ? Colors.red
                                    : Colors.grey.shade400,
                              ),
                            ),
                            focusedErrorBorder: OutlineInputBorder(
                              borderSide: const BorderSide(color: Colors.red),
                            ),
                            errorText: _jsonErrors[i],
                            errorMaxLines: 3,
                            alignLabelWithHint: true,
                          ),
                          onChanged: (v) {
                            param.defaultValue = v;
                            param.inheritOptions = false;
                            param.typeDefaultOverridden = true;
                            _validateJsonField(i, param);
                            setState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(Icons.fullscreen, size: 20),
                        tooltip:
                            AppLocalizations.of(context)!.chatFullscreenEdit,
                        onPressed: () {
                          showJsonValueEditorDialog(
                            context,
                            initialValue: param.defaultValue,
                            hintText: localizedParamTypeDefaultValueHint(
                              AppLocalizations.of(context)!,
                              param.paramType,
                            ),
                            type: param.type,
                            onSave: (result) {
                              param.defaultValue = result;
                              param.inheritOptions = false;
                              param.typeDefaultOverridden = true;
                              _validateJsonField(i, param);
                              setState(() {});
                            },
                          );
                        },
                      ),
                    ],
                  )
                else if (param.type == 'boolean')
                  Text(
                    AppLocalizations.of(context)!.llmBooleanParamHelp,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                  )
                else
                  _buildCustomParamOptionBlocks(param, cs),
              ],
            ),
          );
        }),
      const SizedBox(height: 32),
    ];
  }
}
