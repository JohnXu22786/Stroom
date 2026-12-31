import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import '../models/llm_account.dart';
import '../utils/credential_field_sanitizer.dart';
import 'llm_credential_store.dart';

/// The persistence operations needed by the migration. Kept small so every
/// failure boundary can be exercised without a platform preference backend.
abstract interface class LlmAccountPreferences {
  Future<String?> getString(String key);
  Future<bool> setString(String key, String value);
  Future<bool> remove(String key);
}

class LlmAccountMigrationException implements Exception {
  final bool preferenceWriteFailure;
  final bool preferenceRollbackFailure;
  final bool credentialRollbackFailure;

  const LlmAccountMigrationException({
    this.preferenceWriteFailure = false,
    this.preferenceRollbackFailure = false,
    this.credentialRollbackFailure = false,
  });

  @override
  String toString() => 'LLM account migration could not be completed.';
}

class LlmAccountMigrationReport {
  final bool completed;
  final int accountsMigrated;
  final int modelGroupsCreated;

  const LlmAccountMigrationReport({
    required this.completed,
    this.accountsMigrated = 0,
    this.modelGroupsCreated = 0,
  });
}

class LlmCredentialTransactionLease {
  final void Function() _release;
  var _released = false;

  LlmCredentialTransactionLease(this._release);

  void release() {
    if (_released) return;
    _released = true;
    _release();
  }
}

/// Copies legacy provider credentials first, validates new account/group
/// records, then replaces legacy key fields with references. Before the final
/// source write, the old provider JSON remains the recovery copy. If a later
/// write fails, retrying this service completes from either that source or the
/// already-validated reference records.
class LlmAccountMigrationService {
  static const accountsPreferenceKey = 'llm_accounts_v1';
  static const modelGroupsPreferenceKey = 'llm_model_groups_v1';
  static const migrationStateKey = 'llm_account_migration_v1';

  // Migrations and backup restores share this queue so credential writes and
  // rollback cannot interleave across otherwise independent service queues.
  static bool _credentialTransactionActive = false;
  static final Queue<Completer<void>> _credentialTransactionWaiters = Queue();
  static final Map<String, int> _pendingServiceCredentialOwners = {};

  final LlmAccountPreferences preferences;
  final LlmCredentialStore credentialStore;

  const LlmAccountMigrationService({
    required this.preferences,
    required this.credentialStore,
  });

  static void _releaseCredentialTransaction() {
    if (_credentialTransactionWaiters.isEmpty) {
      _credentialTransactionActive = false;
      return;
    }
    _credentialTransactionWaiters.removeFirst().complete();
  }

  Future<LlmAccountMigrationReport> migrate({
    String? sourceProviderEntriesJson,
    String? expectedStoredProviderEntriesJson,
    bool checkExpectedStoredProviderEntriesJson = false,
    LlmCredentialTransactionLease? transactionLease,
    Future<void> Function()? afterCredentialStagingForTesting,
  }) async {
    final lease = transactionLease ?? await acquireCredentialTransaction();
    try {
      try {
        return await _migrate(
          sourceProviderEntriesJson,
          expectedStoredProviderEntriesJson: expectedStoredProviderEntriesJson,
          checkExpectedStoredProviderEntriesJson:
              checkExpectedStoredProviderEntriesJson,
          afterCredentialStagingForTesting: afterCredentialStagingForTesting,
        );
      } on LlmAccountMigrationException {
        rethrow;
      } catch (_) {
        // Platform, parser and storage exceptions can include source data. Keep
        // diagnostics generic; the caller can keep serving the legacy settings.
        throw const LlmAccountMigrationException();
      }
    } finally {
      if (transactionLease == null) lease.release();
    }
  }

  static Future<LlmCredentialTransactionLease>
      acquireCredentialTransaction() async {
    if (!_credentialTransactionActive) {
      _credentialTransactionActive = true;
    } else {
      final waiter = Completer<void>.sync();
      _credentialTransactionWaiters.addLast(waiter);
      await waiter.future;
    }
    return LlmCredentialTransactionLease(_releaseCredentialTransaction);
  }

  /// Marks a service link as in flight while its provider settings are being
  /// persisted. This is intentionally process-local: a crash must not leave a
  /// durable reservation that blocks later account edits or credential removal.
  static void reservePendingServiceCredentialOwner(String reference) {
    if (reference.isEmpty) throw ArgumentError.value(reference, 'reference');
    _pendingServiceCredentialOwners.update(
      reference,
      (count) => count + 1,
      ifAbsent: () => 1,
    );
  }

  static void releasePendingServiceCredentialOwner(String reference) {
    final count = _pendingServiceCredentialOwners[reference];
    if (count == null || count <= 1) {
      _pendingServiceCredentialOwners.remove(reference);
    } else {
      _pendingServiceCredentialOwners[reference] = count - 1;
    }
  }

  static bool hasPendingServiceCredentialOwner(String reference) =>
      (_pendingServiceCredentialOwners[reference] ?? 0) > 0;

