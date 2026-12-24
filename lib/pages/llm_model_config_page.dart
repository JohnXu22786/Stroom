import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';

import '../providers/provider_config.dart';
import '../services/llm_provider_preset_catalog.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/drag_sort_area.dart';
import 'llm_model_config_shared.dart';
import 'model_config_shared.dart';

import '../widgets/constrained_text.dart';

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
  final Map<(ReasoningParam, String), WidgetStatesController>
      _reasoningHintStates = {};

  /// 自定义参数（CustomParam）选项的勾选集合（照搬推理力度块交互，
  /// 默认全选；保存时 options = 勾选的选项）。
  final Map<CustomParam, Set<String>> _customParamSelectedValues = {};

  /// 每个自定义参数的选项块列表（与力度/附加参数同款：块 = 候选值，
  /// 勾选状态独立于列表；未勾选的块保持可见）。
  final Map<CustomParam, List<String>> _customParamBlockValues = {};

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

  // 端点类型覆盖（默认关 = 继承供应商的端点类型）
  bool _overrideEndpointType = false;
  Set<String> get _protocolOptions {
    final provider = widget.provider;
    final fields = provider?.legacyFields ?? const <String, dynamic>{};
    final config = {
      'baseUrl': provider?.host,
      ...fields,
      if (fields['endpointConfig'] case final Map<String, dynamic> endpoint)
        ...endpoint,
    };
    final connector = fields['connectorType'];
    if (connector is String && connector.isNotEmpty) {
      if (connector == 'openai-compatibility') {
        final id = config['providerPresetId'];
        final preset = llmAccountShortcutPresets[id] ??
            findLlmOpenAiProviderPreset(id is String ? id : null);
        if (preset != null) {
          return preset.protocolRoutes.isEmpty
              ? {preset.defaultApiProtocol}
              : preset.protocolRoutes.keys.toSet();
        }
      }
      return cloudApiProtocolsForModel(
        connectorType: connector,
        authType: fields['authType'] as String? ?? 'api_key',
        endpointConfig: config,
        modelId: _modelIdController.text.trim(),
      );
    }
    return supportedApiProtocolsForSupplier(provider?.apiProtocol ??
        apiProtocolFromLegacyEndpointType(provider?.endpointType));
  }

  String get _selectedProtocol => _protocolOptions.contains(_apiProtocol)
      ? _apiProtocol
      : _protocolOptions.firstOrNull ?? _apiProtocol;

  String _apiProtocol = 'openai.chat_completions';

  bool _isSaving = false;

  bool get _isEditing => widget.model != null;

  /// Whether the user has made unsaved changes.
  bool get _hasUnsavedChanges {
    final m = widget.model;
    if (m == null) {
      // New model: check if any field is non-empty or any param added
      if (_nameController.text.isNotEmpty) return true;
      if (_modelIdController.text.isNotEmpty) return true;
      if (_contextController.text.isNotEmpty) return true;
      // 新模型 + 供应商参数：打开即显示供应商参数不算改动，与
      // merge(provider, []) 初始态比较（默认不选 → 力度 options 为空）。
      // 注意：merge 结果可能包含供应商的共享实例，归一化前必须拷贝，
      // 否则会把「默认不选」写回供应商配置（模型改动污染供应商）。
      _syncCustomParamOptionsFromBlocks();
      _syncEffortOptionsFromBlocks();
      _syncAdditionalOptionsFromBlocks();
      if (jsonEncode(_baselineCustomParams()) !=
          jsonEncode(_customParams.map((p) => p.toMap()).toList())) {
        return true;
      }
      final initialReasoning = mergeReasoningParams(
        widget.provider?.reasoningParams ?? [],
        const [],
      ).map((p) => p.copy()).toList();
      final initialEffort = initialReasoning.cast<ReasoningParam?>().firstWhere(
            (p) => p?.isEffortParam ?? false,
            orElse: () => null,
          );
      if (initialEffort != null) {
        _normalizeBaselineEffort(initialEffort, const []);
      }
      for (final p in initialReasoning) {
        if (!p.isReasoningToggle && !p.isEffortParam) {
          _normalizeBaselineAdditional(p);
        }
      }
      // 镜像 initState：名称式供应商力度参数（无选项）不参与比较
      _removeNameOnlyProviderEffort(initialReasoning);
      final currentReasoning = _reasoningParams.map((p) => p.toMap()).toList();
      if (jsonEncode(initialReasoning.map((p) => p.toMap()).toList()) !=
          jsonEncode(currentReasoning)) {
        return true;
      }
      if (_enableTemperature ||
          _enableTopP ||
          _enableFrequencyPenalty ||
          _enablePresencePenalty ||
          _enableMaxTokens ||
          _enableSeed) {
        return true;
      }
      if (_maxTokensController.text.isNotEmpty) return true;
      if (_seedController.text.isNotEmpty) return true;
      if (_temperature != 0.7) return true;
      if (_topP != 1.0) return true;
      if (_frequencyPenalty != 0.0) return true;
      if (_presencePenalty != 0.0) return true;
      if (_overrideEndpointType) return true;
      return false;
    }
    // Editing: compare against original model
    if (_nameController.text != m.name) return true;
    if (_modelIdController.text != m.modelId) return true;
    // context 回退逻辑与 initState 一致（旧模型只有 maxTokens 没有
    // context 时，init 已把 maxTokens 填进输入框——这里只比较
    // context 会把"未修改"误判为"已修改"，每次返回都弹放弃确认）。
    final originalContext = (m.typeConfig['context'] as num?)?.toInt() ??
        (m.typeConfig['maxTokens'] as num?)?.toInt();
    if (_contextController.text != (originalContext?.toString() ?? '')) {
      return true;
    }
    // LLM params
    if (((m.typeConfig['temperature'] as num?)?.toDouble() ?? 0.7) !=
        _temperature) {
      return true;
    }
    if (((m.typeConfig['topP'] as num?)?.toDouble() ?? 1.0) != _topP) {
      return true;
    }
    if (((m.typeConfig['frequencyPenalty'] as num?)?.toDouble() ?? 0.0) !=
        _frequencyPenalty) {
      return true;
    }
    if (((m.typeConfig['presencePenalty'] as num?)?.toDouble() ?? 0.0) !=
        _presencePenalty) {
      return true;
    }
    if ((m.typeConfig['enableTemperature'] as bool? ?? false) !=
        _enableTemperature) {
      return true;
    }
    if ((m.typeConfig['enableTopP'] as bool? ?? false) != _enableTopP) {
      return true;
    }
    if ((m.typeConfig['enableFrequencyPenalty'] as bool? ?? false) !=
        _enableFrequencyPenalty) {
      return true;
    }
    if ((m.typeConfig['enablePresencePenalty'] as bool? ?? false) !=
        _enablePresencePenalty) {
      return true;
    }
    if ((m.typeConfig['enableMaxTokens'] as bool? ?? false) !=
        _enableMaxTokens) {
      return true;
    }
    if ((m.typeConfig['enableSeed'] as bool? ?? false) != _enableSeed) {
      return true;
    }
    if ((m.typeConfig['maxTokens']?.toString() ?? '') !=
        _maxTokensController.text) {
      return true;
    }
    if ((m.typeConfig['seed']?.toString() ?? '') != _seedController.text) {
      return true;
    }
    // 端点类型覆盖
    final mOverride = m.apiProtocolOverride ??
        (m.endpointType == null
            ? null
            : apiProtocolFromLegacyEndpointType(m.endpointType));
    if ((mOverride != null) != _overrideEndpointType) return true;
    if (_overrideEndpointType && _apiProtocol != mOverride) return true;
    // Custom params and reasoning params (simple check via serialization)
    // 用 jsonEncode 而非 toString 比较：List/Map 的 toString 不引用
    // 字符串，空选项 [''] 会与无选项 [] 混淆。
    // 基线 = 供应商+模型合并视图，应用与 initState 相同的升级与顺序
    // 规范化：打开即显示供应商参数不算改动，勾选/顺序变化才会触发。
    // 勾选块状态先同步到工作副本（块操作只改内存中的块列表/勾选集合，
    // 不同步则比较看不到任何变化）。
    _syncCustomParamOptionsFromBlocks();
    if (jsonEncode(_baselineCustomParams()) !=
        jsonEncode(_customParams.map((p) => p.toMap()).toList())) {
      return true;
    }
    // Reasoning params: 与「打开时的初始合并视图」比较——保存会全量写入
    // 工作副本，而打开时的工作副本 = merge(provider, model) 再应用力度
    // 遮蔽与默认勾选。两者相等说明用户未做任何修改（打开即显示供应商
    // 参数不算改动）。
    // 力度勾选块先同步到工作副本，勾选/排序变化才能被检测到。
    _syncEffortOptionsFromBlocks();
    _syncAdditionalOptionsFromBlocks();
    // 归一化前拷贝合并结果：merged 中未被子模型覆盖的供应商参数是
    // 共享实例，直接改 options 会把模型的勾选状态写进供应商配置。
    final initialReasoning = _applyEffortShadowing(
      mergeReasoningParams(
        widget.provider?.reasoningParams ?? [],
        m.reasoningParams,
      ),
      m.reasoningParams,
    ).map((p) => p.copy()).toList();
    // 应用初始勾选状态（默认不选语义）：基准的力度 options = 模型已
    // 保存的 options 按块顺序归一化（模型无力度参数时为空）——与
    // initState 的块勾选初始值一致。boolean 清空 options/order，json
    // 保留 options（与 sync 一致）。
    final initialEffort = initialReasoning.cast<ReasoningParam?>().firstWhere(
          (p) => p?.isEffortParam ?? false,
          orElse: () => null,
        );
    if (initialEffort != null) {
      _normalizeBaselineEffort(initialEffort, m.reasoningParams);
    }
    for (final p in initialReasoning) {
      if (!p.isReasoningToggle && !p.isEffortParam) {
        _normalizeBaselineAdditional(p);
      }
    }
    // 镜像 initState：名称式供应商力度参数（无选项）不参与比较
    _removeNameOnlyProviderEffort(initialReasoning);
    if (jsonEncode(initialReasoning.map((p) => p.toMap()).toList()) !=
        jsonEncode(_reasoningParams.map((p) => p.toMap()).toList())) {
      return true;
    }
    return false;
  }

  /// 与 initState 的「没有就不显示」一致：供应商的不可用名称式力度参数
  /// 且模型没有自己的力度参数时，把它从列表中移除。布尔力度参数没有
  /// options，但仍然可用，因此保留。基线比较必须镜像工作副本的同一
  /// 处理，否则打开未修改的页面也会弹「放弃修改」。
  void _removeNameOnlyProviderEffort(List<ReasoningParam> params) {
    final providerEffort = findEffortParam(
      widget.provider?.reasoningParams ?? [],
    );
    if (providerEffort == null || providerEffort.isUsable) return;
    final modelEffort = findEffortParam(widget.model?.reasoningParams ?? []);
    if (modelEffort != null) return;
    params.removeWhere((p) => p.isEffortParam);
  }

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

  /// 归一化力度参数基线（未修改比较用）：options = 已保存勾选值按块
  /// 顺序过滤，optionOrder = 块顺序——与 initState 的块列表同一算法，
  /// 保证「打开即未修改」。boolean 清空 options/order；json 保留
  /// options（值由大输入框维护）仅清空 order。
  void _normalizeBaselineEffort(
    ReasoningParam effort,
    List<ReasoningParam> modelParams,
  ) {
    if (effort.type == 'boolean') {
      effort.options = const [];
      effort.optionOrder = const [];
      return;
    }
    if (effort.type == 'json') {
      effort.optionOrder = const [];
      return;
    }
    final providerEffort = findEffortParam(
      widget.provider?.reasoningParams ?? [],
    );
    final savedEffort = findEffortParam(modelParams);
    final savedOptions = savedEffort?.options ?? const <String>[];
    final hasSavedSelection = savedEffort != null &&
        (savedOptions.isNotEmpty || savedEffort.optionOrder.isNotEmpty);
    effort.optionOrder = mergeOptionBlocks(
      providerOptions: providerEffort?.options ?? const [],
      savedOptions: savedOptions,
      savedOrder: savedEffort?.optionOrder ?? const [],
    );
    effort.options = hasSavedSelection
        ? selectedInBlockOrder(
            blocks: effort.optionOrder,
            savedOptions: savedOptions,
          )
        : effort.optionOrder
            .where(
              (value) =>
                  (providerEffort?.options ?? const <String>[]).contains(value),
            )
            .toList();
  }

  /// 归一化附加参数基线（string/number）：options = 已保存勾选值按块
  /// 顺序过滤，optionOrder = 块顺序（与 initState 同一算法，保证旧数据
  /// 保存顺序与供应商顺序不同时也不算未保存修改）。已保存值为空时
  /// 镜像 initState 的「默认全选供应商值」语义（否则空值参数打开即
  /// 误报未保存）。boolean 清空 options/order；json 保留 options 仅清空
  /// order。
  void _normalizeBaselineAdditional(ReasoningParam p) {
    if (p.type == 'boolean') {
      p.options = const [];
      p.optionOrder = const [];
      return;
    }
    if (p.type == 'json') {
      p.optionOrder = const [];
      return;
    }
    final providerParam = (widget.provider?.reasoningParams ?? const [])
        .cast<ReasoningParam?>()
        .firstWhere(
          (pp) => pp?.paramName.trim() == p.paramName.trim(),
          orElse: () => null,
        );
    final providerOptions = List<String>.of(providerParam?.options ?? const []);
    final savedOptions = List<String>.of(p.options);
    final hasSavedSelection =
        savedOptions.isNotEmpty || p.optionOrder.isNotEmpty;
    p.optionOrder = mergeOptionBlocks(
      providerOptions: providerOptions,
      savedOptions: savedOptions,
      savedOrder: p.optionOrder,
    );
    p.options = hasSavedSelection
        ? selectedInBlockOrder(
            blocks: p.optionOrder,
            savedOptions: savedOptions,
          )
        : p.optionOrder.where((v) => providerOptions.contains(v)).toList();
  }

  /// 自定义参数初始基线（未修改比较用）：供应商+模型合并视图，应用与
  /// initState 相同的升级与顺序规范化。供应商参数继承显示不算改动；
  /// 勾选/顺序变化才会触发「未保存」。
  bool _hasSavedCustomParamOptionSelection(CustomParam param) =>
      widget.model?.customParams.any(
        (saved) =>
            saved.paramName.trim() == param.paramName.trim() &&
            (saved.options.isNotEmpty || saved.optionOrder.isNotEmpty),
      ) ??
      false;

  List<Map<String, dynamic>> _baselineCustomParams() {
    final merged = mergeCustomParams(
      widget.provider?.customParams ?? [],
      widget.model?.customParams ?? [],
    ).map((p) => p.copy()).toList();
    final providerByName = {
      for (final p in widget.provider?.customParams ?? [])
        if (p.paramName.trim().isNotEmpty) p.paramName.trim(): p,
    };
    for (final p in merged) {
      if (p.type == 'string' || p.type == 'number') {
        if (p.options.isEmpty &&
            p.defaultValue.trim().isNotEmpty &&
            !_hasSavedCustomParamOptionSelection(p)) {
          p.options.add(p.defaultValue);
          p.defaultValue = '';
        }
        final providerOptions = List<String>.of(
          providerByName[p.paramName.trim()]?.options ?? const [],
        );
        final savedOptions = List<String>.of(p.options);
        p.optionOrder = mergeOptionBlocks(
          providerOptions: providerOptions,
          savedOptions: savedOptions,
          savedOrder: p.optionOrder,
        );
        // 未保存过勾选状态时镜像 initState 的「默认全选供应商值」语义。
        // 空 options + 非空 optionOrder 表示明确取消了全部勾选。
        p.options = savedOptions.isNotEmpty
            ? selectedInBlockOrder(
                blocks: p.optionOrder,
                savedOptions: savedOptions,
              )
            : _hasSavedCustomParamOptionSelection(p)
                ? const []
                : p.optionOrder
                    .where((v) => providerOptions.contains(v))
                    .toList();
      } else if (p.type == 'boolean') {
        p.options = const [];
        p.optionOrder = const [];
      } else {
        // json：options 为值本身，保留；无块顺序
        p.optionOrder = const [];
      }
    }
    return merged.map((p) => p.toMap()).toList();
  }

  @override
  void initState() {
    super.initState();
    final m = widget.model;
    _nameController = TextEditingController(text: m?.name ?? '');
    _modelIdController = TextEditingController(text: m?.modelId ?? '');
    if (widget.provider?.legacyFields['connectorType'] == 'bedrock') {
      _modelIdController.addListener(() => setState(() {}));
    }
    final context = (m?.typeConfig['context'] as num?)?.toInt() ??
        (m?.typeConfig['maxTokens'] as num?)?.toInt();
    _contextController = TextEditingController(
      text: context != null ? context.toString() : '',
    );

    // Initialize LLM-specific params from typeConfig with toggle support
    _temperature = (m?.typeConfig['temperature'] as num?)?.toDouble() ?? 0.7;
    _topP = (m?.typeConfig['topP'] as num?)?.toDouble() ?? 1.0;
    _frequencyPenalty =
        (m?.typeConfig['frequencyPenalty'] as num?)?.toDouble() ?? 0.0;
    _presencePenalty =
        (m?.typeConfig['presencePenalty'] as num?)?.toDouble() ?? 0.0;

    // Read enable flags from typeConfig, default to false for new models
    // (existing configs with saved flags use their saved values)
    _enableTemperature = m?.typeConfig['enableTemperature'] as bool? ?? false;
    _enableTopP = m?.typeConfig['enableTopP'] as bool? ?? false;
    _enableFrequencyPenalty =
        m?.typeConfig['enableFrequencyPenalty'] as bool? ?? false;
    _enablePresencePenalty =
        m?.typeConfig['enablePresencePenalty'] as bool? ?? false;
    _enableMaxTokens = m?.typeConfig['enableMaxTokens'] as bool? ?? false;
    _enableSeed = m?.typeConfig['enableSeed'] as bool? ?? false;

    final maxTokens = (m?.typeConfig['maxTokens'] as num?)?.toInt();
    _maxTokensController = TextEditingController(
      text: maxTokens != null ? maxTokens.toString() : '',
    );

    final seed = m?.typeConfig['seed'];
    _seedController = TextEditingController(
      text: seed != null ? seed.toString() : '',
    );

    // 端点类型覆盖（默认关 = 继承供应商）
    _overrideEndpointType =
        m?.apiProtocolOverride != null || m?.endpointType != null;
    _apiProtocol = m?.apiProtocolOverride ??
        widget.provider?.apiProtocol ??
        apiProtocolFromLegacyEndpointType(
          m?.endpointType ?? widget.provider?.endpointType,
        );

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
      if (p.type == 'string' || p.type == 'number') {
        if (p.options.isEmpty &&
            p.defaultValue.trim().isNotEmpty &&
            !_hasSavedCustomParamOptionSelection(p)) {
          p.options.add(p.defaultValue);
          p.defaultValue = '';
        }
      }
    }
    // 打开时工作副本成员快照（实例身份）：本会话新建的参数不在此集合，
    // 用于自定义参数的供应商继承判定（删除按钮显隐）。
    _initialCustomParams = {..._customParams};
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

    // 「没有就不显示」：供应商的力度参数不可用且模型也没有自己的
    // 力度参数时，模型页不显示它；boolean 力度参数没有 options 但可用。
    final providerEffort = findEffortParam(provider?.reasoningParams ?? []);
    final modelEffortParam = findEffortParam(m?.reasoningParams ?? []);
    if (modelEffortParam == null &&
        (providerEffort == null || !providerEffort.isUsable)) {
      _reasoningParams.removeWhere((p) => p.isEffortParam);
    }

    // 推理力度「勾选块」初始化：
    // - 块顺序：模型已保存的完整顺序（optionOrder）在前 + 供应商新增值
    //   追加；未保存过顺序时供应商顺序在前 + 模型独有值——勾选状态不改
    //   变显示顺序（修复「选中值自动前置」）；
    // - 勾选 = 模型已保存的 options；尚无已保存选择（options 和
    //   optionOrder 均为空）时默认选中供应商值，之后用户的显式取消状态
    //   会由非空 optionOrder 保留；
    // - 供应商来源判定用于删除按钮的显隐。
    _providerEffortValues = {...providerEffort?.options ?? []};
    final modelEffortValues = modelEffortParam?.options ?? [];
    _effortBlockValues = mergeOptionBlocks(
      providerOptions: providerEffort?.options ?? const [],
      savedOptions: modelEffortValues,
      savedOrder: modelEffortParam?.optionOrder ?? const [],
    );
    final hasSavedEffortSelection = modelEffortParam != null &&
        (modelEffortValues.isNotEmpty ||
            modelEffortParam.optionOrder.isNotEmpty);
    _effortSelectedValues = hasSavedEffortSelection
        ? modelEffortValues.toSet()
        : {...?providerEffort?.options};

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
  }

  @override
  void dispose() {
    _nameController.dispose();
    _modelIdController.dispose();
    _contextController.dispose();
    _maxTokensController.dispose();
    _seedController.dispose();
    for (final states in _reasoningHintStates.values) {
      states.dispose();
    }
    super.dispose();
  }

  WidgetStatesController _hintStatesForReasoning(
          ReasoningParam param, String field) =>
      _reasoningHintStates
          .putIfAbsent((param, field), WidgetStatesController.new);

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
