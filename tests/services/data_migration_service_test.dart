import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:stroom/services/data_migration_service.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/data_safety_manager.dart';
import 'package:stroom/services/startup_data_validation_unavailable.dart';
import 'package:stroom/services/llm_credential_store.dart';
import 'package:stroom/services/data_integrity_checker.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/snapshot_service.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/utils/web_file_store.dart';

class _IsolatedDocumentsPathProvider extends PathProviderPlatform {
  _IsolatedDocumentsPathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

class _MigrationTestCredentialStore implements LlmCredentialStore {
  final Map<String, String> values = {};
  bool failWrites = false;

  @override
  Future<String?> read(String reference) async => values[reference];

  @override
  Future<void> write(String reference, String secret) async {
    if (failWrites) throw const LlmCredentialStoreException();
    values[reference] = secret;
  }

  @override
  Future<void> delete(String reference) async {
    values.remove(reference);
  }
}

class _BusyConversationDatabaseException extends Fake
    implements sqflite.DatabaseException {
  @override
  int? getResultCode() => 5;

  @override
  String toString() => 'DatabaseException(database is locked)';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory isolatedAppDir;
  late PathProviderPlatform originalPathProvider;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    originalPathProvider = PathProviderPlatform.instance;
    isolatedAppDir = await Directory.systemTemp.createTemp(
      'stroom_data_migration_test_',
    );
    PathProviderPlatform.instance =
        _IsolatedDocumentsPathProvider(isolatedAppDir.path);
    AppStorage.resetCache();
  });

  tearDown(() async {
    DataMigrationService.debugCredentialStoreForTesting = null;
    DataIntegrityChecker.debugConversationCheckForTesting = null;
    DataSafetyManager.debugRestoreLatestSnapshotForTesting = null;
    PathProviderPlatform.instance = originalPathProvider;
    AppStorage.resetCache();
    await isolatedAppDir.delete(recursive: true);
  });

  group('DataMigrationService - legacy global format version', () {
    test('default stored version is 0 (not yet set)', () async {
      final version = await DataMigrationService.getStoredFormatVersion();
      expect(version, equals(0));
    });

    test('returns stored version when previously set', () async {
      await SharedPreferences.getInstance()
          .then((prefs) => prefs.setInt('data_format_version', 1));

      final version = await DataMigrationService.getStoredFormatVersion();
      expect(version, equals(1));
    });
  });

  group('DataMigrationService migration chain validation', () {
    test('accepts the registered contiguous chain and shared media step', () {
      expect(
        () => DataMigrationService.validateMigrationPlanForTesting(
          registrations: const [
            ('settings', 0, true), ('settings', 1, true),
            ('tasks', 0, true), ('tasks', 1, true), ('chat', 0, true),
            ('pictures', 0, false), ('audio', 0, false),
            ('videos', 0, false), ('texts', 0, false),
          ],
          currentVersions: const {
            'settings': 2, 'tasks': 2, 'chat': 1,
            'pictures': 1, 'audio': 1, 'videos': 1, 'texts': 1,
          },
        ),
        returnsNormally,
      );
    });

    test('rejects duplicate step registrations before migration starts', () {
      expect(
        () => DataMigrationService.validateMigrationPlanForTesting(
          registrations: const [('settings', 0, true), ('settings', 0, true)],
          currentVersions: const {'settings': 1},
        ),
        throwsStateError,
      );
    });

    test('rejects missing and skipped migration steps', () {
      expect(
        () => DataMigrationService.validateMigrationPlanForTesting(
          registrations: const [('settings', 0, true), ('settings', 2, true)],
          currentVersions: const {'settings': 3},
        ),
        throwsStateError,
      );
    });

    test('rejects out-of-order transitions and non-shared missing actions', () {
      expect(
        () => DataMigrationService.validateMigrationPlanForTesting(
          registrations: const [('settings', 1, true), ('settings', 0, true)],
          currentVersions: const {'settings': 2},
        ),
        throwsStateError,
      );
      expect(
        () => DataMigrationService.validateMigrationPlanForTesting(
          registrations: const [('settings', 0, false)],
          currentVersions: const {'settings': 1},
        ),
        throwsStateError,
      );
      expect(
        () => DataMigrationService.validateMigrationPlanForTesting(
          registrations: const [('pictures', 0, true)],
          currentVersions: const {'pictures': 1},
        ),
        throwsStateError,
      );
    });
  });

  group('DataMigrationService synthetic migration execution', () {
    const syntheticVersions = {DataParts.settings: 5};

    test('runs a synthetic v0→v5 chain one adjacent transition at a time',
        () async {
      final executed = <int>[];
      await DataMigrationService.executeMigrationPlanForTesting(
        registrations: [
          for (var fromVersion = 0; fromVersion < 5; fromVersion++)
            (DataParts.settings, fromVersion, (prefs) async {
              expect(
                await prefs.getString('synthetic_settings_version'),
                fromVersion == 0 ? null : '$fromVersion',
              );
              executed.add(fromVersion);
              await prefs.setString(
                'synthetic_settings_version',
                '${fromVersion + 1}',
              );
            }),
        ],
        storedVersions: {DataParts.settings: 0},
        currentVersions: syntheticVersions,
      );

      expect(executed, [0, 1, 2, 3, 4]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('synthetic_settings_version'), '5');
    });

    test('a synthetic v3→v5 upgrade skips already completed transitions',
        () async {
      final executed = <int>[];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('synthetic_settings_version', '3');

      await DataMigrationService.executeMigrationPlanForTesting(
        registrations: [
          for (var fromVersion = 0; fromVersion < 5; fromVersion++)
            (DataParts.settings, fromVersion, (migrationPrefs) async {
              expect(fromVersion, greaterThanOrEqualTo(3));
              expect(
                await migrationPrefs.getString('synthetic_settings_version'),
                '$fromVersion',
              );
              executed.add(fromVersion);
              await migrationPrefs.setString(
                'synthetic_settings_version',
                '${fromVersion + 1}',
              );
            }),
        ],
        storedVersions: {DataParts.settings: 3},
        currentVersions: syntheticVersions,
        onlyParts: {DataParts.settings},
      );

      expect(executed, [3, 4]);
      expect(prefs.getString('synthetic_settings_version'), '5');
    });

    test('a synthetic v5 fixture is a no-op', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('synthetic_settings_version', '5');
      var executed = false;

      await DataMigrationService.executeMigrationPlanForTesting(
        registrations: [
          for (var fromVersion = 0; fromVersion < 5; fromVersion++)
            (DataParts.settings, fromVersion, (_) async {
              executed = true;
            }),
        ],
        storedVersions: {DataParts.settings: 5},
        currentVersions: syntheticVersions,
        onlyParts: {DataParts.settings},
      );

      expect(executed, isFalse);
      expect(prefs.getString('synthetic_settings_version'), '5');
    });

    test('shared media v0 runs before its pending v1→v2 step', () async {
      final prefs = await SharedPreferences.getInstance();
      final executed = <String>[];

      await DataMigrationService.executeMigrationPlanForTesting(
        registrations: [
          (DataParts.pictures, 0, null),
          (DataParts.pictures, 1, (migrationPrefs) async {
            expect(
              await migrationPrefs.getString('synthetic_shared_media'),
              'v1',
            );
            executed.add('pictures-v1-v2');
            await migrationPrefs.setString('synthetic_shared_media', 'v2');
          }),
          (DataParts.audio, 0, null),
          (DataParts.videos, 0, null),
          (DataParts.texts, 0, null),
        ],
        storedVersions: {
          DataParts.pictures: 0,
          DataParts.audio: 1,
          DataParts.videos: 1,
          DataParts.texts: 1,
        },
        currentVersions: {
          DataParts.pictures: 2,
          DataParts.audio: 1,
          DataParts.videos: 1,
          DataParts.texts: 1,
        },
        onlyParts: {DataParts.pictures},
        sharedMediaMigration: ({required mediaParts, required removeLegacyTable}) async {
          expect(mediaParts, {DataParts.pictures});
          expect(removeLegacyTable, isTrue);
          executed.add('shared-v0-v1');
          await prefs.setString('synthetic_shared_media', 'v1');
        },
      );

      expect(executed, ['shared-v0-v1', 'pictures-v1-v2']);
      expect(prefs.getString('synthetic_shared_media'), 'v2');
    });
  });

  group('DataMigrationService - per-part versioning', () {
    test('getStoredPartVersions defaults to all zero when never stored',
        () async {
      final stored = await DataMigrationService.getStoredPartVersions();
      for (final part in DataMigrationService.partIds) {
        expect(stored[part], equals(0), reason: 'part $part');
      }
    });

    test('getStoredPartVersions reads stored JSON, missing parts default 0',
        () async {
      SharedPreferences.setMockInitialValues({
        'data_format_versions':
            '{"chat": 1, "settings": 1, "audio": 1, "tasks": 0}',
      });
      final stored = await DataMigrationService.getStoredPartVersions();
      expect(stored[DataMigrationService.partChat], equals(1));
      expect(stored[DataMigrationService.partSettings], equals(1));
      expect(stored[DataMigrationService.partAudio], equals(1));
      expect(stored[DataMigrationService.partTasks], equals(0));
      // JSON 中缺失的部分（如 pictures）按 0 处理 → 需要迁移
      expect(stored[DataMigrationService.partPictures], equals(0));
    });

    test('negative stored versions are treated as the initial version', () async {
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode({
          DataMigrationService.partPictures: -1,
        }),
      });
      final stored = await DataMigrationService.getStoredPartVersions();
      expect(stored[DataMigrationService.partPictures], equals(0));
    });

    test('invalid value type in one part is isolated to that part', () async {
      // 回归：单个部分的值类型错误（如 "chat": "v1"）只让该部分按 0
      // 处理（重新迁移），绝不能导致整个记录作废 —— 否则其他已迁移
      // 部分会被降级重新迁移（一个坏键丢整个记录的旧实现）。
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode({
          DataMigrationService.partChat: 'v1', // 类型错误
          DataMigrationService.partSettings:
              DataParts.currentVersions[DataParts.settings],
          DataMigrationService.partPictures: 1,
          DataMigrationService.partAudio: 1,
          DataMigrationService.partVideos: 1,
          DataMigrationService.partTexts: 1,
          DataMigrationService.partTasks:
              DataParts.currentVersions[DataParts.tasks],
          DataMigrationService.partAnki: 0,
          DataMigrationService.partBrowserCookies: 0,
        }),
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'messages': [
              {
                'role': 'assistant',
                'content': 'hi',
                'reasoningSections': ['think'],
                'textSections': ['answer'],
                'toolCalls': [],
              },
            ],
          },
        ]),
        'provider_entries': jsonEncode([
          {'id': 'p1', 'type': 'llm', 'name': 'P1', 'configs': []},
        ]),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      // 值损坏的 chat 部分按 0 处理并迁移到当前版本。
      final stored = await DataMigrationService.getStoredPartVersions();
      expect(stored[DataMigrationService.partChat], equals(1),
          reason: '值类型损坏的部分按 0 处理并重新迁移');
      // 值正常的 settings 部分保持原记录，不被降级或重迁。
      expect(stored[DataMigrationService.partSettings],
          DataParts.currentVersions[DataParts.settings]);
      // 记录整体未损坏：不应产生隔离 key。
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs
            .getKeys()
            .where((k) => k.startsWith('data_format_versions_corrupt_')),
        isEmpty,
        reason: '逐键防御下整个记录没有被当作损坏处理',
      );
    });

    test('non-object data_format_versions is quarantined and rebuilt',
        () async {
      // 回归：版本记录可解析但不是对象（如数组/标量）时，与解析失败
      // 同样处理 —— 先隔离损坏现场，再从旧全局版本/v0 展开重建。
      SharedPreferences.setMockInitialValues({
        'data_format_versions': '[1, 2, 3]',
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      final prefs = await SharedPreferences.getInstance();
      final corruptKeys = prefs
          .getKeys()
          .where((k) => k.startsWith('data_format_versions_corrupt_'))
          .toList();
      expect(corruptKeys, isNotEmpty, reason: '非对象记录必须被隔离保留');
      expect(corruptKeys.any((k) => prefs.getString(k) == '[1, 2, 3]'), isTrue);
      await _expectAllPartsCurrent();
    });

    test('legacy v3 migrates stable identities and retires the global key',
        () async {
      // 回归：现有最新用户（旧全局 v3）升级到 per-part 机制时
      // 仍需执行后来新增的 settings v2 / tasks v1 迁移。
      SharedPreferences.setMockInitialValues({
        'data_format_version': 3,
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'messages': [
              {'role': 'assistant', 'content': 'hi', 'blocks': []},
            ],
          },
        ]),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);
      expect(result.restartRequired, isTrue);

      // 展开的 per-part 版本已落盘，旧 key 退役。
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('data_format_version'), isFalse,
          reason: '旧全局 key 必须被移除，避免双源版本记录');
      await _expectAllPartsCurrent();
    });

    test('legacy v2 migrates chat blocks and stable identities', () async {
      // 回归：旧全局 v2 只说明 chat 部分（v3 引入的 blocks）未迁移；
      // 不重复旧的 settings v0 / media 迁移，新增身份迁移仍执行。
      SharedPreferences.setMockInitialValues({
        'data_format_version': 2,
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'messages': [
              {
                'role': 'assistant',
                'content': 'hi',
                'reasoningSections': ['think'],
                'textSections': ['answer'],
                'toolCalls': [],
                'toolCallRoundStarts': [0],
              },
            ],
          },
        ]),
        'provider_entries': jsonEncode([
          {'id': 'p1', 'type': 'llm', 'name': 'P1', 'configs': []},
        ]),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      // chat 部分迁移完成：assistant 消息获得了 blocks。
      final prefs = await SharedPreferences.getInstance();
      final conversations =
          jsonDecode(prefs.getString('conversations')!) as List;
      final message = (conversations[0] as Map)['messages'][0] as Map;
      expect(message.containsKey('blocks'), isTrue,
          reason: 'chat 部分必须执行 v0→v1（blocks）迁移');

      // settings 数据原样保留（未重复迁移）。
      final providerEntries =
          jsonDecode(prefs.getString('provider_entries')!) as List;
      expect(providerEntries, hasLength(1));

      await _expectAllPartsCurrent();
    });

    test('legacy v1 migrates chat + media parts, settings not repeated',
        () async {
      final originalProviderEntries = jsonEncode([
        {
          'id': 'p1',
          'type': 'llm',
          'name': 'P1',
          'configs': [
            {
              'providerName': 'Provider',
              'host': 'https://provider.example.test',
              'key': '',
              'models': [
                {'name': 'Model', 'modelId': 'model-a'},
              ],
            },
          ],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'data_format_version': 1,
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'messages': [
              {
                'role': 'assistant',
                'content': 'hi',
                'reasoningSections': ['think'],
                'textSections': ['answer'],
                'toolCalls': [],
              },
            ],
          },
        ]),
        'provider_entries': originalProviderEntries,
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      final prefs = await SharedPreferences.getInstance();
      // chat 迁移执行。
      final conversations =
          jsonDecode(prefs.getString('conversations')!) as List;
      final message = (conversations[0] as Map)['messages'][0] as Map;
      expect(message.containsKey('blocks'), isTrue);
      // Settings v1→v2 assigns stable model IDs with credential migration.
      final providerEntries =
          jsonDecode(prefs.getString('provider_entries')!) as List;
      expect(providerEntries, hasLength(1));
      final migratedConfig = (((providerEntries.single as Map)['configs']
              as List)
          .single as Map);
      expect(migratedConfig['models'][0]['id'], isA<String>(),
          reason: 'stable model IDs commit with the secure account migration');
      // media 迁移执行（legacy folders 表被清理，JSON 模式下无 legacy key）。
      final stored = await DataMigrationService.getStoredPartVersions();
      expect(stored[DataMigrationService.partPictures], equals(1));
      expect(stored[DataMigrationService.partAudio], equals(1));

      await _expectAllPartsCurrent();
    });

    test('legacy v0 performs full migration (chat_configs → provider_entries)',
        () async {
      // 回归：最老的数据（无任何版本标记）必须走完全量迁移链。
      final credentials = _MigrationTestCredentialStore();
      DataMigrationService.debugCredentialStoreForTesting = credentials;
      SharedPreferences.setMockInitialValues({
        'data_format_version': 0,
        'chat_configs': jsonEncode([
          {
            'providerName': 'Old',
            'host': '',
            'key': 'legacy-secret',
            'models': [
              {'modelId': 'm1', 'temperature': 0.5},
            ],
          },
        ]),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      final prefs = await SharedPreferences.getInstance();
      // settings 部分迁移：chat_configs → provider_entries。
      expect(prefs.getString('provider_entries'), isNotNull);
      expect(prefs.containsKey('chat_configs'), isFalse);
      final providerEntries =
          jsonDecode(prefs.getString('provider_entries')!) as List;
      final config = (((providerEntries.single as Map)['configs'] as List)
          .single as Map);
      expect(config.containsKey('key'), isFalse);
      expect(config['credentialRef'], isA<String>());
      expect(credentials.values[config['credentialRef']], 'legacy-secret');
      final model = (config['models'] as List).single as Map;
      expect(model['id'], isA<String>(),
          reason: 'the later settings v1→v2 step must run after v0→v1');
      await _expectAllPartsCurrent();

      // Re-entering startup with the final version recorded is a no-op and
      // must preserve the result of every accumulated adjacent step.
      final migratedEntries = prefs.getString('provider_entries');
      final repeated = await DataMigrationService.checkAndMigrate();
      expect(repeated.needsMigration, isFalse);
      expect(prefs.getString('provider_entries'), migratedEntries);
      expect(credentials.values[config['credentialRef']], 'legacy-secret');

      // A previous release may have stopped after settings v0→v1. Starting
      // from that persisted representation and running the pending v1→v2 step
      // must produce the same current data as the direct v0→v2 upgrade above.
      final stagedCredentials = _MigrationTestCredentialStore();
      DataMigrationService.debugCredentialStoreForTesting = stagedCredentials;
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode({
          ...DataParts.currentVersions,
          DataMigrationService.partSettings: 1,
        }),
        'provider_entries': jsonEncode([
          {
            'id': 'migrated_llm',
            'type': 'llm',
            'name': 'LLM供应商',
            'configs': [
              {
                'providerName': 'Old',
                'host': '',
                'key': 'legacy-secret',
                'models': [
                  {
                    'name': 'm1',
                    'modelId': 'm1',
                    'supportStream': true,
                    'typeConfig': {'temperature': 0.5},
                  },
                ],
              },
            ],
          },
        ]),
      });
      await DataMigrationService.migrateDataFormatIfNeeded();
      final stagedPrefs = await SharedPreferences.getInstance();
      final stagedEntries =
          jsonDecode(stagedPrefs.getString('provider_entries')!) as List;
      expect(
        stagedEntries,
        jsonDecode(migratedEntries!),
        reason: 'batched and split adjacent upgrades must be equivalent',
      );
      final stagedConfig =
          ((stagedEntries.single as Map)['configs'] as List).single as Map;
      expect(
        stagedCredentials.values[stagedConfig['credentialRef']],
        'legacy-secret',
        reason: 'the staged upgrade must also commit the inline secret',
      );

      await _expectAllPartsCurrent();
    });

    test('media migration actually migrates legacy shared folders', () async {
      // 回归：media 部分的迁移接线必须真正执行物理迁移（共享 folders
      // → per-type 文件夹表），而不是只提升版本记账 —— 否则误删
      // media 迁移分支时测试依然通过（review 发现的问题）。
      // 播种 v1 时代的 JSON 数据：带 legacy 共享 folders 键。
      final legacyWebData = <String, dynamic>{
        'image_records': <Map<String, dynamic>>[],
        'audio_records': <Map<String, dynamic>>[],
        'video_records': <Map<String, dynamic>>[],
        'text_records': <Map<String, dynamic>>[],
        'folders': <String>['legacy_folder', 'shared_folder'],
        'text_folders': <String>[],
        'audio_folders': <String>[],
        'image_folders': <String>[],
        'video_folders': <String>[],
      };
      await WebFileStore.write(
        'manifest_database_data',
        utf8Encode(jsonEncode(legacyWebData)),
      );

      SharedPreferences.setMockInitialValues({
        'data_format_version': 1, // settings 已迁移，media/chat 落后
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      // legacy folders 被复制到全部四个 per-type 文件夹表。
      for (final recordTable in [
        ManifestTables.textRecords,
        ManifestTables.audioRecords,
        ManifestTables.imageRecords,
        ManifestTables.videoRecords,
      ]) {
        final folders =
            await ManifestDatabase.getAllFolders(recordTable: recordTable);
        expect(folders, containsAll(['legacy_folder', 'shared_folder']),
            reason: '$recordTable 必须获得 legacy folders');
      }
      // legacy key 被移除。
      final raw = await WebFileStore.read('manifest_database_data');
      final data = jsonDecode(utf8.decode(raw!)) as Map<String, dynamic>;
      expect(data.containsKey('folders'), isFalse,
          reason: '迁移后 legacy 共享 folders 键必须被移除');

      await _expectAllPartsCurrent();
    });

    test('restored negative media versions still run the shared migration',
        () async {
      await WebFileStore.write(
        'manifest_database_data',
        utf8Encode(jsonEncode({
          'image_records': <Map<String, dynamic>>[],
          'audio_records': <Map<String, dynamic>>[],
          'video_records': <Map<String, dynamic>>[],
          'text_records': <Map<String, dynamic>>[],
          'folders': <String>['legacy_folder'],
          'text_folders': <String>[],
          'audio_folders': <String>[],
          'image_folders': <String>[],
          'video_folders': <String>[],
        })),
      );

      await DataMigrationService.migrateDataFormatIfNeeded(
        onlyParts: {DataMigrationService.partPictures},
        restoredPartVersions: {DataMigrationService.partPictures: -1},
      );

      final imageFolders = await ManifestDatabase.getAllFolders(
        recordTable: ManifestTables.imageRecords,
      );
      expect(imageFolders, contains('legacy_folder'));
    });

    test('migration does NOT downgrade parts with future versions', () async {
      // 回归：某部分存储版本高于当前版本（未来版本迁移后回滚到本构建）
      // 时，迁移其他落后部分不得把超前部分降级 —— 否则回滚再升级会
      // 对已迁移数据重复执行迁移。
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode({
          DataMigrationService.partChat: 0,
          DataMigrationService.partSettings: 5, // 超前（未来版本）
          DataMigrationService.partPictures: 1,
          DataMigrationService.partAudio: 1,
          DataMigrationService.partVideos: 1,
          DataMigrationService.partTexts: 1,
          DataMigrationService.partTasks: 0,
          DataMigrationService.partAnki: 0,
          DataMigrationService.partBrowserCookies: 0,
        }),
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'messages': [
              {
                'role': 'assistant',
                'content': 'hi',
                'reasoningSections': ['think'],
                'textSections': ['answer'],
                'toolCalls': [],
              },
            ],
          },
        ]),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      final stored = await DataMigrationService.getStoredPartVersions();
      expect(stored[DataMigrationService.partChat], equals(1),
          reason: '落后的 chat 部分被迁移到当前版本');
      expect(stored[DataMigrationService.partSettings], equals(5),
          reason: '超前的 settings 部分必须保持原值，绝不降级');
    });

    test(
        'corrupt data_format_versions is quarantined, not silently overwritten',
        () async {
      // 回归：版本记录本身损坏（JSON 解析失败）时，必须按项目
      // 「先隔离再覆盖」的约定保留损坏现场，再重新展开迁移 ——
      // 否则损坏证据被静默销毁，无法排查。
      SharedPreferences.setMockInitialValues({
        'data_format_versions': 'not-json{{{',
        'conversations': jsonEncode([]),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      final prefs = await SharedPreferences.getInstance();
      final corruptKeys = prefs
          .getKeys()
          .where((k) => k.startsWith('data_format_versions_corrupt_'))
          .toList();
      expect(corruptKeys, isNotEmpty, reason: '损坏现场必须保留在带时间戳的隔离 key 中');
      expect(
          corruptKeys.any((k) => prefs.getString(k) == 'not-json{{{'), isTrue);
      await _expectAllPartsCurrent();
    });

    test('all parts current in per-part JSON → no migration', () async {
      SharedPreferences.setMockInitialValues({
        'data_format_versions':
            jsonEncode(DataMigrationService.currentPartVersions),
        'conversations': jsonEncode([]),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isFalse);
      expect(result.restartRequired, isFalse);
    });

    test('only the outdated part migrates when per-part JSON is stale',
        () async {
      // 回归：per-part 机制下，单个部分的迁移失败/落后不应波及其他部分
      // —— 只重试落后的部分，已是最新的部分原样保留。
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode({
          DataMigrationService.partChat: 0,
          DataMigrationService.partSettings:
              DataParts.currentVersions[DataParts.settings],
          DataMigrationService.partPictures: 1,
          DataMigrationService.partAudio: 1,
          DataMigrationService.partVideos: 1,
          DataMigrationService.partTexts: 1,
          DataMigrationService.partTasks:
              DataParts.currentVersions[DataParts.tasks],
          DataMigrationService.partAnki: 0,
          DataMigrationService.partBrowserCookies: 0,
        }),
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'messages': [
              {
                'role': 'assistant',
                'content': 'hi',
                'reasoningSections': ['think'],
                'textSections': ['answer'],
                'toolCalls': [],
              },
            ],
          },
        ]),
        'provider_entries': jsonEncode([
          {'id': 'p1', 'type': 'llm', 'name': 'P1', 'configs': []},
        ]),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      final prefs = await SharedPreferences.getInstance();
      final conversations =
          jsonDecode(prefs.getString('conversations')!) as List;
      final message = (conversations[0] as Map)['messages'][0] as Map;
      expect(message.containsKey('blocks'), isTrue, reason: '落后的 chat 部分必须迁移');

      await _expectAllPartsCurrent();
    });

    test('both keys present → per-part wins, legacy key removed', () async {
      // 回滚再升级场景：旧版应用把旧 key 写回 3，但 per-part 记录
      // 显示某部分落后 —— per-part 是唯一事实来源，旧 key 被忽略并清理。
      SharedPreferences.setMockInitialValues({
        'data_format_version': 3,
        'data_format_versions': jsonEncode({
          DataMigrationService.partChat: 0,
          DataMigrationService.partSettings: 1,
          DataMigrationService.partPictures: 1,
          DataMigrationService.partAudio: 1,
          DataMigrationService.partVideos: 1,
          DataMigrationService.partTexts: 1,
          DataMigrationService.partTasks: 0,
          DataMigrationService.partAnki: 0,
          DataMigrationService.partBrowserCookies: 0,
        }),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue,
          reason: 'per-part 记录显示 chat 落后，不能因旧 key=3 而跳过');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('data_format_version'), isFalse,
          reason: '旧 key 必须清理，避免误导');
      await _expectAllPartsCurrent();
    });

    test('structural failure in chat part does NOT bump versions', () async {
      // 回归（延续旧 v2→v3 哲学）：结构性迁移失败（JSON 无法解析）时
      // 版本不得提升 —— 否则数据永久停留在"假成功"且永远不会重试。
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode({
          DataMigrationService.partChat: 0,
          DataMigrationService.partSettings: 1,
          DataMigrationService.partPictures: 1,
          DataMigrationService.partAudio: 1,
          DataMigrationService.partVideos: 1,
          DataMigrationService.partTexts: 1,
          DataMigrationService.partTasks: 0,
          DataMigrationService.partAnki: 0,
          DataMigrationService.partBrowserCookies: 0,
        }),
        'conversations': 'not-json{{{',
      });

      await expectLater(
        DataMigrationService.checkAndMigrate(),
        throwsA(anything),
      );

      final stored = await DataMigrationService.getStoredPartVersions();
      expect(stored[DataMigrationService.partChat], equals(0),
          reason: '失败的 chat 部分版本不得提升，下次启动自动重试');
      expect(stored[DataMigrationService.partSettings], equals(1),
          reason: '其他部分保持原记录');
    });
  });

  group('DataMigrationService - checkAndMigrate', () {
    test('no migration needed when every part version is newer than current',
        () async {
      // 超前部分保持不变，不重复迁移或降低版本。
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'data_format_versions',
          jsonEncode({
            for (final part in DataParts.all)
              part: DataParts.currentVersions[part]! + 1
          }));

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isFalse);
      expect(result.restartRequired, isFalse);

      final stored = await DataMigrationService.getStoredPartVersions();
      for (final part in DataParts.all) {
        expect(stored[part], DataParts.currentVersions[part]! + 1);
      }
    });

    test('migration needed when no version stored', () async {
      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);
      expect(result.restartRequired, isTrue);

      // After migration, per-part versions should all be current
      await _expectAllPartsCurrent();
    });

    test('subsequent call does not need migration', () async {
      // First migration
      final result1 = await DataMigrationService.checkAndMigrate();
      expect(result1.needsMigration, isTrue);

      // Second call - should not need migration
      final result2 = await DataMigrationService.checkAndMigrate();
      expect(result2.needsMigration, isFalse);
    });

    test('does NOT run conversation recovery on every startup', () async {
      // Set up: version matches, no migration needed
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'data_format_versions', jsonEncode(DataParts.currentVersions));

      // Even if conversations_bak exists from old sessions,
      // checkAndMigrate should NOT touch it (no recovery on startup)
      await prefs.setString(
          'conversations_bak',
          jsonEncode([
            {'id': 'old', 'messages': []},
          ]));

      // This should only check version and return false
      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isFalse);

      // conversations_bak should still exist (not touched by migration code)
      expect(prefs.getString('conversations_bak'), isNotNull);
    });

    test('migration snapshot is created in private snapshots directory',
        () async {
      // 迁移前快照现在是私有目录结构化快照（不再写外部 AutoBackups）
      final snapDir = await SnapshotService.snapshotsDir;

      // Clean any existing snapshots
      if (await snapDir.exists()) {
        await snapDir.delete(recursive: true);
      }

      await DataMigrationService.checkAndMigrate();

      // Private snapshots dir should exist with at least one ZIP file
      expect(await snapDir.exists(), isTrue);
      final entries = await snapDir.list().toList();
      final zips = entries
          .whereType<File>()
          .where((f) => f.path.endsWith('.zip'))
          .toList();
      expect(zips.length, greaterThan(0));

      // Cleanup after test
      if (await snapDir.exists()) {
        await snapDir.delete(recursive: true);
      }
    });
  });

  group('DataMigrationService - migrateDataFormatIfNeeded', () {
    test('returns needsMigration=false when version matches current', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'data_format_versions', jsonEncode(DataParts.currentVersions));

      final result = await DataMigrationService.migrateDataFormatIfNeeded();
      expect(result.needsMigration, isFalse);
    });

    test('returns needsMigration=false when version is newer', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'data_format_versions',
          jsonEncode({
            for (final part in DataParts.all)
              part: DataParts.currentVersions[part]! + 1
          }));

      final result = await DataMigrationService.migrateDataFormatIfNeeded();
      expect(result.needsMigration, isFalse);
    });

    test('performs migration when version is stale', () async {
      // No version set (defaults to 0)
      final result = await DataMigrationService.migrateDataFormatIfNeeded();
      expect(result.needsMigration, isTrue);

      // Per-part versions should all be current
      await _expectAllPartsCurrent();
    });
  });

  group('DataMigrationService - corrupt provider_entries quarantine', () {
    test('non-list provider_entries is quarantined and reset to empty list',
        () async {
      // 顶层损坏（provider_entries 不是数组）：旧代码 `as List` 强转
      // TypeError 静默中断修复，版本号仍被提升 → ProviderEntry 解析
      // 继续闪退、错误边界重试永远失败。现在应隔离并重置。
      SharedPreferences.setMockInitialValues({
        'data_format_version': 0,
        'provider_entries': '{"not": "an array"}',
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('provider_entries'), '[]',
          reason: '损坏数据必须被隔离，应用才能正常启动');
      final corruptKeys = prefs
          .getKeys()
          .where((k) => k.startsWith('provider_entries_corrupt_'))
          .toList();
      expect(corruptKeys, isNotEmpty, reason: '损坏数据必须保留在带时间戳的隔离 key 中');
      expect(
        corruptKeys.any((k) => prefs.getString(k) == '{"not": "an array"}'),
        isTrue,
      );
      await _expectAllPartsCurrent();
    });

    test(
        'corrupt provider_entries is quarantined even when chat_configs '
        'triggers an overwrite', () async {
      // 回归：migrateOldChatConfigs 在 chat_configs 存在时会重写
      // provider_entries —— 若此时现有数据已损坏（非数组），旧代码
      // 会直接覆盖销毁损坏现场（后续隔离逻辑永远触发不到）。
      SharedPreferences.setMockInitialValues({
        'data_format_version': 0,
        'provider_entries': '{"not": "an array"}',
        'chat_configs': jsonEncode([
          {
            'providerName': 'Old',
            'host': '',
            'key': '',
            'models': [
              {'modelId': 'm1', 'temperature': 0.5},
            ],
          },
        ]),
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      final prefs = await SharedPreferences.getInstance();
      // 损坏现场必须被保留在隔离 key 中，而不是被迁移写入覆盖。
      final corruptKeys = prefs
          .getKeys()
          .where((k) => k.startsWith('provider_entries_corrupt_'))
          .toList();
      expect(corruptKeys, isNotEmpty, reason: '迁移覆盖前必须隔离原始损坏数据');
      expect(
        corruptKeys.any((k) => prefs.getString(k) == '{"not": "an array"}'),
        isTrue,
      );
      // 迁移结果正常写入（migrated_llm 条目）。
      final entries = jsonDecode(prefs.getString('provider_entries')!) as List;
      expect(entries, isNotEmpty);
      await _expectAllPartsCurrent();
    });

    test('quarantine pruning keeps only the 3 newest corrupt backups',
        () async {
      // 回归：隔离数据使用带时间戳的 key 且只保留最近 3 份。
      // 旧固定 key 会被下一次隔离覆盖，丢失前一份损坏证据。
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final oldKeys = List.generate(
        5,
        (index) =>
            'provider_entries_corrupt_${nowMs - (index + 1) * Duration(days: 1).inMilliseconds}',
      );
      SharedPreferences.setMockInitialValues({
        'data_format_version': 0,
        'provider_entries': '{"not": "an array"}',
        for (var index = 0; index < oldKeys.length; index++)
          oldKeys[index]: '{"old": ${index + 1}}',
      });

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);

      final prefs = await SharedPreferences.getInstance();
      final corruptKeys = prefs
          .getKeys()
          .where((k) => k.startsWith('provider_entries_corrupt_'))
          .toList()
        ..sort();
      // 旧的 5 份 + 本次新隔离的 1 份 = 6 份，裁剪后只保留 3 份。
      expect(corruptKeys, hasLength(3), reason: '只保留最近的 3 份隔离备份');
      // 保留最近的两份旧数据与本次隔离的新数据，结果不依赖固定日期。
      expect(corruptKeys, contains(oldKeys[0]));
      expect(corruptKeys, contains(oldKeys[1]));
      expect(corruptKeys, isNot(contains(oldKeys[2])));
      expect(corruptKeys, isNot(contains(oldKeys[3])));
      expect(corruptKeys, isNot(contains(oldKeys[4])));
      expect(prefs.getString(corruptKeys.last), '{"not": "an array"}',
          reason: '本次新隔离的备份必须被保留');
    });
  });

  group('DataMigrationService - v2→v3 defensive migration', () {
    test('corrupt tool call entries are skipped, migration still completes',
        () async {
      SharedPreferences.setMockInitialValues({
        'data_format_version': 2,
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'title': 't',
            'messages': [
              {
                'role': 'assistant',
                'content': 'hi',
                'reasoningSections': ['think'],
                'toolCalls': ['not-a-map'], // 损坏条目：跳过而非中断
                'toolCallRoundStarts': [0],
              },
              {
                'role': 'user',
                'content': 'hello',
              },
            ],
          },
        ]),
      });
      final result = await DataMigrationService.migrateDataFormatIfNeeded();
      expect(result.needsMigration, isTrue);
      await _expectAllPartsCurrent();
    });

    test('non-Map message entries are skipped, migration still completes',
        () async {
      SharedPreferences.setMockInitialValues({
        'data_format_version': 2,
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'title': 't',
            'messages': [
              'garbage-string', // 非 Map 消息：跳过而非结构性错误
              {
                'role': 'assistant',
                'content': 'hi',
                'reasoningSections': ['think'],
              },
            ],
          },
        ]),
      });
      final result = await DataMigrationService.migrateDataFormatIfNeeded();
      expect(result.needsMigration, isTrue);
      await _expectAllPartsCurrent();
    });

    test('structural failure (invalid JSON) does NOT bump the version',
        () async {
      SharedPreferences.setMockInitialValues({
        'data_format_version': 2,
        'conversations': 'not-json{{{',
      });
      await expectLater(
        DataMigrationService.migrateDataFormatIfNeeded(),
        throwsA(anything),
      );
      // 版本不提升 → 下次启动自动重试（而非"假成功"永久跳过）
      final stored = await DataMigrationService.getStoredPartVersions();
      expect(stored[DataMigrationService.partChat], equals(0),
          reason: '失败的 chat 部分版本不得提升');
      expect(stored[DataMigrationService.partSettings], equals(1),
          reason: '其他部分保持展开后的版本记录');
    });

    test('decodable-but-non-array conversations is quarantined, not rethrown',
        () async {
      // 回归：conversations 是可解析但不是数组（对象/标量）时，旧代码
      // `as List` 强转抛 TypeError 被误判为「结构性错误」上抛 → 版本号
      // 永不提升、每次启动都重复迁移与备份。现在应隔离并重置。
      SharedPreferences.setMockInitialValues({
        'data_format_version': 2,
        'conversations': '{"not": "an array"}',
      });

      final result = await DataMigrationService.migrateDataFormatIfNeeded();
      expect(result.needsMigration, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('conversations'), '[]');
      final corruptKeys = prefs
          .getKeys()
          .where((k) => k.startsWith('conversations_corrupt_'))
          .toList();
      expect(corruptKeys, isNotEmpty, reason: '原始损坏数据必须保留在隔离 key 中');
      expect(
        corruptKeys.any((k) => prefs.getString(k) == '{"not": "an array"}'),
        isTrue,
      );
      // 版本正常提升（不再无限重试迁移）。
      await _expectAllPartsCurrent();
    });
  });

  group('DataMigrationService - post-migration validation freeze', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'data_format_versions': '{"chat":0,"settings":0}',
        'conversations': '[{"id":"pre_migration_conv"}]',
      });
      ManifestDatabase.enableTestMode();
      AppStorage.resetCache();
      // 清理上一个用例可能残留的坏任务文件（迁移后校验会扫描它们）
      final appDir = await AppStorage.directory;
      final badTasks = File(p.join(appDir, 'synthesis', 'tasks.json'));
      if (await badTasks.exists()) await badTasks.delete();
    });

    tearDown(() async {
      AppLogService.reset();
      DataIntegrityChecker.debugConversationCheckForTesting = null;
      // 清理冻结状态、快照与坏任务文件，避免影响其他测试
      final appDir = await AppStorage.directory;
      final stateFile = File(p.join(appDir, DataSafetyManager.stateFileName));
      if (await stateFile.exists()) await stateFile.delete();
      final snapDir = await SnapshotService.snapshotsDir;
      if (await snapDir.exists()) await snapDir.delete(recursive: true);
      final badTasks = File(p.join(appDir, 'synthesis', 'tasks.json'));
      if (await badTasks.exists()) await badTasks.delete();
    });

    test(
        'migration with corrupt post-migration data restores pre-migration '
        'snapshot and freezes', () async {
      AppLogService.reset();
      final migrationLogs = <String>[];
      AppLogService.debugLogObserverForTesting = (_, source, message) {
        if (source == 'DataMigrationService') migrationLogs.add(message);
      };
      DataIntegrityChecker.debugConversationCheckForTesting = () async {
        throw StateError('repository unavailable');
      };
      // 模拟"迁移代码产出校验不过的数据"：迁移前把任务文件写坏 ——
      // 迁移本身不动 tasks.json，迁移后完整性校验必然失败。
      final appDir = await AppStorage.directory;
      final badTasks = File(p.join(appDir, 'synthesis', 'tasks.json'));
      await badTasks.create(recursive: true);
      await badTasks.writeAsString('{broken');

      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isFalse);

      // 已冻结并记录失败迁移
      final status = await DataSafetyManager.loadStatus();
      expect(status.state, DataSafetyState.frozen);
      expect(status.failedMigration, isNotNull);
      expect(status.preMigrationDataSafe, isTrue);

      // 恢复的是迁移前快照：conversations 回到快照内容
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('conversations'), contains('pre_migration_conv'),
          reason: '迁移失败后应恢复迁移前快照的数据');

      // 关键：恢复后不重跑迁移 —— 版本记录保持快照中的旧值（chat=0），
      // 用户回退旧版应用可正常使用（旧版读到旧版本记录，哨兵不拦截）。
      final stored = await DataMigrationService.getStoredPartVersions();
      expect(stored['chat'], equals(0), reason: '恢复后版本记录必须保持迁移前旧值（不能重新迁移）');
      expect(stored['settings'], equals(0),
          reason: 'failed post-migration readiness must not advance settings');
      expect(stored['tasks'], equals(0),
          reason: 'failed post-migration readiness must not advance tasks');
      expect(
        migrationLogs.where((message) => message.startsWith('数据格式迁移成功:')),
        isEmpty,
        reason: 'Do not report migration success before post-migration checks pass.',
      );
    });

    test('corrupt startup migration restores previous secure credentials',
        () async {
      final versions = Map<String, int>.of(DataParts.currentVersions)
        ..[DataParts.settings] = 1;
      const originalEntries = '[{"id":"provider","type":"llm",'
          '"name":"Provider","configs":['
          '{"id":"config-existing","providerName":"Existing",'
          '"key":"replacement-secret","models":[]},'
          '{"id":"config-new","providerName":"New",'
          '"key":"new-secret","models":[]}]}]';
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode(versions),
        'provider_entries': originalEntries,
        'conversations': '[]',
      });
      final credentials = _MigrationTestCredentialStore()
        ..values['stroom.llm.credential.config-existing'] = 'old-secret';
      DataMigrationService.debugCredentialStoreForTesting = credentials;
      DataIntegrityChecker.debugConversationCheckForTesting = () async {
        throw StateError('conversation repository busy');
      };
      final appDir = await AppStorage.directory;
      final badTasks = File(p.join(appDir, 'synthesis', 'tasks.json'));
      await badTasks.create(recursive: true);
      await badTasks.writeAsString('{broken');

      final result = await DataMigrationService.checkAndMigrate();

      expect(result.needsMigration, isFalse);
      expect(
        credentials.values,
        {'stroom.llm.credential.config-existing': 'old-secret'},
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('provider_entries'), originalEntries);
      expect(
        (jsonDecode(prefs.getString('data_format_versions')!) as Map)[
          DataParts.settings
        ],
        1,
      );
      final status = await DataSafetyManager.loadStatus();
      expect(status.isFrozen, isTrue);
      expect(status.preMigrationDataSafe, isTrue);
      await badTasks.delete();
    });

    test('failed preference recovery keeps migrated secure credentials',
        () async {
      final versions = Map<String, int>.of(DataParts.currentVersions)
        ..[DataParts.settings] = 1;
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode(versions),
        'provider_entries': '[{"id":"provider","type":"llm",'
            '"name":"Provider","configs":['
            '{"id":"config-existing","providerName":"Existing",'
            '"key":"replacement-secret","models":[]},'
            '{"id":"config-new","providerName":"New",'
            '"key":"new-secret","models":[]}]}]',
        'conversations': '[]',
      });
      final credentials = _MigrationTestCredentialStore()
        ..values['stroom.llm.credential.config-existing'] = 'old-secret';
      DataMigrationService.debugCredentialStoreForTesting = credentials;
      DataSafetyManager.debugRestoreLatestSnapshotForTesting = () async => false;
      final appDir = await AppStorage.directory;
      final badTasks = File(p.join(appDir, 'synthesis', 'tasks.json'));
      await badTasks.create(recursive: true);
      await badTasks.writeAsString('{broken');

      await DataMigrationService.checkAndMigrate();

      expect(
        credentials.values,
        {
          'stroom.llm.credential.config-existing': 'replacement-secret',
          'stroom.llm.credential.config-new': 'new-secret',
        },
      );
      final status = await DataSafetyManager.loadStatus();
      expect(status.isFrozen, isTrue);
      expect(status.preMigrationDataSafe, isFalse);
      await badTasks.delete();
    });

    test('clean post-migration data does not freeze', () async {
      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);
      final status = await DataSafetyManager.loadStatus();
      expect(status.state, isNot(DataSafetyState.frozen));
    });

    test('settings version waits for secure credential migration and retries',
        () async {
      final versions = Map<String, int>.of(DataParts.currentVersions)
        ..[DataParts.settings] = 1;
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode(versions),
        'conversations': '[]',
        'provider_entries': jsonEncode([
          {
            'id': 'provider',
            'type': 'llm',
            'name': 'Provider',
            'configs': [
              {
                'id': 'config',
                'providerName': 'Provider',
                'host': 'https://provider.example.test',
                'key': 'secret-value',
                'models': [
                  {'name': 'Model', 'modelId': 'model-a'},
                ],
              },
            ],
          },
        ]),
      });
      final credentials = _MigrationTestCredentialStore()..failWrites = true;
      DataMigrationService.debugCredentialStoreForTesting = credentials;
      AppLogService.reset();
      final migrationLogs = <String>[];
      AppLogService.debugLogObserverForTesting = (_, source, message) {
        if (source == 'DataMigrationService') migrationLogs.add(message);
      };

      await expectLater(
        DataMigrationService.checkAndMigrate(),
        throwsA(isA<StartupDataValidationUnavailable>()),
      );
      var prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString('data_format_versions')!)[DataParts.settings],
        1,
      );
      expect(prefs.getString('provider_entries'), contains('secret-value'));
      expect(
        migrationLogs.where((message) => message.startsWith('数据格式迁移成功:')),
        isEmpty,
      );

      credentials.failWrites = false;
      final result = await DataMigrationService.checkAndMigrate();
      expect(result.needsMigration, isTrue);
      prefs = await SharedPreferences.getInstance();
      final migratedVersions =
          jsonDecode(prefs.getString('data_format_versions')!) as Map;
      expect(migratedVersions[DataParts.settings], 2);
      final migratedEntries =
          jsonDecode(prefs.getString('provider_entries')!) as List;
      final migratedConfig = (((migratedEntries.single as Map)['configs']
              as List)
          .single as Map);
      expect(migratedConfig.containsKey('key'), isFalse);
      expect(migratedConfig['credentialRef'], isA<String>());
      expect(credentials.values[migratedConfig['credentialRef']], 'secret-value');
      expect(
        migrationLogs.where((message) => message.startsWith('数据格式迁移成功:')),
        hasLength(1),
      );
    });

    test('direct format migration runs settings credential handoff before commit',
        () async {
      final versions = Map<String, int>.of(DataParts.currentVersions)
        ..[DataParts.settings] = 1;
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode(versions),
        'provider_entries': jsonEncode([
          {
            'id': 'provider',
            'type': 'llm',
            'name': 'Provider',
            'configs': [
              {
                'id': 'config',
                'providerName': 'Provider',
                'host': 'https://provider.example.test',
                'key': 'direct-secret',
                'models': [
                  {'name': 'Model', 'modelId': 'model-a'},
                ],
              },
            ],
          },
        ]),
      });
      final credentials = _MigrationTestCredentialStore()..failWrites = true;

      await expectLater(
        DataMigrationService.migrateDataFormatIfNeeded(
          onlyParts: {DataParts.settings},
          credentialStore: credentials,
        ),
        throwsA(isA<Exception>()),
      );
      var prefs = await SharedPreferences.getInstance();
      expect(
        (jsonDecode(prefs.getString('data_format_versions')!) as Map)[
          DataParts.settings
        ],
        1,
      );

      credentials.failWrites = false;
      await DataMigrationService.migrateDataFormatIfNeeded(
        onlyParts: {DataParts.settings},
        credentialStore: credentials,
      );
      prefs = await SharedPreferences.getInstance();
      expect(
        (jsonDecode(prefs.getString('data_format_versions')!) as Map)[
          DataParts.settings
        ],
        2,
      );
      final migratedEntries =
          jsonDecode(prefs.getString('provider_entries')!) as List;
      final migratedConfig = (((migratedEntries.single as Map)['configs']
              as List)
          .single as Map);
      expect(migratedConfig.containsKey('key'), isFalse);
      expect(
        credentials.values[migratedConfig['credentialRef']],
        'direct-secret',
      );
    });

    test('conversation verification unavailable blocks version commit and success',
        () async {
      final versions = Map<String, int>.of(DataParts.currentVersions)
        ..[DataParts.settings] = 1;
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode(versions),
        'conversations': '[]',
      });
      DataIntegrityChecker.debugConversationCheckForTesting = () async {
        throw StateError('repository unavailable');
      };
      AppLogService.reset();
      final migrationLogs = <String>[];
      AppLogService.debugLogObserverForTesting = (_, source, message) {
        if (source == 'DataMigrationService') migrationLogs.add(message);
      };

      await expectLater(
        DataMigrationService.checkAndMigrate(),
        throwsA(isA<StartupDataValidationUnavailable>()),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        (jsonDecode(prefs.getString('data_format_versions')!) as Map)[
          DataParts.settings
        ],
        1,
      );
      expect(
        migrationLogs.where((message) => message.startsWith('数据格式迁移成功:')),
        isEmpty,
      );

      DataIntegrityChecker.debugConversationCheckForTesting = () async {
        throw _BusyConversationDatabaseException();
      };
      await expectLater(
        DataMigrationService.checkAndMigrate(),
        throwsA(isA<StartupDataValidationUnavailable>()),
      );
      final retryPrefs = await SharedPreferences.getInstance();
      expect(
        (jsonDecode(retryPrefs.getString('data_format_versions')!) as Map)[
          DataParts.settings
        ],
        1,
      );
      expect(
        migrationLogs.where((message) => message.startsWith('数据格式迁移成功:')),
        isEmpty,
      );
    });
  });
}

/// 断言迁移后所有部分的存储版本都是当前版本，且旧全局 key 已退役。
Future<void> _expectAllPartsCurrent() async {
  final prefs = await SharedPreferences.getInstance();
  expect(prefs.containsKey('data_format_version'), isFalse,
      reason: '迁移完成后旧全局 key 必须被移除（per-part 唯一事实来源）');
  final stored = await DataMigrationService.getStoredPartVersions();
  for (final entry in DataMigrationService.currentPartVersions.entries) {
    expect(stored[entry.key], equals(entry.value),
        reason: 'part ${entry.key} 必须迁移到当前版本');
  }
}

String _pad(int n) => n.toString().padLeft(2, '0');