  /// Reads current secure values for imported configs that contain only a
  /// credential reference. Callers may compare this snapshot after waiting
  /// for the transaction lease to avoid overwriting a concurrent migration.
  Future<Map<String, String?>> snapshotKeylessCredentialReferences(
    String sourceProviderEntriesJson,
  ) async {
    final source = await _readCredentialSnapshotSource(
      sourceProviderEntriesJson,
    );
    final snapshots = source.snapshots;
    final entries = source.entries;
    final accountsById = source.accountsById;
    final keylessReferences = <String>{};
    for (final entry in entries.whereType<Map<String, dynamic>>()) {
      if (entry['type'] != 'llm') continue;
      final entryKey = entry['key'] is String ? entry['key'] as String : '';
      final configs = entry['configs'];
      if (configs is! List) continue;
      for (final rawConfig in configs.whereType<Map>()) {
        final config = Map<String, dynamic>.from(rawConfig);
        final configKey = config['key'] is String
            ? config['key'] as String
            : '';
        if (configKey.isNotEmpty || entryKey.isNotEmpty) continue;
        final accountId = config['id'];
        final account = accountId is String ? accountsById[accountId] : null;
        final reference = config['credentialRef'] ?? account?['credentialRef'];
        if (reference is String && reference.isNotEmpty) {
          keylessReferences.add(reference);
        }
      }
    }
    return {
      for (final reference in keylessReferences)
        reference: snapshots[reference],
    };
  }

  /// Captures current secure values for references an imported provider entry
  /// can replace. Backup restore uses this snapshot to roll credentials back
  /// if a later restore step fails after account migration has committed.
  Future<Map<String, String?>> snapshotCredentialReferencesForRestore(
    String sourceProviderEntriesJson,
  ) async {
    final source = await _readCredentialSnapshotSource(
      sourceProviderEntriesJson,
    );
    final references = <String>{};
    for (final entry in source.entries.whereType<Map<String, dynamic>>()) {
      if (entry['type'] != 'llm') continue;
      final entryKey = entry['key'] is String ? entry['key'] as String : '';
      final configs = entry['configs'];
      if (configs is! List) continue;
      for (final rawConfig in configs.whereType<Map>()) {
        final config = Map<String, dynamic>.from(rawConfig);
        final configKey = config['key'] is String
            ? config['key'] as String
            : '';
        final accountId = config['id'];
        if (accountId is! String || accountId.isEmpty) continue;
        final oldAccount = source.accountsById[accountId];
        final reference =
            config['credentialRef'] ??
            oldAccount?['credentialRef'] ??
            (entryKey.isNotEmpty || configKey.isNotEmpty
                ? _credentialReference(accountId)
                : null);
        if (reference is String && reference.isNotEmpty) {
          references.add(reference);
        }
      }
    }
    return {
      for (final reference in references)
        reference: source.snapshots[reference],
    };
  }

  /// Restores secure values captured before a provider migration when later
  /// validation or persistence rejects the surrounding data transaction.
  Future<void> restoreCredentialReferencesForRestore(
    Map<String, String?> snapshot,
  ) async {
    for (final entry in snapshot.entries) {
      if (await credentialStore.read(entry.key) == entry.value) continue;
      if (entry.value == null) {
        await credentialStore.delete(entry.key);
      } else {
        await credentialStore.write(entry.key, entry.value!);
      }
      if (await credentialStore.read(entry.key) != entry.value) {
        throw const LlmAccountMigrationException();
      }
    }
  }

  Future<
    ({
      List<dynamic> entries,
      Map<String, Map<String, dynamic>> accountsById,
      Map<String, String?> snapshots,
    })
  >
  _readCredentialSnapshotSource(String sourceProviderEntriesJson) async {
    final decoded = jsonDecode(sourceProviderEntriesJson);
    if (decoded is! List) throw const LlmAccountMigrationException();
    final entries = decoded
        .map((item) => item is Map ? Map<String, dynamic>.from(item) : item)
        .toList();
    final accountsJson = await preferences.getString(accountsPreferenceKey);
    final groupsJson = await preferences.getString(modelGroupsPreferenceKey);
    _ensureSafeEnvelope(accountsJson);
    _ensureSafeEnvelope(groupsJson);
    final accounts = _readRecords(accountsJson);
    final groups = _readRecords(groupsJson);
    final accountsById = <String, Map<String, dynamic>>{
      for (final record in accounts)
        if (record['id'] is String) record['id'] as String: record,
    };
    final groupsById = <String, Map<String, dynamic>>{
      for (final record in groups)
        if (record['id'] is String) record['id'] as String: record,
    };
    final snapshots = await _preflightCredentialReferences(
      entries,
      accountsById,
      groupsById,
    );
    return (entries: entries, accountsById: accountsById, snapshots: snapshots);
  }

