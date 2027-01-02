import 'package:uuid/uuid.dart';

import '../utils/credential_field_sanitizer.dart';
import '../services/api_protocol_config.dart';

// ============================================================================
// 参数类型枚举
// ============================================================================

class ParamType {
  final String value;
  final String label;

  const ParamType._(this.value, this.label);

  static const string = ParamType._('string', '字符串');
  static const number = ParamType._('number', '数字');
  static const boolean = ParamType._('boolean', '布尔');
  static const json = ParamType._('json', 'JSON');

  static const List<ParamType> values = [string, number, boolean, json];

  static ParamType fromValue(String? value) {
    return values.firstWhere((t) => t.value == value, orElse: () => string);
  }

  bool get needsQuotes => this == string;

  String get defaultValueHint {
    switch (this) {
      case ParamType.string:
        return '例如: cheerful';
      case ParamType.number:
        return '例如: 0.8';
      case ParamType.boolean:
        return '例如: true';
      case ParamType.json:
        return '例如: {"key": "value"}';
      default:
        return '';
    }
  }

  @override
  bool operator ==(Object other) => other is ParamType && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

// ============================================================================
// 自定义参数
// ============================================================================

class CustomParam {
  String paramName;
  String defaultValue;
  String type;

  /// Whether the model page intentionally overrides the provider's type and
  /// default value for a same-name parameter.
  bool typeDefaultOverridden;

  /// A cached display list must not mask later provider edits.
  bool inheritOptions;

  /// 选项值列表（与推理力度同款的胶囊块编辑）。
  /// 空时向后兼容：请求发送 [defaultValue]（旧数据）；非空时发送
  /// 第一个选项（排序决定默认值）。
  List<String> options;

  /// 模型页勾选块的完整显示顺序（含未勾选的候选值），供勾选块跨重启
  /// 保留拖动/添加顺序。未保存过顺序（旧数据/供应商参数）时为空，
  /// 由 [mergeOptionBlocks] 按「供应商顺序在前」回退。仅模型页写入；
  /// 供应商面板直接编辑 [options]，不产生该字段。
  List<String> optionOrder;
  final Map<String, dynamic> legacyFields;

  CustomParam({
    required this.paramName,
    this.defaultValue = '',
    this.type = 'string',
    this.typeDefaultOverridden = false,
    this.inheritOptions = false,
    List<String>? options,
    this.optionOrder = const [],
    Map<String, dynamic>? legacyFields,
  })  : options = options ?? [],
        legacyFields = Map<String, dynamic>.from(legacyFields ?? const {});

  ParamType get paramType => ParamType.fromValue(type);

  Map<String, dynamic> toMap() => {
        ...legacyFields,
        'paramName': paramName,
        'defaultValue': defaultValue,
        'type': type,
        if (inheritOptions) 'inheritOptions': true,
        if (typeDefaultOverridden) 'typeDefaultOverridden': true,
        if (options.isNotEmpty) 'options': options,
        if (optionOrder.isNotEmpty) 'optionOrder': optionOrder,
      };

  factory CustomParam.fromMap(Map<String, dynamic> map) => CustomParam(
        paramName: map['paramName'] as String? ?? '',
        defaultValue: map['defaultValue'] as String? ?? '',
        type: map['type'] as String? ?? 'string',
        inheritOptions: map['inheritOptions'] == true,
        typeDefaultOverridden: map['typeDefaultOverridden'] as bool? ?? false,
        options: (map['options'] as List?)?.cast<String>() ?? const [],
        optionOrder: (map['optionOrder'] as List?)?.cast<String>() ?? const [],
        legacyFields: _unknownFields(map, {
          'paramName',
          'defaultValue',
          'type',
          'inheritOptions',
          'options',
          'optionOrder',
        }),
      );

  CustomParam copy() => CustomParam(
        paramName: paramName,
        defaultValue: defaultValue,
        type: type,
        typeDefaultOverridden: typeDefaultOverridden,
        inheritOptions: inheritOptions,
        options: List.of(options),
        optionOrder: List<String>.from(optionOrder),
        legacyFields: Map<String, dynamic>.from(legacyFields),
      );
}

// ============================================================================
// 裁切预设
// ============================================================================

enum TrimDirection {
  head('head', '裁切开头'),
  tail('tail', '裁切结尾');

  final String value;
  final String label;
  const TrimDirection(this.value, this.label);

  static TrimDirection fromValue(String? value) {
    return TrimDirection.values.firstWhere(
      (d) => d.value == value,
      orElse: () => TrimDirection.head,
    );
  }
}

class TrimPreset {
  String id;
  String name;
  double durationSeconds;
  String direction;

