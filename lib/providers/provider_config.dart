import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../ai_gateway/ai_gateway.dart';
import '../models/mcp.dart';
import '../models/mcp_provider_group.dart';
import '../models/llm_account.dart';
import '../models/tts_models.dart';
import '../services/llm_account_migration_service.dart';
import '../services/llm_model_group_provider.dart';
import '../services/llm_credential_store.dart';
import '../services/provider_credential_resolution.dart';
import '../services/provider_model_migration.dart';
import '../services/data_migration_service.dart';

export '../models/tts_models.dart';
export '../models/mcp_provider_group.dart';

export 'provider_config_types.dart';
export '../services/api_protocol_config.dart';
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

  /// False only while the notifier is reading and migrating persisted entries.
  final bool isLoaded;
  final bool llmCredentialMigrationUnavailable;
  final bool llmModelGroupCatalogUnavailable;

  const ProviderEntriesState({
    this.entries = const [],
    this.mcpGroups = builtinMcpProviderGroups,
    this.isLoaded = true,
    this.llmCredentialMigrationUnavailable = false,
    this.llmModelGroupCatalogUnavailable = false,
  });

  ProviderEntriesState copyWith({
    List<ProviderEntry>? entries,
    List<McpProviderGroup>? mcpGroups,
  }) =>
      ProviderEntriesState(
        entries: entries ?? this.entries,
        mcpGroups: mcpGroups ?? this.mcpGroups,
        isLoaded: isLoaded,
        llmCredentialMigrationUnavailable: llmCredentialMigrationUnavailable,
        llmModelGroupCatalogUnavailable: llmModelGroupCatalogUnavailable,
      );
}

/// Removes legacy selector rows when their account is explicitly deleted.
/// OCR rows keep a source config ID so stale Task Flow inputs cannot recreate
/// the deleted account and credential.
ProviderEntriesState removeLegacyLlmAccountSourceConfigs(
  ProviderEntriesState state,
  LlmAccount account,
) =>
    removeLegacyLlmAccountSourceConfigsById(
      state,
      accountId: account.id,
      endpointConfig: account.endpointConfig,
    );

/// Account-management UI adapter that only needs the safe account identifier
/// and legacy OCR source marker exposed through the Gateway contract.
ProviderEntriesState removeLegacyLlmAccountSourceConfigsById(
  ProviderEntriesState state, {
  required String accountId,
  required Map<String, dynamic> endpointConfig,
}) {
  final legacyOcrConfigId = endpointConfig['legacyOcrProviderConfigId'];
  var changed = false;
  final entries = state.entries.map((entry) {
    final configs = entry.configs.where((config) {
      final removeLlmSource = entry.type == 'llm' && config.id == accountId;
      final removeOcrSource = legacyOcrConfigId is String &&
          legacyOcrConfigId.isNotEmpty &&
          entry.type == 'ocr' &&
          config.id == legacyOcrConfigId;
      return !(removeLlmSource || removeOcrSource);
    }).toList(growable: false);
    if (configs.length == entry.configs.length) return entry;
    changed = true;
    return ProviderEntry(
      id: entry.id,
      type: entry.type,
      name: entry.name,
      enabled: entry.enabled,
      legacyFields: entry.legacyFields,
      configs: configs,
    );
  }).toList(growable: false);
  if (!changed) return state;
  return ProviderEntriesState(
    entries: entries,
    mcpGroups: state.mcpGroups,
    isLoaded: state.isLoaded,
    llmCredentialMigrationUnavailable: state.llmCredentialMigrationUnavailable,
    llmModelGroupCatalogUnavailable: state.llmModelGroupCatalogUnavailable,
  );
}