  Future<LlmAccountMigrationReport> _migrate(
    String? suppliedSource, {
    String? expectedStoredProviderEntriesJson,
    bool checkExpectedStoredProviderEntriesJson = false,
    Future<void> Function()? afterCredentialStagingForTesting,
  }) async {
    final marker = await preferences.getString(migrationStateKey);
    final storedSource = await preferences.getString('provider_entries');
    if ((checkExpectedStoredProviderEntriesJson ||
            expectedStoredProviderEntriesJson != null) &&
        storedSource != expectedStoredProviderEntriesJson) {
      throw const LlmAccountMigrationException();
    }
    final source = suppliedSource ?? storedSource ?? '[]';
    final preferenceSnapshot = <String, String?>{
      'provider_entries': storedSource,
      accountsPreferenceKey: await preferences.getString(accountsPreferenceKey),
      modelGroupsPreferenceKey:
          await preferences.getString(modelGroupsPreferenceKey),
      migrationStateKey: marker,
    };
    final decodedSource = jsonDecode(source);
    if (decodedSource is! List) throw const LlmAccountMigrationException();
    final entries = decodedSource
        .map((item) => item is Map ? Map<String, dynamic>.from(item) : item)
        .toList();

    final accountJson = await preferences.getString(accountsPreferenceKey);
    final groupJson = await preferences.getString(modelGroupsPreferenceKey);
    _ensureSafeEnvelope(accountJson);
    _ensureSafeEnvelope(groupJson);
    final accounts = _readRecords(accountJson);
    final groups = _readRecords(groupJson);
    final accountsById = <String, Map<String, dynamic>>{
      for (final record in accounts)
        if (record['id'] is String) record['id'] as String: record,
    };
    final groupsById = <String, Map<String, dynamic>>{
      for (final record in groups)
        if (record['id'] is String) record['id'] as String: record,
    };
    var accountsChanged = false;
    var groupsChanged = false;
    var accountsMigrated = 0;
    var groupsCreated = 0;
    final seenAccountIds = <String>{};
    final credentialSnapshot =
        await _preflightCredentialReferences(entries, accountsById, groupsById);
    final migrationWrites = <String, String>{};
    final migrationCredentialWrites = <String, String>{};

    try {
      for (final entryValue in entries) {
        if (entryValue is! Map<String, dynamic> ||
            entryValue['type'] != 'llm') {
          continue;
        }
        final rawEntryKey = entryValue['key'];
        if (rawEntryKey != null && rawEntryKey is! String) {
          throw const LlmAccountMigrationException();
        }
        final entryKey = rawEntryKey is String ? rawEntryKey : '';
        final rawConfigs = entryValue['configs'];
        if (rawConfigs == null) {
          if (entryKey.isNotEmpty) {
            // The startup model migration normally normalizes old single-config
            // entries first. Keep an unnormalized secret source recoverable if
            // this service is called before that migration succeeds.
            throw const LlmAccountMigrationException();
          }
          entryValue.remove('key');
          continue;
        }
        if (rawConfigs is! List) throw const LlmAccountMigrationException();
        if (entryKey.isNotEmpty) {
          if (rawConfigs.length != 1 || rawConfigs.single is! Map) {
            throw const LlmAccountMigrationException();
          }
          final onlyConfig = rawConfigs.single as Map;
          final configKey = onlyConfig['key'];
          if (configKey != null && configKey is! String) {
            throw const LlmAccountMigrationException();
          }
          if (configKey is String &&
              configKey.isNotEmpty &&
              configKey != entryKey) {
            // There is no safe way to choose between different secrets.
            throw const LlmAccountMigrationException();
          }
          if (configKey == null || configKey == '') {
            onlyConfig['key'] = entryKey;
          }
        }
        entryValue.remove('key');

        for (final configValue in rawConfigs) {
          if (configValue is! Map) throw const LlmAccountMigrationException();
          final config = Map<String, dynamic>.from(configValue);
          final accountId = config['id'];
          if (accountId is! String || accountId.isEmpty) {
            throw const LlmAccountMigrationException();
          }
          if (!seenAccountIds.add(accountId)) {
            throw const LlmAccountMigrationException();
          }
          final rawKey = config['key'];
          if (rawKey != null && rawKey is! String) {
            throw const LlmAccountMigrationException();
          }
          final key = rawKey is String ? rawKey : '';
          final oldAccount = accountsById[accountId] ?? const {};
          final existingRef =
              config['credentialRef'] ?? oldAccount['credentialRef'];
          if (existingRef != null && existingRef is! String) {
            throw const LlmAccountMigrationException();
          }
          if (existingRef is String && existingRef.trim().isEmpty) {
            throw const LlmAccountMigrationException();
          }
          final credentialRef = key.isNotEmpty
              ? (existingRef as String? ?? _credentialReference(accountId))
              : existingRef as String?;

          if (key.isNotEmpty) {
            final reference = credentialRef!;
            migrationCredentialWrites[reference] = key;
            await _storeAndVerify(reference, key);
            config['credentialRef'] = reference;
          }

          final modelMappings = _mapModels(
            accountId,
            config,
            existingModels: oldAccount['models'],
          );
          final oldAccountFields = Map<String, dynamic>.from(oldAccount)
            ..remove('credentialRef');
          final endpointConfigFields = Map<String, dynamic>.from(config)
            ..remove('id')
            ..remove('key')
            ..remove('credentialRef')
            ..remove('models');
          final endpointConfig = Map<String, dynamic>.from(
            sanitizeCredentialFields(endpointConfigFields) as Map,
          );
          final account = <String, dynamic>{
            ...oldAccountFields,
            'id': accountId,
            'connectorType': config['connectorType'] is String
                ? config['connectorType']
                : (config['endpointType'] is String
                    ? config['endpointType']
                    : 'openai'),
            'authType': config['authType'] is String
                ? config['authType']
                : (oldAccount['authType'] is String
                    ? oldAccount['authType']
                    : (credentialRef == null ? 'none' : 'api_key')),
            'displayName': _firstNonEmptyString([
                  config['providerName'],
                  config['name'],
                  oldAccount['displayName']
                ]) ??
                accountId,
            'status': oldAccount['status'] ?? LlmAccountStatus.unknown.name,
            'endpointConfig': endpointConfig,
            'models': modelMappings,
            'policy': oldAccount['policy'] ?? LlmRoutingPolicy().toMap(),
            'usageByWindow': oldAccount['usageByWindow'] ?? _unknownUsage(),
          };
          if (credentialRef != null) {
            account['credentialRef'] = credentialRef;
          }
          final safeAccount = Map<String, dynamic>.from(
            sanitizeCredentialFields(account) as Map,
          );
          if (!_jsonEqual(oldAccount, safeAccount)) {
            accountsById[accountId] = safeAccount;
            accountsChanged = true;
          }
          accountsMigrated++;

          for (var index = 0; index < modelMappings.length; index++) {
            final model = modelMappings[index];
            final localModelId = model['id'] as String;
            final upstreamModelId = model['upstreamModelId'] as String;
            final groupId = _modelGroupId(accountId, localModelId);
            final oldGroup = groupsById[groupId];
            final members = oldGroup == null
                ? <Map<String, dynamic>>[]
                : _readMembers(oldGroup['members']);
            members.removeWhere(
              (member) =>
                  member['accountId'] == accountId &&
                  (member['localModelId'] != localModelId ||
                      member['upstreamModelId'] != upstreamModelId),
            );
            final memberIndex = members.indexWhere(
              (member) =>
                  member['accountId'] == accountId &&
                  member['upstreamModelId'] == upstreamModelId,
            );
            if (memberIndex < 0) {
              members.add({
                'accountId': accountId,
                'upstreamModelId': upstreamModelId,
                'localModelId': localModelId,
                'priorityTier': 0,
              });
            }
            final group = <String, dynamic>{
              ...?oldGroup,
              'id': groupId,
              'displayName': oldGroup?['displayName'] ?? model['displayName'],
              'members': members,
              'policy': oldGroup?['policy'] ?? LlmRoutingPolicy().toMap(),
            };
            if (!_jsonEqual(oldGroup, group)) {
              groupsById[groupId] = group;
              groupsChanged = true;
              if (oldGroup == null) groupsCreated++;
            }
          }

          if (key.isNotEmpty) {
            config.remove('key');
          } else if (config.containsKey('key')) {
            // Empty legacy fields are not needed by any reader once the
            // migration has validated the rest of this config.
            config.remove('key');
          }
          if (credentialRef != null) {
            config['credentialRef'] = credentialRef;
          }
          final configIndex = rawConfigs.indexOf(configValue);
          rawConfigs[configIndex] = config;
        }
      }

      groupsChanged = _reconcileStaleGeneratedMembers(
            groupsById,
            accountsById,
            entries,
          ) ||
          groupsChanged;

      final orderedAccounts = accountsById.values.toList();
      final orderedGroups = groupsById.values.toList();
      final accountEnvelope = _envelope(orderedAccounts);
      final groupEnvelope = _envelope(orderedGroups);

      // New records and all credential references are durable and read-back
      // validated before the source provider entries can be scrubbed.
      if (accountsChanged || accountJson == null) {
        await _writeAndVerify(
          accountsPreferenceKey,
          accountEnvelope,
          migrationWrites,
          expectedCurrent: preferenceSnapshot[accountsPreferenceKey],
        );
      } else {
        await _validateStoredEnvelope(accountsPreferenceKey, accountEnvelope);
      }
      if (groupsChanged || groupJson == null) {
        await _writeAndVerify(
          modelGroupsPreferenceKey,
          groupEnvelope,
          migrationWrites,
          expectedCurrent: preferenceSnapshot[modelGroupsPreferenceKey],
        );
      } else {
        await _validateStoredEnvelope(modelGroupsPreferenceKey, groupEnvelope);
      }
      await _validateMappedReferences(
        entries,
        accountsById,
        groupsById,
        requireCredentialPresence: true,
      );
      await afterCredentialStagingForTesting?.call();

      final sanitizedEntries = entries.map((entryValue) {
        if (entryValue is! Map || entryValue['type'] != 'llm') {
          return entryValue;
        }
        final sanitized = Map<String, dynamic>.from(
          sanitizeCredentialFields(entryValue) as Map,
        );
        return sanitized;
      }).toList();
      final sanitizedSource = jsonEncode(sanitizedEntries);
      final persistedSource = await preferences.getString('provider_entries');
      if (sanitizedSource != source || persistedSource != sanitizedSource) {
        await _writeAndVerify(
          'provider_entries',
          sanitizedSource,
          migrationWrites,
          expectedCurrent: preferenceSnapshot['provider_entries'],
        );
      }

      final completeMarker = jsonEncode({
        'version': 1,
        'status': 'complete',
        'completedAt': DateTime.now().toUtc().toIso8601String(),
      });
      if (!_isComplete(marker)) {
        await _writeAndVerify(
          migrationStateKey,
          completeMarker,
          migrationWrites,
          expectedCurrent: preferenceSnapshot[migrationStateKey],
        );
      }
      return LlmAccountMigrationReport(
        completed: true,
        accountsMigrated: accountsMigrated,
        modelGroupsCreated: groupsCreated,
      );
    } catch (error) {
      final rollback = await _rollbackMigration(
        preferenceSnapshot,
        credentialSnapshot,
        migrationWrites,
        migrationCredentialWrites,
      );
      if (!rollback.preferencesRestored || !rollback.credentialsRestored) {
        throw LlmAccountMigrationException(
          preferenceWriteFailure:
              error is LlmAccountMigrationException &&
              error.preferenceWriteFailure,
          preferenceRollbackFailure: !rollback.preferencesRestored,
          credentialRollbackFailure: !rollback.credentialsRestored,
        );
      }
      rethrow;
    }
  }

