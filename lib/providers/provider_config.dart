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
import '../services/llm_connector_service.dart';
import '../services/llm_model_group_provider.dart';
import '../services/llm_credential_store.dart';
import '../services/provider_credential_resolution.dart';
import '../services/provider_model_migration.dart';
import '../services/operation_log.dart';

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
  final Set<String> disabledBuiltinToolNames;

  /// False only while the notifier is reading and migrating persisted entries.
  final bool isLoaded;
  final bool llmCredentialMigrationUnavailable;
  final bool llmModelGroupCatalogUnavailable;

  const ProviderEntriesState({
    this.entries = const [],
    this.mcpGroups = builtinMcpProviderGroups,
    this.disabledBuiltinToolNames = const {},
    this.isLoaded = true,
    this.llmCredentialMigrationUnavailable = false,
    this.llmModelGroupCatalogUnavailable = false,
  });

  ProviderEntriesState copyWith({
    List<ProviderEntry>? entries,
    List<McpProviderGroup>? mcpGroups,
    Set<String>? disabledBuiltinToolNames,
  }) => ProviderEntriesState(
    entries: entries ?? this.entries,
    mcpGroups: mcpGroups ?? this.mcpGroups,
    disabledBuiltinToolNames:
        disabledBuiltinToolNames ?? this.disabledBuiltinToolNames,
    isLoaded: isLoaded,
    llmCredentialMigrationUnavailable: llmCredentialMigrationUnavailable,
    llmModelGroupCatalogUnavailable: llmModelGroupCatalogUnavailable,
  );
}

enum ProviderCredentialCandidateSource { llmAccount, service, retained }

class ProviderEntriesRollbackException implements Exception {
  const ProviderEntriesRollbackException();
}

class _SharedPreferencesLlmAccountPreferences implements LlmAccountPreferences {
  const _SharedPreferencesLlmAccountPreferences(this.prefs);
  final SharedPreferences prefs;

  @override
  Future<String?> getString(String key) async => prefs.getString(key);

  @override
  Future<bool> setString(String key, String value) =>
      prefs.setString(key, value);

  @override
  Future<bool> remove(String key) => prefs.remove(key);
}

/// Redacted metadata for a reusable credential. [reference] is the stable
/// identity; secret material is never included in a candidate.
class ProviderCredentialCandidate {
  final String reference;
  final String displayName;
  final String connectorType;
  final String origin;
  final ProviderCredentialCandidateSource source;
  final String? sourceAccountId;
  final String? sourceEntryId;
  final String? sourceConfigId;

  const ProviderCredentialCandidate({
    required this.reference,
    required this.displayName,
    required this.connectorType,
    required this.origin,
    required this.source,
    this.sourceAccountId,
    this.sourceEntryId,
    this.sourceConfigId,
  });

  String get stableId => reference;
}

