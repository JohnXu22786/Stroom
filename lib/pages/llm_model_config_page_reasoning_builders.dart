part of 'llm_model_config_page.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without authorization warnings, but the receiver IS
// the State/StateNotifier, so runtime behavior is identical to the
// original inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ReasoningBuildersExt on _LlmModelConfigPageState {
  /// Keeps localized field labels inside the input's finite label slot while
  /// leaving editable text and its native caret behavior untouched.
  Widget _reasoningFieldLabel(String text) =>
      ConstrainedText(text, maxLines: 1, overflow: TextOverflow.ellipsis);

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
    final strings = AppLocalizations.of(context)!;
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _ReasoningEffortValueDialog(
        title: strings.reasoningAddEffortValue,
        hint: strings.reasoningEffortExample,
        cancelLabel: strings.batchDlgCancel,
        confirmLabel: strings.batchDlgConfirm,
      ),
    );
    if (value == null || value.isEmpty || !mounted) return;
    final option = value;
    setState(() {
      if (!_effortBlockValues.contains(option)) {
        _effortBlockValues.insert(0, option);
        _effortSelectedValues.add(option);
      }
    });
  }

  /// Builds the reasoning toggle card section.
  Widget _buildReasoningToggleSection(ColorScheme cs) {
    final toggle = _toggleReasoningParam!;
    final strings = AppLocalizations.of(context)!;
    final initial = _initialParamSnapshots[toggle];
    return LlmParamSettingRow(
      flat: true,
      title: strings.reasoningToggle,
      subtitle: _isReasoningParamInherited(toggle)
          ? strings.reasoningCurrentProvider
          : (toggle.paramName == 'reasoning.enabled'
              ? strings.reasoningCurrentModel
              : toggle.paramName),
      enabled: toggle.enabled,
      canReset: _hasLlmParamOverride(toggle.paramName) ||
          initial != null &&
              jsonEncode(initial.toMap()) != jsonEncode(toggle.toMap()),
      onReset: () => _resetReasoningParam(toggle),
      onEnabledChanged: (v) => _setReasoningEnabled(toggle, v),
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ConstrainedHintField(
            key: ValueKey((toggle, 'name')),
            initialValue: toggle.paramName,
            hint: strings.reasoningNameExample,
            decoration: InputDecoration(
              label: _reasoningFieldLabel(
                strings.reasoningParameterNameSource(_paramSourceLabel(toggle)),
              ),
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => toggle.paramName = v),
          ),
          const SizedBox(height: 8),
          _buildTypeDropdown(toggle, cs),
          if (toggle.type != 'boolean') ...[
            const SizedBox(height: 8),
            _ConstrainedHintField(
              key: ValueKey((toggle, 'onValue')),
              initialValue: toggle.onValue ?? '',
              hint: strings.reasoningOnExample,
              decoration: InputDecoration(
                label: _reasoningFieldLabel(strings.reasoningOnValue),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => toggle.onValue = v,
            ),
            const SizedBox(height: 8),
            _ConstrainedHintField(
              key: ValueKey((toggle, 'offValue')),
              initialValue: toggle.offValue ?? '',
              hint: strings.reasoningOffExample,
              decoration: InputDecoration(
                label: _reasoningFieldLabel(strings.reasoningOffValue),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => toggle.offValue = v,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReasoningEffortSection(ColorScheme cs) =>
      _buildReasoningEffortCard(_effortReasoningParam!, cs);

  Widget _buildReasoningEffortCard(ReasoningParam effort, ColorScheme cs) {
    final strings = AppLocalizations.of(context)!;
    final initial = _initialParamSnapshots[effort];
    return LlmParamSettingRow(
      flat: true,
      title: strings.chatReasoningEffort,
      subtitle: _isReasoningParamInherited(effort)
          ? strings.reasoningCurrentProvider
          : strings.reasoningCurrentModel,
      enabled: effort.enabled,
      initiallyExpanded: true,
      canReset: _hasLlmParamOverride(effort.paramName) ||
          initial != null &&
              (jsonEncode(initial.toMap()) != jsonEncode(effort.toMap()) ||
                  !_listEquals(_initialBlockValues, _effortBlockValues) ||
                  !_setEquals(_initialSelectedValues, _effortSelectedValues)),
      onReset: () => _resetReasoningParam(effort),
      onEnabledChanged: (v) => _setReasoningEnabled(effort, v),
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ConstrainedHintField(
            key: ValueKey((effort, 'name')),
            initialValue: effort.paramName,
            hint: strings.reasoningNameExample,
            decoration: InputDecoration(
              label: _reasoningFieldLabel(
                strings.reasoningParameterNameSource(_paramSourceLabel(effort)),
              ),
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => effort.paramName = v),
          ),
          const SizedBox(height: 8),
          _buildTypeDropdown(effort, cs),
          if (effort.type == 'json') ...[
            const SizedBox(height: 8),
            _ConstrainedHintField(
              key: ValueKey((effort, 'jsonValue')),
              hint: strings.reasoningJsonExample(
                '{"reasoning": {"budget": 1024}}',
              ),
              initialValue: effort.options.firstOrNull ?? '',
              maxLines: 4,
              decoration: InputDecoration(
                label: _reasoningFieldLabel(strings.reasoningJsonValue),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() {
                effort.options = v.trim().isEmpty ? [] : [v.trim()];
              }),
            ),
          ] else if (effort.type != 'boolean') ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _addEffortBlockWithDialog,
                icon: const Icon(Icons.add),
                label: Text(strings.reasoningAddValue),
              ),
            ),
            DragSortArea(
              wrap: false,
              rowExtent: 56,
              values: _effortBlockValues,
              selected: (v) => _effortSelectedValues.contains(v),
              onTap: _toggleEffortBlock,
              deletable: (v) => !_providerEffortValues.contains(v),
              onDelete: _removeEffortBlock,
              onReorder: _moveBlockTo,
              itemBuilder: (context, i, value) {
                final fixed = _providerEffortValues.contains(value) ||
                    const {
                      'low',
                      'medium',
                      'high',
                      'xhigh',
                      'max',
                    }.contains(value);
                return Row(
                  children: [
                    DragSortRowHandle(
                      index: i,
                      feedback: Material(
                        color:
                            Theme.of(context).colorScheme.surfaceContainerHigh,
                        child: Row(
                          children: [
                            const Icon(Icons.drag_handle),
                            Text(value),
                          ],
                        ),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                    Expanded(
                      child: fixed
                          ? Text(reasoningOptionDisplayName(value))
                          : SyncedValueField(
                              value: value,
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                isDense: true,
                              ),
                              onChanged: (next) => setState(() {
                                final wasSelected =
                                    _effortSelectedValues.remove(value);
                                _effortBlockValues[i] = next;
                                if (wasSelected) {
                                  _effortSelectedValues.add(next);
                                }
                              }),
                            ),
                    ),
                    if (!fixed)
                      IconButton(
                        tooltip: strings.providerDeleteOptionTooltip,
                        onPressed: () => _removeEffortBlock(value),
                        icon: Icon(
                          Icons.remove_circle,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    Switch(
                      value: _effortSelectedValues.contains(value),
                      onChanged: (_) => _toggleEffortBlock(value),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  bool _listEquals(List<String> a, List<String> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) => a[i] == b[i]).every((x) => x);

  bool _setEquals(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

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
                if (param.isReasoningToggle || param.isEffortParam) {
                  param.type = v;
                  return;
                }

                final previousType = param.type;
                if (previousType == 'json') {
                  _syncJsonValueIntoAdditionalOptionBlocks(param);
                } else if (previousType != 'boolean') {
                  _saveAdditionalOptionBlocks(param);
                }

                param.type = v;
                if (v != 'json' && v != 'boolean') {
                  _initializeAdditionalOptionBlocks(param);
                  _saveAdditionalOptionBlocks(param);
                } else if (v == 'json') {
                  _initializeAdditionalOptionBlocks(param);
                  _saveAdditionalOptionBlocks(param);
                  _additionalJsonInitialValues[param] =
                      param.options.isEmpty ? null : param.options.first;
                } else if (v == 'boolean') {
                  _initializeAdditionalOptionBlocks(param);
                  _saveAdditionalOptionBlocks(param);
                }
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
    final isInherited = _isReasoningParamInherited(param);
    final strings = AppLocalizations.of(context)!;
    return LlmParamSettingRow(
      key: ObjectKey(param),
      initiallyExpanded: !_initialReasoningParams.contains(param),
      title: param.paramName.isEmpty
          ? strings.reasoningAddParameter
          : param.paramName,
      subtitle: isInherited
          ? strings.reasoningCurrentProvider
          : strings.reasoningCurrentModel,
      enabled: param.enabled,
      onEnabledChanged: (value) => _setReasoningEnabled(param, value),
      details: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final controls = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTypeDropdown(param, cs),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(Icons.refresh, size: 20),
                      visualDensity: VisualDensity.compact,
                      tooltip:
                          AppLocalizations.of(context)!.reasoningResetParameter,
                      onPressed: () => _resetReasoningParam(param),
                    ),
                    // Provider parameters can be reset and reordered, but not
                    // deleted from the model configuration.
                    if (!isInherited)
                      IconButton(
                        icon: Icon(
                          Icons.remove_circle,
                          color: Theme.of(context).colorScheme.error,
                          size: 20,
                        ),
                        onPressed: () => _removeReasoningParam(actualIndex),
                        tooltip: AppLocalizations.of(context)!.modelParamDelete,
                      ),
                  ],
                );
                // Keep the established single-row header when the editable
                // name still has room. At phone widths, Wrap moves the control
                // group below it while keeping the TextFormField in the same
                // element subtree, preserving its focus, selection and caret.
                const minNameWidth = 112.0;
                const dragAndGapWidth = 28.0;
                final controlsWidth = 100.0 + 4 + 40 + (isInherited ? 0 : 48);
                final fitsInline = constraints.maxWidth >=
                    dragAndGapWidth + minNameWidth + controlsWidth + 4;
                final nameRowWidth = fitsInline
                    ? constraints.maxWidth - controlsWidth - 4
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: nameRowWidth,
                      child: Row(
                        children: [
                          _buildDragHandle(index: displayIndex),
                          const SizedBox(width: 2),
                          Expanded(
                            child: _ConstrainedHintField(
                              key: ValueKey((param, 'name')),
                              initialValue: param.paramName,
                              hint: AppLocalizations.of(context)!
                                  .reasoningNameExample,
                              decoration: InputDecoration(
                                label: _reasoningFieldLabel(
                                  AppLocalizations.of(context)!
                                      .reasoningParameterNameSource(
                                    _paramSourceLabel(param),
                                  ),
                                ),
                                border: const OutlineInputBorder(),
                                isDense: true,
                                errorText: isDuplicate
                                    ? AppLocalizations.of(context)!
                                        .modelParamDuplicate(
                                        param.paramName.trim(),
                                      )
                                    : null,
                                errorStyle: const TextStyle(fontSize: 11),
                              ),
                              onChanged: (v) {
                                param.paramName = v;
                                setState(() {});
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    controls,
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
              _ConstrainedHintField(
                key: ValueKey((param, 'jsonValue')),
                initialValue:
                    param.options.isNotEmpty ? param.options.first : '',
                hint: AppLocalizations.of(context)!
                    .reasoningJsonExample('{"thinking": {"budget": 1024}}'),
                maxLines: 5,
                decoration: InputDecoration(
                  label: _reasoningFieldLabel(
                    AppLocalizations.of(context)!.reasoningJsonValue,
                  ),
                  border: const OutlineInputBorder(),
                  alignLabelWithHint: true,
                  errorText: _jsonValueError(
                    param.options.isNotEmpty ? param.options.first : '',
                  )
                      ? AppLocalizations.of(context)!.codeEditorInvalidFormat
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
              )
            else ...[
              DragSortArea(
                wrap: false,
                rowExtent: 56,
                values: _additionalBlockValues[param] ?? const <String>[],
                selected: (v) =>
                    _additionalSelectedValues[param]?.contains(v) ?? false,
                deletable: (v) =>
                    !(_providerAdditionalValues[param]?.contains(v) ?? false),
                onTap: (v) => _toggleAdditionalBlock(param, v),
                onDelete: (v) => _removeAdditionalBlock(param, v),
                onReorder: (from, to) =>
                    _moveAdditionalBlockTo(param, from, to),
                itemBuilder: (context, index, value) => Row(
                  children: [
                    DragSortRowHandle(
                      index: index,
                      feedback: Material(
                        color:
                            Theme.of(context).colorScheme.surfaceContainerHigh,
                        child: Row(
                          children: [
                            const Icon(Icons.drag_handle),
                            Text(value),
                          ],
                        ),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                    Expanded(child: Text(value)),
                    if (!(_providerAdditionalValues[param]?.contains(value) ??
                        false))
                      IconButton(
                        tooltip: AppLocalizations.of(context)!
                            .providerDeleteOptionTooltip,
                        onPressed: () => _removeAdditionalBlock(param, value),
                        icon: Icon(
                          Icons.remove_circle,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    Switch(
                      value:
                          _additionalSelectedValues[param]?.contains(value) ??
                              false,
                      onChanged: (_) => _toggleAdditionalBlock(param, value),
                    ),
                  ],
                ),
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

class _ConstrainedHintField extends StatefulWidget {
  const _ConstrainedHintField({
    super.key,
    required this.hint,
    required this.decoration,
    this.controller,
    this.initialValue,
    this.maxLines = 1,
    this.autofocus = false,
    this.onChanged,
  }) : assert(controller == null || initialValue == null);

  final String hint;
  final InputDecoration decoration;
  final TextEditingController? controller;
  final String? initialValue;
  final int maxLines;
  final bool autofocus;
  final ValueChanged<String>? onChanged;

  @override
  State<_ConstrainedHintField> createState() => _ConstrainedHintFieldState();
}

class _ConstrainedHintFieldState extends State<_ConstrainedHintField> {
  final _statesController = WidgetStatesController();

  @override
  void dispose() {
    _statesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final decoration = widget.decoration.copyWith(
      hint: ExcludeSemantics(
        child: ConstrainedInputHint(
          widget.hint,
          statesController: _statesController,
          maxLines: widget.maxLines,
        ),
      ),
    );
    final field = widget.controller == null
        ? TextFormField(
            initialValue: widget.initialValue,
            statesController: _statesController,
            maxLines: widget.maxLines,
            autofocus: widget.autofocus,
            decoration: decoration,
            onChanged: widget.onChanged,
          )
        : TextField(
            controller: widget.controller,
            statesController: _statesController,
            maxLines: widget.maxLines,
            autofocus: widget.autofocus,
            decoration: decoration,
            onChanged: widget.onChanged,
          );
    return Semantics(hint: widget.hint, child: field);
  }
}

class _ReasoningEffortValueDialog extends StatefulWidget {
  const _ReasoningEffortValueDialog({
    required this.title,
    required this.hint,
    required this.cancelLabel,
    required this.confirmLabel,
  });

  final String title;
  final String hint;
  final String cancelLabel;
  final String confirmLabel;

  @override
  State<_ReasoningEffortValueDialog> createState() =>
      _ReasoningEffortValueDialogState();
}

class _ReasoningEffortValueDialogState
    extends State<_ReasoningEffortValueDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: ConstrainedText(
        widget.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: _ConstrainedHintField(
        controller: _controller,
        autofocus: true,
        hint: widget.hint,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          isDense: true,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: ConstrainedText(
            widget.cancelLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: ConstrainedText(
            widget.confirmLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
