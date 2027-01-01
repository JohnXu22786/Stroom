part of 'assistant_selection_page.dart';

/// Mutable holder for the parameter settings edited in
/// [showAssistantFullEditDialog]'s "参数设置" tab.
class _EditDialogVars {
  _EditDialogVars({
    required this.temperature,
    required this.enableTemperature,
    required this.topP,
    required this.enableTopP,
    required this.maxTokens,
    required this.enableMaxTokens,
    required this.maxToolCalls,
    required this.enableMaxToolCalls,
    required this.maxToolOutputChars,
    required this.enableMaxToolOutputChars,
    required this.streamOutput,
    required this.enableWebSearch,
    required this.frequencyPenalty,
    required this.enableFrequencyPenalty,
    required this.presencePenalty,
    required this.enablePresencePenalty,
    required this.seed,
    required this.enableSeed,
    required this.customParameters,
    required this.reasoningParams,
    required this.inheritedReasoningParams,
    required this.inheritedParameterDefaults,
    required this.llmParamOverrides,
    this.defaultModelName,
    this.defaultModelId,
    this.defaultProviderName,
    this.defaultToolNames,
  });

  double temperature;
  bool enableTemperature;
  double topP;
  bool enableTopP;
  int maxTokens;
  bool enableMaxTokens;
  int maxToolCalls;
  bool enableMaxToolCalls;

  /// 工具结果渲染截断上限（字符数，非 token/字节），默认 5000；
  /// [enableMaxToolOutputChars] 关闭时完整发送。
  int maxToolOutputChars;
  bool enableMaxToolOutputChars;
  bool streamOutput;
  bool enableWebSearch;
  double frequencyPenalty;
  bool enableFrequencyPenalty;
  double presencePenalty;
  bool enablePresencePenalty;
  int? seed;
  bool enableSeed;
  String get seedText =>
      (llmParamOverrides['seed']?.containsKey('value') == true
              ? llmParamOverrides['seed']!['value']
              : inheritedParameterDefaults['seed']?['value'])
          ?.toString() ??
      '';
  int maxRevision = 0;
  final Map<String, int> revisions = {};
  void reset(String name) {
    llmParamOverrides.remove(name);
    revisions[name] = (revisions[name] ?? 0) + 1;
  }

  final seedHintStates = WidgetStatesController();
  List<CustomParameter> customParameters;
  List<ReasoningParam> reasoningParams;
  List<ReasoningParam> inheritedReasoningParams;
  Map<String, Map<String, dynamic>> inheritedParameterDefaults;
  Map<String, Map<String, dynamic>> llmParamOverrides;

  /// 默认模型显示名（新建话题时应用；null = 暂不设置，新话题回退到
  /// 对话页模型列表的第一个）。
  String? defaultModelName;

  /// 默认模型的 API 模型 ID（绝对身份）。
  String? defaultModelId;

  /// 默认模型所属供应商名称（绝对身份的一部分）。
  String? defaultProviderName;

  /// 默认启用工具集合（新建话题时应用；未添加的工具保持关闭）。
  /// null = 从未配置默认工具（新话题自动启用全部工具）；非 null（含空集合）
  /// = 已配置，新话题严格使用该集合。
  Set<String>? defaultToolNames;

  /// 用户是否在"默认设置"tab 中改过默认模型。仅当为 true 时才把
  /// [defaultModelName] 写回助手——否则（如只改了名称/提示词就保存）
  /// 保持助手原有的默认模型不变。
  bool defaultsModelEngaged = false;

  /// 用户是否在"默认设置"tab 中改过默认工具。仅当为 true 时才把
  /// [defaultToolNames] 写回助手——否则保持"从未配置"（null）的
  /// 原始状态，新话题继续自动启用全部工具。
  bool defaultsToolsEngaged = false;
}

