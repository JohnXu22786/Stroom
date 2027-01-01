import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/mcp.dart';
import '../models/mcp_provider_group.dart';
import '../models/tts_models.dart';
import '../services/provider_model_migration.dart';

export '../models/tts_models.dart';
export '../models/mcp_provider_group.dart';

export 'provider_config_types.dart';
part 'provider_config_persistence.dart';

/// Stable identity and label for the local Google/Bing/Baidu web search group.
/// The callable tool name remains `web_search` for API and saved-tool compatibility.
const kBuiltinWebSearchEntryId = 'builtin';
const kBuiltinWebSearchEntryType = 'builtin_tool';
const kBuiltinWebSearchEntryName = 'Built-in Web Search';

/// Static read-only catalog row for local web search; it is never persisted
/// with the configurable provider entries.
ProviderEntry createBuiltinWebSearchEntry() => ProviderEntry(
      id: kBuiltinWebSearchEntryId,
      type: kBuiltinWebSearchEntryType,
      name: kBuiltinWebSearchEntryName,
    );

// ============================================================================
// 供应商条目列表状态
// ============================================================================

class ProviderEntriesState {
  final List<ProviderEntry> entries;
  final List<McpProviderGroup> mcpGroups;
  final Set<String> disabledBuiltinToolNames;

  /// False only while the notifier is reading and migrating persisted entries.
  final bool isLoaded;

  const ProviderEntriesState({
    this.entries = const [],
    this.mcpGroups = builtinMcpProviderGroups,
    this.disabledBuiltinToolNames = const {},
    this.isLoaded = true,
  });
}

class ProviderEntriesRollbackException implements Exception {
  const ProviderEntriesRollbackException();
}

bool isMcpProviderConfigEnabled(
  ProviderConfigItem config,
  List<McpProviderGroup> groups,
) {
  if (!config.enabled) return false;
  final groupId = config.groupId ?? defaultMcpGroupIdForConfig(config);
  return groups.where((group) => group.id == groupId).firstOrNull?.enabled ??
      true;
}

String defaultMcpGroupIdForConfig(ProviderConfigItem config) {
  final stableHttpToolName = config.models.isNotEmpty &&
          config.models[0].typeConfig['isHttpTool'] == true
      ? config.models[0].name
      : null;
  return defaultMcpGroupIdForProvider(
    config.providerName,
    stableHttpToolName: stableHttpToolName,
  );
}

/// Assigns stable placeholder names across all MCP configs, including disabled
/// groups, so toggling groups or reordering configs never changes tool names.
Map<String, String> mcpPlaceholderToolNamesByConfigId(
  Iterable<ProviderConfigItem> configs,
) {
  final serverNamesByConfigId = <String, String>{};
  final configIdsByBaseName = <String, List<String>>{};
  for (final config in configs) {
    final typeConfig =
        config.models.isNotEmpty ? config.models[0].typeConfig : null;
    if (typeConfig?['isHttpTool'] == true) continue;
    final serverConfig = McpServerConfig.fromProviderConfig(
      providerName: config.providerName,
      typeConfig: typeConfig,
    );
    if (serverConfig == null) continue;
    final baseName = McpServerConfig.placeholderToolName(serverConfig.name);
    serverNamesByConfigId[config.id] = serverConfig.name;
    configIdsByBaseName.putIfAbsent(baseName, () => []).add(config.id);
  }

  final namesByConfigId = <String, String>{};
  final usedNames = configIdsByBaseName.keys.toSet();
  final groupsByBaseName = configIdsByBaseName.entries.toList()
    ..sort((left, right) => left.key.compareTo(right.key));
  for (final entry in groupsByBaseName) {
    final aliasesByServerName = <String, String>{};
    final configIds = List<String>.of(entry.value)..sort();
    for (final configId in configIds) {
      final serverName = serverNamesByConfigId[configId]!;
      aliasesByServerName.putIfAbsent(serverName, () {
        if (aliasesByServerName.isEmpty && entry.key.length <= 64) {
          return entry.key;
        }
        // Long base names need the same stable config-ID suffix as later
        // collisions so every published tool name stays within 64 chars.
        return _uniqueMcpPlaceholderToolName(
          entry.key,
          configId,
          usedNames,
        );
      });
    }
    for (final configId in configIds) {
      namesByConfigId[configId] =
          aliasesByServerName[serverNamesByConfigId[configId]!]!;
    }
  }
  return namesByConfigId;
}

