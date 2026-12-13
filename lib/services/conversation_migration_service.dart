import 'dart:convert';
import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import 'attachment_storage.dart';
import '../models/stroom_conversation.dart';
import 'conversation_record_adapter.dart';
import 'conversation_repository.dart';

class ConversationMigrationResult {
  final bool verified;
  final int conversationCount;
  final int messageCount;
  final String sourceHash;

  const ConversationMigrationResult({
    required this.verified,
    required this.conversationCount,
    required this.messageCount,
    required this.sourceHash,
  });
}

class _AttachmentManifestIndex {
  final Map<String, String> withStorage = {};
  final Map<String, String> withoutStorage = {};
}

/// Resumable SharedPreferences migration. The source key and its media
/// manifest are retained through the rollback window; importing the same
/// source again is safe because each conversation/message uses stable IDs.
class ConversationMigrationService {
  static const backupKey = 'conversations.migration.backup';
  static const attachmentManifestBackupKey =
      'conversations.migration.attachment_manifest';
  static const _backupRefreshPendingKey =
      'conversations.migration.backup_refresh_pending';
  static const _attachmentManifestSourceHashKey =
      'conversations.migration.attachment_manifest_source_hash';
  static const _pendingManifestSourceHashKey =
      'conversations.migration.pending_manifest_source_hash';
  static const stateKey = 'conversations.migration.state';
  static const _corruptRecordKeyPrefix = 'conversations_corrupt_';

  static final Map<Object, Future<void>> _migrationQueues = {};

  final ConversationRepository repository;
  final int batchSize;
  Future<void> Function(int batchIndex)? beforeBatchCommit;

  ConversationMigrationService(
    this.repository, {
    this.batchSize = 25,
    this.beforeBatchCommit,
  }) : assert(batchSize > 0);

  Future<ConversationMigrationResult> migrate(SharedPreferences preferences) {
    final lockKey = repository.migrationLockKey;
    final previous = _migrationQueues[lockKey] ?? Future<void>.value();
    final completion = Completer<void>();
    final queued = previous.then((_) => completion.future);
    _migrationQueues[lockKey] = queued;
    return _migrateAfter(previous, completion, queued, lockKey, preferences);
  }

  Future<ConversationMigrationResult> _migrateAfter(
    Future<void> previous,
    Completer<void> completion,
    Future<void> queued,
    Object lockKey,
    SharedPreferences preferences,
  ) async {
    try {
      await previous;
      return await _migrate(preferences);
    } finally {
      completion.complete();
      if (identical(_migrationQueues[lockKey], queued)) {
        _migrationQueues.remove(lockKey);
      }
    }
  }

  Future<ConversationMigrationResult> _migrate(
    SharedPreferences preferences,
  ) async {
    await repository.initialize();
    await preferences.reload();
    final liveRaw = preferences.getString('conversations');
    final previous = preferences.getString(stateKey);
    final backupRaw = preferences.getString(backupKey);
    final raw =
        (liveRaw == null || liveRaw.isEmpty) &&
            backupRaw != null &&
            backupRaw.isNotEmpty
        ? backupRaw
        : liveRaw;
    if (raw == null || raw.isEmpty) {
      if (_hasIncompleteMigrationState(previous)) {
        throw StateError(
          'The interrupted conversation migration source is unavailable.',
        );
      }
      if (await repository.migrationSourceHash() == null) {
        // An empty legacy source is still a completed migration state. The
        // non-null marker tells backup and orphan scans that repository rows
        // are authoritative after conversations are created on a fresh install.
        await repository.setMigrationSourceHash('');
      }
      return ConversationMigrationResult(
        verified: true,
        conversationCount: await repository.countConversations(),
        messageCount: await repository.countMessages(),
        sourceHash: '',
      );
    }
    final sourceHash = sha256.convert(utf8.encode(raw)).toString();
    if (preferences.getString(_backupRefreshPendingKey) == 'pending') {
      // A previous source refresh may have persisted its backup but not its
      // matching media manifest. Repair that pair before trusting any marker.
      await _writeBackup(preferences, raw, replaceExisting: true);
    }
    var resumeAt = 0;
    final storedSourceHash = await repository.migrationSourceHash();
    var preserveRepositoryRows = false;
    if (storedSourceHash == sourceHash) {
      final currentManifestRaw = preferences.getString(
        attachmentManifestBackupKey,
      );
      final markersAreCurrent =
          preferences.getString(backupKey) == raw &&
          currentManifestRaw != null &&
          preferences.getString(_attachmentManifestSourceHashKey) ==
              sourceHash &&
          preferences.getString(_pendingManifestSourceHashKey) == null &&
          preferences.getString(_backupRefreshPendingKey) == null;
      var currentManifestIsReadable = false;
      if (markersAreCurrent) {
        try {
          _decodeAttachmentManifest(currentManifestRaw);
          currentManifestIsReadable = true;
        } on StateError {
          // Repair the manifest before trusting the verified-source marker.
        }
      }
      if (markersAreCurrent && currentManifestIsReadable) {
        return ConversationMigrationResult(
          verified: true,
          conversationCount: await repository.countConversations(),
          messageCount: await repository.countMessages(),
          sourceHash: sourceHash,
        );
      }
      if (preferences.getString(backupKey) != raw ||
          preferences.getString(_backupRefreshPendingKey) == 'pending') {
        await _writeBackup(preferences, raw, replaceExisting: true);
      } else {
        final manifestNeedsUpgrade =
            preferences.getString(_attachmentManifestSourceHashKey) !=
                sourceHash ||
            preferences.getString(_pendingManifestSourceHashKey) != null ||
            currentManifestRaw == null ||
            !currentManifestIsReadable;
        await _writeBackup(
          preferences,
          raw,
          replaceExisting: manifestNeedsUpgrade,
        );
      }
      // This marker is written only after the imported rows pass count, order,
      // and integrity verification. It remains authoritative as users mutate
      // the repository, even if the final SharedPreferences checkpoint failed.
      return ConversationMigrationResult(
        verified: true,
        conversationCount: await repository.countConversations(),
        messageCount: await repository.countMessages(),
        sourceHash: sourceHash,
      );
    }
    var restartForChangedSource =
        storedSourceHash != null && storedSourceHash != sourceHash;
    final backupSource = preferences.getString(backupKey);
    if (preferences.getString(_backupRefreshPendingKey) == 'pending' ||
        (backupSource != null &&
            backupSource.isNotEmpty &&
            backupSource != raw)) {
      restartForChangedSource = true;
    }
    if (previous != null) {
      try {
        final state = jsonDecode(previous) as Map<String, dynamic>;
        final previousHash = state['sourceHash'];
        if (previousHash is String && previousHash != sourceHash) {
          restartForChangedSource = true;
        }
        preserveRepositoryRows =
            storedSourceHash == null &&
            previousHash == sourceHash &&
            state['preserveRepositoryRows'] == true;
        if (state['verified'] == true && state['sourceHash'] == sourceHash) {
          resumeAt = 0;
        } else if (state['sourceHash'] == sourceHash &&
            state['nextConversation'] is num) {
          resumeAt = (state['nextConversation'] as num).toInt().clamp(
            0,
            1 << 30,
          );
        }
      } catch (_) {
        // An invalid marker is safe to ignore; source rows remain authoritative.
      }
    }

    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException('Legacy conversations must be a JSON list.');
    }
    await _writeBackup(
      preferences,
      raw,
      replaceExisting: restartForChangedSource,
    );
    final conversations = <StroomConversation>[];
    final corruptRecords = <Map<String, dynamic>>[];
    final materializedAttachments = <Map<String, dynamic>>[];
    for (var index = 0; index < decoded.length; index++) {
      final item = decoded[index];
      Map<String, dynamic>? source;
      try {
        if (item is! Map) {
          throw const FormatException(
            'Legacy conversation list contains a non-object row.',
          );
        }
        // Media normalization edits nested message structures. Keep the
        // decoded source row untouched so quarantines preserve the original.
        source = Map<String, dynamic>.from(jsonDecode(jsonEncode(item)) as Map);
        _normalizeLegacyMediaBlocks(source);
        _validateLegacyAttachmentReferences(source);
        // Decode and validate the record before performing attachment or
        // preference writes. The catch below must never quarantine I/O errors.
        final adapted = ConversationRecordAdapter.fromLegacyMap(source);
        _validateAdaptedMediaReferences(adapted);
        _validateInlineDraftPayloads(source);
      } on FormatException catch (error) {
        source = null;
        corruptRecords.add({
          'sourceIndex': index,
          'record': item,
          'reason': error.toString(),
        });
      } on TypeError catch (error) {
        source = null;
        corruptRecords.add({
          'sourceIndex': index,
          'record': item,
          'reason': error.toString(),
        });
      } on ArgumentError catch (error) {
        source = null;
        corruptRecords.add({
          'sourceIndex': index,
          'record': item,
          'reason': error.toString(),
        });
      }
      if (source != null) {
        conversations.add(
          await _conversationForRepository(source, materializedAttachments),
        );
      }
    }
    await _quarantineCorruptRecords(preferences, sourceHash, corruptRecords);