void _setAssistantParamOverride(
  _EditDialogVars vars,
  String name, {
  bool? enabled,
  Object? value,
  bool setValue = false,
}) {
  final current = Map<String, dynamic>.from(
    vars.llmParamOverrides[name] ?? const {},
  );
  if (enabled != null) current['enabled'] = enabled;
  if (setValue) current['value'] = value;
  vars.llmParamOverrides[name] = current;
}

Widget _assistantReasoningSection(
  BuildContext context,
  StateSetter setDlgState,
  _EditDialogVars vars,
) {
  final l10n = AppLocalizations.of(context)!;
  final defaults = [
    ReasoningParam(
      paramName: 'reasoning.enabled',
      enabled: false,
      isReasoningToggle: true,
      type: 'boolean',
    ),
    ReasoningParam(
      paramName: 'reasoning_effort',
      enabled: false,
      isEffortParam: true,
      options: const ['low', 'medium', 'high', 'xhigh', 'max'],
      optionOrder: const ['low', 'medium', 'high', 'xhigh', 'max'],
    ),
  ];
  final effective = <String, ReasoningParam>{
    for (final param in vars.reasoningParams) param.paramName: param.copy(),
    for (final param in vars.inheritedReasoningParams)
      if (!vars.reasoningParams.any((p) => p.paramName == param.paramName))
        param.paramName: param.copy(),
  };
  final definitions = effective.values.toList();
  final toggle =
      definitions.where((p) => p.isReasoningToggle).firstOrNull ?? defaults[0];
  final effort = findEffortParam(definitions) ?? defaults[1];
  final extras = definitions
      .where((p) => !p.isReasoningToggle && !p.isEffortParam)
      .toList();

  Widget row(ReasoningParam param, {bool fixed = false}) {
    final name = param.paramName;
    final owned =
        !fixed && vars.reasoningParams.any((p) => p.paramName == name);
    final override = vars.llmParamOverrides[name] ??
        (param.isReasoningToggle
            ? vars.llmParamOverrides['reasoning.enabled']
            : null);
    final current = param.copy()
      ..enabled = override?['enabled'] as bool? ?? param.enabled;
    if (override?['optionOrder'] is List && override?['options'] is List) {
      current.optionOrder = List<String>.from(override!['optionOrder']);
      current.options = List<String>.from(override['options']);
    }
    if (!fixed && override?.containsKey('value') == true) {
      current.options = [override!['value'].toString()];
    }
    return _AssistantReasoningRow(
      key: ValueKey((
        'assistant-reasoning-$name',
        vars.revisions[name],
        vars.defaultModelId,
        vars.defaultProviderName
      )),
      param: current,
      fixed: fixed,
      editable: !fixed,
      protectedOptions: {...param.options, ...param.optionOrder},
      onChanged: (next) => setDlgState(() {
        if (next.enabled != current.enabled) {
          _setAssistantParamOverride(vars, name, enabled: next.enabled);
        } else if (param.isEffortParam) {
          vars.llmParamOverrides[name] = {
            ...?override,
            'options': next.options,
            'optionOrder': next.optionOrder,
          };
        } else if (owned) {
          final index =
              vars.reasoningParams.indexWhere((p) => p.paramName == name);
          if (index >= 0) {
            vars.reasoningParams[index] = next..enabled = param.enabled;
          }
        } else {
          _setAssistantParamOverride(vars, name,
              setValue: true, value: next.options.firstOrNull);
        }
      }),
      canReset: override != null,
      onReset: () => setDlgState(() {
        vars.reset(name);
        if (param.isReasoningToggle) {
          vars.llmParamOverrides.remove('reasoning.enabled');
        }
      }),
      onRemove: !owned
          ? null
          : () => setDlgState(() {
                vars.reasoningParams.removeWhere((p) => p.paramName == name);
                vars.reset(name);
              }),
    );
  }

  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _AssistantParamSectionHeader(title: l10n.llmReasoningParams),
        Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Column(
            children: [
              row(toggle, fixed: true),
              const Divider(height: 1),
              row(effort, fixed: true),
              const Divider(height: 1),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () =>
                      _addAssistantReasoningParam(context, setDlgState, vars),
                  icon: const Icon(Icons.add),
                  label: Text(l10n.reasoningAddParameter),
                ),
              ),
              for (final param in extras) ...[
                const Divider(height: 1),
                row(param),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    ),
  );
}