  Future<void> _storeAndVerify(String reference, String secret) async {
    final current = await credentialStore.read(reference);
    if (current != secret) await credentialStore.write(reference, secret);
    final saved = await credentialStore.read(reference);
    if (saved != secret) throw const LlmAccountMigrationException();
  }

  Future<void> _validateMappedReferences(
      List<dynamic> entries,
      Map<String, Map<String, dynamic>> accounts,
      Map<String, Map<String, dynamic>> groups,
      {required bool requireCredentialPresence}) async {
    for (final entry in entries.whereType<Map<String, dynamic>>()) {
      if (entry['type'] != 'llm') continue;
      final configs = entry['configs'];
      if (configs is! List) continue;
      for (final config in configs.whereType<Map>()) {
        final key = config['key'];
        if (key is String && key.isNotEmpty) {
          throw const LlmAccountMigrationException();
        }
        final reference = config['credentialRef'];
        if (reference != null && reference is! String) {
          throw const LlmAccountMigrationException();
        }
        if (reference is String && requireCredentialPresence) {
          final credential = await credentialStore.read(reference);
          if (credential == null) {
            throw const LlmAccountMigrationException();
          }
        }
        final accountId = config['id'];
        if (accountId is! String || !accounts.containsKey(accountId)) {
          throw const LlmAccountMigrationException();
        }
        final account = accounts[accountId]!;
        if (account['credentialRef'] != reference) {
          throw const LlmAccountMigrationException();
        }
        final mappedModels = _mapModels(
          accountId,
          Map<String, dynamic>.from(config),
        );
        final accountModels = account['models'];
        if (accountModels is! List) {
          throw const LlmAccountMigrationException();
        }
        for (final model in mappedModels) {
          final localModelId = model['id'] as String;
          final upstreamModelId = model['upstreamModelId'];
          final hasAccountModel = accountModels.whereType<Map>().any(
                (item) =>
                    item['id'] == localModelId &&
                    item['upstreamModelId'] == upstreamModelId,
              );
          final group = groups[_modelGroupId(accountId, localModelId)];
          final members = group?['members'];
          final hasGroupMember = members is List &&
              members.whereType<Map>().any(
                    (item) =>
                        item['accountId'] == accountId &&
                        item['upstreamModelId'] == upstreamModelId,
                  );
          if (!hasAccountModel || !hasGroupMember) {
            throw const LlmAccountMigrationException();
          }
        }
      }
    }
  }

