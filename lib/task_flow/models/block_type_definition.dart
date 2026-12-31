import 'package:flutter/material.dart';
import 'io_type.dart';

// ============================================================================
// Block type enum
// ============================================================================

enum BlockType { catcatch, audioSeparation, asr, ocr, tts, chat, custom, mcp }

BlockType parseBlockType(String name) {
  return BlockType.values.firstWhere(
    (e) => e.name == name,
    orElse: () => BlockType.custom,
  );
}

// ============================================================================
// Parameter type for block configuration
// ============================================================================

/// The data type of a block parameter.
enum BlockParamType {
  /// Plain text string
  string,

  /// Numeric value
  number,

  /// Boolean toggle
  boolean,

  /// File/folder path selector
  filePath,

  /// Model selector (references a configured model of [configType],
  /// e.g. 'asr' — resolved by persistent config/model identities).
  modelSelector,

  /// Voice selector (dropdown of the voices of the selected TTS model).
  voiceSelector,

  /// Speed slider (0.5x–2.0x or the selected TTS model's speedMin/Max).
  speedSlider,

  /// Duration in seconds, entered as 时/分/秒 three fields (CatCatch).
  durationSeconds,

  /// Assistant selector (dropdown of user-defined assistants from
  /// [assistantProvider]; empty = the currently selected assistant).
  assistantSelector,

  /// Selects a saved MCP provider configuration by stable ID.
  mcpConfigSelector,

  /// API key / secret
  secret,
}

// ============================================================================
// Parameter definition
// ============================================================================

/// Defines a single configurable parameter for a block type.
///
/// This is the *schema* — the definition of what parameters a block
/// accepts. Actual values are stored in [TaskFlowBlock.params].
class BlockParamDefinition {
  final String key;
  final String label;
  final BlockParamType type;
  final bool required;
  final dynamic defaultValue;
  final String? hintText;

  /// Provider type ('asr', 'ocr', 'tts', 'llm', ...) whose configs the
  /// [modelSelector] dropdown lists. Only used by modelSelector.
  final String configType;

  const BlockParamDefinition({
    required this.key,
    required this.label,
    this.type = BlockParamType.string,
    this.required = false,
    this.defaultValue,
    this.hintText,
    this.configType = 'asr',
  });

  Map<String, dynamic> toMap() => {
        'key': key,
        'label': label,
        'type': type.name,
        'required': required,
        if (defaultValue != null) 'defaultValue': defaultValue,
        if (hintText != null) 'hintText': hintText,
        if (configType != 'asr') 'configType': configType,
      };

  factory BlockParamDefinition.fromMap(Map<String, dynamic> map) =>
      BlockParamDefinition(
        key: map['key'] as String,
        label: map['label'] as String,
        type: BlockParamType.values.firstWhere(
          (e) => e.name == map['type'],
          orElse: () => BlockParamType.string,
        ),
        required: map['required'] as bool? ?? false,
        defaultValue: map['defaultValue'],
        hintText: map['hintText'] as String?,
        configType: map['configType'] as String? ?? 'asr',
      );
}

// ============================================================================
// Block type definition
// ============================================================================

/// Describes a type of functional block that can be used in a task flow.
///
/// Each block type has:
/// - An [inputType] (what data it consumes)
/// - An [outputType] (what data it produces)
/// - A list of [params] that can be configured per-instance
///
/// The [typeKey] must match the [BackgroundTaskType] name for blocks
/// that wrap existing background tasks.
class BlockTypeDefinition {
  final BlockType typeKey;
  final String label;
  final IOType inputType;
  final IOType outputType;
  final IconData icon;
  final Color color;
  final List<BlockParamDefinition> params;

  const BlockTypeDefinition({
    required this.typeKey,
    required this.label,
    required this.inputType,
    required this.outputType,
    required this.icon,
    required this.color,
    this.params = const [],
  });

  // ========================================================================
  // Built-in block types
  // ========================================================================

  /// OCR: image → text
  static const ocr = BlockTypeDefinition(
    typeKey: BlockType.ocr,
    label: '文字识别',
    inputType: IOType.image,
    outputType: IOType.text,
    icon: Icons.text_snippet,
    color: Color(0xFF009688),
    params: [
      BlockParamDefinition(
        key: 'modelRef',
        label: '识别模型',
        type: BlockParamType.modelSelector,
        configType: 'ocr',
      ),
      BlockParamDefinition(
        key: 'saveFolder',
        label: '保存文件夹',
        type: BlockParamType.filePath,
      ),
    ],
  );