bool _assistantNameTaken(_EditDialogVars vars, String name) =>
    const {
      'reasoning.enabled',
      'reasoning_effort',
      'top_p',
      'temperature',
      'frequency_penalty',
      'presence_penalty',
      'seed',
      'max_tokens'
    }.contains(name) ||
    [...vars.reasoningParams, ...vars.inheritedReasoningParams]
        .any((p) => p.paramName == name) ||
    vars.inheritedParameterDefaults.containsKey(name) ||
    vars.customParameters.any((p) => p.name == name);

void _addAssistantReasoningParam(
    BuildContext context, StateSetter setDlgState, _EditDialogVars vars) {
  showAddCustomParameterDialog(context, (name, type, value) {
    if (_assistantNameTaken(vars, name)) {
      StroomFeedback.showText(context,
          AppLocalizations.of(context)!.providerParamAlreadyExists(name),
          kind: IslandFeedbackKind.warning);
      return;
    }
    final wire = value is String ? value : jsonEncode(value);
    setDlgState(() {
      vars.reasoningParams.insert(
          0,
          ReasoningParam(
            paramName: name,
            type: type,
            enabled: false,
            options: [wire],
          ));
    });
  });
}

class _AssistantEffortOptions extends StatelessWidget {
  const _AssistantEffortOptions(
      {required this.param,
      required this.onChanged,
      required this.protectedOptions});
  final ReasoningParam param;
  final ValueChanged<ReasoningParam> onChanged;
  final Set<String> protectedOptions;
  @override
  Widget build(BuildContext context) {
    const builtins = {'low', 'medium', 'high', 'xhigh', 'max'};
    final order =
        <String>{...param.optionOrder, ...param.options, ...builtins}.toList();
    final selected = param.options.toSet();
    final l = AppLocalizations.of(context)!;
    void update(List<String> next, Set<String> visible) {
      onChanged(param.copy()
        ..optionOrder = next
        ..options = next.where(visible.contains).toList());
    }

    return Column(children: [
      Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: Text(l.reasoningAddEffortValue),
              onPressed: () async {
                var raw = '';
                final value = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                            title: Text(l.reasoningAddEffortValue),
                            content: TextFormField(
                                autofocus: true, onChanged: (v) => raw = v),
                            actions: [
                              TextButton(
                                  onPressed: () =>
                                      Navigator.pop(ctx, raw.trim()),
                                  child: Text(MaterialLocalizations.of(ctx)
                                      .okButtonLabel))
                            ]));
                if (value == null || value.isEmpty || !context.mounted) return;
                if (order.any((v) => v.toLowerCase() == value.toLowerCase())) {
                  StroomFeedback.showText(
                      context, l.providerParamAlreadyExists(value),
                      kind: IslandFeedbackKind.warning);
                  return;
                }
                update([value, ...order], {value, ...selected});
              })),
      DragSortArea(
          values: order,
          wrap: false,
          rowExtent: 56,
          onReorder: (from, to) {
            final next = List<String>.of(order);
            next.insert(to, next.removeAt(from));
            update(next, selected);
          },
          itemBuilder: (ctx, index, value) => Row(children: [
                DragSortRowHandle(
                    index: index,
                    feedback: Material(child: Text(value)),
                    child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.drag_handle))),
                Expanded(
                    child: Text(_assistantReasoningOptionLabel(value),
                        overflow: TextOverflow.ellipsis)),
                if (!protectedOptions.contains(value) &&
                    !builtins.contains(value))
                  IconButton(
                      tooltip:
                          MaterialLocalizations.of(ctx).deleteButtonTooltip,
                      icon: Icon(Icons.remove_circle,
                          color: Theme.of(ctx).colorScheme.error),
                      onPressed: () =>
                          update([...order]..remove(value), selected)),
                Switch(
                    value: selected.contains(value),
                    onChanged: (v) => update(
                        order,
                        v
                            ? {...selected, value}
                            : ({...selected}..remove(value)))),
              ]))
    ]);
  }
}