String _uniqueMcpPlaceholderToolName(
  String baseName,
  String configId,
  Set<String> usedNames,
) {
  final idPart = configId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final stableId = idPart.isEmpty ? 'config' : idPart;
  final baseStem = baseName.endsWith('_mcp')
      ? baseName.substring(0, baseName.length - 4)
      : baseName;
  final maxSuffixLength = stableId.length < 59 ? stableId.length : 59;
  var suffixLength = maxSuffixLength < 8 ? maxSuffixLength : 8;

  while (true) {
    final suffix = stableId.substring(stableId.length - suffixLength);
    final maxStemLength = 64 - suffix.length - 5;
    final stem = maxStemLength <= 0
        ? ''
        : baseStem.length <= maxStemLength
            ? baseStem
            : _truncateMcpToolNameStem(baseStem, maxStemLength);
    final name = '${stem}_${suffix}_mcp';
    if (usedNames.add(name)) return name;
    if (suffixLength < maxSuffixLength) {
      suffixLength += 4;
      if (suffixLength > maxSuffixLength) suffixLength = maxSuffixLength;
      continue;
    }
    for (var index = 2;; index++) {
      final indexText = index.toString();
      final suffixBudget = 58 - indexText.length;
      final duplicateSuffixLength =
          stableId.length <= suffixBudget ? stableId.length : suffixBudget;
      final duplicateSuffix =
          stableId.substring(stableId.length - duplicateSuffixLength);
      final duplicateStemLength =
          64 - duplicateSuffix.length - indexText.length - 6;
      final duplicateStem = duplicateStemLength <= 0
          ? ''
          : baseStem.length <= duplicateStemLength
              ? baseStem
              : _truncateMcpToolNameStem(baseStem, duplicateStemLength);
      final duplicateName =
          '${duplicateStem}_${duplicateSuffix}_${indexText}_mcp';
      if (usedNames.add(duplicateName)) return duplicateName;
    }
  }
}

String _truncateMcpToolNameStem(String value, int maxCodeUnits) {
  final result = StringBuffer();
  var codeUnits = 0;
  for (final rune in value.runes) {
    final runeCodeUnits = rune > 0xFFFF ? 2 : 1;
    if (codeUnits + runeCodeUnits > maxCodeUnits) break;
    result.writeCharCode(rune);
    codeUnits += runeCodeUnits;
  }
  return result.toString();
}

String? mcpProviderConfigToolName(
  ProviderConfigItem config, {
  Map<String, String>? placeholderNamesByConfigId,
}) {
  final typeConfig =
      config.models.isNotEmpty ? config.models[0].typeConfig : null;
  if (typeConfig?['isHttpTool'] == true) {
    // The provider name is editable in the settings panel. Keep matching the
    // registered HTTP handler through the model's stable built-in name.
    return switch (config.models[0].name) {
      'Brave Search' => 'brave_web_search',
      'Bocha' => 'bocha_web_search',
      'Querit' => 'querit_search',
      'Searxng' => 'searxng_search',
      _ => null,
    };
  }
  final serverConfig = McpServerConfig.fromProviderConfig(
    providerName: config.providerName,
    typeConfig: typeConfig,
  );
  if (serverConfig == null) return null;
  final stableNames =
      placeholderNamesByConfigId ?? mcpPlaceholderToolNamesByConfigId([config]);
  return stableNames[config.id];
}