    if (conversations.isEmpty && decoded.isNotEmpty) {
      throw const FormatException(
        'No valid legacy conversation records were available to migrate.',
      );
    }
    await _appendAttachmentManifestEntries(
      preferences,
      materializedAttachments,
    );

    if (restartForChangedSource) {
      // A new legacy source is authoritative during recovery. Remove rows
      // imported from the old source before the resumable import starts;
      // clearConversations is transactional, while the preference source and
      // backup above remain available if the process stops immediately after.
      await repository.clearConversations();
      resumeAt = 0;
      preserveRepositoryRows = false;
    }
    final preserveExistingIds = preserveRepositoryRows
        ? (await repository.listSummaries())
              .map((summary) => summary.id)
              .toSet()
        : const <String>{};
    if (resumeAt > 0 &&
        !await _containsImportedPrefix(conversations, resumeAt)) {
      // The repository may have been reset after a batch checkpoint was
      // persisted. Reimporting stable IDs from the beginning is idempotent;
      // trusting a stale cursor would skip rows and fail final verification.
      resumeAt = 0;
    }
    if (!await preferences.setString(
      stateKey,
      jsonEncode({
        'sourceHash': sourceHash,
        'nextConversation': resumeAt,
        'verified': false,
        if (preserveRepositoryRows) 'preserveRepositoryRows': true,
      }),
    )) {
      throw StateError(
        'Could not save the conversation migration source marker.',
      );
    }
    for (
      var start = resumeAt, batchIndex = resumeAt ~/ batchSize;
      start < conversations.length;
      start += batchSize, batchIndex++
    ) {
      await beforeBatchCommit?.call(batchIndex);
      final end = (start + batchSize).clamp(0, conversations.length);
      for (final conversation in conversations.sublist(start, end)) {
        if (preserveExistingIds.contains(conversation.id)) continue;
        await repository.importConversation(conversation);
      }
      await preferences.setString(
        stateKey,
        jsonEncode({
          'sourceHash': sourceHash,
          'nextConversation': end,
          'verified': false,
          if (preserveRepositoryRows) 'preserveRepositoryRows': true,
        }),
      );
    }
    final existingOrder = (await repository.listSummaries())
        .map((summary) => summary.id)
        .toList();
    final sourceIds = conversations
        .map((conversation) => conversation.id)
        .toSet();
    final mergedOrder = [
      ...existingOrder.where((id) => !sourceIds.contains(id)),
      ...sourceIds,
    ];
    await repository.setConversationOrder(mergedOrder);