class _AssistantParameterSettingRow extends StatefulWidget {
  const _AssistantParameterSettingRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onEnabledChanged,
    required this.details,
    this.canReset = false,
    this.onReset,
  });
  final String title, subtitle;
  final bool enabled, canReset;
  final ValueChanged<bool> onEnabledChanged;
  final Widget details;
  final VoidCallback? onReset;
  @override
  State<_AssistantParameterSettingRow> createState() =>
      _AssistantParameterSettingRowState();
}

class _AssistantParameterSettingRowState
    extends State<_AssistantParameterSettingRow> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: widget.title,
                onPressed: () => setState(() => expanded = !expanded),
                icon: Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  color: colors.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => expanded = !expanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title, style: theme.textTheme.titleMedium),
                        Text(
                          widget.subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.canReset)
                IconButton(
                  tooltip: MaterialLocalizations.of(context)
                      .refreshIndicatorSemanticLabel,
                  onPressed: widget.onReset,
                  icon: Icon(Icons.refresh, color: colors.primary),
                ),
              Switch(value: widget.enabled, onChanged: widget.onEnabledChanged),
            ],
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
            child: widget.details,
          ),
      ],
    );
  }
}

String _assistantReasoningOptionLabel(String value) => switch (value) {
      'low' => 'Low',
      'medium' => 'Medium',
      'high' => 'High',
      'xhigh' => 'X-High',
      'max' => 'Max',
      _ => value,
    };

class _AssistantParamSectionHeader extends StatelessWidget {
  const _AssistantParamSectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      );
}

class _AssistantReasoningRow extends StatefulWidget {
  const _AssistantReasoningRow({
    super.key,
    required this.param,
    required this.fixed,
    required this.editable,
    required this.protectedOptions,
    required this.onChanged,
    this.canReset = false,
    this.onReset,
    this.onRemove,
  });
  final ReasoningParam param;
  final bool fixed;
  final bool editable;
  final Set<String> protectedOptions;
  final ValueChanged<ReasoningParam> onChanged;
  final bool canReset;
  final VoidCallback? onReset;
  final VoidCallback? onRemove;
  @override
  State<_AssistantReasoningRow> createState() => _AssistantReasoningRowState();
}

