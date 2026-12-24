part of 'llm_model_config_page.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without authorization warnings, but the receiver IS
// the State/StateNotifier, so runtime behavior is identical to the
// original inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ReasoningBuildersExt on _LlmModelConfigPageState {
  /// Keeps localized field labels inside the input's finite label slot while
  /// leaving editable text and its native caret behavior untouched.
  Widget _reasoningFieldLabel(String text) => ConstrainedText(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );

  /// 判断 [param] 的当前参数名是否与「本模型其他已填写参数」或
  /// 自定义参数重名（除自身外）。
  bool _isReasoningParamNameDuplicate(ReasoningParam param) {
    final name = param.paramName.trim();
    if (name.isEmpty) return false;
    return _reasoningParams.any(
          (p) => p != param && p.paramName.trim() == name,
        ) ||
        _customParams.any((p) => p.paramName.trim() == name);
  }

  /// 拖拽排序把手（附加参数卡片用；力度/附加/自定义参数胶囊为长按
  /// 拖拽，无需把手）。
  Widget _buildDragHandle({required int index}) {
    return ReorderableDragStartListener(
      index: index,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 2),
        child: Icon(Icons.drag_handle, size: 20, color: Colors.grey),
      ),
    );
  }

  /// 添加力度值：弹出输入框，输入后作为勾选块出现（默认选中）。
  Future<void> _addEffortBlockWithDialog() async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => const _ReasoningEffortValueDialog(),
    );
    if (value == null || value.isEmpty || !mounted) return;
    setState(() {
      if (!_effortBlockValues.contains(value)) {
        _effortBlockValues.add(value);
        _effortSelectedValues.add(value);
      }
    });
  }

  /// Builds the reasoning toggle card section.
  Widget _buildReasoningToggleSection(ColorScheme cs) {
    final toggle = _toggleReasoningParam;
    if (toggle == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: TextButton.icon(
            icon: const Icon(Icons.add, size: 16),
            label: ConstrainedText(
              AppLocalizations.of(context)!.reasoningAddToggle,
              style: TextStyle(fontSize: 13),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onPressed: () {
              setState(() {
                _reasoningParams.insert(
                  0,
                  ReasoningParam(
                    paramName: '',
                    isReasoningToggle: true,
                    onValue: '',
                    offValue: '',
                    options: [],
                  ),
                );
              });
            },
          ),
        ),
      );
    }

    final isToggleDuplicate = _isReasoningParamNameDuplicate(toggle);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.toggle_on_outlined, size: 18, color: cs.primary),
                const SizedBox(width: 4),
                Expanded(
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.reasoningToggle,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.primary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // 参数值类型选择
                _buildTypeDropdown(toggle, cs),
                const SizedBox(width: 4),
                // 还原此参数（重置为打开时的状态）
                IconButton(
                  icon: const Icon(Icons.refresh, size: 20),
                  visualDensity: VisualDensity.compact,
                  tooltip:
                      AppLocalizations.of(context)!.reasoningResetParameter,
                  onPressed: () => _resetReasoningParam(toggle),
                ),
                // 推理开关是固定结构（不允许删除）：用启用开关替代删除
                // 按钮，控制该参数的 enabled 状态。
                Tooltip(
                  message: toggle.enabled
                      ? AppLocalizations.of(context)!.reasoningDisableToggle
                      : AppLocalizations.of(context)!.reasoningEnableToggle,
                  child: Switch(
                    value: toggle.enabled,
                    onChanged: (v) => setState(() => toggle.enabled = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            MergeSemantics(
              child: Semantics(
                hint: AppLocalizations.of(context)!.reasoningNameExample,
                child: TextFormField(
                  statesController: _hintStatesForReasoning(toggle, 'name'),
                  initialValue: toggle.paramName,
                  decoration: InputDecoration(
                    label: _reasoningFieldLabel(
                      AppLocalizations.of(context)!
                          .reasoningParameterNameSource(
                              _paramSourceLabel(toggle)),
                    ),
                    hint: ExcludeSemantics(
                      child: ConstrainedInputHint(
                        AppLocalizations.of(context)!.reasoningNameExample,
                        statesController:
                            _hintStatesForReasoning(toggle, 'name'),
                      ),
                    ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    errorText: isToggleDuplicate
                        ? AppLocalizations.of(context)!
                            .modelParamDuplicate(toggle.paramName.trim())
                        : null,
                    errorStyle: const TextStyle(fontSize: 11),
                  ),
                  onChanged: (v) {
                    toggle.paramName = v;
                    setState(() {});
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            // 布尔类型开关与推理力度一致：无需配置开/关值，聊天面板
            // 提供开/关切换（请求按开关状态发送 'true'/'false'）。
            if (toggle.type == 'boolean')
              Text(
                AppLocalizations.of(context)!.reasoningBooleanHelp,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: MergeSemantics(
                      child: Semantics(
                        hint: AppLocalizations.of(context)!.reasoningOnExample,
                        child: TextFormField(
                          initialValue: toggle.onValue ?? '',
                          statesController: _hintStatesForReasoning(
                            toggle,
                            'on',
                          ),
                          decoration: InputDecoration(
                            label: _reasoningFieldLabel(
                              AppLocalizations.of(context)!.reasoningOnValue,
                            ),
                            hint: ExcludeSemantics(
                              child: ConstrainedInputHint(
                                AppLocalizations.of(context)!
                                    .reasoningOnExample,
                                statesController: _hintStatesForReasoning(
                                  toggle,
                                  'on',
                                ),
                              ),
                            ),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (v) {
                            toggle.onValue = v;
                            setState(() {});
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MergeSemantics(
                      child: Semantics(
                        hint: AppLocalizations.of(context)!.reasoningOffExample,
                        child: TextFormField(
                          initialValue: toggle.offValue ?? '',
                          statesController: _hintStatesForReasoning(
                            toggle,
                            'off',
                          ),
                          decoration: InputDecoration(
                            label: _reasoningFieldLabel(
                              AppLocalizations.of(context)!.reasoningOffValue,
                            ),
                            hint: ExcludeSemantics(
                              child: ConstrainedInputHint(
                                AppLocalizations.of(context)!
                                    .reasoningOffExample,
                                statesController: _hintStatesForReasoning(
                                  toggle,
                                  'off',
                                ),
                              ),
                            ),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (v) {
                            toggle.offValue = v;
                            setState(() {});
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                AppLocalizations.of(context)!.reasoningToggleValuesHelp(
                  toggle.onValue ?? '',
                  toggle.offValue ?? '',
                ),
                style: TextStyle(
                  fontSize: 11,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Builds the reasoning effort section. If an effort param exists, shows
  /// the effort card with selectable/draggable option blocks. Otherwise,
  /// shows the "添加推理力度" button.
  Widget _buildReasoningEffortSection(ColorScheme cs) {
    final effort = _effortReasoningParam;
    if (effort != null) {
      return _buildReasoningEffortCard(effort, cs);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: TextButton.icon(
          icon: Icon(Icons.add, size: 16, color: null),
          label: ConstrainedText(
            AppLocalizations.of(context)!.reasoningAddEffort,
            style: TextStyle(fontSize: 13, color: null),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: _addEffortReasoningParam,
        ),
      ),
    );
  }

  /// Builds the reasoning effort card — a single card showing the param
  /// name and its option values as selectable blocks (multi-select, like
  /// the reasoning panel's OptionChip) that can be reordered by dragging
  /// the handle. Provider-provided values cannot be deleted (unchecking
  /// hides them); model-added values show a delete button.
  /// The effort param itself is a fixed structure (有且只有一个) and is
  /// never deletable: a Switch (bound to [ReasoningParam.enabled]) takes
  /// the place of the delete button.
  Widget _buildReasoningEffortCard(ReasoningParam effort, ColorScheme cs) {
    final isDuplicate = _isReasoningParamNameDuplicate(effort);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.tune, size: 18, color: cs.primary),
                const SizedBox(width: 4),
                Expanded(
                  child: ConstrainedText(
                    AppLocalizations.of(context)!.chatReasoningEffort,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.primary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _buildTypeDropdown(effort, cs),
                const SizedBox(width: 4),
                // 还原此参数（重置为打开时的状态，含勾选块）
                IconButton(
                  icon: const Icon(Icons.refresh, size: 20),
                  visualDensity: VisualDensity.compact,
                  tooltip:
                      AppLocalizations.of(context)!.reasoningResetParameter,
                  onPressed: () => _resetReasoningParam(effort),
                ),
                // 推理力度参数有且只有一个（不允许删除）：用启用开关
                // 替代删除按钮，控制该参数的 enabled 状态。
                Tooltip(
                  message: effort.enabled
                      ? AppLocalizations.of(context)!.reasoningDisableEffort
                      : AppLocalizations.of(context)!.reasoningEnableEffort,
                  child: Switch(
                    value: effort.enabled,
                    onChanged: (v) => setState(() => effort.enabled = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            MergeSemantics(
              child: Semantics(
                hint: AppLocalizations.of(context)!.reasoningNameExample,
                child: TextFormField(
                  statesController: _hintStatesForReasoning(effort, 'name'),
                  initialValue: effort.paramName,
                  readOnly: false,
                  decoration: InputDecoration(
                    label: _reasoningFieldLabel(
                      AppLocalizations.of(context)!
                          .reasoningParameterNameSource(
                              _paramSourceLabel(effort)),
                    ),
                    hint: ExcludeSemantics(
                      child: ConstrainedInputHint(
                        AppLocalizations.of(context)!.reasoningNameExample,
                        statesController:
                            _hintStatesForReasoning(effort, 'name'),
                      ),
                    ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    errorText: isDuplicate
                        ? AppLocalizations.of(context)!
                            .modelParamDuplicate(effort.paramName.trim())
                        : null,
                    errorStyle: const TextStyle(fontSize: 11),
                  ),
                  onChanged: (v) {
                    effort.paramName = v;
                    setState(() {});
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            // 参数值区按类型区分：
            // string/number → 勾选块（多选 + 长按排序）；
            // json → 大输入框（单个 JSON 值）；
            // boolean → 无参数值（只有参数名）。
            if (effort.type == 'boolean')
              Text(
                AppLocalizations.of(context)!.reasoningBooleanHelp,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              )
            else if (effort.type == 'json')
              MergeSemantics(
                child: Semantics(
                  hint: AppLocalizations.of(context)!
                      .reasoningJsonExample('{"thinking": {"budget": 1024}}'),
                  child: TextFormField(
                    statesController: _hintStatesForReasoning(effort, 'json'),
                    initialValue:
                        effort.options.isNotEmpty ? effort.options.first : '',
                    readOnly: false,
                    maxLines: 5,
                    decoration: InputDecoration(
                      label: _reasoningFieldLabel(
                        AppLocalizations.of(context)!.reasoningJsonValue,
                      ),
                      hint: ExcludeSemantics(
                        child: ConstrainedInputHint(
                          AppLocalizations.of(context)!.reasoningJsonExample(
                              '{"thinking": {"budget": 1024}}'),
                          statesController:
                              _hintStatesForReasoning(effort, 'json'),
                        ),
                      ),
                      border: const OutlineInputBorder(),
                      alignLabelWithHint: true,
                      errorText: _jsonValueError(
                        effort.options.isNotEmpty ? effort.options.first : '',
                      )
                          ? AppLocalizations.of(context)!
                              .codeEditorInvalidFormat
                          : null,
                      errorStyle: const TextStyle(fontSize: 11),
                    ),
                    onChanged: (v) {
                      final text = v.trim();
                      // 赋值而非就地清空：sync 可能已把 options 替换为
                      // const []（boolean 类型切到 json 后），clear() 会抛
                      // UnsupportedError。
                      effort.options = text.isNotEmpty ? [text] : const [];
                      setState(() {});
                    },
                  ),
                ),
              )
            else ...[
              Text(
                AppLocalizations.of(context)!.reasoningSelectedChipHelp,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 8),
              // 勾选块：横向胶囊排列，长按拖拽排序。拖拽时其余块自动
              // 让位并显示目标槽位，松手后平滑滑入目标位置。
              DragSortArea(
                wrap: true,
                values: _effortBlockValues,
                selected: (v) => _effortSelectedValues.contains(v),
                deletable: (v) => !_providerEffortValues.contains(v),
                onTap: _toggleEffortBlock,
                onDelete: _removeEffortBlock,
                onReorder: _moveBlockTo,
              ),
              const SizedBox(height: 4),
              TextButton.icon(
                icon: Icon(Icons.add, size: 16),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.reasoningAddValue,
                  style: TextStyle(fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: _addEffortBlockWithDialog,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Builds a type dropdown for a reasoning param.
  Widget _buildTypeDropdown(ReasoningParam param, ColorScheme cs) {
    return Container(
      width: 100,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade400),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          dropdownColor: StroomMenuStyle.surface(context),
          borderRadius: StroomMenuStyle.borderRadius,
          value: ParamType.values.any((t) => t.value == param.type)
              ? param.type
              : 'string',
          isDense: true,
          isExpanded: true,
          items: ParamType.values
              .map(
                (t) => DropdownMenuItem(
                  value: t.value,
                  child: ConstrainedText(
                    localizedParamTypeLabel(AppLocalizations.of(context)!, t),
                    style: const TextStyle(fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) {
              setState(() {
                if (param.isEffortParam) {
                  param.type = v;
                  return;
                }
                final previousType = param.type;
                if (previousType == 'json') {
                  _syncJsonValueIntoAdditionalOptionBlocks(param);
                } else {
                  _saveAdditionalOptionBlocks(param);
                }
                if (v == 'json') {
                  _additionalJsonInitialValues[param] =
                      param.options.isEmpty ? null : param.options.first;
                } else if (v != 'boolean') {
                  _initializeAdditionalOptionBlocks(param);
                }
                param.type = v;
              });
            }
          },
        ),
      ),
    );
  }

  /// Builds a card for an additional (non-toggle, non-effort) reasoning
  /// param. The card can be reordered among additional params by dragging
  /// its header handle; its option values are draggable rows.
  Widget _buildAdditionalReasoningParamCard(
    ReasoningParam param,
    int displayIndex,
    ColorScheme cs,
  ) {
    final isDuplicate = _isReasoningParamNameDuplicate(param);
    final actualIndex = _reasoningParams.indexOf(param);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final stackHeader = constraints.maxWidth < 440 ||
                    MediaQuery.textScalerOf(context).scale(1) > 1.3;
                final nameField = MergeSemantics(
                  child: Semantics(
                    hint: AppLocalizations.of(context)!.reasoningNameExample,
                    child: TextFormField(
                      statesController: _hintStatesForReasoning(param, 'name'),
                      initialValue: param.paramName,
                      decoration: InputDecoration(
                        label: _reasoningFieldLabel(
                          AppLocalizations.of(context)!
                              .reasoningParameterNameSource(
                            _paramSourceLabel(param),
                          ),
                        ),
                        border: const OutlineInputBorder(),
                        isDense: true,
                        hint: ExcludeSemantics(
                          child: ConstrainedInputHint(
                            AppLocalizations.of(context)!.reasoningNameExample,
                            statesController:
                                _hintStatesForReasoning(param, 'name'),
                          ),
                        ),
                        errorText: isDuplicate
                            ? AppLocalizations.of(context)!
                                .modelParamDuplicate(param.paramName.trim())
                            : null,
                        errorStyle: const TextStyle(fontSize: 11),
                      ),
                      onChanged: (v) {
                        param.paramName = v;
                        setState(() {});
                      },
                    ),
                  ),
                );
                final deleteButton = _isReasoningParamInherited(param)
                    ? null
                    : IconButton(
                        icon: Icon(Icons.delete, color: cs.error, size: 20),
                        onPressed: () => _removeReasoningParam(actualIndex),
                        tooltip: AppLocalizations.of(context)!.modelParamDelete,
                      );
                if (stackHeader) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _buildDragHandle(index: displayIndex),
                          const SizedBox(width: 2),
                          Expanded(child: nameField),
                          if (deleteButton != null) deleteButton,
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 26, top: 6),
                        child: _buildTypeDropdown(param, cs),
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    _buildDragHandle(index: displayIndex),
                    const SizedBox(width: 2),
                    Expanded(child: nameField),
                    const SizedBox(width: 4),
                    _buildTypeDropdown(param, cs),
                    const SizedBox(width: 4),
                    if (deleteButton != null) deleteButton,
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            // 参数值区按类型区分：string/number → 勾选块（与推理力度
            // 相同的编辑样式，无「推理力度」标签）；json → 大输入框；
            // boolean → 无参数值（只有参数名）。
            if (param.type == 'boolean')
              Text(
                AppLocalizations.of(context)!.llmBooleanValueHelp,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              )
            else if (param.type == 'json')
              MergeSemantics(
                child: Semantics(
                  hint: AppLocalizations.of(context)!
                      .reasoningJsonExample('{"thinking": {"budget": 1024}}'),
                  child: TextFormField(
                    statesController: _hintStatesForReasoning(param, 'json'),
                    initialValue:
                        param.options.isNotEmpty ? param.options.first : '',
                    maxLines: 5,
                    decoration: InputDecoration(
                      label: _reasoningFieldLabel(
                        AppLocalizations.of(context)!.reasoningJsonValue,
                      ),
                      hint: ExcludeSemantics(
                        child: ConstrainedInputHint(
                          AppLocalizations.of(context)!.reasoningJsonExample(
                              '{"thinking": {"budget": 1024}}'),
                          statesController:
                              _hintStatesForReasoning(param, 'json'),
                        ),
                      ),
                      border: const OutlineInputBorder(),
                      alignLabelWithHint: true,
                      errorText: _jsonValueError(
                        param.options.isNotEmpty ? param.options.first : '',
                      )
                          ? AppLocalizations.of(context)!
                              .codeEditorInvalidFormat
                          : null,
                      errorStyle: const TextStyle(fontSize: 11),
                    ),
                    onChanged: (v) {
                      final text = v.trim();
                      // 赋值而非就地清空：sync 可能已把 options 替换为
                      // const []（boolean 类型切到 json 后），clear() 会抛
                      // UnsupportedError。
                      param.options = text.isNotEmpty ? [text] : const [];
                      setState(() {});
                    },
                  ),
                ),
              )
            else ...[
              Text(
                AppLocalizations.of(context)!.reasoningSelectedChipHelp,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 8),
              // 勾选块：横向胶囊排列，长按拖拽排序（与推理力度同款，
              // 含目标槽位反馈与让位动画）
              DragSortArea(
                wrap: true,
                values: _additionalBlockValues[param] ?? const <String>[],
                selected: (v) =>
                    _additionalSelectedValues[param]?.contains(v) ?? false,
                deletable: (v) =>
                    !(_providerAdditionalValues[param]?.contains(v) ?? false),
                onTap: (v) => _toggleAdditionalBlock(param, v),
                onDelete: (v) => _removeAdditionalBlock(param, v),
                onReorder: (from, to) =>
                    _moveAdditionalBlockTo(param, from, to),
              ),
              const SizedBox(height: 4),
              TextButton.icon(
                icon: Icon(Icons.add, size: 16),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.reasoningAddValue,
                  style: TextStyle(fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: () => _addAdditionalBlockWithDialog(param),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReasoningEffortValueDialog extends StatefulWidget {
  const _ReasoningEffortValueDialog();

  @override
  State<_ReasoningEffortValueDialog> createState() =>
      _ReasoningEffortValueDialogState();
}

class _ReasoningEffortValueDialogState
    extends State<_ReasoningEffortValueDialog> {
  final TextEditingController _controller = TextEditingController();
  final WidgetStatesController _hintStates = WidgetStatesController();

  @override
  void dispose() {
    _controller.dispose();
    _hintStates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return AlertDialog(
      title: ConstrainedText(
        strings.reasoningAddEffortValue,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: MergeSemantics(
        child: Semantics(
          hint: strings.reasoningEffortExample,
          child: TextField(
            controller: _controller,
            statesController: _hintStates,
            autofocus: true,
            onSubmitted: (_) => _confirm(),
            decoration: InputDecoration(
              hint: ConstrainedInputHint(
                strings.reasoningEffortExample,
                statesController: _hintStates,
              ),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: ConstrainedText(
            strings.batchDlgCancel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(
          onPressed: _confirm,
          child: ConstrainedText(
            strings.batchDlgConfirm,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  void _confirm() => Navigator.pop(context, _controller.text.trim());
}