  TrimPreset({
    String? id,
    required this.name,
    required this.durationSeconds,
    this.direction = 'head',
  }) : id = id ?? 'trim_${const Uuid().v4()}';

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'durationSeconds': durationSeconds,
        'direction': direction,
      };

  factory TrimPreset.fromMap(Map<String, dynamic> map) => TrimPreset(
        id: map['id'] as String?,
        name: map['name'] as String? ?? '',
        durationSeconds: (map['durationSeconds'] as num?)?.toDouble() ?? 0,
        direction: map['direction'] as String? ?? 'head',
      );

  TrimPreset copy() => TrimPreset(
        id: id,
        name: name,
        durationSeconds: durationSeconds,
        direction: direction,
      );
}

// ============================================================================
// 音色条目
// ============================================================================

class VoiceEntry {
  String name;
  String id;
  final Map<String, dynamic> legacyFields;

  VoiceEntry({
    required this.name,
    this.id = '',
    Map<String, dynamic>? legacyFields,
  }) : legacyFields = Map<String, dynamic>.from(legacyFields ?? const {});

  Map<String, dynamic> toMap() => {...legacyFields, 'name': name, 'id': id};

  factory VoiceEntry.fromMap(Map<String, dynamic> map) => VoiceEntry(
        name: map['name'] as String? ?? '',
        id: map['id'] as String? ?? '',
        legacyFields: _unknownFields(map, {'name', 'id'}),
      );

  VoiceEntry copy() => VoiceEntry(
        name: name,
        id: id,
        legacyFields: Map<String, dynamic>.from(legacyFields),
      );
}

// ============================================================================
// 推理参数
// ============================================================================

const String kDefaultReasoningToggleParamName = 'reasoning.enabled';

class ReasoningParam {
  String paramName;

  List<String> options;

  /// 勾选块的完整显示顺序（含未勾选的候选值），供模型页跨重启保留
  /// 拖动/添加顺序。未保存过顺序（旧数据/供应商参数）时为空，由
  /// [mergeOptionBlocks] 按「供应商顺序在前」回退。聊天侧不使用。
  List<String> optionOrder;

  bool enabled;

  bool isReasoningToggle;

  /// Only generated gates are local. A user-defined field with the same
  /// path remains a real wire parameter.
  final bool localGate;

  /// True if this param is the dedicated inference intensity/effort param
  /// (推理力度). Only one param in a model should have this set to true.
  bool isEffortParam;

  /// Whether the persisted data explicitly contained the `isEffortParam`
  /// key. Data saved before the flag existed (legacy) has it absent —
  /// in that era the effort param was identified by position (first
  /// non-toggle param). Used by [findEffortParam] to distinguish legacy
  /// data from modern data that deliberately has no effort param.
  /// Code-constructed params default to true (modern semantics).
  /// This is a derivation marker and is NOT serialized by [toMap].
  final bool hasExplicitEffortFlag;

  String? onValue;

  String? offValue;

  String type; // 'string', 'number', 'boolean', 'json'
  final Map<String, dynamic> legacyFields;

  ReasoningParam({
    required this.paramName,
    this.enabled = true,
    this.isReasoningToggle = false,
    this.localGate = false,
    this.isEffortParam = false,
    this.hasExplicitEffortFlag = true,
    this.onValue,
    this.offValue,
    List<String>? options,
    this.optionOrder = const [],
    this.type = 'string',
    Map<String, dynamic>? legacyFields,
  })  : options = options ?? [],
        legacyFields = Map<String, dynamic>.from(legacyFields ?? const {});

  Map<String, dynamic> toMap() => {
        ...legacyFields,
        'paramName': paramName,
        'options': options,
        'enabled': enabled,
        'isReasoningToggle': isReasoningToggle,
        if (localGate) 'localGate': true,
        'isEffortParam': isEffortParam,
        if (onValue != null) 'onValue': onValue,
        if (offValue != null) 'offValue': offValue,
        'type': type,
        if (optionOrder.isNotEmpty) 'optionOrder': optionOrder,
      };

