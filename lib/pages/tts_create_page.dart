import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/directory_mode.dart';
import '../services/task_references.dart';

import 'package:stroom/widgets/stroom_menu_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/gestures.dart';

import '../l10n/app_localizations.dart';
import '../providers/tts_state_provider.dart';
import '../providers/provider_config.dart';
import '../providers/tts_config.dart';
import '../providers/task_provider.dart';
import '../utils/file_manifest.dart';
import '../widgets/folder_picker_dialog.dart';
import 'provider_config_page.dart';
import 'tts_create_shared.dart';

import '../widgets/constrained_text.dart';
import '../widgets/save_to_folder_selector.dart';

/// TTS创建页面 - 用于文本转语音转换
///
/// 布局与 OCR / 音频转写（ASR）页面保持一致：
/// 顶部模型选择器、中间滚动输入/配置区、底部保存位置选择器 + 生成按钮。
class TTSCreatePage extends ConsumerStatefulWidget {
  final String? initialText;
  final bool isOverwrite;
  final String? originalTitle;
  final String? replaceRecordId;
  final String? replaceVersion;
  final String? initialFolder;
  final SynthesisTask? retryTask;

  const TTSCreatePage({
    super.key,
    this.initialText,
    this.isOverwrite = false,
    this.originalTitle,
    this.replaceRecordId,
    this.replaceVersion,
    this.initialFolder,
    this.retryTask,
  });

  @override
  ConsumerState<TTSCreatePage> createState() => _TTSCreatePageState();
}

class _TTSCreatePageState extends ConsumerState<TTSCreatePage> {
  final _textController = TextEditingController();
  final _titleController = TextEditingController();
  final _titleHintStates = MaterialStatesController();
  final _focusNode = FocusNode();

  // 当前选中的模型配置
  ModelConfig? _modelConfig;

  // 当前选中的模型索引（null 表示未选择）
  int? _selectedModelIndex;

  // TTS 条目 ID（用于导航到配置页面）
  String? _ttsEntryId;

  // 当前 TTS 供应商下所有可用的模型列表（含所属供应商名称）
  List<ModelOption> _availableModels = [];

  // instruction 参数控制器
  final _instructionController = TextEditingController();

  // 自定义参数值覆盖
  final Map<String, TextEditingController> _customParamControllers = {};
  final Map<String, MaterialStatesController> _customParamHintStates = {};

  // 当前选中音色、语速、音量
  String _selectedVoice = '';
  double _speed = 1.0;
  double _volume = 1.0;

  // 上次 _refreshModels 消费过的 provider 状态实例。provider 状态不可变，
  // 任何变化（新增音色、编辑模型、配置重排）都会产生新实例——旧实现只
  // 比较模型 ID 列表，同 ID 下新增音色/改语速范围会被当作"无变化"跳过，
  // 页面保留不含新音色的旧模型快照，音色下拉框不出现。
  ProviderEntriesState? _lastEntriesState;

  // 当前模型的最大字数限制（0 表示未设置）
  int _maxWordsLimit = 0;

  // 覆盖生成时是否使用原标题
  bool _useOriginalTitle = true;

  /// 表单校验错误（显示在底部错误横幅中，样式与 OCR/ASR 页面一致）
  String? _errorMessage;
  bool _isSubmitting = false;

  /// "请输入要转换的文本" 错误横幅是否正在显示。用标志位而不是
  /// 字符串比较，避免文案改动后自动收起逻辑静默失效。
  bool _textErrorShown = false;

  /// 生成的音频保存到的文件夹路径（空字符串表示根目录）
  String _saveFolder = '';
  String? _replaceRecordId;
  String _overwriteFolder = '';
  StreamSubscription<Object>? _folderChanges;
  StreamSubscription<Object>? _submissionFolderChanges;

  String get _requestedOutputFormat {
    final configured = ref.read(synthesisConfigProvider).format;
    final responseFormat =
        _customParamControllers['response_format']?.text.trim();
    final format = _customParamControllers['format']?.text.trim();
    return responseFormat?.isNotEmpty == true
        ? responseFormat!
        : format?.isNotEmpty == true
            ? format!
            : configured;
  }

  bool get _hasOverwriteIntent =>
      widget.isOverwrite ||
      widget.replaceRecordId != null ||
      widget.retryTask?.replaceRecordId != null;

  bool get _keepsOriginalOverwriteTarget {
    final replaceRecordId = _replaceRecordId;
    if (replaceRecordId == null) return false;
    final originalTitle = widget.originalTitle ?? widget.retryTask?.title;
    final extension = replaceRecordId.split('/').last.split('.').last;
    return (originalTitle == null ||
            _titleController.text.trim() == originalTitle) &&
        _saveFolder == _overwriteFolder &&
        _requestedOutputFormat.toLowerCase() == extension.toLowerCase();
  }

  bool get _isActualOverwrite =>
      _hasOverwriteIntent && _keepsOriginalOverwriteTarget;

