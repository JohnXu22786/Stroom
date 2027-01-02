import 'package:uuid/uuid.dart';
import 'local_skill.dart';
import 'tts_models.dart' show ReasoningParam;

// ============================================================================
// Custom parameter — user-defined model parameters
// ============================================================================

class CustomParameter {
  final String name;
  final String type; // 'string' | 'number' | 'boolean' | 'json'
  final dynamic value;

  CustomParameter({
    required this.name,
    required this.type,
    required this.value,
  });

  Map<String, dynamic> toMap() => {'name': name, 'type': type, 'value': value};

  factory CustomParameter.fromMap(Map<String, dynamic> map) => CustomParameter(
        name: (map['name'] as String?) ?? '',
        type: (map['type'] as String?) ?? 'string',
        value: map['value'],
      );
}

// ============================================================================
// Assistant settings — inference parameters + source toggles
// ============================================================================

class AssistantSettings {
  final double temperature;
  final bool enableTemperature;
  final double topP;
  final bool enableTopP;
  final int maxTokens;
  final bool enableMaxTokens;
  final bool streamOutput;
  final bool enableWebSearch;
  final int maxToolCalls;
  final bool enableMaxToolCalls;

  /// 工具结果发送给模型前的渲染截断上限（**字符数**，非 token/字节）。
  /// 默认 5000 字符；关闭开关（[enableMaxToolOutputChars] = false）时
  /// 完整发送存储的工具结果。
  final int maxToolOutputChars;
  final bool enableMaxToolOutputChars;
  final double frequencyPenalty;
  final bool enableFrequencyPenalty;
  final double presencePenalty;
  final bool enablePresencePenalty;
  final int? seed;
  final bool enableSeed;
  final List<CustomParameter> customParameters;
  final List<ReasoningParam> reasoningParams;

  /// Sparse per-parameter overrides. Missing fields inherit from the model.
  /// The map is intentionally kept opaque here so older assistant files can
  /// round-trip future parameter types without losing data.
  final Map<String, Map<String, dynamic>> llmParamOverrides;

  AssistantSettings({
    this.temperature = 1.0,
    this.enableTemperature = false,
    this.topP = 1.0,
    this.enableTopP = false,
    this.maxTokens = 4096,
    this.enableMaxTokens = false,
    this.streamOutput = true,
    this.enableWebSearch = false,
    this.maxToolCalls = 20,
    this.enableMaxToolCalls = true,
    this.maxToolOutputChars = 5000,
    this.enableMaxToolOutputChars = true,
    this.frequencyPenalty = 0.0,
    this.enableFrequencyPenalty = false,
    this.presencePenalty = 0.0,
    this.enablePresencePenalty = false,
    this.seed,
    this.enableSeed = false,
    this.customParameters = const [],
    this.reasoningParams = const [],
    this.llmParamOverrides = const {},
  });

  factory AssistantSettings.defaults() => AssistantSettings();

  Map<String, dynamic> toMap() => {
        'temperature': temperature,
        'enableTemperature': enableTemperature,
        'topP': topP,
        'enableTopP': enableTopP,
        'maxTokens': maxTokens,
        'enableMaxTokens': enableMaxTokens,
        'streamOutput': streamOutput,
        'enableWebSearch': enableWebSearch,
        'maxToolCalls': maxToolCalls,
        'enableMaxToolCalls': enableMaxToolCalls,
        'maxToolOutputChars': maxToolOutputChars,
        'enableMaxToolOutputChars': enableMaxToolOutputChars,
        'frequencyPenalty': frequencyPenalty,
        'enableFrequencyPenalty': enableFrequencyPenalty,
        'presencePenalty': presencePenalty,
        'enablePresencePenalty': enablePresencePenalty,
        if (seed != null) 'seed': seed,
        'enableSeed': enableSeed,
        'customParameters': customParameters.map((p) => p.toMap()).toList(),
        if (reasoningParams.isNotEmpty)
          'reasoningParams': reasoningParams.map((p) => p.toMap()).toList(),
        if (llmParamOverrides.isNotEmpty)
          'llmParamOverrides': llmParamOverrides,
      };