  Future<Map<String, String?>> _preflightCredentialReferences(
      List<dynamic> entries,
      Map<String, Map<String, dynamic>> accounts,
      Map<String, Map<String, dynamic>> groups) async {
    final usages = <String, List<({String? key, bool hasKey})>>{};
    final seenAccountIds = <String>{};
    for (final entryValue in entries) {
      if (entryValue is! Map<String, dynamic>) continue;
      if (entryValue['type'] != 'llm') {
        final type = entryValue['type'];
        if (!_knownNonLlmProviderTypes.contains(type) &&
            containsCredentialValue(entryValue)) {
          throw const LlmAccountMigrationException();
        }
        continue;
      }
      final entry = Map<String, dynamic>.from(entryValue)
        ..remove('key')
        ..remove('configs');
      if (containsCredentialValue(entry)) {
        throw const LlmAccountMigrationException();
      }
      final rawEntryKey = entryValue['key'];
      if (rawEntryKey != null && rawEntryKey is! String) {
        throw const LlmAccountMigrationException();
      }
      final entryKey = rawEntryKey is String ? rawEntryKey : '';
      final rawConfigs = entryValue['configs'];
      if (rawConfigs == null) {
        if (entryKey.isNotEmpty) throw const LlmAccountMigrationException();
        continue;
      }
      if (rawConfigs is! List) throw const LlmAccountMigrationException();
      if (entryKey.isNotEmpty &&
          (rawConfigs.length != 1 || rawConfigs.single is! Map)) {
        throw const LlmAccountMigrationException();
      }
      for (var index = 0; index < rawConfigs.length; index++) {
        final rawConfig = rawConfigs[index];
        if (rawConfig is! Map) throw const LlmAccountMigrationException();
        final config = Map<String, dynamic>.from(rawConfig);
        final rawConfigKey = config['key'];
        if (rawConfigKey != null && rawConfigKey is! String) {
          throw const LlmAccountMigrationException();
        }
        if (entryKey.isNotEmpty) {
          if (rawConfigKey is String &&
              rawConfigKey.isNotEmpty &&
              rawConfigKey != entryKey) {
            throw const LlmAccountMigrationException();
          }
          if (rawConfigKey == null || rawConfigKey == '') {
            config['key'] = entryKey;
          }
        }
        final accountId = config['id'];
        if (accountId is! String ||
            accountId.isEmpty ||
            !seenAccountIds.add(accountId)) {
          throw const LlmAccountMigrationException();
        }
        final oldAccount = accounts[accountId] ?? const {};
        final configReference = config['credentialRef'];
        final accountReference = oldAccount['credentialRef'];
        if (configReference != null &&
            accountReference != null &&
            configReference != accountReference) {
          throw const LlmAccountMigrationException();
        }
        final key = config['key'] is String ? config['key'] as String : '';
        final rawReference = config['credentialRef'] ??
            oldAccount['credentialRef'] ??
            (key.isNotEmpty ? _credentialReference(accountId) : null);
        if (rawReference != null && rawReference is! String) {
          throw const LlmAccountMigrationException();
        }
        if (rawReference is String && rawReference.trim().isEmpty) {
          throw const LlmAccountMigrationException();
        }
        if (rawReference is String &&
            !isValidGeneratedCredentialReference(rawReference, accountId)) {
          throw const LlmAccountMigrationException();
        }
        config.remove('key');
        if (containsCredentialValue(config)) {
          throw const LlmAccountMigrationException();
        }
        _mapModels(accountId, config);
        if (rawReference is String) {
          usages
              .putIfAbsent(rawReference, () => [])
              .add((key: key.isEmpty ? null : key, hasKey: key.isNotEmpty));
        } else if (key.isEmpty && oldAccount['credentialRef'] is String) {
          throw const LlmAccountMigrationException();
        }
      }
    }

    for (final entry in accounts.entries) {
      if (seenAccountIds.contains(entry.key)) continue;
      final reference = entry.value['credentialRef'];
      if (reference == null) continue;
      if (reference is! String || reference.trim().isEmpty) {
        throw const LlmAccountMigrationException();
      }
      if (!isValidGeneratedCredentialReference(reference, entry.key)) {
        throw const LlmAccountMigrationException();
      }
      usages.putIfAbsent(reference, () => []).add((key: null, hasKey: false));
    }

    final snapshots = <String, String?>{};
    final knownCredentials = collectCredentialValues(entries);
    for (final entry in usages.entries) {
      final reference = entry.key;
      final usage = entry.value;
      final existing = await credentialStore.read(reference);
      snapshots[reference] = existing;
      if (existing != null && existing.trim().isNotEmpty) {
        knownCredentials.add(existing);
      }
      final inlineValues =
          usage.where((item) => item.hasKey).map((item) => item.key!).toSet();
      if (inlineValues.length > 1) {
        throw const LlmAccountMigrationException();
      }
      final hasKeylessUse = usage.any((item) => !item.hasKey);
      if (hasKeylessUse && inlineValues.isNotEmpty) {
        if (existing == null || existing != inlineValues.single) {
          throw const LlmAccountMigrationException();
        }
      } else if (hasKeylessUse && inlineValues.isEmpty && existing == null) {
        throw const LlmAccountMigrationException();
      }
    }

    bool leaksCredential(Object? value) {
      if (value is Map) {
        for (final entry in value.entries) {
          final field = entry.key;
          if (field is String &&
              isCredentialIdentifierFieldName(field) &&
              entry.value is String &&
              containsCredentialValueInIdentifier(
                  entry.value as String, knownCredentials)) {
            return true;
          }
          if (leaksCredential(entry.value)) return true;
        }
      } else if (value is List) {
        return value.any(leaksCredential);
      }
      return false;
    }

    if (leaksCredential(entries) ||
        leaksCredential(accounts.values.toList()) ||
        leaksCredential(groups.values.toList()) ||
        knownCredentials.any((secret) =>
            accounts.keys.any((accountId) => accountId.contains(secret)))) {
      throw const LlmAccountMigrationException();
    }
    return snapshots;
  }