/// Resolves a configured service's stable identity from its published tool
/// name. MCP placeholders and built-in HTTP tools use the configuration row
/// that owns their settings, not the enclosing provider entry.
String? mcpConfigIdForToolName(String toolName, ProviderEntriesState state) {
  final entry =
      state.entries.where((candidate) => candidate.type == 'mcp').firstOrNull;
  if (entry == null) return null;
  final placeholders = mcpPlaceholderToolNamesByConfigId(entry.configs);
  final matching = entry.configs
      .where(
        (config) =>
            mcpProviderConfigToolName(
              config,
              placeholderNamesByConfigId: placeholders,
            ) ==
            toolName,
      )
      .toList(growable: false);
  if (matching.isEmpty) return null;
  return matching
          .where(
            (config) =>
                entry.enabled &&
                isMcpProviderConfigEnabled(config, state.mcpGroups),
          )
          .firstOrNull
          ?.id ??
      matching.first.id;
}

/// Checks both the MCP master switch and the service's own group/config
/// switches for the current provider state.
bool isMcpConfigEnabledById(ProviderEntriesState state, String configId) {
  final entry =
      state.entries.where((candidate) => candidate.type == 'mcp').firstOrNull;
  if (entry == null || !entry.enabled) return false;
  final config =
      entry.configs.where((candidate) => candidate.id == configId).firstOrNull;
  return config != null && isMcpProviderConfigEnabled(config, state.mcpGroups);
}

/// Returns stable placeholder/HTTP tool names for assistant service gates.
Set<String> mcpToolNamesForConfigIds(
  ProviderEntriesState state,
  Set<String> configIds,
) {
  final entry =
      state.entries.where((candidate) => candidate.type == 'mcp').firstOrNull;
  if (entry == null || configIds.isEmpty) return const {};
  final placeholders = mcpPlaceholderToolNamesByConfigId(entry.configs);
  return entry.configs
      .where((config) => configIds.contains(config.id))
      .map(
        (config) => mcpProviderConfigToolName(
          config,
          placeholderNamesByConfigId: placeholders,
        ),
      )
      .whereType<String>()
      .toSet();
}

Set<String> disabledMcpToolNames(ProviderEntriesState state) {
  final mcpEntry =
      state.entries.where((entry) => entry.type == 'mcp').firstOrNull;
  final mcpConfigs = mcpEntry?.configs ?? const <ProviderConfigItem>[];
  final placeholderNamesByConfigId =
      mcpPlaceholderToolNamesByConfigId(mcpConfigs);
  final disabled = <String>{};
  final active = <String>{};
  for (final config in mcpConfigs) {
    final name = mcpProviderConfigToolName(
      config,
      placeholderNamesByConfigId: placeholderNamesByConfigId,
    );
    if (name == null) continue;
    (mcpEntry?.enabled == true &&
                isMcpProviderConfigEnabled(config, state.mcpGroups)
            ? active
            : disabled)
        .add(name);
  }
  disabled.removeAll(active);
  if (mcpEntry?.enabled != true ||
      state.mcpGroups
              .where((group) => group.id == builtinSearchMcpGroupId)
              .firstOrNull
              ?.enabled ==
          false) {
    disabled.add('web_search');
  }
  if (mcpEntry?.enabled != true) disabled.add('todowrite');
  disabled.addAll(state.disabledBuiltinToolNames);
  return disabled;
}

/// 供应商条目列表提供器（持久化）
final providerEntriesProvider =
    StateNotifierProvider<ProviderEntriesNotifier, ProviderEntriesState>((ref) {
  final notifier = ProviderEntriesNotifier();
  notifier._loading = notifier.load();
  return notifier;
});

class ProviderEntriesNotifier extends StateNotifier<ProviderEntriesState> {
  ProviderEntriesNotifier()
      : super(const ProviderEntriesState(isLoaded: false));

