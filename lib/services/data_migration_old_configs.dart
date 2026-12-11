part of 'data_migration_service.dart';

/// 损坏备份上限（对齐 provider_config_persistence 的约定）。
const int _kMaxCorruptBackups = 3;

/// 隔离损坏数据：写入带时间戳的 key（如 `provider_entries_corrupt_123`），
/// 只保留最近 [_kMaxCorruptBackups] 份。
///
/// 使用时间戳而非固定 key：固定 key 会被下一次隔离事件覆盖，丢失
/// 前一份损坏证据（例如备份恢复重新引入损坏数据时）。
Future<void> _quarantineCorruptData(
  StartupMigrationPreferences prefs,
  String keyPrefix,
  String corruptJson,
) async {
  try {
    final backupKey =
        '${keyPrefix}_corrupt_${DateTime.now().millisecondsSinceEpoch}';
    if (!await prefs.setString(backupKey, corruptJson) ||
        await prefs.getString(backupKey) != corruptJson) {
      throw StateError('Unable to verify quarantined $keyPrefix data.');
    }
    // 只保留最近的 N 份
    final keys = (await prefs.getKeys()).toList()
      ..sort()
      ..retainWhere((k) => k.startsWith('${keyPrefix}_corrupt_'));
    while (keys.length > _kMaxCorruptBackups) {
      final key = keys.removeAt(0);
      await prefs.remove(key);
      if (await prefs.containsKey(key)) {
        throw StateError('Unable to prune quarantined $keyPrefix data.');
      }
    }
    debugPrint('[DataMigrationService] 已隔离损坏数据到 $backupKey');
  } catch (error, stackTrace) {
    if (error is StartupPreferencesUnavailable ||
        error is StartupDataValidationUnavailable) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    Error.throwWithStackTrace(
      StartupDataValidationUnavailable.migration(error),
      stackTrace,
    );
  }
}

Future<void> _removeMigratedPreference(
  StartupMigrationPreferences prefs,
  String key,
) async {
  try {
    await prefs.remove(key);
    if (await prefs.containsKey(key)) {
      throw StateError('Unable to remove migrated preference "$key".');
    }
  } catch (error, stackTrace) {
    if (error is StartupPreferencesUnavailable ||
        error is StartupDataValidationUnavailable) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    Error.throwWithStackTrace(
      StartupDataValidationUnavailable.migration(error),
      stackTrace,
    );
  }
}

Future<void> _writeMigratedPreference(
  StartupMigrationPreferences prefs,
  String key,
  String value,
) async {
  try {
    if (!await prefs.setString(key, value) ||
        await prefs.getString(key) != value) {
      throw StateError('Unable to verify migrated preference "$key".');
    }
  } catch (error, stackTrace) {
    if (error is StartupPreferencesUnavailable ||
        error is StartupDataValidationUnavailable) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    Error.throwWithStackTrace(
      StartupDataValidationUnavailable.migration(error),
      stackTrace,
    );
  }
}

// ====================================================================
// 旧配置迁移（v0→v1 相关，从 DataMigrationService 拆出控制行数）
// ====================================================================

/// 旧 chat_configs 迁移辅助（同库可见，外部仍通过
/// DataMigrationService 的私有静态委托调用）。
class DataMigrationOldConfigs {
  static StartupMigrationPreferences _migrationPreferences(Object preferences) {
    if (preferences is StartupMigrationPreferences) return preferences;
    if (preferences is SharedPreferences) {
      return StartupMigrationPreferences.forLegacyPreferences(preferences);
    }
    throw ArgumentError.value(
      preferences,
      'preferences',
      'Expected a startup migration preference adapter.',
    );
  }