class _AssistantReasoningRowState extends State<_AssistantReasoningRow> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final p = widget.param;
    final title = p.isReasoningToggle
        ? AppLocalizations.of(context)!.reasoningToggle
        : p.isEffortParam
            ? AppLocalizations.of(context)!.chatReasoningEffort
            : p.paramName;
    final options = p.options.map(_assistantReasoningOptionLabel).join(', ');
    final summary = widget.canReset || widget.onRemove != null
        ? '${p.paramName}${options.isEmpty ? '' : ' · $options'}'
        : '${p.paramName}${options.isEmpty ? '' : ' · $options'} · ${AppLocalizations.of(context)!.reasoningCurrentModel}';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: title,
                onPressed: () => setState(() => expanded = !expanded),
                icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => expanded = !expanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          summary,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.canReset)
                IconButton(
                  tooltip: MaterialLocalizations.of(context)
                      .refreshIndicatorSemanticLabel,
                  onPressed: widget.onReset,
                  icon: Icon(
                    Icons.refresh,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              if (widget.onRemove != null)
                IconButton(
                  tooltip:
                      MaterialLocalizations.of(context).deleteButtonTooltip,
                  onPressed: widget.onRemove,
                  icon: Icon(
                    Icons.remove_circle,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              Switch(
                value: p.enabled,
                onChanged: (v) => widget.onChanged(p.copy()..enabled = v),
              ),
            ],
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              children: [
                if (p.isEffortParam)
                  _AssistantEffortOptions(
                      param: p,
                      onChanged: widget.onChanged,
                      protectedOptions: widget.protectedOptions)
                else if (widget.editable)
                  TextFormField(
                    key: ValueKey(p.paramName),
                    initialValue: p.options.firstOrNull ?? '',
                    decoration: InputDecoration(
                        labelText: AppLocalizations.of(context)!
                            .modelParamDefaultValue),
                    onChanged: (v) => widget.onChanged(p.copy()..options = [v]),
                  )
                else
                  SelectableText([
                    p.paramName,
                    if (p.isReasoningToggle) ...[
                      if (p.onValue != null) p.onValue!,
                      if (p.offValue != null) p.offValue!
                    ] else
                      ...p.options
                  ].join(' · ')),
              ],
            ),
          ),
      ],
    );
  }
}

