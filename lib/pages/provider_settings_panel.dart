import 'dart:convert';
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../widgets/island_feedback.dart';

import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';

import '../models/ocr_batch_execution.dart';
import '../models/llm_param_overrides.dart';
import '../providers/provider_config.dart';
import '../services/asr_service.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/drag_sort_area.dart';
import 'llm_model_config_shared.dart';
import 'model_config_shared.dart';

import '../widgets/constrained_text.dart';
import '../widgets/provider_surfaces/provider_surfaces.dart';
import 'llm_param_settings_widgets.dart';

part 'provider_settings_panel_custom_params.dart';
part 'provider_settings_panel_reasoning.dart';
part 'provider_settings_panel_save.dart';
part 'provider_settings_panel_tab_basic.dart';
part 'provider_settings_panel_tab_asr.dart';

/// Validate a value as JSON when the param type is 'json'.
///
/// Returns an error string if invalid, or null if valid / not applicable.
/// Exported for testing.
String? validateJsonValue(String type, String value) {
  if (type == 'json' && value.trim().isNotEmpty) {
    try {
      jsonDecode(value.trim());
    } catch (e) {
      // 用与 jsonDecode 相同的（去首尾空白）源文本计算行列。
      return formatJsonError(value.trim(), e);
    }
  }
  return null;
}

Widget _buildAsrSelectedDropdownText(
  BuildContext context,
  String label, {
  TextStyle? style,
}) {
  return Align(
    alignment: AlignmentDirectional.centerStart,
    child: ConstrainedText(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style ?? Theme.of(context).textTheme.bodyMedium,
    ),
  );
}

Widget _buildProviderInputLabel(String label) =>
    ConstrainedText(label, maxLines: 1, overflow: TextOverflow.ellipsis);

Widget _buildResponsiveSettingsRow(
  BuildContext context, {
  required String label,
  required Widget Function(bool isExpanded) controlBuilder,
  double minimumControlWidth = 160,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  final labelStyle = TextStyle(
    fontWeight: FontWeight.w600,
    fontSize: 14,
    color: colorScheme.onSurface,
  );
  final labelWidget = Text(label, style: labelStyle);

  return LayoutBuilder(
    builder: (context, constraints) {
      final labelPainter = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      const rowGap = 16.0;
      final useDesktopRow = MediaQuery.sizeOf(context).width >= 800;
      final fitsSideBySide =
          useDesktopRow &&
          constraints.hasBoundedWidth &&
          constraints.maxWidth >=
              labelPainter.width + rowGap + minimumControlWidth;
      if (!fitsSideBySide) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            labelWidget,
            const SizedBox(height: 8),
            SizedBox(width: constraints.maxWidth, child: controlBuilder(true)),
          ],
        );
      }

      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          labelWidget,
          const SizedBox(width: rowGap),
          Flexible(child: controlBuilder(constraints.maxWidth < 1100)),
        ],
      );
    },
  );
}

/// Shows a full-screen dialog to edit provider basic info and parameters.
/// Pattern follows [showAssistantFullEditDialog] from assistant_selection_page.dart.
Future<ProviderConfigItem?> showProviderSettingsPanel({
  required BuildContext context,
  required ProviderConfigItem config,
  required String providerType,
  Future<({String accountName, String host})?> Function()? onReuseCredential,
  int reusableAccountCount = 0,
}) {
  return showDialog<ProviderConfigItem>(
    context: context,
    builder: (ctx) => _ProviderSettingsPanel(
      config: config.copy(),
      providerType: providerType,
      onReuseCredential: onReuseCredential,
      reusableAccountCount: reusableAccountCount,
    ),
  );
}

Future<ProviderConfigItem?> showProviderAdvancedSettingsPanel({
  required BuildContext context,
  required ProviderConfigItem config,
  required String providerType,
}) => showDialog<ProviderConfigItem>(
  context: context,
  builder: (ctx) => _ProviderSettingsPanel(
    config: config.copy(),
    providerType: providerType,
    advancedOnly: true,
  ),
);

class _ProviderSettingsPanel extends StatefulWidget {
  final ProviderConfigItem config;
  final String providerType;
  final Future<({String accountName, String host})?> Function()?
  onReuseCredential;
  final int reusableAccountCount;
  final bool advancedOnly;

  const _ProviderSettingsPanel({
    required this.config,
    required this.providerType,
    this.onReuseCredential,
    this.reusableAccountCount = 0,
    this.advancedOnly = false,
  });

  @override
  State<_ProviderSettingsPanel> createState() => _ProviderSettingsPanelState();
}