  factory AssistantSettings.fromMap(
    Map<String, dynamic> map,
  ) =>
      AssistantSettings(
        temperature: (map['temperature'] as num?)?.toDouble() ?? 1.0,
        enableTemperature: (map['enableTemperature'] as bool?) ?? false,
        topP: (map['topP'] as num?)?.toDouble() ?? 1.0,
        enableTopP: (map['enableTopP'] as bool?) ?? false,
        maxTokens: (map['maxTokens'] as int?) ?? 4096,
        enableMaxTokens: (map['enableMaxTokens'] as bool?) ?? false,
        streamOutput: (map['streamOutput'] as bool?) ?? true,
        enableWebSearch: (map['enableWebSearch'] as bool?) ?? false,
        maxToolCalls: (map['maxToolCalls'] as int?) ?? 20,
        enableMaxToolCalls: (map['enableMaxToolCalls'] as bool?) ?? true,
        // 旧数据缺失时默认开启、5000 字符（与构造默认一致）。
        maxToolOutputChars: (map['maxToolOutputChars'] as int?) ?? 5000,
        enableMaxToolOutputChars:
            (map['enableMaxToolOutputChars'] as bool?) ?? true,
        frequencyPenalty: (map['frequencyPenalty'] as num?)?.toDouble() ?? 0.0,
        enableFrequencyPenalty:
            (map['enableFrequencyPenalty'] as bool?) ?? false,
        presencePenalty: (map['presencePenalty'] as num?)?.toDouble() ?? 0.0,
        enablePresencePenalty: (map['enablePresencePenalty'] as bool?) ?? false,
        seed: map['seed'] as int?,
        enableSeed: (map['enableSeed'] as bool?) ?? false,
        customParameters: (map['customParameters'] as List?)
                ?.map((e) =>
                    CustomParameter.fromMap(Map<String, dynamic>.from(e)))
                .toList() ??
            [],
        reasoningParams: (map['reasoningParams'] as List?)
                ?.whereType<Map>()
                .map(
                    (p) => ReasoningParam.fromMap(Map<String, dynamic>.from(p)))
                .toList() ??
            const [],
        llmParamOverrides: (map['llmParamOverrides'] as Map?)?.map(
              (key, value) => MapEntry(
                key.toString(),
                Map<String, dynamic>.from(value as Map),
              ),
            ) ??
            const {},
      );

  AssistantSettings copyWith({
    double? temperature,
    bool? enableTemperature,
    double? topP,
    bool? enableTopP,
    int? maxTokens,
    bool? enableMaxTokens,
    bool? streamOutput,
    bool? enableWebSearch,
    int? maxToolCalls,
    bool? enableMaxToolCalls,
    int? maxToolOutputChars,
    bool? enableMaxToolOutputChars,
    double? frequencyPenalty,
    bool? enableFrequencyPenalty,
    double? presencePenalty,
    bool? enablePresencePenalty,
    int? seed,
    bool clearSeed = false,
    bool? enableSeed,
    List<CustomParameter>? customParameters,
    List<ReasoningParam>? reasoningParams,
    Map<String, Map<String, dynamic>>? llmParamOverrides,
  }) =>
      AssistantSettings(
        temperature: temperature ?? this.temperature,
        enableTemperature: enableTemperature ?? this.enableTemperature,
        topP: topP ?? this.topP,
        enableTopP: enableTopP ?? this.enableTopP,
        maxTokens: maxTokens ?? this.maxTokens,
        enableMaxTokens: enableMaxTokens ?? this.enableMaxTokens,
        streamOutput: streamOutput ?? this.streamOutput,
        enableWebSearch: enableWebSearch ?? this.enableWebSearch,
        maxToolCalls: maxToolCalls ?? this.maxToolCalls,
        enableMaxToolCalls: enableMaxToolCalls ?? this.enableMaxToolCalls,
        maxToolOutputChars: maxToolOutputChars ?? this.maxToolOutputChars,
        enableMaxToolOutputChars:
            enableMaxToolOutputChars ?? this.enableMaxToolOutputChars,
        frequencyPenalty: frequencyPenalty ?? this.frequencyPenalty,
        enableFrequencyPenalty:
            enableFrequencyPenalty ?? this.enableFrequencyPenalty,
        presencePenalty: presencePenalty ?? this.presencePenalty,
        enablePresencePenalty:
            enablePresencePenalty ?? this.enablePresencePenalty,
        seed: clearSeed ? null : seed ?? this.seed,
        enableSeed: enableSeed ?? this.enableSeed,
        customParameters: customParameters ?? this.customParameters,
        reasoningParams: reasoningParams ?? this.reasoningParams,
        llmParamOverrides: llmParamOverrides ?? this.llmParamOverrides,
      );
}