/// Builds the "参数设置" tab of the assistant edit dialog.
/// Reads and mutates settings through [vars]; every mutation must be wrapped
/// in [setDlgState] by the caller of this builder.
Widget _buildEditParamsTab({
  required BuildContext context,
  required StateSetter setDlgState,
  required _EditDialogVars vars,
  required TextEditingController seedController,
}) {
  Object? effectiveValue(String key, Object? fallback) {
    if (vars.llmParamOverrides[key]?.containsKey('value') == true) {
      return vars.llmParamOverrides[key]!['value'];
    }
    return vars.inheritedParameterDefaults[key]?['value'] ??
        switch (key) {
          'max_tokens' => 65536,
          'temperature' => 0.7,
          'seed' => null,
          _ => fallback
        };
  }

  bool effectiveEnabled(String key, bool fallback) =>
      vars.llmParamOverrides[key]?['enabled'] as bool? ??
      vars.inheritedParameterDefaults[key]?['enabled'] as bool? ??
      false;
  String summary(String key, Object? value) => vars.llmParamOverrides
          .containsKey(key)
      ? '$key · $value'
      : '$key · $value · ${AppLocalizations.of(context)!.reasoningCurrentModel}';

  final inheritedCustom = vars.inheritedParameterDefaults.entries.where(
      (entry) =>
          entry.value.containsKey('type') &&
          !vars.customParameters.any((p) => p.name == entry.key));
  return SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        _assistantReasoningSection(context, setDlgState, vars),
        // Custom Parameters section
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Flexible(
                child: ConstrainedText(
                  AppLocalizations.of(context)!.chatCustomParameters,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.add_circle_outline, size: 20),
                tooltip: AppLocalizations.of(context)!.assistantAddParameter,
                onPressed: () {
                  showAddCustomParameterDialog(context, (name, type, value) {
                    if (_assistantNameTaken(vars, name)) {
                      StroomFeedback.showText(
                          context,
                          AppLocalizations.of(context)!
                              .providerParamAlreadyExists(name),
                          kind: IslandFeedbackKind.warning);
                      return;
                    }
                    setDlgState(() {
                      vars.customParameters.insert(
                        0,
                        CustomParameter(name: name, type: type, value: value),
                      );
                      vars.llmParamOverrides[name] = {'enabled': false};
                    });
                  });
                },
              ),
            ],
          ),
        ),
        Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: Column(children: [
              ...vars.customParameters.asMap().entries.map((entry) {
                final i = entry.key;
                final cp = entry.value;
                return ListTile(
                  dense: true,
                  title: Text(
                    cp.name,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                  subtitle:
                      Text('${cp.type}: ${cp.value?.toString() ?? 'null'}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Switch(
                      value: vars.llmParamOverrides[cp.name]?['enabled']
                              as bool? ??
                          true,
                      onChanged: (enabled) => setDlgState(() =>
                          _setAssistantParamOverride(vars, cp.name,
                              enabled: enabled)),
                    ),
                    IconButton(
                      tooltip:
                          MaterialLocalizations.of(context).deleteButtonTooltip,
                      icon: Icon(Icons.remove_circle,
                          size: 22, color: Theme.of(context).colorScheme.error),
                      onPressed: () => setDlgState(() {
                        vars.customParameters.removeAt(i);
                        vars.llmParamOverrides.remove(cp.name);
                      }),
                    ),
                  ]),
                  onTap: () {
                    showEditCustomParameterDialog(context, cp,
                        (name, type, value) {
                      if (name != cp.name && _assistantNameTaken(vars, name)) {
                        StroomFeedback.showText(
                            context,
                            AppLocalizations.of(context)!
                                .providerParamAlreadyExists(name),
                            kind: IslandFeedbackKind.warning);
                        return;
                      }
                      setDlgState(() {
                        vars.customParameters[i] = CustomParameter(
                          name: name,
                          type: type,
                          value: value,
                        );
                        if (name != cp.name &&
                            vars.llmParamOverrides.containsKey(cp.name)) {
                          vars.llmParamOverrides[name] =
                              vars.llmParamOverrides.remove(cp.name)!;
                        }
                      });
                    });
                  },
                );
              }),
              for (final entry in inheritedCustom)
                _AssistantParameterSettingRow(
                  key: ValueKey((
                    entry.key,
                    vars.defaultModelId,
                    vars.defaultProviderName
                  )),
                  title: entry.key,
                  subtitle: summary(entry.key, effectiveValue(entry.key, '')),
                  enabled: effectiveEnabled(entry.key, false),
                  canReset: vars.llmParamOverrides.containsKey(entry.key),
                  onReset: () => setDlgState(() => vars.reset(entry.key)),
                  onEnabledChanged: (v) => setDlgState(() =>
                      _setAssistantParamOverride(vars, entry.key, enabled: v)),
                  details: TextFormField(
                    key: ValueKey(vars.revisions[entry.key]),
                    initialValue: effectiveValue(entry.key, '').toString(),
                    decoration: InputDecoration(
                        labelText: entry.value['type'].toString()),
                    onChanged: (v) => setDlgState(() =>
                        _setAssistantParamOverride(vars, entry.key,
                            value: v, setValue: true)),
                  ),
                ),
              if (vars.customParameters.isNotEmpty ||
                  inheritedCustom.isNotEmpty)
                const Divider(height: 1),
              _AssistantParameterSettingRow(
                title: AppLocalizations.of(context)!.assistantTemperature,
                subtitle: summary(
                  'temperature',
                  effectiveValue('temperature', vars.temperature),
                ),
                enabled:
                    effectiveEnabled('temperature', vars.enableTemperature),
                canReset: vars.llmParamOverrides.containsKey('temperature'),
                onReset: () => setDlgState(
                    () => vars.llmParamOverrides.remove('temperature')),
                onEnabledChanged: (v) => setDlgState(() {
                  vars.enableTemperature = v;
                  _setAssistantParamOverride(vars, 'temperature', enabled: v);
                }),
                details: Slider(
                  value:
                      ((effectiveValue('temperature', vars.temperature) as num?)
                                  ?.toDouble() ??
                              0.7)
                          .clamp(0.0, 2.0),
                  min: 0,
                  max: 2,
                  divisions: 40,
                  onChanged: (v) => setDlgState(() {
                    vars.temperature = v;
                    _setAssistantParamOverride(
                      vars,
                      'temperature',
                      value: v,
                      setValue: true,
                    );
                  }),
                ),
              ),
              const Divider(height: 1),
              _AssistantParameterSettingRow(
                title: 'Top P',
                subtitle: summary('top_p', effectiveValue('top_p', vars.topP)),
                enabled: effectiveEnabled('top_p', vars.enableTopP),
                canReset: vars.llmParamOverrides.containsKey('top_p'),
                onReset: () =>
                    setDlgState(() => vars.llmParamOverrides.remove('top_p')),
                onEnabledChanged: (v) => setDlgState(() {
                  vars.enableTopP = v;
                  _setAssistantParamOverride(vars, 'top_p', enabled: v);
                }),
                details: Slider(
                  value: ((effectiveValue('top_p', vars.topP) as num?)
                              ?.toDouble() ??
                          1)
                      .clamp(0.0, 1.0),
                  min: 0,
                  max: 1,
                  divisions: 20,
                  onChanged: (v) => setDlgState(() {
                    vars.topP = v;
                    _setAssistantParamOverride(
                      vars,
                      'top_p',
                      value: v,
                      setValue: true,
                    );
                  }),
                ),
              ),
              const Divider(height: 1),
              _AssistantParameterSettingRow(
                title: AppLocalizations.of(context)!.assistantMaxTokens,
                subtitle: summary(
                  'max_tokens',
                  effectiveValue('max_tokens', vars.maxTokens),
                ),
                enabled: effectiveEnabled('max_tokens', vars.enableMaxTokens),
                canReset: vars.llmParamOverrides.containsKey('max_tokens'),
                onReset: () => setDlgState(() {
                  vars.llmParamOverrides.remove('max_tokens');
                  vars.maxRevision++;
                }),
                onEnabledChanged: (v) => setDlgState(() {
                  vars.enableMaxTokens = v;
                  _setAssistantParamOverride(vars, 'max_tokens', enabled: v);
                }),
                details: TextFormField(
                  key: ValueKey((
                    vars.maxRevision,
                    vars.defaultModelId,
                    vars.defaultProviderName
                  )),
                  initialValue:
                      '${effectiveValue('max_tokens', vars.maxTokens)}',
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText:
                          AppLocalizations.of(context)!.assistantMaxTokens),
                  onChanged: (raw) {
                    final value = int.tryParse(raw);
                    if (value != null && value > 0) {
                      setDlgState(() {
                        vars.maxTokens = value;
                        _setAssistantParamOverride(vars, 'max_tokens',
                            value: value, setValue: true);
                      });
                    }
                  },
                ),
              ),
              const Divider(height: 1),
              _AssistantParameterSettingRow(
                title: AppLocalizations.of(context)!.assistantFrequencyPenalty,
                subtitle: summary(
                  'frequency_penalty',
                  effectiveValue('frequency_penalty', vars.frequencyPenalty),
                ),
                enabled: effectiveEnabled(
                  'frequency_penalty',
                  vars.enableFrequencyPenalty,
                ),
                canReset:
                    vars.llmParamOverrides.containsKey('frequency_penalty'),
                onReset: () => setDlgState(
                  () => vars.llmParamOverrides.remove('frequency_penalty'),
                ),
                onEnabledChanged: (v) => setDlgState(() {
                  vars.enableFrequencyPenalty = v;
                  _setAssistantParamOverride(vars, 'frequency_penalty',
                      enabled: v);
                }),
                details: Slider(
                  value: ((effectiveValue(
                            'frequency_penalty',
                            vars.frequencyPenalty,
                          ) as num?)
                              ?.toDouble() ??
                          0)
                      .clamp(-2.0, 2.0),
                  min: -2,
                  max: 2,
                  divisions: 40,
                  onChanged: (v) => setDlgState(() {
                    vars.frequencyPenalty = v;
                    _setAssistantParamOverride(
                      vars,
                      'frequency_penalty',
                      value: v,
                      setValue: true,
                    );
                  }),
                ),
              ),
              const Divider(height: 1),
              _AssistantParameterSettingRow(
                title: AppLocalizations.of(context)!.assistantPresencePenalty,
                subtitle: summary(
                  'presence_penalty',
                  effectiveValue('presence_penalty', vars.presencePenalty),
                ),
                enabled: effectiveEnabled(
                  'presence_penalty',
                  vars.enablePresencePenalty,
                ),
                canReset:
                    vars.llmParamOverrides.containsKey('presence_penalty'),
                onReset: () => setDlgState(
                  () => vars.llmParamOverrides.remove('presence_penalty'),
                ),
                onEnabledChanged: (v) => setDlgState(() {
                  vars.enablePresencePenalty = v;
                  _setAssistantParamOverride(vars, 'presence_penalty',
                      enabled: v);
                }),
                details: Slider(
                  value: ((effectiveValue(
                            'presence_penalty',
                            vars.presencePenalty,
                          ) as num?)
                              ?.toDouble() ??
                          0)
                      .clamp(-2.0, 2.0),
                  min: -2,
                  max: 2,
                  divisions: 40,
                  onChanged: (v) => setDlgState(() {
                    vars.presencePenalty = v;
                    _setAssistantParamOverride(
                      vars,
                      'presence_penalty',
                      value: v,
                      setValue: true,
                    );
                  }),
                ),
              ),
              const Divider(height: 1),
              _AssistantParameterSettingRow(
                title: AppLocalizations.of(context)!.assistantRandomSeed,
                subtitle: summary('seed', effectiveValue('seed', vars.seed)),
                enabled: effectiveEnabled('seed', vars.enableSeed),
                canReset: vars.llmParamOverrides.containsKey('seed'),
                onReset: () => setDlgState(() {
                  vars.llmParamOverrides.remove('seed');
                  seedController.text = vars.seedText;
                }),
                onEnabledChanged: (v) => setDlgState(() {
                  vars.enableSeed = v;
                  _setAssistantParamOverride(vars, 'seed', enabled: v);
                }),
                details: TextField(
                  controller: seedController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context)!.assistantSeedValue,
                  ),
                  onChanged: (v) => setDlgState(() {
                    vars.seed = int.tryParse(v);
                    _setAssistantParamOverride(
                      vars,
                      'seed',
                      value: vars.seed,
                      setValue: true,
                    );
                  }),
                ),
              ),
            ])),
        const SizedBox(height: 16),
        // Max Tool Calls
        SwitchListTile(
          title: Text(AppLocalizations.of(context)!.assistantMaxToolCalls),
          subtitle: vars.enableMaxToolCalls
              ? Text(
                  AppLocalizations.of(context)!
                      .assistantRounds(vars.maxToolCalls.toString()),
                )
              : Text(AppLocalizations.of(context)!.assistantUnlimited),
          value: vars.enableMaxToolCalls,
          onChanged: (v) => setDlgState(() => vars.enableMaxToolCalls = v),
        ),
        if (vars.enableMaxToolCalls)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: InputDecoration(
                label: ConstrainedText(
                  AppLocalizations.of(context)!.assistantRoundsLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              keyboardType: TextInputType.number,
              controller: TextEditingController(text: '${vars.maxToolCalls}'),
              onChanged: (v) {
                final n = int.tryParse(v);
                if (n != null && n > 0) vars.maxToolCalls = n;
              },
            ),
          ),
        const Divider(),

        // Stream Output
        SwitchListTile(
          title: Text(AppLocalizations.of(context)!.assistantStreamOutput),
          value: vars.streamOutput,
          onChanged: (v) => setDlgState(() => vars.streamOutput = v),
        ),
        const Divider(),
        // Web Search
        SwitchListTile(
          title: Text(AppLocalizations.of(context)!.assistantWebSearch),
          value: vars.enableWebSearch,
          onChanged: (v) => setDlgState(() => vars.enableWebSearch = v),
        ),
        const Divider(),

        const SizedBox(height: 16),
      ],
    ),
  );
}