    final verifiedMessages = <String, List<String>>{};
    for (final conversation in conversations) {
      final storedConversation = await repository.getConversation(
        conversation.id,
      );
      final preserveExisting = preserveExistingIds.contains(conversation.id);
      if (storedConversation == null ||
          (!preserveExisting &&
              jsonEncode(storedConversation.toMap()) !=
                  jsonEncode(_withoutMessages(conversation).toMap()))) {
        throw StateError(
          'Conversation ${conversation.id} failed metadata verification.',
        );
      }
      if (preserveExisting) {
        verifiedMessages[conversation.id] = const [];
        continue;
      }
      final stored = await repository.getMessages(
        conversation.id,
        limit: conversation.messages.length,
      );
      final expectedIds = conversation.messages
          .map((message) => message.id)
          .toList();
      final actualIds = stored.map((message) => message.id).toList();
      if (expectedIds.length != actualIds.length ||
          !_sameIds(expectedIds, actualIds)) {
        throw StateError(
          'Conversation ${conversation.id} failed migration verification.',
        );
      }
      for (var index = 0; index < stored.length; index++) {
        if (jsonEncode(stored[index].toMap()) !=
            jsonEncode(conversation.messages[index].toMap())) {
          throw StateError(
            'Conversation ${conversation.id} changed message content during migration.',
          );
        }
      }
      verifiedMessages[conversation.id] = actualIds;
    }
    final conversationCount = await repository.countConversations();
    final messageCount = await repository.countMessages();
    final expectedMessageCount = conversations
        .where((conversation) => !preserveExistingIds.contains(conversation.id))
        .fold<int>(
          0,
          (count, conversation) => count + conversation.messages.length,
        );
    if (conversationCount < conversations.length ||
        messageCount < expectedMessageCount ||
        verifiedMessages.length != conversations.length) {
      throw StateError('Conversation repository count verification failed.');
    }
    final summaryIds = (await repository.listSummaries())
        .map((summary) => summary.id)
        .toList();
    if (!_isOrderedSubsequence(
      conversations.map((conversation) => conversation.id).toList(),
      summaryIds,
    )) {
      throw StateError('Conversation repository order verification failed.');
    }
    final integrityIssues = await repository.checkIntegrity(
      readMedia: AttachmentStorage.readFile,
    );
    if (integrityIssues.isNotEmpty) {
      throw StateError(
        'Conversation migration found ${integrityIssues.length} invalid media reference(s): ${integrityIssues.map((issue) => '${issue.messageId}:${issue.reference}:${issue.reason}').join(', ')}',
      );
    }
    await repository.setMigrationSourceHash(sourceHash);
    try {
      final saved = await preferences.setString(
        stateKey,
        jsonEncode({
          'sourceHash': sourceHash,
          'nextConversation': conversations.length,
          'verified': true,
          'conversationCount': conversationCount,
          'messageCount': messageCount,
        }),
      );
      if (!saved) {
        debugPrint(
          'Could not save the final conversation migration checkpoint; '
          'the verified repository source marker remains authoritative.',
        );
      }
    } catch (error) {
      debugPrint(
        'Could not save the final conversation migration checkpoint: $error; '
        'the verified repository source marker remains authoritative.',
      );
    }
    return ConversationMigrationResult(
      verified: true,
      conversationCount: conversationCount,
      messageCount: messageCount,
      sourceHash: sourceHash,
    );
  }

  bool _hasIncompleteMigrationState(String? rawState) {
    if (rawState == null) return false;
    try {
      final state = jsonDecode(rawState);
      return state is Map<String, dynamic> &&
          state['sourceHash'] is String &&
          state['verified'] != true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _containsImportedPrefix(
    List<StroomConversation> conversations,
    int count,
  ) async {
    final end = count.clamp(0, conversations.length);
    for (final conversation in conversations.take(end)) {
      final storedConversation = await repository.getConversation(
        conversation.id,
      );
      if (storedConversation == null ||
          jsonEncode(storedConversation.toMap()) !=
              jsonEncode(_withoutMessages(conversation).toMap())) {
        return false;
      }
      final storedMessages = await repository.getMessages(
        conversation.id,
        limit: conversation.messages.length,
      );
      if (storedMessages.length != conversation.messages.length) return false;
      for (var index = 0; index < storedMessages.length; index++) {
        if (jsonEncode(storedMessages[index].toMap()) !=
            jsonEncode(conversation.messages[index].toMap())) {
          return false;
        }
      }
    }
    return true;
  }

  Future<void> _writeBackup(
    SharedPreferences preferences,
    String raw, {
    bool replaceExisting = false,
  }) async {
    await preferences.reload();
    final decodedSource = jsonDecode(raw);
    if (decodedSource is! List) {
      throw const FormatException(
        'Legacy conversations must be stored as a JSON list.',
      );
    }
    final existingBackup = preferences.getString(backupKey);
    final backupRefreshWasPending =
        preferences.getString(_backupRefreshPendingKey) == 'pending';
    final backupMatchedSourceAtStart = existingBackup == raw;
    final targetHash = sha256.convert(utf8.encode(raw)).toString();
    final verifiedSourceHash = await repository.migrationSourceHash();
    final existingManifest = preferences.getString(attachmentManifestBackupKey);
    var ignoreMalformedManifest = false;
    if (existingManifest != null) {
      try {
        _decodeAttachmentManifest(existingManifest);
      } on StateError {
        if (verifiedSourceHash == targetHash) {
          ignoreMalformedManifest = true;
        } else {
          rethrow;
        }
      }
    }
    if (!backupRefreshWasPending &&
        backupMatchedSourceAtStart &&
        verifiedSourceHash == targetHash &&
        preferences.getString(_attachmentManifestSourceHashKey) == null &&
        preferences.getString(_pendingManifestSourceHashKey) == null &&
        !ignoreMalformedManifest &&
        existingManifest != null) {
      final confirmedManifestHistoryKey =
          '$attachmentManifestBackupKey.history.$targetHash';
      final confirmedManifestJson = jsonEncode(
        _decodeAttachmentManifest(existingManifest)
            .map(_manifestEntry)
            .toList(),
      );
      if (preferences.getString(confirmedManifestHistoryKey) !=
          confirmedManifestJson) {
        await _setAndVerifyPreference(
          preferences,
          confirmedManifestHistoryKey,
          confirmedManifestJson,
          'Could not preserve the confirmed attachment manifest.',
        );
      }
    }
    if (replaceExisting || existingBackup == null) {
      if (replaceExisting && existingBackup != null && existingBackup != raw) {
        final oldHash = sha256.convert(utf8.encode(existingBackup)).toString();
        final archiveKey = '$backupKey.history.$oldHash';
        if (preferences.getString(archiveKey) == null) {
          await _setAndVerifyPreference(
            preferences,
            archiveKey,
            existingBackup,
            'Could not preserve the previous legacy conversation backup.',
          );
        }
        final oldManifest = existingManifest;
        final oldManifestSource = preferences.getString(
          _attachmentManifestSourceHashKey,
        );
        if (!ignoreMalformedManifest &&
            oldManifest != null &&
            preferences.getString(_pendingManifestSourceHashKey) == null &&
            (oldManifestSource == oldHash ||
                (oldManifestSource == null &&
                    !backupRefreshWasPending &&
                    verifiedSourceHash == oldHash))) {
          final oldManifestKey =
              '$attachmentManifestBackupKey.history.$oldHash';
          await _setAndVerifyPreference(
            preferences,
            oldManifestKey,
            jsonEncode(
              _decodeAttachmentManifest(oldManifest)
                  .map(_manifestEntry)
                  .toList(),
            ),
            'Could not preserve the previous attachment manifest backup.',
          );
        }
      }
      await _setAndVerifyPreference(
        preferences,
        _backupRefreshPendingKey,
        'pending',
        'Could not record the pending legacy backup refresh.',
      );
      await _setAndVerifyPreference(
        preferences,
        backupKey,
        raw,
        'Could not back up the legacy conversations key.',
      );
    } else {
      await _setAndVerifyPreference(
        preferences,
        _backupRefreshPendingKey,
        'pending',
        'Could not record the pending legacy backup refresh.',
      );
    }
    final manifest = <String, Map<String, dynamic>>{};
    final manifestIndex = _AttachmentManifestIndex();
    void collectAttachments(Object? value) {
      if (value is! List) return;
      for (final attachment in value) {
        if (attachment is! Map) continue;
        if (!_isValidManifestReference(attachment)) continue;
        final map = _manifestEntry(attachment);
        if (const [
          'storagePath',
          'thumbnailPath',
          'reference',
        ].any((key) => map[key] != null && map[key] is! String)) {
          continue;
        }
        _addManifestEntry(manifest, map, manifestIndex);
      }
    }

    final decoded = jsonDecode(raw);
    final retainedRepositoryMatchesSource =
        await repository.migrationSourceHash() ==
        sha256.convert(utf8.encode(raw)).toString();
    if (decoded is List) {
      for (final conversation in decoded) {
        if (conversation is! Map) continue;
        final drafts = conversation['draftAttachments'];
        if (drafts is List) {
          for (var draftIndex = 0; draftIndex < drafts.length; draftIndex++) {
            final draft = drafts[draftIndex];
            if (draft is! Map) continue;
            final manifestDraft = Map<String, dynamic>.from(draft);
            if (manifestDraft['id'] is! String ||
                (manifestDraft['id'] as String).isEmpty) {
              manifestDraft['id'] = _draftManifestId(
                conversation['id'],
                draftIndex,
              );
            }
            collectAttachments([manifestDraft]);
          }
        }
        final messages = conversation['messages'];
        if (messages is List) {
          for (final message in messages) {
            if (message is Map) {
              collectAttachments(message['attachments']);
              for (final field in const [
                'blocks',
                'contentParts',
                'orderedParts',
              ]) {
                final parts = message[field];
                if (parts is! List) continue;
                for (final rawPart in parts) {
                  if (rawPart is! Map ||
                      (!const {
                            'image',
                            'audio',
                            'video',
                            'file',
                          }.contains(rawPart['type']) &&
                          rawPart['attachment'] is! Map &&
                          (rawPart['data'] is! Map ||
                              (rawPart['data'] as Map)['attachment']
                                  is! Map))) {
                    continue;
                  }
                  final data = rawPart['data'];
                  final part = <String, dynamic>{
                    if (data is Map) ...Map<String, dynamic>.from(data),
                  };
                  final wrapper = Map<String, dynamic>.from(rawPart)
                    ..remove('data');
                  for (final field in wrapper.entries) {
                    if (field.value != null || part[field.key] == null) {
                      part[field.key] = field.value;
                    }
                  }
                  if (part['attachment'] is Map) {
                    final attachment = Map<String, dynamic>.from(
                      part['attachment'] as Map,
                    );
                    if (attachment['id'] == null && part['id'] != null) {
                      attachment['id'] = part['id'];
                    }
                    for (final key in const [
                      'reference',
                      'storagePath',
                      'thumbnailPath',
                      'hash',
                      'sha256',
                      'thumbnailHash',
                      'thumbnailSha256',
                      'size',
                      'fileSize',
                      'thumbnailSize',
                      'mimeType',
                      'fileName',
                    ]) {
                      if (part[key] != null && attachment[key] == null) {
                        attachment[key] = part[key];
                      }
                    }
                    attachment.remove('base64Data');
                    collectAttachments([attachment]);
                  } else {
                    part.remove('type');
                    part.remove('data');
                    part.remove('attachment');
                    part.remove('base64Data');
                    collectAttachments([part]);
                  }
                }
              }
            }
          }
        }
        if (retainedRepositoryMatchesSource && conversation['id'] is String) {
          final storedConversation = await repository.getConversation(
            conversation['id'] as String,
          );
          if (storedConversation != null) {
            collectAttachments(
              conversationDraftAttachmentReferences(storedConversation)
                  .toList(),
            );
          }
        }
      }
    }
    if (!ignoreMalformedManifest &&
        !replaceExisting &&
        existingManifest != null) {
      for (final entry in _decodeAttachmentManifest(existingManifest)) {
        _addManifestEntry(manifest, _manifestEntry(entry), manifestIndex);
      }
    }
    final manifestJson = jsonEncode(manifest.values.toList());
    final previousPendingHash = preferences.getString(
      _pendingManifestSourceHashKey,
    );
    if (replaceExisting ||
        existingManifest == null ||
        manifestJson != existingManifest) {
      final activeSourceHash = preferences.getString(
        _attachmentManifestSourceHashKey,
      );
      final verifiedSourceHash = await repository.migrationSourceHash();
      final currentManifestIsConfirmed =
          preferences.getString(_pendingManifestSourceHashKey) == null &&
          !ignoreMalformedManifest &&
          existingManifest != null &&
          (activeSourceHash == targetHash ||
              (activeSourceHash == null &&
                  backupMatchedSourceAtStart &&
                  !backupRefreshWasPending &&
                  verifiedSourceHash == targetHash));
      if (currentManifestIsConfirmed) {
        await _setAndVerifyPreference(
          preferences,
          '$attachmentManifestBackupKey.history.$targetHash',
          jsonEncode(
            _decodeAttachmentManifest(existingManifest)
                .map(_manifestEntry)
                .toList(),
          ),
          'Could not preserve the confirmed attachment manifest.',
        );
      }
      final archivedManifest = preferences.getString(
        '$attachmentManifestBackupKey.history.$targetHash',
      );
      final currentManifestMatchesTarget =
          !ignoreMalformedManifest &&
          (preferences.getString(_attachmentManifestSourceHashKey) ==
                  targetHash ||
              (previousPendingHash == null &&
                  preferences.getString(_attachmentManifestSourceHashKey) ==
                      null &&
                  backupMatchedSourceAtStart &&
                  !backupRefreshWasPending &&
                  existingBackup == raw &&
                  await repository.migrationSourceHash() == targetHash)) &&
          existingManifest != null &&
          previousPendingHash == null;
      var retainedEntries = const <Map<String, dynamic>>[];
      if (currentManifestMatchesTarget) {
        retainedEntries = _decodeAttachmentManifest(existingManifest);
      } else if (archivedManifest != null) {
        try {
          retainedEntries = _decodeAttachmentManifest(archivedManifest);
        } on StateError {
          if (verifiedSourceHash == targetHash) {
            ignoreMalformedManifest = true;
          } else {
            rethrow;
          }
        }
      }
      final mergedManifest = <String, Map<String, dynamic>>{};
      final mergedManifestIndex = _AttachmentManifestIndex();
      for (final entry in retainedEntries) {
        _addManifestEntry(
          mergedManifest,
          _manifestEntry(entry),
          mergedManifestIndex,
        );
      }
      for (final entry in manifest.values) {
        _addManifestEntry(
          mergedManifest,
          _manifestEntry(entry),
          mergedManifestIndex,
        );
      }
      final manifestToWrite = jsonEncode(mergedManifest.values.toList());
      await _setAndVerifyPreference(
        preferences,
        _pendingManifestSourceHashKey,
        targetHash,
        'Could not record the pending attachment manifest source.',
      );
      await _setAndVerifyPreference(
        preferences,
        attachmentManifestBackupKey,
        manifestToWrite,
        'Could not back up the conversation attachment manifest.',
      );
      await _setAndVerifyPreference(
        preferences,
        _attachmentManifestSourceHashKey,
        targetHash,
        'Could not record the attachment manifest source.',
      );
      await preferences.reload();
      await preferences.remove(_pendingManifestSourceHashKey);
      await preferences.reload();
      if (preferences.getString(_pendingManifestSourceHashKey) != null) {
        throw StateError('Could not finish the attachment manifest refresh.');
      }
    } else {
      await _setAndVerifyPreference(
        preferences,
        _attachmentManifestSourceHashKey,
        targetHash,
        'Could not record the attachment manifest source.',
      );
    }
    await preferences.reload();
    await preferences.remove(_pendingManifestSourceHashKey);
    await preferences.remove(_backupRefreshPendingKey);
    await preferences.reload();
    if (preferences.getString(_backupRefreshPendingKey) != null) {
      throw StateError('Could not finish the legacy backup refresh.');
    }
  }

  Future<StroomConversation> _conversationForRepository(
    Map<String, dynamic> source,
    List<Map<String, dynamic>> materializedAttachments,
  ) async {
    final conversation = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(source)) as Map,
    );
    final rawDraftAttachments = conversation['draftAttachments'];
    if (rawDraftAttachments is List) {
      for (final rawAttachment in rawDraftAttachments) {
        if (rawAttachment is! Map) continue;
        final draftIndex = rawDraftAttachments.indexOf(rawAttachment);
        final attachment = Map<String, dynamic>.from(rawAttachment);
        final inlinePayload = attachment['base64Data'];
        if (inlinePayload is! String || inlinePayload.isEmpty) continue;
        final bytes = base64Decode(inlinePayload);
        final hash = AttachmentStorage.computeHash(bytes);
        final existingPath = attachment['storagePath'] as String? ?? '';
        var fileAvailable = false;
        if (existingPath.isNotEmpty) {
          try {
            final existingBytes = await AttachmentStorage.readFile(
              existingPath,
            );
            fileAvailable =
                existingBytes != null && _sameBytes(existingBytes, bytes);
          } catch (_) {
            // Fall back to the retained inline payload below.
          }
        }
        if (!fileAvailable) {
          final attachmentId = attachment['id'] is String
              ? attachment['id'] as String
              : '$draftIndex';
          final stableAttachmentId = sha256
              .convert(
                utf8.encode(
                  '${conversation['id']}\u0000$attachmentId\u0000$hash',
                ),
              )
              .toString();
          final path = await AttachmentStorage.saveFile(
            attachment['fileName'] as String? ?? 'draft-attachment.bin',
            bytes,
            stableId: stableAttachmentId,
          );
          attachment['storagePath'] = path;
        }
        attachment['fileSize'] = bytes.length;
        attachment['hash'] = hash;
        attachment.remove('base64Data');
        final manifestAttachment = Map<String, dynamic>.from(attachment);
        if (manifestAttachment['id'] is! String ||
            (manifestAttachment['id'] as String).isEmpty) {
          manifestAttachment['id'] = _draftManifestId(
            conversation['id'],
            draftIndex,
          );
        }
        materializedAttachments.add(manifestAttachment);
        rawDraftAttachments[draftIndex] = attachment;
      }
    }
    return ConversationRecordAdapter.fromLegacyMap(conversation);
  }

  String _draftManifestId(Object? conversationId, int index) =>
      '__migration_draft_${conversationId ?? ''}_$index';

  Future<void> _appendAttachmentManifestEntries(
    SharedPreferences preferences,
    List<Map<String, dynamic>> attachments,
  ) async {
    if (attachments.isEmpty) return;
    final existing = preferences.getString(attachmentManifestBackupKey);
    final manifest = <String, Map<String, dynamic>>{};
    final index = _AttachmentManifestIndex();
    if (existing != null) {
      for (final entry in _decodeAttachmentManifest(existing)) {
        _addManifestEntry(manifest, _manifestEntry(entry), index);
      }
    }
    for (final attachment in attachments) {
      _addManifestEntry(manifest, _manifestEntry(attachment), index);
    }
    final manifestJson = jsonEncode(manifest.values.toList());
    if (manifestJson != existing) {
      await _setAndVerifyPreference(
        preferences,
        attachmentManifestBackupKey,
        manifestJson,
        'Could not save the migrated attachment manifest.',
      );
    }
  }

  List<Map<String, dynamic>> _decodeAttachmentManifest(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (error) {
      throw StateError('Invalid conversation attachment manifest: $error');
    }
    if (decoded is! List || decoded.any((entry) => entry is! Map)) {
      throw StateError('Invalid conversation attachment manifest.');
    }
    try {
      final entries = decoded
          .map((entry) => Map<String, dynamic>.from(entry as Map))
          .toList();
      for (var index = 0; index < entries.length; index++) {
        final entry = entries[index];
        for (final key in const ['storagePath', 'thumbnailPath', 'reference']) {
          if (entry[key] != null && entry[key] is! String) {
            throw StateError(
              'Invalid conversation attachment manifest entry $index.$key.',
            );
          }
        }
        final hasPath = [
          entry['storagePath'],
          entry['thumbnailPath'],
          entry['reference'],
        ].any((path) => path is String && path.isNotEmpty);
        if (!hasPath) {
          throw StateError(
            'Invalid conversation attachment manifest entry $index.',
          );
        }
      }
      return entries;
    } on TypeError catch (error) {
      throw StateError('Invalid conversation attachment manifest: $error');
    }
  }

  Map<String, dynamic> _manifestEntry(Map source) {
    Object? stripInlinePayloads(Object? value) {
      if (value is Map) {
        return Map<String, dynamic>.fromEntries(
          value.entries
              .where((entry) => entry.key != 'base64Data')
              .map(
                (entry) => MapEntry(
                  entry.key as String,
                  stripInlinePayloads(entry.value),
                ),
              ),
        );
      }
      if (value is List) return value.map(stripInlinePayloads).toList();
      return value;
    }

    return Map<String, dynamic>.from(stripInlinePayloads(source) as Map);
  }

  Map<String, dynamic> _mediaEntryWithoutInlinePayload(Map source) {
    final result = Map<String, dynamic>.from(source)..remove('base64Data');
    if (result['data'] is Map) {
      final data = Map<String, dynamic>.from(result['data'] as Map)
        ..remove('base64Data');
      if (data['attachment'] is Map) {
        data['attachment'] = Map<String, dynamic>.from(
          data['attachment'] as Map,
        )..remove('base64Data');
      }
      result['data'] = data;
    }
    if (result['attachment'] is Map) {
      result['attachment'] = Map<String, dynamic>.from(
        result['attachment'] as Map,
      )..remove('base64Data');
    }
    return result;
  }

  String? _manifestPath(Map<String, dynamic> entry) {
    for (final key in const ['reference', 'storagePath']) {
      final value = entry[key];
      if (conversationLocalMediaPath(value) != null) return value as String;
    }
    for (final key in const ['reference', 'storagePath']) {
      final value = entry[key];
      if (conversationIsExternalMediaUri(value)) return value as String;
    }
    if (conversationLocalMediaPath(entry['thumbnailPath']) != null) {
      return entry['thumbnailPath'] as String;
    }
    if (conversationIsExternalMediaUri(entry['thumbnailPath'])) {
      return entry['thumbnailPath'] as String;
    }
    return null;
  }

  String? _manifestIdentity(Map<String, dynamic> entry) {
    final id = entry['id'];
    if (id is! String || id.isEmpty) return null;
    final reference = entry['reference'];
    if (reference is String && reference.isNotEmpty)
      return '$reference\u0000$id';
    final thumbnail = entry['thumbnailPath'];
    if (thumbnail is String && thumbnail.isNotEmpty)
      return '$thumbnail\u0000$id';
    final storagePath = entry['storagePath'];
    if (storagePath is String && storagePath.isNotEmpty) {
      return '$storagePath\u0000$id';
    }
    return null;
  }

  void _indexManifestEntry(
    _AttachmentManifestIndex index,
    String key,
    Map<String, dynamic> entry,
  ) {
    final identity = _manifestIdentity(entry);
    if (identity == null) return;
    final hasStorage = conversationLocalMediaPath(entry['storagePath']) != null;
    (hasStorage ? index.withStorage : index.withoutStorage)[identity] = key;
  }

  void _addManifestEntry(
    Map<String, Map<String, dynamic>> manifest,
    Map<String, dynamic> entry,
    _AttachmentManifestIndex index,
  ) {
    final path = _manifestPath(entry);
    if (path == null) return;
    final mapKey = _manifestMapKey(path, entry);
    final incomingHasLocalStorage =
        conversationLocalMediaPath(entry['storagePath']) != null;
    final identity = _manifestIdentity(entry);
    String? idlessDraftMatch;
    if (incomingHasLocalStorage) {
      for (final candidate in manifest.entries) {
        if (candidate.value['id'] is String &&
            (candidate.value['id'] as String).startsWith(
              '__migration_draft_',
            ) &&
            candidate.value['reference'] == entry['reference'] &&
            candidate.value['fileName'] == entry['fileName'] &&
            candidate.value['mimeType'] == entry['mimeType']) {
          idlessDraftMatch = candidate.key;
          break;
        }
      }
    }
    final matchingKey = manifest.containsKey(mapKey)
        ? mapKey
        : identity == null
        ? idlessDraftMatch
        : incomingHasLocalStorage
        ? (index.withoutStorage[identity] ?? idlessDraftMatch)
        : index.withStorage[identity];
    if (matchingKey == null) {
      manifest[mapKey] = entry;
      _indexManifestEntry(index, mapKey, entry);
      return;
    }
    final existing = manifest.remove(matchingKey)!;
    final existingIdentity = _manifestIdentity(existing);
    if (existingIdentity != null) {
      index.withStorage.remove(existingIdentity);
      index.withoutStorage.remove(existingIdentity);
    }
    final existingHasLocalStorage =
        conversationLocalMediaPath(existing['storagePath']) != null;
    final preferred = incomingHasLocalStorage
        ? entry
        : existingHasLocalStorage
        ? existing
        : entry;
    final fallback = identical(preferred, entry) ? existing : entry;
    final merged = {...fallback, ...preferred};
    for (final field in fallback.entries) {
      if (merged[field.key] == null && field.value != null) {
        merged[field.key] = field.value;
      }
    }
    final mergedPath = _manifestPath(merged) ?? path;
    final mergedKey = _manifestMapKey(mergedPath, merged);
    manifest[mergedKey] = merged;
    _indexManifestEntry(index, mergedKey, merged);
  }

  String _manifestMapKey(String path, Map<String, dynamic> entry) {
    final reference = entry['reference'];
    final storagePath = entry['storagePath'];
    if (conversationLocalMediaPath(reference) != null) {
      final id = entry['id'];
      final identity = id is String && id.isNotEmpty ? id : jsonEncode(entry);
      if (conversationLocalMediaPath(storagePath) != null) {
        return '$reference\u0000$storagePath\u0000$identity';
      }
      return '$reference\u0000$identity';
    }
    final id = entry['id'];
    final identity = id is String && id.isNotEmpty ? id : jsonEncode(entry);
    return conversationIsExternalMediaUri(path) ||
            conversationLocalMediaPath(storagePath) != null ||
            path == entry['thumbnailPath']
        ? '$path\u0000$identity'
        : path;
  }

  bool _isValidManifestReference(Map source) {
    for (final key in const ['storagePath', 'thumbnailPath', 'reference']) {
      if (source[key] != null && source[key] is! String) return false;
    }
    for (final key in const ['size', 'fileSize', 'thumbnailSize']) {
      if (source[key] != null && source[key] is! num) return false;
    }
    final hasPath = [
      source['storagePath'],
      source['thumbnailPath'],
      source['reference'],
    ].any((path) => path is String && path.isNotEmpty);
    if (!hasPath) return false;
    try {
      _validateDigest(source, 'hash', allowSha256: true);
      _validateDigest(source, 'sha256', sha256Only: true);
      _validateDigest(source, 'thumbnailHash', allowSha256: true);
      _validateDigest(source, 'thumbnailSha256', sha256Only: true);
      return true;
    } on FormatException {
      return false;
    }
  }

  Future<void> _setAndVerifyPreference(
    SharedPreferences preferences,
    String key,
    String value,
    String failureMessage,
  ) async {
    final bool saved;
    try {
      saved = await preferences.setString(key, value);
    } catch (error, stackTrace) {
      await preferences.reload();
      Error.throwWithStackTrace(error, stackTrace);
    }
    await preferences.reload();
    if (!saved || preferences.getString(key) != value) {
      throw StateError(failureMessage);
    }
  }

  Future<void> _quarantineCorruptRecords(
    SharedPreferences preferences,
    String sourceHash,
    List<Map<String, dynamic>> records,
  ) async {
    for (final record in records) {
      final index = record['sourceIndex'] as int;
      final key = '$_corruptRecordKeyPrefix${sourceHash}_$index';
      final encoded = jsonEncode({...record, 'sourceHash': sourceHash});
      await preferences.reload();
      final existing = preferences.getString(key);
      if (existing == encoded) continue;
      if (existing != null) {
        throw StateError('Could not quarantine legacy conversation $index.');
      }
      await _setAndVerifyPreference(
        preferences,
        key,
        encoded,
        'Could not quarantine legacy conversation $index.',
      );
    }
  }

  void _normalizeLegacyMediaBlocks(Map<String, dynamic> conversation) {
    final messages = conversation['messages'];
    if (messages is! List) return;
    for (final message in messages) {
      if (message is! Map) continue;
      final attachments = message['attachments'];
      if (attachments is List) {
        for (var index = 0; index < attachments.length; index++) {
          final attachment = attachments[index];
          if (attachment is Map) {
            attachments[index] = _mediaEntryWithoutInlinePayload(attachment);
          }
        }
      }
      for (final field in const ['blocks', 'contentParts', 'orderedParts']) {
        final parts = message[field];
        if (parts is! List) continue;
        for (final part in parts) {
          if (part is! Map) continue;
          final data = part['data'];
          final hasAttachmentWrapper =
              part['attachment'] is Map ||
              (data is Map && data['attachment'] is Map);
          if (!const {
                'image',
                'audio',
                'video',
                'file',
              }.contains(part['type']) &&
              !hasAttachmentWrapper) {
            continue;
          }
          if (data is Map) {
            for (final key in const [
              'reference',
              'storagePath',
              'thumbnailPath',
              'hash',
              'sha256',
              'thumbnailHash',
              'thumbnailSha256',
              'size',
              'fileSize',
              'thumbnailSize',
              'mimeType',
              'fileName',
              'attachment',
            ]) {
              if (data[key] != null && part[key] == null) {
                part[key] = data[key];
              }
            }
            if (data['attachment'] is Map) {
              data['attachment'] = _mediaEntryWithoutInlinePayload(
                data['attachment'] as Map,
              );
              part['attachment'] = _mediaEntryWithoutInlinePayload(
                part['attachment'] is Map
                    ? part['attachment'] as Map
                    : data['attachment'] as Map,
              );
            }
          }
          if (part['attachment'] is Map) {
            part['attachment'] = _mediaEntryWithoutInlinePayload(
              part['attachment'] as Map,
            );
          }
          final sanitizedPart = _mediaEntryWithoutInlinePayload(part);
          part
            ..clear()
            ..addAll(sanitizedPart);
        }
      }
    }
  }

  void _validateLegacyAttachmentReferences(Map<String, dynamic> conversation) {
    void validateReference(
      Map raw,
      String field, {
      bool allowInlineDraft = false,
    }) {
      for (final key in const [
        'storagePath',
        'thumbnailPath',
        'reference',
        'hash',
        'sha256',
        'thumbnailHash',
        'thumbnailSha256',
      ]) {
        final value = raw[key];
        if (value != null && value is! String) {
          throw FormatException('Legacy $field.$key must be a string.');
        }
      }
      for (final key in const ['size', 'fileSize', 'thumbnailSize']) {
        final value = raw[key];
        if (value != null && value is! num) {
          throw FormatException('Legacy $field.$key must be numeric.');
        }
      }
      final hasReference = [
        raw['storagePath'],
        raw['thumbnailPath'],
        raw['reference'],
      ].any((path) => path is String && path.isNotEmpty);
      final inline = raw['base64Data'];
      if (!hasReference &&
          !(allowInlineDraft && inline is String && inline.isNotEmpty)) {
        throw FormatException('Legacy $field has no durable media reference.');
      }
      _validateDigest(raw, 'hash', allowSha256: true);
      _validateDigest(raw, 'sha256', sha256Only: true);
      _validateDigest(raw, 'thumbnailHash', allowSha256: true);
      _validateDigest(raw, 'thumbnailSha256', sha256Only: true);
    }

    void validate(
      Object? value,
      String field, {
      bool allowInlineDraft = false,
    }) {
      if (value == null) return;
      if (value is! List) {
        throw FormatException('Legacy $field must be a list.');
      }
      for (var index = 0; index < value.length; index++) {
        final rawAttachment = value[index];
        if (rawAttachment is! Map) {
          throw FormatException('Legacy $field[$index] must be an object.');
        }
        validateReference(
          rawAttachment,
          '$field[$index]',
          allowInlineDraft: allowInlineDraft,
        );
      }
    }

    validate(
      conversation['draftAttachments'],
      'draftAttachments',
      allowInlineDraft: true,
    );
    final messages = conversation['messages'];
    if (messages is List) {
      for (var index = 0; index < messages.length; index++) {
        final message = messages[index];
        if (message is Map) {
          validate(message['attachments'], 'messages[$index].attachments');
          for (final field in const [
            'blocks',
            'contentParts',
            'orderedParts',
          ]) {
            final parts = message[field];
            if (parts is! List) continue;
            for (var partIndex = 0; partIndex < parts.length; partIndex++) {
              final part = parts[partIndex];
              if (part is! Map) continue;
              final data = part['data'];
              final type = part['type'];
              final isMedia = const {
                'image',
                'audio',
                'video',
                'file',
              }.contains(type);
              final location = 'messages[$index].$field[$partIndex]';
              final wrapper = <String, dynamic>{
                if (data is Map) ...Map<String, dynamic>.from(data),
              };
              for (final key in const [
                'reference',
                'storagePath',
                'thumbnailPath',
                'hash',
                'sha256',
                'thumbnailHash',
                'thumbnailSha256',
                'size',
                'fileSize',
                'thumbnailSize',
                'attachment',
              ]) {
                if (part.containsKey(key)) wrapper[key] = part[key];
              }
              if (wrapper.isEmpty || part['data'] is! Map) {
                wrapper.addAll(Map<String, dynamic>.from(part));
              }
              if (wrapper['attachment'] is Map) {
                final combined = Map<String, dynamic>.from(
                  wrapper['attachment'] as Map,
                );
                for (final key in const [
                  'reference',
                  'storagePath',
                  'thumbnailPath',
                  'hash',
                  'sha256',
                  'thumbnailHash',
                  'thumbnailSha256',
                  'size',
                  'fileSize',
                  'thumbnailSize',
                  'mimeType',
                  'fileName',
                ]) {
                  if (wrapper[key] != null && combined[key] == null) {
                    combined[key] = wrapper[key];
                  }
                }
                validateReference(combined, '$location.attachment');
              } else if (isMedia) {
                final combined = wrapper;
                if (combined['attachment'] is Map) {
                  final attachment = Map<String, dynamic>.from(
                    combined['attachment'] as Map,
                  );
                  for (final key in const [
                    'reference',
                    'storagePath',
                    'thumbnailPath',
                  ]) {
                    if (combined[key] != null && attachment[key] == null) {
                      attachment[key] = combined[key];
                    }
                  }
                  validateReference(attachment, '$location.attachment');
                } else {
                  validateReference(combined, location);
                }
              } else if (isMedia) {
                validateReference(Map<String, dynamic>.from(part), location);
              }
            }
          }
        }
      }
    }
  }

  void _validateAdaptedMediaReferences(StroomConversation conversation) {
    void validate(Map<String, dynamic> reference) {
      for (final key in const [
        'reference',
        'storagePath',
        'thumbnailPath',
        'hash',
        'sha256',
        'thumbnailHash',
        'thumbnailSha256',
      ]) {
        final value = reference[key];
        if (value != null && value is! String) {
          throw FormatException('Legacy media $key must be a string.');
        }
      }
      for (final key in const ['size', 'fileSize', 'thumbnailSize']) {
        final value = reference[key];
        if (value != null && value is! num) {
          throw FormatException('Legacy media $key must be numeric.');
        }
      }
      _validateDigest(reference, 'hash', allowSha256: true);
      _validateDigest(reference, 'sha256', sha256Only: true);
      _validateDigest(reference, 'thumbnailHash', allowSha256: true);
      _validateDigest(reference, 'thumbnailSha256', sha256Only: true);
    }

    for (final reference in conversationDraftAttachmentReferences(
      conversation,
    )) {
      validate(reference);
    }
    for (final message in conversation.messages) {
      for (final reference in conversationMessageMediaReferences(message)) {
        validate(reference);
      }
    }
  }

  void _validateDigest(
    Map reference,
    String key, {
    bool allowSha256 = false,
    bool sha256Only = false,
  }) {
    final value = reference[key];
    if (value == null || value == '') return;
    if (value is! String) {
      throw FormatException('Legacy media $key must be a string.');
    }
    final validLength = sha256Only
        ? value.length == 64
        : value.length == 32 || (allowSha256 && value.length == 64);
    if (!validLength || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(value)) {
      throw FormatException('Legacy media $key is not a valid digest.');
    }
  }

  void _validateInlineDraftPayloads(Map<String, dynamic> conversation) {
    final attachments = conversation['draftAttachments'];
    if (attachments is! List) return;
    for (var index = 0; index < attachments.length; index++) {
      final attachment = attachments[index] as Map;
      if (attachment['fileName'] != null && attachment['fileName'] is! String) {
        throw const FormatException(
          'Legacy draft attachment fileName must be a string.',
        );
      }
      final payload = attachment['base64Data'];
      if (payload == null) continue;
      if (payload is! String) {
        throw FormatException(
          'Legacy draftAttachments[$index].base64Data must be a string.',
        );
      }
      if (payload.isNotEmpty) base64Decode(payload);
    }
  }

  static bool _sameIds(List<String> expected, List<String> actual) {
    if (expected.length != actual.length) return false;
    for (var i = 0; i < expected.length; i++) {
      if (expected[i] != actual[i]) return false;
    }
    return true;
  }

  static bool _isOrderedSubsequence(
    List<String> expected,
    List<String> actual,
  ) {
    var expectedIndex = 0;
    for (final id in actual) {
      if (expectedIndex < expected.length && id == expected[expectedIndex]) {
        expectedIndex++;
      }
    }
    return expectedIndex == expected.length;
  }

  static bool _sameBytes(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  static StroomConversation _withoutMessages(StroomConversation source) =>
      StroomConversation(
        schemaVersion: source.schemaVersion,
        id: source.id,
        title: source.title,
        createdAt: source.createdAt,
        updatedAt: source.updatedAt,
        extensions: source.extensions,
        extraFields: source.extraFields,
      );
}
