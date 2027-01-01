import 'dart:convert';
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:flutter/material.dart';

import '../widgets/island_feedback.dart';

import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';

import '../providers/provider_config.dart';
import '../models/llm_param_overrides.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/drag_sort_area.dart';
import 'llm_model_config_shared.dart';
import 'model_config_shared.dart';

import '../widgets/constrained_text.dart';
import 'llm_param_settings_widgets.dart';

part 'llm_model_config_page_custom_params.dart';
part 'llm_model_config_page_reasoning.dart';
part 'llm_model_config_page_reasoning_builders.dart';
part 'llm_model_config_page_save.dart';
part 'llm_model_config_page_sections.dart';

/// LLM 模型配置编辑页面
/// 包含基本设置和 LLM 专有参数（温度、Top P 等）
class LlmModelConfigPage extends StatefulWidget {
  final ModelConfig? model; // null = 新建, non-null = 编辑

  /// 所属供应商配置。供应商已配置的推理参数会实时合并显示到本页
  /// （继承视图），模型修改后参数才变为模型独立配置。
  final ProviderConfigItem? provider;

  const LlmModelConfigPage({super.key, this.model, this.provider});

  @override
  State<LlmModelConfigPage> createState() => _LlmModelConfigPageState();
}

class _LlmModelConfigPageState extends State<LlmModelConfigPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _modelIdController;
  late final TextEditingController _contextController;
  late final TextEditingController _maxTokensController;
  late final TextEditingController _seedController;
  late List<CustomParam> _customParams;
  late List<ReasoningParam> _reasoningParams;

  // ===================================================================
  // 推理力度参数「勾选块」状态（仅内存，不序列化）
  //
  // 模型页力度参数以块（OptionChip 风格）展示：块 = 一个可选值，
  // 点击高亮选中、再点取消（多选）；块来自供应商提供的值 + 模型
  // 自己添加的值。勾选结果按块顺序写入模型的 options。
  // ===================================================================

  /// 所有力度块的顺序（供应商值在前 + 模型独有值在后），可拖拽排序。
  late List<String> _effortBlockValues;

  /// 当前勾选（高亮）的值集合。
  late Set<String> _effortSelectedValues;

  /// 打开页面时供应商提供的力度值集合——来源判定：供应商的块不能
  /// 删除（只能取消勾选），模型自己添加的块带删除按钮。
  late Set<String> _providerEffortValues;

  /// 打开页面时各推理参数工作副本的初始快照（reset 还原用，按实例
  /// 身份索引；工作副本实例在会话内不变）。
  late final Map<ReasoningParam, ReasoningParam> _initialParamSnapshots;

  /// Params present when the page opened; session-added params have reset
  /// snapshots but must remain distinct from provider-inherited params.
  late final Set<ReasoningParam> _initialReasoningParams;

  /// 打开页面时力度块状态的初始快照（reset 还原用）。
  late List<String> _initialBlockValues;
  late Set<String> _initialSelectedValues;

  // ===================================================================
  // 附加推理参数「勾选块」状态（仅内存，不序列化）
  // 与推理力度相同的胶囊块编辑样式：块 = 选项值，点击勾选/取消
  // （默认全选），长按拖拽排序；供应商来源的块不可删除。
  // ===================================================================

  /// 每个附加参数（string/number 类型）的块顺序。
  final Map<ReasoningParam, List<String>> _additionalBlockValues = {};

  /// 每个附加参数的勾选集合。
  final Map<ReasoningParam, Set<String>> _additionalSelectedValues = {};

  /// 每个附加参数在供应商侧的选项值集合（删除按钮判定，顺序即供应商
  /// 顺序，用于块顺序回退）。
  final Map<ReasoningParam, List<String>> _providerAdditionalValues = {};

  /// The selected option when an additional parameter entered JSON editing.
  /// Used to reconcile a JSON edit back into its option block on type change.
  final Map<ReasoningParam, String?> _additionalJsonInitialValues = {};

  /// 自定义参数（CustomParam）选项的勾选集合（照搬推理力度块交互，
  /// 默认全选；保存时 options = 勾选的选项）。
  final Map<CustomParam, Set<String>> _customParamSelectedValues = {};

  /// 每个自定义参数的选项块列表（与力度/附加参数同款：块 = 候选值，
  /// 勾选状态独立于列表；未勾选的块保持可见）。
  final Map<CustomParam, List<String>> _customParamBlockValues = {};
  final Map<CustomParam, bool> _customParamEnabled = {};
  final Set<CustomParam> _editedCustomParamEnabled = {};

  /// 每个自定义参数在供应商侧的选项值（删除按钮判定，顺序即供应商
  /// 顺序，用于块顺序回退）。
  final Map<CustomParam, List<String>> _providerCustomParamValues = {};

  /// 打开页面时自定义参数工作副本的成员（按实例身份）——本会话通过
  /// 「添加参数」创建的参数不在此集合。供应商继承判定（删除按钮显隐）
  /// 用它区分「供应商传递下来的参数」与「本会话新建后改名的参数」。
  late final Set<CustomParam> _initialCustomParams;

  /// reset 版本号：每次还原参数时 +1，用于强制重建推理区输入框
  /// （TextFormField 的 internal state 不会跟随 initialValue 更新，
  /// 必须重建才能显示还原后的值）。
  int _reasoningResetVersion = 0;

  final Map<int, String?> _jsonErrors = {};

  // Slider values
  double _temperature = 0.7;
  double _topP = 1.0;
  double _frequencyPenalty = 0.0;
  double _presencePenalty = 0.0;

  // Toggle flags (like AssistantSettings)
  bool _enableTemperature = false;
  bool _enableTopP = false;
  bool _enableFrequencyPenalty = false;
  bool _enablePresencePenalty = false;
  bool _enableMaxTokens = false;
  bool _enableSeed = false;
  final Set<String> _editedLlmParamFields = {};
  final Set<String> _resetLlmParamFields = {};
  late final Map<String, LlmParamOverride> _initialLlmParamOverrides;

  // 端点类型覆盖（默认关 = 继承供应商的端点类型）
  bool _overrideEndpointType = false;
  String _endpointType = 'openai';

  bool _isSaving = false;

  ReasoningParam? _upstreamReasoning(ReasoningParam param) =>
      widget.provider?.reasoningParams
          .where((p) =>
              p.paramName == param.paramName ||
              (p.isEffortParam && param.isEffortParam) ||
              (p.isReasoningToggle && param.isReasoningToggle))
          .firstOrNull;

  void _setReasoningEnabled(ReasoningParam param, bool enabled) {
    setState(() {
      param.enabled = enabled;
      _editedLlmParamFields.add('${param.paramName}.enabled');
    });
  }

  bool _hasLlmParamOverride(String name) {
    final config = widget.model?.typeConfig ?? const <String, dynamic>{};
    if (_editedLlmParamFields.any((f) => f.startsWith('$name.'))) return true;
    if (_resetLlmParamFields.contains('$name.enabled')) return false;
    if (hasLlmParamOverrideLayer(config))
      return readLlmParamOverrides(config).containsKey(name);
    const legacyFields = {
      'temperature': ['temperature', 'enableTemperature'],
      'top_p': ['topP', 'enableTopP'],
      'frequency_penalty': ['frequencyPenalty', 'enableFrequencyPenalty'],
      'presence_penalty': ['presencePenalty', 'enablePresencePenalty'],
      'max_tokens': ['maxTokens', 'enableMaxTokens'],
      'seed': ['seed', 'enableSeed'],
    };
    return config[legacyFields[name]?.last] == true;
  }

  bool get _isEditing => widget.model != null;

  late final String _initialEditorState;

  // Compare the same normalized editor representation on entry and exit.
  // Defaults and inherited rows must never make an untouched form dirty.
  String _editorState() => jsonEncode([
        _nameController.text,
        _modelIdController.text,
        _contextController.text,
        _overrideEndpointType,
        _endpointType,
        _temperature,
        _topP,
        _frequencyPenalty,
        _presencePenalty,
        _maxTokensController.text,
        _seedController.text,
        _enableTemperature,
        _enableTopP,
        _enableFrequencyPenalty,
        _enablePresencePenalty,
        _enableMaxTokens,
        _enableSeed,
        for (final p in _customParams)
          [
            p.toMap(),
            _customParamEnabled[p],
            _customParamBlockValues[p],
            _customParamSelectedValues[p]?.toList()?..sort()
          ],
        for (final p in _reasoningParams)
          [
            p.toMap(),
            _additionalBlockValues[p],
            _additionalSelectedValues[p]?.toList()?..sort()
          ],
        _effortBlockValues,
        _effortSelectedValues.toList()..sort(),
        _editedLlmParamFields.toList(),
        _resetLlmParamFields.toList(),
        _editedCustomParamEnabled.map((p) => p.paramName).toList(),
      ]);

  bool get _hasUnsavedChanges => _initialEditorState != _editorState();

  /// 应用「力度参数遮蔽」：模型有自己的力度参数时，移除供应商的
  /// 异名力度参数（页面不显示、不持久化、不参与未保存比较）。
  /// 按参数名匹配（工作副本是 copy() 实例，不能按身份比较）。
  List<ReasoningParam> _applyEffortShadowing(
    List<ReasoningParam> merged,
    List<ReasoningParam> modelParams,
  ) {
    final modelEffort = findEffortParam(modelParams);
    if (modelEffort == null) return merged;
    final modelEffortName = modelEffort.paramName;
    return merged
        .where((p) => !p.isEffortParam || p.paramName == modelEffortName)
        .toList();
  }

  bool _hasSavedCustomParamOptionSelection(CustomParam param) =>
      widget.model?.customParams.any(
        (saved) =>
            saved.paramName.trim() == param.paramName.trim() &&
            (saved.options.isNotEmpty || saved.optionOrder.isNotEmpty),
      ) ??
      false;

  @override
  void initState() {
    super.initState();
    final m = widget.model;
    _nameController = TextEditingController(text: m?.name ?? '');
    _modelIdController = TextEditingController(text: m?.modelId ?? '');
    final context = (m?.typeConfig['context'] as num?)?.toInt() ??
        (m?.typeConfig['maxTokens'] as num?)?.toInt();
    _contextController = TextEditingController(
      text: context != null ? context.toString() : '',
    );

    // Initialize LLM-specific params from typeConfig with toggle support
    final providerConfig =
        widget.provider?.typeConfig ?? const <String, dynamic>{};
    final providerOverrides = readLlmParamOverrides(providerConfig);
    dynamic inheritedValue(String key, String legacyKey) =>
        providerOverrides[key]?['value'] ?? providerConfig[legacyKey];
    bool inheritedEnabled(String key, String legacyKey) =>
        providerOverrides[key]?['enabled'] as bool? ??
        providerConfig[legacyKey] as bool? ??
        false;
    final modelConfig = m?.typeConfig ?? const <String, dynamic>{};
    _initialLlmParamOverrides = readLlmParamOverrides(modelConfig);
    dynamic local(String key, String field, String legacyKey) {
      if (hasLlmParamOverrideLayer(modelConfig)) {
        return _initialLlmParamOverrides[key]?[field];
      }
      // The old editor saved false and the displayed value even when
      // untouched. Only an enabled legacy row proves a local override.
      final flag = switch (key) {
        'temperature' => 'enableTemperature',
        'top_p' => 'enableTopP',
        'frequency_penalty' => 'enableFrequencyPenalty',
        'presence_penalty' => 'enablePresencePenalty',
        'max_tokens' => 'enableMaxTokens',
        'seed' => 'enableSeed',
        _ => null,
      };
      return modelConfig[flag] == true ? modelConfig[legacyKey] : null;
    }

    _temperature = (local('temperature', 'value', 'temperature') as num?)
            ?.toDouble() ??
        (inheritedValue('temperature', 'temperature') as num?)?.toDouble() ??
        0.7;
    _topP = (local('top_p', 'value', 'topP') as num?)?.toDouble() ??
        (inheritedValue('top_p', 'topP') as num?)?.toDouble() ??
        1.0;
    _frequencyPenalty =
        (local('frequency_penalty', 'value', 'frequencyPenalty') as num?)
                ?.toDouble() ??
            (inheritedValue('frequency_penalty', 'frequencyPenalty') as num?)
                ?.toDouble() ??
            0.0;
    _presencePenalty =
        (local('presence_penalty', 'value', 'presencePenalty') as num?)
                ?.toDouble() ??
            (inheritedValue('presence_penalty', 'presencePenalty') as num?)
                ?.toDouble() ??
            0.0;

    // Read enable flags from typeConfig, default to false for new models
    // (existing configs with saved flags use their saved values)
    _enableTemperature =
        local('temperature', 'enabled', 'enableTemperature') as bool? ??
            inheritedEnabled('temperature', 'enableTemperature');
    _enableTopP = local('top_p', 'enabled', 'enableTopP') as bool? ??
        inheritedEnabled('top_p', 'enableTopP');
    _enableFrequencyPenalty =
        local('frequency_penalty', 'enabled', 'enableFrequencyPenalty')
                as bool? ??
            inheritedEnabled('frequency_penalty', 'enableFrequencyPenalty');
    _enablePresencePenalty =
        local('presence_penalty', 'enabled', 'enablePresencePenalty')
                as bool? ??
            inheritedEnabled('presence_penalty', 'enablePresencePenalty');
    _enableMaxTokens =
        local('max_tokens', 'enabled', 'enableMaxTokens') as bool? ??
            inheritedEnabled('max_tokens', 'enableMaxTokens');
    _enableSeed = local('seed', 'enabled', 'enableSeed') as bool? ??
        inheritedEnabled('seed', 'enableSeed');

    final maxTokens =
        (local('max_tokens', 'value', 'maxTokens') as num?)?.toInt() ??
            (inheritedValue('max_tokens', 'maxTokens') as num?)?.toInt() ??
            65536;
    _maxTokensController = TextEditingController(text: maxTokens.toString());

    final seed =
        local('seed', 'value', 'seed') ?? inheritedValue('seed', 'seed');
    _seedController = TextEditingController(
      text: seed != null ? seed.toString() : '',
    );

    // 端点类型覆盖（默认关 = 继承供应商）
    _overrideEndpointType = m?.endpointType != null;
    _endpointType = m?.endpointType ?? 'openai';

    // 自定义参数：合并供应商与模型参数。同名时默认继承供应商类型/默认
    // 值，仅显式编辑后才使用模型覆盖；模型保存的选项选择与顺序仍保留。
    _customParams = mergeCustomParams(
      widget.provider?.customParams ?? [],
      m?.customParams ?? [],
    ).map((p) => p.copy()).toList();
    // 旧数据升级：string/number 类型且仅有 defaultValue（无 options）时，
    // 把 defaultValue 作为第一个选项并清空 defaultValue（options 为权威，
    // 否则用户取消全部勾选后 defaultValue 仍会发送）。
    // json 用默认值输入框、boolean 无参数值，均不参与。
    for (final p in _customParams) {
      if (!(m?.customParams.any((local) => local.paramName == p.paramName) ??
          false)) {
        p.inheritOptions = true;
      }
      if (p.type == 'string' || p.type == 'number') {
        if (p.options.isEmpty &&
            p.defaultValue.trim().isNotEmpty &&
            (p.inheritOptions || !_hasSavedCustomParamOptionSelection(p))) {
          p.options.add(p.defaultValue);
          p.defaultValue = '';
        }
      }
    }
    // 打开时工作副本成员快照（实例身份）：本会话新建的参数不在此集合，
    // 用于自定义参数的供应商继承判定（删除按钮显隐）。
    _initialCustomParams = {..._customParams};
    for (final param in _customParams) {
      final local = _initialLlmParamOverrides[param.paramName];
      final providerOverrides = readLlmParamOverrides(
        widget.provider?.typeConfig ?? const {},
      );
      _customParamEnabled[param] = local?['enabled'] as bool? ??
          providerOverrides[param.paramName]?['enabled'] as bool? ??
          true;
    }
    // Initialize JSON validation for existing params
    for (int i = 0; i < _customParams.length; i++) {
      _validateJsonField(i, _customParams[i]);
    }
    // 自定义参数勾选块状态：默认全选（json 类型用默认值输入框，不参与）。
    // 块顺序规范化：模型已保存的完整顺序（optionOrder，拖动/添加结果）
    // 在前 + 供应商新增值追加；未保存过顺序时供应商顺序在前 + 模型独有
    // 值——勾选状态不改变显示顺序（修复「选中值自动前置」）。供应商来源
    // 的选项不可删除（只能取消勾选），模型独有选项带删除按钮。
    // 块列表独立于 options（options = 已保存的勾选值，与力度/附加参数
    // 同款），未勾选的块保持可见。
    _customParamSelectedValues.clear();
    _customParamBlockValues.clear();
    _providerCustomParamValues.clear();
    final providerCustomByName = {
      for (final p in widget.provider?.customParams ?? [])
        if (p.paramName.trim().isNotEmpty) p.paramName.trim(): p,
    };
    for (final p in _customParams) {
      if (p.type == 'json') {
        p.optionOrder = const [];
        continue;
      }
      if (p.type == 'boolean') {
        p.options = const [];
        p.optionOrder = const [];
        continue;
      }
      final providerOptions = List<String>.of(
        providerCustomByName[p.paramName.trim()]?.options ?? const [],
      );
      _providerCustomParamValues[p] = providerOptions;
      // savedOptions = 已保存的勾选值（含旧数据 defaultValue 升级后的
      // 首选项）——勾选默认值必须来自它，而不是模型原始字段
      final savedOptions = List<String>.of(p.options);
      p.optionOrder = mergeOptionBlocks(
        providerOptions: providerOptions,
        savedOptions: savedOptions,
        savedOrder: p.optionOrder,
      );
      _customParamBlockValues[p] = List.of(p.optionOrder);
      _customParamSelectedValues[p] =
          savedOptions.isNotEmpty || _hasSavedCustomParamOptionSelection(p)
              ? savedOptions.toSet()
              : {...providerOptions};
    }
    // Reasoning params: 合并视图工作副本（供应商参数 + 模型参数，
    // 同名时模型参数覆盖供应商参数，与请求构建时的合并语义一致）。
    // 无「继承/独立」标记：页面显示什么、保存就写入什么。
    final provider = widget.provider;
    _reasoningParams = mergeReasoningParams(
      provider?.reasoningParams ?? [],
      m?.reasoningParams ?? [],
    ).map((p) => p.copy()).toList();

    // 力度参数遮蔽：模型有自己的力度参数时，供应商的力度参数（可能
    // 同名或异名）被模型版本遮蔽——页面不显示它，也不应持久化它，
    // 否则会产生不可见的陈旧副本（供应商后续修改失效、保存被重名
    // 检查误拦）。仅当模型无力度参数时才保留供应商的力度参数。
    _reasoningParams = _applyEffortShadowing(
      _reasoningParams,
      m?.reasoningParams ?? [],
    );
    if (!_reasoningParams.any((p) => p.isReasoningToggle)) {
      _reasoningParams.insert(0, defaultLlmReasoningParams().first);
    }
    if (!_reasoningParams.any((p) => p.isEffortParam)) {
      final toggleIndex = _reasoningParams.indexWhere(
        (p) => p.isReasoningToggle,
      );
      _reasoningParams.insert(
        toggleIndex < 0 ? 0 : toggleIndex + 1,
        defaultLlmReasoningParams().last,
      );
    }
    final effort = _reasoningParams.firstWhere((p) => p.isEffortParam);
    const defaultEffortValues = ['low', 'medium', 'high', 'xhigh', 'max'];
    final oldEffortOrder = effort.optionOrder.isNotEmpty
        ? List<String>.of(effort.optionOrder)
        : List<String>.of(effort.options);
    final wasVisibleEffort = effort.options.toSet();
    effort.optionOrder = [
      ...oldEffortOrder,
      ...defaultEffortValues.where((value) => !oldEffortOrder.contains(value)),
    ];
    effort.options = effort.optionOrder
        .where(
            (v) => wasVisibleEffort.contains(v) || !oldEffortOrder.contains(v))
        .toList();

    final providerEffort = findEffortParam(provider?.reasoningParams ?? []);
    _providerEffortValues = {
      ...?providerEffort?.options,
      ...?providerEffort?.optionOrder
    };
    _effortBlockValues = mergeOptionBlocks(
      providerOptions: _providerEffortValues.toList(),
      savedOptions: effort.options,
      savedOrder: effort.optionOrder,
    );
    _effortSelectedValues = effort.options.toSet();
    for (final p in _reasoningParams) {
      final inherited = _upstreamReasoning(p);
      final localEnabled = _initialLlmParamOverrides[p.paramName]?['enabled'];
      if (localEnabled is bool) {
        p.enabled = localEnabled;
      } else if (hasLlmParamOverrideLayer(modelConfig) && inherited != null) {
        p.enabled = inherited.enabled;
      }
    }

    // 初始快照（reset 还原用）
    _initialReasoningParams = {..._reasoningParams};
    _initialParamSnapshots = {for (final p in _reasoningParams) p: p.copy()};
    _initialBlockValues = List.of(_effortBlockValues);
    _initialSelectedValues = {..._effortSelectedValues};

    // 附加参数「勾选块」初始化（string/number 类型）：
    // - 块顺序：模型已保存的完整顺序（optionOrder）在前 + 供应商新增值
    //   追加；未保存过顺序时供应商顺序在前 + 模型独有值（与力度参数
    //   同款，勾选状态不改变显示顺序）；
    // - 勾选 = 模型已保存的 options；尚无已保存选择（options 和
    //   optionOrder 均为空）时默认全选供应商值；显式全取消由 optionOrder
    //   保留；
    // - 供应商来源判定用于删除按钮的显隐。
    final providerByName = {
      for (final p in provider?.reasoningParams ?? [])
        if (p.paramName.trim().isNotEmpty) p.paramName.trim(): p,
    };
    _additionalBlockValues.clear();
    _additionalSelectedValues.clear();
    _providerAdditionalValues.clear();
    for (final p in _reasoningParams) {
      if (p.isReasoningToggle || p.isEffortParam) continue;
      if (p.type == 'json' || p.type == 'boolean') continue;
      final providerOptions = List<String>.of(
        providerByName[p.paramName.trim()]?.options ?? const <String>[],
      );
      final modelOptions = p.options;
      _providerAdditionalValues[p] = providerOptions;
      _additionalBlockValues[p] = mergeOptionBlocks(
        providerOptions: providerOptions,
        savedOptions: modelOptions,
        savedOrder: p.optionOrder,
      );
      final hasSavedSelection =
          modelOptions.isNotEmpty || p.optionOrder.isNotEmpty;
      _additionalSelectedValues[p] =
          hasSavedSelection ? modelOptions.toSet() : {...providerOptions};
    }
    _initialEditorState = _editorState();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _modelIdController.dispose();
    _contextController.dispose();
    _maxTokensController.dispose();
    _seedController.dispose();
    super.dispose();
  }

  // ===================================================================
  // Build
  // ===================================================================

  @override
  Widget build(BuildContext context) {
    final title = _isEditing
        ? (widget.model!.name.isNotEmpty
            ? widget.model!.name
            : AppLocalizations.of(context)!.modelEditTitle)
        : AppLocalizations.of(context)!.modelCreateTitle;
    final cs = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: ConstrainedText(
              AppLocalizations.of(context)!.modelDiscardTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            content: Text(AppLocalizations.of(context)!.modelDiscardBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: ConstrainedText(
                  AppLocalizations.of(context)!.batchDlgCancel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: ConstrainedText(
                  AppLocalizations.of(context)!.taskFlowUiDiscard,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
        if (discard == true && context.mounted) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: ConstrainedText(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            TextButton(
              onPressed: _isSaving ? null : _save,
              child: ConstrainedText(
                AppLocalizations.of(context)!.mermaidSaveButton,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ..._buildBasicSettingsSection(cs),
            ..._buildReasoningSection(cs),
            ..._buildLlmParamsSection(cs),
            ..._buildCustomParamsSection(),
          ],
        ),
      ),
    );
  }
}