  Future<void> _loading = Future<void>.value();
  Future<void> _stateMutationQueue = Future<void>.value();
  String? _corruptProviderEntriesAwaitingBackup;
  Future<void> get ready => _loading;

  Future<void> _enqueueStateMutation(Future<void> Function() mutation) {
    final operation = _stateMutationQueue.then((_) => mutation());
    // Keep the queue usable after a caller-visible persistence failure.
    _stateMutationQueue = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  Future<void> load() async {
    var mcpGroups = builtinMcpProviderGroups;
    var disabledBuiltinToolNames = <String>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      mcpGroups = _readMcpGroups(prefs.getString('mcp_provider_groups'));
      disabledBuiltinToolNames =
          prefs.getStringList('disabled_builtin_tool_names')?.toSet() ?? {};

      // Establish a recoverable copy before any migration can rewrite this
      // key. Keep the raw value pending if the backup store is unavailable.
      await _ensureCorruptProviderEntriesBackedUp(prefs);

      // 第1步：迁移旧版 chat_configs → provider_entries
      if (_corruptProviderEntriesAwaitingBackup == null) {
        await _migrateOldChatConfigs(prefs);

        // 第2步：迁移旧版 CustomParam 缺少 type 字段的问题
        await _migrateOldCustomParams(prefs);

        // 第2.5步：迁移旧版推理参数缺少 isEffortParam 标志的问题
        await _migrateLegacyEffortParams(prefs);
      }

      // 第3步：正常加载 provider_entries
      final json = prefs.getString('provider_entries');
      if (json != null && json.isNotEmpty) {
        final List<dynamic> rawList;
        try {
          jsonDecode(json) as List;
          // Covers old settings imported after startup as well: persist IDs
          // before publishing models to selectors or task flows.
          if (_corruptProviderEntriesAwaitingBackup == null) {
            await ProviderModelMigration.migrateSettings();
          }
          rawList = jsonDecode(prefs.getString('provider_entries')!) as List;
        } catch (e) {
          // 结构性损坏（非法 JSON）：备份原始数据再回退默认预置，
          // 否则后续任意 CRUD 的 _persist 会用默认值覆盖写坏，
          // 含 API key 的原始配置不可恢复地丢失。
          debugPrint('Failed to decode provider_entries: $e');
          state = _defaultEntries(
            mcpGroups: mcpGroups,
            disabledBuiltinToolNames: disabledBuiltinToolNames,
          );
          return;
        }

        // 逐条容错解析：单条损坏（类型错误等）跳过、保留其余——
        // 对齐 conversations 的防御风格。整表回退会导致含 API key
        // 的配置静默丢失且被后续 _persist 覆盖。
        final entries = <ProviderEntry>[];
        for (final raw in rawList) {
          if (raw is! Map) {
            continue;
          }
          try {
            entries.add(ProviderEntry.fromMap(Map<String, dynamic>.from(raw)));
          } catch (e) {
            debugPrint('Skipping corrupt provider entry: $e');
          }
        }
        if (entries.isEmpty) {
          // 全部条目损坏：备份并回退默认（保留原始数据供恢复）
          state = _defaultEntries(mcpGroups: mcpGroups);
          return;
        }
        if (_corruptProviderEntriesAwaitingBackup != null) {
          // Keep readable entries available, but defer migrations and CRUD
          // writes until the original configuration has been backed up.
          state = ProviderEntriesState(
            entries: entries,
            mcpGroups: mcpGroups,
            disabledBuiltinToolNames: disabledBuiltinToolNames,
          );
          return;
        }

        // 第4步：确保 OCR 条目存在（已有用户升级时自动迁移）
        final hasOcr = entries.any((e) => e.type == 'ocr');
        if (!hasOcr) {
          entries.add(
            ProviderEntry(id: 'builtin_ocr', type: 'ocr', name: 'OCR供应商'),
          );
          await prefs.setString(
            'provider_entries',
            jsonEncode(entries.map((e) => e.toMap()).toList()),
          );
        }

        // 第5步：确保 ASR（语音识别）条目存在（已有用户升级时自动迁移）
        final hasAsr = entries.any((e) => e.type == 'asr');
        if (!hasAsr) {
          entries.add(
            ProviderEntry(id: 'builtin_asr', type: 'asr', name: '音频转写供应商'),
          );
          await prefs.setString(
            'provider_entries',
            jsonEncode(entries.map((e) => e.toMap()).toList()),
          );
        }

        // 第6步：确保 MCP 条目存在（已有用户升级时自动迁移）
        final hasMcp = entries.any((e) => e.type == 'mcp');
        if (!hasMcp) {
          entries.add(
            ProviderEntry(
              id: 'builtin_mcp',
              type: 'mcp',
              name: 'MCP供应商',
              configs: _createBuiltinMcpConfigs(),
            ),
          );
          await prefs.setString(
            'provider_entries',
            jsonEncode(entries.map((e) => e.toMap()).toList()),
          );
        } else {
          // 第7步：确保已有的 MCP 条目包含内置 MCP 配置
          await _migrateBuiltinMcpConfigs(prefs, entries);
        }

        // 第8步：确保 TTS 与 LLM 条目存在。v0 旧用户（有旧
        // chat_configs）迁移后条目集为 [migrated_llm, builtin_ocr,
        // builtin_asr, builtin_mcp]，缺少 TTS 供应商——TTS 配置 UI
        // 按 name == 'TTS供应商' 查找会直接不可用（需手动重建），
        // 与全新安装行为不一致。
        final hasTts = entries.any((e) => e.type == 'tts');
        if (!hasTts) {
          entries.add(
            ProviderEntry(id: 'builtin_tts', type: 'tts', name: 'TTS供应商'),
          );
          await prefs.setString(
            'provider_entries',
            jsonEncode(entries.map((e) => e.toMap()).toList()),
          );
        }
        final hasLlm = entries.any((e) => e.type == 'llm');
        if (!hasLlm) {
          entries.add(
            ProviderEntry(id: 'builtin_llm', type: 'llm', name: 'LLM供应商'),
          );
          await prefs.setString(
            'provider_entries',
            jsonEncode(entries.map((e) => e.toMap()).toList()),
          );
        }

        var groupAssignmentsChanged = false;
        final validGroupIds = mcpGroups.map((group) => group.id).toSet();
        for (final entry in entries.where((entry) => entry.type == 'mcp')) {
          for (final config in entry.configs) {
            if (config.groupId == null ||
                !validGroupIds.contains(config.groupId)) {
              config.groupId = defaultMcpGroupIdForConfig(config);
              groupAssignmentsChanged = true;
            }
          }
        }

        state = ProviderEntriesState(
          entries: entries,
          mcpGroups: mcpGroups,
          disabledBuiltinToolNames: disabledBuiltinToolNames,
        );
        if (groupAssignmentsChanged ||
            prefs.getString('mcp_provider_groups') !=
                jsonEncode(mcpGroups.map((group) => group.toMap()).toList())) {
          await _persist();
        }
        return;
      }
    } catch (e) {
      debugPrint('Failed to load provider entries: $e');
    }

    // 默认预置
    state = _defaultEntries(
      mcpGroups: mcpGroups,
      disabledBuiltinToolNames: disabledBuiltinToolNames,
    );
  }