  void _ensureSafeEnvelope(String? encoded) {
    if (encoded == null || encoded.isEmpty) return;
    final decoded = jsonDecode(encoded);
    if (containsCredentialValue(decoded)) {
      throw const LlmAccountMigrationException();
    }
  }

  bool _reconcileStaleGeneratedMembers(
    Map<String, Map<String, dynamic>> groups,
    Map<String, Map<String, dynamic>> accounts,
    List<dynamic> entries,
  ) {
    var changed = false;
    final desired = <String, Set<String>>{};
    for (final entry in entries.whereType<Map<String, dynamic>>()) {
      if (entry['type'] != 'llm' || entry['configs'] is! List) continue;
      for (final rawConfig in (entry['configs'] as List).whereType<Map>()) {
        final config = Map<String, dynamic>.from(rawConfig);
        final accountId = config['id'];
        if (accountId is! String || !accounts.containsKey(accountId)) continue;
        desired.putIfAbsent(accountId, () => <String>{});
        for (final model in _mapModels(accountId, config)) {
          final groupId = _modelGroupId(accountId, model['id'] as String);
          final signature = '$groupId\u0000${model['upstreamModelId']}';
          desired.putIfAbsent(accountId, () => <String>{}).add(signature);
        }
      }
    }

    for (final groupEntry in groups.entries.toList()) {
      if (!groupEntry.key.startsWith('stroom.model-group.')) continue;
      final oldMembers = _readMembers(groupEntry.value['members']);
      final newMembers = oldMembers.where((member) {
        final accountId = member['accountId'];
        if (accountId is! String || !desired.containsKey(accountId)) {
          return true;
        }
        final encodedAccountId = Uri.encodeComponent(accountId);
        final ownedGroupPrefix =
            'stroom.model-group.${encodedAccountId.length}:$encodedAccountId';
        if (!groupEntry.key.startsWith(ownedGroupPrefix)) return true;
        final signature = '${groupEntry.key}\u0000${member['upstreamModelId']}';
        return desired[accountId]!.contains(signature);
      }).toList();
      if (!_jsonEqual(oldMembers, newMembers)) {
        groups[groupEntry.key] = {
          ...groupEntry.value,
          'members': newMembers,
        };
        changed = true;
      }
    }
    return changed;
  }

