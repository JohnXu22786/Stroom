import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';

import '../models/ocr_batch_execution.dart';
import '../providers/provider_config.dart';
import '../services/asr_service.dart';
import '../widgets/code_editor_field.dart';
import '../widgets/drag_sort_area.dart';
import 'llm_model_config_shared.dart';
import 'model_config_shared.dart';

import '../widgets/constrained_text.dart';
import '../widgets/provider_surfaces/provider_surfaces.dart';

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
  late List<ReasoningParam> _reasoningParams;

  final Map<int, String?> _jsonErrors = {};

  // ASR upload settings
  AudioUploadMethod _uploadMethod = AudioUploadMethod.multipart;
  double _maxFileSizeMb = 25.0;
  String? _maxFileSizeError;
  late final TextEditingController _maxFileSizeController;
  late final TextEditingController _ocrRequestSizeBudgetController;

  // ASR preprocessing & chunking
  String _preprocessing = 'none'; // 'none' | 'resampleMono'
  String _chunking =
      'silence'; // 'none' | 'silence' | 'fixedDuration' | 'fixedSize'
  String _compression = 'flac'; // 'none' | 'adpcm' | 'flac'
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

    _temperature = (c.typeConfig['temperature'] as num?)?.toDouble() ?? 0.7;
    _topP = (c.typeConfig['topP'] as num?)?.toDouble() ?? 1.0;
    _frequencyPenalty =
        (c.typeConfig['frequencyPenalty'] as num?)?.toDouble() ?? 0.0;
    _presencePenalty =
        (c.typeConfig['presencePenalty'] as num?)?.toDouble() ?? 0.0;

    _enableTemperature = c.typeConfig['enableTemperature'] as bool? ?? false;
    _enableTopP = c.typeConfig['enableTopP'] as bool? ?? false;
    _enableFrequencyPenalty =
        c.typeConfig['enableFrequencyPenalty'] as bool? ?? false;
    _enablePresencePenalty =
        c.typeConfig['enablePresencePenalty'] as bool? ?? false;
    _enableMaxTokens = c.typeConfig['enableMaxTokens'] as bool? ?? false;
    _enableSeed = c.typeConfig['enableSeed'] as bool? ?? false;

    final maxTokens = (c.typeConfig['maxTokens'] as num?)?.toInt();
    _maxTokensController = TextEditingController(
      text: maxTokens != null ? maxTokens.toString() : '',
    );
    final seed = c.typeConfig['seed'];
    _seedController = TextEditingController(
      text: seed != null ? seed.toString() : '',
    );

    _customParams = c.customParams.map((p) => p.copy()).toList();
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
    final ocrRequestBudget = c.typeConfig['requestSizeBudgetBytes'];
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
      final savedCompression = c.typeConfig['compression'] as String? ?? 'flac';
      _compression = (savedCompression == 'adpcm' || savedCompression == 'flac')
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

  MaterialStatesController _reasoningHintStates(
    ReasoningParam param, {
    required bool onValue,
  }) {
    final states = _reasoningValueHintStates.putIfAbsent(
      param,
      () => (MaterialStatesController(), MaterialStatesController()),
    );
    return onValue ? states.$1 : states.$2;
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