  List<McpProviderGroup> _readMcpGroups(String? json) {
    final saved = <String, McpProviderGroup>{};
    if (json != null && json.isNotEmpty) {
      try {
        final rawGroups = jsonDecode(json);
        if (rawGroups is List) {
          for (final raw in rawGroups.whereType<Map>()) {
            try {
              final group = McpProviderGroup.fromMap(
                Map<String, dynamic>.from(raw),
              );
              if (group.id.isNotEmpty && group.name.trim().isNotEmpty) {
                saved[group.id] = group;
              }
            } catch (_) {
              // Skip a malformed group without losing the remaining groups.
            }
          }
        }
      } catch (e) {
        debugPrint('Failed to decode mcp_provider_groups: $e');
      }
    }

    final groups = <McpProviderGroup>[
      for (final builtin in builtinMcpProviderGroups)
        builtin.copyWith(enabled: saved[builtin.id]?.enabled ?? true),
    ];
    final builtinIds =
        builtinMcpProviderGroups.map((group) => group.id).toSet();
    groups.addAll(
      saved.values.where((group) => !builtinIds.contains(group.id)).map(
            (group) => McpProviderGroup(
              id: group.id,
              name: group.name.trim(),
              enabled: group.enabled,
            ),
          ),
    );
    return groups;
  }