// ============================================================================
// Assistant entity
// ============================================================================

class Assistant {
  final String id;
  final String name;
  final String prompt;
  final String emoji;
  final String description;
  final AssistantSettings settings;
  final String? modelId;

  /// 该助手新建话题（对话）时使用的默认模型显示名
  /// （"modelName | providerName" 格式，与 [Conversation.lastUsedModelName]
  /// 同一命名空间）。为 null 时暂不设置默认模型：新话题回退到对话页
  /// 模型列表的第一个（显示顺序）。
  /// 用户在某条对话内切换模型后，以对话自身的记录为准，互不影响。
  final String? defaultModelName;

  /// 默认模型的 API 模型 ID（绝对身份，配合 [defaultProviderName]）。
  ///
  /// 显示名可能因模型/供应商重命名而过期，模型 ID + 供应商名在重命名后
  /// 仍能解析回同一模型。旧数据（仅显示名）为 null，回退到显示名匹配。
  final String? defaultModelId;

  /// 默认模型所属供应商名称（绝对身份的一部分）。
  final String? defaultProviderName;

  /// 该助手新建话题（对话）时默认启用的工具名集合。
  /// 未添加进此集合的工具在新话题中保持关闭。
  /// 对话内用户手动开关工具后，以对话自身的记录为准。
  ///
  /// null 表示"从未配置过默认工具"——新话题保持原有行为
  /// （自动启用全部可用工具）；非 null（含空集合）表示已配置，
  /// 新话题严格使用该集合（未添加的工具保持关闭）。
  /// 该三态区分需要跨序列化存活，因此 toMap 在非 null 时总是写出
  /// 该字段（包括空集合）。
  final Set<String>? defaultToolNames;

  /// Ordered local skill IDs granted to this assistant.
  final List<String> skillIds;

  /// Skills authored as part of this assistant definition, kept out of the
  /// shared skill library. IDs are assistant-scoped.
  final List<LocalSkill> skills;
  final List<LocalSkill>? previousRemoteSkills;
  final List<String>? previousRemoteSkillIds;
  final Map<String, String>? previousRemoteMetadata;

  /// Assistant-specific exceptions persist when global permissions change.
  final Set<String> deniedSkillIds;
  final Set<String> deniedToolNames;
  final Set<String> deniedMcpServiceIds;

  /// Remote catalog identity and update settings. These are local marketplace
  /// metadata and are deliberately not part of the assistant prompt schema.
  final String? remoteCatalogUrl;
  final String? remoteFileUrl;
  final String? remoteAssistantId;
  final String? remoteVersion;
  final String? remoteFormat;
  final String? remoteSha256;

  /// Local fingerprint of the prompt at the last trusted source update.
  final String? remotePromptFingerprint;
  final Map<String, String> remoteMetadata;

  /// Last successfully applied prompt/version, retained for rollback.
  final String? previousPrompt;
  final String? previousRemoteVersion;
  final String? previousRemotePromptFingerprint;
  final String? previousRemoteSha256;
  final String? previousRemoteFileUrl;
  final String? previousRemoteFormat;
  final String? previousRemoteName;
  final String? previousRemoteDescription;
  final String? previousRemoteEmoji;
  final Map<String, dynamic>? previousRemoteExtensions;
  final String? pendingOfficialPrompt;
  final String? pendingOfficialVersion;
  final String? pendingOfficialName;
  final String? pendingOfficialDescription;
  final String? pendingOfficialEmoji;
  final String? pendingOfficialSha256;
  final List<LocalSkill>? pendingOfficialSkills;
  final Map<String, String> pendingOfficialMetadata;

  /// Official bundled version the user explicitly rolled back from.
  final String? suppressedOfficialVersion;
  final String? remoteUpdatePolicy;
  final bool remoteSecurityReview;
  final Map<String, dynamic>? remoteExtensions;