  /// 重试任务预设的模型 ID。provider 异步加载完成前，_refreshModels
  /// 可能先以空条目集运行 —— 保留该 ID 以便加载完成后仍能匹配到
  /// 重试任务的模型（否则会静默回退到第一个模型）。
  String? _retryModelId;

  /// Stable identities keep duplicate remote model IDs distinct across providers.
  String? _retryProviderConfigId;
  String? _retryModelConfigId;

  /// 重试任务预设的 instruction 文本。_refreshModels 会在模型列表
  /// 刷新时清空输入框，需在首次刷新后重新恢复。
  String? _retryInstruction;

  @override
  void initState() {
    super.initState();
    _initTaskData(); // 先处理 retryTask 再处理单独的 initialText/originalTitle（后者优先级更高）
    final entriesState = ref.read(providerEntriesProvider);
    if (entriesState.isLoaded) {
      _refreshModels(entriesState, rebuild: false);
    }
    ref.listenManual(providerEntriesProvider, (previous, next) {
      if (next.isLoaded) _refreshModels(next);
    });
    if (widget.initialText != null && widget.initialText!.isNotEmpty) {
      _textController.text = widget.initialText!;
    }
    if (widget.originalTitle != null &&
        widget.originalTitle!.isNotEmpty &&
        _useOriginalTitle) {
      _titleController.text = widget.originalTitle!;
    }
    // 覆盖生成时沿用原音频所在的文件夹（重试任务在 _initTaskData 中恢复）
    if (widget.initialFolder != null && widget.initialFolder!.isNotEmpty) {
      _saveFolder = widget.initialFolder!;
    }
    _replaceRecordId =
        widget.replaceRecordId ?? widget.retryTask?.replaceRecordId;
    _overwriteFolder = widget.initialFolder ?? widget.retryTask?.folder ?? '';

    _folderChanges = DirectoryMode.changes.listen((event) {
      if (!mounted) return;
      final change = TaskReferences(event.root, event.from, event.to);
      final folder = change.relative('tts_audio', _saveFolder) ?? '';
      final replaceRecordId = change.relative('tts_audio', _replaceRecordId);
      final overwriteFolder =
          change.relative('tts_audio', _overwriteFolder) ?? '';
      if (folder != _saveFolder ||
          replaceRecordId != _replaceRecordId ||
          overwriteFolder != _overwriteFolder) {
        setState(() {
          _saveFolder = folder;
          _replaceRecordId = replaceRecordId;
          _overwriteFolder = overwriteFolder;
        });
      }
    });

    _textController.addListener(_onTextChanged);
    _titleController.addListener(_onTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(ttsStateProvider.notifier).clearError();
      }
    });
  }

  void _initTaskData() {
    final task = widget.retryTask;
    if (task == null) return;
    _textController.text = task.text;
    if (task.title.isNotEmpty) {
      _titleController.text = task.title;
    }
    // 预设 modelConfig 和 customParams，等 _refreshModels 加载后自动匹配选中
    _modelConfig = task.modelConfig;
    _retryModelId = task.modelConfig.modelId;
    _retryProviderConfigId = task.providerConfig.id;
    _retryModelConfigId = task.modelConfig.id;
    // 语速/音量限制随模型变化，越界值会导致 Slider 断言失败
    _clampSpeedVolume(task.modelConfig);
    for (final p in task.modelConfig.customParams) {
      final override = task.customParams?[p.paramName];
      _customParamControllers[p.paramName] = TextEditingController(
        text: override ?? p.defaultValue,
      );
    }
    // 重试时沿用原任务选择的保存文件夹
    if (task.folder.isNotEmpty) {
      _saveFolder = task.folder;
    }
    // 恢复 instruction（生成时保存在 customParams['instructions'] 中）
    final instruction = task.customParams?['instructions'];
    if (instruction != null && instruction.trim().isNotEmpty) {
      _instructionController.text = instruction;
      _retryInstruction = instruction;
    }
  }

  void _onTextChanged() {
    // 触发 UI 刷新字数统计；文本已非空时收起"请输入要转换的文本"横幅
    if (_textErrorShown && _textController.text.trim().isNotEmpty) {
      _textErrorShown = false;
      _errorMessage = null;
    }
    setState(() {});
  }

  /// 根据最新的 providerEntriesState 刷新可用模型列表
  void _refreshModels(
    ProviderEntriesState entriesState, {
    bool rebuild = true,
  }) {
    if (identical(entriesState, _lastEntriesState)) return;
    _lastEntriesState = entriesState;

    final ttsEntry =
        entriesState.entries.where((e) => e.name == 'TTS供应商').firstOrNull;

    // 未找到 TTS 条目时不做任何事（UI 会显示未配置提示）。
    // 重试预设的 _modelConfig 保留，避免 provider 异步加载期间（条目
    // 暂时为空）丢失重试任务的模型选择。
    if (ttsEntry == null) {
      void clearModels() {
        _ttsEntryId = null;
        _availableModels = [];
        if (_retryModelId == null) {
          _modelConfig = null;
          _selectedModelIndex = null;
        }
      }

      if (rebuild) {
        setState(clearModels);
      } else {
        clearModels();
      }
      return;
    }

    // 聚合所有配置项中的模型
    final allModels = <ModelOption>[];
    for (final configItem in ttsEntry.configs) {
      if (configItem.models.isEmpty) continue;
      for (final model in configItem.models) {
        allModels.add(ModelOption(model, configItem));
      }
    }

    void updateModels() {
      _ttsEntryId = ttsEntry.id;
      if (allModels.isEmpty) {
        // 模型列表变空 → 清空当前选择。重试预设期间保留自定义参数
        // 控制器（其中保存着重试任务的参数覆盖值），等模型恢复后沿用
        _modelConfig = null;
        _selectedModelIndex = null;
        _availableModels = [];
        if (_retryModelId == null) {
          _disposeCustomParamControllers();
        }
      } else {
        // 如果之前选的模型在列表中，保留选择
        final previousOption = _selectedModelIndex != null &&
                _selectedModelIndex! < _availableModels.length
            ? _availableModels[_selectedModelIndex!]
            : null;
        final previousProviderConfigId =
            previousOption?.providerConfig.id ?? _retryProviderConfigId;
        final previousModelConfigId =
            previousOption?.config.id ?? _retryModelConfigId;
        final prevSelectedModelId = _modelConfig?.modelId;
        final prevModelId = _modelConfig?.modelId ?? _retryModelId;
        var matchedIndex = -1;
        if (previousProviderConfigId != null && previousModelConfigId != null) {
          matchedIndex = allModels.indexWhere(
            (o) =>
                o.providerConfig.id == previousProviderConfigId &&
                o.config.id == previousModelConfigId,
          );
        }
        if (matchedIndex == -1 &&
            previousProviderConfigId != null &&
            prevModelId != null) {
          matchedIndex = allModels.indexWhere(
            (o) =>
                o.providerConfig.id == previousProviderConfigId &&
                o.config.modelId == prevModelId,
          );
        }
        if (matchedIndex == -1 && previousModelConfigId != null) {
          matchedIndex = allModels.indexWhere(
            (o) => o.config.id == previousModelConfigId,
          );
        }
        if (matchedIndex == -1 && prevModelId != null) {
          matchedIndex = allModels.indexWhere(
            (o) => o.config.modelId == prevModelId,
          );
        }
        if (matchedIndex == -1) {
          // 自动选中第一个模型（与 OCR/ASR 页面行为一致）
          _applyModelSelection(allModels.first, 0);
        } else {
          final matched = allModels[matchedIndex];
          _selectedModelIndex = matchedIndex;
          _maxWordsLimit = matched.config.maxWordsPerRequest;
          // 始终采用 provider 的最新模型对象（含新增音色/更新的语速音量
          // 范围）——旧实现优先保留 _modelConfig 快照，同 ID 下新增的音色
          // 不生效。重试预设的自定义参数控制器已在 _initTaskData 建立，
          // 此处不重建，保留重试任务的参数覆盖值。
          final mc = matched.config;
          if (mc.voices.isNotEmpty) {
            // 仅在原选中音色已不存在时重置为第一个音色：无谓的 provider
            // 变更（如其它供应商配置编辑）不应丢掉用户已选的音色。
            final voiceStillExists = mc.voices.any(
              (v) => v.id == _selectedVoice,
            );
            if (!voiceStillExists) {
              _selectedVoice = mc.voices.first.id;
            }
          }
          _modelConfig = mc;
          // 以 Slider 实际渲染所用实例（mc）为基准限制语速/音量
          _clampSpeedVolume(mc);
        }
        final retryInstruction = _retryInstruction;
        _retryModelId = null;
        _retryProviderConfigId = null;
        _retryModelConfigId = null;
        // 首次成功同步后不再保留重试指令：文本要么未经过清空（保留在
        // 输入框中），要么已在下方分支恢复 —— 避免后续模型列表变化时
        // 重新注入原始指令覆盖用户后续输入
        _retryInstruction = null;
        _availableModels = allModels;
        // 清理多余的 controller（释放被移除的）
        final keptKeys =
            _modelConfig?.customParams.map((p) => p.paramName).toSet() ?? {};
        final removed = _customParamControllers.keys.where(
          (k) => !keptKeys.contains(k),
        );
        for (final k in removed) {
          _customParamControllers.remove(k)?.dispose();
          _customParamHintStates.remove(k)?.dispose();
        }
        // 仅在选中模型确实发生变化时清空 instruction（重试恢复的除外）
        if (_modelConfig?.modelId != prevSelectedModelId ||
            _availableModels
                    .elementAtOrNull(_selectedModelIndex ?? -1)
                    ?.providerConfig
                    .id !=
                previousProviderConfigId ||
            _modelConfig?.id != previousModelConfigId) {
          _instructionController.clear();
          if (retryInstruction != null) {
            _instructionController.text = retryInstruction;
          }
        }
      }
    }

    if (rebuild) {
      setState(updateModels);
    } else {
      updateModels();
    }
  }

  /// 跳转到 TTS 供应商配置页
  void _navigateToProviderConfig() {
    if (_ttsEntryId != null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProviderConfigPage(entryId: _ttsEntryId!),
        ),
      );
    } else {
      Navigator.pushNamed(context, '/settings');
    }
  }

  @override
  void dispose() {
    _folderChanges?.cancel();
    _submissionFolderChanges?.cancel();
    _textController.removeListener(_onTextChanged);
    _titleController.removeListener(_onTextChanged);
    _textController.dispose();
    _titleController.dispose();
    _titleHintStates.dispose();
    _focusNode.dispose();
    _instructionController.dispose();
    for (final c in _customParamControllers.values) {
      c.dispose();
    }
    for (final states in _customParamHintStates.values) {
      states.dispose();
    }
    super.dispose();
  }

  bool _isTTSConfigured() {
    return _modelConfig != null;
  }

  Future<void> _generateSpeech() async {
    if (_isSubmitting) return;

    if (!_isTTSConfigured() ||
        _availableModels.isEmpty ||
        _selectedModelIndex == null ||
        _selectedModelIndex! >= _availableModels.length) {
      setState(() {
        _errorMessage = AppLocalizations.of(context)!.ttsNeedsProvider;
        _textErrorShown = false;
      });
      return;
    }

    final text = _textController.text.trim();
    if (text.isEmpty) {
      setState(() {
        _errorMessage = AppLocalizations.of(context)!.ttsFillTextError;
        _textErrorShown = true;
      });
      return;
    }

    _focusNode.unfocus();

    final modelOption = _availableModels[_selectedModelIndex!];
    final selectedVoice = _selectedVoice;
    final speed = _speed;
    final volume = _volume;
    final trimPresetId = modelOption.config.selectedTrimPresetId;
    final customTrimPresets =
        trimPresetId == null ? null : ref.read(customTrimPresetsProvider);
    final customParams = <String, String>{};
    for (final entry in _customParamControllers.entries) {
      customParams[entry.key] = entry.value.text;
    }
    final instruction = _instructionController.text.trim();
    if (instruction.isNotEmpty) {
      customParams['instructions'] = instruction;
    }
    final title = _titleController.text.trim();
    final submittedOutputFormat = _requestedOutputFormat.toLowerCase();
    final submittedFolderAtClick = _saveFolder;
    final submittedReplaceRecordIdAtClick = _replaceRecordId;
    final originalTitle = widget.originalTitle ?? widget.retryTask?.title;
    final originalExtension = submittedReplaceRecordIdAtClick
        ?.split('/')
        .last
        .split('.')
        .last
        .toLowerCase();
    final submittedOverwrite = _hasOverwriteIntent &&
        submittedReplaceRecordIdAtClick != null &&
        (originalTitle == null || title == originalTitle) &&
        submittedFolderAtClick == _overwriteFolder &&
        submittedOutputFormat == originalExtension;
    final submittedReplaceVersion =
        widget.replaceVersion ?? widget.retryTask?.replaceVersion;
    var submittedFolder = submittedFolderAtClick;
    var submittedReplaceRecordId = submittedReplaceRecordIdAtClick;
    // Keep the click-time destination isolated from edits made while the
    // settings save or output queue is pending. Directory moves still remap
    // that captured destination, and deletion clears the captured target.
    _submissionFolderChanges = DirectoryMode.changes.listen((event) {
      final change = TaskReferences(event.root, event.from, event.to);
      submittedFolder = change.relative('tts_audio', submittedFolder) ?? '';
      submittedReplaceRecordId =
          change.relative('tts_audio', submittedReplaceRecordId);
    });

    // 保存当前配置
    final synthNotifier = ref.read(synthesisConfigProvider.notifier);
    setState(() {
      _isSubmitting = true;
    });
    try {
      await Future.wait([
        if (modelOption.config.voices.isNotEmpty)
          synthNotifier.updateVoice(selectedVoice),
        synthNotifier.updateSpeed(speed),
        synthNotifier.updateVolume(volume),
      ]);
    } catch (error) {
      await _submissionFolderChanges?.cancel();
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = error.toString();
      });
      return;
    }
    if (!mounted) {
      await _submissionFolderChanges?.cancel();
      return;
    }

    // 查找裁切预设
    Map<String, dynamic>? trimPreset;
    if (trimPresetId != null) {
      trimPreset = getTrimPresetById(trimPresetId, customTrimPresets!);
    }

    // 添加到任务列表，在后台执行合成
    bool register() {
      if (!mounted) return false;
      if (submittedOverwrite && submittedReplaceRecordId == null) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = AppLocalizations.of(context)!
              .taskFlowUiSelectedFilesUnavailable(1);
        });
        return false;
      }
      ref.read(taskListProvider.notifier).addTask(
            title: title.isNotEmpty
                ? title
                : (text.length > 20 ? text.substring(0, 20) : text),
            text: text,
            providerConfig: modelOption.providerConfig,
            modelConfig: modelOption.config,
            customParams: customParams,
            trimPreset: trimPreset,
            folder: submittedFolder,
            replaceVersion: submittedOverwrite ? submittedReplaceVersion : null,
            replaceRecordId:
                submittedOverwrite ? submittedReplaceRecordId : null,
          );
      return true;
    }

    try {
      final registered = await DirectoryMode.output(() async => register());
      if (!registered) return;
    } finally {
      await _submissionFolderChanges?.cancel();
    }
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.ttsAddedToTasks),
        duration: Duration(seconds: 2),
      ),
    );

    // 返回上一页（录音文件页面）
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          l10n.ttsCreateTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        actions: [
          if (_textController.text.isNotEmpty ||
              _titleController.text.isNotEmpty)
            TextButton.icon(
              onPressed: _clearAll,
              icon: const Icon(Icons.clear_all, size: 18),
              label: ConstrainedText(
                l10n.clear,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // 模型选择器（样式与 OCR/ASR 页面一致）
          _buildModelSelector(cs),

          // 滚动区：输入 + 合成配置
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 覆盖提示横幅
                  if (_hasOverwriteIntent) _buildOverwriteBanner(),
                  if (_hasOverwriteIntent) const SizedBox(height: 16),

                  // 标题 + 文本输入区域（合并）
                  _buildCombinedInputSection(),
                  const SizedBox(height: 16),

                  // 配置区域
                  _buildConfigSection(),
                ],
              ),
            ),
          ),

          // 表单校验错误
          if (_errorMessage != null) _buildErrorBanner(cs),

          // 底部：保存位置选择 + 生成按钮
          _buildBottomBar(cs),
        ],
      ),
    );
  }

  void _clearAll() {
    // 重置重试预设与指令输入：清空后不再把重试的模型/指令/自定义参数
    // 重新套用（模型本身的选择保留，仅不再回退到重试预设）
    _retryModelId = null;
    _retryInstruction = null;
    for (final param in _modelConfig?.customParams ?? const <CustomParam>[]) {
      _customParamControllers[param.paramName]?.text = param.defaultValue;
    }
    _instructionController.clear();
    _textController.clear();
    _titleController.clear();
    setState(() {
      _errorMessage = null;
      _textErrorShown = false;
    });
  }

  // ==================================================================
  // 模型选择器 — 与 OCR/ASR 页面一致的胶囊式下拉框
  // ==================================================================

  Widget _buildModelSelector(ColorScheme cs) {
    final l10n = AppLocalizations.of(context)!;
    // 未配置任何模型 → 显示去配置提示（与 OCR/ASR 页面一致）
    if (_availableModels.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: cs.errorContainer.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.error.withValues(alpha: 0.3)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 20, color: cs.error),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.ttsSynthesisModel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: _navigateToProviderConfig,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: cs.error,
                ),
                child: ConstrainedText(
                  l10n.configure,
                  style: TextStyle(fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final clampedIndex = (_selectedModelIndex ?? 0).clamp(
      0,
      _availableModels.length - 1,
    );
    if (clampedIndex != _selectedModelIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _selectedModelIndex = clampedIndex;
          });
        }
      });
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        decoration: BoxDecoration(
          color: cs.surface.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.4)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              // 机器人图标，与对话页面输入框的模型标识一致（同 OCR 页面）
              child: Icon(
                Icons.smart_toy_outlined,
                size: 16,
                color: cs.primary,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: ConstrainedText(
                l10n.ttsSynthesisModel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: cs.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 34,
                decoration: BoxDecoration(
                  color: cs.surface.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.3),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    dropdownColor: StroomMenuStyle.surface(context),
                    borderRadius: StroomMenuStyle.borderRadius,
                    menuWidth: (MediaQuery.sizeOf(context).width - 32)
                        .clamp(0, 360)
                        .toDouble(),
                    value: clampedIndex,
                    isDense: true,
                    isExpanded: true,
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: cs.primary,
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                    onChanged: (idx) {
                      if (idx == null || idx >= _availableModels.length) return;
                      _onModelSelected(idx);
                    },
                    selectedItemBuilder: (context) => List.generate(
                      _availableModels.length,
                      (i) {
                        final opt = _availableModels[i];
                        final modelName = opt.config.name.isNotEmpty
                            ? opt.config.name
                            : opt.config.modelId;
                        final displayText = opt
                                .providerConfig.providerName.isNotEmpty
                            ? '$modelName | ${opt.providerConfig.providerName}'
                            : modelName;
                        return ConstrainedText(
                          displayText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          useNaturalWidthLayout: true,
                        );
                      },
                    ),
                    items: List.generate(_availableModels.length, (i) {
                      final opt = _availableModels[i];
                      final modelName = opt.config.name.isNotEmpty
                          ? opt.config.name
                          : opt.config.modelId;
                      final displayText = opt
                              .providerConfig.providerName.isNotEmpty
                          ? '$modelName | ${opt.providerConfig.providerName}'
                          : modelName;
                      return DropdownMenuItem<int>(
                        value: i,
                        child: ConstrainedText(
                          displayText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          useNaturalWidthLayout: true,
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 应用某个模型的选中状态（初始化音色、字数限制与自定义参数控制器）
  void _applyModelSelection(ModelOption opt, int index) {
    final model = opt.config;
    _modelConfig = model;
    _selectedModelIndex = index;
    _maxWordsLimit = model.maxWordsPerRequest;
    if (model.voices.isNotEmpty) {
      _selectedVoice = model.voices.first.id;
    }
    // 语速/音量限制随模型变化，越界值会导致 Slider 断言失败
    _clampSpeedVolume(model);
    _disposeCustomParamControllers();
    for (final states in _customParamHintStates.values) {
      states.dispose();
    }
    _customParamHintStates.clear();
    for (final p in model.customParams) {
      _customParamControllers[p.paramName] = TextEditingController(
        text: p.defaultValue,
      );
    }
  }

  /// 将当前语速/音量限制在模型的允许范围内
  void _clampSpeedVolume(ModelConfig model) {
    _speed = _speed.clamp(model.speedMin, model.speedMax);
    _volume = _volume.clamp(model.volumeMin, model.volumeMax);
  }

  /// 释放并清空所有自定义参数控制器，避免页面存活期间累积泄漏
  void _disposeCustomParamControllers() {
    for (final c in _customParamControllers.values) {
      c.dispose();
    }
    _customParamControllers.clear();
  }

  Widget _buildOverwriteBanner() {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final isOverwrite = _isActualOverwrite;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isOverwrite
            ? Colors.orange.withValues(alpha: 0.1)
            : cs.surfaceContainerHigh,
        border: Border.all(
          color: isOverwrite ? Colors.orange.shade300 : cs.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            isOverwrite ? Icons.warning_amber_rounded : Icons.info_outline,
            size: 20,
            color: isOverwrite ? Colors.orange[700] : cs.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              isOverwrite ? l10n.ttsRegenerateOverwrite : _filePathPreview(),
              style: TextStyle(
                color: isOverwrite ? Colors.orange[800] : cs.onSurfaceVariant,
                fontWeight: FontWeight.w500,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCombinedInputSection() {
    final l10n = AppLocalizations.of(context)!;
    final limit = _maxWordsLimit;
    final textLen = _textController.text.length;
    final isOverLimit = limit > 0 && textLen > limit;
    final cs = Theme.of(context).colorScheme;

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _sectionIcon(Icons.drive_file_rename_outline, cs),
                const SizedBox(width: 10),
                Flexible(
                  flex: 2,
                  child: ConstrainedText(
                    l10n.ttsOriginalTitle,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Spacer(),
                if (widget.originalTitle != null)
                  Flexible(
                    flex: 3,
                    child: FilterChip(
                      label: ConstrainedText(
                        l10n.ttsUseOriginalTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: _useOriginalTitle,
                      showCheckmark: false,
                      avatar: Icon(
                        _useOriginalTitle ? Icons.check : Icons.title,
                        size: 16,
                      ),
                      visualDensity: VisualDensity.compact,
                      onSelected: (selected) {
                        setState(() {
                          _useOriginalTitle = selected;
                          if (selected) {
                            _titleController.text = widget.originalTitle!;
                          } else {
                            _titleController.clear();
                          }
                        });
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              hint: l10n.ttsAudioFileNameHint,
              child: TextField(
                controller: _titleController,
                statesController: _titleHintStates,
                decoration: _formFieldDecoration(
                  hintText: l10n.ttsAudioFileNameHint,
                  hint: ExcludeSemantics(
                    child: ConstrainedInputHint(
                      l10n.ttsAudioFileNameHint,
                      statesController: _titleHintStates,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Divider(height: 1, color: cs.outlineVariant),
            ),
            Row(
              children: [
                _sectionIcon(Icons.subject_rounded, cs),
                const SizedBox(width: 10),
                Expanded(
                  child: ConstrainedText(
                    l10n.ttsTextToConvert,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Spacer(),
                Expanded(
                  child: ConstrainedText(
                    l10n.ttsSpeechContent,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _textController,
              focusNode: _focusNode,
              maxLines: 5,
              minLines: 3,
              decoration: _formFieldDecoration(
                hintText: l10n.ttsTextHint,
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.fullscreen, size: 20),
                      tooltip: l10n.ttsFullscreenEdit,
                      onPressed: _showFullscreenEditor,
                    ),
                    IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => _textController.clear(),
                    ),
                  ],
                ),
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 72,
                  minHeight: 0,
                ),
              ),
            ),
            const SizedBox(height: 8),
            // 字数统计与超出警告
            Row(
              children: [
                if (isOverLimit)
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 14,
                          color: Colors.red,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: ConstrainedText(
                            l10n.ttsTextLimitWarning(limit),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.red,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isOverLimit
                        ? cs.errorContainer
                        : cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    limit > 0 ? '$textLen/$limit' : textLen.toString(),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isOverLimit
                          ? cs.onErrorContainer
                          : cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionIcon(IconData icon, ColorScheme cs) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 18, color: cs.onPrimaryContainer),
    );
  }

  InputDecoration _formFieldDecoration({
    required String hintText,
    Widget? hint,
    Widget? suffixIcon,
    BoxConstraints? suffixIconConstraints,
  }) {
    final cs = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
    );
    return InputDecoration(
      hintText: hint == null ? hintText : null,
      hint: hint,
      filled: true,
      fillColor: cs.surfaceContainerLow.withValues(alpha: 0.55),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: cs.primary, width: 1.5),
      ),
      suffixIcon: suffixIcon,
      suffixIconConstraints: suffixIconConstraints,
    );
  }

  Widget _buildConfigSection() {
    final l10n = AppLocalizations.of(context)!;
    final model = _modelConfig;

    // 未配置模型时由顶部"合成模型"选择器显示配置引导，这里不再重复提示
    if (_availableModels.isEmpty || model == null) {
      return const SizedBox.shrink();
    }

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _sectionIcon(Icons.tune_rounded, Theme.of(context).colorScheme),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.ttsSynthesisConfig,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        l10n.ttsVoiceAndSoundHelp,
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // 音色选择（有条件）
            if (model.voices.isNotEmpty) ...[
              _buildVoiceSelector(model),
              const SizedBox(height: 16),
            ],

            // 语速控制（有条件）
            if (model.hasSpeed) ...[
              _buildSpeedSlider(model),
              const SizedBox(height: 16),
            ],

            // 音量控制（有条件）
            if (model.hasVolume) ...[
              _buildVolumeSlider(model),
              const SizedBox(height: 16),
            ],

            // instruction 参数（有条件）
            if (model.supportInstruction) ...[
              _buildInstructionField(),
              const SizedBox(height: 16),
            ],

            // 自定义参数（有条件）
            if (model.customParams.isNotEmpty) ...[
              _buildCustomParamsSection(model),
              const SizedBox(height: 16),
            ],

            // 跳转到供应商配置页面
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: RichText(
                    textAlign: TextAlign.end,
                    text: TextSpan(
                      style: TextStyle(fontSize: 12, color: Colors.grey[400]),
                      children: [
                        TextSpan(text: l10n.ttsProviderSettingsLead),
                        TextSpan(
                          text: l10n.ttsProviderSettings,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            decoration: TextDecoration.underline,
                          ),
                          recognizer: (TapGestureRecognizer()
                            ..onTap = _navigateToProviderConfig),
                        ),
                        TextSpan(text: l10n.ttsProviderSettingsTail),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 打开全屏文本编辑对话框
  void _showFullscreenEditor() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(8),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: ConstrainedText(
                      AppLocalizations.of(context)!.ttsEditText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                    tooltip: AppLocalizations.of(context)!.ttsClose,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: TextField(
                  controller: _textController,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: InputDecoration(
                    hintText: AppLocalizations.of(context)!.ttsTextHint,
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.all(12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _onModelSelected(int index) {
    final opt = _availableModels[index];
    setState(() {
      _applyModelSelection(opt, index);
    });
  }

  Widget _buildVoiceSelector(ModelConfig model) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.ttsVoice,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          dropdownColor: StroomMenuStyle.surface(context),
          borderRadius: StroomMenuStyle.borderRadius,
          isExpanded: true,
          initialValue: model.voices.any((v) => v.id == _selectedVoice)
              ? _selectedVoice
              : model.voices.first.id,
          key: ValueKey('voice_$_selectedVoice'),
          decoration: _formFieldDecoration(hintText: l10n.ttsSelectVoice),
          items: model.voices.map((v) {
            return DropdownMenuItem<String>(
              value: v.id,
              child: ConstrainedText(
                v.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
          }).toList(),
          onChanged: (newVoice) {
            if (newVoice != null) {
              setState(() => _selectedVoice = newVoice);
            }
          },
        ),
      ],
    );
  }

  Widget _buildSpeedSlider(ModelConfig model) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: ConstrainedText(
                l10n.ttsSpeed,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              ),
            ),
            Expanded(
              child: ConstrainedText(
                '${_speed.toStringAsFixed(1)}x',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Slider(
          value: _speed,
          min: model.speedMin,
          max: model.speedMax,
          divisions: ((model.speedMax - model.speedMin) * 10).round().clamp(
                1,
                100,
              ),
          label: '${_speed.toStringAsFixed(1)}x',
          onChanged: (value) {
            setState(() => _speed = value);
          },
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: ConstrainedText(
                '${model.speedMin}x',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              child: ConstrainedText(
                l10n.ttsNormal,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
            Expanded(
              child: ConstrainedText(
                '${model.speedMax}x',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildVolumeSlider(ModelConfig model) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: ConstrainedText(
                l10n.ttsVolume,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              ),
            ),
            Expanded(
              child: ConstrainedText(
                _volume.toStringAsFixed(1),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Slider(
          value: _volume,
          min: model.volumeMin,
          max: model.volumeMax,
          divisions: ((model.volumeMax - model.volumeMin) * 10).round().clamp(
                1,
                100,
              ),
          label: _volume.toStringAsFixed(1),
          onChanged: (value) {
            setState(() => _volume = value);
          },
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: ConstrainedText(
                model.volumeMin.toStringAsFixed(1),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              child: ConstrainedText(
                l10n.ttsNormal,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
            Expanded(
              child: ConstrainedText(
                model.volumeMax.toStringAsFixed(1),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildInstructionField() {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.ttsInstruction,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _instructionController,
          maxLines: 3,
          minLines: 2,
          decoration: _formFieldDecoration(hintText: l10n.ttsInstructionHint),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.ttsInstructionDescription,
          style: TextStyle(fontSize: 12, color: Colors.grey[400]),
        ),
      ],
    );
  }

  Widget _buildCustomParamsSection(ModelConfig model) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.ttsCustomParams,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        ...model.customParams.map((param) {
          final ctrl = _customParamControllers[param.paramName] ??
              TextEditingController(text: param.defaultValue);
          // Ensure controller is stored
          if (!_customParamControllers.containsKey(param.paramName)) {
            _customParamControllers[param.paramName] = ctrl;
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 100,
                  child: Text(
                    param.paramName,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    hint: l10n.ttsDefaultValue(param.defaultValue),
                    child: TextField(
                      controller: ctrl,
                      onChanged: (value) {
                        if (param.paramName == 'format' ||
                            param.paramName == 'response_format') {
                          setState(() {});
                        }
                      },
                      statesController: _customParamHintStates.putIfAbsent(
                        param.paramName,
                        MaterialStatesController.new,
                      ),
                      decoration: _formFieldDecoration(
                        hintText: l10n.ttsDefaultValue(param.defaultValue),
                        hint: ExcludeSemantics(
                          child: ConstrainedInputHint(
                            l10n.ttsDefaultValue(param.defaultValue),
                            statesController:
                                _customParamHintStates[param.paramName]!,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // ==================================================================
  // 底部：保存位置选择 + 生成按钮（与 OCR/ASR 页面一致）
  // ==================================================================

  Widget _buildBottomBar(ColorScheme cs) {
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border(top: BorderSide(color: cs.outlineVariant, width: 0.5)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 保存位置选择器（生成按钮上方）
            _buildSaveToSelector(),
            const SizedBox(height: 4),
            // 生成文件的路径预览（标题/文本非空时显示完整路径）
            if (_textController.text.trim().isNotEmpty ||
                _titleController.text.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ConstrainedText(
                  _filePathPreview(),
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _isSubmitting ? null : _generateSpeech,
                icon: const Icon(Icons.audio_file, size: 20),
                label: ConstrainedText(
                  l10n.ttsGenerateRecording,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 生成文件的保存路径预览：{文件夹}/{标题或文本摘要}.{格式}
  /// 文件夹为应用内音频库（tts_audio）中的 manifest 分组路径。
  String _filePathPreview() {
    final l10n = AppLocalizations.of(context)!;
    final overwriteTarget = _isActualOverwrite ? _replaceRecordId : null;
    if (overwriteTarget != null) {
      final targetFolder = p.posix.dirname(overwriteTarget);
      return l10n.ttsSaveAs(
        targetFolder == '.' ? l10n.rootFolder : targetFolder,
        p.posix.basenameWithoutExtension(overwriteTarget),
        p.posix.extension(overwriteTarget).replaceFirst('.', ''),
      );
    }
    final folder = _saveFolder.isEmpty ? l10n.rootFolder : _saveFolder;
    final title = _titleController.text.trim();
    final text = _textController.text.trim();
    final name = title.isNotEmpty
        ? title
        : (text.isEmpty
            ? l10n.unifiedTaskUnnamedRecording
            : (text.length > 20 ? text.substring(0, 20) : text));
    return l10n.ttsSaveAs(folder, name, _requestedOutputFormat);
  }

  Widget _buildSaveToSelector() {
    final l10n = AppLocalizations.of(context)!;
    return SaveToFolderSelector(
      label: l10n.saveTo,
      folder: _saveFolder.isEmpty ? l10n.rootFolder : _saveFolder,
      onTap: _pickSaveFolder,
    );
  }

  Future<void> _pickSaveFolder() async {
    if (_isSubmitting) return;
    final folders = await FileManifest.getAllFolders();
    if (!mounted) return;
    final result = await FolderPickerDialog.show(
      context,
      currentFolder: _saveFolder,
      availableFolders: folders,
      title: AppLocalizations.of(context)!.ttsChooseSaveFolder,
      onCreateFolder: (name) async {
        await FileManifest.addFolder(name);
        return null;
      },
      onRefreshFolders: () async => FileManifest.getAllFolders(),
    );
    if (result != null && mounted) {
      setState(() => _saveFolder = result);
    }
  }

  // ==================================================================
  // 错误横幅（与 OCR/ASR 页面一致）
  // ==================================================================

  Widget _buildErrorBanner(ColorScheme cs) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: cs.errorContainer,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.error_outline,
              color: cs.onErrorContainer,
              size: 18,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage!,
              style: TextStyle(color: cs.onErrorContainer, fontSize: 13),
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: cs.onErrorContainer, size: 18),
            onPressed: () => setState(() {
              _errorMessage = null;
              _textErrorShown = false;
            }),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }
}