  Future<({bool preferencesRestored, bool credentialsRestored})>
      _rollbackMigration(
    Map<String, String?> preferenceSnapshot,
    Map<String, String?> credentialSnapshot,
    Map<String, String> migrationWrites,
    Map<String, String> migrationCredentialWrites,
  ) async {
    var preferencesRestored = true;
    for (final key in [
      'provider_entries',
      accountsPreferenceKey,
      modelGroupsPreferenceKey,
      migrationStateKey,
    ]) {
      final previous = preferenceSnapshot[key];
      try {
        final current = await preferences.getString(key);
        final transactionValue = migrationWrites[key];
        if (current == previous) continue;
        if (transactionValue == null || current != transactionValue) {
          preferencesRestored = false;
          continue;
        }
        if (previous == null) {
          await preferences.remove(key);
          if (await preferences.getString(key) != null) {
            preferencesRestored = false;
          }
        } else {
          final saved = await preferences.setString(key, previous);
          if (!saved || await preferences.getString(key) != previous) {
            preferencesRestored = false;
          }
        }
      } catch (_) {
        preferencesRestored = false;
      }
    }
    if (!preferencesRestored) {
      return (preferencesRestored: false, credentialsRestored: true);
    }

    var credentialsRestored = true;
    for (final entry in credentialSnapshot.entries) {
      try {
        final migrationValue = migrationCredentialWrites[entry.key];
        if (migrationValue == null) continue;
        final current = await credentialStore.read(entry.key);
        if (current == entry.value) continue;
        if (current != migrationValue) {
          credentialsRestored = false;
          continue;
        }
        final previous = entry.value;
        if (previous == null) {
          await credentialStore.delete(entry.key);
          if (await credentialStore.read(entry.key) != null) {
            credentialsRestored = false;
          }
        } else {
          await credentialStore.write(entry.key, previous);
          if (await credentialStore.read(entry.key) != previous) {
            credentialsRestored = false;
          }
        }
      } catch (_) {
        credentialsRestored = false;
      }
    }
    return (
      preferencesRestored: true,
      credentialsRestored: credentialsRestored,
    );
  }

  Future<void> _writeAndVerify(
      String key, String value, Map<String, String> migrationWrites,
      {required String? expectedCurrent}) async {
    if (await preferences.getString(key) != expectedCurrent) {
      throw const LlmAccountMigrationException();
    }
    migrationWrites[key] = value;
    final saved = await preferences.setString(key, value);
    if (!saved || await preferences.getString(key) != value) {
      throw const LlmAccountMigrationException(preferenceWriteFailure: true);
    }
  }

  Future<void> _validateStoredEnvelope(String key, String expected) async {
    final saved = await preferences.getString(key);
    if (saved != expected) throw const LlmAccountMigrationException();
  }