  /// 迁移旧版 chat_configs（被重构删除的格式）到 provider_entries。
  static Future<void> migrateOldChatConfigs(Object preferences) async {
    final prefs = _migrationPreferences(preferences);
    final oldJson = await prefs.getString('chat_configs');
    if (oldJson == null || oldJson.isEmpty) return;

    try {
      final prepared = await _prepareLegacyChatConfigs(oldJson);
      final status = prepared['status'];
      final malformedEntryCount = prepared['malformedEntryCount'];
      if ((status == 'ready' || status == 'empty') &&
          malformedEntryCount is int &&
          malformedEntryCount > 0) {
        await _quarantineCorruptData(prefs, 'chat_configs', oldJson);
      }
      if (status == 'parseError') {
        debugPrint(
          '[DataMigrationService] Failed to migrate old chat configs: '
          '${prepared['error']}',
        );
        await _quarantineCorruptData(prefs, 'chat_configs', oldJson);
        await _removeMigratedPreference(prefs, 'chat_selected_config_id');
        await _removeMigratedPreference(prefs, 'chat_configs');
        return;
      }
      if (status == 'notList') {
        debugPrint(
          '[DataMigrationService] chat_configs 不是合法数组，'
          '隔离后清理旧配置',
        );
        await _quarantineCorruptData(prefs, 'chat_configs', oldJson);
        await _removeMigratedPreference(prefs, 'chat_selected_config_id');
        await _removeMigratedPreference(prefs, 'chat_configs');
        return;
      }
      if (status == 'empty') {
        await _removeMigratedPreference(prefs, 'chat_selected_config_id');
        await _removeMigratedPreference(prefs, 'chat_configs');
        return;
      }
      if (status != 'ready' || prepared['payload'] is! String) {
        throw StartupDataValidationUnavailable.isolate(
          StateError('Invalid legacy chat config migration result.'),
        );
      }

      String? existingJson;
      try {
        existingJson = await prefs.getString('provider_entries');
      } catch (error) {
        if (error is StartupPreferencesUnavailable) rethrow;
      }

      final merged = await _mergeLegacyChatConfigs(
        prepared['payload']! as String,
        existingJson,
      );
      if (merged['corruptExisting'] == true) {
        debugPrint(
          '[DataMigrationService] 现有 provider_entries 不是'
          '合法数组，开始隔离',
        );
        await _quarantineCorruptData(prefs, 'provider_entries', existingJson!);
      }
      if (merged['status'] == 'write') {
        final payload = merged['payload'];
        if (payload is! String) {
          throw StartupDataValidationUnavailable.isolate(
            StateError('Missing migrated provider entries.'),
          );
        }
        await _writeMigratedPreference(prefs, 'provider_entries', payload);
        debugPrint(
          '[DataMigrationService] Migrated ${prepared['legacyConfigCount']} old chat config(s) to provider_entries',
        );
      } else if (merged['status'] != 'alreadyMigrated') {
        throw StartupDataValidationUnavailable.isolate(
          StateError('Invalid legacy chat config merge result.'),
        );
      }

      await _removeMigratedPreference(prefs, 'chat_selected_config_id');
      await _removeMigratedPreference(prefs, 'chat_configs');
    } catch (error, stackTrace) {
      debugPrint(
        '[DataMigrationService] Failed to migrate old chat configs: $error',
      );
      if (error is StartupPreferencesUnavailable ||
          error is StartupDataValidationUnavailable) {
        Error.throwWithStackTrace(error, stackTrace);
      }
      Error.throwWithStackTrace(
        StartupDataValidationUnavailable.migration(error),
        stackTrace,
      );
    }
  }