  /// True when managed by the bundled Stroom catalog.
  final bool official;
  final String? officialCatalogId;

  /// Stable ID of the bundled built-in prompt this assistant was copied from.
  final String? builtInPromptId;

  final DateTime createdAt;
  final DateTime updatedAt;

  Assistant({
    String? id,
    required this.name,
    required this.prompt,
    this.emoji = '🤖',
    this.description = '',
    AssistantSettings? settings,
    this.modelId,
    this.defaultModelName,
    this.defaultModelId,
    this.defaultProviderName,
    this.defaultToolNames,
    this.skillIds = const [],
    this.skills = const [],
    this.previousRemoteSkills,
    this.previousRemoteSkillIds,
    this.previousRemoteMetadata,
    this.deniedSkillIds = const {},
    this.deniedToolNames = const {},
    this.deniedMcpServiceIds = const {},
    this.remoteCatalogUrl,
    this.remoteFileUrl,
    this.remoteAssistantId,
    this.remoteVersion,
    this.remoteFormat,
    this.remoteSha256,
    this.remotePromptFingerprint,
    this.remoteMetadata = const {},
    this.previousPrompt,
    this.previousRemoteVersion,
    this.previousRemotePromptFingerprint,
    this.previousRemoteSha256,
    this.previousRemoteFileUrl,
    this.previousRemoteFormat,
    this.previousRemoteName,
    this.previousRemoteDescription,
    this.previousRemoteEmoji,
    this.previousRemoteExtensions,
    this.pendingOfficialPrompt,
    this.pendingOfficialVersion,
    this.pendingOfficialName,
    this.pendingOfficialDescription,
    this.pendingOfficialEmoji,
    this.pendingOfficialSha256,
    this.pendingOfficialSkills,
    this.pendingOfficialMetadata = const {},
    this.suppressedOfficialVersion,
    this.remoteUpdatePolicy,
    this.remoteSecurityReview = false,
    this.remoteExtensions,
    this.official = false,
    this.officialCatalogId,
    this.builtInPromptId,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : id = id ?? const Uuid().v4(),
        settings = settings ?? AssistantSettings.defaults(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'prompt': prompt,
        'emoji': emoji,
        'description': description,
        'settings': settings.toMap(),
        if (modelId != null) 'modelId': modelId,
        if (defaultModelName != null && defaultModelName!.isNotEmpty)
          'defaultModelName': defaultModelName,
        if (defaultModelId != null && defaultModelId!.isNotEmpty)
          'defaultModelId': defaultModelId,
        if (defaultProviderName != null && defaultProviderName!.isNotEmpty)
          'defaultProviderName': defaultProviderName,
        // 非 null 时总是写出（含空集合）：区分"配置过但全关"与"从未配置"。
        if (defaultToolNames != null)
          'defaultToolNames': defaultToolNames!.toList(),
        if (skillIds.isNotEmpty) 'skillIds': skillIds,
        if (skills.isNotEmpty)
          'skills': skills.map((skill) => skill.toMap()).toList(),
        if (previousRemoteSkills != null)
          'previousRemoteSkills':
              previousRemoteSkills!.map((skill) => skill.toMap()).toList(),
        if (previousRemoteSkillIds != null)
          'previousRemoteSkillIds': previousRemoteSkillIds,
        if (previousRemoteMetadata != null &&
            previousRemoteMetadata!.isNotEmpty)
          'previousRemoteMetadata': previousRemoteMetadata,
        if (deniedSkillIds.isNotEmpty)
          'deniedSkillIds': deniedSkillIds.toList()..sort(),
        if (deniedToolNames.isNotEmpty)
          'deniedToolNames': deniedToolNames.toList()..sort(),
        if (deniedMcpServiceIds.isNotEmpty)
          'deniedMcpServiceIds': deniedMcpServiceIds.toList()..sort(),
        if (remoteCatalogUrl != null) 'remoteCatalogUrl': remoteCatalogUrl,
        if (remoteFileUrl != null) 'remoteFileUrl': remoteFileUrl,
        if (remoteAssistantId != null) 'remoteAssistantId': remoteAssistantId,
        if (remoteVersion != null) 'remoteVersion': remoteVersion,
        if (remoteFormat != null) 'remoteFormat': remoteFormat,
        if (remoteSha256 != null) 'remoteSha256': remoteSha256,
        if (remotePromptFingerprint != null)
          'remotePromptFingerprint': remotePromptFingerprint,
        if (remoteMetadata.isNotEmpty) 'remoteMetadata': remoteMetadata,
        if (previousPrompt != null) 'previousPrompt': previousPrompt,
        if (previousRemoteVersion != null)
          'previousRemoteVersion': previousRemoteVersion,
        if (previousRemotePromptFingerprint != null)
          'previousRemotePromptFingerprint': previousRemotePromptFingerprint,
        if (previousRemoteSha256 != null)
          'previousRemoteSha256': previousRemoteSha256,
        if (previousRemoteFileUrl != null)
          'previousRemoteFileUrl': previousRemoteFileUrl,
        if (previousRemoteFormat != null)
          'previousRemoteFormat': previousRemoteFormat,
        if (previousRemoteName != null)
          'previousRemoteName': previousRemoteName,
        if (previousRemoteDescription != null)
          'previousRemoteDescription': previousRemoteDescription,
        if (previousRemoteEmoji != null)
          'previousRemoteEmoji': previousRemoteEmoji,
        if (previousRemoteExtensions != null)
          'previousRemoteExtensions': previousRemoteExtensions,
        if (pendingOfficialPrompt != null)
          'pendingOfficialPrompt': pendingOfficialPrompt,
        if (pendingOfficialVersion != null)
          'pendingOfficialVersion': pendingOfficialVersion,
        if (pendingOfficialName != null)
          'pendingOfficialName': pendingOfficialName,
        if (pendingOfficialDescription != null)
          'pendingOfficialDescription': pendingOfficialDescription,
        if (pendingOfficialEmoji != null)
          'pendingOfficialEmoji': pendingOfficialEmoji,
        if (pendingOfficialSha256 != null)
          'pendingOfficialSha256': pendingOfficialSha256,
        if (pendingOfficialSkills != null)
          'pendingOfficialSkills':
              pendingOfficialSkills!.map((skill) => skill.toMap()).toList(),
        if (pendingOfficialMetadata.isNotEmpty)
          'pendingOfficialMetadata': pendingOfficialMetadata,
        if (suppressedOfficialVersion != null)
          'suppressedOfficialVersion': suppressedOfficialVersion,
        if (remoteUpdatePolicy != null)
          'remoteUpdatePolicy': remoteUpdatePolicy,
        if (remoteSecurityReview) 'remoteSecurityReview': true,
        if (remoteExtensions != null) 'remoteExtensions': remoteExtensions,
        if (official) 'official': true,
        if (officialCatalogId != null) 'officialCatalogId': officialCatalogId,
        if (builtInPromptId != null) 'builtInPromptId': builtInPromptId,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  /// Creates an Assistant from a map, e.g. from stored JSON.
  ///
  /// Handles legacy data that may include old `avatarType`/`avatarUrl` fields —
  /// those are ignored since emoji is the only avatar mode now.
  factory Assistant.fromMap(Map<String, dynamic> map) {
    final settingsMap = map['settings'] as Map<String, dynamic>?;
    final defaultModelNameRaw = map['defaultModelName'];
    final defaultToolsRaw = map['defaultToolNames'];
    // 字段存在（含空列表）→ 已配置；缺失 → 从未配置（null）。
    // 迁移：todowrite / todoread 已合并为单一 todowrite（读写一体），
    // 旧数据里显式配置了 todoread 的助手，把该默认偏好迁移为新工具名，
    // 避免合并后仅开启 todoread 的助手默认配置里 todo 工具静默失效。
    Set<String>? defaultToolNames;
    if (defaultToolsRaw != null) {
      defaultToolNames = defaultToolsRaw is List
          ? defaultToolsRaw.map((e) => e.toString()).toSet()
          : <String>{};
      if (defaultToolNames.remove('todoread')) {
        defaultToolNames.add('todowrite');
      }
    }
    return Assistant(
      id: map['id'] as String?,
      name: (map['name'] as String?) ?? '',
      prompt: (map['prompt'] as String?) ?? '',
      emoji: (map['emoji'] as String?) ?? '🤖',
      description: (map['description'] as String?) ?? '',
      settings: settingsMap != null
          ? AssistantSettings.fromMap(settingsMap)
          : AssistantSettings.defaults(),
      modelId: map['modelId'] as String?,
      defaultModelName:
          defaultModelNameRaw is String && defaultModelNameRaw.isNotEmpty
              ? defaultModelNameRaw
              : null,
      defaultModelId: map['defaultModelId'] as String?,
      defaultProviderName: map['defaultProviderName'] as String?,
      defaultToolNames: defaultToolNames,
      skillIds:
          (map['skillIds'] as List?)?.whereType<String>().toList() ?? const [],
      skills: (map['skills'] as List?)
              ?.whereType<Map>()
              .map((skill) =>
                  LocalSkill.fromMap(Map<String, Object?>.from(skill)))
              .toList() ??
          const [],
      previousRemoteSkills: (map['previousRemoteSkills'] as List?)
          ?.whereType<Map>()
          .map((skill) => LocalSkill.fromMap(Map<String, Object?>.from(skill)))
          .toList(),
      previousRemoteSkillIds: (map['previousRemoteSkillIds'] as List?)
          ?.whereType<String>()
          .toList(),
      previousRemoteMetadata: map['previousRemoteMetadata'] is Map
          ? Map<String, String>.from(map['previousRemoteMetadata'] as Map)
          : null,
      deniedSkillIds:
          (map['deniedSkillIds'] as List?)?.whereType<String>().toSet() ??
              const {},
      deniedToolNames:
          (map['deniedToolNames'] as List?)?.whereType<String>().toSet() ??
              const {},
      deniedMcpServiceIds:
          (map['deniedMcpServiceIds'] as List?)?.whereType<String>().toSet() ??
              const {},
      remoteCatalogUrl: map['remoteCatalogUrl'] as String?,
      remoteFileUrl: map['remoteFileUrl'] as String?,
      remoteAssistantId: map['remoteAssistantId'] as String?,
      remoteVersion: map['remoteVersion'] as String?,
      remoteFormat: map['remoteFormat'] as String?,
      remoteSha256: map['remoteSha256'] as String?,
      remotePromptFingerprint: map['remotePromptFingerprint'] as String?,
      remoteMetadata: map['remoteMetadata'] is Map
          ? Map<String, String>.from(map['remoteMetadata'] as Map)
          : const {},
      previousPrompt: map['previousPrompt'] as String?,
      previousRemoteVersion: map['previousRemoteVersion'] as String?,
      previousRemotePromptFingerprint:
          map['previousRemotePromptFingerprint'] as String?,
      previousRemoteSha256: map['previousRemoteSha256'] as String?,
      previousRemoteFileUrl: map['previousRemoteFileUrl'] as String?,
      previousRemoteFormat: map['previousRemoteFormat'] as String?,
      previousRemoteName: map['previousRemoteName'] as String?,
      previousRemoteDescription: map['previousRemoteDescription'] as String?,
      previousRemoteEmoji: map['previousRemoteEmoji'] as String?,
      previousRemoteExtensions: map['previousRemoteExtensions'] == null
          ? null
          : Map<String, dynamic>.from(map['previousRemoteExtensions'] as Map),
      pendingOfficialPrompt: map['pendingOfficialPrompt'] as String?,
      pendingOfficialVersion: map['pendingOfficialVersion'] as String?,
      pendingOfficialName: map['pendingOfficialName'] as String?,
      pendingOfficialDescription: map['pendingOfficialDescription'] as String?,
      pendingOfficialEmoji: map['pendingOfficialEmoji'] as String?,
      pendingOfficialSha256: map['pendingOfficialSha256'] as String?,
      pendingOfficialSkills: (map['pendingOfficialSkills'] as List?)
          ?.whereType<Map>()
          .map((skill) => LocalSkill.fromMap(Map<String, Object?>.from(skill)))
          .toList(),
      pendingOfficialMetadata: map['pendingOfficialMetadata'] is Map
          ? Map<String, String>.from(map['pendingOfficialMetadata'] as Map)
          : const {},
      suppressedOfficialVersion: map['suppressedOfficialVersion'] as String?,
      remoteUpdatePolicy: map['remoteUpdatePolicy'] as String?,
      remoteSecurityReview: (map['remoteSecurityReview'] as bool?) ?? false,
      remoteExtensions: map['remoteExtensions'] == null
          ? null
          : Map<String, dynamic>.from(map['remoteExtensions'] as Map),
      official: (map['official'] as bool?) ?? false,
      officialCatalogId: map['officialCatalogId'] as String?,
      builtInPromptId: map['builtInPromptId'] as String?,
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'] as String)
          : null,
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'] as String)
          : null,
    );
  }

  Assistant copyWith({
    String? id,
    String? name,
    String? prompt,
    String? emoji,
    String? description,
    AssistantSettings? settings,
    String? modelId,
    String? defaultModelName,
    bool clearDefaultModelName = false,
    String? defaultModelId,
    bool clearDefaultModelId = false,
    String? defaultProviderName,
    bool clearDefaultProviderName = false,
    Set<String>? defaultToolNames,
    bool clearDefaultToolNames = false,
    List<String>? skillIds,
    List<LocalSkill>? skills,
    List<LocalSkill>? previousRemoteSkills,
    List<String>? previousRemoteSkillIds,
    Map<String, String>? previousRemoteMetadata,
    bool clearPreviousRemoteMetadata = false,
    Set<String>? deniedSkillIds,
    Set<String>? deniedToolNames,
    Set<String>? deniedMcpServiceIds,
    String? remoteCatalogUrl,
    String? remoteFileUrl,
    String? remoteAssistantId,
    String? remoteVersion,
    bool clearRemoteVersion = false,
    bool clearRemoteSha256 = false,
    bool clearRemoteFileUrl = false,
    bool clearRemoteFormat = false,
    bool clearRemotePromptFingerprint = false,
    String? remoteFormat,
    String? remoteSha256,
    String? remotePromptFingerprint,
    Map<String, String>? remoteMetadata,
    String? previousPrompt,
    String? previousRemoteVersion,
    String? previousRemotePromptFingerprint,
    String? previousRemoteSha256,
    String? previousRemoteFileUrl,
    String? previousRemoteFormat,
    String? previousRemoteName,
    String? previousRemoteDescription,
    String? previousRemoteEmoji,
    Map<String, dynamic>? previousRemoteExtensions,
    bool clearPreviousRemoteExtensions = false,
    String? pendingOfficialPrompt,
    String? pendingOfficialVersion,
    String? pendingOfficialName,
    String? pendingOfficialDescription,
    String? pendingOfficialEmoji,
    String? pendingOfficialSha256,
    List<LocalSkill>? pendingOfficialSkills,
    Map<String, String>? pendingOfficialMetadata,
    String? suppressedOfficialVersion,
    bool clearPendingOfficialUpdate = false,
    bool clearOfficialRollbackSuppression = false,
    String? remoteUpdatePolicy,
    bool? remoteSecurityReview,
    Map<String, dynamic>? remoteExtensions,
    bool clearRemoteExtensions = false,
    bool? official,
    String? officialCatalogId,
    String? builtInPromptId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) =>
      Assistant(
        id: id ?? this.id,
        name: name ?? this.name,
        prompt: prompt ?? this.prompt,
        emoji: emoji ?? this.emoji,
        description: description ?? this.description,
        settings: settings ?? this.settings,
        modelId: modelId ?? this.modelId,
        defaultModelName: clearDefaultModelName
            ? null
            : defaultModelName ?? this.defaultModelName,
        defaultModelId:
            clearDefaultModelId ? null : defaultModelId ?? this.defaultModelId,
        defaultProviderName: clearDefaultProviderName
            ? null
            : defaultProviderName ?? this.defaultProviderName,
        defaultToolNames: clearDefaultToolNames
            ? null
            : defaultToolNames ?? this.defaultToolNames,
        skillIds: skillIds ?? this.skillIds,
        skills: skills ?? this.skills,
        previousRemoteSkills: previousRemoteSkills ?? this.previousRemoteSkills,
        previousRemoteSkillIds:
            previousRemoteSkillIds ?? this.previousRemoteSkillIds,
        previousRemoteMetadata: clearPreviousRemoteMetadata
            ? null
            : previousRemoteMetadata ?? this.previousRemoteMetadata,
        deniedSkillIds: deniedSkillIds ?? this.deniedSkillIds,
        deniedToolNames: deniedToolNames ?? this.deniedToolNames,
        deniedMcpServiceIds: deniedMcpServiceIds ?? this.deniedMcpServiceIds,
        remoteCatalogUrl: remoteCatalogUrl ?? this.remoteCatalogUrl,
        remoteFileUrl:
            clearRemoteFileUrl ? null : remoteFileUrl ?? this.remoteFileUrl,
        remoteAssistantId: remoteAssistantId ?? this.remoteAssistantId,
        remoteVersion:
            clearRemoteVersion ? null : remoteVersion ?? this.remoteVersion,
        remoteFormat:
            clearRemoteFormat ? null : remoteFormat ?? this.remoteFormat,
        remoteSha256:
            clearRemoteSha256 ? null : remoteSha256 ?? this.remoteSha256,
        remotePromptFingerprint: clearRemotePromptFingerprint
            ? null
            : remotePromptFingerprint ?? this.remotePromptFingerprint,
        remoteMetadata: remoteMetadata ?? this.remoteMetadata,
        previousPrompt: previousPrompt ?? this.previousPrompt,
        previousRemoteVersion:
            previousRemoteVersion ?? this.previousRemoteVersion,
        previousRemotePromptFingerprint: previousRemotePromptFingerprint ??
            this.previousRemotePromptFingerprint,
        previousRemoteSha256: previousRemoteSha256 ?? this.previousRemoteSha256,
        previousRemoteFileUrl:
            previousRemoteFileUrl ?? this.previousRemoteFileUrl,
        previousRemoteFormat: previousRemoteFormat ?? this.previousRemoteFormat,
        previousRemoteName: previousRemoteName ?? this.previousRemoteName,
        previousRemoteDescription:
            previousRemoteDescription ?? this.previousRemoteDescription,
        previousRemoteEmoji: previousRemoteEmoji ?? this.previousRemoteEmoji,
        previousRemoteExtensions: clearPreviousRemoteExtensions
            ? null
            : previousRemoteExtensions ?? this.previousRemoteExtensions,
        pendingOfficialPrompt: clearPendingOfficialUpdate
            ? null
            : pendingOfficialPrompt ?? this.pendingOfficialPrompt,
        pendingOfficialVersion: clearPendingOfficialUpdate
            ? null
            : pendingOfficialVersion ?? this.pendingOfficialVersion,
        pendingOfficialName: clearPendingOfficialUpdate
            ? null
            : pendingOfficialName ?? this.pendingOfficialName,
        pendingOfficialDescription: clearPendingOfficialUpdate
            ? null
            : pendingOfficialDescription ?? this.pendingOfficialDescription,
        pendingOfficialEmoji: clearPendingOfficialUpdate
            ? null
            : pendingOfficialEmoji ?? this.pendingOfficialEmoji,
        pendingOfficialSha256: clearPendingOfficialUpdate
            ? null
            : pendingOfficialSha256 ?? this.pendingOfficialSha256,
        pendingOfficialSkills: clearPendingOfficialUpdate
            ? null
            : pendingOfficialSkills ?? this.pendingOfficialSkills,
        pendingOfficialMetadata: clearPendingOfficialUpdate
            ? const {}
            : pendingOfficialMetadata ?? this.pendingOfficialMetadata,
        suppressedOfficialVersion: clearOfficialRollbackSuppression
            ? null
            : suppressedOfficialVersion ?? this.suppressedOfficialVersion,
        remoteUpdatePolicy: remoteUpdatePolicy ?? this.remoteUpdatePolicy,
        remoteSecurityReview: remoteSecurityReview ?? this.remoteSecurityReview,
        remoteExtensions: clearRemoteExtensions
            ? null
            : remoteExtensions ?? this.remoteExtensions,
        official: official ?? this.official,
        officialCatalogId: officialCatalogId ?? this.officialCatalogId,
        builtInPromptId: builtInPromptId ?? this.builtInPromptId,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  @override
  String toString() => 'Assistant(id: $id, name: $name)';
}