/// Removes legacy selector rows when their account is explicitly deleted.
/// OCR rows keep a source config ID so stale Task Flow inputs cannot recreate
/// the deleted account and credential.
ProviderEntriesState removeLegacyLlmAccountSourceConfigs(
  ProviderEntriesState state,
  LlmAccount account,
) => removeLegacyLlmAccountSourceConfigsById(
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
  final entries = state.entries
      .map((entry) {
        final configs = entry.configs
            .where((config) {
              final removeLlmSource =
                  entry.type == 'llm' && config.id == accountId;
              final removeOcrSource =
                  legacyOcrConfigId is String &&
                  legacyOcrConfigId.isNotEmpty &&
                  entry.type == 'ocr' &&
                  config.id == legacyOcrConfigId;
              return !(removeLlmSource || removeOcrSource);
            })
            .toList(growable: false);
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
      })
      .toList(growable: false);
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

/// Resolves a configured service's stable identity from its published tool name.
String? mcpConfigIdForToolName(String toolName, ProviderEntriesState state) {
  final entry = state.entries
      .where((candidate) => candidate.type == 'mcp')
      .firstOrNull;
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

bool isMcpConfigEnabledById(ProviderEntriesState state, String configId) {
  final entry = state.entries
      .where((candidate) => candidate.type == 'mcp')
      .firstOrNull;
  if (entry == null || !entry.enabled) return false;
  final config = entry.configs
      .where((candidate) => candidate.id == configId)
      .firstOrNull;
  return config != null && isMcpProviderConfigEnabled(config, state.mcpGroups);
}

/// Returns stable names for assistant service gates after filtering by config IDs.
Set<String> mcpToolNamesForConfigIds(
  ProviderEntriesState state,
  Set<String> configIds,
) {
  final entry = state.entries
      .where((candidate) => candidate.type == 'mcp')
      .firstOrNull;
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

String defaultMcpGroupIdForConfig(ProviderConfigItem config) {
  final stableHttpToolName =
      config.models.isNotEmpty &&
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
    final typeConfig = config.models.isNotEmpty
        ? config.models[0].typeConfig
        : null;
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
    for (var index = 2; ; index++) {
      final indexText = index.toString();
      final suffixBudget = 58 - indexText.length;
      final duplicateSuffixLength = stableId.length <= suffixBudget
          ? stableId.length
          : suffixBudget;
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
  final typeConfig = config.models.isNotEmpty
      ? config.models[0].typeConfig
      : null;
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
  final mcpEntry = state.entries
      .where((entry) => entry.type == 'mcp')
      .firstOrNull;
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
      notifier.load();
      return notifier;
    });

class ProviderEntriesNotifier extends StateNotifier<ProviderEntriesState> {
  String? _corruptProviderEntriesAwaitingBackup;
  static const _credentialIndexKey = 'provider_credential_accounts';
  final LlmCredentialStore _credentialStore;
  final Future<AiGatewayFacade> Function() _gatewayFactory;
  bool _providerEntriesSourceUnreadable = false;
  bool _reloadBeforeNextMutation = false;
  bool _lastLoadSucceeded = false;

  Future<String?> _recoverCorruptProviderEntries(
    String source,
  ) async {
    try {
      final decoded = jsonDecode(source);
      if (decoded is! List) return null;
      final cleaned = <dynamic>[];
      for (final value in decoded) {
        if (value is! Map) continue;
        try {
          ProviderEntry.fromMap(Map<String, dynamic>.from(value));
          cleaned.add(value);
        } catch (_) {
          // The malformed row has already been preserved in the backup.
        }
      }
      return jsonEncode(cleaned);
    } catch (_) {
      return null;
    }
  }
  int _providerEntriesSourceConflictGeneration = 0;
  final Map<String, String> _conflictedEntryUpdateFingerprints = {};
  String? _loadedProviderEntriesSourceJson;
  static Future<void> _credentialIndexTail = Future<void>.value();

  ProviderEntriesNotifier({
    LlmCredentialStore? credentialStore,
    Future<AiGatewayFacade> Function()? gatewayFactory,
  }) : _credentialStore = credentialStore ?? PlatformLlmCredentialStore(),
       _gatewayFactory = gatewayFactory ?? AiGateway.createPlatform,
       super(const ProviderEntriesState(isLoaded: false));

  Future<void> _loading = Future<void>.value();
  Future<void> _mutationTail = Future<void>.value();
  Future<void> get ready => _loading;

  /// Lists redacted, enabled service credentials compatible with an LLM
  /// destination. Connector IDs are canonicalized and origins are validated.
  Future<List<ProviderCredentialCandidate>> eligibleLlmCredentialCandidates({
    required String targetConnectorType,
    required String targetOrigin,
  }) async {
    await ready;
    final connector = _canonicalCredentialConnector(targetConnectorType);
    final origin = _providerOrigin(targetOrigin);
    if (connector.isEmpty || origin == null || origin != targetOrigin) {
      return const [];
    }
    final candidates = <String, ProviderCredentialCandidate>{};
    final owned = <String>{};
    for (final entry in state.entries) {
      for (final config in entry.configs) {
        final reference = config.credentialRef;
        if (reference != null) owned.add(reference);
        final sourceOrigin = _providerOrigin(config.host);
        final sourceConnector =
            config.typeConfig['credentialConnector'] as String? ?? '';
        if (!const {'ocr', 'asr', 'tts'}.contains(entry.type) ||
            !entry.enabled ||
            !config.enabled ||
            reference == null ||
            sourceOrigin == null ||
            config.typeConfig['credentialOrigin'] != sourceOrigin ||
            _canonicalCredentialConnector(sourceConnector) != connector ||
            !await _credentialReferenceUsable(config) ||
            (await _credentialStore.read(reference))?.isNotEmpty != true) {
          continue;
        }
        candidates.putIfAbsent(
          reference,
          () => ProviderCredentialCandidate(
            reference: reference,
            displayName: config.providerName,
            connectorType: connector,
            origin: sourceOrigin,
            source: ProviderCredentialCandidateSource.service,
            sourceEntryId: entry.id,
            sourceConfigId: config.id,
          ),
        );
      }
    }
    final index = _readCredentialIndex(
      (await SharedPreferences.getInstance()).getString(_credentialIndexKey),
    );
    for (final item in index.entries) {
      final type = item.value['connectorType'];
      final sourceOrigin = item.value['origin'];
      if (owned.contains(item.key) ||
          type is! String ||
          sourceOrigin is! String ||
          _canonicalCredentialConnector(type) != connector ||
          _providerOrigin(sourceOrigin) != sourceOrigin ||
          (await _credentialStore.read(item.key))?.isNotEmpty != true) {
        continue;
      }
      candidates.putIfAbsent(
        item.key,
        () => ProviderCredentialCandidate(
          reference: item.key,
          displayName:
              item.value['displayName'] as String? ?? 'Saved credential',
          connectorType: connector,
          origin: sourceOrigin,
          source: ProviderCredentialCandidateSource.retained,
        ),
      );
    }
    final result = candidates.values.toList()
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
    return result;
  }

  /// Reveals a selected credential only after rechecking its provider and
  /// source. A different destination needs an explicit caller confirmation.
  Future<String?> revealLlmCredentialCandidate({
    required ProviderCredentialCandidate candidate,
    required String targetConnectorType,
    required String targetOrigin,
    bool allowDifferentOrigin = false,
  }) async {
    final target = _providerOrigin(targetOrigin);
    if (target == null ||
        target != targetOrigin ||
        _canonicalCredentialConnector(targetConnectorType) !=
            _canonicalCredentialConnector(candidate.connectorType) ||
        (target != candidate.origin && !allowDifferentOrigin)) {
      return null;
    }
    final current = await eligibleLlmCredentialCandidates(
      targetConnectorType: targetConnectorType,
      targetOrigin: candidate.origin,
    );
    final stillEligible = current.where(
      (item) =>
          item.reference == candidate.reference &&
          item.connectorType == candidate.connectorType &&
          item.origin == candidate.origin &&
          item.source == candidate.source &&
          item.sourceAccountId == candidate.sourceAccountId &&
          item.sourceEntryId == candidate.sourceEntryId &&
          item.sourceConfigId == candidate.sourceConfigId,
    );
    if (stillEligible.isEmpty) return null;
    return _credentialStore.read(candidate.reference);
  }

  /// Revalidates selection and creates an account holding only the secure ref.
  Future<AiGatewayAccount> createLlmAccountFromCredentialCandidate({
    required AiGatewayAccount account,
    required ProviderCredentialCandidate candidate,
    required bool allowDifferentOrigin,
  }) async {
    await ready;
    final targetOrigin = _providerOrigin(_accountOrigin(account));
    if (account.authType != 'api_key' ||
        account.credentialRef != null ||
        targetOrigin == null ||
        _canonicalCredentialConnector(account.connectorType) !=
            _canonicalCredentialConnector(candidate.connectorType) ||
        _providerOrigin(candidate.origin) != candidate.origin ||
        (candidate.origin != targetOrigin && !allowDifferentOrigin)) {
      throw StateError('Compatible LLM credential was not found.');
    }
    if (candidate.source == ProviderCredentialCandidateSource.service) {
      final sourceEntry = _findEntry(candidate.sourceEntryId ?? '');
      final source = sourceEntry.configs
          .where((item) => item.id == candidate.sourceConfigId)
          .firstOrNull;
      if (!const {'ocr', 'asr', 'tts'}.contains(sourceEntry.type) ||
          !sourceEntry.enabled ||
          source == null ||
          !source.enabled ||
          source.credentialRef != candidate.reference ||
          _canonicalCredentialConnector(
                source.typeConfig['credentialConnector'] as String? ?? '',
              ) !=
              _canonicalCredentialConnector(account.connectorType) ||
          _providerOrigin(source.host) != candidate.origin ||
          !await _credentialReferenceUsable(source)) {
        throw StateError('Compatible service credential was not found.');
      }
      return createLlmAccountFromServiceCredential(
        account: account,
        sourceEntryId: sourceEntry.id,
        sourceConfigId: source.id,
        allowDifferentOrigin: allowDifferentOrigin,
      );
    }
    final index = _readCredentialIndex(
      (await SharedPreferences.getInstance()).getString(_credentialIndexKey),
    );
    final metadata = index[candidate.reference];
    if (candidate.source != ProviderCredentialCandidateSource.retained ||
        metadata == null ||
        metadata['connectorType'] is! String ||
        _canonicalCredentialConnector(metadata['connectorType'] as String) !=
            _canonicalCredentialConnector(account.connectorType) ||
        metadata['origin'] != candidate.origin ||
        (await _credentialStore.read(candidate.reference))?.isNotEmpty !=
            true) {
      throw StateError('Compatible saved credential was not found.');
    }
    return (await _gatewayFactory()).accountManagement
        .createAccountWithCredentialReference(
          account: account,
          credentialRef: candidate.reference,
          allowDifferentOrigin: allowDifferentOrigin,
        );
  }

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
    var disabledBuiltinToolNames = <String>{};
    var llmModelGroupCatalogUnavailable = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      mcpGroups = _readMcpGroups(prefs.getString('mcp_provider_groups'));
      disabledBuiltinToolNames =
          prefs.getStringList('disabled_builtin_tool_names')?.toSet() ??
          <String>{};

      // Preserve the current payload before the legacy chat migration can
      // replace it. If quarantine is unavailable, leave both source values in
      // place and require a successful reload before any later mutation.
      await _ensureCorruptProviderEntriesBackedUp(prefs);
      if (_corruptProviderEntriesAwaitingBackup != null) {
        _providerEntriesSourceUnreadable = true;
        _reloadBeforeNextMutation = true;
        if (!mounted) return;
        state = _defaultEntries(
          mcpGroups: mcpGroups,
          disabledBuiltinToolNames: disabledBuiltinToolNames,
        );
        return;
      }

      // 第1步：迁移旧版 chat_configs → provider_entries
      await _migrateOldChatConfigs(prefs);

      // Back up and remove corrupt rows before the field migrations below
      // rewrite provider_entries and could otherwise drop those rows.
      var json = prefs.getString('provider_entries');
      if (json != null && json.isNotEmpty) {
        try {
          json = await _recoverCorruptProviderEntries(json);
          if (json != null && prefs.getString('provider_entries') != json) {
            final saved = await prefs.setString('provider_entries', json);
            if (!saved) {
              throw StateError('Failed to save recovered provider settings.');
            }
          }
        } catch (_) {
          _providerEntriesSourceUnreadable = true;
          _reloadBeforeNextMutation = true;
          if (!mounted) return;
          state = _defaultEntries(
            mcpGroups: mcpGroups,
            disabledBuiltinToolNames: disabledBuiltinToolNames,
          );
          return;
        }
        if (json == null) {
          final currentSource = prefs.getString('provider_entries');
          if (currentSource != null) {
            final removed = await prefs.remove('provider_entries');
            if (!removed || prefs.getString('provider_entries') != null) {
              throw StateError('Failed to remove backed up provider entries.');
            }
          }
          _providerEntriesSourceUnreadable = false;
          _reloadBeforeNextMutation = false;
          _loadedProviderEntriesSourceJson = null;
          if (!mounted) return;
          state = _defaultEntries(
            mcpGroups: mcpGroups,
            disabledBuiltinToolNames: disabledBuiltinToolNames,
          );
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
                disabledBuiltinToolNames: disabledBuiltinToolNames,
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
                  disabledBuiltinToolNames: disabledBuiltinToolNames,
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
                disabledBuiltinToolNames: disabledBuiltinToolNames,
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
          state = _defaultEntries(
            mcpGroups: mcpGroups,
            disabledBuiltinToolNames: disabledBuiltinToolNames,
          );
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
          await _migrateBuiltinMcpConfigs(prefs, entries);
          entriesChanged = true;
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
        _loadedProviderEntriesSourceJson = prefs.getString('provider_entries');
        if (!mounted) return;
        state = ProviderEntriesState(
          entries: entries,
          mcpGroups: mcpGroups,
          disabledBuiltinToolNames: disabledBuiltinToolNames,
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
      state = ProviderEntriesState(
        isLoaded: false,
        mcpGroups: mcpGroups,
        disabledBuiltinToolNames: disabledBuiltinToolNames,
      );
      return;
    }

    // 默认预置
    final defaultState = _defaultEntries(
      mcpGroups: mcpGroups,
      disabledBuiltinToolNames: disabledBuiltinToolNames,
    );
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
      disabledBuiltinToolNames: defaultState.disabledBuiltinToolNames,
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

  Future<void> _appendLlmModelGroupConfigs(List<ProviderEntry> entries) async {
    final gateway = await _gatewayFactory();
    final accountManagement = gateway.accountManagement;
    final accounts = await accountManagement.listAccounts();
    final groups = await accountManagement.listModelGroups();

    var llmEntryIndex = entries.indexWhere(
      (entry) => entry.type == 'llm' && entry.id == 'builtin_llm',
    );
    if (llmEntryIndex < 0) {
      llmEntryIndex = entries.indexWhere(
        (entry) => entry.type == 'llm' && entry.id != 'migrated_llm',
      );
    }
    if (llmEntryIndex < 0 && groups.isEmpty) return;
    if (llmEntryIndex < 0) {
      entries.add(
        ProviderEntry(id: 'builtin_llm', type: 'llm', name: 'LLM供应商'),
      );
    }
    if (llmEntryIndex < 0) {
      llmEntryIndex = entries.indexWhere(
        (entry) => entry.type == 'llm' && entry.id == 'builtin_llm',
      );
    }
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

  Future<void> _setStateAndPersist(
    ProviderEntriesState next, {
    bool persistMcpGroups = true,
  }) async {
    await _persist(
      rethrowOnFailure: true,
      persistMcpGroups: persistMcpGroups,
      stateToPersist: next,
    );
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
    ProviderConfigItem? result;
    await _runMutation(() async {
      if (secret.isEmpty) throw ArgumentError.value(secret, 'secret');
      final current = _findEntry(entryId);
      if (!const {'ocr', 'asr', 'tts'}.contains(current.type)) {
        throw StateError('Credentials can only be saved for OCR, ASR, or TTS.');
      }
      final currentConfig = current.configs
          .where((item) => item.id == config.id)
          .firstOrNull;
      final expectedFingerprint = currentConfig == null
          ? null
          : _providerConfigFingerprint(currentConfig);
      final updated = config.copy();
      final reference =
          updated.credentialRef ?? 'provider_credential_${const Uuid().v4()}';
      if (connectorType.trim().isEmpty) {
        throw ArgumentError.value(connectorType, 'connectorType');
      }
      final normalizedConnector = _canonicalCredentialConnector(connectorType);
      final currentConnector =
          updated.typeConfig['credentialConnector'] as String?;
      if (updated.credentialRef != null &&
          currentConnector != null &&
          _canonicalCredentialConnector(currentConnector) !=
              normalizedConnector) {
        throw StateError('A shared credential cannot change connector type.');
      }
      final origin = _providerOrigin(updated.host);
      if (origin == null) throw const FormatException('Invalid service URL.');
      if (!allowUntrustedDestination) {
        throw StateError('Explicit approval is required for this destination.');
      }

      String? previous;
      Map<String, dynamic>? previousIndex;
      var credentialWriteAttempted = false;
      var pendingOwnerReservation = false;
      try {
        final lease =
            await LlmAccountMigrationService.acquireCredentialTransaction();
        try {
          previous = await _credentialStore.read(reference);
          if (previous != null &&
              previous != secret &&
              await _hasOtherCredentialOwner(reference, entryId, updated.id)) {
            throw StateError(
              'This credential is shared. Use the explicit rotation action.',
            );
          }
          previousIndex = _readCredentialIndex(
            (await SharedPreferences.getInstance()).getString(
              _credentialIndexKey,
            ),
          )[reference];
          await _credentialStore.write(reference, secret);
          credentialWriteAttempted = true;
          await _registerCredential(
            reference,
            normalizedConnector,
            origin,
            displayName: updated.providerName,
          );
          LlmAccountMigrationService.reservePendingServiceCredentialOwner(
            reference,
          );
          pendingOwnerReservation = true;
        } finally {
          lease.release();
        }

        updated.credentialRef = reference;
        updated.key = '';
        updated.typeConfig = {
          ...updated.typeConfig,
          'credentialOrigin': origin,
          'credentialConnector': normalizedConnector,
          'credentialConnectorType': normalizedConnector,
          'credentialOwnerType':
              updated.typeConfig['credentialOwnerType'] ?? 'service',
        };
        await _replaceConfigInMutation(
          current,
          updated,
          expectedFingerprint: expectedFingerprint,
        );
        result = updated;
      } catch (_) {
        if (credentialWriteAttempted) {
          await _setCredentialIndex(reference, previousIndex);
          if (previous == null) {
            await _credentialStore.delete(reference);
          } else {
            await _credentialStore.write(reference, previous);
          }
        }
        rethrow;
      } finally {
        if (pendingOwnerReservation) {
          LlmAccountMigrationService.releasePendingServiceCredentialOwner(
            reference,
          );
        }
      }
    });
    return result!;
  }

  /// Explicitly rotates a service-owned secret. Shared references require an
  /// explicit confirmation because every linked consumer sees the new key.
  Future<void> rotateServiceCredential({
    required String entryId,
    required String configId,
    required String secret,
    required bool confirmSharedRotation,
  }) async {
    await _runMutation(() async {
      if (secret.isEmpty) throw ArgumentError.value(secret, 'secret');
      final entry = _findEntry(entryId);
      final config = entry.configs
          .where((candidate) => candidate.id == configId)
          .firstOrNull;
      final reference = config?.credentialRef;
      if (config == null ||
          reference == null ||
          !const {
            'service',
            'account',
          }.contains(config.typeConfig['credentialOwnerType'])) {
        throw StateError('Service credential is unavailable.');
      }
      if (!await _credentialReferenceUsable(config)) {
        throw StateError('Service credential is unavailable.');
      }
      final lease =
          await LlmAccountMigrationService.acquireCredentialTransaction();
      try {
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
      } finally {
        lease.release();
      }
    });
  }

  Future<bool> _hasOtherCredentialOwner(
    String reference,
    String currentEntryId,
    String currentConfigId,
  ) async {
    if (LlmAccountMigrationService.hasPendingServiceCredentialOwner(
      reference,
    )) {
      return true;
    }
    final hasServiceOwner = state.entries.any(
      (entry) => entry.configs.any(
        (config) =>
            config.credentialRef == reference &&
            (entry.id != currentEntryId || config.id != currentConfigId),
      ),
    );
    if (hasServiceOwner) return true;
    return _storedLlmAccountsReferenceCredential(reference);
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
    final normalizedConnector = _canonicalCredentialConnector(connectorType);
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
      await _registerCredential(
        reference,
        normalizedConnector,
        origin,
        displayName: config.providerName,
      );
      final saved = config.copy()
        ..credentialRef = reference
        ..key = ''
        ..typeConfig = {
          ...config.typeConfig,
          'credentialOrigin': origin,
          'credentialConnector': normalizedConnector,
          'credentialConnectorType': normalizedConnector,
          'credentialOwnerType': 'service',
        };
      await _replaceConfig(entry, saved, allowCreate: true);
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
    bool createIfMissing = false,
  }) async {
    final entry = _findEntry(entryId);
    final targetExisted = entry.configs.any((item) => item.id == config.id);
    if (!const {'ocr', 'asr', 'tts'}.contains(entry.type)) {
      throw StateError('Credentials can only be linked to OCR, ASR, or TTS.');
    }
    if (!targetExisted && !createIfMissing) {
      throw StateError('Provider configuration was removed before saving.');
    }
    final normalizedSourceConnector = _canonicalCredentialConnector(
      sourceConnector,
    );
    final normalizedTargetConnector = _canonicalCredentialConnector(
      targetConnectorType,
    );
    if (normalizedSourceConnector != normalizedTargetConnector) {
      throw StateError('Credential connector types do not match.');
    }
    final origin = _providerOrigin(config.host);
    if (origin == null) throw const FormatException('Invalid service URL.');
    final account = await _findApiKeyAccount(
      sourceReference,
      normalizedSourceConnector,
    );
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
      'credentialConnector': normalizedSourceConnector,
      'credentialConnectorType': normalizedSourceConnector,
      'credentialOwnerType': 'account',
    };
    final lease =
        await LlmAccountMigrationService.acquireCredentialTransaction();
    var pendingOwnerReservation = false;
    try {
      await _requireStoredLlmCredentialOwner(
        accountId: account.id,
        reference: sourceReference,
        connectorType: sourceConnector,
        origin: sourceOrigin,
      );
      final prefs = await SharedPreferences.getInstance();
      final previousIndex = _readCredentialIndex(
        prefs.getString(_credentialIndexKey),
      )[sourceReference];
      if (previousIndex != null &&
          (previousIndex['connectorType'] is! String ||
              _canonicalCredentialConnector(
                    previousIndex['connectorType'] as String,
                  ) !=
                  normalizedSourceConnector)) {
        throw StateError('Credential connector types do not match.');
      }
      await _registerCredential(
        sourceReference,
        normalizedSourceConnector,
        sourceOrigin,
        displayName: account.displayName,
      );
      LlmAccountMigrationService.reservePendingServiceCredentialOwner(
        sourceReference,
      );
      pendingOwnerReservation = true;
    } finally {
      lease.release();
    }
    try {
      await _replaceConfig(
        entry,
        updated,
        allowCreate: createIfMissing && !targetExisted,
        validateBeforePersist: () async {
          await _requireStoredLlmCredentialOwner(
            accountId: account.id,
            reference: sourceReference,
            connectorType: sourceConnector,
            origin: sourceOrigin,
          );
        },
      );
      return updated;
    } finally {
      if (pendingOwnerReservation) {
        LlmAccountMigrationService.releasePendingServiceCredentialOwner(
          sourceReference,
        );
      }
    }
  }

  /// Lists redacted, compatible credentials from ready LLM accounts, active
  /// service configs, and retained unused secure-store entries. Candidates
  /// deduplicate by secure reference and carry their source's explicit label,
  /// connector, and approved origin; labels never determine connector type.
  Future<List<ProviderCredentialCandidate>>
  eligibleServiceCredentialCandidates({
    required String entryId,
    required ProviderConfigItem target,
    required String targetConnectorType,
  }) async {
    final entry = _findEntry(entryId);
    final connector = _canonicalCredentialConnector(targetConnectorType);
    if (!const {'ocr', 'asr', 'tts'}.contains(entry.type) ||
        connector.isEmpty ||
        _providerOrigin(target.host) == null) {
      return const [];
    }
    final attached = entry.configs
        .map((config) => config.credentialRef)
        .whereType<String>()
        .toSet();
    final candidates = <String, ProviderCredentialCandidate>{};

    void offer(ProviderCredentialCandidate candidate) {
      if (attached.contains(candidate.reference) ||
          candidate.reference.isEmpty ||
          _canonicalCredentialConnector(candidate.connectorType) != connector ||
          _providerOrigin(candidate.origin) != candidate.origin) {
        return;
      }
      final old = candidates[candidate.reference];
      if (old == null ||
          _candidatePriority(candidate) < _candidatePriority(old) ||
          (_candidatePriority(candidate) == _candidatePriority(old) &&
              _candidateSortKey(candidate).compareTo(_candidateSortKey(old)) <
                  0)) {
        candidates[candidate.reference] = candidate;
      }
    }

    final gateway = await _gatewayFactory();
    final index = _readCredentialIndex(
      (await SharedPreferences.getInstance()).getString(_credentialIndexKey),
    );
    final accountsByReference = <String, List<AiGatewayAccount>>{};
    for (final account in await gateway.accountManagement.listAccounts()) {
      final reference = account.credentialRef;
      if (reference == null || reference.isEmpty) continue;
      accountsByReference.putIfAbsent(reference, () => []).add(account);
    }
    for (final accountGroup in accountsByReference.entries) {
      if (accountGroup.value.length != 1) continue;
      final account = accountGroup.value.single;
      final reference = accountGroup.key;
      final metadata = index[reference];
      final sourceOrigin = _providerOrigin(_accountOrigin(account));
      if (account.authType != 'api_key' ||
          account.status != AiGatewayAccountStatus.ready ||
          _canonicalCredentialConnector(account.connectorType) != connector ||
          (metadata != null &&
              (metadata['connectorType'] is! String ||
                  _canonicalCredentialConnector(
                        metadata['connectorType'] as String,
                      ) !=
                      connector ||
                  metadata['origin'] is! String ||
                  _providerOrigin(metadata['origin'] as String) !=
                      metadata['origin'])) ||
          sourceOrigin == null ||
          (await _credentialStore.read(reference))?.isEmpty != false) {
        continue;
      }
      offer(
        ProviderCredentialCandidate(
          reference: reference,
          displayName: account.displayName,
          connectorType: connector,
          origin: sourceOrigin,
          source: ProviderCredentialCandidateSource.llmAccount,
          sourceAccountId: account.id,
        ),
      );
    }

    final sourceEntries = state.entries.toList()
      ..sort((left, right) => left.id.compareTo(right.id));
    for (final sourceEntry in sourceEntries) {
      if (!const {'ocr', 'asr', 'tts'}.contains(sourceEntry.type) ||
          !sourceEntry.enabled) {
        continue;
      }
      final sourceConfigs = sourceEntry.configs.toList()
        ..sort((left, right) => left.id.compareTo(right.id));
      for (final sourceConfig in sourceConfigs) {
        final reference = sourceConfig.credentialRef;
        final sourceConnector =
            sourceConfig.typeConfig['credentialConnector'] as String?;
        final sourceOrigin = _providerOrigin(sourceConfig.host);
        if (reference == null ||
            !sourceConfig.enabled ||
            sourceEntry.id == entry.id ||
            sourceConnector == null ||
            _canonicalCredentialConnector(sourceConnector) != connector ||
            sourceOrigin == null ||
            sourceConfig.typeConfig['credentialOrigin'] != sourceOrigin ||
            !await _credentialReferenceUsable(sourceConfig)) {
          continue;
        }
        if ((await _credentialStore.read(reference))?.isEmpty != false) {
          continue;
        }
        offer(
          ProviderCredentialCandidate(
            reference: reference,
            displayName: sourceConfig.providerName,
            connectorType: connector,
            origin: sourceOrigin,
            source: ProviderCredentialCandidateSource.service,
            sourceEntryId: sourceEntry.id,
            sourceConfigId: sourceConfig.id,
          ),
        );
      }
    }

    final ownedReferences = <String>{
      ...accountsByReference.keys,
      for (final sourceEntry in state.entries)
        for (final sourceConfig in sourceEntry.configs)
          if (sourceConfig.credentialRef != null) sourceConfig.credentialRef!,
    };
    for (final item in index.entries) {
      final sourceConnector = item.value['connectorType'];
      final sourceOrigin = item.value['origin'];
      if (ownedReferences.contains(item.key) ||
          sourceConnector is! String ||
          _canonicalCredentialConnector(sourceConnector) != connector ||
          sourceOrigin is! String ||
          _providerOrigin(sourceOrigin) != sourceOrigin ||
          (await _credentialStore.read(item.key))?.isEmpty != false) {
        continue;
      }
      offer(
        ProviderCredentialCandidate(
          reference: item.key,
          displayName:
              item.value['displayName'] as String? ?? 'Saved credential',
          connectorType: connector,
          origin: sourceOrigin,
          source: ProviderCredentialCandidateSource.retained,
        ),
      );
    }
    final result = candidates.values.toList()
      ..sort((left, right) {
        final nameOrder = left.displayName.toLowerCase().compareTo(
          right.displayName.toLowerCase(),
        );
        return nameOrder != 0
            ? nameOrder
            : left.reference.compareTo(right.reference);
      });
    return result;
  }

  /// Resolves a picker-selected credential only after recomputing its live
  /// eligibility against the current source and target. Callers should use
  /// this only for an explicit reveal or an approved, read-only test request.
  Future<String> resolveServiceCredentialCandidate({
    required String entryId,
    required ProviderConfigItem target,
    required ProviderCredentialCandidate candidate,
    required String targetConnectorType,
    bool allowDifferentOrigin = false,
  }) async {
    final targetOrigin = _providerOrigin(target.host);
    final connector = _canonicalCredentialConnector(targetConnectorType);
    if (targetOrigin == null || connector.isEmpty) {
      throw StateError('Provider destination is invalid.');
    }

    final liveCandidates = await eligibleServiceCredentialCandidates(
      entryId: entryId,
      target: target,
      targetConnectorType: connector,
    );
    final liveCandidate = liveCandidates
        .where((item) => item.reference == candidate.reference)
        .firstOrNull;
    if (liveCandidate == null ||
        liveCandidate.connectorType != connector ||
        liveCandidate.origin != candidate.origin ||
        liveCandidate.source != candidate.source ||
        liveCandidate.sourceAccountId != candidate.sourceAccountId ||
        liveCandidate.sourceEntryId != candidate.sourceEntryId ||
        liveCandidate.sourceConfigId != candidate.sourceConfigId) {
      throw StateError('Selected credential changed before use.');
    }
    if (targetOrigin != liveCandidate.origin && !allowDifferentOrigin) {
      throw StateError('Explicit approval is required for this destination.');
    }

    if (liveCandidate.source == ProviderCredentialCandidateSource.retained) {
      final secret = await _credentialStore.read(liveCandidate.reference);
      if (secret == null || secret.isEmpty) {
        throw StateError('Credential is unavailable.');
      }
      return secret;
    }

    return resolveProviderCredential(
      reference: liveCandidate.reference,
      host: target.host,
      approvedOrigin: targetOrigin,
      connectorType: connector,
      ownerType:
          liveCandidate.source == ProviderCredentialCandidateSource.llmAccount
          ? 'account'
          : 'service',
      credentialStore: _credentialStore,
      gatewayFactory: _gatewayFactory,
    );
  }

  int _candidatePriority(ProviderCredentialCandidate candidate) =>
      switch (candidate.source) {
        ProviderCredentialCandidateSource.llmAccount => 0,
        ProviderCredentialCandidateSource.service => 1,
        ProviderCredentialCandidateSource.retained => 2,
      };

  String _candidateSortKey(ProviderCredentialCandidate candidate) =>
      '${candidate.displayName}\u0000${candidate.origin}\u0000'
      '${candidate.sourceEntryId ?? ''}\u0000${candidate.sourceConfigId ?? ''}';

  Future<ProviderConfigItem> _requireLiveServiceSource({
    required String entryId,
    required String configId,
    required String expectedFingerprint,
  }) async {
    final entry = _findEntry(entryId);
    final config = entry.configs
        .where((candidate) => candidate.id == configId)
        .firstOrNull;
    if (!entry.enabled ||
        config == null ||
        !config.enabled ||
        _providerConfigFingerprint(config) != expectedFingerprint ||
        !await _credentialReferenceUsable(config)) {
      throw StateError('Source credential changed before saving.');
    }
    return config;
  }

  /// Links a picker-selected reference to an existing or explicitly new
  /// service config. Creation is opt-in so stale edits cannot recreate a
  /// removed config.
  Future<ProviderConfigItem> linkServiceCredentialCandidate({
    required String entryId,
    required ProviderConfigItem config,
    required String credentialReference,
    required String targetConnectorType,
    required bool allowDifferentOrigin,
    bool createIfMissing = false,
  }) async {
    final entry = _findEntry(entryId);
    if (!const {'ocr', 'asr', 'tts'}.contains(entry.type)) {
      throw StateError('Credentials can only be linked to OCR, ASR, or TTS.');
    }
    final targetConnector = _canonicalCredentialConnector(targetConnectorType);
    final targetOrigin = _providerOrigin(config.host);
    final previousTarget = entry.configs
        .where((item) => item.id == config.id)
        .firstOrNull;
    if (targetConnector.isEmpty || targetOrigin == null) {
      throw StateError('Provider destination is invalid.');
    }
    if (previousTarget == null && !createIfMissing) {
      throw StateError('Provider configuration was removed before saving.');
    }
    if (previousTarget == null &&
        entry.configs.any(
          (item) => item.credentialRef == credentialReference,
        )) {
      throw StateError('Credential is already attached to this provider.');
    }

    final gateway = await _gatewayFactory();
    final accounts = (await gateway.accountManagement.listAccounts())
        .where((account) => account.credentialRef == credentialReference)
        .toList(growable: false);
    if (accounts.length > 1) {
      throw StateError('Credential ownership is ambiguous.');
    }
    final matchedAccount = accounts.firstOrNull;
    final account =
        matchedAccount != null &&
            matchedAccount.authType == 'api_key' &&
            matchedAccount.status == AiGatewayAccountStatus.ready &&
            _canonicalCredentialConnector(matchedAccount.connectorType) ==
                targetConnector &&
            _providerOrigin(_accountOrigin(matchedAccount)) != null
        ? matchedAccount
        : null;
    String? sourceOrigin;
    String ownerType = 'service';
    String displayName = 'Saved credential';
    String? serviceSourceEntryId;
    String? serviceSourceConfigId;
    String? serviceSourceFingerprint;
    if (account != null) {
      sourceOrigin = _providerOrigin(_accountOrigin(account));
      ownerType = 'account';
      displayName = account.displayName;
    } else {
      final sourceEntries =
          state.entries
              .where(
                (candidate) =>
                    const {'ocr', 'asr', 'tts'}.contains(candidate.type) &&
                    candidate.enabled,
              )
              .toList()
            ..sort((left, right) => left.id.compareTo(right.id));
      final sources =
          sourceEntries
              .expand(
                (candidate) => candidate.configs.map(
                  (config) => (entry: candidate, config: config),
                ),
              )
              .where(
                (item) =>
                    item.config.credentialRef == credentialReference &&
                    item.config.enabled &&
                    item.config.typeConfig['credentialConnector'] is String &&
                    _canonicalCredentialConnector(
                          item.config.typeConfig['credentialConnector']
                              as String,
                        ) ==
                        targetConnector,
              )
              .toList()
            ..sort((left, right) {
              final entryOrder = left.entry.id.compareTo(right.entry.id);
              return entryOrder != 0
                  ? entryOrder
                  : left.config.id.compareTo(right.config.id);
            });
      final source = sources.firstOrNull;
      if (source != null) {
        final origin = _providerOrigin(source.config.host);
        if (origin == null ||
            source.config.typeConfig['credentialOrigin'] != origin ||
            !await _credentialReferenceUsable(source.config)) {
          throw StateError('Service credential is unavailable.');
        }
        sourceOrigin = origin;
        displayName = source.config.providerName;
        serviceSourceEntryId = source.entry.id;
        serviceSourceConfigId = source.config.id;
        serviceSourceFingerprint = _providerConfigFingerprint(source.config);
      } else {
        return linkStoredServiceCredential(
          entryId: entryId,
          config: config,
          connectorType: targetConnector,
          credentialReference: credentialReference,
          allowDifferentOrigin: allowDifferentOrigin,
          createIfMissing: createIfMissing,
        );
      }
    }
    if (sourceOrigin == null ||
        (await _credentialStore.read(credentialReference))?.isEmpty != false) {
      throw StateError('Credential is unavailable.');
    }
    if (sourceOrigin != targetOrigin && !allowDifferentOrigin) {
      throw StateError('Explicit approval is required for this destination.');
    }

    final index = _readCredentialIndex(
      (await SharedPreferences.getInstance()).getString(_credentialIndexKey),
    );
    final previousIndex = index[credentialReference];
    if (previousIndex != null &&
        (previousIndex['connectorType'] is! String ||
            _canonicalCredentialConnector(
                  previousIndex['connectorType'] as String,
                ) !=
                targetConnector)) {
      throw StateError('Credential connector types do not match.');
    }
    final updated = config.copy()
      ..credentialRef = credentialReference
      ..key = ''
      ..typeConfig = {
        ...config.typeConfig,
        'credentialOrigin': targetOrigin,
        'credentialConnector': targetConnector,
        'credentialConnectorType': targetConnector,
        'credentialOwnerType': ownerType,
      };
    var pendingOwnerReservation = false;
    if (account != null) {
      final lease =
          await LlmAccountMigrationService.acquireCredentialTransaction();
      try {
        await _requireStoredLlmCredentialOwner(
          accountId: account.id,
          reference: credentialReference,
          connectorType: account.connectorType,
          origin: sourceOrigin,
        );
        final liveIndex = _readCredentialIndex(
          (await SharedPreferences.getInstance()).getString(
            _credentialIndexKey,
          ),
        )[credentialReference];
        if (liveIndex != null &&
            (liveIndex['connectorType'] is! String ||
                _canonicalCredentialConnector(
                      liveIndex['connectorType'] as String,
                    ) !=
                    targetConnector)) {
          throw StateError('Credential connector types do not match.');
        }
        if (liveIndex == null) {
          await _registerCredential(
            credentialReference,
            targetConnector,
            sourceOrigin,
            displayName: displayName,
          );
        }
        LlmAccountMigrationService.reservePendingServiceCredentialOwner(
          credentialReference,
        );
        pendingOwnerReservation = true;
      } finally {
        lease.release();
      }
    } else if (previousIndex == null) {
      await _registerCredential(
        credentialReference,
        targetConnector,
        sourceOrigin,
        displayName: displayName,
      );
    }
    try {
      await _replaceConfig(
        entry,
        updated,
        allowCreate: createIfMissing && previousTarget == null,
        validateBeforePersist: account != null
            ? () async {
                await _requireStoredLlmCredentialOwner(
                  accountId: account.id,
                  reference: credentialReference,
                  connectorType: account.connectorType,
                  origin: sourceOrigin!,
                );
              }
            : serviceSourceEntryId == null
            ? null
            : () async {
                await _requireLiveServiceSource(
                  entryId: serviceSourceEntryId!,
                  configId: serviceSourceConfigId!,
                  expectedFingerprint: serviceSourceFingerprint!,
                );
              },
      );
      return updated;
    } finally {
      if (pendingOwnerReservation) {
        LlmAccountMigrationService.releasePendingServiceCredentialOwner(
          credentialReference,
        );
      }
    }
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
    final targetConnector = _canonicalCredentialConnector(targetConnectorType);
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
          _canonicalCredentialConnector(account.connectorType) !=
              targetConnector) {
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
    bool createIfMissing = false,
  }) async {
    final targetEntry = _findEntry(entryId);
    final targetExisted = targetEntry.configs.any(
      (item) => item.id == config.id,
    );
    final sourceEntry = _findEntry(sourceEntryId);
    if (!const {'ocr', 'asr', 'tts'}.contains(targetEntry.type) ||
        !const {'ocr', 'asr', 'tts'}.contains(sourceEntry.type)) {
      throw StateError('Credentials can only be linked between services.');
    }
    if (!targetExisted && !createIfMissing) {
      throw StateError('Provider configuration was removed before saving.');
    }
    final source = sourceEntry.configs
        .where((item) => item.id == sourceConfigId)
        .firstOrNull;
    if (!sourceEntry.enabled ||
        source == null ||
        source.credentialRef == null ||
        source.enabled == false) {
      throw StateError('Source credential is unavailable.');
    }
    final sourceConnector = source.typeConfig['credentialConnector'] as String?;
    final targetConnector =
        config.typeConfig['credentialConnectorType'] as String?;
    if (sourceConnector == null ||
        targetConnector == null ||
        _canonicalCredentialConnector(sourceConnector) !=
            _canonicalCredentialConnector(targetConnector)) {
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
    final sourceFingerprint = _providerConfigFingerprint(source);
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
        'credentialConnector': _canonicalCredentialConnector(sourceConnector),
        'credentialConnectorType': _canonicalCredentialConnector(
          sourceConnector,
        ),
        'credentialOwnerType': source.typeConfig['credentialOwnerType'],
      };
    await _replaceConfig(
      targetEntry,
      updated,
      allowCreate: createIfMissing && !targetExisted,
      validateBeforePersist: () async {
        final liveSource = await _requireLiveServiceSource(
          entryId: sourceEntryId,
          configId: sourceConfigId,
          expectedFingerprint: sourceFingerprint,
        );
        if (liveSource.credentialRef != source.credentialRef) {
          throw StateError('Source credential changed before saving.');
        }
      },
    );
    return updated;
  }

  /// Creates a new LLM API-key account from an active service credential.
  /// The Gateway validates connector, endpoint origin, and duplicate IDs
  /// again inside its account transaction before publishing the reference.
  Future<AiGatewayAccount> createLlmAccountFromServiceCredential({
    required AiGatewayAccount account,
    required String sourceEntryId,
    required String sourceConfigId,
    required bool allowDifferentOrigin,
  }) async {
    final sourceEntry = _findEntry(sourceEntryId);
    final source = sourceEntry.configs
        .where((config) => config.id == sourceConfigId)
        .firstOrNull;
    if (!const {'ocr', 'asr', 'tts'}.contains(sourceEntry.type) ||
        source == null ||
        !sourceEntry.enabled ||
        !source.enabled ||
        source.credentialRef == null ||
        account.authType != 'api_key' ||
        account.credentialRef != null ||
        _canonicalCredentialConnector(account.connectorType) !=
            _canonicalCredentialConnector(
              source.typeConfig['credentialConnector'] as String? ?? '',
            ) ||
        _providerOrigin(source.host) == null ||
        source.typeConfig['credentialOrigin'] != _providerOrigin(source.host) ||
        !await _credentialReferenceUsable(source)) {
      throw StateError('Compatible service credential was not found.');
    }
    return (await _gatewayFactory()).accountManagement
        .createAccountWithCredentialReference(
          account: account,
          credentialRef: source.credentialRef!,
          allowDifferentOrigin: allowDifferentOrigin,
        );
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
    if (!const {'ocr', 'asr', 'tts'}.contains(sourceEntry.type) ||
        !sourceEntry.enabled) {
      throw StateError('Only service credentials can be linked to LLM.');
    }
    final source = sourceEntry.configs
        .where((config) => config.id == sourceConfigId)
        .firstOrNull;
    final reference = source?.credentialRef;
    if (source == null ||
        reference == null ||
        !source.enabled ||
        _providerOrigin(source.host) == null) {
      throw StateError('Source credential is unavailable.');
    }
    if (!await _credentialReferenceUsable(source)) {
      throw StateError('Source credential is unavailable.');
    }
    final gateway = await _gatewayFactory();
    final accounts = await gateway.accountManagement.listAccounts();
    final account = accounts.where((item) => item.id == accountId).firstOrNull;
    if (account == null ||
        account.authType != 'api_key' ||
        _canonicalCredentialConnector(account.connectorType) !=
            _canonicalCredentialConnector(
              source.typeConfig['credentialConnector'] as String? ?? '',
            )) {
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
    await _runMutation(() async {
      final gateway = await _gatewayFactory();
      if ((await gateway.accountManagement.listAccounts()).any(
        (account) => account.credentialRef == reference,
      )) {
        throw StateError('Credential is still linked to an account.');
      }
      final lease =
          await LlmAccountMigrationService.acquireCredentialTransaction();
      try {
        if (LlmAccountMigrationService.hasPendingServiceCredentialOwner(
              reference,
            ) ||
            credentialImpact(reference).isNotEmpty ||
            await _storedProviderEntriesReferenceCredential(reference) ||
            await _storedLlmAccountsReferenceCredential(reference)) {
          throw StateError(
            'Credential is still linked to a service or account.',
          );
        }
        final prefs = await SharedPreferences.getInstance();
        final previous = _readCredentialIndex(
          prefs.getString(_credentialIndexKey),
        )[reference];
        final previousSecret = await _credentialStore.read(reference);
        try {
          await _setCredentialIndex(reference, null);
          if (await _storedProviderEntriesReferenceCredential(reference)) {
            await _setCredentialIndex(reference, previous);
            throw StateError('Credential is still linked to a service.');
          }
          await _credentialStore.delete(reference);
          if (await _storedProviderEntriesReferenceCredential(reference)) {
            if (previousSecret != null) {
              await _credentialStore.write(reference, previousSecret);
            }
            await _setCredentialIndex(reference, previous);
            throw StateError('Credential is still linked to a service.');
          }
        } catch (_) {
          await _setCredentialIndex(reference, previous);
          if (previousSecret != null &&
              await _credentialStore.read(reference) == null) {
            await _credentialStore.write(reference, previousSecret);
          }
          rethrow;
        }
      } finally {
        lease.release();
      }
    });
  }

  Future<bool> _storedProviderEntriesReferenceCredential(
    String reference,
  ) async {
    final raw = (await SharedPreferences.getInstance()).getString(
      'provider_entries',
    );
    if (raw == null || raw.isEmpty) return false;
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw StateError('Provider settings cannot be read safely.');
    }
    for (final entry in decoded.whereType<Map>()) {
      final configs = entry['configs'];
      if (configs is List &&
          configs.whereType<Map>().any(
            (config) => config['credentialRef'] == reference,
          )) {
        return true;
      }
    }
    return false;
  }

  Future<bool> _storedLlmAccountsReferenceCredential(String reference) async {
    final raw = (await SharedPreferences.getInstance()).getString(
      LlmAccountMigrationService.accountsPreferenceKey,
    );
    if (raw == null || raw.isEmpty) return false;
    final decoded = jsonDecode(raw);
    if (decoded is! Map || decoded['items'] is! List) {
      throw StateError('LLM accounts cannot be read safely.');
    }
    return (decoded['items'] as List).whereType<Map>().any(
      (account) => account['credentialRef'] == reference,
    );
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
    final unused =
        <({String reference, String connectorType, String origin})>[];
    for (final entry in index.entries) {
      final connector = entry.value['connectorType'];
      final origin = entry.value['origin'];
      if (linked.contains(entry.key) ||
          connector is! String ||
          connector.trim().isEmpty ||
          origin is! String ||
          _providerOrigin(origin) != origin ||
          (await _credentialStore.read(entry.key))?.isEmpty != false) {
        continue;
      }
      unused.add((
        reference: entry.key,
        connectorType: connector,
        origin: origin,
      ));
    }
    return unused;
  }

  Future<ProviderConfigItem> linkStoredServiceCredential({
    required String entryId,
    required ProviderConfigItem config,
    required String connectorType,
    required String credentialReference,
    required bool allowDifferentOrigin,
    bool createIfMissing = false,
  }) async {
    late ProviderConfigItem result;
    await _runMutation(() async {
      final entry = _findEntry(entryId);
      final expectedTarget = entry.configs
          .where((item) => item.id == config.id)
          .firstOrNull;
      final targetExisted = expectedTarget != null;
      if (!const {'ocr', 'asr', 'tts'}.contains(entry.type)) {
        throw StateError('Credentials can only be linked to OCR, ASR, or TTS.');
      }
      if (!targetExisted && !createIfMissing) {
        throw StateError('Provider configuration was removed before saving.');
      }
      if (credentialImpact(credentialReference).isNotEmpty ||
          await _storedProviderEntriesReferenceCredential(
            credentialReference,
          ) ||
          await _storedLlmAccountsReferenceCredential(credentialReference)) {
        throw StateError('Credential is not an unused retained credential.');
      }
      final index = _readCredentialIndex(
        (await SharedPreferences.getInstance()).getString(_credentialIndexKey),
      );
      final metadata = index[credentialReference];
      final targetOrigin = _providerOrigin(config.host);
      final sourceOrigin = metadata?['origin'];
      final normalizedConnector = _canonicalCredentialConnector(connectorType);
      if (metadata == null ||
          targetOrigin == null ||
          metadata['connectorType'] is! String ||
          _canonicalCredentialConnector(metadata['connectorType'] as String) !=
              normalizedConnector ||
          sourceOrigin is! String ||
          _providerOrigin(sourceOrigin) != sourceOrigin ||
          (sourceOrigin != targetOrigin && !allowDifferentOrigin) ||
          (await _credentialStore.read(credentialReference))?.isEmpty !=
              false) {
        throw StateError('Compatible stored credential was not found.');
      }
      final updated = config.copy()
        ..credentialRef = credentialReference
        ..key = ''
        ..typeConfig = {
          ...config.typeConfig,
          'credentialOrigin': targetOrigin,
          'credentialConnector': normalizedConnector,
          'credentialConnectorType': normalizedConnector,
          'credentialOwnerType': 'service',
        };
      await _replaceConfigInMutation(
        entry,
        updated,
        expectedFingerprint: expectedTarget == null
            ? null
            : _providerConfigFingerprint(expectedTarget),
        allowCreate: createIfMissing && !targetExisted,
      );
      result = updated;
    });
    return result;
  }

  Future<void> _registerCredential(
    String reference,
    String connectorType,
    String origin, {
    String? displayName,
  }) async {
    final normalizedConnector = _canonicalCredentialConnector(connectorType);
    if (normalizedConnector.isEmpty || _providerOrigin(origin) != origin) {
      throw StateError('Credential ownership is invalid.');
    }
    final prefs = await SharedPreferences.getInstance();
    final current = _readCredentialIndex(
      prefs.getString(_credentialIndexKey),
    )[reference];
    if (current != null) {
      if (current['connectorType'] is! String ||
          _canonicalCredentialConnector(current['connectorType'] as String) !=
              normalizedConnector ||
          current['origin'] is! String ||
          _providerOrigin(current['origin'] as String) != current['origin']) {
        throw StateError('Credential ownership is invalid.');
      }
      return;
    }
    await _setCredentialIndex(reference, {
      'connectorType': normalizedConnector,
      'origin': origin,
      if (displayName != null && displayName.trim().isNotEmpty)
        'displayName': displayName.trim(),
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

  Future<void> _replaceConfig(
    ProviderEntry entry,
    ProviderConfigItem config, {
    bool allowCreate = false,
    Future<void> Function()? validateBeforePersist,
  }) {
    final expectedConfig = entry.configs
        .where((current) => current.id == config.id)
        .firstOrNull;
    final expectedFingerprint = expectedConfig == null
        ? null
        : _providerConfigFingerprint(expectedConfig);
    return _runMutation(
      () => _replaceConfigInMutation(
        entry,
        config,
        expectedFingerprint: expectedFingerprint,
        allowCreate: allowCreate,
        validateBeforePersist: validateBeforePersist,
      ),
    );
  }

  Future<void> _replaceConfigInMutation(
    ProviderEntry entry,
    ProviderConfigItem config, {
    required String? expectedFingerprint,
    bool allowCreate = false,
    Future<void> Function()? validateBeforePersist,
  }) async {
    await _reloadBeforeMutationIfNeeded();
    final currentEntry = _findEntry(entry.id);
    final currentConfig = currentEntry.configs
        .where((current) => current.id == config.id)
        .firstOrNull;
    final exists = currentConfig != null;
    if (exists && allowCreate) {
      throw StateError('Provider configuration already exists.');
    }
    if (!exists && !allowCreate) {
      throw StateError('Provider configuration was removed before saving.');
    }
    if (currentConfig != null &&
        (expectedFingerprint == null ||
            _providerConfigFingerprint(currentConfig) != expectedFingerprint)) {
      throw StateError(
        'Provider configuration changed before it could be saved.',
      );
    }
    if (!exists &&
        state.entries.any(
          (candidate) =>
              candidate.id != currentEntry.id &&
              candidate.configs.any((item) => item.id == config.id),
        )) {
      throw StateError('Provider configuration already exists.');
    }
    await validateBeforePersist?.call();
    final updatedEntry = ProviderEntry(
      id: currentEntry.id,
      type: currentEntry.type,
      name: currentEntry.name,
      enabled: currentEntry.enabled,
      legacyFields: currentEntry.legacyFields,
      configs: [
        for (final current in currentEntry.configs)
          if (current.id == config.id) config else current,
        if (!exists) config,
      ],
    );
    await _update(currentEntry.id, updatedEntry, requirePersistence: true);
  }

  String _providerConfigFingerprint(ProviderConfigItem config) => sha256
      .convert(utf8.encode(jsonEncode(config.toCredentialMigrationMap())))
      .toString();

  Future<AiGatewayAccount> _findApiKeyAccount(
    String reference,
    String connector,
  ) async {
    final gateway = await _gatewayFactory();
    final accounts = await gateway.accountManagement.listAccounts();
    final matches = accounts.where(
      (account) =>
          account.credentialRef == reference &&
          _canonicalCredentialConnector(account.connectorType) ==
              _canonicalCredentialConnector(connector) &&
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
      final accounts =
          (await (await _gatewayFactory()).accountManagement.listAccounts())
              .where(
                (account) =>
                    account.credentialRef == reference &&
                    _canonicalCredentialConnector(account.connectorType) ==
                        _canonicalCredentialConnector(connector) &&
                    account.authType == 'api_key',
              )
              .toList(growable: false);
      if (accounts.isNotEmpty) {
        return accounts.length == 1 &&
            accounts.single.status == AiGatewayAccountStatus.ready &&
            (await _credentialStore.read(reference))?.isNotEmpty == true;
      }
      return _hasLiveServiceCredentialOwner(
        reference,
        connector,
        entries: entries,
      );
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
              item.config.typeConfig['credentialConnector'] is String &&
              _canonicalCredentialConnector(
                    item.config.typeConfig['credentialConnector'] as String,
                  ) ==
                  _canonicalCredentialConnector(connector) &&
              item.entry.enabled &&
              item.config.enabled,
        )
        .firstOrNull;
    return owner != null;
  }

  bool _hasLiveServiceCredentialOwner(
    String reference,
    String connector, {
    List<ProviderEntry>? entries,
  }) {
    final owners = (entries ?? state.entries)
        .where((entry) => const {'ocr', 'asr', 'tts'}.contains(entry.type))
        .expand(
          (entry) =>
              entry.configs.map((config) => (entry: entry, config: config)),
        )
        .where((item) {
          final origin = _providerOrigin(item.config.host);
          return item.entry.enabled &&
              item.config.enabled &&
              item.config.credentialRef == reference &&
              item.config.typeConfig['credentialConnector'] is String &&
              _canonicalCredentialConnector(
                    item.config.typeConfig['credentialConnector'] as String,
                  ) ==
                  _canonicalCredentialConnector(connector) &&
              item.config.typeConfig['credentialOwnerType'] == 'account' &&
              origin != null &&
              item.config.typeConfig['credentialOrigin'] == origin;
        });
    return owners.isNotEmpty;
  }

  String _accountOrigin(AiGatewayAccount account) =>
      account.endpointConfig['baseUrl'] as String? ??
      account.endpointConfig['url'] as String? ??
      '';

  Future<void> _requireStoredLlmCredentialOwner({
    required String accountId,
    required String reference,
    required String connectorType,
    required String origin,
  }) async {
    final raw = (await SharedPreferences.getInstance()).getString(
      LlmAccountMigrationService.accountsPreferenceKey,
    );
    if (raw == null || raw.isEmpty) {
      throw StateError('Account credential is unavailable.');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map || decoded['items'] is! List) {
      throw StateError('LLM accounts cannot be read safely.');
    }
    final owners = (decoded['items'] as List)
        .whereType<Map>()
        .where((account) => account['id'] == accountId)
        .toList(growable: false);
    if (owners.length != 1) {
      throw StateError('Account credential is unavailable.');
    }
    final account = owners.single;
    final endpoint = account['endpointConfig'];
    final rawEndpoint = endpoint is Map
        ? endpoint['baseUrl'] ?? endpoint['url'] ?? endpoint['host']
        : null;
    final accountOrigin = rawEndpoint is String
        ? _providerOrigin(rawEndpoint)
        : null;
    if (account['credentialRef'] != reference ||
        account['authType'] != 'api_key' ||
        account['status'] != AiGatewayAccountStatus.ready.name ||
        account['connectorType'] is! String ||
        _canonicalCredentialConnector(account['connectorType'] as String) !=
            _canonicalCredentialConnector(connectorType) ||
        accountOrigin != origin ||
        (await _credentialStore.read(reference))?.isEmpty != false) {
      throw StateError('Account credential is unavailable.');
    }
  }

  String _canonicalCredentialConnector(String value) =>
      LlmConnectorRegistry.canonicalId(value.trim().toLowerCase());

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
    final builtinIds = builtinMcpProviderGroups
        .map((group) => group.id)
        .toSet();
    groups.addAll(
      saved.values
          .where((group) => !builtinIds.contains(group.id))
          .map(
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
  Future<void> addFirst(ProviderEntry entry) =>
      _runMutation(() => _addFirst(entry));

  Future<void> _addFirst(ProviderEntry entry) async {
    await _reloadBeforeMutationIfNeeded();
    await _setStateAndPersist(
      state.copyWith(entries: [entry, ...state.entries]),
      persistMcpGroups: false,
    );
  }

  /// 更新条目
  Future<void> update(
    String id,
    ProviderEntry updated, {
    bool requirePersistence = false,
  }) => _runMutation(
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
    final current = state.entries[index];
    if (current.type != 'llm') {
      final retainedReferences = updated.configs
          .map((config) => config.credentialRef)
          .whereType<String>()
          .toSet();
      await _retainDetachedServiceCredentials(
        current.configs.where(
          (config) =>
              config.credentialRef != null &&
              !retainedReferences.contains(config.credentialRef),
        ),
      );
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
        persistMcpGroups: false,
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
    final removed = _findEntry(id);
    if (removed.type != 'llm') {
      await _retainDetachedServiceCredentials(removed.configs);
    }
    await _setStateAndPersist(
      state.copyWith(entries: state.entries.where((e) => e.id != id).toList()),
      persistMcpGroups: false,
    );
  }

  Future<void> _retainDetachedServiceCredentials(
    Iterable<ProviderConfigItem> configs,
  ) async {
    for (final config in configs) {
      final reference = config.credentialRef;
      final connector = config.typeConfig['credentialConnector'] as String?;
      final origin = _providerOrigin(config.host);
      if (reference == null ||
          connector == null ||
          origin == null ||
          config.typeConfig['credentialOrigin'] != origin) {
        continue;
      }
      await _registerCredential(
        reference,
        connector,
        origin,
        displayName: config.providerName,
      );
    }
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
    final current = state.mcpGroups
        .where((group) => group.id == updated.id)
        .firstOrNull;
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
      persistMcpGroups: false,
    );
  }

  Future<void> setBuiltinToolEnabled(String name, bool enabled) =>
      _runMutation(() async {
        await _reloadBeforeMutationIfNeeded();
        final disabled = Set<String>.of(state.disabledBuiltinToolNames);
        if (enabled) {
          disabled.remove(name);
        } else {
          disabled.add(name);
        }
        await _setStateAndPersist(
          state.copyWith(disabledBuiltinToolNames: disabled),
          persistMcpGroups: false,
        );
      });
}