  /// 修复 provider_entries 中所有条目的 id 字段不为空。
  ///
  /// 旧版数据中某些条目的 id 可能为 null，导致 ProviderEntry.fromMap()
  /// 在 `map['id'] as String` 处抛出 TypeError，进而引发闪退。
  static Future<void> fixNullIdsInProviderEntries(Object preferences) async {
    final prefs = _migrationPreferences(preferences);
    final json = await prefs.getString('provider_entries');
    if (json == null || json.isEmpty) return;

    try {
      final migrated = await _fixProviderEntries(json);
      if (migrated['status'] == 'parseError') {
        debugPrint(
          '[DataMigrationService] Failed to fix provider entries: '
          '${migrated['error']}',
        );
        await _quarantineCorruptData(prefs, 'provider_entries', json);
        await _writeMigratedPreference(prefs, 'provider_entries', '[]');
        return;
      }
      if (migrated['status'] == 'notList') {
        debugPrint(
          '[DataMigrationService] provider_entries 不是合法数组，'
          '已隔离并重置为空列表',
        );
        await _quarantineCorruptData(prefs, 'provider_entries', json);
        await _writeMigratedPreference(prefs, 'provider_entries', '[]');
        return;
      }
      if (migrated['status'] != 'ok') {
        throw StartupDataValidationUnavailable.isolate(
          StateError('Invalid provider entry migration result.'),
        );
      }
      if (migrated['changed'] == true) {
        final payload = migrated['payload'];
        if (payload is! String) {
          throw StartupDataValidationUnavailable.isolate(
            StateError('Missing migrated provider entries.'),
          );
        }
        await _writeMigratedPreference(prefs, 'provider_entries', payload);
        debugPrint(
          '[DataMigrationService] Fixed null IDs/types in provider_entries',
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[DataMigrationService] Failed to fix provider entries: '
        '$error',
      );
      if (error is StartupPreferencesUnavailable ||
          error is StartupDataValidationUnavailable) {
        Error.throwWithStackTrace(error, stackTrace);
      }
      Error.throwWithStackTrace(
        StartupDataValidationUnavailable.migration(error),
        stackTrace,
      );
    }
  }

  static Future<Map<String, Object?>> _prepareLegacyChatConfigs(
    String raw,
  ) async {
    if (kIsWeb) return json_parser.prepareLegacyChatConfigsWeb(raw);
    if (_isFlutterTest) return _prepareLegacyChatConfigsSync(raw);
    try {
      return await data_migration_isolate.runInIsolate(
        () => _prepareLegacyChatConfigsSync(raw),
      );
    } catch (error) {
      throw StartupDataValidationUnavailable.isolate(error);
    }
  }

  static Future<Map<String, Object?>> _mergeLegacyChatConfigs(
    String migratedConfigs,
    String? existingEntries,
  ) async {
    if (kIsWeb) {
      return json_parser.mergeLegacyChatConfigsWeb(
        migratedConfigs,
        existingEntries,
      );
    }
    if (_isFlutterTest) {
      return _mergeLegacyChatConfigsSync(migratedConfigs, existingEntries);
    }
    try {
      return await data_migration_isolate.runInIsolate(
        () => _mergeLegacyChatConfigsSync(migratedConfigs, existingEntries),
      );
    } catch (error) {
      throw StartupDataValidationUnavailable.isolate(error);
    }
  }

  static Future<Map<String, Object?>> _fixProviderEntries(String raw) async {
    if (kIsWeb) return json_parser.fixProviderEntriesWeb(raw);
    if (_isFlutterTest) return _fixProviderEntriesSync(raw);
    try {
      return await data_migration_isolate.runInIsolate(
        () => _fixProviderEntriesSync(raw),
      );
    } catch (error) {
      throw StartupDataValidationUnavailable.isolate(error);
    }
  }
}

Map<String, Object?> _prepareLegacyChatConfigsSync(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (error) {
    return {'status': 'parseError', 'error': error.toString()};
  }
  if (decoded is! List) return {'status': 'notList'};

  final oldList = decoded.whereType<Map<String, dynamic>>().toList();
  final malformedEntryCount = decoded.length - oldList.length;
  if (oldList.isEmpty) {
    return {'status': 'empty', 'malformedEntryCount': malformedEntryCount};
  }

  final migratedConfigs = <Map<String, dynamic>>[];
  for (final oldItem in oldList) {
    final rawModels = oldItem['models'];
    final oldModels = rawModels is List
        ? rawModels.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    final models = oldModels.map((model) {
      final typeConfig = model['typeConfig'] is Map
          ? Map<String, dynamic>.from(model['typeConfig'] as Map)
          : <String, dynamic>{};
      final temperature = model['temperature'];
      if (temperature != null) typeConfig['temperature'] = temperature;
      final context = model['maxTokens'] ?? model['context'];
      if (context != null) typeConfig['context'] = context;
      final rawModelId = model['modelId'];
      final rawModelName = model['name'];
      final modelId = rawModelId is String && rawModelId.isNotEmpty
          ? rawModelId
          : rawModelName is String
          ? rawModelName
          : '';
      final modelName = rawModelName is String && rawModelName.isNotEmpty
          ? rawModelName
          : modelId;
      return <String, dynamic>{
        'name': modelName,
        'modelId': modelId,
        'supportStream': model['supportStream'] is bool
            ? model['supportStream'] as bool
            : true,
        'typeConfig': typeConfig,
      };
    }).toList();
    migratedConfigs.add(<String, dynamic>{
      'providerName': oldItem['providerName'] is String
          ? oldItem['providerName']
          : '',
      'host': oldItem['host'] is String ? oldItem['host'] : '',
      'key': oldItem['key'] is String ? oldItem['key'] : '',
      if (oldItem['credentialRef'] is String &&
          (oldItem['credentialRef'] as String).isNotEmpty)
        'credentialRef': oldItem['credentialRef'],
      if (oldItem['publicKey'] is String &&
          (oldItem['publicKey'] as String).isNotEmpty)
        'publicKey': oldItem['publicKey'],
      'models': models,
    });
  }

  return {
    'status': 'ready',
    'legacyConfigCount': oldList.length,
    'malformedEntryCount': malformedEntryCount,
    'payload': jsonEncode(migratedConfigs),
  };
}

Map<String, Object?> _mergeLegacyChatConfigsSync(
  String migratedConfigsJson,
  String? existingJson,
) {
  final decodedMigratedConfigs = jsonDecode(migratedConfigsJson) as List;
  final migratedConfigs = <Map<String, dynamic>>[];
  final migratedIdentities = <String>{};
  for (final config
      in decodedMigratedConfigs.whereType<Map<String, dynamic>>()) {
    for (final previous in migratedConfigs) {
      if (!_sameLegacyConfigSlot(previous, config)) continue;
      _validateLegacyCredentialCompatibility(previous, config);
      _mergeLegacyCredentialMetadata(previous, config);
    }
    if (migratedIdentities.add(_legacyChatConfigIdentity(config))) {
      migratedConfigs.add(config);
    }
  }

  List<Map<String, dynamic>> existingEntries = [];
  var corruptExisting = false;
  if (existingJson != null && existingJson.isNotEmpty) {
    try {
      final decoded = jsonDecode(existingJson);
      if (decoded is! List) {
        corruptExisting = true;
      } else {
        existingEntries = decoded.whereType<Map<String, dynamic>>().toList();
        corruptExisting = existingEntries.length != decoded.length;
      }
    } catch (_) {
      corruptExisting = true;
    }
  }

  final usableLlmEntryIndexes = <int>[];
  for (var index = 0; index < existingEntries.length; index++) {
    final entry = existingEntries[index];
    if (entry['type'] != 'llm' || entry['id'] == 'builtin_llm') continue;
    try {
      final parsed = ProviderEntry.fromMap(entry);
      if (parsed.configs.isEmpty) continue;
      jsonEncode(parsed.toMap());
    } catch (_) {
      continue;
    }
    usableLlmEntryIndexes.add(index);
  }

  if (usableLlmEntryIndexes.isEmpty) {
    existingEntries.add({
      'id': 'migrated_llm',
      'type': 'llm',
      'name': 'LLM供应商',
      'configs': migratedConfigs,
    });
    return {
      'status': 'write',
      'corruptExisting': corruptExisting,
      'payload': jsonEncode(existingEntries),
    };
  }

  final representedIdentities = <String>{};
  final mergedCredentialMetadata = <String>{};
  var changed = false;
  final topLevelIndexes = <int>{};
  final topLevelMatchIndexes = <int>{};
  for (final entryIndex in usableLlmEntryIndexes) {
    final existingEntry = existingEntries[entryIndex];
    final rawConfigs = existingEntry['configs'];
    if (rawConfigs is List) {
      for (final config in rawConfigs.whereType<Map<String, dynamic>>()) {
        representedIdentities.add(_legacyChatConfigIdentity(config));
        for (final migrated in migratedConfigs) {
          if (!_sameLegacyConfigSlot(config, migrated)) continue;
          _validateLegacyCredentialCompatibility(config, migrated);
          if (_hasCredentialMetadata(migrated)) {
            changed =
                _mergeLegacyCredentialMetadata(config, migrated) || changed;
            if (_legacyChatConfigIdentity(config) ==
                _legacyChatConfigIdentity(migrated)) {
              mergedCredentialMetadata.add(
                _legacyChatConfigIdentity(migrated),
              );
            }
          }
        }
      }
    } else {
      topLevelIndexes.add(entryIndex);
      final prepared = _prepareLegacyChatConfigsSync(
        jsonEncode([existingEntry]),
      );
      final normalized = (jsonDecode(prepared['payload']! as String) as List)
          .whereType<Map<String, dynamic>>()
          .single;
      for (final migrated in migratedConfigs) {
        if (!_sameLegacyConfigSlot(normalized, migrated)) continue;
        _validateLegacyCredentialCompatibility(normalized, migrated);
        if (normalized['key'] == migrated['key']) {
          topLevelMatchIndexes.add(entryIndex);
          representedIdentities.add(
            _legacyChatConfigIdentity(normalized, legacyFormat: true),
          );
          if (_hasCredentialMetadata(migrated)) {
            changed =
                _mergeLegacyCredentialMetadata(normalized, migrated) || changed;
            if (_legacyChatConfigIdentity(normalized, legacyFormat: true) ==
                _legacyChatConfigIdentity(migrated)) {
              mergedCredentialMetadata.add(
                _legacyChatConfigIdentity(migrated),
              );
            }
          }
        }
      }
      // Keep the normalized form available for the promotion performed below.
      existingEntry['_migrationNormalizedConfig'] = normalized;
    }
  }

  // A single usable LLM entry with a top-level legacy config has an
  // unambiguous destination for unmatched incoming configs. With multiple
  // usable entries, unmatched configs cannot be assigned safely.
  if (usableLlmEntryIndexes.length > 1) {
    for (final entryIndex in topLevelIndexes) {
      if (!topLevelMatchIndexes.contains(entryIndex)) {
        throw StateError('Cannot safely merge legacy LLM configurations.');
      }
    }
  }

  final matchedMigratedIdentities = <String>{};
  for (final entryIndex in topLevelIndexes) {
    final entry = existingEntries[entryIndex];
    final normalized = entry.remove('_migrationNormalizedConfig');
    final configs = <Map<String, dynamic>>[
      if (normalized is Map<String, dynamic>) normalized,
    ];
    final represented = configs
        .map((config) => _legacyChatConfigIdentity(config, legacyFormat: true))
        .toSet();
    for (final migrated in migratedConfigs) {
      final identity = _legacyChatConfigIdentity(migrated);
      final belongsToTopLevel =
          _sameLegacyConfigSlot(normalized!, migrated) &&
          normalized['key'] == migrated['key'];
      if (belongsToTopLevel) matchedMigratedIdentities.add(identity);
      if (mergedCredentialMetadata.contains(identity) || !belongsToTopLevel) {
        continue;
      }
      if (represented.add(identity)) {
        configs.add(migrated);
        representedIdentities.add(identity);
        changed = true;
      }
    }
    entry['configs'] = configs;
    entry.remove('providerName');
    entry.remove('host');
    entry.remove('key');
    entry.remove('models');
    changed = true;
  }

  if (topLevelIndexes.isNotEmpty) {
    final topLevelDestination = existingEntries[topLevelIndexes.first];
    final destinationConfigs = topLevelDestination['configs'] as List;
    final destinationIdentities = destinationConfigs
        .whereType<Map<String, dynamic>>()
        .map(_legacyChatConfigIdentity)
        .toSet();
    for (final migrated in migratedConfigs) {
      final identity = _legacyChatConfigIdentity(migrated);
      if (matchedMigratedIdentities.contains(identity) ||
          mergedCredentialMetadata.contains(identity) ||
          representedIdentities.contains(identity)) {
        continue;
      }
      if (destinationIdentities.add(identity)) {
        destinationConfigs.add(migrated);
        representedIdentities.add(identity);
        changed = true;
      }
    }
  }

  final destinationIndex = usableLlmEntryIndexes.first;
  final destination = existingEntries[destinationIndex];
  if (!topLevelIndexes.contains(destinationIndex) &&
      destination['configs'] is List) {
    final configs = destination['configs'] as List;
    for (final migrated in migratedConfigs) {
      final identity = _legacyChatConfigIdentity(migrated);
      if (mergedCredentialMetadata.contains(identity)) continue;
      if (representedIdentities.add(identity)) {
        configs.add(migrated);
        changed = true;
      }
    }
  }

  if (!changed) {
    return {'status': 'alreadyMigrated', 'corruptExisting': corruptExisting};
  }

  return {
    'status': 'write',
    'corruptExisting': corruptExisting,
    'payload': jsonEncode(existingEntries),
  };
}

bool _hasCredentialMetadata(Map<String, dynamic> config) =>
    (config['credentialRef'] is String &&
        (config['credentialRef'] as String).isNotEmpty) ||
    (config['publicKey'] is String &&
        (config['publicKey'] as String).isNotEmpty);

void _validateLegacyCredentialCompatibility(
  Map<String, dynamic> existing,
  Map<String, dynamic> incoming,
) {
  final existingReference = existing['credentialRef'];
  final incomingReference = incoming['credentialRef'];
  if (existingReference is String &&
      incomingReference is String &&
      existingReference.isNotEmpty &&
      incomingReference.isNotEmpty &&
      existingReference != incomingReference) {
    throw StateError('Conflicting legacy credential references.');
  }
  final existingPublicKey = existing['publicKey'];
  final incomingPublicKey = incoming['publicKey'];
  if (existingPublicKey is String &&
      incomingPublicKey is String &&
      existingPublicKey.isNotEmpty &&
      incomingPublicKey.isNotEmpty &&
      existingPublicKey != incomingPublicKey) {
    throw StateError('Conflicting legacy credential metadata.');
  }
  if (existingReference is String &&
      existingReference.isNotEmpty &&
      incoming['key'] is String &&
      (incoming['key'] as String).isNotEmpty) {
    throw StateError('Inline legacy key conflicts with secure credentials.');
  }
  if (incomingReference is String &&
      incomingReference.isNotEmpty &&
      existing['key'] is String &&
      (existing['key'] as String).isNotEmpty) {
    throw StateError(
      'Secure credentials conflict with an existing inline key.',
    );
  }
  final existingKey = existing['key'];
  final incomingKey = incoming['key'];
  if (existingKey is String &&
      existingKey.isNotEmpty &&
      incomingKey is String &&
      incomingKey.isNotEmpty &&
      existingKey != incomingKey) {
    throw StateError('Conflicting legacy provider credentials.');
  }
}

bool _mergeLegacyCredentialMetadata(
  Map<String, dynamic> existing,
  Map<String, dynamic> incoming,
) {
  var changed = false;
  for (final field in const ['credentialRef', 'publicKey']) {
    final value = incoming[field];
    if ((existing[field] is! String || (existing[field] as String).isEmpty) &&
        value is String &&
        value.isNotEmpty) {
      existing[field] = value;
      changed = true;
    }
  }
  return changed;
}

bool _sameLegacyConfigSlot(
  Map<String, dynamic> first,
  Map<String, dynamic> second,
) {
  final firstModelIds = _stableLegacyModelIds(first);
  final secondModelIds = _stableLegacyModelIds(second);
  return firstModelIds != null &&
      secondModelIds != null &&
      (first['providerName'] is String ? first['providerName'] : '') ==
          (second['providerName'] is String ? second['providerName'] : '') &&
      (first['host'] is String ? first['host'] : '') ==
          (second['host'] is String ? second['host'] : '') &&
      jsonEncode(firstModelIds) == jsonEncode(secondModelIds);
}

List<String>? _stableLegacyModelIds(Map<String, dynamic> config) {
  final models = config['models'];
  if (models is! List) return null;
  final ids = <String>[];
  for (final model in models) {
    if (model is! Map || model['modelId'] is! String) return null;
    final id = model['modelId'] as String;
    if (id.isEmpty) return null;
    ids.add(id);
  }
  return ids;
}

String _legacyChatConfigIdentity(
  Map<String, dynamic> config, {
  bool legacyFormat = false,
}) => jsonEncode([
  config['providerName'] is String ? config['providerName'] : '',
  config['host'] is String ? config['host'] : '',
  config['key'] is String ? config['key'] : '',
  (config['models'] is List ? config['models'] as List : const [])
      .whereType<Map<String, dynamic>>()
      .map((model) {
        final typeConfig = model['typeConfig'] is Map
            ? Map<String, dynamic>.from(model['typeConfig'] as Map)
            : <String, dynamic>{};
        final temperature = model['temperature'];
        if (temperature != null) typeConfig['temperature'] = temperature;
        final context = model['maxTokens'] ?? model['context'];
        if (context != null) typeConfig['context'] = context;
        return [
          model['name'] is String
              ? model['name']
              : model['modelId'] is String
              ? model['modelId']
              : '',
          model['modelId'] is String ? model['modelId'] : '',
          model['supportStream'] is bool
              ? model['supportStream']
              : legacyFormat,
          _canonicalLegacyChatIdentityValue(typeConfig),
        ];
      })
      .toList(),
]);

Object? _canonicalLegacyChatIdentityValue(Object? value) {
  if (value is Map) {
    final keys = value.keys.whereType<String>().toList()..sort();
    return {
      for (final key in keys)
        key: _canonicalLegacyChatIdentityValue(value[key]),
    };
  }
  if (value is List) {
    return value.map(_canonicalLegacyChatIdentityValue).toList();
  }
  return value;
}

Map<String, Object?> _fixProviderEntriesSync(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (error) {
    return {'status': 'parseError', 'error': error.toString()};
  }
  if (decoded is! List) return {'status': 'notList'};

  final list = decoded.whereType<Map<String, dynamic>>().toList();
  final existingIds = list
      .map((entry) => entry['id'])
      .whereType<String>()
      .where((id) => id.isNotEmpty)
      .toSet();
  var changed = list.length != decoded.length;
  for (var index = 0; index < list.length; index++) {
    final entry = list[index];
    final id = entry['id'];
    if (id is! String || id.isEmpty) {
      final type = entry['type'];
      final typeName = type is String ? type : 'unknown';
      final baseId = 'migrated_${typeName}_$index';
      var replacementId = baseId;
      var suffix = 1;
      while (existingIds.contains(replacementId)) {
        replacementId = '${baseId}_$suffix';
        suffix++;
      }
      entry['id'] = replacementId;
      existingIds.add(replacementId);
      changed = true;
    }

    final rawConfigs = entry['configs'];
    if (rawConfigs is List) {
      for (final config in rawConfigs) {
        if (config is! Map<String, dynamic>) continue;
        final rawModels = config['models'];
        if (rawModels is! List) continue;
        for (final model in rawModels) {
          if (model is! Map<String, dynamic>) continue;
          final rawCustomParams = model['customParams'];
          if (rawCustomParams is! List) continue;
          for (final param in rawCustomParams) {
            if (param is! Map<String, dynamic>) continue;
            if (param['type'] == null) {
              param['type'] = 'string';
              changed = true;
            }
          }
        }
      }
    }

    final entryType = entry['type'];
    if (entryType is! String || entryType.isEmpty) {
      entry['type'] = 'tts';
      changed = true;
    }
  }

  return {
    'status': 'ok',
    'changed': changed,
    if (changed) 'payload': jsonEncode(list),
  };
}
