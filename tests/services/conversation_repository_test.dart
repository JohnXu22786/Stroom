import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/stroom_conversation.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/conversation_migration_service.dart';
import 'package:stroom/services/conversation_record_adapter.dart';
import 'package:stroom/services/conversation_repository.dart';
import 'package:stroom/services/conversation_repository_indexed_db.dart';
import 'package:stroom/services/conversation_repository_memory.dart';
import 'package:stroom/utils/web_file_store.dart';

import '../fixtures/legacy_upgrade_fixtures.dart';

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.root);

  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => root;

  @override
  Future<String> getTemporaryPath() async => root;
}

class _RejectVerifiedMigrationCheckpointStore
    extends InMemorySharedPreferencesStore {
  _RejectVerifiedMigrationCheckpointStore() : super.withData({});

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (key == 'flutter.${ConversationMigrationService.stateKey}' &&
        value is String &&
        (jsonDecode(value) as Map<String, dynamic>)['verified'] == true) {
      throw StateError('simulate a final migration checkpoint failure');
    }
    return super.setValue(valueType, key, value);
  }
}

class _RejectConversationQuarantineStore
    extends InMemorySharedPreferencesStore {
  _RejectConversationQuarantineStore() : super.withData({});

  bool rejectQuarantineWrites = true;

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (rejectQuarantineWrites &&
        key.startsWith('flutter.conversations_corrupt_')) {
      throw StateError('simulate a quarantine write failure');
    }
    return super.setValue(valueType, key, value);
  }
}

class _FailOnceMigrationPreferenceStore extends InMemorySharedPreferencesStore {
  _FailOnceMigrationPreferenceStore(Set<String> keysToFail)
    : failingKeys = Set<String>.from(keysToFail),
      super.withData({});

  final Set<String> failingKeys;

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (failingKeys.remove(key)) {
      throw StateError('simulated preference write failure: $key');
    }
    return super.setValue(valueType, key, value);
  }
}

class _FailingOrderMemoryRepository extends MemoryConversationRepository {
  bool failOrderWrites = false;

  @override
  Future<void> applySnapshotChanges({
    required List<ConversationRepositoryChange> changes,
    required List<String> conversationOrder,
    required List<String> deleteConversationIds,
  }) async {
    if (failOrderWrites) throw StateError('simulated order write failure');
    await super.applySnapshotChanges(
      changes: changes,
      conversationOrder: conversationOrder,
      deleteConversationIds: deleteConversationIds,
    );
  }
}

class _DelayedFailingOrderMemoryRepository
    extends MemoryConversationRepository {
  bool delayNextOrderWrite = false;
  bool delayNextMessageRead = false;
  final Completer<void> orderWriteStarted = Completer<void>();
  final Completer<void> releaseOrderWrite = Completer<void>();
  final Completer<void> messageReadStarted = Completer<void>();
  final Completer<void> releaseMessageRead = Completer<void>();

  @override
  Future<List<StroomMessage>> getMessages(
    String conversationId, {
    int offset = 0,
    int limit = 50,
  }) async {
    if (delayNextMessageRead) {
      delayNextMessageRead = false;
      messageReadStarted.complete();
      await releaseMessageRead.future;
    }
    return super.getMessages(conversationId, offset: offset, limit: limit);
  }

  @override
  Future<void> applySnapshotChanges({
    required List<ConversationRepositoryChange> changes,
    required List<String> conversationOrder,
    required List<String> deleteConversationIds,
  }) async {
    if (delayNextOrderWrite) {
      delayNextOrderWrite = false;
      orderWriteStarted.complete();
      await releaseOrderWrite.future;
      throw StateError('simulated delayed order write failure');
    }
    await super.applySnapshotChanges(
      changes: changes,
      conversationOrder: conversationOrder,
      deleteConversationIds: deleteConversationIds,
    );
  }
}

class _FailingMessageReadMemoryRepository extends MemoryConversationRepository {
  bool failReads = false;

  @override
  Future<List<StroomMessage>> getMessages(
    String conversationId, {
    int offset = 0,
    int limit = 50,
  }) async {
    if (failReads) throw StateError('simulated message read failure');
    return super.getMessages(conversationId, offset: offset, limit: limit);
  }
}

class _DelayedMessageReadMemoryRepository extends MemoryConversationRepository {
  final messageReadStarted = Completer<void>();
  final releaseMessageRead = Completer<void>();
  bool delayNextMessageRead = false;

  @override
  Future<List<StroomMessage>> getMessages(
    String conversationId, {
    int offset = 0,
    int limit = 50,
  }) async {
    if (delayNextMessageRead) {
      delayNextMessageRead = false;
      messageReadStarted.complete();
      await releaseMessageRead.future;
    }
    return super.getMessages(conversationId, offset: offset, limit: limit);
  }
}

class _CapturedDelayedMessageReadMemoryRepository
    extends MemoryConversationRepository {
  final messageReadStarted = Completer<void>();
  final releaseMessageRead = Completer<void>();
  bool delayNextMessageRead = false;

  @override
  Future<List<StroomMessage>> getMessages(
    String conversationId, {
    int offset = 0,
    int limit = 50,
  }) async {
    final captured = await super.getMessages(
      conversationId,
      offset: offset,
      limit: limit,
    );
    if (delayNextMessageRead) {
      delayNextMessageRead = false;
      messageReadStarted.complete();
      await releaseMessageRead.future;
    }
    return captured;
  }
}

class _RecordingMessageChangesMemoryRepository
    extends MemoryConversationRepository {
  final changesByWrite = <List<ConversationRepositoryChange>>[];

  @override
  Future<void> applySnapshotChanges({
    required List<ConversationRepositoryChange> changes,
    required List<String> conversationOrder,
    required List<String> deleteConversationIds,
  }) async {
    changesByWrite.add(changes);
    await super.applySnapshotChanges(
      changes: changes,
      conversationOrder: conversationOrder,
      deleteConversationIds: deleteConversationIds,
    );
  }
}

class _DelayedSnapshotMemoryRepository extends MemoryConversationRepository {
  final snapshotStarted = Completer<void>();
  final releaseSnapshot = Completer<void>();
  bool delayNextSnapshot = false;

  @override
  Future<void> applySnapshotChanges({
    required List<ConversationRepositoryChange> changes,
    required List<String> conversationOrder,
    required List<String> deleteConversationIds,
  }) async {
    if (delayNextSnapshot) {
      delayNextSnapshot = false;
      snapshotStarted.complete();
      await releaseSnapshot.future;
    }
    await super.applySnapshotChanges(
      changes: changes,
      conversationOrder: conversationOrder,
      deleteConversationIds: deleteConversationIds,
    );
  }
}

class _DelayedInitializeMemoryRepository extends MemoryConversationRepository {
  final initializeStarted = Completer<void>();
  final releaseInitialize = Completer<void>();

  @override
  Future<void> initialize() async {
    if (!initializeStarted.isCompleted) {
      initializeStarted.complete();
      await releaseInitialize.future;
    }
    await super.initialize();
  }
}

class _MarkerCheckingMemoryRepository extends MemoryConversationRepository {
  bool markerPresentBeforeImport = false;

  @override
  Future<void> importConversation(StroomConversation conversation) async {
    final preferences = await SharedPreferences.getInstance();
    markerPresentBeforeImport =
        preferences.getString(ConversationMigrationService.stateKey) != null;
    await super.importConversation(conversation);
  }
}

