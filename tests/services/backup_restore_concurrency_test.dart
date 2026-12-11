import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/llm_account_migration_service.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/text_manifest.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    AppLogService.disableFileLogging();
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    TextManifest.invalidateCache();
  });

  test('serializes overlapping restores that reuse a credential ref', () async {
    const selection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: true,
      pictures: false,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    const reference = 'shared-restore-credential-reference';
    const firstSecret = 'sk_first_overlapping_restore_secret';
    const secondSecret = 'sk_second_overlapping_restore_secret';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('provider_entries', '[]');
    await prefs.setString(
      LlmAccountMigrationService.accountsPreferenceKey,
      jsonEncode({
        'version': 1,
        'items': [
          {
            'id': 'shared-restore-account',
            'policy': {'maxConcurrency': 3},
            'models': [],
          },
        ],
      }),
    );
    const localModelId = 'shared-restore-account:0';
    final archivedGroupId =
        'stroom.model-group.${Uri.encodeComponent('shared-restore-account').length}:shared-restore-account${Uri.encodeComponent(localModelId).length}:$localModelId';
    await prefs.setString(
      LlmAccountMigrationService.modelGroupsPreferenceKey,
      jsonEncode({
        'version': 1,
        'items': [
          {
            'id': archivedGroupId,
            'displayName': 'Archived group policy',
            'policy': {'strategy': 'priority'},
            'members': [
              {
                'accountId': 'shared-restore-account',
                'localModelId': localModelId,
                'upstreamModelId': 'shared-restore-model',
              },
            ],
          },
        ],
      }),
    );
    final baseBackup = await BackupService.buildBackupBytesForTest(
      selection: selection,
    );
    await prefs.setString(
      LlmAccountMigrationService.accountsPreferenceKey,
      jsonEncode({
        'version': 1,
        'items': [
          {
            'id': 'shared-restore-account',
            'policy': {'maxConcurrency': 99},
            'models': [],
          },
        ],
      }),
    );
    await prefs.setString(
      LlmAccountMigrationService.modelGroupsPreferenceKey,
      jsonEncode({
        'version': 1,
        'items': [
          {
            'id': archivedGroupId,
            'displayName': 'Current device group',
            'policy': {'strategy': 'balanceLower'},
            'members': [],
          },
        ],
      }),
    );

    Uint8List backupFor(String providerName, String secret) {
      final archive = ZipDecoder().decodeBytes(baseBackup);
      final settingsFile = archive.findFile('settings.json')!;
      final settings = jsonDecode(
        utf8.decode(settingsFile.content as List<int>),
      ) as Map<String, dynamic>;
      settings['provider_entries'] = jsonEncode([
        {
          'id': 'restore-llm-entry',
          'type': 'llm',
          'configs': [
            {
              'id': 'shared-restore-account',
              'providerName': providerName,
              'host': 'https://shared-restore.example.test',
              'credentialRef': reference,
              'key': secret,
              'models': [
                {'modelId': 'shared-restore-model'},
              ],
            },
          ],
        },
      ]);
      archive.removeFile(settingsFile);
      final encodedSettings = utf8.encode(jsonEncode(settings));
      archive.addFile(
        ArchiveFile('settings.json', encodedSettings.length, encodedSettings),
      );
      return Uint8List.fromList(ZipEncoder().encode(archive));
    }

    final firstStaged = Completer<void>();
    final releaseFirst = Completer<void>();
    final credentialStore = _BackupCredentialStore();
    var secondCompletedBeforeFirstCommit = false;

    final firstRestore = BackupService.restoreFromBytesForTest(
      backupFor('First provider', firstSecret),
      selection: selection,
      skipPostRestoreMigration: true,
      credentialStore: credentialStore,
      afterCredentialStagingForTest: () async {
        firstStaged.complete();
        await releaseFirst.future;
      },
    );
    await firstStaged.future.timeout(const Duration(seconds: 2));

    final secondRestore = BackupService.restoreFromBytesForTest(
      backupFor('Second provider', secondSecret),
      selection: selection,
      skipPostRestoreMigration: true,
      credentialStore: credentialStore,
    );
    try {
      await secondRestore.timeout(const Duration(milliseconds: 500));
      secondCompletedBeforeFirstCommit = true;
    } on TimeoutException {
      // A queued restore must wait until the first preferences commit.
    }

    releaseFirst.complete();
    await Future.wait([firstRestore, secondRestore]);

    expect(secondCompletedBeforeFirstCommit, isFalse);
    final restoredEntries =
        jsonDecode(prefs.getString('provider_entries')!) as List;
    final restoredConfig =
        ((restoredEntries.single as Map)['configs'] as List).single as Map;
    expect(restoredConfig['providerName'], 'Second provider');
    expect(restoredConfig['credentialRef'], reference);
    expect(restoredConfig.containsKey('key'), isFalse);
    expect(await credentialStore.read(reference), secondSecret);
    final restoredAccounts = jsonDecode(
      prefs.getString(LlmAccountMigrationService.accountsPreferenceKey)!,
    ) as Map;
    expect(
      (restoredAccounts['items'] as List).any(
        (account) => account['id'] == 'shared-restore-account',
      ),
      isTrue,
    );
    final restoredAccount = (restoredAccounts['items'] as List)
        .cast<Map>()
        .singleWhere((account) => account['id'] == 'shared-restore-account');
    expect(restoredAccount['policy'], {'maxConcurrency': 3});
    final restoredGroups = jsonDecode(
      prefs.getString(LlmAccountMigrationService.modelGroupsPreferenceKey)!,
    ) as Map;
    final restoredGroup = (restoredGroups['items'] as List)
        .cast<Map>()
        .singleWhere((group) => group['id'] == archivedGroupId);
    expect(restoredGroup['displayName'], 'Archived group policy');
    expect(restoredGroup['policy'], {'strategy': 'priority'});
  });

  test(
    'restores previous secure credentials when a later restore step fails',
    () async {
      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: true,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      const reference = 'failed-later-restore-reference';
      const previousSecret = 'sk_previous_restore_secret';
      const importedSecret = 'sk_imported_restore_secret';
      SharedPreferences.setMockInitialValues({'provider_entries': '[]'});
      final prefs = await SharedPreferences.getInstance();
      final baseBackup = await BackupService.buildBackupBytesForTest(
        selection: selection,
      );
      final archive = ZipDecoder().decodeBytes(baseBackup);
      final settingsFile = archive.findFile('settings.json')!;
      final settings = jsonDecode(
        utf8.decode(settingsFile.content as List<int>),
      ) as Map<String, dynamic>;
      settings['provider_entries'] = jsonEncode([
        {
          'id': 'failed-later-entry',
          'type': 'llm',
          'configs': [
            {
              'id': 'failed-later-config',
              'providerName': 'Failed later provider',
              'host': 'https://failed-later.example.test',
              'credentialRef': reference,
              'key': importedSecret,
              'models': [
                {'modelId': 'failed-later-model'},
              ],
            },
          ],
        },
      ]);
      archive.removeFile(settingsFile);
      final encodedSettings = utf8.encode(jsonEncode(settings));
      archive.addFile(
        ArchiveFile('settings.json', encodedSettings.length, encodedSettings),
      );

      final credentials = _BackupCredentialStore()
        ..values[reference] = previousSecret;
      await expectLater(
        BackupService.restoreFromBytesForTest(
          Uint8List.fromList(ZipEncoder().encode(archive)),
          selection: selection,
          skipPostRestoreMigration: true,
          credentialStore: credentials,
          afterLlmAccountMigrationForTesting: () async {
            throw StateError('injected post-migration restore failure');
          },
        ),
        throwsA(isA<StateError>()),
      );

      await prefs.reload();
      expect(prefs.getString('provider_entries'), '[]');
      expect(await credentials.read(reference), previousSecret);
    },
  );

  test(
    'startup recovery restores secure credentials after process interruption',
    () async {
      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: true,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      const reference = 'interrupted-stream-restore-reference';
      const previousSecret = 'sk_interrupted_previous_secret';
      const importedSecret = 'sk_interrupted_import_secret';
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('provider_entries', '[]');
      final baseBackup = await BackupService.buildBackupBytesForTest(
        selection: selection,
      );
      final archive = ZipDecoder().decodeBytes(baseBackup);
      final settingsFile = archive.findFile('settings.json')!;
      final settings = jsonDecode(
        utf8.decode(settingsFile.content as List<int>),
      ) as Map<String, dynamic>;
      settings['provider_entries'] = jsonEncode([
        {
          'id': 'interrupted-restore-entry',
          'type': 'llm',
          'configs': [
            {
              'id': 'interrupted-restore-account',
              'providerName': 'Interrupted restore provider',
              'host': 'https://interrupted-restore.example.test',
              'credentialRef': reference,
              'key': importedSecret,
              'models': [
                {'modelId': 'interrupted-restore-model'},
              ],
            },
          ],
        },
      ]);
      archive.removeFile(settingsFile);
      final encodedSettings = utf8.encode(jsonEncode(settings));
      archive.addFile(
        ArchiveFile('settings.json', encodedSettings.length, encodedSettings),
      );
      final importDirectory = await Directory.systemTemp.createTemp(
        'stroom-interrupted-restore-test-',
      );
      final importPath = '${importDirectory.path}/import.zip';
      await File(importPath).writeAsBytes(ZipEncoder().encode(archive));
      final appDataDirectory = await Directory.systemTemp.createTemp(
        'stroom-interrupted-restore-app-data-',
      );
      final credentials = _BackupCredentialStore()
        ..values[reference] = previousSecret;
      BackupService.restoreAppDirectoryForTesting = appDataDirectory.path;
      BackupService.skipRestoreRollbackForTesting = true;
      try {
        await expectLater(
          BackupService.restoreFromZipFileForTest(
            importPath,
            selection: selection,
            skipPostRestoreMigration: true,
            credentialStore: credentials,
            afterLlmAccountMigrationForTesting: () async {
              throw StateError('simulated process interruption');
            },
          ),
          throwsA(isA<StateError>()),
        );
        expect(await credentials.read(reference), importedSecret);
        BackupService.skipRestoreRollbackForTesting = false;
        await BackupService.recoverInterruptedRestores(
          credentialStore: credentials,
        );
        await prefs.reload();
        expect(prefs.getString('provider_entries'), '[]');
        expect(await credentials.read(reference), previousSecret);
      } finally {
        BackupService.skipRestoreRollbackForTesting = false;
        BackupService.restoreAppDirectoryForTesting = null;
        await importDirectory.delete(recursive: true);
        await appDataDirectory.delete(recursive: true);
      }
    },
  );

  test('retains rollback discovery record when secure cleanup fails', () async {
    const selection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: true,
      pictures: false,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    const reference = 'cleanup-failure-restore-reference';
    const previousSecret = 'sk_cleanup_failure_previous_secret';
    const importedSecret = 'sk_cleanup_failure_imported_secret';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('provider_entries', '[]');
    final baseBackup = await BackupService.buildBackupBytesForTest(
      selection: selection,
    );
    final archive = ZipDecoder().decodeBytes(baseBackup);
    final settingsFile = archive.findFile('settings.json')!;
    final settings = jsonDecode(
      utf8.decode(settingsFile.content as List<int>),
    ) as Map<String, dynamic>;
    settings['provider_entries'] = jsonEncode([
      {
        'id': 'cleanup-failure-restore-entry',
        'type': 'llm',
        'configs': [
          {
            'id': 'cleanup-failure-restore-account',
            'providerName': 'Cleanup failure provider',
            'host': 'https://cleanup-failure.example.test',
            'credentialRef': reference,
            'key': importedSecret,
            'models': [
              {'modelId': 'cleanup-failure-model'},
            ],
          },
        ],
      },
    ]);
    archive.removeFile(settingsFile);
    final encodedSettings = utf8.encode(jsonEncode(settings));
    archive.addFile(
      ArchiveFile('settings.json', encodedSettings.length, encodedSettings),
    );
    final appDataDirectory = await Directory.systemTemp.createTemp(
      'stroom-restore-cleanup-app-data-',
    );
    final importDirectory = await Directory.systemTemp.createTemp(
      'stroom-restore-cleanup-import-',
    );
    final importPath = '${importDirectory.path}/import.zip';
    await File(importPath).writeAsBytes(ZipEncoder().encode(archive));
    final credentials = _BackupCredentialStore()
      ..values[reference] = previousSecret
      ..failedRollbackDeletes = 2;
    BackupService.restoreAppDirectoryForTesting = appDataDirectory.path;
    try {
      await BackupService.restoreFromZipFileForTest(
        importPath,
        selection: selection,
        skipPostRestoreMigration: true,
        credentialStore: credentials,
      );
      expect(await credentials.read(reference), importedSecret);
      expect(
        credentials.values.keys.any(
          (key) => key.startsWith('stroom.backup.restore.rollback.'),
        ),
        isTrue,
      );
      final rollbackDirectories = await appDataDirectory
          .list()
          .where(
            (entity) =>
                entity is Directory &&
                entity.path.contains('.stroom-restore-rollback-'),
          )
          .toList();
      expect(rollbackDirectories, hasLength(1));

      await BackupService.recoverInterruptedRestores(
        credentialStore: credentials,
      );
      expect(
        credentials.values.keys.any(
          (key) => key.startsWith('stroom.backup.restore.rollback.'),
        ),
        isFalse,
      );
      expect(await appDataDirectory.list().toList(), isEmpty);
    } finally {
      BackupService.restoreAppDirectoryForTesting = null;
      await appDataDirectory.delete(recursive: true);
      await importDirectory.delete(recursive: true);
    }
  });

  test('retains rollback manifest when partial journal cleanup fails', () async {
    const selection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: true,
      pictures: false,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    const reference = 'partial-journal-restore-reference';
    const previousSecret = 'sk_partial_journal_previous_secret';
    const importedSecret = 'sk_partial_journal_imported_secret';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('provider_entries', '[]');
    final baseBackup = await BackupService.buildBackupBytesForTest(
      selection: selection,
    );
    final archive = ZipDecoder().decodeBytes(baseBackup);
    final settingsFile = archive.findFile('settings.json')!;
    final settings = jsonDecode(utf8.decode(settingsFile.content as List<int>))
        as Map<String, dynamic>;
    settings['provider_entries'] = jsonEncode([
      {
        'id': 'partial-journal-restore-entry',
        'type': 'llm',
        'configs': [
          {
            'id': 'partial-journal-restore-account',
            'providerName': 'Partial journal provider',
            'host': 'https://partial-journal.example.test',
            'credentialRef': reference,
            'key': importedSecret,
            'models': [
              {'modelId': 'partial-journal-model'},
            ],
          },
        ],
      },
    ]);
    archive.removeFile(settingsFile);
    final encodedSettings = utf8.encode(jsonEncode(settings));
    archive.addFile(
      ArchiveFile('settings.json', encodedSettings.length, encodedSettings),
    );
    final appDataDirectory = await Directory.systemTemp.createTemp(
      'stroom-restore-partial-journal-app-data-',
    );
    final importDirectory = await Directory.systemTemp.createTemp(
      'stroom-restore-partial-journal-import-',
    );
    final importPath = '${importDirectory.path}/import.zip';
    await File(importPath).writeAsBytes(ZipEncoder().encode(archive));
    final credentials = _BackupCredentialStore()
      ..values[reference] = previousSecret
      ..failedRollbackValueWrites = 1
      ..failedRollbackDeletes = 3;
    BackupService.restoreAppDirectoryForTesting = appDataDirectory.path;
    try {
      await expectLater(
        BackupService.restoreFromZipFileForTest(
          importPath,
          selection: selection,
          skipPostRestoreMigration: true,
          credentialStore: credentials,
        ),
        throwsA(isA<StateError>()),
      );
      expect(await credentials.read(reference), previousSecret);
      expect(
        credentials.values.keys.any((key) => key.startsWith(
              'stroom.backup.restore.rollback.',
            )),
        isTrue,
      );
      expect(await appDataDirectory.list().toList(), hasLength(1));
      await prefs.reload();
      expect(prefs.getString('provider_entries'), '[]');

      credentials.failedRollbackDeletes = 0;
      credentials.failedRollbackValueWrites = 0;
      await BackupService.recoverInterruptedRestores(
        credentialStore: credentials,
      );
      expect(
        credentials.values.keys.any((key) => key.startsWith(
              'stroom.backup.restore.rollback.',
            )),
        isFalse,
      );
      expect(await appDataDirectory.list().toList(), isEmpty);
    } finally {
      BackupService.restoreAppDirectoryForTesting = null;
      await appDataDirectory.delete(recursive: true);
      await importDirectory.delete(recursive: true);
    }
  });

  test(
    'rechecks secure credential refs after waiting for the transaction lease',
    () async {
      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: true,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      const reference = 'shared-restore-migration-race-reference';
      const backupSecret = 'sk_preflighted_restore_secret';
      const concurrentSecret = 'sk_concurrent_migration_secret';
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('provider_entries', '[]');
      final baseBackup = await BackupService.buildBackupBytesForTest(
        selection: selection,
      );
      final archive = ZipDecoder().decodeBytes(baseBackup);
      final settingsFile = archive.findFile('settings.json')!;
      final settings = jsonDecode(
        utf8.decode(settingsFile.content as List<int>),
      ) as Map<String, dynamic>;
      settings['provider_entries'] = jsonEncode([
        {
          'id': 'referenced-provider-entry',
          'type': 'llm',
          'configs': [
            {
              'id': 'referenced-provider-config',
              'providerName': 'Shared migration provider',
              'host': 'https://migration-race.example.test',
              'credentialRef': reference,
              'models': [
                {'modelId': 'migration-race-model'},
              ],
            },
          ],
        },
      ]);
      settings['chat_configs'] = jsonEncode([
        {
          'providerName': 'Shared migration provider',
          'host': 'https://migration-race.example.test',
          'key': backupSecret,
          'models': [
            {'modelId': 'migration-race-model'},
          ],
        },
      ]);
      archive.removeFile(settingsFile);
      final encodedSettings = utf8.encode(jsonEncode(settings));
      archive.addFile(
        ArchiveFile('settings.json', encodedSettings.length, encodedSettings),
      );

      final credentials = _RacingCredentialStore(reference, backupSecret);
      final restore = BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(archive)),
        selection: selection,
        skipPostRestoreMigration: true,
        credentialStore: credentials,
      );
      await credentials.preflightReadStarted.future.timeout(
        const Duration(seconds: 2),
      );

      await LlmAccountMigrationService(
        preferences: _SharedPreferencesLlmPreferences(prefs),
        credentialStore: credentials,
      ).migrate(
        sourceProviderEntriesJson: jsonEncode([
          {
            'id': 'concurrent-migration-entry',
            'type': 'llm',
            'configs': [
              {
                'id': 'concurrent-migration-config',
                'providerName': 'Concurrent migration provider',
                'host': 'https://concurrent-migration.example.test',
                'credentialRef': reference,
                'key': concurrentSecret,
                'models': [
                  {'modelId': 'concurrent-model'},
                ],
              },
            ],
          },
        ]),
      );
      credentials.releasePreflightRead.complete();

      await expectLater(restore, throwsA(isA<BackupValidationException>()));
      expect(await credentials.read(reference), concurrentSecret);
    },
  );

  test(
    'rolls back secure credentials when a preference write returns false',
    () async {
      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: true,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      const reference = 'failed-preference-restore-reference';
      const secret = 'sk_failed_preference_restore_secret';
      SharedPreferences.setMockInitialValues({'provider_entries': '[]'});
      final prefs = await SharedPreferences.getInstance();
      final baseBackup = await BackupService.buildBackupBytesForTest(
        selection: selection,
      );
      final archive = ZipDecoder().decodeBytes(baseBackup);
      final settingsFile = archive.findFile('settings.json')!;
      final settings = jsonDecode(
        utf8.decode(settingsFile.content as List<int>),
      ) as Map<String, dynamic>;
      settings['provider_entries'] = jsonEncode([
        {
          'id': 'failed-preference-entry',
          'type': 'llm',
          'configs': [
            {
              'id': 'failed-preference-config',
              'providerName': 'Failed preference provider',
              'host': 'https://failed-preference.example.test',
              'credentialRef': reference,
              'key': secret,
              'models': [
                {'modelId': 'failed-preference-model'},
              ],
            },
          ],
        },
      ]);
      archive.removeFile(settingsFile);
      final encodedSettings = utf8.encode(jsonEncode(settings));
      archive.addFile(
        ArchiveFile('settings.json', encodedSettings.length, encodedSettings),
      );

      final originalStore = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance =
          _RejectProviderEntriesWriteStore({'flutter.provider_entries': '[]'});
      await prefs.reload();
      final credentials = _BackupCredentialStore();
      try {
        await expectLater(
          BackupService.restoreFromBytesForTest(
            Uint8List.fromList(ZipEncoder().encode(archive)),
            selection: selection,
            skipPostRestoreMigration: true,
            credentialStore: credentials,
          ),
          throwsA(isA<StateError>()),
        );
        await prefs.reload();
        expect(prefs.getString('provider_entries'), '[]');
        expect(await credentials.read(reference), isNull);
      } finally {
        SharedPreferencesStorePlatform.instance = originalStore;
        await prefs.reload();
      }
    },
  );

  test(
    'retains staged credentials when preference rollback also fails',
    () async {
      const selection = BackupSelection(
        chatRecordsAndAttachments: false,
        settings: true,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      );
      const reference = 'incomplete-preference-rollback-reference';
      const secret = 'sk_incomplete_preference_rollback_secret';
      SharedPreferences.setMockInitialValues({'provider_entries': '[]'});
      final prefs = await SharedPreferences.getInstance();
      final baseBackup = await BackupService.buildBackupBytesForTest(
        selection: selection,
      );
      final archive = ZipDecoder().decodeBytes(baseBackup);
      final settingsFile = archive.findFile('settings.json')!;
      final settings = jsonDecode(
        utf8.decode(settingsFile.content as List<int>),
      ) as Map<String, dynamic>;
      settings['provider_entries'] = jsonEncode([
        {
          'id': 'incomplete-rollback-entry',
          'type': 'llm',
          'configs': [
            {
              'id': 'incomplete-rollback-config',
              'providerName': 'Incomplete rollback provider',
              'host': 'https://incomplete-rollback.example.test',
              'credentialRef': reference,
              'key': secret,
              'models': [
                {'modelId': 'incomplete-rollback-model'},
              ],
            },
          ],
        },
      ]);
      archive.removeFile(settingsFile);
      final encodedSettings = utf8.encode(jsonEncode(settings));
      archive.addFile(
        ArchiveFile('settings.json', encodedSettings.length, encodedSettings),
      );

      final originalStore = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance =
          _RejectProviderEntriesWriteStore({
            'flutter.provider_entries': '[]',
          }, rejectedProviderEntriesWrites: 2);
      await prefs.reload();
      final credentials = _BackupCredentialStore();
      try {
        await expectLater(
          BackupService.restoreFromBytesForTest(
            Uint8List.fromList(ZipEncoder().encode(archive)),
            selection: selection,
            skipPostRestoreMigration: true,
            credentialStore: credentials,
          ),
          throwsA(isA<StateError>()),
        );
        await prefs.reload();
        expect(prefs.containsKey('provider_entries'), isFalse);
        expect(await credentials.read(reference) == secret, isTrue);
      } finally {
        SharedPreferencesStorePlatform.instance = originalStore;
        await prefs.reload();
      }
    },
  );
}