  /// 默认预置条目（全新安装 / 全部损坏回退）。
  ProviderEntriesState _defaultEntries({
    List<McpProviderGroup> mcpGroups = builtinMcpProviderGroups,
    Set<String> disabledBuiltinToolNames = const {},
  }) {
    return ProviderEntriesState(
      mcpGroups: mcpGroups,
      disabledBuiltinToolNames: disabledBuiltinToolNames,
      entries: [
        ProviderEntry(id: 'builtin_tts', type: 'tts', name: 'TTS供应商'),
        ProviderEntry(id: 'builtin_llm', type: 'llm', name: 'LLM供应商'),
        ProviderEntry(id: 'builtin_ocr', type: 'ocr', name: 'OCR供应商'),
        ProviderEntry(id: 'builtin_asr', type: 'asr', name: '音频转写供应商'),
        ProviderEntry(
          id: 'builtin_mcp',
          type: 'mcp',
          name: 'MCP供应商',
          configs: _createBuiltinMcpConfigs(),
        ),
      ],
    );
  }

  /// 在列表第一个位置添加新条目
  Future<void> addFirst(ProviderEntry entry) => _enqueueStateMutation(() async {
        final updatedState = ProviderEntriesState(
          entries: [entry, ...state.entries],
          mcpGroups: state.mcpGroups,
          disabledBuiltinToolNames: state.disabledBuiltinToolNames,
        );
        await _persist(rethrowOnFailure: true, stateToPersist: updatedState);
        state = updatedState;
      });

  /// 更新条目。保留旧参数供已有调用方兼容，但持久化失败始终向调用方传播。
  Future<void> update(
    String id,
    ProviderEntry updated, {
    bool requirePersistence = true,
  }) =>
      _enqueueStateMutation(() async {
        final updatedState = ProviderEntriesState(
          entries: state.entries.map((e) => e.id == id ? updated : e).toList(),
          mcpGroups: state.mcpGroups,
          disabledBuiltinToolNames: state.disabledBuiltinToolNames,
        );
        await _persist(
          rethrowOnFailure: true,
          persistMcpGroups: false,
          stateToPersist: updatedState,
        );
        state = updatedState;
      });

  /// 删除条目
  Future<void> remove(String id) => _enqueueStateMutation(() async {
        final updatedState = ProviderEntriesState(
          entries: state.entries.where((e) => e.id != id).toList(),
          mcpGroups: state.mcpGroups,
          disabledBuiltinToolNames: state.disabledBuiltinToolNames,
        );
        await _persist(rethrowOnFailure: true, stateToPersist: updatedState);
        state = updatedState;
      });

  Future<void> addMcpGroup(McpProviderGroup group) =>
      _enqueueStateMutation(() async {
        final updatedState = ProviderEntriesState(
          entries: state.entries,
          mcpGroups: [...state.mcpGroups, group],
          disabledBuiltinToolNames: state.disabledBuiltinToolNames,
        );
        await _persist(rethrowOnFailure: true, stateToPersist: updatedState);
        state = updatedState;
      });