  List<Map<String, dynamic>> _mapModels(
    String accountId,
    Map<String, dynamic> config, {
    Object? existingModels,
  }) {
    final rawModels = config['models'];
    if (rawModels == null) return const [];
    if (rawModels is! List) throw const LlmAccountMigrationException();
    final models = <Map<String, dynamic>>[];
    final explicitIds = <String>{};
    for (final rawValue in rawModels) {
      if (rawValue is! Map) throw const LlmAccountMigrationException();
      final rawId = rawValue['id'];
      if (rawId is String && rawId.isNotEmpty && !explicitIds.add(rawId)) {
        throw const LlmAccountMigrationException();
      }
    }
    final assignedIds = <String>{};
    for (var index = 0; index < rawModels.length; index++) {
      final rawValue = rawModels[index];
      if (rawValue is! Map) throw const LlmAccountMigrationException();
      final raw = Map<String, dynamic>.from(rawValue);
      var localId = raw['id'] is String && (raw['id'] as String).isNotEmpty
          ? raw['id'] as String
          : '$accountId:$index';
      if (raw['id'] is! String || (raw['id'] as String).isEmpty) {
        var suffix = 0;
        while (explicitIds.contains(localId) || assignedIds.contains(localId)) {
          suffix++;
          localId = '$accountId:$index:$suffix';
        }
      }
      if (!assignedIds.add(localId)) {
        throw const LlmAccountMigrationException();
      }
      final rawModelId = raw['modelId'];
      final rawName = raw['name'];
      final modelId = rawModelId is String && rawModelId.trim().isNotEmpty
          ? rawModelId
          : (rawName is String && rawName.trim().isNotEmpty ? rawName : '');
      if (modelId.isEmpty) throw const LlmAccountMigrationException();
      final existing = existingModels is List
          ? existingModels.whereType<Map>().where((model) =>
              model['id'] == localId && model['upstreamModelId'] == modelId)
          : const Iterable<Map>.empty();
      final priorCapabilities =
          existing.length == 1 ? existing.single['capabilities'] : null;
      final edited = raw['accountCapabilitiesEdited'] == true;
      final explicitCapabilities = raw['capabilities'];
      final capabilities = edited && explicitCapabilities is Map
          ? Map<String, dynamic>.from(explicitCapabilities)
          : !edited && priorCapabilities is Map
              ? Map<String, dynamic>.from(priorCapabilities)
              : <String, dynamic>{
                  // The old LLM editor did not use this field. Its serialized
                  // false was the shared TTS model's default, while legacy
                  // chat always issued streaming requests.
                  if (!edited)
                    'streaming': true
                  else if (raw['supportStream'] is bool)
                    'streaming': raw['supportStream'],
                  if (raw['supportInstruction'] is bool)
                    'instruction': raw['supportInstruction'],
                };
      models.add({
        'id': localId,
        'upstreamModelId': modelId,
        'displayName':
            rawName is String && rawName.trim().isNotEmpty ? rawName : modelId,
        'capabilities': capabilities,
        // Keep the full legacy model record so later request adapters can
        // continue to read any existing per-model fields.
        'config': raw,
      });
    }
    return models;
  }

  List<Map<String, dynamic>> _readRecords(String? encoded) {
    if (encoded == null || encoded.isEmpty) return [];
    final decoded = jsonDecode(encoded);
    if (decoded is! Map || decoded['items'] is! List) {
      throw const LlmAccountMigrationException();
    }
    final records = <Map<String, dynamic>>[];
    final ids = <String>{};
    for (final item in decoded['items'] as List) {
      if (item is! Map) throw const LlmAccountMigrationException();
      final record = Map<String, dynamic>.from(item);
      final id = record['id'];
      if (id is! String || id.isEmpty || !ids.add(id)) {
        throw const LlmAccountMigrationException();
      }
      records.add(record);
    }
    return records;
  }

  List<Map<String, dynamic>> _readMembers(Object? raw) {
    if (raw is! List) throw const LlmAccountMigrationException();
    final members = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is! Map) throw const LlmAccountMigrationException();
      members.add(Map<String, dynamic>.from(item));
    }
    return members;
  }

  String _envelope(List<Map<String, dynamic>> items) =>
      jsonEncode({'version': 1, 'items': items});

  Map<String, dynamic> _unknownUsage() => {
        for (final window in LlmUsageWindow.values)
          window.name: const LlmUsageWindowState().toMap(),
      };

  String _credentialReference(String accountId) =>
      'stroom.llm.credential.${Uri.encodeComponent(accountId)}';

  String? _firstNonEmptyString(List<Object?> values) {
    for (final value in values) {
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return null;
  }

  String _modelGroupId(String accountId, String localModelId) {
    final encodedAccountId = Uri.encodeComponent(accountId);
    final encodedLocalModelId = Uri.encodeComponent(localModelId);
    return 'stroom.model-group.${encodedAccountId.length}:$encodedAccountId'
        '${encodedLocalModelId.length}:$encodedLocalModelId';
  }

  bool _isComplete(String? marker) {
    if (marker == null || marker.isEmpty) return false;
    try {
      final decoded = jsonDecode(marker);
      return decoded is Map && decoded['status'] == 'complete';
    } catch (_) {
      return false;
    }
  }

  bool _jsonEqual(Object? left, Object? right) =>
      jsonEncode(left) == jsonEncode(right);
}

const _knownNonLlmProviderTypes = {
  'tts',
  'ocr',
  'asr',
  'mcp',
  'builtin',
};
