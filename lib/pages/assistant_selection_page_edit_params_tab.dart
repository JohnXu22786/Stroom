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
  final seedHintStates = WidgetStatesController();
  List<CustomParameter> customParameters;
  List<ReasoningParam> reasoningParams;
  Map<String, Map<String, dynamic>> llmParamOverrides;
  final Set<String> touchedParamNames = {};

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
  vars.touchedParamNames.add(name);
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
  final toggle =
      vars.reasoningParams.where((p) => p.isReasoningToggle).firstOrNull ??
      defaults[0];
  final effort = findEffortParam(vars.reasoningParams) ?? defaults[1];
  final extras = vars.reasoningParams
      .where((p) => !p.isReasoningToggle && !p.isEffortParam)
      .toList();

  void update(ReasoningParam before, ReasoningParam after) {
    setDlgState(() {
      final index = vars.reasoningParams.indexWhere(
        (p) => p.paramName == before.paramName,
      );
      if (index >= 0) {
        if (before.paramName != after.paramName) {
          vars.llmParamOverrides.remove(before.paramName);
          vars.touchedParamNames.remove(before.paramName);
        }
        vars.reasoningParams[index] = after;
      } else {
        vars.reasoningParams.insert(0, after);
      }
      _setAssistantParamOverride(vars, after.paramName, enabled: after.enabled);
    });
  }

  Widget row(ReasoningParam param, {bool fixed = false}) {
    final current =
        vars.reasoningParams
            .where((p) => p.paramName == param.paramName)
            .firstOrNull ??
        param;
    return _AssistantReasoningRow(
      key: ValueKey('assistant-reasoning-${param.paramName}'),
      param: current,
      fixed: fixed,
      onChanged: (next) => update(current, next),
      canReset: vars.llmParamOverrides.containsKey(current.paramName),
      onReset: () => setDlgState(() {
        vars.llmParamOverrides.remove(current.paramName);
        vars.touchedParamNames.remove(current.paramName);
      }),
      onRemove: fixed
          ? null
          : () => setDlgState(() {
              vars.reasoningParams.removeWhere(
                (p) => p.paramName == current.paramName,
              );
              vars.llmParamOverrides.remove(current.paramName);
              vars.touchedParamNames.remove(current.paramName);
            }),
    );
  }

  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _AssistantParamSectionHeader(title: l10n.reasoningToggle),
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

Future<void> _addAssistantReasoningParam(
  BuildContext context,
  StateSetter setDlgState,
  _EditDialogVars vars,
) async {
  final controller = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(AppLocalizations.of(context)!.assistantAddParameter),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: AppLocalizations.of(context)!.assistantParameterName,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(AppLocalizations.of(context)!.batchDlgCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
          child: Text(AppLocalizations.of(context)!.assistantAddParameter),
        ),
      ],
    ),
  );
  controller.dispose();
  if (name == null ||
      name.isEmpty ||
      vars.reasoningParams.any((p) => p.paramName == name))
    return;
  setDlgState(
    () => vars.reasoningParams.insert(
      0,
      ReasoningParam(paramName: name, enabled: false),
    ),
  );
}

class _AssistantParamSectionHeader extends StatelessWidget {
  const _AssistantParamSectionHeader({required this.title, this.action});
  final String title;
  final Widget? action;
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
      if (action != null) action!,
    ],
  );
}