  /// ASR (Speech Recognition): audio → text
  static const asr = BlockTypeDefinition(
    typeKey: BlockType.asr,
    label: '语音识别',
    inputType: IOType.audio,
    outputType: IOType.text,
    icon: Icons.multitrack_audio,
    color: Color(0xFF673AB7),
    params: [
      BlockParamDefinition(
        key: 'modelRef',
        label: '识别模型',
        type: BlockParamType.modelSelector,
      ),
      BlockParamDefinition(
        key: 'saveFolder',
        label: '保存文件夹',
        type: BlockParamType.filePath,
      ),
    ],
  );

  /// AudioSeparation: video → audio
  static const audioSeparation = BlockTypeDefinition(
    typeKey: BlockType.audioSeparation,
    label: '音频分离',
    inputType: IOType.video,
    outputType: IOType.audio,
    icon: Icons.music_note,
    color: Color(0xFF3F51B5),
    params: [
      BlockParamDefinition(
        key: 'saveFolder',
        label: '保存文件夹',
        type: BlockParamType.filePath,
      ),
    ],
  );

  /// CatCatch: text → media (video is the chain-building default).
  static const catcatch = BlockTypeDefinition(
    typeKey: BlockType.catcatch,
    label: '下载网页资源',
    inputType: IOType.text,
    outputType: IOType.video,
    icon: Icons.language,
    color: Color(0xFF9C27B0),
    params: [
      BlockParamDefinition(
        key: 'automaticResourceSelection',
        label: '自动选择资源并确认转换',
        type: BlockParamType.boolean,
        defaultValue: false,
        hintText:
            '关闭时多个资源需手动选择，特殊格式需确认转换；开启时只选择声明的输出类型：视频优先完整文件，其次播放列表；音频只选音频资源。同类按链接排序，分离轨道需手动选择。',
      ),
      BlockParamDefinition(
        key: 'audioOutput',
        label: '输出音频',
        type: BlockParamType.boolean,
        defaultValue: false,
        hintText: '关闭时下载视频并传递视频附件；开启时只选择音频资源，可连接语音识别或助手对话。实际下载类型不匹配时停止任务流。',
      ),
      BlockParamDefinition(
        key: 'videoFolder',
        label: '视频保存文件夹',
        type: BlockParamType.filePath,
      ),
      BlockParamDefinition(
        key: 'audioFolder',
        label: '音频保存文件夹',
        type: BlockParamType.filePath,
      ),
      BlockParamDefinition(
        key: 'durationSec',
        label: '预期时长',
        type: BlockParamType.durationSeconds,
        defaultValue: 0,
        hintText: '按视频时长筛选，留空表示不筛选',
      ),
    ],
  );

  /// TTS (Text-to-Speech): text → audio
  static const tts = BlockTypeDefinition(
    typeKey: BlockType.tts,
    label: '语音合成',
    inputType: IOType.text,
    outputType: IOType.audio,
    icon: Icons.record_voice_over,
    color: Color(0xFF00BCD4),
    params: [
      BlockParamDefinition(
        key: 'modelRef',
        label: '合成模型',
        type: BlockParamType.modelSelector,
        configType: 'tts',
      ),
      BlockParamDefinition(
        key: 'voice',
        label: '语音',
        type: BlockParamType.voiceSelector,
        // 下拉列出所有 TTS 模型的音色；选择音色会自动切换合成模型。
        hintText: '选择音色（选择后自动切换到对应模型）',
      ),
      BlockParamDefinition(
        key: 'speed',
        label: '语速',
        type: BlockParamType.speedSlider,
        defaultValue: 1.0,
      ),
      BlockParamDefinition(
        key: 'saveFolder',
        label: '保存文件夹',
        type: BlockParamType.filePath,
      ),
    ],
  );

  /// Chat: text, URL or the chat composer's image/audio/video/file → text.
  /// Media is attached to the user message through the normal chat pipeline.
  /// An unspecified `any` value is rejected rather than treated as a path.
  static const chat = BlockTypeDefinition(
    typeKey: BlockType.chat,
    label: '助手对话',
    inputType: IOType.any,
    outputType: IOType.text,
    icon: Icons.chat_bubble_outline,
    color: Color(0xFF2196F3),
    params: [
      BlockParamDefinition(
        key: 'assistantId',
        label: '助手',
        type: BlockParamType.assistantSelector,
        // 必填：助手块必须指定一个"我的助手"（内置助手不可选）。
        // 保存任务流时校验，未选择则阻止保存。
        required: true,
        defaultValue: '',
      ),
    ],
  );