bool isMcpProviderConfigEnabled(
  ProviderConfigItem config,
  List<McpProviderGroup> groups,
) {
  final groupId = config.groupId ?? defaultMcpGroupIdForConfig(config);
  final groupEnabled =
      groups.where((group) => group.id == groupId).firstOrNull?.enabled ?? true;
  return config.enabled && groupEnabled;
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
        return _uniqueMcpPlaceholderToolName(entry.key, configId, usedNames);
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
      final duplicateSuffix = stableId.substring(
        stableId.length - duplicateSuffixLength,
      );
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

Set<String> disabledMcpToolNames(ProviderEntriesState state) {
  final mcpEntry =
      state.entries.where((entry) => entry.type == 'mcp').firstOrNull;
  final mcpConfigs = mcpEntry?.configs ?? const <ProviderConfigItem>[];
  final placeholderNamesByConfigId = mcpPlaceholderToolNamesByConfigId(
    mcpConfigs,
  );
  final disabled = <String>{};
  final active = <String>{};
  for (final config in mcpConfigs) {
    final name = mcpProviderConfigToolName(
      config,
      placeholderNamesByConfigId: placeholderNamesByConfigId,
    );
    if (name == null) continue;
    (isMcpProviderConfigEnabled(config, state.mcpGroups) ? active : disabled)
        .add(name);
  }
  disabled.removeAll(active);
  if (state.mcpGroups
          .where((group) => group.id == builtinSearchMcpGroupId)
          .firstOrNull
          ?.enabled ==
      false) {
    disabled.add('web_search');
  }
  return disabled;
}

/// 供应商条目列表提供器（持久化）
final providerEntriesProvider =
    StateNotifierProvider<ProviderEntriesNotifier, ProviderEntriesState>((ref) {
  final notifier = ProviderEntriesNotifier();
  notifier.load();
  return notifier;
});

class ProviderEntriesNotifier extends StateNotifier<ProviderEntriesState> {
  static const _credentialIndexKey = 'provider_credential_accounts';
  final LlmCredentialStore _credentialStore;
  final Future<AiGatewayFacade> Function() _gatewayFactory;
  bool _providerEntriesSourceUnreadable = false;
  bool _reloadBeforeNextMutation = false;
  bool _lastLoadSucceeded = false;
  int _providerEntriesSourceConflictGeneration = 0;
  final Map<String, String> _conflictedEntryUpdateFingerprints = {};
  String? _loadedProviderEntriesSourceJson;
  static Future<void> _credentialIndexTail = Future<void>.value();

  ProviderEntriesNotifier({
    LlmCredentialStore? credentialStore,
    Future<AiGatewayFacade> Function()? gatewayFactory,
  })  : _credentialStore = credentialStore ?? PlatformLlmCredentialStore(),
        _gatewayFactory = gatewayFactory ?? AiGateway.createPlatform,
        super(const ProviderEntriesState(isLoaded: false));

  Future<void> _loading = Future<void>.value();
  Future<void> _mutationTail = Future<void>.value();
  Future<void> get ready => _loading;

  Future<void> _runMutation(Future<void> Function() mutation) {
    final run = _mutationTail.then((_) => mutation());
    // A failed write must not prevent later mutations from being attempted.
    _mutationTail = run.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return run;
  }

  Future<void> load() {
    final loading = _load();
    _loading = loading;
    return loading;
  }

  Future<void> _load() async {
    _lastLoadSucceeded = false;
    _providerEntriesSourceUnreadable = false;
    _loadedProviderEntriesSourceJson = null;
    var mcpGroups = builtinMcpProviderGroups;
    var llmModelGroupCatalogUnavailable = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      mcpGroups = _readMcpGroups(prefs.getString('mcp_provider_groups'));

      // 第1步：迁移旧版 chat_configs → provider_entries
      await _migrateOldChatConfigs(prefs);

      // Back up and remove corrupt rows before the field migrations below
      // rewrite provider_entries and could otherwise drop those rows.
      var json = prefs.getString('provider_entries');
      if (json != null && json.isNotEmpty) {
        try {
          json = await _recoverCorruptProviderEntries(prefs, json);
        } catch (_) {
          _providerEntriesSourceUnreadable = true;
          _reloadBeforeNextMutation = true;
          if (!mounted) return;
          state = _defaultEntries(mcpGroups: mcpGroups);
          return;
        }
        if (json == null) {
          _providerEntriesSourceUnreadable = false;
          _reloadBeforeNextMutation = false;
          _loadedProviderEntriesSourceJson = null;
          if (!mounted) return;
          state = _defaultEntries(mcpGroups: mcpGroups);
          _lastLoadSucceeded = true;
          return;
        }
      }

      // 第2步：迁移旧版 CustomParam 缺少 type 字段的问题
      await _migrateOldCustomParams(prefs);

      // 第2.5步：迁移旧版推理参数缺少 isEffortParam 标志的问题
      await _migrateLegacyEffortParams(prefs);

      // 第3步：正常加载 provider_entries
      json = prefs.getString('provider_entries');
      if (json != null && json.isNotEmpty) {
        final List<dynamic> rawList;
        var credentialMigrationUnavailable = false;
        var sourceForLoad = json;
        String? providerEntriesJsonForLoad = json;
        try {
          jsonDecode(json) as List;
          // Stage stable IDs so a later secure-storage failure cannot leave
          // provider_entries partly migrated before credentials are safe.
          final modelMigratedJson =
              await ProviderModelMigration.migrateSettingsContent(json);
          sourceForLoad = modelMigratedJson;
          try {
            await LlmAccountMigrationService(
              preferences: _SharedPreferencesLlmAccountPreferences(prefs),
              credentialStore: _credentialStore,
            ).migrate(
              sourceProviderEntriesJson: modelMigratedJson,
              expectedStoredProviderEntriesJson: json,
            );
          } on LlmAccountMigrationException {
            _reloadBeforeNextMutation = true;
            debugPrint(
              'Secure credential migration is unavailable; legacy LLM settings are preserved.',
            );
            final currentSource = prefs.getString('provider_entries');
            if (currentSource == null || currentSource.isEmpty) {
              if (!mounted) return;
              state = ProviderEntriesState(
                isLoaded: false,
                mcpGroups: mcpGroups,
              );
              return;
            }
            if (currentSource != json) {
              try {
                sourceForLoad =
                    await ProviderModelMigration.migrateSettingsContent(
                  currentSource,
                );
              } catch (_) {
                if (!mounted) return;
                state = ProviderEntriesState(
                  isLoaded: false,
                  mcpGroups: mcpGroups,
                );
                return;
              }
            }
            providerEntriesJsonForLoad = currentSource;
            if (!_canServeLegacyProviderEntries(sourceForLoad, prefs)) {
              if (!mounted) return;
              state = ProviderEntriesState(
                isLoaded: false,
                mcpGroups: mcpGroups,
              );
              return;
            }
            // The legacy source is still authoritative and has no secure
            // references to hydrate. Keep it readable for settings and
            // existing model selectors, but do not let a later edit persist
            // it until secure migration can be retried successfully.
            credentialMigrationUnavailable = true;
          }
          if (credentialMigrationUnavailable) {
            rawList = jsonDecode(sourceForLoad) as List;
          } else {
            providerEntriesJsonForLoad = prefs.getString('provider_entries');
            if (providerEntriesJsonForLoad == null) {
              throw StateError('Provider settings disappeared during load.');
            }
            rawList = jsonDecode(providerEntriesJsonForLoad) as List;
          }
        } catch (_) {
          _providerEntriesSourceUnreadable = true;
          // 结构性损坏（非法 JSON）：备份原始数据再回退默认预置，
          // 否则后续任意 CRUD 的 _persist 会用默认值覆盖写坏，
          // 含 API key 的原始配置不可恢复地丢失。
          debugPrint('Failed to decode provider entries.');
          await _backupCorruptProviderEntries(prefs, json);
          if (!mounted) return;
          state = _defaultEntries(mcpGroups: mcpGroups);
          return;
        }

        // 逐条容错解析：单条损坏（类型错误等）跳过、保留其余——
        // 对齐 conversations 的防御风格。整表回退会导致含 API key
        // 的配置静默丢失且被后续 _persist 覆盖。
        final entries = <ProviderEntry>[];
        for (final raw in rawList) {
          if (raw is! Map) {
            _providerEntriesSourceUnreadable = true;
            continue;
          }
          try {
            entries.add(ProviderEntry.fromMap(Map<String, dynamic>.from(raw)));
          } catch (_) {
            _providerEntriesSourceUnreadable = true;
            debugPrint('Skipping a corrupt provider entry.');
          }
        }
        if (entries.isEmpty) {
          _providerEntriesSourceUnreadable = true;
          // 全部条目损坏：备份并回退默认（保留原始数据供恢复）
          await _backupCorruptProviderEntries(prefs, json);
          if (!mounted) return;
          state = _defaultEntries(mcpGroups: mcpGroups);
          return;
        }

        await _hydrateLlmCredentials(entries);

        // 第4步：确保 OCR 条目存在（已有用户升级时自动迁移）
        var entriesChanged = false;
        final hasOcr = entries.any((e) => e.type == 'ocr');
        if (!hasOcr) {
          entries.add(
            ProviderEntry(id: 'builtin_ocr', type: 'ocr', name: 'OCR供应商'),
          );
          entriesChanged = true;
        }

        // 第5步：确保 ASR（语音识别）条目存在（已有用户升级时自动迁移）
        final hasAsr = entries.any((e) => e.type == 'asr');
        if (!hasAsr) {
          entries.add(
            ProviderEntry(id: 'builtin_asr', type: 'asr', name: '音频转写供应商'),
          );
          entriesChanged = true;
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
          entriesChanged = true;
        } else {
          // 第7步：确保已有的 MCP 条目包含内置 MCP 配置
          entriesChanged =
              await _migrateBuiltinMcpConfigs(entries) || entriesChanged;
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
          entriesChanged = true;
        }
        final hasLlm = entries.any((e) => e.type == 'llm');
        if (!hasLlm) {
          entries.add(
            ProviderEntry(id: 'builtin_llm', type: 'llm', name: 'LLM供应商'),
          );
          entriesChanged = true;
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

        try {
          await _appendLlmModelGroupConfigs(entries);
        } catch (_) {
          // The account/group catalog is an optional selector overlay. Keep
          // existing provider settings readable when that separate catalog is
          // damaged; the failed migration still gates mutations on a reload.
          debugPrint('Failed to load LLM model groups for model selectors.');
          llmModelGroupCatalogUnavailable = true;
        }
        _loadedProviderEntriesSourceJson = providerEntriesJsonForLoad;
        if (!mounted) return;
        state = ProviderEntriesState(
          entries: entries,
          mcpGroups: mcpGroups,
          llmCredentialMigrationUnavailable: credentialMigrationUnavailable,
          llmModelGroupCatalogUnavailable: llmModelGroupCatalogUnavailable,
        );
        _reloadBeforeNextMutation = credentialMigrationUnavailable;
        if (entriesChanged ||
            groupAssignmentsChanged ||
            prefs.getString('mcp_provider_groups') !=
                jsonEncode(mcpGroups.map((group) => group.toMap()).toList())) {
          if (!credentialMigrationUnavailable) await _persist();
        }
        _lastLoadSucceeded = !_reloadBeforeNextMutation;
        return;
      }
      _loadedProviderEntriesSourceJson = json;
    } catch (_) {
      _providerEntriesSourceUnreadable = true;
      _reloadBeforeNextMutation = true;
      if (!mounted) return;
      state = ProviderEntriesState(isLoaded: false, mcpGroups: mcpGroups);
      return;
    }

    // 默认预置
    final defaultState = _defaultEntries(mcpGroups: mcpGroups);
    try {
      await _appendLlmModelGroupConfigs(defaultState.entries);
    } catch (_) {
      debugPrint('Failed to load LLM model groups for model selectors.');
      llmModelGroupCatalogUnavailable = true;
    }
    if (!mounted) return;
    state = ProviderEntriesState(
      entries: defaultState.entries,
      mcpGroups: defaultState.mcpGroups,
      isLoaded: defaultState.isLoaded,
      llmModelGroupCatalogUnavailable: llmModelGroupCatalogUnavailable,
    );
    if (!_providerEntriesSourceUnreadable) {
      _reloadBeforeNextMutation = false;
    }
    _lastLoadSucceeded =
        !_providerEntriesSourceUnreadable && !_reloadBeforeNextMutation;
  }

  Future<void> _reloadBeforeMutationIfNeeded() async {
    if (_reloadBeforeNextMutation) {
      await load();
      if (!_lastLoadSucceeded) {
        throw StateError('Provider settings must be reloaded before editing.');
      }
      _reloadBeforeNextMutation = false;
    }
    if (!state.isLoaded) {
      throw StateError('Provider settings are unavailable.');
    }
  }

  Future<void> _appendLlmModelGroupConfigs(
    List<ProviderEntry> entries,
  ) async {
    final gateway = await _gatewayFactory();
    final accountManagement = gateway.accountManagement;
    final accounts = await accountManagement.listAccounts();
    final groups = await accountManagement.listModelGroups();

    var llmEntryIndex = entries.indexWhere((entry) => entry.type == 'llm');
    if (llmEntryIndex < 0 && groups.isEmpty) return;
    if (llmEntryIndex < 0) {
      entries.add(
        ProviderEntry(id: 'builtin_llm', type: 'llm', name: 'LLM供应商'),
      );
    }
    llmEntryIndex = entries.indexWhere((entry) => entry.type == 'llm');
    final entry = entries[llmEntryIndex];
    final realConfigs = markUnsupportedGatewayLlmConfigs(
      entry.configs.where((config) => !isLlmModelGroupProviderConfig(config)),
      accounts,
      providerCatalog: gateway.providerCatalog,
    );
    final groupConfigs = buildGatewayModelGroupProviderConfigs(
      accounts: accounts,
      groups: groups,
      providerCatalog: gateway.providerCatalog,
    );
    entries[llmEntryIndex] = ProviderEntry(
      id: entry.id,
      type: entry.type,
      name: entry.name,
      enabled: entry.enabled,
      legacyFields: entry.legacyFields,
      configs: [...realConfigs, ...groupConfigs],
    );
  }

  Future<void> _setStateAndPersist(ProviderEntriesState next) async {
    await _persist(rethrowOnFailure: true, stateToPersist: next);
    state = next;
  }

  Future<void> _hydrateLlmCredentials(List<ProviderEntry> entries) async {
    for (final entry in entries) {
      for (final config in entry.configs) {
        final reference = config.credentialRef;
        if (reference == null) continue;
        if (entry.type != 'llm') {
          final origin = _providerOrigin(config.host);
          if (origin == null ||
              origin != config.typeConfig['credentialOrigin'] ||
              !await _credentialReferenceUsable(config, entries: entries)) {
            continue;
          }
        }
        try {
          config.key = await _credentialStore.read(reference) ?? '';
        } on LlmCredentialStoreException {
          debugPrint('Secure credential storage is unavailable.');
          rethrow;
        }
      }
    }
  }

  /// Saves an OCR/ASR/TTS credential in secure storage before publishing its
  /// reference in preferences. A failed preference write restores the prior
  /// secure value so the configuration never points at a missing secret.
  Future<ProviderConfigItem> saveServiceCredential({
    required String entryId,
    required ProviderConfigItem config,
    required String secret,
    required String connectorType,
    required bool allowUntrustedDestination,
  }) async {
    if (secret.isEmpty) throw ArgumentError.value(secret, 'secret');
    final current = _findEntry(entryId);
    if (!const {'ocr', 'asr', 'tts'}.contains(current.type)) {
      throw StateError('Credentials can only be saved for OCR, ASR, or TTS.');
    }
    final updated = config.copy();
    final reference =
        updated.credentialRef ?? 'provider_credential_${const Uuid().v4()}';
    if (connectorType.trim().isEmpty) {
      throw ArgumentError.value(connectorType, 'connectorType');
    }
    final currentConnector =
        updated.typeConfig['credentialConnector'] as String?;
    if (updated.credentialRef != null && currentConnector != null &&
        currentConnector.toLowerCase() != connectorType.trim().toLowerCase()) {
      throw StateError('A shared credential cannot change connector type.');
    }
    final origin = _providerOrigin(updated.host);
    if (origin == null) throw const FormatException('Invalid service URL.');
    if (!allowUntrustedDestination) {
      throw StateError('Explicit approval is required for this destination.');
    }
    final previous = await _credentialStore.read(reference);
    if (previous != null &&
        previous != secret &&
        await _hasOtherCredentialOwner(reference, entryId, updated.id)) {
      throw StateError(
        'This credential is shared. Use the explicit rotation action.',
      );
    }
    final previousIndex = _readCredentialIndex(
      (await SharedPreferences.getInstance()).getString(_credentialIndexKey),
    )[reference];
    await _credentialStore.write(reference, secret);
    try {
      await _registerCredential(reference, connectorType, origin);
      updated.credentialRef = reference;
      updated.key = '';
      updated.typeConfig = {
        ...updated.typeConfig,
        'credentialOrigin': origin,
        'credentialConnector': connectorType.trim().toLowerCase(),
        'credentialConnectorType': connectorType.trim().toLowerCase(),
        'credentialOwnerType':
            updated.typeConfig['credentialOwnerType'] ?? 'service',
      };
      await _replaceConfig(current, updated);
      return updated;
    } catch (_) {
      await _setCredentialIndex(reference, previousIndex);
      if (previous == null) {
        await _credentialStore.delete(reference);
      } else {
        await _credentialStore.write(reference, previous);
      }
      rethrow;
    }
  }

  /// Explicitly rotates a service-owned secret. Shared references require an
  /// explicit confirmation because every linked consumer sees the new key.
  Future<void> rotateServiceCredential({
    required String entryId,
    required String configId,
    required String secret,
    required bool confirmSharedRotation,
  }) async {
    if (secret.isEmpty) throw ArgumentError.value(secret, 'secret');
    final entry = _findEntry(entryId);
    final config = entry.configs
        .where((candidate) => candidate.id == configId)
        .firstOrNull;
    final reference = config?.credentialRef;
    if (config == null || reference == null ||
        config.typeConfig['credentialOwnerType'] != 'service' ||
        !await _credentialReferenceUsable(config)) {
      throw StateError('Service credential is unavailable.');
    }
    if (await _hasOtherCredentialOwner(reference, entryId, configId) &&
        !confirmSharedRotation) {
      throw StateError(
        'Explicit confirmation is required to rotate a shared credential.',
      );
    }
    final previous = await _credentialStore.read(reference);
    if (previous == null) throw StateError('Credential is unavailable.');
    try {
      await _credentialStore.write(reference, secret);
      if (await _credentialStore.read(reference) != secret) {
        throw StateError('Credential rotation could not be verified.');
      }
    } catch (_) {
      await _credentialStore.write(reference, previous);
      rethrow;
    }
  }

  Future<bool> _hasOtherCredentialOwner(
    String reference,
    String currentEntryId,
    String currentConfigId,
  ) async {
    final hasServiceOwner = state.entries.any(
      (entry) => entry.configs.any(
        (config) => config.credentialRef == reference &&
            (entry.id != currentEntryId || config.id != currentConfigId),
      ),
    );
    if (hasServiceOwner) return true;
    final gateway = await _gatewayFactory();
    return (await gateway.accountManagement.listAccounts())
        .any((account) => account.credentialRef == reference);
  }

  /// Adds a new service credential and config atomically. The user-entered
  /// provider label remains presentation data; connector identity is explicit.
  Future<ProviderConfigItem> addServiceCredential({
    required String entryId,
    required ProviderConfigItem config,
    required String connectorType,
    required String secret,
    required bool allowUntrustedDestination,
  }) async {
    if (secret.isEmpty || connectorType.trim().isEmpty) {
      throw ArgumentError('A connector type and credential are required.');
    }
    final entry = _findEntry(entryId);
    if (!const {'ocr', 'asr', 'tts'}.contains(entry.type) ||
        entry.configs.any((item) => item.id == config.id)) {
      throw StateError('Cannot add this provider configuration.');
    }
    final origin = _providerOrigin(config.host);
    if (origin == null) throw const FormatException('Invalid service URL.');
    if (!allowUntrustedDestination) {
      throw StateError('Explicit approval is required for this destination.');
    }
    final reference = 'provider_credential_${const Uuid().v4()}';
    final previousIndex = _readCredentialIndex(
      (await SharedPreferences.getInstance()).getString(_credentialIndexKey),
    )[reference];
    await _credentialStore.write(reference, secret);
    try {
      await _registerCredential(reference, connectorType, origin);
      final saved = config.copy()
        ..credentialRef = reference
        ..key = ''
        ..typeConfig = {
          ...config.typeConfig,
          'credentialOrigin': origin,
          'credentialConnector': connectorType.trim().toLowerCase(),
          'credentialConnectorType': connectorType.trim().toLowerCase(),
          'credentialOwnerType': 'service',
        };
      await update(
        entryId,
        ProviderEntry(
          id: entry.id,
          type: entry.type,
          name: entry.name,
          enabled: entry.enabled,
          legacyFields: entry.legacyFields,
          configs: [...entry.configs, saved],
        ),
        requirePersistence: true,
      );
      return saved;
    } catch (_) {
      await _setCredentialIndex(reference, previousIndex);
      await _credentialStore.delete(reference);
      rethrow;
    }
  }

  /// Shares a credential reference with another supported service. The target
  /// origin is captured at link time and must be explicitly approved when it
  /// differs from the source origin. OAuth and non-key credentials are never
  /// shared by this API.
  Future<ProviderConfigItem> linkServiceCredential({
    required String entryId,
    required ProviderConfigItem config,
    required String sourceReference,
    required String sourceConnector,
    required String targetConnectorType,
    required bool allowDifferentOrigin,
  }) async {
    final entry = _findEntry(entryId);
    if (!const {'ocr', 'asr', 'tts'}.contains(entry.type)) {
      throw StateError('Credentials can only be linked to OCR, ASR, or TTS.');
    }
    if (sourceConnector.trim().toLowerCase() !=
        targetConnectorType.trim().toLowerCase()) {
      throw StateError('Credential connector types do not match.');
    }
    final origin = _providerOrigin(config.host);
    if (origin == null) throw const FormatException('Invalid service URL.');
    final account = await _findApiKeyAccount(sourceReference, sourceConnector);
    final sourceOrigin = _providerOrigin(_accountOrigin(account));
    if (sourceOrigin == null) {
      throw StateError('Credential origin is unavailable.');
    }
    if (origin != sourceOrigin && !allowDifferentOrigin) {
      throw StateError('Explicit approval is required for this destination.');
    }
    if (await _credentialStore.read(sourceReference) == null) {
      throw StateError('Credential is unavailable.');
    }
    final updated = config.copy();
    updated.credentialRef = sourceReference;
    updated.key = '';
    updated.typeConfig = {
      ...updated.typeConfig,
      'credentialOrigin': origin,
      'credentialConnector': sourceConnector.trim().toLowerCase(),
      'credentialConnectorType': sourceConnector.trim().toLowerCase(),
      'credentialOwnerType': 'account',
    };
    await _replaceConfig(entry, updated);
    return updated;
  }

  /// Lists compatible, ready LLM accounts for the add-service reuse picker.
  /// The result contains account metadata only; secrets stay in secure storage.
  Future<List<AiGatewayAccount>> eligibleServiceCredentialAccounts({
    required String entryId,
    required ProviderConfigItem target,
    required String targetConnectorType,
  }) async {
    final entry = _findEntry(entryId);
    if (!const {'ocr', 'asr', 'tts'}.contains(entry.type)) return const [];
    final gateway = await _gatewayFactory();
    final attached = entry.configs
        .map((config) => config.credentialRef)
        .toSet();
    final eligible = <AiGatewayAccount>[];
    for (final account in await gateway.accountManagement.listAccounts()) {
      final reference = account.credentialRef;
      if (account.authType != 'api_key' ||
          account.status != AiGatewayAccountStatus.ready ||
          reference == null ||
          attached.contains(reference) ||
          account.connectorType.toLowerCase() !=
              targetConnectorType.trim().toLowerCase()) {
        continue;
      }
      // A stale ready status can outlive deletion from secure storage. Keep
      // these unavailable references out of the picker itself.
      if (await _credentialStore.read(reference) == null) continue;
      eligible.add(account);
    }
    return eligible;
  }

  /// Links a service to a credential already used by another service. Only
  /// API-key references of the exact same connector type are accepted.
  Future<ProviderConfigItem> linkServiceToService({
    required String entryId,
    required ProviderConfigItem config,
    required String sourceEntryId,
    required String sourceConfigId,
    required bool allowDifferentOrigin,
  }) async {
    final targetEntry = _findEntry(entryId);
    final sourceEntry = _findEntry(sourceEntryId);
    if (!const {'ocr', 'asr', 'tts'}.contains(targetEntry.type) ||
        !const {'ocr', 'asr', 'tts'}.contains(sourceEntry.type)) {
      throw StateError('Credentials can only be linked between services.');
    }
    final source = sourceEntry.configs
        .where((item) => item.id == sourceConfigId)
        .firstOrNull;
    if (source == null ||
        source.credentialRef == null ||
        source.enabled == false) {
      throw StateError('Source credential is unavailable.');
    }
    final sourceConnector = source.typeConfig['credentialConnector'] as String?;
    final targetConnector =
        config.typeConfig['credentialConnectorType'] as String?;
    if (sourceConnector == null ||
        targetConnector == null ||
        sourceConnector.toLowerCase() != targetConnector.toLowerCase()) {
      throw StateError('Credential connector types do not match.');
    }
    final sourceOrigin = _providerOrigin(source.host);
    final targetOrigin = _providerOrigin(config.host);
    if (sourceOrigin == null || targetOrigin == null) {
      throw const FormatException('Invalid service URL.');
    }
    if (source.typeConfig['credentialOrigin'] != sourceOrigin) {
      throw StateError(
        'Source credential is not approved for its destination.',
      );
    }
    if (!await _credentialReferenceUsable(source)) {
      throw StateError('Source credential is unavailable.');
    }
    if (sourceOrigin != targetOrigin && !allowDifferentOrigin) {
      throw StateError('Explicit approval is required for this destination.');
    }
    if (await _credentialStore.read(source.credentialRef!) == null) {
      throw StateError('Credential is unavailable.');
    }
    final updated = config.copy()
      ..credentialRef = source.credentialRef
      ..key = ''
      ..typeConfig = {
        ...config.typeConfig,
        'credentialOrigin': targetOrigin,
        'credentialConnector': sourceConnector.toLowerCase(),
        'credentialConnectorType': sourceConnector.toLowerCase(),
        'credentialOwnerType': source.typeConfig['credentialOwnerType'],
      };
    await _replaceConfig(targetEntry, updated);
    return updated;
  }

  /// Links a secure service key to an existing, compatible LLM API-key
  /// account. The Gateway validates connector and origin again at save time.
  Future<AiGatewayAccount> linkServiceCredentialToLlmAccount({
    required String accountId,
    required String sourceEntryId,
    required String sourceConfigId,
    required bool allowDifferentOrigin,
  }) async {
    final sourceEntry = _findEntry(sourceEntryId);
    if (!const {'ocr', 'asr', 'tts'}.contains(sourceEntry.type)) {
      throw StateError('Only service credentials can be linked to LLM.');
    }
    final source = sourceEntry.configs
        .where((config) => config.id == sourceConfigId)
        .firstOrNull;
    final reference = source?.credentialRef;
    if (source == null || reference == null || !source.enabled ||
        _providerOrigin(source.host) == null) {
      throw StateError('Source credential is unavailable.');
    }
    if (!await _credentialReferenceUsable(source)) {
      throw StateError('Source credential is unavailable.');
    }
    final gateway = await _gatewayFactory();
    final accounts = await gateway.accountManagement.listAccounts();
    final account = accounts.where((item) => item.id == accountId).firstOrNull;
    if (account == null || account.authType != 'api_key' ||
        account.connectorType.toLowerCase() !=
            (source.typeConfig['credentialConnector'] as String? ?? '')) {
      throw StateError('Compatible LLM account was not found.');
    }
    return gateway.accountManagement.linkCredentialReference(
      accountId: accountId,
      credentialRef: reference,
      allowDifferentOrigin: allowDifferentOrigin,
    );
  }

  /// Resolves the key only into an ephemeral config used by a service call.
  /// Persisted entries retain only credentialRef and the approved origin.
  Future<ProviderConfigItem> resolveServiceCredential(
    String entryId,
    String configId,
  ) async {
    final entry = _findEntry(entryId);
    final config = entry.configs
        .where((item) => item.id == configId)
        .firstOrNull;
    if (config == null) throw StateError('Provider configuration not found.');
    final reference = config.credentialRef;
    if (reference == null) return config.copy();
    final origin = _providerOrigin(config.host);
    if (origin == null ||
        config.typeConfig['credentialOrigin'] != origin ||
        config.typeConfig['credentialConnector'] == null) {
      throw StateError('Credential is not approved for this destination.');
    }
    if (!await _credentialReferenceUsable(config)) {
      throw StateError('Linked credential is unavailable.');
    }
    final secret = await resolveProviderCredential(
      reference: reference,
      host: config.host,
      approvedOrigin: config.typeConfig['credentialOrigin'] as String,
      connectorType: config.typeConfig['credentialConnector'] as String,
      ownerType: config.typeConfig['credentialOwnerType'] as String? ?? '',
      credentialStore: _credentialStore,
      gatewayFactory: _gatewayFactory,
    );
    return config.copy()..key = secret;
  }

  Future<ProviderConfigItem> resolveServiceConfig(
    ProviderConfigItem config,
  ) async {
    final entry = state.entries
        .where((entry) => entry.configs.any((item) => item.id == config.id))
        .firstOrNull;
    if (entry == null) throw StateError('Provider configuration not found.');
    return resolveServiceCredential(entry.id, config.id);
  }

  /// Detaches one service without deleting the shared secure credential.
  Future<void> detachServiceCredential(String entryId, String configId) async {
    final entry = _findEntry(entryId);
    final config = entry.configs
        .where((item) => item.id == configId)
        .firstOrNull;
    if (config == null) throw StateError('Provider configuration not found.');
    final typeConfig = Map<String, dynamic>.from(config.typeConfig)
      ..remove('credentialOrigin')
      ..remove('credentialConnector');
    final updated = config.copy()
      ..credentialRef = null
      ..key = ''
      ..typeConfig = typeConfig;
    await _replaceConfig(entry, updated);
  }

  /// Returns service configurations that still reference a credential.
  List<({String entryId, String entryType, String configId, String name})>
  credentialImpact(String reference) => [
    for (final entry in state.entries)
      for (final config in entry.configs)
        if (config.credentialRef == reference)
          (
            entryId: entry.id,
            entryType: entry.type,
            configId: config.id,
            name: config.providerName,
          ),
  ];

  /// Removes only an unreferenced credential, on explicit caller request.
  Future<void> deleteUnusedCredential(String reference) async {
    if (credentialImpact(reference).isNotEmpty) {
      throw StateError('Credential is still linked to a service.');
    }
    final gateway = await _gatewayFactory();
    if ((await gateway.accountManagement.listAccounts()).any(
      (account) => account.credentialRef == reference,
    )) {
      throw StateError('Credential is still linked to an account.');
    }
    final prefs = await SharedPreferences.getInstance();
    final previous = _readCredentialIndex(
      prefs.getString(_credentialIndexKey),
    )[reference];
    try {
      await _setCredentialIndex(reference, null);
      await _credentialStore.delete(reference);
    } catch (_) {
      await _setCredentialIndex(reference, previous);
      rethrow;
    }
  }

  Future<List<({String reference, String connectorType, String origin})>>
  unusedServiceCredentials() async {
    final linked = {
      for (final entry in state.entries)
        for (final config in entry.configs)
          if (config.credentialRef != null) config.credentialRef!,
    };
    final gateway = await _gatewayFactory();
    linked.addAll(
      (await gateway.accountManagement.listAccounts())
          .map((account) => account.credentialRef)
          .whereType<String>(),
    );
    final index = _readCredentialIndex(
      (await SharedPreferences.getInstance()).getString(_credentialIndexKey),
    );
    return [
      for (final entry in index.entries)
        if (!linked.contains(entry.key) &&
            await _credentialStore.read(entry.key) != null)
          (
            reference: entry.key,
            connectorType: entry.value['connectorType'] as String,
            origin: entry.value['origin'] as String,
          ),
    ];
  }

  Future<ProviderConfigItem> linkStoredServiceCredential({
    required String entryId,
    required ProviderConfigItem config,
    required String connectorType,
    required String credentialReference,
    required bool allowDifferentOrigin,
  }) async {
    final entry = _findEntry(entryId);
    if (!const {'ocr', 'asr', 'tts'}.contains(entry.type)) {
      throw StateError('Credentials can only be linked to OCR, ASR, or TTS.');
    }
    final index = _readCredentialIndex(
      (await SharedPreferences.getInstance()).getString(_credentialIndexKey),
    );
    final metadata = index[credentialReference];
    final targetOrigin = _providerOrigin(config.host);
    if (metadata == null || targetOrigin == null ||
        metadata['connectorType'] != connectorType.trim().toLowerCase() ||
        (metadata['origin'] != targetOrigin && !allowDifferentOrigin) ||
        await _credentialStore.read(credentialReference) == null) {
      throw StateError('Compatible stored credential was not found.');
    }
    final updated = config.copy()
      ..credentialRef = credentialReference
      ..key = ''
      ..typeConfig = {
        ...config.typeConfig,
        'credentialOrigin': targetOrigin,
        'credentialConnector': metadata['connectorType'],
        'credentialConnectorType': metadata['connectorType'],
        'credentialOwnerType': 'service',
      };
    await _replaceConfig(entry, updated);
    return updated;
  }

  Future<void> _registerCredential(
    String reference,
    String connectorType,
    String origin,
  ) async {
    await _setCredentialIndex(reference, {
      'connectorType': connectorType.trim().toLowerCase(),
      'origin': origin,
    });
  }

  Map<String, Map<String, dynamic>> _readCredentialIndex(String? raw) {
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is Map)
            entry.key as String: Map<String, dynamic>.from(entry.value as Map),
      };
    } catch (_) {
      throw StateError('Credential index cannot be read safely.');
    }
  }

  Future<void> _setCredentialIndex(
    String reference,
    Map<String, dynamic>? metadata,
  ) async {
    final run = _credentialIndexTail.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final index = _readCredentialIndex(prefs.getString(_credentialIndexKey));
      if (metadata == null) {
        index.remove(reference);
      } else {
        index[reference] = Map<String, dynamic>.from(metadata);
      }
      if (index.isEmpty) {
        await prefs.remove(_credentialIndexKey);
        return;
      }
      final encoded = jsonEncode(index);
      if (!await prefs.setString(_credentialIndexKey, encoded) ||
          prefs.getString(_credentialIndexKey) != encoded) {
        throw StateError('Credential index could not be saved.');
      }
    });
    _credentialIndexTail = run.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    await run;
  }

  ProviderEntry _findEntry(String id) {
    final entry = state.entries.where((item) => item.id == id).firstOrNull;
    if (entry == null) throw StateError('Provider entry not found.');
    return entry;
  }

  Future<void> _replaceConfig(ProviderEntry entry, ProviderConfigItem config) {
    if (!entry.configs.any((current) => current.id == config.id)) {
      throw StateError('Provider configuration was removed before saving.');
    }
    final updatedEntry = ProviderEntry(
      id: entry.id,
      type: entry.type,
      name: entry.name,
      enabled: entry.enabled,
      legacyFields: entry.legacyFields,
      configs: [
        for (final current in entry.configs)
          if (current.id == config.id) config else current,
      ],
    );
    return update(entry.id, updatedEntry, requirePersistence: true);
  }

  Future<AiGatewayAccount> _findApiKeyAccount(
    String reference,
    String connector,
  ) async {
    final gateway = await _gatewayFactory();
    final accounts = await gateway.accountManagement.listAccounts();
    final matches = accounts.where(
      (account) =>
          account.credentialRef == reference &&
          account.connectorType.toLowerCase() == connector.toLowerCase() &&
          account.authType == 'api_key',
    );
    final account = matches.firstOrNull;
    if (account == null ||
        matches.length != 1 ||
        account.status != AiGatewayAccountStatus.ready) {
      throw StateError('Compatible account credential was not found.');
    }
    return account;
  }

  Future<bool> _credentialReferenceUsable(
    ProviderConfigItem config, {
    List<ProviderEntry>? entries,
  }) async {
    final reference = config.credentialRef;
    final connector = config.typeConfig['credentialConnector'] as String?;
    if (reference == null || connector == null || connector.isEmpty)
      return false;
    if (config.typeConfig['credentialOwnerType'] == 'account') {
      try {
        final account = await _findApiKeyAccount(reference, connector);
        return account.status == AiGatewayAccountStatus.ready;
      } on StateError {
        return false;
      }
    }
    final owner = (entries ?? state.entries)
        .expand(
          (entry) => entry.configs.map(
            (candidate) => (entry: entry, config: candidate),
          ),
        )
        .where(
          (item) =>
              item.config.credentialRef == reference &&
              item.entry.type != 'llm' &&
              item.config.typeConfig['credentialConnector'] == connector &&
              item.entry.enabled &&
              item.config.enabled,
        )
        .firstOrNull;
    return owner != null;
  }

  String _accountOrigin(AiGatewayAccount account) =>
      account.endpointConfig['baseUrl'] as String? ??
      account.endpointConfig['url'] as String? ??
      '';

  String? _providerOrigin(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final port =
        uri.hasPort &&
            !((uri.scheme == 'https' && uri.port == 443) ||
                (uri.scheme == 'http' && uri.port == 80))
        ? ':${uri.port}'
        : '';
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}$port';
  }

  bool _canServeLegacyProviderEntries(
    String json,
    SharedPreferences preferences,
  ) {
    if (preferences.getString(
              LlmAccountMigrationService.accountsPreferenceKey,
            ) !=
            null ||
        preferences.getString(LlmAccountMigrationService.migrationStateKey) !=
            null) {
      return false;
    }

    try {
      final rawEntries = jsonDecode(json);
      if (rawEntries is! List) return false;
      for (final rawEntry in rawEntries) {
        if (rawEntry is! Map || rawEntry['type'] != 'llm') continue;
        if (rawEntry['credentialRef'] != null) return false;
        final rawConfigs = rawEntry['configs'];
        if (rawConfigs is! List) return false;
        for (final rawConfig in rawConfigs) {
          if (rawConfig is! Map || rawConfig['credentialRef'] != null) {
            return false;
          }
        }
      }
      return true;
    } catch (_) {
      return false;
    }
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
      } catch (_) {
        debugPrint('Failed to decode MCP provider groups.');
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
  }) {
    return ProviderEntriesState(
      mcpGroups: mcpGroups,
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
  Future<void> addFirst(ProviderEntry entry) =>
      _runMutation(() => _addFirst(entry));

  Future<void> _addFirst(ProviderEntry entry) async {
    await _reloadBeforeMutationIfNeeded();
    await _setStateAndPersist(
      state.copyWith(entries: [entry, ...state.entries]),
    );
  }

  /// 更新条目
  Future<void> update(
    String id,
    ProviderEntry updated, {
    bool requirePersistence = false,
  }) =>
      _runMutation(
        () => _update(id, updated, requirePersistence: requirePersistence),
      );

  Future<void> _update(
    String id,
    ProviderEntry updated, {
    bool requirePersistence = false,
  }) async {
    await _reloadBeforeMutationIfNeeded();
    final updateFingerprint = _entryUpdateFingerprint(updated);
    final conflictedFingerprint = _conflictedEntryUpdateFingerprints[id];
    if (conflictedFingerprint != null &&
        conflictedFingerprint == updateFingerprint) {
      // A whole-entry object that already failed against a concurrent update
      // must not be retried after the notifier reloads newer settings.
      throw StateError(
        'Provider settings changed before this update; reload and try again.',
      );
    }
    _conflictedEntryUpdateFingerprints.remove(id);
    final index = state.entries.indexWhere((entry) => entry.id == id);
    if (index < 0) {
      if (requirePersistence) {
        throw StateError(
          'Provider entry was removed before it could be saved.',
        );
      }
      return;
    }
    if (updated.type != 'llm') {
      for (final config in updated.configs) {
        if (config.credentialRef != null &&
            _providerOrigin(config.host) !=
                config.typeConfig['credentialOrigin']) {
          config.key = '';
        }
      }
    }
    final entries = List<ProviderEntry>.from(state.entries);
    entries[index] = updated;
    final conflictGeneration = _providerEntriesSourceConflictGeneration;
    try {
      await _setStateAndPersist(
        state.copyWith(entries: entries),
      );
    } catch (_) {
      if (_providerEntriesSourceConflictGeneration != conflictGeneration) {
        _conflictedEntryUpdateFingerprints[id] = updateFingerprint;
      }
      rethrow;
    }
  }

  String _entryUpdateFingerprint(ProviderEntry entry) => sha256
      .convert(utf8.encode(jsonEncode(entry.toCredentialMigrationMap())))
      .toString();

  /// 删除条目
  Future<void> remove(String id) => _runMutation(() => _remove(id));

  Future<void> _remove(String id) async {
    await _reloadBeforeMutationIfNeeded();
    await _setStateAndPersist(
      state.copyWith(entries: state.entries.where((e) => e.id != id).toList()),
    );
  }

  Future<void> addMcpGroup(McpProviderGroup group) =>
      _runMutation(() => _addMcpGroup(group));

  Future<void> _addMcpGroup(McpProviderGroup group) async {
    await _reloadBeforeMutationIfNeeded();
    await _setStateAndPersist(
      state.copyWith(mcpGroups: [...state.mcpGroups, group]),
    );
  }

  Future<void> updateMcpGroup(McpProviderGroup updated) =>
      _runMutation(() => _updateMcpGroup(updated));

  Future<void> _updateMcpGroup(McpProviderGroup updated) async {
    await _reloadBeforeMutationIfNeeded();
    final current =
        state.mcpGroups.where((group) => group.id == updated.id).firstOrNull;
    if (current == null || current.isBuiltin) return;
    await _setStateAndPersist(
      state.copyWith(
        mcpGroups: state.mcpGroups
            .map((group) => group.id == updated.id ? updated : group)
            .toList(),
      ),
    );
  }

  Future<void> setMcpGroupEnabled(String id, bool enabled) =>
      _runMutation(() => _setMcpGroupEnabled(id, enabled));

  Future<void> _setMcpGroupEnabled(String id, bool enabled) async {
    await _reloadBeforeMutationIfNeeded();
    await _setStateAndPersist(
      state.copyWith(
        mcpGroups: state.mcpGroups
            .map(
              (group) =>
                  group.id == id ? group.copyWith(enabled: enabled) : group,
            )
            .toList(),
      ),
    );
  }

  Future<void> removeMcpGroup(String id) =>
      _runMutation(() => _removeMcpGroup(id));

  Future<void> _removeMcpGroup(String id) async {
    await _reloadBeforeMutationIfNeeded();
    final group = state.mcpGroups.where((item) => item.id == id).firstOrNull;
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
    await _setStateAndPersist(
      state.copyWith(
        entries: entries,
        mcpGroups: state.mcpGroups.where((item) => item.id != id).toList(),
      ),
    );
  }

  Future<void> moveMcpConfigToGroup(String configId, String groupId) =>
      _runMutation(() => _moveMcpConfigToGroup(configId, groupId));

  Future<void> _moveMcpConfigToGroup(String configId, String groupId) async {
    await _reloadBeforeMutationIfNeeded();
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
    await _setStateAndPersist(
      state.copyWith(entries: entries),
    );
  }
}