  Future<void> updateMcpGroup(McpProviderGroup updated) =>
      _enqueueStateMutation(() async {
        final current = state.mcpGroups
            .where((group) => group.id == updated.id)
            .firstOrNull;
        if (current == null || current.isBuiltin) return;
        final updatedState = ProviderEntriesState(
          entries: state.entries,
          mcpGroups: state.mcpGroups
              .map((group) => group.id == updated.id ? updated : group)
              .toList(),
          disabledBuiltinToolNames: state.disabledBuiltinToolNames,
        );
        await _persist(rethrowOnFailure: true, stateToPersist: updatedState);
        state = updatedState;
      });

  Future<void> setMcpGroupEnabled(String id, bool enabled) =>
      _enqueueStateMutation(() async {
        final updatedState = ProviderEntriesState(
          entries: state.entries,
          mcpGroups: state.mcpGroups
              .map((group) =>
                  group.id == id ? group.copyWith(enabled: enabled) : group)
              .toList(),
          disabledBuiltinToolNames: state.disabledBuiltinToolNames,
        );
        await _persist(rethrowOnFailure: true, stateToPersist: updatedState);
        state = updatedState;
      });

  Future<void> removeMcpGroup(String id) => _enqueueStateMutation(() async {
        final group =
            state.mcpGroups.where((item) => item.id == id).firstOrNull;
        if (group == null || group.isBuiltin) return;
        final fallbackId = id == builtinMcpServicesGroupId
            ? builtinSearchMcpGroupId
            : builtinMcpServicesGroupId;
        final entries = state.entries.map((entry) {
          if (entry.type != 'mcp' ||
              !entry.configs.any((config) => config.groupId == id)) {
            return entry;
          }
          return ProviderEntry(
            id: entry.id,
            type: entry.type,
            name: entry.name,
            enabled: entry.enabled,
            configs: entry.configs.map((config) {
              final copy = config.copy();
              if (copy.groupId == id) copy.groupId = fallbackId;
              return copy;
            }).toList(),
          );
        }).toList();
        final updatedState = ProviderEntriesState(
          entries: entries,
          mcpGroups: state.mcpGroups.where((item) => item.id != id).toList(),
          disabledBuiltinToolNames: state.disabledBuiltinToolNames,
        );
        await _persist(
          rethrowOnFailure: true,
          stateToPersist: updatedState,
        );
        state = updatedState;
      });

  Future<void> moveMcpConfigToGroup(String configId, String groupId) =>
      _enqueueStateMutation(() async {
        final entries = state.entries.map((entry) {
          if (entry.type != 'mcp' ||
              !entry.configs.any((config) => config.id == configId)) {
            return entry;
          }
          return ProviderEntry(
            id: entry.id,
            type: entry.type,
            name: entry.name,
            enabled: entry.enabled,
            configs: entry.configs.map((config) {
              final copy = config.copy();
              if (copy.id == configId) copy.groupId = groupId;
              return copy;
            }).toList(),
          );
        }).toList();
        final updatedState = ProviderEntriesState(
          entries: entries,
          mcpGroups: state.mcpGroups,
          disabledBuiltinToolNames: state.disabledBuiltinToolNames,
        );
        await _persist(rethrowOnFailure: true, stateToPersist: updatedState);
        state = updatedState;
      });

  Future<void> setBuiltinToolEnabled(String name, bool enabled) =>
      _enqueueStateMutation(() async {
        final disabled = Set<String>.of(state.disabledBuiltinToolNames);
        if (enabled) {
          disabled.remove(name);
        } else {
          disabled.add(name);
        }
        final updatedState = ProviderEntriesState(
          entries: state.entries,
          mcpGroups: state.mcpGroups,
          disabledBuiltinToolNames: disabled,
        );
        await _persist(rethrowOnFailure: true, stateToPersist: updatedState);
        state = updatedState;
      });
}