  factory ReasoningParam.fromMap(Map<String, dynamic> map) {
    if (map.containsKey('defaultValue') && !map.containsKey('options')) {
      return ReasoningParam(
        paramName: map['paramName'] as String? ?? '',
        options: [],
        hasExplicitEffortFlag: map.containsKey('isEffortParam'),
        legacyFields: _unknownFields(map, {
          'paramName',
          'options',
          'enabled',
          'isReasoningToggle',
          'localGate',
          'isEffortParam',
          'onValue',
          'offValue',
          'type',
          'optionOrder',
        }),
      );
    }
    return ReasoningParam(
      paramName: map['paramName'] as String? ?? '',
      enabled: map['enabled'] as bool? ?? true,
      isReasoningToggle: map['isReasoningToggle'] as bool? ?? false,
      localGate: map['localGate'] == true,
      isEffortParam: map['isEffortParam'] as bool? ?? false,
      hasExplicitEffortFlag: map.containsKey('isEffortParam'),
      onValue: map['onValue'] as String?,
      offValue: map['offValue'] as String?,
      options:
          (map['options'] as List?)?.map((e) => e.toString()).toList() ?? [],
      optionOrder:
          (map['optionOrder'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      type: map['type'] as String? ?? 'string',
      legacyFields: _unknownFields(map, {
        'paramName',
        'options',
        'enabled',
        'isReasoningToggle',
        'localGate',
        'isEffortParam',
        'onValue',
        'offValue',
        'type',
        'optionOrder',
      }),
    );
  }

  ReasoningParam copy() => ReasoningParam(
        paramName: paramName,
        enabled: enabled,
        isReasoningToggle: isReasoningToggle,
        localGate: localGate,
        isEffortParam: isEffortParam,
        hasExplicitEffortFlag: hasExplicitEffortFlag,
        onValue: onValue,
        offValue: offValue,
        options: List<String>.from(options),
        optionOrder: List<String>.from(optionOrder),
        type: type,
        legacyFields: Map<String, dynamic>.from(legacyFields),
      );

  bool get isFilledToggle {
    // The built-in switch gates reasoning locally and has no wire field.
    if (localGate && paramName.trim() == kDefaultReasoningToggleParamName)
      return false;
    if (!isReasoningToggle) return false;
    final nameOk = paramName.trim().isNotEmpty;
    // boolean 类型开关无需开/关值：聊天面板提供开/关切换，
    // 请求构建按开启/关闭自动写入 'true'/'false'。
    if (type == 'boolean') return nameOk;
    return nameOk &&
        (onValue != null && onValue!.trim().isNotEmpty) &&
        (offValue != null && offValue!.trim().isNotEmpty);
  }

  /// 该参数在聊天面板中是否「可用」（可产生请求值）：
  /// - 开关参数：需填满 on/off 值（isFilledToggle）；
  /// - 布尔类型：无选项值但开关即值（'true'/'false'）；
  /// - 其他类型：需至少一个选项值。
  ///
  /// 仅声明参数名（无选项值、非布尔）的参数不可用：面板开关灰色关闭，
  /// 请求层也不得发送其残留值。面板、chip、请求层共用此判定，避免漂移。
  bool get isUsable =>
      (isReasoningToggle && isFilledToggle) ||
      options.isNotEmpty ||
      type == 'boolean';

  String? get validationError {
    if (isReasoningToggle) {
      final nameTrimmed = paramName.trim();
      final hasOnValue = onValue != null && onValue!.trim().isNotEmpty;
      final hasOffValue = offValue != null && offValue!.trim().isNotEmpty;

      if (nameTrimmed.isEmpty && !hasOnValue && !hasOffValue) return null;

      if (nameTrimmed.isEmpty) return '推理开关参数名不能为空';
      // boolean 类型开关只需参数名（开/关值由聊天面板提供）
      if (type != 'boolean') {
        if (!hasOnValue) return '推理开关开启值不能为空';
        if (!hasOffValue) return '推理开关关闭值不能为空';
      }

      return null;
    }
    if (paramName.trim().isEmpty) return '参数名不能为空';
    for (int j = 0; j < options.length; j++) {
      if (options[j].trim().isEmpty) {
        return '选项值不能为空';
      }
    }
    return null;
  }
}

/// Convenience settings shown when creating an LLM provider. Existing
/// provider configurations retain their explicitly saved reasoning options.
List<ReasoningParam> defaultLlmProviderReasoningParams() => [
      ReasoningParam(
        paramName: 'reasoning_effort',
        isEffortParam: true,
        enabled: false,
        options: const ['low', 'medium', 'high', 'xhigh', 'max'],
      ),
    ];

/// Finds the reasoning effort param (推理力度) in [params].
///
/// Resolution order:
/// 1. The param explicitly marked `isEffortParam == true`.
/// 2. Legacy data only (no param carries an explicit `isEffortParam` key,
///    i.e. data saved before the flag existed): the first non-toggle param
///    with a non-empty name and non-empty options — the pre-flag "effort =
///    first non-toggle" semantics. Modern data that deliberately has no
///    effort param is never misclassified (returns null instead).
ReasoningParam? findEffortParam(List<ReasoningParam> params) {
  final explicit = params.cast<ReasoningParam?>().firstWhere(
        (p) => p?.isEffortParam ?? false,
        orElse: () => null,
      );
  if (explicit != null) return explicit;
  final anyExplicitFlag = params.any((p) => p.hasExplicitEffortFlag);
  if (anyExplicitFlag) return null;
  return params.cast<ReasoningParam?>().firstWhere(
        (p) =>
            p != null &&
            !p.isReasoningToggle &&
            p.paramName.trim().isNotEmpty &&
            p.options.isNotEmpty,
        orElse: () => null,
      );
}

/// 合并供应商级与模型级推理参数，供聊天界面展示与模型配置页继承视图使用。
///
/// 规则（与请求构建 [ChatService._buildExtraParams] 的同名覆盖语义一致）：
/// - 模型参数优先：与供应商参数同名时，模型参数覆盖（替换）供应商参数；
/// - 未被覆盖的供应商参数追加在模型参数之后；
/// - 参数名为空的条目不参与合并（视为未配置）。
///
/// 返回新列表，模型参数在前——这样 UI 中 [findEffortParam] 与推理开关
/// 的查找以模型配置为准，模型未配置时回落到供应商参数。
List<ReasoningParam> mergeReasoningParams(
  List<ReasoningParam> providerParams,
  List<ReasoningParam> modelParams,
) {
  final providerByName = <String, ReasoningParam>{};
  for (final p in providerParams) {
    final name = p.paramName.trim();
    if (name.isEmpty) continue;
    providerByName[name] = p;
  }
  final result = <ReasoningParam>[];
  for (final p in modelParams) {
    result.add(p);
    providerByName.remove(p.paramName.trim());
  }
  result.addAll(providerByName.values);
  return result;
}

/// 合并供应商级与模型级自定义参数，供模型配置页继承视图使用。
///
/// 同名参数默认使用供应商的类型和默认值；模型页明确编辑过这两项时，
/// 保留模型覆盖。同时保留模型保存的选项选择与顺序；未被覆盖的供应商
/// 参数追加在模型参数之后；参数名为空的条目不参与合并。
List<CustomParam> mergeCustomParams(
  List<CustomParam> providerParams,
  List<CustomParam> modelParams,
) {
  final providerByName = <String, CustomParam>{};
  for (final p in providerParams) {
    final name = p.paramName.trim();
    if (name.isEmpty) continue;
    providerByName[name] = p;
  }
  final result = <CustomParam>[];
  for (final p in modelParams) {
    final provider = providerByName.remove(p.paramName.trim());
    if (provider == null) {
      result.add(p);
    } else {
      result.add(
        CustomParam(
          paramName: p.paramName,
          type: p.typeDefaultOverridden ? p.type : provider.type,
          defaultValue:
              p.typeDefaultOverridden ? p.defaultValue : provider.defaultValue,
          typeDefaultOverridden: p.typeDefaultOverridden,
          inheritOptions: p.inheritOptions,
          options: List.of(p.inheritOptions ? provider.options : p.options),
          optionOrder:
              List.of(p.inheritOptions ? provider.optionOrder : p.optionOrder),
        ),
      );
    }
  }
  result.addAll(providerByName.values);
  return result;
}

/// 勾选块的显示顺序（模型页与未保存比较的单一事实来源）。
///
/// - 模型已保存过完整顺序（[savedOrder] = optionOrder，用户拖动/添加
///   过的块）时：该顺序在前，供应商新增的值追加在后——拖动结果跨重启
///   保留；
/// - 未保存过顺序时：供应商顺序在前，模型独有值（已保存的选项）追加
///   在后——**勾选状态不改变显示顺序**（修复「选中值自动前置」：旧逻辑
///   把已保存的勾选值排在最前，重开后选中块跳到队首）。
List<String> mergeOptionBlocks({
  required List<String> providerOptions,
  required List<String> savedOptions,
  List<String> savedOrder = const [],
}) {
  final base = savedOrder.isNotEmpty ? savedOrder : providerOptions;
  return [
    ...base,
    ...savedOptions.where((v) => !base.contains(v)),
    ...providerOptions.where(
      (v) => !base.contains(v) && !savedOptions.contains(v),
    ),
  ];
}

/// 把已保存的勾选值按块顺序归一化（保存与「打开即未修改」比较共用）。
List<String> selectedInBlockOrder({
  required List<String> blocks,
  required List<String> savedOptions,
}) =>
    blocks.where((v) => savedOptions.contains(v)).toList();

/// Ensures the effort param of [params] matches the effort toggle state in
/// [values]:
/// - toggle ON: writes the first option when none was selected yet;
/// - toggle OFF: removes any leftover effort value (so the request stops
///   sending it and the chip shows "推理").
/// Returns [values] unchanged when nothing needs writing (so callers can
/// skip the provider update).
/// 运行时开关以「已选值是否存在」为准（与附加参数一致），不检查配置的
/// enabled 标记——该标记只是新建参数的默认状态。
Map<String, String> ensureEffortValue(
  List<ReasoningParam> params,
  Map<String, String> values, {
  required bool effortEnabled,
}) {
  final effort = findEffortParam(params);
  if (effort == null) return values;
  // 仅参数名（无选项值、非布尔）的力度参数不可用：残留的已选值一并
  // 清除，与聊天面板的灰色关闭状态保持一致（否则请求仍会发送旧值）。
  if (effort.options.isEmpty && effort.type != 'boolean') {
    if (values.containsKey(effort.paramName)) {
      return Map<String, String>.from(values)..remove(effort.paramName);
    }
    return values;
  }
  if (effortEnabled) {
    if (effort.options.isNotEmpty &&
        !effort.options.contains(values[effort.paramName])) {
      return {...values, effort.paramName: effort.options.first};
    }
    return values;
  }
  if (values.containsKey(effort.paramName)) {
    return Map<String, String>.from(values)..remove(effort.paramName);
  }
  return values;
}

// ============================================================================
// 模型配置
// ============================================================================

class ModelConfig {
  /// Local identity, independent of display names and remote API model IDs.
  final String id;
  String name;
  String modelId;
  List<VoiceEntry> voices;
  double volumeMin;
  double volumeMax;
  double speedMin;
  double speedMax;
  bool hasVolume;
  bool hasSpeed;
  List<CustomParam> customParams;
  List<ReasoningParam> reasoningParams;
  int maxWordsPerRequest;
  bool supportStream;
  bool supportInstruction;
  Map<String, dynamic> typeConfig;
  String? selectedTrimPresetId;

  /// Legacy endpoint selector. New protocol selection lives in
  /// [apiProtocolOverride]; null means inherit the supplier default.
  /// v3 原位演进：旧数据缺省 null = 继承，无需迁移步骤。
  String? endpointType;

  /// Explicit upstream API protocol override; null inherits the supplier.
  String? apiProtocolOverride;
  final Map<String, dynamic> legacyFields;

  ModelConfig({
    String? id,
    required this.name,
    required this.modelId,
    List<VoiceEntry>? voices,
    this.volumeMin = 0.1,
    this.volumeMax = 2.0,
    this.speedMin = 0.5,
    this.speedMax = 2.0,
    this.hasVolume = false,
    this.hasSpeed = false,
    List<CustomParam>? customParams,
    List<ReasoningParam>? reasoningParams,
    this.maxWordsPerRequest = 0,
    this.supportStream = false,
    this.supportInstruction = false,
    this.typeConfig = const {},
    this.selectedTrimPresetId,
    this.endpointType,
    this.apiProtocolOverride,
    Map<String, dynamic>? legacyFields,
  })  : id = id ?? 'model_${const Uuid().v4()}',
        voices = voices ?? [],
        customParams = customParams ?? [],
        reasoningParams = reasoningParams ?? [],
        legacyFields = Map<String, dynamic>.from(legacyFields ?? const {});

  Map<String, dynamic> toMap() => {
        ...legacyFields,
        'id': id,
        'name': name,
        'modelId': modelId,
        'voices': voices.map((v) => v.toMap()).toList(),
        'volumeMin': volumeMin,
        'volumeMax': volumeMax,
        'speedMin': speedMin,
        'speedMax': speedMax,
        'hasVolume': hasVolume,
        'hasSpeed': hasSpeed,
        'customParams': customParams.map((p) => p.toMap()).toList(),
        'reasoningParams': reasoningParams.map((p) => p.toMap()).toList(),
        'maxWordsPerRequest': maxWordsPerRequest,
        'supportStream': supportStream,
        'supportInstruction': supportInstruction,
        'typeConfig': typeConfig,
        'selectedTrimPresetId': selectedTrimPresetId,
        if (endpointType != null) 'endpointType': endpointType,
        if (apiProtocolOverride != null)
          'apiProtocolOverride': apiProtocolOverride,
      };

  factory ModelConfig.fromMap(Map<String, dynamic> map) => ModelConfig(
        id: map['id'] as String?,
        name: map['name'] as String? ?? '',
        modelId: map['modelId'] as String? ?? '',
        voices: (map['voices'] as List?)
                ?.map(
                  (e) =>
                      VoiceEntry.fromMap(Map<String, dynamic>.from(e as Map)),
                )
                .toList() ??
            [],
        volumeMin: (map['volumeMin'] as num?)?.toDouble() ?? 0.1,
        volumeMax: (map['volumeMax'] as num?)?.toDouble() ?? 2.0,
        speedMin: (map['speedMin'] as num?)?.toDouble() ?? 0.5,
        speedMax: (map['speedMax'] as num?)?.toDouble() ?? 2.0,
        hasVolume: map['hasVolume'] as bool? ?? false,
        hasSpeed: map['hasSpeed'] as bool? ?? false,
        customParams: (map['customParams'] as List?)
                ?.map(
                  (e) =>
                      CustomParam.fromMap(Map<String, dynamic>.from(e as Map)),
                )
                .toList() ??
            [],
        reasoningParams: (map['reasoningParams'] as List?)
                ?.map(
                  (e) => ReasoningParam.fromMap(
                      Map<String, dynamic>.from(e as Map)),
                )
                .toList() ??
            [],
        maxWordsPerRequest: (map['maxWordsPerRequest'] as num?)?.toInt() ?? 0,
        supportStream: map['supportStream'] as bool? ?? false,
        supportInstruction: map['supportInstruction'] == true,
        typeConfig: Map<String, dynamic>.from(map['typeConfig'] as Map? ?? {}),
        selectedTrimPresetId: map['selectedTrimPresetId'] as String?,
        endpointType: map['endpointType'] as String?,
        apiProtocolOverride: map['apiProtocolOverride'] as String? ??
            (map['endpointType'] is String
                ? apiProtocolFromLegacyEndpointType(
                    map['endpointType'] as String)
                : null),
        legacyFields: _unknownFields(map, {
          'id',
          'name',
          'modelId',
          'voices',
          'volumeMin',
          'volumeMax',
          'speedMin',
          'speedMax',
          'hasVolume',
          'hasSpeed',
          'customParams',
          'reasoningParams',
          'maxWordsPerRequest',
          'supportStream',
          'supportInstruction',
          'typeConfig',
          'selectedTrimPresetId',
          'endpointType',
          'apiProtocolOverride',
        }),
      );

  ModelConfig copy() => ModelConfig(
        id: id,
        name: name,
        modelId: modelId,
        voices: voices.map((v) => v.copy()).toList(),
        volumeMin: volumeMin,
        volumeMax: volumeMax,
        speedMin: speedMin,
        speedMax: speedMax,
        hasVolume: hasVolume,
        hasSpeed: hasSpeed,
        customParams: customParams.map((p) => p.copy()).toList(),
        reasoningParams: reasoningParams.map((p) => p.copy()).toList(),
        maxWordsPerRequest: maxWordsPerRequest,
        supportStream: supportStream,
        supportInstruction: supportInstruction,
        selectedTrimPresetId: selectedTrimPresetId,
        typeConfig: Map<String, dynamic>.from(typeConfig),
        endpointType: endpointType,
        apiProtocolOverride: apiProtocolOverride,
        legacyFields: Map<String, dynamic>.from(legacyFields),
      );
}

// ============================================================================
// 供应商配置项
// ============================================================================

class ProviderConfigItem {
  /// Local identity, independent of display names and remote API model IDs.
  final String id;
  String providerName;
  String? groupId;
  String host;
  String key;
  bool enabled;
  String? credentialRef;
  List<ModelConfig> models;
  Map<String, dynamic> typeConfig;
  List<CustomParam> customParams;
  List<ReasoningParam> reasoningParams;
  final Map<String, dynamic> legacyFields;

  /// Legacy endpoint selector retained for v0.5/v0.6 configuration reads.
  String endpointType;

  /// Supplier default upstream API protocol. Null uses its declared default.
  String? apiProtocol;

  ProviderConfigItem({
    String? id,
    this.providerName = '',
    this.groupId,
    this.host = '',
    this.key = '',
    this.enabled = true,
    this.credentialRef,
    List<ModelConfig>? models,
    this.typeConfig = const {},
    List<CustomParam>? customParams,
    List<ReasoningParam>? reasoningParams,
    this.endpointType = 'openai',
    this.apiProtocol,
    Map<String, dynamic>? legacyFields,
  })  : id = id ?? 'config_${const Uuid().v4()}',
        models = models ?? [],
        customParams = customParams ?? [],
        reasoningParams = reasoningParams ?? [],
        legacyFields = Map<String, dynamic>.from(legacyFields ?? const {});

  Map<String, dynamic> toMap({
    bool includeKey = false,
    bool redactCredentialFields = true,
  }) {
    final serialized = <String, dynamic>{
      ..._legacyFieldsForPersistence(
        redactCredentialFields: redactCredentialFields,
      ),
      'id': id,
      'providerName': providerName,
      if (groupId != null) 'groupId': groupId,
      'host': host,
      'enabled': enabled,
      if (credentialRef != null) 'credentialRef': credentialRef,
      'models': models.map((m) => m.toMap()).toList(),
      'typeConfig': typeConfig,
      'customParams': customParams.map((p) => p.toMap()).toList(),
      'reasoningParams': reasoningParams.map((p) => p.toMap()).toList(),
      'endpointType': endpointType,
      if (apiProtocol != null) 'apiProtocol': apiProtocol,
    };
    final sanitized = redactCredentialFields
        ? Map<String, dynamic>.from(sanitizeCredentialFields(serialized) as Map)
        : serialized;
    if (includeKey && credentialRef == null) sanitized['key'] = key;
    return sanitized;
  }

  Map<String, dynamic> _legacyFieldsForPersistence({
    required bool redactCredentialFields,
  }) {
    if (!redactCredentialFields) return legacyFields;
    return Map<String, dynamic>.from(
      sanitizeCredentialFields(legacyFields) as Map,
    );
  }

  /// Transient serialization used only as migration input. Callers must never
  /// persist or export this map directly; it contains the in-memory key so a
  /// rotated value can be copied to secure storage before preferences change.
  Map<String, dynamic> toCredentialMigrationMap({
    bool preserveUnknownCredentialFields = false,
  }) =>
      {
        ..._legacyFieldsForCredentialMigration(
          preserveUnknownCredentialFields: preserveUnknownCredentialFields,
        ),
        'id': id,
        'providerName': providerName,
        if (groupId != null) 'groupId': groupId,
        'host': host,
        'enabled': enabled,
        if (credentialRef == null) 'key': key,
        if (credentialRef != null) 'credentialRef': credentialRef,
        'models': models.map((m) => m.toMap()).toList(),
        'typeConfig': typeConfig,
        'customParams': customParams.map((p) => p.toMap()).toList(),
        'reasoningParams': reasoningParams.map((p) => p.toMap()).toList(),
        'endpointType': endpointType,
        if (apiProtocol != null) 'apiProtocol': apiProtocol,
      };

  Map<String, dynamic> _legacyFieldsForCredentialMigration({
    required bool preserveUnknownCredentialFields,
  }) {
    if (preserveUnknownCredentialFields) return legacyFields;
    return Map<String, dynamic>.fromEntries(
      legacyFields.entries.where(
        (entry) => entry.key == 'key' || !isCredentialFieldName(entry.key),
      ),
    );
  }

  factory ProviderConfigItem.fromMap(Map<String, dynamic> map) =>
      ProviderConfigItem(
        id: map['id'] as String?,
        providerName: map['providerName'] as String? ?? '',
        groupId: map['groupId'] is String ? map['groupId'] as String : null,
        host: map['host'] as String? ?? '',
        enabled: map['enabled'] as bool? ?? true,
        key: map['key'] as String? ?? '',
        credentialRef: map['credentialRef'] is String
            ? map['credentialRef'] as String
            : null,
        models: (map['models'] as List?)
                ?.map(
                  (e) =>
                      ModelConfig.fromMap(Map<String, dynamic>.from(e as Map)),
                )
                .toList() ??
            [],
        typeConfig: Map<String, dynamic>.from(map['typeConfig'] as Map? ?? {}),
        customParams: (map['customParams'] as List?)
                ?.map(
                  (e) =>
                      CustomParam.fromMap(Map<String, dynamic>.from(e as Map)),
                )
                .toList() ??
            [],
        reasoningParams: (map['reasoningParams'] as List?)
                ?.map(
                  (e) => ReasoningParam.fromMap(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList() ??
            [],
        endpointType: map['endpointType'] as String? ?? 'openai',
        apiProtocol: map['apiProtocol'] as String? ??
            apiProtocolFromLegacyEndpointType(map['endpointType'] as String?),
        legacyFields: _unknownFields(map, {
          'id',
          'providerName',
          'groupId',
          'host',
          'enabled',
          'key',
          'credentialRef',
          'models',
          'typeConfig',
          'customParams',
          'reasoningParams',
          'endpointType',
          'apiProtocol',
        }),
      );

  ProviderConfigItem copy() => ProviderConfigItem(
        id: id,
        providerName: providerName,
        groupId: groupId,
        host: host,
        enabled: enabled,
        key: key,
        credentialRef: credentialRef,
        models: models.map((m) => m.copy()).toList(),
        typeConfig: Map<String, dynamic>.from(typeConfig),
        customParams: customParams.map((p) => p.copy()).toList(),
        reasoningParams: reasoningParams.map((p) => p.copy()).toList(),
        endpointType: endpointType,
        apiProtocol: apiProtocol,
        legacyFields: Map<String, dynamic>.from(legacyFields),
      );
}

// ============================================================================
// 供应商条目
// ============================================================================

class ProviderEntry {
  final String id;
  String type;
  String name;
  List<ProviderConfigItem> configs;

  /// 条目启用总开关。目前仅 MCP 条目使用（MCP 列表页的"MCP总开关"）：
  /// 关闭后 MCP 服务器工具和内置搜索工具不再提供给助手与对话。
  /// 其它类型条目不使用该字段，缺省为 true 保持原有行为。
  final bool enabled;
  final Map<String, dynamic> legacyFields;

  ProviderEntry({
    String? id,
    this.type = 'tts',
    required this.name,
    List<ProviderConfigItem>? configs,
    this.enabled = true,
    Map<String, dynamic>? legacyFields,
  })  : id = id ?? 'provider_${const Uuid().v4()}',
        configs = configs ?? [],
        legacyFields = Map<String, dynamic>.from(legacyFields ?? const {});

  Map<String, dynamic> toMap() => {
        ..._legacyFieldsForPersistence(),
        'id': id,
        'type': type,
        'name': name,
        'configs': configs
            .map(
              (c) => c.toMap(
                includeKey: type != 'llm' && c.credentialRef == null,
                redactCredentialFields: type == 'llm',
              ),
            )
            .toList(),
        'enabled': enabled,
      };

  Map<String, dynamic> _legacyFieldsForPersistence() {
    if (type != 'llm') return legacyFields;
    final fields = Map<String, dynamic>.fromEntries(
      legacyFields.entries.where((entry) => !isCredentialFieldName(entry.key)),
    );
    return Map<String, dynamic>.from(sanitizeCredentialFields(fields) as Map);
  }

  Map<String, dynamic> _legacyFieldsForCredentialMigration() {
    if (type != 'llm') return legacyFields;
    return Map<String, dynamic>.fromEntries(
      legacyFields.entries.where(
        (entry) => entry.key == 'key' || !isCredentialFieldName(entry.key),
      ),
    );
  }

  /// Transient serializer for the migration boundary; never use for exports.
  Map<String, dynamic> toCredentialMigrationMap() => {
        ..._legacyFieldsForCredentialMigration(),
        'id': id,
        'type': type,
        'name': name,
        'configs': configs
            .map(
              (config) => config.toCredentialMigrationMap(
                preserveUnknownCredentialFields: type != 'llm',
              ),
            )
            .toList(),
        'enabled': enabled,
      };

  factory ProviderEntry.fromMap(Map<String, dynamic> map) {
    if (map.containsKey('configs')) {
      return ProviderEntry(
        id: map['id'] as String,
        type: map['type'] as String? ?? 'tts',
        name: map['name'] as String? ?? '',
        configs: (map['configs'] as List?)
                ?.map(
                  (e) => ProviderConfigItem.fromMap(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList() ??
            [],
        // 旧数据缺省为启用（v3 原位演进，无需迁移步骤）。
        enabled: map['enabled'] as bool? ?? true,
        legacyFields: _unknownFields(map, {
          'id',
          'type',
          'name',
          'configs',
          'enabled',
        }),
      );
    }
    final config = ProviderConfigItem(
      providerName: map['providerName'] as String? ?? '',
      host: map['host'] as String? ?? '',
      key: map['key'] as String? ?? '',
      credentialRef: map['credentialRef'] is String
          ? map['credentialRef'] as String
          : null,
      models: (map['models'] as List?)
              ?.map(
                (e) => ModelConfig.fromMap(Map<String, dynamic>.from(e as Map)),
              )
              .toList() ??
          [],
      typeConfig: Map<String, dynamic>.from(map['typeConfig'] as Map? ?? {}),
      customParams: (map['customParams'] as List?)
              ?.map(
                (e) => CustomParam.fromMap(Map<String, dynamic>.from(e as Map)),
              )
              .toList() ??
          [],
      reasoningParams: (map['reasoningParams'] as List?)
              ?.map(
                (e) =>
                    ReasoningParam.fromMap(Map<String, dynamic>.from(e as Map)),
              )
              .toList() ??
          [],
      endpointType: map['endpointType'] as String? ?? 'openai',
      legacyFields: _unknownFields(map, {
        'id',
        'type',
        'name',
        'providerName',
        'host',
        'key',
        'credentialRef',
        'models',
        'typeConfig',
        'customParams',
        'reasoningParams',
        'endpointType',
        'enabled',
      }),
    );
    return ProviderEntry(
      id: map['id'] as String,
      type: map['type'] as String? ?? 'tts',
      name: map['name'] as String? ?? '',
      configs: config.providerName.isEmpty &&
              config.host.isEmpty &&
              config.key.isEmpty
          ? []
          : [config],
      enabled: map['enabled'] as bool? ?? true,
      legacyFields: _unknownFields(map, {
        'id',
        'type',
        'name',
        'providerName',
        'host',
        'key',
        'credentialRef',
        'models',
        'enabled',
        'typeConfig',
        'customParams',
        'reasoningParams',
        'endpointType',
      }),
    );
  }
}

Map<String, dynamic> _unknownFields(
  Map<String, dynamic> map,
  Set<String> knownFields,
) =>
    {
      for (final entry in map.entries)
        if (!knownFields.contains(entry.key)) entry.key: entry.value,
    };