class _AssistantReasoningRow extends StatefulWidget {
  const _AssistantReasoningRow({
    super.key,
    required this.param,
    required this.fixed,
    required this.onChanged,
    this.canReset = false,
    this.onReset,
    this.onRemove,
  });
  final ReasoningParam param;
  final bool fixed;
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
    final summary = p.options.isEmpty
        ? p.paramName
        : '${p.paramName} · ${p.options.join(', ')}';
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
                  tooltip: MaterialLocalizations.of(context)
                      .deleteButtonTooltip,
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
                TextFormField(
                  initialValue: p.paramName,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context)!
                        .assistantParameterName,
                  ),
                  onChanged: (value) {
                    if (value.trim().isNotEmpty)
                      widget.onChanged(p.copy()..paramName = value.trim());
                  },
                ),
                if (p.isReasoningToggle) ...[
                  TextFormField(
                    initialValue: p.onValue ?? '',
                    decoration: const InputDecoration(labelText: 'On value'),
                    onChanged: (v) => widget.onChanged(p.copy()..onValue = v),
                  ),
                  TextFormField(
                    initialValue: p.offValue ?? '',
                    decoration: const InputDecoration(labelText: 'Off value'),
                    onChanged: (v) => widget.onChanged(p.copy()..offValue = v),
                  ),
                ] else if (p.isEffortParam)
                  Wrap(
                    spacing: 4,
                    children: [
                      for (final option in [
                        'low',
                        'medium',
                        'high',
                        'xhigh',
                        'max',
                        'none',
                        'minimal',
                      ])
                        FilterChip(
                          label: Text(option),
                          selected: p.options.contains(option),
                          onSelected: (selected) {
                            final next = p.copy();
                            if (selected) {
                              next.options.add(option);
                            } else {
                              next.options.remove(option);
                            }
                            widget.onChanged(next);
                          },
                        ),
                    ],
                  ),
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
  return SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        _assistantReasoningSection(context, setDlgState, vars),
        // Override rule explanation
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.tertiaryContainer
                  .withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Theme.of(context).colorScheme.tertiary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppLocalizations.of(context)!.assistantParamOverrideHelp,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Temperature
        SwitchListTile(
          title: Text(AppLocalizations.of(context)!.assistantTemperature),
          subtitle: Text('${vars.temperature}'),
          value: vars.enableTemperature,
          onChanged: (v) => setDlgState(() {
            vars.enableTemperature = v;
            _setAssistantParamOverride(vars, 'temperature', enabled: v);
          }),
        ),
        if (vars.enableTemperature)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: vars.temperature,
              min: 0,
              max: 2,
              divisions: 40,
              label: vars.temperature.toStringAsFixed(2),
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
        const Divider(),

        // Top P
        SwitchListTile(
          title: const Text('Top P'),
          subtitle: Text('${vars.topP}'),
          value: vars.enableTopP,
          onChanged: (v) => setDlgState(() {
            vars.enableTopP = v;
            _setAssistantParamOverride(vars, 'top_p', enabled: v);
          }),
        ),
        if (vars.enableTopP)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: vars.topP,
              min: 0,
              max: 1,
              divisions: 20,
              label: vars.topP.toStringAsFixed(2),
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
        const Divider(),

        // Max Tokens
        SwitchListTile(
          title: Text(AppLocalizations.of(context)!.assistantMaxTokens),
          subtitle: Text('${vars.maxTokens}'),
          value: vars.enableMaxTokens,
          onChanged: (v) => setDlgState(() {
            vars.enableMaxTokens = v;
            _setAssistantParamOverride(vars, 'max_tokens', enabled: v);
          }),
        ),
        if (vars.enableMaxTokens)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: vars.maxTokens.toDouble(),
              min: 256,
              max: 32768,
              divisions: 127,
              label: '${vars.maxTokens}',
              onChanged: (v) => setDlgState(() {
                vars.maxTokens = v.round();
                _setAssistantParamOverride(
                  vars,
                  'max_tokens',
                  value: v.round(),
                  setValue: true,
                );
              }),
            ),
          ),
        const Divider(),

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

        // Frequency Penalty
        SwitchListTile(
          title: Text(AppLocalizations.of(context)!.assistantFrequencyPenalty),
          subtitle: Text('${vars.frequencyPenalty}'),
          value: vars.enableFrequencyPenalty,
          onChanged: (v) => setDlgState(() {
            vars.enableFrequencyPenalty = v;
            _setAssistantParamOverride(vars, 'frequency_penalty', enabled: v);
          }),
        ),
        if (vars.enableFrequencyPenalty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: vars.frequencyPenalty,
              min: -2,
              max: 2,
              divisions: 40,
              label: vars.frequencyPenalty.toStringAsFixed(2),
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
        const Divider(),

        // Presence Penalty
        SwitchListTile(
          title: Text(AppLocalizations.of(context)!.assistantPresencePenalty),
          subtitle: Text('${vars.presencePenalty}'),
          value: vars.enablePresencePenalty,
          onChanged: (v) => setDlgState(() {
            vars.enablePresencePenalty = v;
            _setAssistantParamOverride(vars, 'presence_penalty', enabled: v);
          }),
        ),
        if (vars.enablePresencePenalty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: vars.presencePenalty,
              min: -2,
              max: 2,
              divisions: 40,
              label: vars.presencePenalty.toStringAsFixed(2),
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
        const Divider(),

        // Seed
        SwitchListTile(
          title: Text(AppLocalizations.of(context)!.assistantRandomSeed),
          subtitle: Text(
            vars.seed?.toString() ??
                AppLocalizations.of(context)!.providerNotConfigured,
          ),
          value: vars.enableSeed,
          onChanged: (v) => setDlgState(() {
            vars.enableSeed = v;
            _setAssistantParamOverride(vars, 'seed', enabled: v);
          }),
        ),
        if (vars.enableSeed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: InputDecoration(
                label: ConstrainedText(
                  AppLocalizations.of(context)!.assistantSeedValue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                hint: ConstrainedInputHint(
                  AppLocalizations.of(context)!.assistantIntegerSeedHint,
                  statesController: vars.seedHintStates,
                ),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              keyboardType: TextInputType.number,
              statesController: vars.seedHintStates,
              controller: seedController,
              onChanged: (v) => setDlgState(() {
                vars.seed = int.tryParse(v);
              }),
            ),
          ),
        const Divider(),

        // Web Search
        SwitchListTile(
          title: Text(AppLocalizations.of(context)!.assistantWebSearch),
          value: vars.enableWebSearch,
          onChanged: (v) => setDlgState(() => vars.enableWebSearch = v),
        ),
        const Divider(),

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
                    setDlgState(() {
                      vars.customParameters.add(
                        CustomParameter(name: name, type: type, value: value),
                      );
                    });
                  });
                },
              ),
            ],
          ),
        ),
        if (vars.customParameters.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              AppLocalizations.of(context)!.assistantNoCustomParameters,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
          )
        else
          ...vars.customParameters.asMap().entries.map((entry) {
            final i = entry.key;
            final cp = entry.value;
            return ListTile(
              dense: true,
              title: Text(
                cp.name,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              subtitle: Text('${cp.type}: ${cp.value?.toString() ?? 'null'}'),
              trailing: IconButton(
                icon: Icon(
                  Icons.remove_circle,
                  size: 22,
                  color: Theme.of(context).colorScheme.error,
                ),
                onPressed: () {
                  setDlgState(() {
                    vars.customParameters.removeAt(i);
                  });
                },
              ),
              onTap: () {
                showEditCustomParameterDialog(context, cp, (name, type, value) {
                  setDlgState(() {
                    vars.customParameters[i] = CustomParameter(
                      name: name,
                      type: type,
                      value: value,
                    );
                  });
                });
              },
            );
          }),
        const SizedBox(height: 16),
      ],
    ),
  );
}