class _ProviderSettingsPanelState extends State<_ProviderSettingsPanel>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _nameController;
  late final TextEditingController _hostController;
  late final TextEditingController _keyController;
  String? _reusedAccountName;
  bool _replaceSavedCredential = false;
  bool _obscureKey = true;
  late String _endpointType;

  // Provider-level params (same structure as model params)
  late double _temperature;
  late double _topP;
  late double _frequencyPenalty;
  late double _presencePenalty;
  late bool _enableTemperature;
  late bool _enableTopP;
  late bool _enableFrequencyPenalty;
  late bool _enablePresencePenalty;
  late bool _enableMaxTokens;
  late bool _enableSeed;
  final Set<String> _editedLlmParamFields = {};
  late final Map<String, LlmParamOverride> _initialLlmParamOverrides;
  late final Map<String, dynamic> _initialLlmValues;
  late final Map<String, bool> _initialLlmEnabled;
  late final TextEditingController _maxTokensController;
  late final TextEditingController _seedController;
  final _maxTokensHintStates = MaterialStatesController();
  final _seedHintStates = MaterialStatesController();
  final Map<
    ReasoningParam,
    (MaterialStatesController, MaterialStatesController)
  >
  _reasoningValueHintStates = {};
  final Map<ReasoningParam, MaterialStatesController> _reasoningNameHintStates =
      {};
  final Map<ReasoningParam, MaterialStatesController> _reasoningJsonHintStates =
      {};
  late List<CustomParam> _customParams;
  late Set<String> _initialCustomParamNames;
  final Map<CustomParam, bool> _customParamEnabled = {};
  final Set<CustomParam> _editedCustomParamEnabled = {};
  late List<ReasoningParam> _reasoningParams;
  late final Map<ReasoningParam, ReasoningParam>
      _initialReasoningParamSnapshots;
  final Map<ReasoningParam, Set<String>> _reasoningVisibleOptions = {};
  final Map<ReasoningParam, List<String>> _reasoningOptionOrder = {};

  final Map<int, String?> _jsonErrors = {};

  // ASR upload settings
  AudioUploadMethod _uploadMethod = AudioUploadMethod.multipart;
  double _maxFileSizeMb = 25.0;
  String? _maxFileSizeError;
  late final TextEditingController _maxFileSizeController;
  late final TextEditingController _ocrRequestSizeBudgetController;
  late final TextEditingController _ocrImageMaxDimensionController;
  late final TextEditingController _ocrImageQualityController;
  String _ocrImageProcessingMode = 'automatic';

  // ASR preprocessing & chunking
  String _preprocessing = 'none'; // 'none' | 'resampleMono'
  String _chunking =
      'silence'; // 'none' | 'silence' | 'fixedDuration' | 'fixedSize'
  String _compression = 'auto'; // auto | none | adpcm | flac
  String _fallbackMethod = 'all'; // 'none' | 'specific' | 'generic' | 'all'

  bool get _isLlmType => widget.providerType == 'llm';
  bool get _isAsrType => widget.providerType == 'asr';
  bool get _isOcrType => widget.providerType == 'ocr';
  bool get _isMediaProvider =>
      const {'ocr', 'asr', 'tts'}.contains(widget.providerType);

  void _showMaxFileSizeError() {
    setState(() {
      _maxFileSizeError = AppLocalizations.of(context)!
          .providerMaxUploadSizePositive;
    });
  }

  @override
  void initState() {
    super.initState();
    final c = widget.config;
    _nameController = TextEditingController(text: c.providerName);
    _hostController = TextEditingController(text: c.host);
    _keyController = TextEditingController(text: c.key);
    _endpointType = c.endpointType;

    _initialLlmParamOverrides = readLlmParamOverrides(c.typeConfig);
    dynamic setting(String key, String field, String legacyKey) =>
        _initialLlmParamOverrides[key]?[field] ?? c.typeConfig[legacyKey];
    _temperature =
        (setting('temperature', 'value', 'temperature') as num?)?.toDouble() ??
            0.7;
    _topP = (setting('top_p', 'value', 'topP') as num?)?.toDouble() ?? 1.0;
    _frequencyPenalty =
        (setting('frequency_penalty', 'value', 'frequencyPenalty') as num?)
                ?.toDouble() ??
            0.0;
    _presencePenalty =
        (setting('presence_penalty', 'value', 'presencePenalty') as num?)
                ?.toDouble() ??
            0.0;

    _enableTemperature =
        setting('temperature', 'enabled', 'enableTemperature') as bool? ??
            false;
    _enableTopP = setting('top_p', 'enabled', 'enableTopP') as bool? ?? false;
    _enableFrequencyPenalty =
        setting('frequency_penalty', 'enabled', 'enableFrequencyPenalty')
                as bool? ??
            false;
    _enablePresencePenalty =
        setting('presence_penalty', 'enabled', 'enablePresencePenalty')
                as bool? ??
            false;
    _enableMaxTokens =
        setting('max_tokens', 'enabled', 'enableMaxTokens') as bool? ?? false;
    _enableSeed = setting('seed', 'enabled', 'enableSeed') as bool? ?? false;

    final maxTokens =
        (setting('max_tokens', 'value', 'maxTokens') as num?)?.toInt() ?? 65536;
    _maxTokensController = TextEditingController(text: maxTokens.toString());
    final seed = setting('seed', 'value', 'seed');
    _seedController = TextEditingController(
      text: seed != null ? seed.toString() : '',
    );
    _initialLlmValues = {
      'temperature': _temperature,
      'top_p': _topP,
      'max_tokens': maxTokens,
      'frequency_penalty': _frequencyPenalty,
      'presence_penalty': _presencePenalty,
      'seed': _seedController.text,
    };
    _initialLlmEnabled = {
      'temperature': _enableTemperature,
      'top_p': _enableTopP,
      'max_tokens': _enableMaxTokens,
      'frequency_penalty': _enableFrequencyPenalty,
      'presence_penalty': _enablePresencePenalty,
      'seed': _enableSeed,
    };

    _customParams = c.customParams.map((p) => p.copy()).toList();
    _initialCustomParamNames = c.customParams.map((p) => p.paramName).toSet();
    for (final param in _customParams) {
      _customParamEnabled[param] =
          _initialLlmParamOverrides[param.paramName]?['enabled'] as bool? ??
              true;
    }
    // 旧数据升级：string/number 类型且仅有 defaultValue（无 options）时，
    // 把 defaultValue 作为第一个选项并清空 defaultValue（options 为权威）。
    // json 用默认值输入框、boolean 无参数值，均不参与。
    for (final p in _customParams) {
      if (p.type == 'string' || p.type == 'number') {
        if (p.options.isEmpty && p.defaultValue.trim().isNotEmpty) {
          p.options.add(p.defaultValue);
          p.defaultValue = '';
        }
      }
    }
    _reasoningParams = c.reasoningParams.map((p) => p.copy()).toList();
    if (_isLlmType) {
      final defaults = defaultLlmReasoningParams();
      if (!_reasoningParams.any((p) => p.isReasoningToggle)) {
        _reasoningParams.insert(0, defaults.first);
      }
      if (!_reasoningParams.any((p) => p.isEffortParam)) {
        final toggleIndex = _reasoningParams.indexWhere(
          (p) => p.isReasoningToggle,
        );
        _reasoningParams.insert(
          toggleIndex < 0 ? 0 : toggleIndex + 1,
          defaults.last,
        );
      }
      final effort = _reasoningParams.firstWhere((p) => p.isEffortParam);
      const standardValues = ['low', 'medium', 'high', 'xhigh', 'max'];
      final oldOrder = effort.optionOrder.isNotEmpty
          ? List<String>.of(effort.optionOrder)
          : List<String>.of(effort.options);
      final wasVisible = effort.options.toSet();
      effort.optionOrder = [
        ...oldOrder,
        ...standardValues.where((value) => !oldOrder.contains(value)),
      ];
      effort.options = effort.optionOrder
          .where((v) => wasVisible.contains(v) || !oldOrder.contains(v))
          .toList();
    }
    for (final param in _reasoningParams) {
      final order = param.optionOrder.isNotEmpty
          ? List<String>.from(param.optionOrder)
          : List<String>.from(param.options);
      _reasoningOptionOrder[param] = order;
      _reasoningVisibleOptions[param] = param.options.toSet();
    }
    _initialReasoningParamSnapshots = {
      for (final param in _reasoningParams) param: param.copy(),
    };
    final ocrRequestBudget = c.typeConfig['requestSizeBudgetBytes'];
    final imageMode = c.typeConfig['ocrImageProcessingMode'];
    _ocrImageProcessingMode =
        const {'original', 'standard', 'custom'}.contains(imageMode)
            ? imageMode as String
            : 'automatic';
    _ocrImageMaxDimensionController = TextEditingController(
      text: c.typeConfig['ocrImageMaxDimension']?.toString() ?? '2048',
    );
    _ocrImageQualityController = TextEditingController(
      text: c.typeConfig['ocrImageQuality']?.toString() ?? '90',
    );
    _ocrRequestSizeBudgetController = TextEditingController(
      text: _isOcrType && ocrRequestBudget is num
          ? (ocrRequestBudget / (1024 * 1024)).toString().replaceFirst(
              RegExp(r'\.0$'),
              '',
            )
          : '',
    );
    // Initialize JSON validation for existing params
    for (int i = 0; i < _customParams.length; i++) {
      _validateJsonField(i, _customParams[i]);
    }

    // ASR upload settings
    if (_isAsrType) {
      final uploadMethodStr = c.typeConfig['uploadMethod'] as String?;
      if (uploadMethodStr != null) {
        _uploadMethod = AudioUploadMethod.values.firstWhere(
          (m) => m.name == uploadMethodStr,
          orElse: () => AudioUploadMethod.multipart,
        );
      }
      _maxFileSizeMb =
          (c.typeConfig['maxFileSizeMb'] as num?)?.toDouble() ?? 25.0;
      _maxFileSizeController = TextEditingController(
        text: _maxFileSizeMb.toString(),
      );
      final savedPreprocessing =
          c.typeConfig['preprocessing'] as String? ?? 'none';
      _preprocessing = savedPreprocessing == 'resampleMono'
          ? savedPreprocessing
          : 'none';
      final savedChunking = c.typeConfig['chunking'] as String? ?? 'silence';
      _chunking =
          const {
            'none',
            'silence',
            'fixedDuration',
            'fixedSize',
          }.contains(savedChunking)
          ? savedChunking
          : 'silence';
      // Only codecs with valid standalone output are supported
      // ('opus'/'mp3' encoders are experimental and produce undecodable
      // output — legacy saved values are normalized to 'none').
      final savedCompression = c.typeConfig['compression'] as String? ?? 'auto';
      _compression = (savedCompression == 'auto' ||
              savedCompression == 'adpcm' ||
              savedCompression == 'flac')
          ? savedCompression
          : 'none';
      final savedFallbackMethod =
          c.typeConfig['fallbackMethod'] as String? ?? 'all';
      _fallbackMethod =
          const {
            'none',
            'specific',
            'generic',
            'all',
          }.contains(savedFallbackMethod)
          ? savedFallbackMethod
          : 'all';
    } else {
      _maxFileSizeController = TextEditingController(text: '25.0');
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _hostController.dispose();
    _keyController.dispose();
    _maxTokensController.dispose();
    _seedController.dispose();
    _maxFileSizeController.dispose();
    _ocrRequestSizeBudgetController.dispose();
    _ocrImageMaxDimensionController.dispose();
    _ocrImageQualityController.dispose();
    _maxTokensHintStates.dispose();
    _seedHintStates.dispose();
    for (final states in _reasoningValueHintStates.values) {
      states.$1.dispose();
      states.$2.dispose();
    }
    for (final states in _reasoningNameHintStates.values) {
      states.dispose();
    }
    for (final states in _reasoningJsonHintStates.values) {
      states.dispose();
    }
    super.dispose();
  }

  MaterialStatesController _reasoningNameHintState(ReasoningParam param) =>
      _reasoningNameHintStates.putIfAbsent(
        param,
        () => MaterialStatesController(),
      );

  MaterialStatesController _reasoningJsonHintState(ReasoningParam param) =>
      _reasoningJsonHintStates.putIfAbsent(
        param,
        () => MaterialStatesController(),
      );

  void _disposeReasoningHintStates(ReasoningParam param) {
    final valueStates = _reasoningValueHintStates.remove(param);
    valueStates?.$1.dispose();
    valueStates?.$2.dispose();
    _reasoningNameHintStates.remove(param)?.dispose();
    _reasoningJsonHintStates.remove(param)?.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final title = widget.advancedOnly
        ? AppLocalizations.of(context)!.mediaProviderAdvancedSettings
        : widget.config.providerName.isNotEmpty
        ? widget.config.providerName
        : AppLocalizations.of(context)!.providerSettingsTitle;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: SizedBox(
        width: double.maxFinite,
        child: DefaultTabController(
          length: widget.advancedOnly ? 1 : 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              if (!widget.advancedOnly)
                TabBar(
                  labelPadding: EdgeInsets.symmetric(
                    horizontal: MediaQuery.sizeOf(context).width < 800 ? 8 : 24,
                  ),
                  tabs: [
                    Tab(
                      child: ConstrainedText(
                        AppLocalizations.of(context)!.providerBasicInfoTab,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Tab(
                      child: ConstrainedText(
                        AppLocalizations.of(context)!
                            .providerParameterSettingsTab,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              Expanded(
                child: widget.advancedOnly
                    ? _buildParameterSettingsTab(cs)
                    : TabBarView(
                        children: [
                          _buildBasicInfoTab(cs),
                          _buildParameterSettingsTab(cs),
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: ConstrainedText(
                        AppLocalizations.of(context)!.batchDlgCancel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (_validate()) {
                          Navigator.pop(context, _buildConfig());
                        }
                      },
                      child: ConstrainedText(
                        AppLocalizations.of(context)!.mermaidSaveButton,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