class _FailingConversationImportRepository
    extends MemoryConversationRepository {
  String? failConversationId;

  @override
  Future<void> importConversation(StroomConversation conversation) async {
    if (conversation.id == failConversationId) {
      failConversationId = null;
      throw StateError('simulated conversation write failure');
    }
    await super.importConversation(conversation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ConversationRepository', () {
    late MemoryConversationRepository repository;

    setUp(() async {
      repository = MemoryConversationRepository();
      await repository.initialize();
    });

    tearDown(() => repository.close());

    test('lists summaries and returns ordered message pages', () async {
      final conversation = StroomConversation(
        id: 'conversation-1',
        title: 'Paged history',
        createdAt: DateTime.utc(2025),
        updatedAt: DateTime.utc(2025, 1, 2),
      );
      await repository.upsertConversation(conversation);
      await repository.upsertConversation(
        StroomConversation(
          id: 'conversation-2',
          title: 'Second',
          createdAt: DateTime.utc(2025, 1, 1),
          updatedAt: DateTime.utc(2026),
        ),
      );
      await repository.setConversationOrder([
        'conversation-1',
        'conversation-2',
      ]);
      await repository.replaceMessages('conversation-1', [
        _message('m1', 0),
        _message('m2', 1),
        _message('m3', 2),
      ]);

      final summaries = await repository.listSummaries();
      final firstPage = await repository.getMessages(
        'conversation-1',
        offset: 0,
        limit: 2,
      );
      final secondPage = await repository.getMessages(
        'conversation-1',
        offset: 2,
        limit: 2,
      );

      expect(summaries.map((summary) => summary.id), [
        'conversation-1',
        'conversation-2',
      ]);
      expect(summaries.first.messageCount, 3);
      expect(firstPage.map((message) => message.id), ['m1', 'm2']);
      expect(secondPage.map((message) => message.id), ['m3']);
    });

    test(
      'updating one message leaves other message records unchanged',
      () async {
        await repository.upsertConversation(
          StroomConversation(id: 'conversation-1', title: 'Edit'),
        );
        await repository.replaceMessages('conversation-1', [
          _message('m1', 0, 'before'),
          _message('m2', 1, 'keep'),
        ]);

        await repository.upsertMessage(
          'conversation-1',
          _message('m1', 0, 'after'),
        );

        final messages = await repository.getMessages('conversation-1');
        expect(messages.map((message) => message.id), ['m1', 'm2']);
        expect(messages.first.content.single.data['text'], 'after');
        expect(messages.last.content.single.data['text'], 'keep');
      },
    );

    test(
      'applies metadata and message deltas as one repository change',
      () async {
        await repository.importConversation(
          StroomConversation(
            id: 'atomic-conversation',
            title: 'Before',
            messages: [_message('keep', 0), _message('remove', 1)],
          ),
        );

        await repository.applyConversationChanges(
          StroomConversation(id: 'atomic-conversation', title: 'After'),
          upsertMessages: [_message('keep', 0, 'edited')],
          deleteMessageIds: const ['remove'],
        );

        expect(
          (await repository.getConversation('atomic-conversation'))!.title,
          'After',
        );
        final messages = await repository.getMessages('atomic-conversation');
        expect(messages.map((message) => message.id), ['keep']);
        expect(messages.single.content.single.data['text'], 'edited');
      },
    );

    test('integrity check reports a dangling media reference', () async {
      await repository.upsertConversation(
        StroomConversation(id: 'conversation-media', title: 'Media'),
      );
      await repository.upsertMessage(
        'conversation-media',
        StroomMessage(
          id: 'media-message',
          role: 'user',
          sequence: 0,
          createdAt: DateTime.utc(2025),
          content: [
            StroomContentPart(
              type: 'image',
              data: {'reference': 'attachments/missing.png'},
            ),
          ],
        ),
      );

      final issues = await repository.checkIntegrity(
        readMedia: (_) async => null,
      );

      expect(issues.single.reason, 'missing_media');
      expect(issues.single.reference, 'attachments/missing.png');
    });

    test(
      'integrity validates duplicate media paths with distinct metadata',
      () async {
        await repository.upsertConversation(
          StroomConversation(id: 'conversation-media-metadata', title: 'Media'),
        );
        await repository.upsertMessage(
          'conversation-media-metadata',
          StroomMessage(
            id: 'media-metadata-message',
            role: 'user',
            sequence: 0,
            createdAt: DateTime.utc(2025),
            content: [
              for (final size in const [3, 4])
                StroomContentPart(
                  type: 'image',
                  data: {'storagePath': 'attachments/shared.png', 'size': size},
                ),
            ],
          ),
        );

        final issues = await repository.checkIntegrity(
          readMedia: (_) async => Uint8List.fromList([1, 2, 3]),
        );

        expect(issues.map((issue) => issue.reason), ['size_mismatch']);
      },
    );

    test('integrity check ignores external media URIs', () async {
      await repository.upsertConversation(
        StroomConversation(id: 'conversation-external-media', title: 'Remote'),
      );
      await repository.upsertMessage(
        'conversation-external-media',
        StroomMessage(
          id: 'external-media-message',
          role: 'assistant',
          sequence: 0,
          createdAt: DateTime.utc(2025),
          content: [
            StroomContentPart(
              type: 'image',
              data: {
                'reference': 'https://media.example/image.png',
                'thumbnailPath': 'https://media.example/image-thumb.png',
              },
            ),
            StroomContentPart.audio(
              reference: 'https://media.example/audio.mp3',
            ),
            StroomContentPart.video(
              reference: 'https://media.example/video.mp4',
            ),
            StroomContentPart.file(
              reference: 'https://media.example/document.pdf',
            ),
          ],
        ),
      );

      final readReferences = <String>[];
      final issues = await repository.checkIntegrity(
        readMedia: (reference) async {
          readReferences.add(reference);
          return null;
        },
      );

      expect(issues, isEmpty);
      expect(readReferences, isEmpty);
    });

    test(
      'integrity check uses local cache beside external media URI',
      () async {
        await repository.upsertConversation(
          StroomConversation(id: 'conversation-cached-media', title: 'Cached'),
        );
        await repository.upsertMessage(
          'conversation-cached-media',
          StroomMessage(
            id: 'cached-media-message',
            role: 'assistant',
            sequence: 0,
            createdAt: DateTime.utc(2025),
            content: [
              StroomContentPart(
                type: 'image',
                data: {
                  'reference': 'https://media.example/image.png',
                  'storagePath': 'attachments/cached.png',
                },
              ),
            ],
          ),
        );

        final readReferences = <String>[];
        final issues = await repository.checkIntegrity(
          readMedia: (reference) async {
            readReferences.add(reference);
            return Uint8List.fromList([1, 2, 3]);
          },
        );

        expect(issues, isEmpty);
        expect(readReferences, ['attachments/cached.png']);
      },
    );

    test('integrity check follows legacy attachment wrappers', () async {
      await repository.upsertConversation(
        StroomConversation(
          id: 'conversation-legacy-media',
          title: 'Legacy media',
        ),
      );
      await repository.upsertMessage(
        'conversation-legacy-media',
        StroomMessage(
          id: 'legacy-media-message',
          role: 'user',
          sequence: 0,
          createdAt: DateTime.utc(2025),
          content: [
            StroomContentPart(
              type: 'image',
              data: {
                'attachment': {'reference': 'attachments/photo.png'},
              },
            ),
          ],
        ),
      );

      final issues = await repository.checkIntegrity(
        readMedia: (reference) async => reference == 'attachments/photo.png'
            ? Uint8List.fromList([1, 2, 3])
            : null,
      );

      expect(issues, isEmpty);
    });

    test('integrity check follows legacy message attachment records', () async {
      await repository.upsertConversation(
        StroomConversation(
          id: 'conversation-legacy-record-media',
          title: 'Legacy record media',
        ),
      );
      await repository.upsertMessage(
        'conversation-legacy-record-media',
        StroomMessage(
          id: 'legacy-record-media-message',
          role: 'user',
          sequence: 0,
          createdAt: DateTime.utc(2025),
          extensions: {
            'stroom.legacy': {
              'record': {
                'attachments': [
                  {
                    'storagePath': 'attachments/legacy-photo.png',
                    'thumbnailPath': 'attachments/legacy-photo-thumb.png',
                  },
                  {'reference': 'attachments/legacy-photo-reference.png'},
                ],
              },
            },
          },
        ),
      );

      final issues = await repository.checkIntegrity(
        readMedia: (_) async => null,
      );

      expect(issues.map((issue) => issue.reference).toSet(), {
        'attachments/legacy-photo.png',
        'attachments/legacy-photo-thumb.png',
        'attachments/legacy-photo-reference.png',
      });
    });

    test(
      'integrity checks migrated nested and sibling media paths once',
      () async {
        await repository.upsertConversation(
          StroomConversation(
            id: 'conversation-deduplicated-media',
            title: 'Media',
          ),
        );
        await repository.upsertMessage(
          'conversation-deduplicated-media',
          StroomMessage(
            id: 'deduplicated-media-message',
            role: 'user',
            sequence: 0,
            createdAt: DateTime.utc(2025),
            content: [
              StroomContentPart(
                type: 'image',
                data: {
                  'attachment': {'storagePath': 'attachments/original.png'},
                  'thumbnailPath': 'attachments/thumbnail.png',
                },
              ),
            ],
            extensions: const {
              'stroom.legacy': {
                'record': {
                  'attachments': [
                    {
                      'storagePath': 'attachments/original.png',
                      'thumbnailPath': 'attachments/thumbnail.png',
                    },
                  ],
                },
              },
            },
          ),
        );

        final issues = await repository.checkIntegrity(
          readMedia: (_) async => null,
        );

        expect(issues.map((issue) => issue.reference).toList(), [
          'attachments/original.png',
          'attachments/thumbnail.png',
        ]);
      },
    );

    test('external media references retain each sibling thumbnail', () async {
      await repository.upsertConversation(
        StroomConversation(
          id: 'conversation-external-thumbnails',
          title: 'Media',
        ),
      );
      await repository.upsertMessage(
        'conversation-external-thumbnails',
        StroomMessage(
          id: 'external-thumbnails-message',
          role: 'user',
          sequence: 0,
          createdAt: DateTime.utc(2025),
          content: [
            for (final thumbnail in const [
              'attachments/thumbnail-a.png',
              'attachments/thumbnail-b.png',
            ])
              StroomContentPart(
                type: 'image',
                data: {
                  'attachment': {
                    'reference': 'https://media.example/image.png',
                  },
                  'thumbnailPath': thumbnail,
                },
              ),
          ],
        ),
      );

      final issues = await repository.checkIntegrity(
        readMedia: (_) async => null,
      );

      expect(issues.map((issue) => issue.reference).toList(), [
        'attachments/thumbnail-a.png',
        'attachments/thumbnail-b.png',
      ]);
    });

    test('integrity check leaves open extension references opaque', () async {
      await repository.upsertConversation(
        StroomConversation(
          id: 'conversation-extension-reference',
          title: 'Protocol extension',
          extensions: {
            'example.protocol': {'reference': 'https://example.test/resource'},
          },
        ),
      );

      final issues = await repository.checkIntegrity(
        readMedia: (_) async => null,
      );

      expect(issues, isEmpty);
    });

    test('integrity check reports a missing derived thumbnail', () async {
      await repository.upsertConversation(
        StroomConversation(id: 'conversation-thumbnail', title: 'Thumbnail'),
      );
      await repository.upsertMessage(
        'conversation-thumbnail',
        StroomMessage(
          id: 'thumbnail-message',
          role: 'user',
          sequence: 0,
          createdAt: DateTime.utc(2025),
          content: [
            StroomContentPart(
              type: 'image',
              data: {
                'reference': 'attachments/image.png',
                'thumbnailPath': 'attachments/image-thumb.png',
              },
            ),
          ],
        ),
      );

      final issues = await repository.checkIntegrity(
        readMedia: (reference) async => reference == 'attachments/image.png'
            ? Uint8List.fromList([1, 2, 3])
            : null,
      );

      expect(issues.single.reference, 'attachments/image-thumb.png');
      expect(issues.single.reason, 'missing_media');
    });

    test(
      'backup export and restore retain message rows and list order',
      () async {
        await repository.upsertConversation(
          StroomConversation(id: 'backup-a', title: 'A'),
        );
        await repository.upsertConversation(
          StroomConversation(id: 'backup-b', title: 'B'),
        );
        await repository.setConversationOrder(['backup-b', 'backup-a']);
        await repository.setMigrationSourceHash('legacy-source-hash');
        await repository.replaceMessages('backup-a', [
          _message('backup-m1', 0),
        ]);
        final backup = await repository.exportData();

        final restored = MemoryConversationRepository();
        await restored.restoreData(backup);

        expect((await restored.listSummaries()).map((summary) => summary.id), [
          'backup-b',
          'backup-a',
        ]);
        expect((await restored.getMessages('backup-a')).single.id, 'backup-m1');
        expect(await restored.migrationSourceHash(), 'legacy-source-hash');
        await restored.close();
      },
    );

    test(
      'memory restore normalizes a malformed migration source hash',
      () async {
        await repository.upsertConversation(
          StroomConversation(id: 'restore-before', title: 'Before restore'),
        );
        await repository.setMigrationSourceHash('previous-source');

        await repository.restoreData({
          'schemaVersion': 1,
          'migrationSourceHash': 42,
          'conversationOrder': ['restore-after'],
          'conversations': [
            StroomConversation(
              id: 'restore-after',
              title: 'After restore',
            ).toMap(),
          ],
          'messages': const [],
        });

        expect(
          (await repository.listSummaries()).map((summary) => summary.id),
          ['restore-after'],
        );
        expect(await repository.migrationSourceHash(), isNull);
      },
    );
  });

  test('IndexedDB backup restore preserves empty migration marker', () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final repository = IndexedDbConversationRepository();
    await repository.initialize();
    await repository.upsertConversation(
      StroomConversation(id: 'restored-authoritative', title: 'Restored'),
    );
    await repository.setMigrationSourceHash('');
    final backup = await repository.exportData();

    final restored = IndexedDbConversationRepository();
    await restored.initialize();
    await restored.restoreData(backup);

    expect(await restored.migrationSourceHash(), '');
    await repository.close();
    await restored.close();
  });

  test('IndexedDB summary order refreshes across repository handles', () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final writer = IndexedDbConversationRepository();
    await writer.initialize();
    await writer.upsertConversation(
      StroomConversation(id: 'shared-order-a', title: 'A'),
    );
    await writer.upsertConversation(
      StroomConversation(id: 'shared-order-b', title: 'B'),
    );
    await writer.setConversationOrder(['shared-order-a', 'shared-order-b']);

    final reader = IndexedDbConversationRepository();
    await reader.initialize();
    await writer.setConversationOrder(['shared-order-b', 'shared-order-a']);

    expect((await reader.listSummaries()).map((summary) => summary.id), [
      'shared-order-b',
      'shared-order-a',
    ]);

    await writer.close();
    await reader.close();
  });

  test(
    'repository backup preserves opaque message conversationId fields',
    () async {
      final repository = MemoryConversationRepository();
      await repository.initialize();
      await repository.upsertConversation(
        StroomConversation(id: 'opaque-owner', title: 'Opaque owner'),
      );
      await repository.upsertMessage(
        'opaque-owner',
        StroomMessage(
          id: 'opaque-message',
          role: 'user',
          sequence: 0,
          createdAt: DateTime.utc(2025),
          content: [StroomContentPart.text('body')],
          extraFields: const {'conversationId': 'opaque-vendor-value'},
        ),
      );
      final backup = await repository.exportData();
      final exportedMessage = (backup['messages'] as List).single as Map;

      expect(exportedMessage['conversationId'], 'opaque-owner');
      expect(
        (exportedMessage['record'] as Map)['conversationId'],
        'opaque-vendor-value',
      );
      final restored = MemoryConversationRepository();
      await restored.restoreData(backup);

      expect(
        (await restored.getMessages('opaque-owner'))
            .single
            .extraFields['conversationId'],
        'opaque-vendor-value',
      );
      await repository.close();
      await restored.close();
    },
  );

  test('repository restore accepts legacy flat message backup rows', () async {
    final repository = MemoryConversationRepository();

    await repository.restoreData({
      'schemaVersion': 1,
      'conversations': [
        StroomConversation(id: 'legacy-owner', title: 'Legacy').toMap(),
      ],
      'messages': [
        {
          'conversationId': 'legacy-owner',
          ..._message('legacy-flat-message', 0).toMap(),
        },
      ],
    });

    expect(
      (await repository.getMessages('legacy-owner')).single.id,
      'legacy-flat-message',
    );
    await repository.close();
  });

  test('IndexedDB pages preserve signed numeric sequence order', () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final repository = IndexedDbConversationRepository();
    await repository.initialize();
    await repository.upsertConversation(
      StroomConversation(id: 'indexeddb-order', title: 'Sequence order'),
    );
    await repository.replaceMessages('indexeddb-order', [
      _message('negative-two', -2),
      _message('negative-one', -1),
      _message('zero', 0),
      _message('large-before', 999999999999),
      _message('large-after', 1000000000000),
    ]);

    final messages = await repository.getMessages('indexeddb-order');

    expect(messages.map((message) => message.id), [
      'negative-two',
      'negative-one',
      'zero',
      'large-before',
      'large-after',
    ]);
    await repository.close();
  });

  test('IndexedDB uses raw message ids to break sequence ties', () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final repository = IndexedDbConversationRepository();
    await repository.initialize();
    await repository.upsertConversation(
      StroomConversation(id: 'indexeddb-tie-order', title: 'Tie order'),
    );
    await repository.replaceMessages('indexeddb-tie-order', [
      _message('id:foo', 0),
      _message('id0', 0),
    ]);

    final messages = await repository.getMessages('indexeddb-tie-order');

    expect(messages.map((message) => message.id), ['id0', 'id:foo']);
    await repository.close();
  });

  test('IndexedDB replace collapses duplicate message ids', () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final repository = IndexedDbConversationRepository();
    await repository.initialize();
    await repository.upsertConversation(
      StroomConversation(id: 'indexeddb-duplicate-id', title: 'Duplicate'),
    );
    await repository.replaceMessages('indexeddb-duplicate-id', [
      _message('same-id', 0, 'old'),
      _message('same-id', 1, 'latest'),
    ]);

    final messages = await repository.getMessages('indexeddb-duplicate-id');
    final summaries = await repository.listSummaries();

    expect(messages, hasLength(1));
    expect(messages.single.sequence, 1);
    expect(messages.single.content.single.data['text'], 'latest');
    expect(summaries.single.messageCount, 1);
    await repository.close();
  });

  test('IndexedDB snapshot writes collapse duplicate message ids', () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final repository = IndexedDbConversationRepository();
    await repository.initialize();
    final conversation = StroomConversation(
      id: 'indexeddb-snapshot-duplicate-id',
      title: 'Snapshot duplicate',
    );
    final older = _message('same-id', 0, 'older');
    final latest = _message('same-id', 1, 'latest');
    await repository.upsertConversation(conversation);

    await repository.applyConversationChanges(
      conversation,
      upsertMessages: [older, latest],
    );
    var messages = await repository.getMessages(conversation.id);
    expect(messages, hasLength(1));
    expect(messages.single.sequence, 1);
    expect(messages.single.content.single.data['text'], 'latest');

    await repository.applySnapshotChanges(
      changes: [
        ConversationRepositoryChange(
          conversation: conversation,
          upsertMessages: [older],
        ),
        ConversationRepositoryChange(
          conversation: conversation,
          upsertMessages: [latest],
        ),
      ],
      conversationOrder: [conversation.id],
      deleteConversationIds: const [],
    );
    messages = await repository.getMessages(conversation.id);
    expect(messages, hasLength(1));
    expect(messages.single.sequence, 1);
    expect((await repository.listSummaries()).single.messageCount, 1);

    await repository.importConversation(
      StroomConversation(
        id: conversation.id,
        title: conversation.title,
        messages: [older, latest],
      ),
    );
    messages = await repository.getMessages(conversation.id);
    expect(messages, hasLength(1));
    expect(messages.single.sequence, 1);
    expect((await repository.listSummaries()).single.messageCount, 1);

    final stagedDelete = _message('staged-delete-id', 2, 'staged delete');
    await repository.applySnapshotChanges(
      changes: [
        ConversationRepositoryChange(
          conversation: conversation,
          upsertMessages: [stagedDelete],
        ),
        ConversationRepositoryChange(
          conversation: conversation,
          deleteMessageIds: [stagedDelete.id],
        ),
      ],
      conversationOrder: [conversation.id],
      deleteConversationIds: const [],
    );
    expect(
      (await repository.getMessages(conversation.id))
          .any((message) => message.id == stagedDelete.id),
      isFalse,
    );
    expect(
      await WebFileStore.keysWithPrefix(
        'conversation_repository/message_ids/'
        '${Uri.encodeComponent(conversation.id)}/'
        '${Uri.encodeComponent(stagedDelete.id)}',
      ),
      isEmpty,
    );
    await repository.close();
  });

  test('IndexedDB serializes concurrent updates to one message id', () async {
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final repository = IndexedDbConversationRepository();
    await repository.initialize();
    await repository.upsertConversation(
      StroomConversation(id: 'indexeddb-concurrent', title: 'Concurrent'),
    );
    await repository.upsertMessage(
      'indexeddb-concurrent',
      _message('shared-message-id', 0, 'initial'),
    );

    await Future.wait([
      repository.upsertMessage(
        'indexeddb-concurrent',
        _message('shared-message-id', 1, 'first update'),
      ),
      repository.upsertMessage(
        'indexeddb-concurrent',
        _message('shared-message-id', 2, 'last update'),
      ),
    ]);

    final messages = await repository.getMessages('indexeddb-concurrent');
    expect(messages, hasLength(1));
    expect(messages.single.id, 'shared-message-id');
    expect(messages.single.content.single.data['text'], 'last update');
    await repository.close();
  });

  group('ConversationMigrationService', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('imports a v0.5.6 upgrade fixture with stable paging and readable media', () async {
      final previousPathProvider = PathProviderPlatform.instance;
      final directory = Directory.systemTemp.createTempSync(
        'legacy_conversation_upgrade_',
      );
      PathProviderPlatform.instance = _TestPathProvider(directory.path);
      addTearDown(() {
        PathProviderPlatform.instance = previousPathProvider;
        directory.deleteSync(recursive: true);
      });

      final fixture = LegacyUpgradeFixtures.preferences('v0.5.6');
      final conversations =
          jsonDecode(fixture['conversations']! as String) as List;
      final conversation = Map<String, dynamic>.from(
        conversations.single as Map,
      );
      final fixtureMessage = Map<String, dynamic>.from(
        (conversation['messages'] as List).single as Map,
      );
      conversation['messages'] = [
        for (var index = 0; index < 45; index++)
          {
            ...fixtureMessage,
            'id': 'fixture-message-$index',
            if (index > 0) 'attachments': <Object>[],
          },
      ];
      conversation['isTemporary'] = true;
      conversation['temporaryExpiresAt'] = DateTime.now()
          .add(const Duration(hours: 24))
          .toIso8601String();
      conversation.remove('temporaryExpiryVersion');
      fixture['conversations'] = jsonEncode([conversation]);
      SharedPreferences.setMockInitialValues(fixture);

      final mediaFile = File(
        '${directory.path}/attachments/${LegacyUpgradeFixtures.attachmentPath.split('/').last}',
      );
      await mediaFile.parent.create(recursive: true);
      await mediaFile.writeAsBytes(LegacyUpgradeFixtures.attachmentBytes);

      final preferences = await SharedPreferences.getInstance();
      final repository = MemoryConversationRepository();
      final migration = ConversationMigrationService(
        repository,
        batchSize: 1,
        beforeBatchCommit: (batchIndex) async {
          if (batchIndex == 0) throw StateError('simulated interruption');
        },
      );

      await expectLater(migration.migrate(preferences), throwsStateError);
      expect(await repository.countConversations(), 0);
      migration.beforeBatchCommit = null;
      final result = await migration.migrate(preferences);

      expect(result.verified, isTrue);
      expect(result.conversationCount, 1);
      expect(result.messageCount, 45);
      final summaries = await repository.listSummaries();
      expect(summaries.map((summary) => summary.id), ['fixture-conversation']);
      final migrated = await repository.getConversation('fixture-conversation');
      final restoredConversation = ConversationRecordAdapter.toLegacyMap(
        migrated!,
        const [],
      );
      expect(restoredConversation['isTemporary'], isTrue);
      expect(
        restoredConversation['temporaryExpiresAt'],
        conversation['temporaryExpiresAt'],
      );
      final firstPage = await repository.getMessages(
        'fixture-conversation',
        limit: 20,
      );
      final secondPage = await repository.getMessages(
        'fixture-conversation',
        offset: 20,
        limit: 20,
      );
      final lastPage = await repository.getMessages(
        'fixture-conversation',
        offset: 40,
        limit: 20,
      );
      expect(firstPage.map((message) => message.id), [
        for (var index = 0; index < 20; index++) 'fixture-message-$index',
      ]);
      expect(secondPage.map((message) => message.id), [
        for (var index = 20; index < 40; index++) 'fixture-message-$index',
      ]);
      expect(lastPage.map((message) => message.id), [
        for (var index = 40; index < 45; index++) 'fixture-message-$index',
      ]);
      final firstLegacyMessage = ConversationRecordAdapter.messageToLegacyMap(
        firstPage.first,
      );
      final firstAttachment =
          (firstLegacyMessage['attachments'] as List).single as Map;
      expect(firstAttachment['id'], 'fixture-attachment');
      expect(
        firstAttachment['storagePath'],
        LegacyUpgradeFixtures.attachmentPath,
      );
      expect(
        await AttachmentStorage.readFile(
          firstAttachment['storagePath'] as String,
        ),
        LegacyUpgradeFixtures.attachmentBytes,
      );
      final attachmentManifest = jsonDecode(
        preferences.getString(
          ConversationMigrationService.attachmentManifestBackupKey,
        )!,
      ) as List;
      final manifestAttachment = attachmentManifest.single as Map;
      expect(manifestAttachment['id'], 'fixture-attachment');
      expect(
        manifestAttachment['storagePath'],
        LegacyUpgradeFixtures.attachmentPath,
      );

      final retry = await migration.migrate(preferences);
      expect(retry.verified, isTrue);
      expect(await repository.countMessages(), 45);
      await repository.close();
    });

    test(
      'retries a failed repository write after the completed batch',
      () async {
        final preferences = await SharedPreferences.getInstance();
        final raw =
            '[${_legacyConversation('write-first', ['m1'])},'
            '${_legacyConversation('write-second', ['m2'])}]';
        await preferences.setString('conversations', raw);
        final repository = _FailingConversationImportRepository()
          ..failConversationId = 'write-second';
        final migration = ConversationMigrationService(
          repository,
          batchSize: 1,
        );

        await expectLater(migration.migrate(preferences), throwsStateError);
        expect(await repository.countConversations(), 1);
        expect(await repository.migrationSourceHash(), isNull);
        expect(preferences.getString('conversations'), raw);

        final result = await migration.migrate(preferences);
        expect(result.verified, isTrue);
        expect(await repository.countConversations(), 2);
        expect(await repository.countMessages(), 2);
        expect(
          (await repository.listSummaries()).map((summary) => summary.id),
          ['write-first', 'write-second'],
        );
        expect(preferences.getString('conversations'), raw);
        await repository.close();
      },
    );

    test(
      'isolates a malformed legacy row and migrates valid siblings',
      () async {
        final originalStore = SharedPreferencesStorePlatform.instance;
        final store = _RejectConversationQuarantineStore();
        SharedPreferencesStorePlatform.instance = store;
        final preferences = await SharedPreferences.getInstance();
        final raw =
            '[${_legacyConversation('valid-before-corruption', ['m1'])},'
            '{"title":"missing stable ID","messages":[],'
            '"draftAttachments":[{"storagePath":42,'
            '"thumbnailPath":"attachments/should-not-backup.png"}]},'
            '{"id":"bad-checksum","title":"bad checksum",'
            '"messages":[],"draftAttachments":[{"hash":42}]},'
            '{"id":"bad-digest","title":"bad digest",'
            '"messages":[],"draftAttachments":[{"storagePath":"attachments/invalid-digest.png",'
            '"sha256":"invalid"}]},'
            '{"id":"bad-filename","title":"bad filename",'
            '"messages":[],"draftAttachments":[{"fileName":42, '
            '"base64Data":"AQID"}]},'
            '{"id":"bad-empty-ref","title":"empty reference",'
            '"messages":[],"draftAttachments":[{"storagePath":""}]},'
            '{"id":"bad-flat-block","title":"bad flat block",'
            '"messages":[{"id":"m","role":"user","content":"",'
            '"blocks":[{"type":"image","reference":""}]}]},'
            '{"id":"bad-nested-media","title":"bad nested media",'
            '"messages":[{"id":"m","role":"user","content":"",'
            '"blocks":[{"type":"image","attachment":{"storagePath":42,'
            '"base64Data":"AQID"}}]}]}]';
        await preferences.setString('conversations', raw);
        final repository = MemoryConversationRepository();
        final migration = ConversationMigrationService(repository);

        try {
          await expectLater(migration.migrate(preferences), throwsStateError);
          expect(await repository.countConversations(), 0);
          expect(await repository.migrationSourceHash(), isNull);

          store.rejectQuarantineWrites = false;
          final result = await migration.migrate(preferences);
          expect(result.verified, isTrue);
          expect(await repository.countConversations(), 1);
          expect(await repository.migrationSourceHash(), isNotNull);
          await preferences.reload();
          expect(
            preferences.getKeys().where(
              (key) => key.startsWith('conversations_corrupt_'),
            ),
            hasLength(7),
          );
          expect(preferences.getString('conversations'), raw);
          expect(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            ),
            isNot(contains('should-not-backup.png')),
          );
          expect(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            ),
            isNot(contains('invalid-digest.png')),
          );
          expect(
            preferences.getString(ConversationMigrationService.backupKey),
            raw,
          );
          final quarantineKeys = preferences
              .getKeys()
              .where((key) => key.startsWith('conversations_corrupt_'))
              .toList();
          expect(quarantineKeys, hasLength(7));
          final quarantined = jsonDecode(
            preferences.getString(
              quarantineKeys.firstWhere((key) => key.endsWith('_1')),
            )!,
          ) as Map;
          expect(quarantined['sourceIndex'], 1);
          expect((quarantined['record'] as Map)['title'], 'missing stable ID');
          final malformedMediaQuarantine = jsonDecode(
            preferences.getString(
              quarantineKeys.firstWhere((key) => key.endsWith('_7')),
            )!,
          ) as Map;
          expect(malformedMediaQuarantine['sourceIndex'], 7);
          expect(
            jsonEncode(malformedMediaQuarantine['record']),
            contains('"base64Data":"AQID"'),
          );

          final duplicateRun = await migration.migrate(preferences);
          expect(duplicateRun.verified, isTrue);
          expect(await repository.countConversations(), 1);
          expect(
            preferences.getKeys().where(
              (key) => key.startsWith('conversations_corrupt_'),
            ),
            hasLength(7),
          );

          final corrected =
              '[${_legacyConversation('valid-before-corruption', ['m1'])}]';
          await preferences.setString('conversations', corrected);
          final correctedResult = await migration.migrate(preferences);
          expect(correctedResult.verified, isTrue);
          expect(await repository.countConversations(), 1);
          expect(
            (await repository.getMessages('valid-before-corruption')).single.id,
            'm1',
          );
        } finally {
          await repository.close();
          SharedPreferencesStorePlatform.instance = originalStore;
        }
      },
    );

    test('does not quarantine a source row for a malformed media manifest', () async {
      final previousPathProvider = PathProviderPlatform.instance;
      final directory = Directory.systemTemp.createTempSync(
        'conversation_manifest_migration_',
      );
      PathProviderPlatform.instance = _TestPathProvider(directory.path);
      addTearDown(() {
        PathProviderPlatform.instance = previousPathProvider;
        directory.deleteSync(recursive: true);
      });
      for (final malformedManifest in const ['{}', '[']) {
        final fixture = LegacyUpgradeFixtures.preferences('v0.5.6');
        final raw = fixture['conversations']! as String;
        final decoded = jsonDecode(raw) as List;
        final message = Map<String, dynamic>.from(
          ((decoded.single as Map)['messages'] as List).single as Map,
        );
        final attachment = Map<String, dynamic>.from(
          (message['attachments'] as List).single as Map,
        );
        final validManifest = jsonEncode([attachment]);
        SharedPreferences.setMockInitialValues(fixture);
        final preferences = await SharedPreferences.getInstance();
        final mediaFile = File(
          '${directory.path}/attachments/${LegacyUpgradeFixtures.attachmentPath.split('/').last}',
        );
        await mediaFile.parent.create(recursive: true);
        await mediaFile.writeAsBytes(LegacyUpgradeFixtures.attachmentBytes);
        await preferences.setString('conversations', raw);
        await preferences.setString(
          ConversationMigrationService.attachmentManifestBackupKey,
          malformedManifest,
        );
        final repository = MemoryConversationRepository();
        final migration = ConversationMigrationService(repository);

        try {
          await expectLater(migration.migrate(preferences), throwsStateError);
          expect(await repository.countConversations(), 0);
          expect(await repository.migrationSourceHash(), isNull);
          expect(preferences.getString('conversations'), raw);
          expect(
            preferences.getKeys().where(
              (key) => key.startsWith('conversations_corrupt_'),
            ),
            isEmpty,
          );

          await preferences.setString(
            ConversationMigrationService.attachmentManifestBackupKey,
            validManifest,
          );
          final result = await migration.migrate(preferences);
          expect(result.verified, isTrue);
          expect(await repository.countConversations(), 1);
        } finally {
          await repository.close();
        }
      }
    });

    test(
      'retains remote-only and inline drafts sharing a URL in either order',
      () async {
        final originalStore = SharedPreferencesStorePlatform.instance;
        final originalPathProvider = PathProviderPlatform.instance;
        final directory = Directory.systemTemp.createTempSync(
          'remote_inline_media_',
        );
        PathProviderPlatform.instance = _TestPathProvider(directory.path);
        addTearDown(() {
          PathProviderPlatform.instance = originalPathProvider;
          directory.deleteSync(recursive: true);
        });
        final remote = {
          'id': 'remote-only',
          'fileName': 'remote.png',
          'reference': 'https://cdn.example/shared-remote.png',
          'thumbnailPath': 'attachments/shared-thumbnail.png',
        };
        final remoteSecond = {
          'id': 'remote-only-second',
          'fileName': 'remote-second.png',
          'reference': 'https://cdn.example/shared-remote.png',
          'thumbnailPath': 'attachments/shared-thumbnail.png',
        };
        final inline = {
          'id': 'inline-with-same-url',
          'fileName': 'inline.png',
          'reference': 'https://cdn.example/shared-remote.png',
          'thumbnailPath': 'attachments/shared-thumbnail.png',
          'base64Data': 'AQID',
        };
        for (final orderedAttachments in [
          [remote, remoteSecond, inline],
          [inline, remoteSecond, remote],
        ]) {
          SharedPreferences.setMockInitialValues({});
          final preferences = await SharedPreferences.getInstance();
          await preferences.setString(
            'conversations',
            jsonEncode([
              {
                'id': 'remote-inline-shared',
                'title': 'Remote and inline',
                'draftAttachments': orderedAttachments,
              },
            ]),
          );
          AttachmentStorage.saveFileOverrideForTesting = (_, __) async =>
              'attachments/inline-materialized.png';
          AttachmentStorage.readFileOverrideForTesting = (_) async =>
              Uint8List.fromList([1, 2, 3]);
          final repository = MemoryConversationRepository();
          final migration = ConversationMigrationService(repository);
          try {
            for (var attempt = 0; attempt < 2; attempt++) {
              if (attempt == 1) {
                await preferences.remove(
                  ConversationMigrationService.attachmentManifestBackupKey,
                );
              }
              expect((await migration.migrate(preferences)).verified, isTrue);
              final manifest = jsonDecode(
                preferences.getString(
                  ConversationMigrationService.attachmentManifestBackupKey,
                )!,
              ) as List;
              expect(manifest, hasLength(3));
              expect(
                manifest.map((entry) => (entry as Map)['id']),
                containsAll([
                  'remote-only',
                  'remote-only-second',
                  'inline-with-same-url',
                ]),
              );
              expect(
                manifest
                    .map((entry) => (entry as Map)['storagePath'])
                    .whereType<String>(),
                contains('attachments/inline-materialized.png'),
              );
            }
          } finally {
            AttachmentStorage.resetOverridesForTesting();
            await repository.close();
            SharedPreferencesStorePlatform.instance = originalStore;
          }
        }
      },
    );

    test('preserves local files for duplicate external URLs in either source order', () async {
      final originalStore = SharedPreferencesStorePlatform.instance;
      final originalPathProvider = PathProviderPlatform.instance;
      final directory = Directory.systemTemp.createTempSync(
        'shared_external_media_',
      );
      PathProviderPlatform.instance = _TestPathProvider(directory.path);
      addTearDown(() {
        PathProviderPlatform.instance = originalPathProvider;
        directory.deleteSync(recursive: true);
      });
      final sharedReference = 'https://cdn.example/shared-draft.png';
      final attachments = [
        {
          'id': 'local-a',
          'fileName': 'a.png',
          'reference': sharedReference,
          'storagePath': 'attachments/local-a.png',
        },
        {
          'id': 'inline-b',
          'fileName': 'b.png',
          'reference': sharedReference,
          'base64Data': 'AQID',
        },
      ];
      for (final orderedAttachments in [
        attachments,
        attachments.reversed.toList(),
      ]) {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(
          'conversations',
          jsonEncode([
            {
              'id': 'shared-external-draft',
              'title': 'Shared external draft',
              'draftAttachments': orderedAttachments,
            },
          ]),
        );
        AttachmentStorage.saveFileOverrideForTesting = (fileName, _) async =>
            'attachments/materialized-$fileName';
        AttachmentStorage.readFileOverrideForTesting = (_) async =>
            Uint8List.fromList([1, 2, 3]);
        final repository = MemoryConversationRepository();
        final migration = ConversationMigrationService(repository);
        try {
          expect((await migration.migrate(preferences)).verified, isTrue);
          for (var attempt = 0; attempt < 2; attempt++) {
            if (attempt == 1) {
              await preferences.remove(
                ConversationMigrationService.attachmentManifestBackupKey,
              );
            }
            expect((await migration.migrate(preferences)).verified, isTrue);
            final manifest = jsonDecode(
              preferences.getString(
                ConversationMigrationService.attachmentManifestBackupKey,
              )!,
            ) as List;
            expect(
              manifest.map((entry) => (entry as Map)['storagePath']),
              containsAll([
                'attachments/local-a.png',
                'attachments/materialized-b.png',
              ]),
            );
          }
        } finally {
          AttachmentStorage.resetOverridesForTesting();
          await repository.close();
          SharedPreferencesStorePlatform.instance = originalStore;
        }
      }
    });

    test(
      'merges matching local references with storage paths in either order',
      () async {
        final blocks = [
          {
            'id': 'same-inline-media',
            'type': 'image',
            'reference': 'attachments/same-inline-media.png',
            'storagePath': 'attachments/materialized-same-inline-media.png',
            'fileName': 'persisted-inline.png',
            'mimeType': 'image/png',
            'thumbnailPath': 'attachments/persisted-thumbnail.png',
          },
          {
            'id': 'same-inline-media',
            'type': 'image',
            'reference': 'attachments/same-inline-media.png',
            'fileName': 'placeholder-inline.png',
            'mimeType': null,
            'thumbnailPath': null,
          },
        ];
        for (final orderedBlocks in [blocks, blocks.reversed.toList()]) {
          SharedPreferences.setMockInitialValues({});
          final preferences = await SharedPreferences.getInstance();
          final source = jsonDecode(
            _legacyConversation('matching-local-reference', ['m1']),
          ) as Map<String, dynamic>;
          ((source['messages'] as List).single as Map)['blocks'] =
              orderedBlocks;
          await preferences.setString('conversations', jsonEncode([source]));
          AttachmentStorage.readFileOverrideForTesting = (_) async =>
              Uint8List.fromList([1]);
          final repository = MemoryConversationRepository();
          try {
            expect(
              (await ConversationMigrationService(repository)
                      .migrate(preferences))
                  .verified,
              isTrue,
            );
            final manifest = jsonDecode(
              preferences.getString(
                ConversationMigrationService.attachmentManifestBackupKey,
              )!,
            ) as List;
            expect(manifest, hasLength(1));
            expect(
              (manifest.single as Map)['storagePath'],
              'attachments/materialized-same-inline-media.png',
            );
            expect(
              (manifest.single as Map)['fileName'],
              'persisted-inline.png',
            );
            expect((manifest.single as Map)['mimeType'], 'image/png');
            expect(
              (manifest.single as Map)['thumbnailPath'],
              'attachments/persisted-thumbnail.png',
            );
          } finally {
            AttachmentStorage.resetOverridesForTesting();
            await repository.close();
          }
        }
      },
    );

    test(
      'keeps thumbnail-only message media distinct in either source order',
      () async {
        final blocks = [
          {
            'id': 'thumbnail-only-a',
            'type': 'image',
            'attachment': {
              'thumbnailPath': 'attachments/shared-thumbnail-only.png',
            },
          },
          {
            'id': 'thumbnail-only-b',
            'type': 'image',
            'attachment': {
              'thumbnailPath': 'attachments/shared-thumbnail-only.png',
            },
          },
        ];
        for (final orderedBlocks in [blocks, blocks.reversed.toList()]) {
          SharedPreferences.setMockInitialValues({});
          final preferences = await SharedPreferences.getInstance();
          final source = jsonDecode(
            _legacyConversation('thumbnail-only-shared', ['m1']),
          ) as Map<String, dynamic>;
          ((source['messages'] as List).single as Map)['blocks'] =
              orderedBlocks;
          await preferences.setString('conversations', jsonEncode([source]));
          AttachmentStorage.readFileOverrideForTesting = (_) async =>
              Uint8List.fromList([1]);
          final repository = MemoryConversationRepository();
          try {
            expect(
              (await ConversationMigrationService(repository)
                      .migrate(preferences))
                  .verified,
              isTrue,
            );
            final manifest = jsonDecode(
              preferences.getString(
                ConversationMigrationService.attachmentManifestBackupKey,
              )!,
            ) as List;
            expect(manifest, hasLength(2));
            expect(
              manifest.map((entry) => (entry as Map)['id']),
              containsAll(['thumbnail-only-a', 'thumbnail-only-b']),
            );
          } finally {
            AttachmentStorage.resetOverridesForTesting();
            await repository.close();
          }
        }
      },
    );

    test(
      'preserves separate storage paths when shared local references reverse',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final source = jsonDecode(
          _legacyConversation('shared-local-reference', ['m1']),
        ) as Map<String, dynamic>;
        final message = (source['messages'] as List).single as Map;
        message['blocks'] = [
          {
            'type': 'image',
            'reference': 'attachments/shared-reference.png',
            'storagePath': 'attachments/reference-b.png',
          },
          {
            'type': 'image',
            'reference': 'attachments/shared-reference.png',
            'storagePath': 'attachments/reference-a.png',
          },
        ];
        await preferences.setString('conversations', jsonEncode([source]));
        AttachmentStorage.readFileOverrideForTesting = (_) async =>
            Uint8List.fromList([1]);
        final repository = MemoryConversationRepository();
        try {
          expect(
            (await ConversationMigrationService(repository)
                    .migrate(preferences))
                .verified,
            isTrue,
          );
          final manifest = jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List;
          expect(
            manifest.map((entry) => (entry as Map)['storagePath']),
            containsAll([
              'attachments/reference-a.png',
              'attachments/reference-b.png',
            ]),
          );
        } finally {
          AttachmentStorage.resetOverridesForTesting();
          await repository.close();
        }
      },
    );

    test(
      'keeps distinct media references that share one thumbnail path',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final source = jsonDecode(
          _legacyConversation('shared-thumbnail', ['m1']),
        ) as Map<String, dynamic>;
        final message = (source['messages'] as List).single as Map;
        message['blocks'] = [
          {
            'type': 'image',
            'reference': 'attachments/image-a.png',
            'storagePath': 'attachments/shared-primary.png',
            'thumbnailPath': 'attachments/shared-thumb.png',
          },
          {
            'type': 'image',
            'reference': 'attachments/image-b.png',
            'storagePath': 'attachments/shared-primary.png',
            'thumbnailPath': 'attachments/shared-thumb.png',
          },
          {
            'type': 'image',
            'reference': 'https://cdn.example/shared.png',
            'storagePath': 'attachments/local-a.png',
          },
          {
            'type': 'image',
            'reference': 'https://cdn.example/shared.png',
            'storagePath': 'attachments/local-b.png',
          },
          {
            'type': 'image',
            'reference': 'attachments/shared-reference.png',
            'storagePath': 'attachments/reference-a.png',
          },
          {
            'type': 'image',
            'reference': 'attachments/shared-reference.png',
            'storagePath': 'attachments/reference-b.png',
          },
          {
            'id': 'same-path-a',
            'type': 'image',
            'reference': 'attachments/same-reference-and-storage.png',
            'storagePath': 'attachments/same-reference-and-storage.png',
            'fileName': 'same-a.png',
          },
          {
            'id': 'same-path-b',
            'type': 'image',
            'reference': 'attachments/same-reference-and-storage.png',
            'storagePath': 'attachments/same-reference-and-storage.png',
            'fileName': 'same-b.png',
          },
        ];
        await preferences.setString('conversations', jsonEncode([source]));
        AttachmentStorage.readFileOverrideForTesting = (_) async =>
            Uint8List.fromList([1]);
        final repository = MemoryConversationRepository();
        final migration = ConversationMigrationService(repository);
        try {
          expect((await migration.migrate(preferences)).verified, isTrue);
          final manifest = jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List;
          expect(
            manifest.map((entry) => (entry as Map)['reference']),
            containsAll(['attachments/image-a.png', 'attachments/image-b.png']),
          );
          expect(
            manifest.map((entry) => (entry as Map)['storagePath']),
            containsAll([
              'attachments/local-a.png',
              'attachments/local-b.png',
              'attachments/reference-a.png',
              'attachments/reference-b.png',
            ]),
          );
          expect(
            manifest
                .where(
                  (entry) =>
                      (entry as Map)['reference'] ==
                      'attachments/same-reference-and-storage.png',
                )
                .map((entry) => (entry as Map)['id']),
            containsAll(['same-path-a', 'same-path-b']),
          );
        } finally {
          AttachmentStorage.resetOverridesForTesting();
          await repository.close();
        }
      },
    );

    test(
      'keeps sibling file metadata for wrapped message attachments',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final source = jsonDecode(
          _legacyConversation('wrapped-sibling-metadata', ['m1']),
        ) as Map<String, dynamic>;
        final message = (source['messages'] as List).single as Map;
        message['blocks'] = [
          {
            'type': 'file',
            'storagePath': null,
            'fileName': null,
            'mimeType': null,
            'data': {
              'storagePath': 'attachments/wrapped-sibling.txt',
              'fileName': 'notes.txt',
              'mimeType': 'text/plain',
              'attachment': {
                'id': 'wrapped-sibling',
                'storagePath': null,
                'fileName': null,
                'mimeType': null,
                'base64Data': 'AQID',
                'vendor': {'base64Data': 'opaque'},
              },
            },
          },
        ];
        await preferences.setString('conversations', jsonEncode([source]));
        AttachmentStorage.readFileOverrideForTesting = (_) async =>
            Uint8List.fromList([1]);
        final repository = MemoryConversationRepository();
        try {
          expect(
            (await ConversationMigrationService(repository)
                    .migrate(preferences))
                .verified,
            isTrue,
          );
          final manifest = jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List;
          final attachment = manifest.cast<Map>().singleWhere(
            (entry) => entry['id'] == 'wrapped-sibling',
          );
          expect(attachment['storagePath'], 'attachments/wrapped-sibling.txt');
          expect(attachment['fileName'], 'notes.txt');
          expect(attachment['mimeType'], 'text/plain');
          final storedMessage = (await repository.getMessages(
            'wrapped-sibling-metadata',
          )).single;
          final storedPart = storedMessage.content.singleWhere(
            (part) => part.type == 'file',
          );
          final storedAttachment = storedPart.data['attachment'] as Map;
          expect(storedAttachment['base64Data'], isNull);
          expect((storedAttachment['vendor'] as Map)['base64Data'], 'opaque');
        } finally {
          AttachmentStorage.resetOverridesForTesting();
          await repository.close();
        }
      },
    );

    test(
      'preserves flat media block references in the attachment manifest',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final source = jsonDecode(
          _legacyConversation('flat-media-block', ['m1']),
        ) as Map<String, dynamic>;
        final message = (source['messages'] as List).single as Map;
        message['blocks'] = [
          {
            'type': 'image',
            'reference': 'attachments/flat.png',
            'data': {
              'mimeType': 'image/png',
              'reference': 'attachments/should-not-win.png',
            },
          },
          {
            'type': 'image',
            'data': {
              'storagePath': 'attachments/inline-block.png',
              'base64Data': 'AQID',
            },
          },
          {
            'type': 'image',
            'attachment': {'storagePath': 'attachments/wrapped.png'},
          },
          {
            'type': 'image',
            'reference': 'attachments/sibling.png',
            'sha256': List.filled(64, 'a').join(),
            'data': {
              'attachment': {'id': 'sibling-attachment'},
            },
          },
          {
            'type': 'custom_media',
            'data': {
              'attachment': {
                'id': 'custom-attachment',
                'storagePath': 'attachments/custom.png',
                'fileSize': 3,
                'base64Data': 'AQID',
              },
              'fileSize': 3,
            },
          },
        ];
        message['contentParts'] = [
          {
            'type': 'custom_media',
            'data': {
              'attachment': {
                'id': 'content-part-media',
                'storagePath': 'attachments/contentpart.png',
                'sha256': sha256
                    .convert(Uint8List.fromList([1, 2, 3]))
                    .toString(),
              },
            },
          },
          {'type': 'citation', 'reference': 'citation-1'},
        ];
        message['attachments'] = [
          {
            'id': 'legacy-attachment',
            'storagePath': 'attachments/legacy-message.txt',
            'fileSize': 3,
            'base64Data': 'AQID',
          },
        ];
        await preferences.setString('conversations', jsonEncode([source]));
        await preferences.setString(
          ConversationMigrationService.attachmentManifestBackupKey,
          '[{"storagePath":"attachments/old.png","base64Data":"AQID"}]',
        );
        AttachmentStorage.readFileOverrideForTesting = (_) async =>
            Uint8List.fromList([1, 2, 3]);
        final repository = MemoryConversationRepository();
        final migration = ConversationMigrationService(repository);
        try {
          await expectLater(migration.migrate(preferences), throwsStateError);
          final blocks = (message['blocks'] as List);
          (blocks[3] as Map)['sha256'] = sha256
              .convert(Uint8List.fromList([1, 2, 3]))
              .toString();
          await preferences.setString('conversations', jsonEncode([source]));
          AttachmentStorage.readFileOverrideForTesting = (_) async => null;
          await expectLater(migration.migrate(preferences), throwsStateError);
          AttachmentStorage.readFileOverrideForTesting = (_) async =>
              Uint8List.fromList([1, 2, 3]);
          final result = await migration.migrate(preferences);
          expect(result.verified, isTrue);
          await preferences.setString(
            ConversationMigrationService.attachmentManifestBackupKey,
            '[{"storagePath":"attachments/old.png","base64Data":"AQID"}]',
          );
          await preferences.remove(
            'conversations.migration.attachment_manifest_source_hash',
          );
          expect((await migration.migrate(preferences)).verified, isTrue);
          final manifest = jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List;
          final refs = manifest
              .map(
                (entry) => (entry as Map)['reference'] ?? entry['storagePath'],
              )
              .toSet();
          expect(refs, contains('attachments/flat.png'));
          expect(refs, contains('attachments/inline-block.png'));
          expect(refs, contains('attachments/legacy-message.txt'));
          expect(refs, contains('attachments/wrapped.png'));
          expect(refs, contains('attachments/sibling.png'));
          expect(
            (manifest.singleWhere(
              (entry) =>
                  (entry as Map)['reference'] == 'attachments/sibling.png',
            ) as Map)['sha256'],
            sha256.convert(Uint8List.fromList([1, 2, 3])).toString(),
          );
          expect(refs, contains('attachments/custom.png'));
          expect(refs, contains('attachments/contentpart.png'));
          expect(refs, isNot(contains('attachments/should-not-win.png')));
          expect(refs, isNot(contains('citation-1')));
          expect(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            ),
            isNot(contains('base64Data')),
          );
          expect(
            jsonEncode(await repository.exportData()),
            isNot(contains('base64Data')),
          );
          expect(
            preferences.getString('conversations'),
            contains('base64Data'),
          );
        } finally {
          AttachmentStorage.resetOverridesForTesting();
          await repository.close();
        }
      },
    );

    test(
      'retries backup and attachment-manifest write failures durably',
      () async {
        final originalStore = SharedPreferencesStorePlatform.instance;
        final store = _FailOnceMigrationPreferenceStore({
          'flutter.${ConversationMigrationService.backupKey}',
          'flutter.${ConversationMigrationService.attachmentManifestBackupKey}',
          'flutter.conversations.migration.attachment_manifest_source_hash',
        });
        SharedPreferencesStorePlatform.instance = store;
        final preferences = await SharedPreferences.getInstance();
        final raw = '[${_legacyConversation('backup-write-retry', ['m1'])}]';
        await preferences.setString('conversations', raw);
        final repository = MemoryConversationRepository();
        final migration = ConversationMigrationService(repository);

        try {
          await expectLater(migration.migrate(preferences), throwsStateError);
          expect(await repository.migrationSourceHash(), isNull);
          await expectLater(migration.migrate(preferences), throwsStateError);
          expect(await repository.migrationSourceHash(), isNull);
          await expectLater(migration.migrate(preferences), throwsStateError);
          expect(await repository.migrationSourceHash(), isNull);

          final result = await migration.migrate(preferences);
          expect(result.verified, isTrue);
          await preferences.reload();
          expect(
            preferences.getString(ConversationMigrationService.backupKey),
            raw,
          );
          expect(
            jsonDecode(
              preferences.getString(
                ConversationMigrationService.attachmentManifestBackupKey,
              )!,
            ),
            isEmpty,
          );
        } finally {
          await repository.close();
          SharedPreferencesStorePlatform.instance = originalStore;
        }
      },
    );

    test('verified same-source retry does not rewrite migration preferences', () async {
      final originalStore = SharedPreferencesStorePlatform.instance;
      final store = _FailOnceMigrationPreferenceStore({});
      SharedPreferencesStorePlatform.instance = store;
      final preferences = await SharedPreferences.getInstance();
      final raw = '[${_legacyConversation('verified-no-write', ['m1'])}]';
      await preferences.setString('conversations', raw);
      final repository = MemoryConversationRepository();
      final migration = ConversationMigrationService(repository);
      try {
        expect((await migration.migrate(preferences)).verified, isTrue);
        store.failingKeys.addAll({
          'flutter.conversations.migration.backup_refresh_pending',
          'flutter.${ConversationMigrationService.backupKey}',
          'flutter.${ConversationMigrationService.attachmentManifestBackupKey}',
          'flutter.conversations.migration.attachment_manifest_source_hash',
        });
        expect((await migration.migrate(preferences)).verified, isTrue);
        expect(store.failingKeys, hasLength(4));
      } finally {
        await repository.close();
        SharedPreferencesStorePlatform.instance = originalStore;
      }
    });

    test('repairs malformed manifests without blocking verified conversations', () async {
      final originalStore = SharedPreferencesStorePlatform.instance;
      final store = _FailOnceMigrationPreferenceStore({});
      SharedPreferencesStorePlatform.instance = store;
      final preferences = await SharedPreferences.getInstance();
      final raw =
          '[${_legacyConversation('malformed-manifest-recovery', ['m1'])}]';
      await preferences.setString('conversations', raw);
      final repository = MemoryConversationRepository();
      final migration = ConversationMigrationService(repository);
      try {
        expect((await migration.migrate(preferences)).verified, isTrue);
        final sourceHash = sha256.convert(utf8.encode(raw)).toString();
        await preferences.setString(
          '${ConversationMigrationService.attachmentManifestBackupKey}.history.$sourceHash',
          '[{"storagePath":"attachments/archived-draft.png"}]',
        );
        await preferences.setString(
          ConversationMigrationService.attachmentManifestBackupKey,
          '[{}]',
        );
        store.failingKeys.add(
          'flutter.${ConversationMigrationService.attachmentManifestBackupKey}',
        );
        await expectLater(migration.migrate(preferences), throwsStateError);
        expect((await migration.migrate(preferences)).verified, isTrue);
        expect(
          (jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List).any(
            (entry) =>
                (entry as Map)['storagePath'] ==
                'attachments/archived-draft.png',
          ),
          isTrue,
        );
        await preferences.setString(
          ConversationMigrationService.attachmentManifestBackupKey,
          '[{"storagePath":42}]',
        );
        expect((await migration.migrate(preferences)).verified, isTrue);
        expect(
          (jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List).any(
            (entry) =>
                (entry as Map)['storagePath'] ==
                'attachments/archived-draft.png',
          ),
          isTrue,
        );
        await preferences.setString(
          ConversationMigrationService.attachmentManifestBackupKey,
          '[',
        );
        expect((await migration.migrate(preferences)).verified, isTrue);
        expect(
          (jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List).any(
            (entry) =>
                (entry as Map)['storagePath'] ==
                'attachments/archived-draft.png',
          ),
          isTrue,
        );
        expect(await repository.countConversations(), 1);
      } finally {
        await repository.close();
        SharedPreferencesStorePlatform.instance = originalStore;
      }
    });

    test(
      'retries inline attachment storage failures without quarantining',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final valid = jsonDecode(
          _legacyConversation('inline-write-retry', ['m1']),
        ) as Map<String, dynamic>;
        valid['draftAttachments'] = [
          {
            'id': 'draft-1',
            'fileName': 'draft.txt',
            'base64Data': base64Encode([1, 2, 3]),
          },
        ];
        final sibling = jsonDecode(
          _legacyConversation('inline-write-sibling', ['m2']),
        ) as Map<String, dynamic>;
        final raw = jsonEncode([valid, sibling]);
        await preferences.setString('conversations', raw);
        final repository = MemoryConversationRepository();
        final migration = ConversationMigrationService(repository);
        AttachmentStorage.saveFileOverrideForTesting = (_, __) async =>
            throw const FormatException('simulated attachment write failure');
        AttachmentStorage.readFileOverrideForTesting = (_) async =>
            Uint8List.fromList([1, 2, 3]);
        try {
          await expectLater(
            migration.migrate(preferences),
            throwsFormatException,
          );
          expect(await repository.countConversations(), 0);
          expect(await repository.migrationSourceHash(), isNull);
          expect(preferences.getString('conversations'), raw);
          expect(
            preferences.getKeys().where(
              (key) => key.startsWith('conversations_corrupt_'),
            ),
            isEmpty,
          );

          AttachmentStorage.saveFileOverrideForTesting = (_, __) async =>
              'attachments/draft.txt';
          final result = await migration.migrate(preferences);
          expect(result.verified, isTrue);
          expect(await repository.countConversations(), 2);
        } finally {
          AttachmentStorage.resetOverridesForTesting();
          await repository.close();
        }
      },
    );

    test('replaces stale backup and manifest when source changes before checkpoint', () async {
      final originalStore = SharedPreferencesStorePlatform.instance;
      final store = _FailOnceMigrationPreferenceStore({});
      SharedPreferencesStorePlatform.instance = store;
      final preferences = await SharedPreferences.getInstance();
      final original = '[{"title":"bad old","messages":[]} ]';
      await preferences.setString('conversations', original);
      final repository = MemoryConversationRepository();
      final migration = ConversationMigrationService(repository);
      await expectLater(migration.migrate(preferences), throwsFormatException);
      expect(
        preferences.getString(ConversationMigrationService.backupKey),
        original,
      );

      final fixture = LegacyUpgradeFixtures.preferences('v0.5.6');
      final replacement = fixture['conversations']! as String;
      final decoded = jsonDecode(replacement) as List;
      final message =
          ((decoded.single as Map)['messages'] as List).single as Map;
      final attachment = (message['attachments'] as List).single as Map;
      final path = attachment['storagePath'] as String;
      await preferences.setString('conversations', replacement);
      store.failingKeys.add(
        'flutter.${ConversationMigrationService.attachmentManifestBackupKey}',
      );
      AttachmentStorage.readFileOverrideForTesting = (_) async =>
          Uint8List.fromList(LegacyUpgradeFixtures.attachmentBytes);
      try {
        await expectLater(migration.migrate(preferences), throwsStateError);
        expect(
          preferences.getString(
            'conversations.migration.backup_refresh_pending',
          ),
          'pending',
        );
        final sourceC =
            '[${_legacyConversation('intermediate-source-c', ['m1'])}]';
        await preferences.setString('conversations', sourceC);
        expect((await migration.migrate(preferences)).verified, isTrue);
        expect(
          jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List,
          isEmpty,
        );
        await preferences.setString('conversations', replacement);
        final result = await migration.migrate(preferences);
        expect(result.verified, isTrue);
        expect(
          preferences.getString(ConversationMigrationService.backupKey),
          replacement,
        );
        final manifest = jsonDecode(
          preferences.getString(
            ConversationMigrationService.attachmentManifestBackupKey,
          )!,
        ) as List;
        expect(
          manifest.any((entry) => (entry as Map)['storagePath'] == path),
          isTrue,
        );
        expect(
          preferences.getString(
            '${ConversationMigrationService.backupKey}.history.${sha256.convert(utf8.encode(original))}',
          ),
          original,
        );
      } finally {
        AttachmentStorage.resetOverridesForTesting();
        await repository.close();
        SharedPreferencesStorePlatform.instance = originalStore;
      }
    });

    test('repairs a pending backup refresh before honoring a verified old source', () async {
      final originalStore = SharedPreferencesStorePlatform.instance;
      final store = _FailOnceMigrationPreferenceStore({});
      SharedPreferencesStorePlatform.instance = store;
      final preferences = await SharedPreferences.getInstance();
      final sourceARecord = jsonDecode(
        _legacyConversation('verified-source-a', ['m1']),
      ) as Map<String, dynamic>;
      sourceARecord['draftAttachments'] = [
        {'id': 'inline-a', 'fileName': 'a.txt', 'base64Data': 'AQID'},
      ];
      final sourceA = jsonEncode([sourceARecord]);
      await preferences.setString('conversations', sourceA);
      final repository = MemoryConversationRepository();
      final migration = ConversationMigrationService(repository);
      AttachmentStorage.saveFileOverrideForTesting = (_, __) async =>
          'attachments/source-a.txt';
      AttachmentStorage.readFileOverrideForTesting = (_) async =>
          Uint8List.fromList([1, 2, 3]);
      try {
        expect((await migration.migrate(preferences)).verified, isTrue);
        await preferences.remove(
          'conversations.migration.attachment_manifest_source_hash',
        );
        store.failingKeys.add(
          'flutter.${ConversationMigrationService.attachmentManifestBackupKey}',
        );
        await expectLater(migration.migrate(preferences), throwsStateError);
        expect((await migration.migrate(preferences)).verified, isTrue);
        expect(
          (jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List).any(
            (entry) =>
                (entry as Map)['storagePath'] == 'attachments/source-a.txt',
          ),
          isTrue,
        );
        final sourceB =
            LegacyUpgradeFixtures.preferences('v0.5.6')['conversations']!
                as String;
        await preferences.setString('conversations', sourceB);
        store.failingKeys.add(
          'flutter.${ConversationMigrationService.attachmentManifestBackupKey}',
        );
        await expectLater(migration.migrate(preferences), throwsStateError);
        expect(
          preferences.getString(ConversationMigrationService.backupKey),
          sourceB,
        );

        await preferences.setString('conversations', sourceA);
        final result = await migration.migrate(preferences);
        expect(result.verified, isTrue);
        expect(
          preferences.getString(ConversationMigrationService.backupKey),
          sourceA,
        );
        expect(
          jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List,
          contains(
            predicate(
              (entry) =>
                  (entry as Map)['storagePath'] == 'attachments/source-a.txt',
            ),
          ),
        );
        expect(
          preferences.getString(
            'conversations.migration.backup_refresh_pending',
          ),
          isNull,
        );
        expect(await repository.countConversations(), 1);
        expect(
          (await repository.listSummaries()).single.id,
          'verified-source-a',
        );
        await preferences.remove(
          'conversations.migration.attachment_manifest_source_hash',
        );
        await preferences.remove(
          '${ConversationMigrationService.backupKey}.history.${sha256.convert(utf8.encode(sourceA))}',
        );
        store.failingKeys.add(
          'flutter.${ConversationMigrationService.backupKey}.history.${sha256.convert(utf8.encode(sourceA))}',
        );
        final manifestHistoryKey =
            '${ConversationMigrationService.attachmentManifestBackupKey}.history.${sha256.convert(utf8.encode(sourceA))}';
        await preferences.remove(manifestHistoryKey);
        await preferences.setString(
          ConversationMigrationService.attachmentManifestBackupKey,
          '[{"storagePath":"attachments/retained-legacy.png"}]',
        );
        await preferences.setString(
          'conversations',
          '[${_legacyConversation('failed-history-write', ['m2'])}]',
        );
        await expectLater(migration.migrate(preferences), throwsStateError);
        expect(
          preferences.getString(
            'conversations.migration.backup_refresh_pending',
          ),
          isNull,
        );
        await preferences.setString('conversations', sourceA);
        expect((await migration.migrate(preferences)).verified, isTrue);
        expect(
          (jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List).any(
            (entry) =>
                (entry as Map)['storagePath'] == 'attachments/source-a.txt',
          ),
          isTrue,
        );
        expect(
          (jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List).any(
            (entry) =>
                (entry as Map)['storagePath'] ==
                'attachments/retained-legacy.png',
          ),
          isTrue,
        );
        await preferences.remove(
          'conversations.migration.attachment_manifest_source_hash',
        );
        final badSourceB = '[{"title":"invalid source B","messages":[]}]';
        await preferences.setString('conversations', badSourceB);
        await expectLater(
          migration.migrate(preferences),
          throwsFormatException,
        );
        expect(
          preferences.getString(ConversationMigrationService.backupKey),
          badSourceB,
        );
        await preferences.setString('conversations', sourceA);
        expect((await migration.migrate(preferences)).verified, isTrue);
        expect(
          preferences.getString(ConversationMigrationService.backupKey),
          sourceA,
        );
        expect(
          (jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List).any(
            (entry) =>
                (entry as Map)['storagePath'] == 'attachments/source-a.txt',
          ),
          isTrue,
        );
        expect(
          (await repository.listSummaries()).single.id,
          'verified-source-a',
        );
      } finally {
        AttachmentStorage.resetOverridesForTesting();
        await repository.close();
        SharedPreferencesStorePlatform.instance = originalStore;
      }
    });

    test('source marker mismatch cannot reuse an active manifest on recovery', () async {
      final originalStore = SharedPreferencesStorePlatform.instance;
      final store = _FailOnceMigrationPreferenceStore({});
      SharedPreferencesStorePlatform.instance = store;
      final preferences = await SharedPreferences.getInstance();
      final sourceA = '[${_legacyConversation('archive-source-a', ['m1'])}]';
      await preferences.setString('conversations', sourceA);
      final repository = MemoryConversationRepository();
      final migration = ConversationMigrationService(repository);
      try {
        expect((await migration.migrate(preferences)).verified, isTrue);
        final sourceHashA = sha256.convert(utf8.encode(sourceA)).toString();
        final archiveKey =
            '${ConversationMigrationService.attachmentManifestBackupKey}.history.$sourceHashA';
        await preferences.setString(
          ConversationMigrationService.attachmentManifestBackupKey,
          '[{"storagePath":"attachments/a-only.png"}]',
        );
        await preferences.setString(
          archiveKey,
          '[{"storagePath":"attachments/a-only.png"}]',
        );

        await preferences.setString(
          'conversations',
          '[{"title":"invalid B","messages":[]}]',
        );
        await expectLater(
          migration.migrate(preferences),
          throwsFormatException,
        );
        await preferences.setString(
          ConversationMigrationService.attachmentManifestBackupKey,
          '[{"storagePath":"attachments/b-only.png"}]',
        );
        await preferences.remove(
          'conversations.migration.attachment_manifest_source_hash',
        );
        await preferences.setString('conversations', sourceA);
        store.failingKeys.add(
          'flutter.conversations.migration.pending_manifest_source_hash',
        );
        await expectLater(migration.migrate(preferences), throwsStateError);
        final sourceC = '[${_legacyConversation('archive-source-c', ['m1'])}]';
        await preferences.setString('conversations', sourceC);
        expect((await migration.migrate(preferences)).verified, isTrue);
        await preferences.setString('conversations', sourceA);
        expect((await migration.migrate(preferences)).verified, isTrue);
        final activeManifest = jsonDecode(
          preferences.getString(
            ConversationMigrationService.attachmentManifestBackupKey,
          )!,
        ) as List;
        expect(
          activeManifest.any(
            (entry) =>
                (entry as Map)['storagePath'] == 'attachments/a-only.png',
          ),
          isTrue,
        );
        expect(
          activeManifest.any(
            (entry) =>
                (entry as Map)['storagePath'] == 'attachments/b-only.png',
          ),
          isFalse,
        );
      } finally {
        await repository.close();
        SharedPreferencesStorePlatform.instance = originalStore;
      }
    });

    test('preserves an unmarked manifest when its history write fails', () async {
      final originalStore = SharedPreferencesStorePlatform.instance;
      final store = _FailOnceMigrationPreferenceStore({});
      SharedPreferencesStorePlatform.instance = store;
      final preferences = await SharedPreferences.getInstance();
      final source =
          '[${_legacyConversation('manifest-history-source', ['m1'])}]';
      await preferences.setString('conversations', source);
      final repository = MemoryConversationRepository();
      final migration = ConversationMigrationService(repository);
      try {
        expect((await migration.migrate(preferences)).verified, isTrue);
        final sourceHash = sha256.convert(utf8.encode(source)).toString();
        final archiveKey =
            '${ConversationMigrationService.attachmentManifestBackupKey}.history.$sourceHash';
        await preferences.setString(
          archiveKey,
          '[{"storagePath":"attachments/stale-history.png"}]',
        );
        await preferences.remove(
          'conversations.migration.attachment_manifest_source_hash',
        );
        await preferences.setString(
          ConversationMigrationService.attachmentManifestBackupKey,
          '[{"storagePath":"attachments/legacy-only.png"}]',
        );
        store.failingKeys.add('flutter.$archiveKey');
        await expectLater(migration.migrate(preferences), throwsStateError);
        expect(
          preferences.getString(
            'conversations.migration.backup_refresh_pending',
          ),
          isNull,
        );
        expect((await migration.migrate(preferences)).verified, isTrue);
        expect(
          (jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List).any(
            (entry) =>
                (entry as Map)['storagePath'] == 'attachments/legacy-only.png',
          ),
          isTrue,
        );
      } finally {
        await repository.close();
        SharedPreferencesStorePlatform.instance = originalStore;
      }
    });

    test(
      'invalid changed source cannot replace the retained backup during retry',
      () async {
        final preferences = await SharedPreferences.getInstance();
        final sourceA =
            '[${_legacyConversation('valid-retained-source', ['m1'])}]';
        await preferences.setString('conversations', sourceA);
        final repository = MemoryConversationRepository();
        final migration = ConversationMigrationService(repository);
        try {
          expect((await migration.migrate(preferences)).verified, isTrue);
          await preferences.setString(
            'conversations.migration.backup_refresh_pending',
            'pending',
          );
          await preferences.setString('conversations', '[');
          await expectLater(
            migration.migrate(preferences),
            throwsFormatException,
          );
          expect(
            preferences.getString(ConversationMigrationService.backupKey),
            sourceA,
          );
          await preferences.remove('conversations');
          expect((await migration.migrate(preferences)).verified, isTrue);
          expect(
            (await repository.listSummaries()).single.id,
            'valid-retained-source',
          );
        } finally {
          await repository.close();
        }
      },
    );

    test(
      'serializes concurrent migration before later source checks',
      () async {
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(
          'conversations',
          '[${_legacyConversation('concurrent-migration', ['m1'])}]',
        );
        final repository = MemoryConversationRepository();
        final firstBatchStarted = Completer<void>();
        final releaseFirstBatch = Completer<void>();
        final secondBatchStarted = Completer<void>();
        final releaseSecondBatch = Completer<void>();

        final firstMigration = ConversationMigrationService(
          repository,
          beforeBatchCommit: (_) async {
            firstBatchStarted.complete();
            await releaseFirstBatch.future;
          },
        ).migrate(preferences);
        await firstBatchStarted.future;
        final secondMigration = ConversationMigrationService(
          repository,
          beforeBatchCommit: (_) async {
            secondBatchStarted.complete();
            await releaseSecondBatch.future;
          },
        ).migrate(preferences);
        await Future<void>.delayed(const Duration(milliseconds: 10));

        releaseFirstBatch.complete();
        await firstMigration;
        await repository.importConversation(
          StroomConversation(
            id: 'concurrent-migration',
            title: 'Edited after migration',
            messages: [_message('m1', 0, 'edited after migration')],
          ),
        );
        if (secondBatchStarted.isCompleted) {
          releaseSecondBatch.complete();
        }
        await secondMigration;

        final stored = await repository.getConversation('concurrent-migration');
        final messages = await repository.getMessages('concurrent-migration');
        expect(stored!.title, 'Edited after migration');
        expect(
          messages.single.content.single.data['text'],
          'edited after migration',
        );
        await repository.close();
      },
    );

    test('marks an empty legacy source as repository authoritative', () async {
      final preferences = await SharedPreferences.getInstance();
      final repository = MemoryConversationRepository();
      await repository.initialize();

      final initial = await ConversationMigrationService(repository)
          .migrate(preferences);
      await repository.importConversation(
        StroomConversation(
          id: 'fresh-conversation',
          title: 'Fresh',
          messages: [_message('fresh-message', 0)],
        ),
      );
      final retry = await ConversationMigrationService(repository)
          .migrate(preferences);

      expect(initial.verified, isTrue);
      expect(await repository.migrationSourceHash(), '');
      expect(retry.conversationCount, 1);
      expect(retry.messageCount, 1);
      await repository.close();
    });

    test('preserves source order when resuming a legacy migration', () async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        'conversations',
        '[${_legacyConversation('z-first', ['z-message'])},'
            '${_legacyConversation('a-second', ['a-message'])}]',
      );
      final repository = MemoryConversationRepository();
      var interrupted = false;
      final migration = ConversationMigrationService(
        repository,
        batchSize: 1,
        beforeBatchCommit: (batchIndex) async {
          if (batchIndex == 1 && !interrupted) {
            interrupted = true;
            throw StateError('simulate migration interruption');
          }
        },
      );

      await expectLater(migration.migrate(preferences), throwsStateError);
      migration.beforeBatchCommit = null;
      final result = await migration.migrate(preferences);

      expect(result.verified, isTrue);
      expect((await repository.listSummaries()).map((summary) => summary.id), [
        'z-first',
        'a-second',
      ]);
      await repository.close();
    });

    test(
      'writes the migration source marker before importing the first batch',
      () async {
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(
          'conversations',
          '[${_legacyConversation('marked', ['message'])}]',
        );
        final repository = _MarkerCheckingMemoryRepository();
        await repository.initialize();

        await ConversationMigrationService(repository).migrate(preferences);

        expect(repository.markerPresentBeforeImport, isTrue);
        await repository.close();
      },
    );

    test(
      'does not reimport after the final preferences checkpoint fails',
      () async {
        final originalStore = SharedPreferencesStorePlatform.instance;
        SharedPreferencesStorePlatform.instance =
            _RejectVerifiedMigrationCheckpointStore();
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(
          'conversations',
          '[${_legacyConversation('checkpoint-failure', ['m1'])}]',
        );
        final repository = MemoryConversationRepository();
        await repository.initialize();

        try {
          final migration = ConversationMigrationService(repository);
          final initial = await migration.migrate(preferences);
          expect(initial.verified, isTrue);
          await preferences.reload();
          expect(
            jsonDecode(
              preferences.getString(ConversationMigrationService.stateKey)!,
            )['verified'],
            isFalse,
          );

          await repository.importConversation(
            StroomConversation(
              id: 'checkpoint-failure',
              title: 'Edited after migration',
              messages: [_message('m1', 0)],
            ),
          );
          final retry = await migration.migrate(preferences);

          expect(retry.verified, isTrue);
          expect(retry.conversationCount, 1);
          expect(
            (await repository.getConversation('checkpoint-failure'))?.title,
            'Edited after migration',
          );
        } finally {
          await repository.close();
          SharedPreferencesStorePlatform.instance = originalStore;
        }
      },
    );

    test(
      'backs up source, resumes an interrupted batch, then verifies import',
      () async {
        final preferences = await SharedPreferences.getInstance();
        final raw =
            '[${_legacyConversation('c1', ['m1', 'm2'])},'
            '${_legacyConversation('c2', ['m3'])}]';
        await preferences.setString('conversations', raw);
        final repository = MemoryConversationRepository();
        await repository.initialize();
        var failed = false;
        final migration = ConversationMigrationService(
          repository,
          batchSize: 1,
          beforeBatchCommit: (batchIndex) async {
            if (batchIndex == 1 && !failed) {
              failed = true;
              throw StateError('simulated interruption');
            }
          },
        );

        await expectLater(migration.migrate(preferences), throwsStateError);
        expect(preferences.getString('conversations'), raw);
        expect(preferences.getString('conversations.migration.backup'), raw);
        expect(await repository.countConversations(), 1);

        migration.beforeBatchCommit = null;
        final result = await migration.migrate(preferences);

        expect(result.verified, isTrue);
        expect(result.conversationCount, 2);
        expect(result.messageCount, 3);
        expect(preferences.getString('conversations'), raw);
        expect(await repository.countConversations(), 2);
        expect((await repository.getMessages('c1')).map((m) => m.id), [
          'm1',
          'm2',
        ]);
        expect(
          (await repository.listSummaries()).map((summary) => summary.id),
          ['c1', 'c2'],
        );

        final retry = await migration.migrate(preferences);
        expect(retry.verified, isTrue);
        expect(await repository.countConversations(), 2);

        await repository.importConversation(
          StroomConversation(
            id: 'created-after-migration',
            title: 'New repository conversation',
            messages: [_message('new-message', 0)],
          ),
        );
        final afterRepositoryWrite = await migration.migrate(preferences);
        expect(afterRepositoryWrite.verified, isTrue);
        expect(await repository.countConversations(), 3);
        expect(
          (await repository.getConversation('created-after-migration'))?.title,
          'New repository conversation',
        );

        final resetRepository = MemoryConversationRepository();
        final recovered = await ConversationMigrationService(resetRepository)
            .migrate(preferences);
        expect(recovered.verified, isTrue);
        expect(await resetRepository.countConversations(), 2);
        expect(
          (await resetRepository.getMessages('c1'))
              .map((message) => message.id),
          ['m1', 'm2'],
        );
        await resetRepository.close();
        await repository.close();
      },
    );

    test(
      'recovers from the retained backup when the live source disappears',
      () async {
        final preferences = await SharedPreferences.getInstance();
        final raw =
            '[${_legacyConversation('c1', ['m1'])},'
            '${_legacyConversation('c2', ['m2'])}]';
        await preferences.setString('conversations', raw);
        final repository = MemoryConversationRepository();
        await repository.initialize();
        final migration = ConversationMigrationService(
          repository,
          batchSize: 1,
          beforeBatchCommit: (batchIndex) async {
            if (batchIndex == 1) throw StateError('simulated interruption');
          },
        );

        await expectLater(migration.migrate(preferences), throwsStateError);
        await preferences.remove('conversations');
        migration.beforeBatchCommit = null;

        final result = await migration.migrate(preferences);

        expect(result.verified, isTrue);
        expect(result.conversationCount, 2);
        expect(await repository.countConversations(), 2);
        expect((await repository.getMessages('c2')).single.id, 'm2');
        await repository.close();
      },
    );

    test(
      'restarts an incomplete migration when repository rows were reset',
      () async {
        final preferences = await SharedPreferences.getInstance();
        final raw =
            '[${_legacyConversation('c1', ['m1'])},'
            '${_legacyConversation('c2', ['m2'])}]';
        await preferences.setString('conversations', raw);
        final interruptedRepository = MemoryConversationRepository();
        await interruptedRepository.initialize();
        await expectLater(
          ConversationMigrationService(
            interruptedRepository,
            batchSize: 1,
            beforeBatchCommit: (batchIndex) async {
              if (batchIndex == 1) throw StateError('simulated interruption');
            },
          ).migrate(preferences),
          throwsStateError,
        );

        final resetRepository = MemoryConversationRepository();
        await resetRepository.initialize();
        final result = await ConversationMigrationService(
          resetRepository,
          batchSize: 1,
        ).migrate(preferences);

        expect(result.verified, isTrue);
        expect(result.conversationCount, 2);
        expect((await resetRepository.getMessages('c1')).single.id, 'm1');
        expect((await resetRepository.getMessages('c2')).single.id, 'm2');
        await interruptedRepository.close();
        await resetRepository.close();
      },
    );

    test('reconciles stale rows when the legacy source changes', () async {
      final preferences = await SharedPreferences.getInstance();
      final originalConversation =
          Map<String, dynamic>.from(
              jsonDecode(_legacyConversation('stale', ['old'])) as Map,
            )
            ..['draftAttachments'] = [
              {'storagePath': 'https://media.example/original.png'},
            ];
      final originalSource = jsonEncode([
        originalConversation,
        jsonDecode(_legacyConversation('interrupted', ['pending'])),
      ]);
      await preferences.setString('conversations', originalSource);
      final repository = MemoryConversationRepository();
      await repository.initialize();
      final interruptedMigration = ConversationMigrationService(
        repository,
        batchSize: 1,
        beforeBatchCommit: (batchIndex) async {
          if (batchIndex == 1) throw StateError('simulated interruption');
        },
      );
      await expectLater(
        interruptedMigration.migrate(preferences),
        throwsStateError,
      );
      expect(await repository.countConversations(), 1);

      final replacementConversation =
          Map<String, dynamic>.from(
              jsonDecode(_legacyConversation('replacement', ['new'])) as Map,
            )
            ..['draftAttachments'] = [
              {'storagePath': 'https://media.example/replacement.png'},
            ];
      final replacementSource = jsonEncode([replacementConversation]);
      await preferences.setString('conversations', replacementSource);
      final result = await ConversationMigrationService(repository)
          .migrate(preferences);

      expect(result.verified, isTrue);
      expect(await repository.countConversations(), 1);
      expect((await repository.listSummaries()).map((summary) => summary.id), [
        'replacement',
      ]);
      expect((await repository.getMessages('replacement')).single.id, 'new');
      expect(
        preferences.getString(ConversationMigrationService.backupKey),
        replacementSource,
      );
      final attachmentManifest = jsonDecode(
        preferences.getString(
          ConversationMigrationService.attachmentManifestBackupKey,
        )!,
      ) as List;
      expect(attachmentManifest, hasLength(1));
      expect(
        attachmentManifest.single['storagePath'],
        'https://media.example/replacement.png',
      );
      await repository.close();
    });

    test('reuses an external-reference manifest entry for an inline draft on retry', () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final source = jsonEncode([
        {
          'id': 'reference-inline-draft',
          'title': 'Inline draft',
          'draftAttachments': [
            {
              'id': 'reference-inline-attachment',
              'fileName': 'draft.png',
              'mimeType': 'image/png',
              'fileType': 'image',
              'reference': 'https://cdn.example/inline-original.png',
              'base64Data': 'AQID',
            },
          ],
        },
      ]);
      await preferences.setString('conversations', source);
      AttachmentStorage.saveFileOverrideForTesting = (_, __) async =>
          'attachments/inline-materialized.png';
      AttachmentStorage.readFileOverrideForTesting = (_) async =>
          Uint8List.fromList([1, 2, 3]);
      final repository = MemoryConversationRepository();
      final migration = ConversationMigrationService(repository);
      try {
        expect((await migration.migrate(preferences)).verified, isTrue);
        var manifest = jsonDecode(
          preferences.getString(
            ConversationMigrationService.attachmentManifestBackupKey,
          )!,
        ) as List;
        expect(manifest, hasLength(1));
        expect(
          (manifest.single as Map)['storagePath'],
          'attachments/inline-materialized.png',
        );
        await preferences.remove(
          ConversationMigrationService.attachmentManifestBackupKey,
        );
        expect((await migration.migrate(preferences)).verified, isTrue);
        manifest = jsonDecode(
          preferences.getString(
            ConversationMigrationService.attachmentManifestBackupKey,
          )!,
        ) as List;
        expect(manifest, hasLength(1));
        expect(
          (manifest.single as Map)['storagePath'],
          'attachments/inline-materialized.png',
        );
      } finally {
        AttachmentStorage.resetOverridesForTesting();
        await repository.close();
      }
    });

    test(
      'replaces an ID-less external-reference draft manifest entry',
      () async {
        SharedPreferences.setMockInitialValues({});
        final preferences = await SharedPreferences.getInstance();
        final source = jsonEncode([
          {
            'id': 'idless-reference-inline-draft',
            'title': 'Inline draft without ID',
            'draftAttachments': [
              {
                'fileName': 'draft.png',
                'mimeType': 'image/png',
                'fileType': 'image',
                'reference': 'https://cdn.example/idless-original.png',
                'base64Data': 'AQID',
              },
            ],
          },
        ]);
        await preferences.setString('conversations', source);
        AttachmentStorage.saveFileOverrideForTesting = (_, __) async =>
            'attachments/idless-materialized.png';
        AttachmentStorage.readFileOverrideForTesting = (_) async =>
            Uint8List.fromList([1, 2, 3]);
        final repository = MemoryConversationRepository();
        final migration = ConversationMigrationService(repository);
        try {
          expect((await migration.migrate(preferences)).verified, isTrue);
          var manifest = jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List;
          expect(manifest, hasLength(1));
          expect(
            (manifest.single as Map)['storagePath'],
            'attachments/idless-materialized.png',
          );

          await preferences.remove(
            ConversationMigrationService.attachmentManifestBackupKey,
          );
          expect((await migration.migrate(preferences)).verified, isTrue);
          manifest = jsonDecode(
            preferences.getString(
              ConversationMigrationService.attachmentManifestBackupKey,
            )!,
          ) as List;
          expect(manifest, hasLength(1));
          expect(
            (manifest.single as Map)['storagePath'],
            'attachments/idless-materialized.png',
          );
        } finally {
          AttachmentStorage.resetOverridesForTesting();
          await repository.close();
        }
      },
    );

    test(
      'externalizes inline draft payloads before repository storage',
      () async {
        final previousPathProvider = PathProviderPlatform.instance;
        final directory = Directory.systemTemp.createTempSync(
          'draft_migration_',
        );
        PathProviderPlatform.instance = _TestPathProvider(directory.path);
        addTearDown(() {
          PathProviderPlatform.instance = previousPathProvider;
          directory.deleteSync(recursive: true);
        });
        final preferences = await SharedPreferences.getInstance();
        final bytes = Uint8List.fromList([1, 2, 3, 4]);
        final thumbnailPath = await AttachmentStorage.saveFile(
          'draft-preview.png',
          bytes,
        );
        final raw = jsonEncode([
          {
            'id': 'draft-conversation',
            'title': 'Draft',
            'draftAttachments': [
              {
                'id': 'draft-attachment',
                'fileName': 'draft.png',
                'mimeType': 'image/png',
                'fileType': 'image',
                'hash': '',
                'storagePath': '',
                'thumbnailPath': thumbnailPath,
                'fileSize': bytes.length,
                'base64Data': base64Encode(bytes),
              },
            ],
          },
        ]);
        await preferences.setString('conversations', raw);
        final repository = MemoryConversationRepository();
        await repository.initialize();
        final migration = ConversationMigrationService(repository);
        final result = await migration.migrate(preferences);

        expect(result.verified, isTrue);
        final stored = await repository.getConversation('draft-conversation');
        final legacy = stored!.extensions['stroom.legacyConversation'] as Map;
        final attachment = (legacy['draftAttachments'] as List).single as Map;
        expect(attachment['base64Data'], isNull);
        expect(attachment['storagePath'], isNotEmpty);
        expect(
          await AttachmentStorage.readFile(attachment['storagePath'] as String),
          bytes,
        );
        final manifest = jsonDecode(
          preferences.getString(
            ConversationMigrationService.attachmentManifestBackupKey,
          )!,
        ) as List;
        expect(
          manifest.cast<Map>().any(
            (attachment) =>
                attachment['storagePath'] ==
                    (legacy['draftAttachments'] as List)
                        .single['storagePath'] &&
                attachment['thumbnailPath'] == thumbnailPath &&
                !attachment.containsKey('base64Data'),
          ),
          isTrue,
        );
        await preferences.remove(
          ConversationMigrationService.attachmentManifestBackupKey,
        );
        expect((await migration.migrate(preferences)).verified, isTrue);
        final recoveredManifest = jsonDecode(
          preferences.getString(
            ConversationMigrationService.attachmentManifestBackupKey,
          )!,
        ) as List;
        expect(
          recoveredManifest.cast<Map>().any(
            (entry) => entry['storagePath'] == attachment['storagePath'],
          ),
          isTrue,
        );
        await repository.close();
      },
    );

    test(
      'uses distinct storage paths for matching drafts across conversations',
      () async {
        final previousPathProvider = PathProviderPlatform.instance;
        final directory = Directory.systemTemp.createTempSync(
          'draft_migration_shared_bytes_',
        );
        PathProviderPlatform.instance = _TestPathProvider(directory.path);
        addTearDown(() {
          PathProviderPlatform.instance = previousPathProvider;
          directory.deleteSync(recursive: true);
        });
        final preferences = await SharedPreferences.getInstance();
        final bytes = Uint8List.fromList([9, 8, 7, 6]);
        final attachment = (String id) => {
          'id': id,
          'fileName': 'draft.png',
          'mimeType': 'image/png',
          'fileType': 'image',
          'storagePath': '',
          'fileSize': bytes.length,
          'base64Data': base64Encode(bytes),
        };
        await preferences.setString(
          'conversations',
          jsonEncode([
            {
              'id': 'draft-owner-one',
              'title': 'First owner',
              'draftAttachments': [attachment('same-attachment')],
            },
            {
              'id': 'draft-owner-two',
              'title': 'Second owner',
              'draftAttachments': [attachment('same-attachment')],
            },
          ]),
        );
        final repository = MemoryConversationRepository();
        await repository.initialize();

        try {
          final result = await ConversationMigrationService(repository)
              .migrate(preferences);
          final first = await repository.getConversation('draft-owner-one');
          final second = await repository.getConversation('draft-owner-two');
          final firstLegacy =
              first!.extensions['stroom.legacyConversation'] as Map;
          final secondLegacy =
              second!.extensions['stroom.legacyConversation'] as Map;
          final firstAttachment =
              (firstLegacy['draftAttachments'] as List).single as Map;
          final secondAttachment =
              (secondLegacy['draftAttachments'] as List).single as Map;
          final firstPath = firstAttachment['storagePath'] as String;
          final secondPath = secondAttachment['storagePath'] as String;

          expect(result.verified, isTrue);
          expect(firstPath, isNot(secondPath));
          expect(await AttachmentStorage.readFile(firstPath), bytes);
          expect(await AttachmentStorage.readFile(secondPath), bytes);
        } finally {
          await repository.close();
        }
      },
    );

    test('migrates a draft with only a valid local thumbnail path', () async {
      final previousPathProvider = PathProviderPlatform.instance;
      final directory = Directory.systemTemp.createTempSync(
        'draft_thumbnail_only_migration_',
      );
      PathProviderPlatform.instance = _TestPathProvider(directory.path);
      addTearDown(() {
        PathProviderPlatform.instance = previousPathProvider;
        directory.deleteSync(recursive: true);
      });
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final bytes = Uint8List.fromList([9, 8, 7, 6]);
      final thumbnailPath = await AttachmentStorage.saveFile(
        'draft-preview.png',
        bytes,
      );
      await preferences.setString(
        'conversations',
        jsonEncode([
          {
            'id': 'thumbnail-only-conversation',
            'title': 'Thumbnail only',
            'draftAttachments': [
              {
                'id': 'thumbnail-only-draft',
                'fileName': 'draft.png',
                'mimeType': 'image/png',
                'fileType': 'image',
                'storagePath': '',
                'thumbnailPath': thumbnailPath,
                'thumbnailSize': bytes.length,
              },
            ],
          },
        ]),
      );
      final repository = MemoryConversationRepository();
      await repository.initialize();

      final result = await ConversationMigrationService(repository)
          .migrate(preferences);

      expect(result.verified, isTrue);
      final stored = await repository.getConversation(
        'thumbnail-only-conversation',
      );
      final legacy = stored!.extensions['stroom.legacyConversation'] as Map;
      final attachment = (legacy['draftAttachments'] as List).single as Map;
      expect(attachment['storagePath'], '');
      expect(attachment['thumbnailPath'], thumbnailPath);
      expect(await AttachmentStorage.readFile(thumbnailPath), bytes);
      await repository.close();
    });

    test(
      'reuses an externalized draft attachment after an interrupted migration',
      () async {
        final previousPathProvider = PathProviderPlatform.instance;
        final directory = Directory.systemTemp.createTempSync(
          'draft_migration_retry_',
        );
        PathProviderPlatform.instance = _TestPathProvider(directory.path);
        addTearDown(() {
          PathProviderPlatform.instance = previousPathProvider;
          directory.deleteSync(recursive: true);
        });
        final preferences = await SharedPreferences.getInstance();
        final bytes = Uint8List.fromList([5, 6, 7, 8]);
        final raw = jsonEncode([
          {
            'id': 'draft-retry-conversation',
            'title': 'Draft retry',
            'draftAttachments': [
              {
                'id': 'draft-retry-attachment',
                'fileName': 'draft.png',
                'mimeType': 'image/png',
                'fileType': 'image',
                'storagePath': '',
                'fileSize': bytes.length,
                'base64Data': base64Encode(bytes),
              },
            ],
          },
        ]);
        await preferences.setString('conversations', raw);
        final repository = MemoryConversationRepository();
        await repository.initialize();
        final migration = ConversationMigrationService(
          repository,
          beforeBatchCommit: (batchIndex) async {
            if (batchIndex == 0) throw StateError('simulated interruption');
          },
        );

        await expectLater(migration.migrate(preferences), throwsStateError);
        final firstManifest = jsonDecode(
          preferences.getString(
            ConversationMigrationService.attachmentManifestBackupKey,
          )!,
        ) as List;
        expect(firstManifest, hasLength(1));
        final firstPath = firstManifest.single['storagePath'] as String;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        migration.beforeBatchCommit = null;

        final result = await migration.migrate(preferences);
        final finalManifest = jsonDecode(
          preferences.getString(
            ConversationMigrationService.attachmentManifestBackupKey,
          )!,
        ) as List;

        expect(result.verified, isTrue);
        expect(finalManifest, hasLength(1));
        expect(finalManifest.single['storagePath'], firstPath);
        await repository.close();
      },
    );

    test('replaces a stale draft path with its valid inline payload', () async {
      final previousPathProvider = PathProviderPlatform.instance;
      final directory = Directory.systemTemp.createTempSync(
        'draft_migration_stale_',
      );
      PathProviderPlatform.instance = _TestPathProvider(directory.path);
      addTearDown(() {
        PathProviderPlatform.instance = previousPathProvider;
        directory.deleteSync(recursive: true);
      });
      final preferences = await SharedPreferences.getInstance();
      final staleBytes = Uint8List.fromList([1, 2, 3]);
      final expectedBytes = Uint8List.fromList([9, 8, 7]);
      final stalePath = await AttachmentStorage.saveFile(
        'draft.png',
        staleBytes,
      );
      await preferences.setString(
        'conversations',
        jsonEncode([
          {
            'id': 'stale-draft-conversation',
            'title': 'Stale draft',
            'draftAttachments': [
              {
                'id': 'stale-draft-attachment',
                'fileName': 'draft.png',
                'mimeType': 'image/png',
                'fileType': 'image',
                'hash': '',
                'storagePath': stalePath,
                'base64Data': base64Encode(expectedBytes),
              },
            ],
          },
        ]),
      );
      final repository = MemoryConversationRepository();
      await repository.initialize();

      final result = await ConversationMigrationService(repository)
          .migrate(preferences);

      final stored = await repository.getConversation(
        'stale-draft-conversation',
      );
      final legacy = stored!.extensions['stroom.legacyConversation'] as Map;
      final attachment = (legacy['draftAttachments'] as List).single as Map;
      final migratedPath = attachment['storagePath'] as String;
      expect(result.verified, isTrue);
      expect(migratedPath, isNot(stalePath));
      expect(await AttachmentStorage.readFile(migratedPath), expectedBytes);
      await repository.close();
    });
  });

  test(
    'chat notifier loads the latest page and older pages on demand',
    () async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'paged-conversation',
      });
      final repository = MemoryConversationRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'paged-conversation',
          title: 'Paged',
          messages: [
            for (var index = 0; index < 45; index++) _message('p$index', index),
          ],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });

      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;

      final active = container.read(conversationsProvider).single;
      expect(active.messages.map((message) => message.id).toList(), [
        for (var index = 25; index < 45; index++) 'p$index',
      ]);
      final fullContext = await notifier.loadFullMessagesForContext(
        'paged-conversation',
      );
      expect(fullContext.map((message) => message.id).toList(), [
        for (var index = 0; index < 45; index++) 'p$index',
      ]);
      expect(
        container.read(conversationsProvider).single.messages,
        hasLength(20),
      );
      await notifier.updateMessages(
        'paged-conversation',
        List<ChatMessage>.from(active.messages),
      );
      expect(
        await repository.countMessages(conversationId: 'paged-conversation'),
        45,
      );
      expect(
        notifier.hasEarlierRepositoryMessages('paged-conversation'),
        isTrue,
      );

      final middlePage = await notifier.loadEarlierRepositoryMessages(
        'paged-conversation',
      );
      expect(middlePage.first.id, 'p5');
      expect(middlePage.last.id, 'p24');
      notifier.commitLoadedRepositoryMessages('paged-conversation', middlePage);
      expect(
        notifier.hasEarlierRepositoryMessages('paged-conversation'),
        isTrue,
      );

      final firstPage = await notifier.loadEarlierRepositoryMessages(
        'paged-conversation',
      );
      expect(firstPage.map((message) => message.id).toList(), [
        for (var index = 0; index < 5; index++) 'p$index',
      ]);
      notifier.commitLoadedRepositoryMessages('paged-conversation', firstPage);
      expect(
        notifier.hasEarlierRepositoryMessages('paged-conversation'),
        isFalse,
      );

      final latestPage = await notifier.reloadLatestMessagePage(
        'paged-conversation',
      );
      expect(latestPage.map((message) => message.id).toList(), [
        for (var index = 25; index < 45; index++) 'p$index',
      ]);
      expect(
        container.read(conversationsProvider).single.messages,
        hasLength(20),
      );

      expect(
        await notifier.loadMessagesAroundMessage('paged-conversation', 'p32'),
        isTrue,
      );
      expect(
        container
            .read(conversationsProvider)
            .single
            .messages
            .map((message) => message.id),
        [for (var index = 20; index < 40; index++) 'p$index'],
      );
      expect(
        notifier.hasEarlierRepositoryMessages('paged-conversation'),
        isTrue,
      );
      expect(notifier.hasLaterRepositoryMessages('paged-conversation'), isTrue);
      final newerPage = await notifier.loadLaterRepositoryMessages(
        'paged-conversation',
      );
      expect(newerPage.map((message) => message.id).toList(), [
        for (var index = 40; index < 45; index++) 'p$index',
      ]);
      notifier.commitLoadedLaterRepositoryMessages(
        'paged-conversation',
        newerPage,
      );
      expect(
        notifier.hasLaterRepositoryMessages('paged-conversation'),
        isFalse,
      );
      expect(
        container
            .read(conversationsProvider)
            .single
            .messages
            .map((message) => message.id),
        [for (var index = 20; index < 45; index++) 'p$index'],
      );
    },
  );

  test('message edits retain finish reason and usage metadata', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'message-metadata-retention',
      'conversations': jsonEncode([
        {
          'id': 'message-metadata-retention',
          'title': 'Metadata',
          'messages': [
            {
              'id': 'metadata-message',
              'role': 'assistant',
              'content': 'before',
              'createdAt': '2025-01-01T00:00:00.000Z',
              'finishReason': 'stop',
              'usage': {'output_tokens': 4},
            },
          ],
        },
      ]),
    });
    final repository = _RecordingMessageChangesMemoryRepository();
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });
    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    final current = notifier.state.single.messages.single;

    await notifier.updateMessages('message-metadata-retention', [
      current.copyWith(content: 'after'),
    ]);

    final upsert = repository.changesByWrite.last.single.upsertMessages.single;
    expect(upsert.finishReason, 'stop');
    expect(upsert.usage, {'output_tokens': 4});

    final stored = await repository.getMessages(
      'message-metadata-retention',
      limit: 1,
    );
    final legacy = ConversationRecordAdapter.messageToLegacyMap(stored.single);
    expect(legacy['finishReason'], 'stop');
    expect(legacy['usage'], {'output_tokens': 4});
  });

  test(
    'stale repository page read cannot replace a newer page reload',
    () async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'stale-page-load',
      });
      final repository = _CapturedDelayedMessageReadMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'stale-page-load',
          title: 'Stale page load',
          messages: [
            for (var index = 0; index < 45; index++) _message('s$index', index),
          ],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });

      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      repository.delayNextMessageRead = true;
      final staleReload = notifier.reloadLatestMessagePage('stale-page-load');
      await repository.messageReadStarted.future;

      final completeHistory = await notifier.loadFullMessagesForContext(
        'stale-page-load',
      );
      await repository.replaceMessages(
        'stale-page-load',
        _repositoryMessages(completeHistory.take(10).toList()),
      );
      await notifier.reloadLatestMessagePage('stale-page-load');
      repository.releaseMessageRead.complete();
      await staleReload;

      expect(
        container
            .read(conversationsProvider)
            .single
            .messages
            .map((message) => message.id)
            .toList(),
        [for (var index = 0; index < 10; index++) 's$index'],
      );
      expect(
        await repository.countMessages(conversationId: 'stale-page-load'),
        10,
      );
    },
  );

  test('stale search page cannot replace a newer latest page', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'stale-search-page',
    });
    final repository = _CapturedDelayedMessageReadMemoryRepository();
    await repository.initialize();
    await repository.importConversation(
      StroomConversation(
        id: 'stale-search-page',
        title: 'Stale search page',
        messages: [
          for (var index = 0; index < 45; index++) _message('q$index', index),
        ],
      ),
    );
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });

    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    repository.delayNextMessageRead = true;
    final staleSearchPage = notifier.loadMessagesAroundMessage(
      'stale-search-page',
      'q0',
    );
    await repository.messageReadStarted.future;

    await notifier.reloadLatestMessagePage('stale-search-page');
    repository.releaseMessageRead.complete();

    expect(await staleSearchPage, isFalse);
    expect(
      container
          .read(conversationsProvider)
          .single
          .messages
          .map((message) => message.id)
          .toList(),
      [for (var index = 25; index < 45; index++) 'q$index'],
    );
  });

  test('new messages after an older page use the repository sequence high-water mark', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'older-page-sequence',
    });
    final repository = MemoryConversationRepository();
    await repository.initialize();
    await repository.importConversation(
      StroomConversation(
        id: 'older-page-sequence',
        title: 'Older page sequence',
        messages: [
          for (var index = 0; index < 45; index++) _message('h$index', index),
        ],
      ),
    );
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });

    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    expect(
      await notifier.loadMessagesAroundMessage('older-page-sequence', 'h0'),
      isTrue,
    );
    final olderPage = List<ChatMessage>.from(
      container.read(conversationsProvider).single.messages,
    );
    olderPage.add(
      ChatMessage(
        id: 'hzz-new',
        role: 'user',
        content: 'new message',
        createdAt: DateTime(2026),
      ),
    );
    await notifier.updateMessages('older-page-sequence', olderPage);

    final persisted = await repository.getMessages('older-page-sequence');
    expect(persisted.last.id, 'hzz-new');
  });

  test(
    'full-history context reads do not erase unloaded repository rows',
    () async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'complete-snapshot',
      });
      final repository = MemoryConversationRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'complete-snapshot',
          title: 'Complete snapshot',
          messages: [
            for (var index = 0; index < 45; index++) _message('c$index', index),
          ],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });

      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      final fullHistory = await notifier.loadFullMessagesForContext(
        'complete-snapshot',
      );
      await notifier.updateMessages(
        'complete-snapshot',
        fullHistory.take(10).toList(),
      );

      final persisted = await repository.getMessages('complete-snapshot');
      expect(persisted.map((message) => message.id), [
        for (var index = 0; index < 25; index++) 'c$index',
      ]);
    },
  );

  test('paged edits persist after a full history context read', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'complete-snapshot-edits',
    });
    final repository = MemoryConversationRepository();
    await repository.initialize();
    await repository.importConversation(
      StroomConversation(
        id: 'complete-snapshot-edits',
        title: 'Complete snapshot edits',
        messages: [
          for (var index = 0; index < 45; index++) _message('e$index', index),
        ],
      ),
    );
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });

    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    final loadedHistory = await notifier.loadFullMessagesForContext(
      'complete-snapshot-edits',
    );
    expect(loadedHistory, hasLength(45));
    final editedHistory = [
      for (var index = 0; index < 45; index++)
        ChatMessage(
          id: 'e$index',
          role: 'user',
          content: index == 44 ? 'edited' : 'text',
          createdAt: DateTime.utc(2025, 1, 1, 0, index),
        ),
    ];
    await notifier.updateMessages('complete-snapshot-edits', editedHistory);

    final persisted = await repository.getMessages('complete-snapshot-edits');
    expect(persisted.last.content.single.data['text'], 'edited');
    expect(persisted.first.content.single.data['text'], 'text');
  });

  test('failed paged updates do not delete unloaded repository rows', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'failed-complete-snapshot',
    });
    final repository = _FailingOrderMemoryRepository();
    await repository.initialize();
    await repository.importConversation(
      StroomConversation(
        id: 'failed-complete-snapshot',
        title: 'Failed complete snapshot',
        messages: [
          for (var index = 0; index < 45; index++) _message('f$index', index),
        ],
      ),
    );
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });

    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    final fullHistory = await notifier.loadFullMessagesForContext(
      'failed-complete-snapshot',
    );
    repository.failOrderWrites = true;
    await notifier.updateMessages(
      'failed-complete-snapshot',
      fullHistory.take(10).toList(),
    );
    repository.failOrderWrites = false;

    await notifier.reloadLatestMessagePage('failed-complete-snapshot');
    await notifier.loadFullMessagesForContext('failed-complete-snapshot');
    final pagedMessages = container.read(conversationsProvider).single.messages;
    await notifier.updateMessages('failed-complete-snapshot', pagedMessages);

    expect(
      await repository.countMessages(
        conversationId: 'failed-complete-snapshot',
      ),
      45,
    );
  });

  test(
    'retrying a failed paged update preserves unloaded repository rows',
    () async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'failed-complete-retry',
      });
      final repository = _FailingOrderMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'failed-complete-retry',
          title: 'Retry complete snapshot',
          messages: [
            for (var index = 0; index < 45; index++) _message('r$index', index),
          ],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });

      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      final fullHistory = await notifier.loadFullMessagesForContext(
        'failed-complete-retry',
      );
      repository.failOrderWrites = true;
      await notifier.updateMessages(
        'failed-complete-retry',
        fullHistory.take(10).toList(),
      );
      repository.failOrderWrites = false;
      final retryState = container.read(conversationsProvider).single.messages;
      await notifier.updateMessages('failed-complete-retry', retryState);

      expect(
        await repository.countMessages(conversationId: 'failed-complete-retry'),
        25,
      );
    },
  );

  test('queued page updates retain messages outside the loaded page', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'queued-complete-snapshot',
    });
    final repository = _DelayedSnapshotMemoryRepository();
    await repository.initialize();
    await repository.importConversation(
      StroomConversation(
        id: 'queued-complete-snapshot',
        title: 'Queued snapshot',
        messages: [
          for (var index = 0; index < 45; index++) _message('q$index', index),
        ],
      ),
    );
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });

    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    final fullHistory = await notifier.loadFullMessagesForContext(
      'queued-complete-snapshot',
    );
    repository.delayNextSnapshot = true;
    final firstWrite = notifier.updateMessages(
      'queued-complete-snapshot',
      fullHistory,
    );
    await repository.snapshotStarted.future;
    final secondWrite = notifier.updateMessages(
      'queued-complete-snapshot',
      fullHistory.take(10).toList(),
    );
    repository.releaseSnapshot.complete();
    await firstWrite;
    await secondWrite;

    expect(
      (await repository.getMessages('queued-complete-snapshot'))
          .map((message) => message.id),
      [for (var index = 0; index < 25; index++) 'q$index'],
    );
  });

  test('queued page truncation retains unloaded repository messages', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'queued-paged-snapshot',
    });
    final repository = _DelayedSnapshotMemoryRepository();
    await repository.initialize();
    await repository.importConversation(
      StroomConversation(
        id: 'queued-paged-snapshot',
        title: 'Queued paged snapshot',
        messages: [
          for (var index = 0; index < 45; index++) _message('q$index', index),
        ],
      ),
    );
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });

    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    final fullHistory = await notifier.loadFullMessagesForContext(
      'queued-paged-snapshot',
    );
    final pagedMessages = container.read(conversationsProvider).single.messages;
    final changedPage = pagedMessages
        .map(
          (message) => message.id == pagedMessages.first.id
              ? message.copyWith(content: 'queue blocker')
              : message,
        )
        .toList();

    repository.delayNextSnapshot = true;
    final blockingWrite = notifier.updateMessages(
      'queued-paged-snapshot',
      changedPage,
    );
    await repository.snapshotStarted.future;
    final queuedPagedWrite = notifier.updateMessages(
      'queued-paged-snapshot',
      changedPage,
    );
    final truncationWrite = notifier.updateMessages(
      'queued-paged-snapshot',
      fullHistory.take(10).toList(),
    );
    repository.releaseSnapshot.complete();
    await blockingWrite;
    await queuedPagedWrite;
    await truncationWrite;

    expect(
      (await repository.getMessages('queued-paged-snapshot'))
          .map((message) => message.id),
      [for (var index = 0; index < 25; index++) 'q$index'],
    );
  });

  test(
    'attachment reference lookup includes unloaded repository pages',
    () async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'paged-attachment-references',
      });
      final repository = MemoryConversationRepository();
      await repository.initialize();
      final sharedAttachment = Attachment(
        fileName: 'shared.txt',
        mimeType: 'text/plain',
        fileType: 'text',
        hash: 'shared-hash',
        storagePath: 'attachments/shared.txt',
        fileSize: 1,
      );
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'paged-attachment-references',
          'title': 'Paged attachment references',
          'messages': [
            for (var index = 0; index < 45; index++)
              ChatMessage(
                id: 'a$index',
                role: 'user',
                content: 'Message $index',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                attachments: index == 0 || index == 44
                    ? [sharedAttachment]
                    : const [],
              ).toMap(),
          ],
        }),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });

      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      expect(
        container
            .read(conversationsProvider)
            .single
            .messages
            .any((message) => message.id == 'a0'),
        isFalse,
      );

      final referencedPaths = await notifier.getOtherMessageAttachmentPaths(
        'paged-attachment-references',
        'a44',
      );

      expect(referencedPaths, contains('attachments/shared.txt'));
    },
  );

  test(
    'expiry cleanup removes attachments from unloaded repository pages',
    () async {
      final previousPathProvider = PathProviderPlatform.instance;
      final directory = Directory.systemTemp.createTempSync(
        'conversation_cleanup_',
      );
      PathProviderPlatform.instance = _TestPathProvider(directory.path);
      addTearDown(() {
        PathProviderPlatform.instance = previousPathProvider;
        directory.deleteSync(recursive: true);
      });

      final attachmentPath = await AttachmentStorage.saveFile(
        'older.txt',
        Uint8List.fromList([1, 2, 3]),
      );
      final expired = Conversation(
        id: 'expired-paged',
        title: 'Expired',
        isTemporary: true,
        temporaryExpiresAt: DateTime.now().add(const Duration(hours: 1)),
        messages: [
          for (var index = 0; index < 35; index++)
            ChatMessage(
              id: 'cleanup-$index',
              role: 'user',
              content: 'message $index',
              createdAt: DateTime.utc(2025, 1, 1).add(Duration(minutes: index)),
              attachments: index == 0
                  ? [
                      Attachment(
                        fileName: 'older.txt',
                        mimeType: 'text/plain',
                        fileType: 'text',
                        hash: AttachmentStorage.computeHash(
                          Uint8List.fromList([1, 2, 3]),
                        ),
                        storagePath: attachmentPath,
                        fileSize: 3,
                      ),
                    ]
                  : const [],
            ),
        ],
      );
      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([expired.toMap()]),
        'active_conversation_id': 'expired-paged',
      });
      final repository = MemoryConversationRepository();
      await repository.initialize();
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });

      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      expect(
        container.read(conversationsProvider).single.messages,
        hasLength(20),
      );

      container.read(conversationsProvider).single.temporaryExpiresAt =
          DateTime.now().subtract(const Duration(minutes: 1));
      await notifier.checkTemporaryExpiryNow();

      expect(await AttachmentStorage.readFile(attachmentPath), isNull);
    },
  );

  test(
    'expiry write failure preserves repository conversation attachments',
    () async {
      final previousPathProvider = PathProviderPlatform.instance;
      final directory = Directory.systemTemp.createTempSync(
        'conversation_expiry_write_failure_',
      );
      PathProviderPlatform.instance = _TestPathProvider(directory.path);
      addTearDown(() {
        PathProviderPlatform.instance = previousPathProvider;
        directory.deleteSync(recursive: true);
      });
      final attachmentBytes = Uint8List.fromList([4, 5, 6]);
      final attachmentPath = await AttachmentStorage.saveFile(
        'expiry.txt',
        attachmentBytes,
      );
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'expiry-write-failure-active',
      });
      final repository = _FailingOrderMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'expiry-write-failure',
          'title': 'Expired with attachment',
          'messages': [
            ChatMessage(
              id: 'expiry-write-failure-message',
              role: 'user',
              content: 'has attachment',
              createdAt: DateTime.utc(2025),
              attachments: [
                Attachment(
                  fileName: 'expiry.txt',
                  mimeType: 'text/plain',
                  fileType: 'text',
                  hash: AttachmentStorage.computeHash(attachmentBytes),
                  storagePath: attachmentPath,
                  fileSize: attachmentBytes.length,
                ),
              ],
            ).toMap(),
          ],
        }),
      );
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'expiry-write-failure-middle',
          'title': 'Retained between expired conversations',
          'createdAt': DateTime(2024, 6).toIso8601String(),
          'updatedAt': DateTime(2024, 6).toIso8601String(),
          'messages': const [],
        }),
      );
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'expiry-write-failure-active',
          'title': 'Active expired conversation',
          'createdAt': DateTime(2024).toIso8601String(),
          'updatedAt': DateTime(2024).toIso8601String(),
          'messages': const [],
        }),
      );
      await repository.setConversationOrder([
        'expiry-write-failure',
        'expiry-write-failure-middle',
        'expiry-write-failure-active',
      ]);
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      final originalOrder = container
          .read(conversationsProvider)
          .map((conversation) => conversation.id)
          .toList();
      final conversation = container
          .read(conversationsProvider)
          .firstWhere((item) => item.id == 'expiry-write-failure');
      conversation.isTemporary = true;
      conversation.temporaryExpiresAt = DateTime.now().subtract(
        const Duration(minutes: 1),
      );
      final activeConversation = container
          .read(conversationsProvider)
          .firstWhere((item) => item.id == 'expiry-write-failure-active');
      activeConversation.isTemporary = true;
      activeConversation.temporaryExpiresAt = DateTime.now().subtract(
        const Duration(minutes: 1),
      );
      repository.failOrderWrites = true;

      await notifier.checkTemporaryExpiryNow();

      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        originalOrder,
      );
      expect(
        container.read(activeConversationIdProvider),
        'expiry-write-failure-active',
      );
      expect(await repository.countConversations(), 3);
      expect(await AttachmentStorage.readFile(attachmentPath), attachmentBytes);
    },
  );

  test(
    'failed conversation ordering does not delete repository messages',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = _FailingOrderMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(id: 'order-before', title: 'Before'),
      );
      await repository.importConversation(
        StroomConversation(
          id: 'order-failure',
          title: 'Keep on failure',
          messages: [_message('preserved-message', 0)],
        ),
      );
      await repository.importConversation(
        StroomConversation(id: 'order-after', title: 'After'),
      );
      await repository.setConversationOrder([
        'order-before',
        'order-failure',
        'order-after',
      ]);
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      final originalOrder = container
          .read(conversationsProvider)
          .map((conversation) => conversation.id)
          .toList();
      repository.failOrderWrites = true;

      await notifier.deleteConversation('order-failure');

      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        originalOrder,
      );
      expect(await repository.countConversations(), 3);
      expect(
        (await repository.getMessages('order-failure')).single.id,
        'preserved-message',
      );
    },
  );

  test(
    'failed flow deletion restores the original conversation order',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = _FailingOrderMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(id: 'flow-order-before', title: 'Before'),
      );
      await repository.importConversation(
        StroomConversation(id: 'flow-order-delete', title: 'Flow conversation'),
      );
      await repository.importConversation(
        StroomConversation(id: 'flow-order-after', title: 'After'),
      );
      await repository.setConversationOrder([
        'flow-order-before',
        'flow-order-delete',
        'flow-order-after',
      ]);
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      final originalOrder = container
          .read(conversationsProvider)
          .map((conversation) => conversation.id)
          .toList();
      repository.failOrderWrites = true;

      expect(
        await notifier.deleteFlowConversationWithFiles('flow-order-delete'),
        isFalse,
      );
      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        originalOrder,
      );
      expect(await repository.countConversations(), 3);
    },
  );

  test(
    'batch deletion restores state when repository persistence fails',
    () async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'batch-delete-active',
      });
      final repository = _FailingOrderMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(id: 'batch-delete-before', title: 'Before'),
      );
      await repository.importConversation(
        StroomConversation(
          id: 'batch-delete-active',
          title: 'Keep active on failure',
          messages: [_message('batch-active-message', 0)],
        ),
      );
      await repository.importConversation(
        StroomConversation(
          id: 'batch-delete-other',
          title: 'Keep other on failure',
          messages: [_message('batch-other-message', 0)],
        ),
      );
      await repository.importConversation(
        StroomConversation(id: 'batch-delete-after', title: 'After'),
      );
      await repository.setConversationOrder([
        'batch-delete-before',
        'batch-delete-active',
        'batch-delete-other',
        'batch-delete-after',
      ]);
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      final originalOrder = container
          .read(conversationsProvider)
          .map((conversation) => conversation.id)
          .toList();
      expect(originalOrder, hasLength(4));
      repository.failOrderWrites = true;

      await notifier.batchDelete(['batch-delete-active', 'batch-delete-other']);

      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        originalOrder,
      );
      expect(
        container.read(activeConversationIdProvider),
        'batch-delete-active',
      );
      expect(await repository.countConversations(), 4);
      expect(
        (await repository.getMessages('batch-delete-active')).single.id,
        'batch-active-message',
      );
      expect(
        (await repository.getMessages('batch-delete-other')).single.id,
        'batch-other-message',
      );
    },
  );

  test(
    'failed conversation deletion preserves a newer active selection',
    () async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'delete-race-active',
      });
      final repository = _DelayedFailingOrderMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(id: 'delete-race-active', title: 'Delete'),
      );
      await repository.importConversation(
        StroomConversation(id: 'delete-race-next', title: 'Next'),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      repository.delayNextOrderWrite = true;

      final deleting = notifier.deleteConversation('delete-race-active');
      await repository.orderWriteStarted.future;
      container.read(activeConversationIdProvider.notifier).state =
          'delete-race-next';
      repository.releaseOrderWrite.complete();
      await deleting;

      expect(container.read(activeConversationIdProvider), 'delete-race-next');
      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        containsAll(['delete-race-active', 'delete-race-next']),
      );
    },
  );

  test('failed deletion rollback keeps pinned conversations first after interleaving', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'rollback-pinned-a',
    });
    final repository = _DelayedFailingOrderMemoryRepository();
    await repository.initialize();
    for (final id in const ['rollback-pinned-a', 'rollback-pinned-b']) {
      await repository.importConversation(
        StroomConversation(id: id, title: id),
      );
    }
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });
    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    expect(
      container
          .read(conversationsProvider)
          .map((conversation) => conversation.id),
      ['rollback-pinned-b', 'rollback-pinned-a'],
    );
    notifier.reorderConversation(1, 0);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(
      container
          .read(conversationsProvider)
          .map((conversation) => conversation.id),
      ['rollback-pinned-a', 'rollback-pinned-b'],
    );
    repository.delayNextOrderWrite = true;

    final deleting = notifier.deleteConversation('rollback-pinned-a');
    await repository.orderWriteStarted.future;
    notifier.togglePin('rollback-pinned-b');
    repository.releaseOrderWrite.complete();
    await deleting;

    expect(
      container
          .read(conversationsProvider)
          .map((conversation) => conversation.id),
      ['rollback-pinned-b', 'rollback-pinned-a'],
    );
    expect(container.read(conversationsProvider).first.isPinned, isTrue);
    expect((await repository.listSummaries()).map((summary) => summary.id), [
      'rollback-pinned-b',
      'rollback-pinned-a',
    ]);
  });

  test(
    'failed deletion restores selection made during delayed history read',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = _DelayedFailingOrderMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'late-active-delete',
          title: 'Delete after read',
          messages: [
            StroomMessage(
              id: 'late-active-message',
              role: 'user',
              sequence: 0,
              createdAt: DateTime.utc(2026),
            ),
          ],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      repository.delayNextMessageRead = true;
      repository.delayNextOrderWrite = true;

      final deleting = notifier.deleteConversation('late-active-delete');
      await repository.messageReadStarted.future;
      container.read(activeConversationIdProvider.notifier).state =
          'late-active-delete';
      repository.releaseMessageRead.complete();
      await repository.orderWriteStarted.future;
      repository.releaseOrderWrite.complete();
      await deleting;

      expect(
        container.read(activeConversationIdProvider),
        'late-active-delete',
      );
      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        contains('late-active-delete'),
      );
    },
  );

  test(
    'failed deletion rollback persists after a queued deletion snapshot',
    () async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'rollback-queue-c',
      });
      final repository = _DelayedFailingOrderMemoryRepository();
      await repository.initialize();
      for (final id in const [
        'rollback-queue-a',
        'rollback-queue-b',
        'rollback-queue-c',
      ]) {
        await repository.importConversation(
          StroomConversation(id: id, title: id),
        );
      }
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      final originalOrder = container
          .read(conversationsProvider)
          .map((conversation) => conversation.id)
          .toList();
      repository.delayNextOrderWrite = true;

      final deletingA = notifier.deleteConversation('rollback-queue-a');
      await repository.orderWriteStarted.future;
      final deletingB = notifier.deleteConversation('rollback-queue-b');
      for (var i = 0; i < 10; i++) {
        if (!container
            .read(conversationsProvider)
            .any((conversation) => conversation.id == 'rollback-queue-b')) {
          break;
        }
        await Future<void>.delayed(Duration.zero);
      }
      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        ['rollback-queue-c'],
      );

      repository.releaseOrderWrite.complete();
      await Future.wait([deletingA, deletingB]);

      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        originalOrder.where((id) => id != 'rollback-queue-b'),
      );
      expect(
        (await repository.listSummaries()).map((summary) => summary.id),
        originalOrder.where((id) => id != 'rollback-queue-b'),
      );
    },
  );

  test('failed batch deletion preserves a newer active selection', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'batch-race-active',
    });
    final repository = _DelayedFailingOrderMemoryRepository();
    await repository.initialize();
    await repository.importConversation(
      StroomConversation(id: 'batch-race-active', title: 'Delete active'),
    );
    await repository.importConversation(
      StroomConversation(id: 'batch-race-other', title: 'Delete other'),
    );
    await repository.importConversation(
      StroomConversation(id: 'batch-race-next', title: 'Next'),
    );
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });
    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    repository.delayNextOrderWrite = true;

    final deleting = notifier.batchDelete([
      'batch-race-active',
      'batch-race-other',
    ]);
    await repository.orderWriteStarted.future;
    container.read(activeConversationIdProvider.notifier).state =
        'batch-race-next';
    repository.releaseOrderWrite.complete();
    await deleting;

    expect(container.read(activeConversationIdProvider), 'batch-race-next');
    expect(
      container
          .read(conversationsProvider)
          .map((conversation) => conversation.id),
      containsAll(['batch-race-active', 'batch-race-other', 'batch-race-next']),
    );
  });

  test('batch deletion cleans persisted conversation attachments', () async {
    final previousPathProvider = PathProviderPlatform.instance;
    final directory = Directory.systemTemp.createTempSync(
      'conversation_batch_delete_',
    );
    PathProviderPlatform.instance = _TestPathProvider(directory.path);
    addTearDown(() {
      PathProviderPlatform.instance = previousPathProvider;
      directory.deleteSync(recursive: true);
    });

    final attachmentBytes = Uint8List.fromList([7, 8, 9]);
    final attachmentPath = await AttachmentStorage.saveFile(
      'batch-delete.txt',
      attachmentBytes,
    );
    final attachment = Attachment(
      fileName: 'batch-delete.txt',
      mimeType: 'text/plain',
      fileType: 'text',
      hash: AttachmentStorage.computeHash(attachmentBytes),
      storagePath: attachmentPath,
      fileSize: attachmentBytes.length,
    );
    SharedPreferences.setMockInitialValues({});
    final repository = MemoryConversationRepository();
    await repository.initialize();
    await repository.importConversation(
      ConversationRecordAdapter.fromLegacyMap({
        'id': 'batch-delete-attachment',
        'title': 'Delete attachment',
        'messages': [
          ChatMessage(
            id: 'batch-delete-attachment-message',
            role: 'user',
            content: 'has attachment',
            createdAt: DateTime.utc(2025),
            attachments: [attachment],
          ).toMap(),
        ],
      }),
    );
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });
    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;

    await notifier.batchDelete(['batch-delete-attachment']);

    expect(await repository.countConversations(), 0);
    expect(await AttachmentStorage.readFile(attachmentPath), isNull);
  });

  test(
    'messages created before repository readiness survive initial load',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = _DelayedInitializeMemoryRepository();
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await repository.initializeStarted.future;

      final conversationId = notifier.createConversation(
        id: 'created-during-repository-load',
        activate: false,
      );
      await notifier.updateMessages(conversationId, [
        ChatMessage(
          id: 'created-during-load-message',
          role: 'user',
          content: 'created before repository readiness',
          createdAt: DateTime.utc(2025),
        ),
      ]);
      repository.releaseInitialize.complete();
      await notifier.ready;
      expect(
        await repository.countMessages(
          conversationId: 'created-during-repository-load',
        ),
        1,
      );
      await notifier.loadMessages(conversationId);

      expect(
        container
            .read(conversationsProvider)
            .single
            .messages
            .map((message) => message.id),
        ['created-during-load-message'],
      );
    },
  );

  test(
    'conversation deletion keeps repository rows when reference scan fails',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = _FailingMessageReadMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'delete-read-failure',
          title: 'Keep on read failure',
          messages: [_message('unscanned-attachment-message', 0)],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      repository.failReads = true;

      await notifier.deleteConversation('delete-read-failure');

      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        contains('delete-read-failure'),
      );
      expect(
        await repository.countMessages(conversationId: 'delete-read-failure'),
        1,
      );
    },
  );

  test(
    'flow deletion keeps repository rows when reference scan fails',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = _FailingMessageReadMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'flow-delete-read-failure',
          title: 'Keep flow on read failure',
          messages: [_message('unscanned-flow-attachment-message', 0)],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      repository.failReads = true;

      expect(
        await notifier.deleteFlowConversationWithFiles(
          'flow-delete-read-failure',
        ),
        isFalse,
      );
      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        contains('flow-delete-read-failure'),
      );
      expect(
        await repository.countMessages(
          conversationId: 'flow-delete-read-failure',
        ),
        1,
      );
    },
  );

  test(
    'expiry retains repository conversations when attachment scan fails',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = _FailingMessageReadMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'expiry-read-failure',
          title: 'Keep on expiry read failure',
          messages: [_message('unscanned-expiry-attachment', 0)],
        ),
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      final expiredConversation = container.read(conversationsProvider).single;
      expiredConversation.isTemporary = true;
      expiredConversation.temporaryExpiresAt = DateTime.now().subtract(
        const Duration(minutes: 1),
      );
      repository.failReads = true;

      await notifier.checkTemporaryExpiryNow();

      expect(
        container
            .read(conversationsProvider)
            .map((conversation) => conversation.id),
        contains('expiry-read-failure'),
      );
      expect(await repository.countConversations(), 1);
      expect(
        await repository.countMessages(conversationId: 'expiry-read-failure'),
        1,
      );
    },
  );

  test('expiry rechecks countdown after a pending full-history read', () async {
    SharedPreferences.setMockInitialValues({
      'active_conversation_id': 'expiry-reset-during-read',
    });
    final repository = _DelayedMessageReadMemoryRepository();
    await repository.initialize();
    await repository.importConversation(
      StroomConversation(
        id: 'expiry-reset-during-read',
        title: 'Keep after countdown reset',
        messages: [_message('expiry-reset-message', 0)],
      ),
    );
    final container = ProviderContainer(
      overrides: [conversationRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });
    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    final conversation = container.read(conversationsProvider).single;
    conversation.isTemporary = true;
    conversation.temporaryExpiresAt = DateTime.now().subtract(
      const Duration(minutes: 1),
    );
    repository.delayNextMessageRead = true;

    final expiry = notifier.checkTemporaryExpiryNow();
    await repository.messageReadStarted.future;
    final pauseCountdown = notifier.pauseTemporaryCountdown(
      'expiry-reset-during-read',
    );
    final resetCountdown = notifier.finishTemporaryCountdown(
      'expiry-reset-during-read',
      successful: true,
    );
    repository.releaseMessageRead.complete();
    await pauseCountdown;
    await resetCountdown;
    await expiry;

    expect(
      container.read(conversationsProvider).map((item) => item.id),
      contains('expiry-reset-during-read'),
    );
    expect(await repository.countConversations(), 1);
  });

  test('legacy diagnostics are stored only in bounded redacted form', () {
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'diagnostics-conversation',
      'title': 'Diagnostics',
      'createdAt': '2025-01-01T00:00:00.000Z',
      'updatedAt': '2025-01-01T00:00:00.000Z',
      'messages': [
        {
          'id': 'diagnostics-message',
          'role': 'assistant',
          'content': 'answer',
          'createdAt': '2025-01-01T00:00:00.000Z',
          'rawRequest': {'apiKey': 'secret-value', 'safeField': 'preserved'},
        },
      ],
    });
    final message = conversation.messages.single;
    final legacyExtension =
        message.extensions[ConversationRecordAdapter.legacyMessageNamespace]
            as Map<String, dynamic>;
    final storedRecord = legacyExtension['record'] as Map<String, dynamic>;

    expect(storedRecord, isNot(contains('rawRequest')));
    final restored = ConversationRecordAdapter.messageToLegacyMap(message);
    expect(restored['rawRequest'], {'safeField': 'preserved'});
  });

  test('legacy adapter exports diagnostics without a retained record', () {
    final message = StroomMessage(
      id: 'new-diagnostic-message',
      role: 'assistant',
      sequence: 0,
      createdAt: DateTime.utc(2026),
      diagnostics: StroomMessageDiagnostics.fromMap({
        'rawRequest': {'apiKey': 'secret-value', 'safeField': 'request'},
        'rawResponse': {'safeField': 'response'},
      }),
    );

    final restored = ConversationRecordAdapter.messageToLegacyMap(message);

    expect(restored['rawRequest'], {'safeField': 'request'});
    expect(restored['rawResponse'], {'safeField': 'response'});
    expect(jsonEncode(restored), isNot(contains('secret-value')));
  });

  test('preserves base64 fields in unknown legacy extension data', () {
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'opaque-extension',
      'title': 'Opaque extension',
      'vendorState': {
        'base64Data': 'opaque-value',
        'nested': [
          {'base64Data': 'another-opaque-value'},
        ],
      },
    });

    final restored = ConversationRecordAdapter.toLegacyMap(
      conversation,
      const [],
    );

    expect(restored['vendorState'], {
      'base64Data': 'opaque-value',
      'nested': [
        {'base64Data': 'another-opaque-value'},
      ],
    });
  });

  test('preserves opaque conversation extension namespace data', () {
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'opaque-conversation-extension',
      'title': 'Opaque extension',
      'vendorState': {'value': 'root'},
      'extensions': {
        'stroom.legacyConversation': {
          'opaqueConversationField': {'value': 'nested'},
        },
        'vendor.example': {'value': 'extension'},
      },
    });

    final restored = ConversationRecordAdapter.toLegacyMap(
      conversation,
      const [],
    );

    expect(restored['vendorState'], {'value': 'root'});
    expect(restored['extensions'], {
      'stroom.legacyConversation': {
        'opaqueConversationField': {'value': 'nested'},
      },
      'vendor.example': {'value': 'extension'},
    });
    expect(restored['vendorState'], {'value': 'root'});
  });

  test('preserves marker-shaped conversation extension maps', () {
    const originalExtension = {
      '_stroomAdapterLegacyConversationOpaqueExtensionValue': 'vendor state',
      'nested': {'keep': true},
    };
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'marker-shaped-conversation-extension',
      'title': 'Marker-shaped conversation extension',
      'extensions': {
        ConversationRecordAdapter.legacyConversationNamespace:
            originalExtension,
      },
    });

    final restored = ConversationRecordAdapter.toLegacyMap(
      conversation,
      const [],
    );

    expect(
      (restored['extensions']
          as Map)[ConversationRecordAdapter.legacyConversationNamespace],
      originalExtension,
    );
  });

  test('preserves non-map conversation extension namespace payloads', () {
    const opaqueValue = [
      'vendor-state',
      42,
      {'enabled': true},
    ];
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'opaque-conversation-extension-value',
      'title': 'Opaque conversation extension value',
      'extensions': {
        'stroom.legacyConversation': opaqueValue,
        'vendor.example': {'value': 'extension'},
      },
    });

    final restored = ConversationRecordAdapter.toLegacyMap(
      conversation,
      const [],
    );

    expect(
      (restored['extensions'] as Map)['stroom.legacyConversation'],
      opaqueValue,
    );
    expect((restored['extensions'] as Map)['vendor.example'], {
      'value': 'extension',
    });
  });

  test(
    'legacy adapter round trips neutral message fields without a record',
    () {
      final original = StroomMessage(
        id: 'neutral-message',
        role: 'assistant',
        sequence: 4,
        createdAt: DateTime.utc(2025, 1, 1),
        content: [StroomContentPart.text('neutral text')],
        status: 'completed',
        finishReason: 'stop',
        usage: const {'input_tokens': 12, 'output_tokens': 3},
        extensions: const {
          'vendor.example.message': {'trace': 'opaque'},
        },
      );

      final legacy = ChatMessage.fromMap(
        ConversationRecordAdapter.messageToLegacyMap(original),
      );
      final restored = StroomMessage.fromLegacy(legacy, sequence: 4);

      expect(legacy.content, 'neutral text');
      expect(restored.status, 'completed');
      expect(restored.finishReason, 'stop');
      expect(restored.usage, {'input_tokens': 12, 'output_tokens': 3});
      expect(restored.extensions['vendor.example.message'], {
        'trace': 'opaque',
      });
    },
  );

  test('legacy adapter retains unsupported neutral field values', () {
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'unsupported-message-fields',
      'title': 'Unsupported fields',
      'messages': [
        {
          'id': 'unsupported-message',
          'role': 'assistant',
          'createdAt': '2025-01-01T00:00:00.000Z',
          'content': 'text',
          'status': 7,
          'finishReason': false,
          'usage': ['opaque'],
        },
      ],
    });

    final restored = ConversationRecordAdapter.messageToLegacyMap(
      conversation.messages.single,
    );

    expect(restored['status'], 7);
    expect(restored['finishReason'], isFalse);
    expect(restored['usage'], ['opaque']);
  });

  test('legacy adapter rejects missing and non-string message ids', () {
    for (final messageId in [null, 7]) {
      expect(
        () => ConversationRecordAdapter.fromLegacyMap({
          'id': 'invalid-message-id',
          'title': 'Invalid message ID',
          'messages': [
            {
              if (messageId != null) 'id': messageId,
              'role': 'assistant',
              'createdAt': '2025-01-01T00:00:00.000Z',
              'content': 'text',
            },
          ],
        }),
        throwsFormatException,
      );
    }
  });

  test('legacy adapter preserves content that has no neutral text block', () {
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'legacy-content-conversation',
      'title': 'Legacy content',
      'createdAt': '2025-01-01T00:00:00.000Z',
      'updatedAt': '2025-01-01T00:00:00.000Z',
      'messages': [
        {
          'id': 'legacy-content-message',
          'role': 'assistant',
          'createdAt': '2025-01-01T00:00:00.000Z',
          'content': 'content beside a non-text block',
          'blocks': [
            {'type': 'image', 'reference': 'attachments/legacy-content.png'},
          ],
        },
      ],
    });
    final message = conversation.messages.single;

    final roundTripped = ConversationRecordAdapter.messageToLegacyMap(message);
    expect(roundTripped['content'], 'content beside a non-text block');

    final editedWithoutBlocks = StroomMessage(
      id: message.id,
      role: message.role,
      sequence: message.sequence,
      createdAt: message.createdAt,
      content: const [],
      extensions: message.extensions,
    );
    final editedLegacy = ConversationRecordAdapter.messageToLegacyMap(
      editedWithoutBlocks,
    );
    expect(editedLegacy['content'], '');
  });

  test('legacy adapter derives streaming state without a retained record', () {
    final legacy = ConversationRecordAdapter.messageToLegacyMap(
      StroomMessage(
        id: 'neutral-streaming-message',
        role: 'assistant',
        sequence: 0,
        createdAt: DateTime.utc(2025),
        content: [StroomContentPart.text('streaming response')],
        status: 'streaming',
      ),
    );

    expect(legacy['isStreaming'], isTrue);
    expect(ChatMessage.fromMap(legacy).isStreaming, isTrue);
  });

  test('legacy adapter preserves non-map opaque legacy extension payloads', () {
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'opaque-extension-payload',
      'title': 'Opaque extension payload',
      'messages': [
        {
          'id': 'opaque-extension-message',
          'role': 'user',
          'createdAt': '2025-01-01T00:00:00.000Z',
          'content': 'message',
          'extensions': {
            'stroom.legacy': ['opaque', 'payload'],
          },
        },
      ],
    });

    final restored = ConversationRecordAdapter.messageToLegacyMap(
      conversation.messages.single,
    );
    expect((restored['extensions'] as Map)['stroom.legacy'], [
      'opaque',
      'payload',
    ]);
  });

  test('migration preserves non-map conversation and message extensions', () {
    const conversationExtensions = ['vendor-conversation', 1];
    const messageExtensions = ['vendor-message', 2];
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'raw-extension-values',
      'title': 'Raw extensions',
      'extensions': conversationExtensions,
      'messages': [
        {
          'id': 'raw-extension-message',
          'role': 'user',
          'createdAt': '2025-01-01T00:00:00.000Z',
          'content': 'message',
          'extensions': messageExtensions,
        },
      ],
    });

    final restored = ConversationRecordAdapter.toLegacyMap(
      conversation,
      conversation.messages,
    );

    expect(restored['extensions'], conversationExtensions);
    expect(
      (restored['messages'] as List).single['extensions'],
      messageExtensions,
    );
  });

  test(
    'raw legacy conversation extensions survive added neutral extensions',
    () {
      const rawExtensions = ['vendor-conversation', 1];
      final migrated = ConversationRecordAdapter.fromLegacyMap({
        'id': 'raw-extension-with-neutral-extension',
        'title': 'Raw extension with a new extension',
        'extensions': rawExtensions,
      });
      final updated = StroomConversation(
        schemaVersion: migrated.schemaVersion,
        id: migrated.id,
        title: migrated.title,
        createdAt: migrated.createdAt,
        updatedAt: migrated.updatedAt,
        messages: migrated.messages,
        extensions: {
          ...migrated.extensions,
          'vendor.example.neutral': {'trace': 'new'},
        },
      );

      final restored = ConversationRecordAdapter.toLegacyMap(updated, const []);

      expect(restored['extensions'], {
        ConversationRecordAdapter.rawLegacyExtensionsNamespace: rawExtensions,
        'vendor.example.neutral': {'trace': 'new'},
      });
    },
  );

  test('raw legacy message extensions survive added neutral extensions', () {
    const rawExtensions = ['vendor-message', 2];
    final migrated = StroomMessage.fromLegacy(
      ChatMessage.fromMap({
        'id': 'raw-message-extension-with-neutral-extension',
        'role': 'user',
        'createdAt': '2025-01-01T00:00:00.000Z',
        'content': 'message',
        'extensions': rawExtensions,
      }),
      sequence: 0,
    );
    final updated = StroomMessage(
      id: migrated.id,
      role: migrated.role,
      sequence: migrated.sequence,
      createdAt: migrated.createdAt,
      content: migrated.content,
      status: migrated.status,
      finishReason: migrated.finishReason,
      usage: migrated.usage,
      diagnostics: migrated.diagnostics,
      extensions: {
        ...migrated.extensions,
        'vendor.example.message': {'trace': 'new'},
      },
      extraFields: migrated.extraFields,
    );

    final restored = ConversationRecordAdapter.messageToLegacyMap(updated);

    expect(restored['extensions'], {
      ConversationRecordAdapter.rawLegacyExtensionsNamespace: rawExtensions,
      'vendor.example.message': {'trace': 'new'},
    });
  });

  test('legacy adapter preserves marker-shaped opaque extension maps', () {
    final originalExtension = {
      'opaqueExtensionValue': 'vendor payload',
      'nested': {'keep': true},
    };
    final legacyMessage = ChatMessage.fromMap({
      'id': 'marker-shaped-extension',
      'role': 'user',
      'createdAt': '2025-01-01T00:00:00.000Z',
      'content': 'message',
      'extensions': {
        'stroom.legacy': originalExtension,
        'vendor.example': {'trace': 'opaque'},
      },
    });
    final neutralMessage = StroomMessage.fromLegacy(legacyMessage, sequence: 0);

    final restored = ConversationRecordAdapter.messageToLegacyMap(
      neutralMessage,
    );

    expect(restored['extensions'], {
      'stroom.legacy': originalExtension,
      'vendor.example': {'trace': 'opaque'},
    });
  });

  test('migration preserves open-ended legacy message roles', () {
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'open-ended-roles',
      'title': 'Open-ended roles',
      'messages': [
        for (final role in ['system', 'developer', 'tool'])
          {
            'id': 'message-$role',
            'role': role,
            'createdAt': '2025-01-01T00:00:00.000Z',
            'content': '$role content',
          },
      ],
    });

    expect(conversation.messages.map((message) => message.role), [
      'system',
      'developer',
      'tool',
    ]);
    expect(
      conversation.messages.map(
        (message) =>
            ConversationRecordAdapter.messageToLegacyMap(message)['role'],
      ),
      ['system', 'developer', 'tool'],
    );
  });

  test('migration preserves independent legacy streaming and error flags', () {
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'independent-message-flags',
      'title': 'Independent flags',
      'messages': [
        {
          'id': 'pending-streaming-message',
          'role': 'assistant',
          'status': 'pending',
          'isStreaming': true,
          'isError': false,
          'createdAt': '2025-01-01T00:00:00.000Z',
          'content': 'waiting',
        },
      ],
    });

    final restored = ConversationRecordAdapter.messageToLegacyMap(
      conversation.messages.single,
    );

    expect(restored['status'], 'pending');
    expect(restored['isStreaming'], isTrue);
    expect(restored['isError'], isFalse);
  });

  test('migration preserves legacy error flag with an independent status', () {
    final conversation = ConversationRecordAdapter.fromLegacyMap({
      'id': 'independent-error-status',
      'title': 'Independent error status',
      'messages': [
        {
          'id': 'pending-error-message',
          'role': 'assistant',
          'status': 'pending',
          'isError': true,
          'createdAt': '2025-01-01T00:00:00.000Z',
          'content': 'waiting',
        },
      ],
    });

    final restored = ConversationRecordAdapter.messageToLegacyMap(
      conversation.messages.single,
    );

    expect(restored['status'], 'pending');
    expect(restored['isError'], isTrue);
  });

  test('canonical message fields replace retained legacy record values', () {
    final message = StroomMessage(
      id: 'message-current',
      role: 'assistant',
      sequence: 4,
      createdAt: DateTime.utc(2025, 1, 2),
      content: [StroomContentPart.text('current text')],
      status: 'completed',
      finishReason: 'stop',
      usage: const {'input_tokens': 20},
      extensions: const {
        'vendor.example.message': {'trace': 'current'},
        'stroom.legacy': {
          'record': {
            'id': 'message-old',
            'role': 'user',
            'createdAt': '2020-01-01T00:00:00.000Z',
            'content': 'old text',
            'status': 'pending',
            'finishReason': 'length',
            'usage': {'input_tokens': 1},
            'isStreaming': true,
            'isError': true,
            'extensions': {
              'vendor.example.message': {'trace': 'old'},
            },
            'opaqueRecordField': 'preserved',
          },
        },
      },
      extraFields: const {'opaqueNewField': 'also preserved'},
    );

    final legacy = ConversationRecordAdapter.messageToLegacyMap(message);

    expect(legacy['id'], 'message-current');
    expect(legacy['role'], 'assistant');
    expect(legacy['createdAt'], '2025-01-02T00:00:00.000Z');
    expect(legacy['content'], 'current text');
    expect(legacy['status'], 'completed');
    expect(legacy['isStreaming'], isFalse);
    expect(legacy['isError'], isFalse);
    expect(legacy['finishReason'], 'stop');
    expect(legacy['usage'], {'input_tokens': 20});
    expect(legacy['extensions'], {
      'vendor.example.message': {'trace': 'current'},
    });
    expect(legacy['opaqueRecordField'], 'preserved');
    expect(legacy['opaqueNewField'], 'also preserved');
  });
}

List<StroomMessage> _repositoryMessages(List<ChatMessage> messages) => [
  for (var index = 0; index < messages.length; index++)
    StroomMessage.fromLegacy(messages[index], sequence: index),
];

StroomMessage _message(String id, int sequence, [String text = 'text']) =>
    StroomMessage(
      id: id,
      role: 'user',
      sequence: sequence,
      createdAt: DateTime.utc(2025, 1, 1, 0, sequence),
      content: [StroomContentPart.text(text)],
    );

String _legacyConversation(String id, List<String> messageIds) =>
    '{"id":"$id","title":"$id","createdAt":"2025-01-01T00:00:00.000Z",'
    '"updatedAt":"2025-01-02T00:00:00.000Z","messages":['
    '${messageIds.map((messageId) => '{"id":"$messageId","role":"user",'
        '"content":"$messageId","createdAt":"2025-01-01T00:00:00.000Z"}').join(',')}]}';