  /// Calls one tool from a currently enabled MCP provider configuration.
  static const mcp = BlockTypeDefinition(
    typeKey: BlockType.mcp,
    label: 'MCP 工具',
    inputType: IOType.text,
    outputType: IOType.text,
    icon: Icons.extension_outlined,
    color: Color(0xFF607D8B),
    params: [
      BlockParamDefinition(
        key: 'configId',
        label: 'MCP 配置',
        type: BlockParamType.mcpConfigSelector,
        required: true,
      ),
      BlockParamDefinition(
        key: 'toolName',
        label: '工具名称',
        required: true,
        hintText: '从服务器发现的工具名称；执行时会重新验证。',
      ),
      BlockParamDefinition(
        key: 'argumentsJson',
        label: 'JSON 参数',
        defaultValue: '{"input":"\$flow_input"}',
        hintText: '使用 JSON 对象。字符串值 \$flow_input 会替换为上一步文本，不执行表达式。',
      ),
      BlockParamDefinition(
        key: 'timeoutSeconds',
        label: '超时（秒，整数）',
        type: BlockParamType.number,
        defaultValue: 30,
      ),
    ],
  );

  /// All registered block types.
  static const List<BlockTypeDefinition> all = [
    ocr,
    asr,
    audioSeparation,
    catcatch,
    tts,
    chat,
    mcp,
  ];

  /// Concrete kinds supported by the existing chat attachment pipeline.
  static const chatInputTypes = {
    IOType.text,
    IOType.url,
    IOType.image,
    IOType.audio,
    IOType.video,
    IOType.file,
  };

  bool acceptsInput(IOType type) => typeKey == BlockType.chat
      ? chatInputTypes.contains(type)
      : type.isCompatibleWith(inputType);

  /// Find a block type by its key.
  static BlockTypeDefinition? findBlockType(BlockType typeKey) {
    for (final b in all) {
      if (b.typeKey == typeKey) return b;
    }
    return null;
  }

  /// Get block types whose input type is compatible with [outputType].
  /// This is used for showing compatible next blocks in the flow builder.
  static List<BlockTypeDefinition> getCompatibleNextBlocks(IOType outputType) {
    return all.where((b) => b.acceptsInput(outputType)).toList();
  }

  /// Get block types that can REPLACE a block at a chain position without
  /// breaking the chain.
  ///
  /// A candidate is valid when it accepts what the previous step produces
  /// ([prevOutput] — the flow's initial input type for the first block)
  /// and what it produces is accepted by the next block's input
  /// ([nextInput]; null for the last block). This subsumes same-I/O swaps
  /// (identical input/output pairs are trivially valid).
  ///
  /// [exclude] removes the current block type from the list — replacing a
  /// block with its own type would just reset its parameters.
  static List<BlockTypeDefinition> getReplacementCandidates({
    required IOType prevOutput,
    IOType? nextInput,
    BlockType? exclude,
  }) {
    return all.where((b) {
      if (b.typeKey == exclude) return false;
      if (!b.acceptsInput(prevOutput)) return false;
      if (nextInput != null && !b.outputType.isCompatibleWith(nextInput)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Get the default parameter values for this block type.
  Map<String, dynamic> get defaultParams {
    final map = <String, dynamic>{};
    for (final p in params) {
      if (p.defaultValue != null) {
        map[p.key] = p.defaultValue;
      } else if (p.type == BlockParamType.filePath) {
        map[p.key] = '';
      } else if (p.type == BlockParamType.number) {
        map[p.key] = 0;
      } else if (p.type == BlockParamType.boolean) {
        map[p.key] = false;
      } else {
        map[p.key] = '';
      }
    }
    return map;
  }

  // ========================================================================
  // Serialization
  // ========================================================================

  Map<String, dynamic> toMap() => {
        'typeKey': typeKey.name,
        'label': label,
        'inputType': inputType.toJson(),
        'outputType': outputType.toJson(),
        'params': params.map((p) => p.toMap()).toList(),
      };

  factory BlockTypeDefinition.fromMap(Map<String, dynamic> map) {
    final typeKey = parseBlockType(map['typeKey'] as String);
    final existing = findBlockType(typeKey);
    if (existing != null) return existing;

    return BlockTypeDefinition(
      typeKey: typeKey,
      label: map['label'] as String? ?? typeKey.name,
      inputType: IOType.fromJson(map['inputType'] as String? ?? 'any'),
      outputType: IOType.fromJson(map['outputType'] as String? ?? 'any'),
      icon: Icons.extension,
      color: Colors.grey,
      params: (map['params'] as List?)
              ?.map(
                (p) => BlockParamDefinition.fromMap(
                  Map<String, dynamic>.from(p as Map),
                ),
              )
              .toList() ??
          [],
    );
  }
}