class _BackupCredentialStore implements LlmCredentialStore {
  final Map<String, String> values = {};
  int failedRollbackDeletes = 0;
  int failedRollbackValueWrites = 0;

  @override
  Future<String?> read(String reference) async => values[reference];

  @override
  Future<void> write(String reference, String secret) async {
    if (reference.startsWith('stroom.backup.restore.rollback.') &&
        !reference.endsWith('.manifest') &&
        failedRollbackValueWrites > 0) {
      failedRollbackValueWrites--;
      throw StateError('injected secure rollback value write failure');
    }
    values[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    if (reference.startsWith('stroom.backup.restore.rollback.') &&
        failedRollbackDeletes > 0) {
      failedRollbackDeletes--;
      throw StateError('injected secure rollback cleanup failure');
    }
    values.remove(reference);
  }
}

class _RacingCredentialStore implements LlmCredentialStore {
  _RacingCredentialStore(this.pausedReference, this.initialSecret);

  final String pausedReference;
  final String initialSecret;
  final preflightReadStarted = Completer<void>();
  final releasePreflightRead = Completer<void>();
  final Map<String, String> values = {};
  var _pauseFirstRead = true;

  @override
  Future<String?> read(String reference) async {
    if (_pauseFirstRead && reference == pausedReference) {
      _pauseFirstRead = false;
      final observedBeforePause = values[reference] ?? initialSecret;
      preflightReadStarted.complete();
      await releasePreflightRead.future;
      return observedBeforePause;
    }
    return values[reference] ?? initialSecret;
  }

  @override
  Future<void> write(String reference, String secret) async {
    values[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    values.remove(reference);
  }
}

class _SharedPreferencesLlmPreferences implements LlmAccountPreferences {
  _SharedPreferencesLlmPreferences(this.preferences);

  final SharedPreferences preferences;

  @override
  Future<String?> getString(String key) async => preferences.getString(key);

  @override
  Future<bool> setString(String key, String value) =>
      preferences.setString(key, value);

  @override
  Future<bool> remove(String key) => preferences.remove(key);
}

class _RejectProviderEntriesWriteStore extends InMemorySharedPreferencesStore {
  _RejectProviderEntriesWriteStore(
    Map<String, Object> values, {
    this.rejectedProviderEntriesWrites = 1,
  }) : super.withData(values);

  int rejectedProviderEntriesWrites;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (valueType == 'String' &&
        key == 'flutter.provider_entries' &&
        rejectedProviderEntriesWrites > 0) {
      rejectedProviderEntriesWrites--;
      return false;
    }
    return super.setValue(valueType, key, value);
  }
}
