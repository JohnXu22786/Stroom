// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stroom/anki/database/anki_database.dart';
import 'package:stroom/models/tts_models.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/services/data_migration_service.dart';
import 'package:stroom/task_flow/providers/task_flow_provider.dart';

class _FixturePathProvider extends PathProviderPlatform {
  _FixturePathProvider(this.directory);

  final String directory;

  @override
  Future<String?> getApplicationDocumentsPath() async => directory;

  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory fixtureDirectory;
  late PathProviderPlatform originalPathProvider;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    originalPathProvider = PathProviderPlatform.instance;
    fixtureDirectory = await Directory.systemTemp.createTemp(
      'stroom-legacy-upgrade-',
    );
    PathProviderPlatform.instance = _FixturePathProvider(fixtureDirectory.path);
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetCache();
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    AppStorage.resetCache();
    await fixtureDirectory.delete(recursive: true);
  });

  test('migrates legacy chats and provider settings without losing study data',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final conversationFixture = await File(
      'tests/fixtures/legacy_upgrade/conversations_v0.json',
    ).readAsString();
    final providerFixture = await File(
      'tests/fixtures/legacy_upgrade/chat_configs_v0.json',
    ).readAsString();
    await prefs.setString('conversations', conversationFixture);
    await prefs.setString('chat_configs', providerFixture);
    await prefs.setString(
        'data_format_versions',
        jsonEncode({
          for (final part in DataMigrationService.partIds) part: 0,
        }));

    final result = await DataMigrationService.migrateDataFormatIfNeeded(
      onlyParts: {
        DataMigrationService.partChat,
        DataMigrationService.partSettings
      },
    );

    expect(result.needsMigration, isTrue);
    final migratedConversations = jsonDecode(
      prefs.getString('conversations')!,
    ) as List<dynamic>;
    final assistantMessage = (migratedConversations.single as Map)
        .cast<String, dynamic>()['messages'][1] as Map;
    expect(assistantMessage['blocks'], isA<List<dynamic>>());
    expect(assistantMessage['blocks'], isNotEmpty);
    expect(assistantMessage['content'], contains('chain rule'));

    final migratedProviders = jsonDecode(
      prefs.getString('provider_entries')!,
    ) as List<dynamic>;
    final provider = migratedProviders.single as Map;
    final config = (provider['configs'] as List).single as Map;
    final model = (config['models'] as List).single as Map;
    expect(config['id'], isA<String>());
    expect(model['id'], isA<String>());
    expect(model['name'], 'gpt-4o-mini');
    final loadedProvider = ProviderEntry.fromMap(
      provider.cast<String, dynamic>(),
    );
    final savedProvider = jsonEncode([loadedProvider.toMap()]);
    await prefs.setString('provider_entries', savedProvider);
    final reloadedProvider = ProviderEntry.fromMap(
      ((jsonDecode(prefs.getString('provider_entries')!) as List).single as Map)
          .cast<String, dynamic>(),
    );
    expect(reloadedProvider.name, 'LLM供应商');
    expect(
        reloadedProvider.configs.single.models.single.modelId, 'gpt-4o-mini');
    expect(reloadedProvider.configs.single.providerName, 'OpenAI');
    expect(reloadedProvider.configs.single.host, 'https://api.openai.com/v1');

    final conversation = Conversation.fromMap(
      (migratedConversations.single as Map).cast<String, dynamic>(),
    );
    final saved = jsonEncode(conversation.toMap());
    await prefs.setString('conversations', saved);
    final reloaded = Conversation.fromMap(
      (jsonDecode(prefs.getString('conversations')!) as Map)
          .cast<String, dynamic>(),
    );
    expect(reloaded.id, 'legacy-conversation-1');
    expect(reloaded.messages.last.content, contains('chain rule'));
    expect(reloaded.messages.last.blocks, isNotEmpty);

    final upgradedAgain = await DataMigrationService.migrateDataFormatIfNeeded(
      onlyParts: {
        DataMigrationService.partChat,
        DataMigrationService.partSettings
      },
    );
    expect(upgradedAgain.needsMigration, isFalse);
    expect(
      ((jsonDecode(prefs.getString('provider_entries')!) as List).single
          as Map)['configs'],
      isNotEmpty,
    );
  });

  test('workflow migration preserves user notes and is safe to reopen',
      () async {
    final flowsDirectory = Directory(
      '${fixtureDirectory.path}${Platform.pathSeparator}task_flows',
    );
    await flowsDirectory.create(recursive: true);
    final flowFixture = await File(
      'tests/fixtures/legacy_upgrade/flows_v0.json',
    ).readAsString();
    final flowFile = File(
      '${flowsDirectory.path}${Platform.pathSeparator}flows.json',
    );
    await flowFile.writeAsString(flowFixture);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'data_format_versions',
        jsonEncode({
          for (final part in DataMigrationService.partIds)
            part: part == DataMigrationService.partTasks
                ? 0
                : DataMigrationService.currentPartVersions[part],
        }));

    final result = await DataMigrationService.migrateDataFormatIfNeeded(
      onlyParts: {DataMigrationService.partTasks},
    );

    expect(result.needsMigration, isTrue);
    final flowNotifier = TaskFlowNotifier();
    expect(await flowNotifier.restore(), isTrue);
    expect(flowNotifier.state, hasLength(1));
    final migratedFlow = flowNotifier.state.single;
    final asrParams = migratedFlow.blocks.first.params;
    expect(asrParams, containsPair('modelRef', null));
    expect(asrParams['modelSelectionRequired'], isTrue);
    expect(asrParams, isNot(contains('modelIndex')));
    expect(migratedFlow.blocks.last.params['text'], 'Keep this study note');

    expect(await flowNotifier.persist(), isTrue);
    final beforeReopen = await flowFile.readAsString();
    await DataMigrationService.migrateDataFormatIfNeeded(
      onlyParts: {DataMigrationService.partTasks},
    );
    final reloadedNotifier = TaskFlowNotifier();
    expect(await reloadedNotifier.restore(), isTrue);
    expect(reloadedNotifier.state.single.id, migratedFlow.id);
    expect(
      reloadedNotifier.state.single.blocks.last.params['text'],
      'Keep this study note',
    );
    expect(await flowFile.readAsString(), beforeReopen);
  });

  test(
      'malformed legacy chat data stays intact and migration remains retryable',
      () async {
    final prefs = await SharedPreferences.getInstance();
    const malformed = '[{"id":"unfinished"';
    await prefs.setString('conversations', malformed);
    await prefs.setString(
        'data_format_versions',
        jsonEncode({
          for (final part in DataMigrationService.partIds)
            part: part == DataMigrationService.partChat
                ? 0
                : DataMigrationService.currentPartVersions[part],
        }));

    await expectLater(
      DataMigrationService.migrateDataFormatIfNeeded(
        onlyParts: {DataMigrationService.partChat},
      ),
      throwsFormatException,
    );
    expect(prefs.getString('conversations'), malformed);
    expect(
      (jsonDecode(prefs.getString('data_format_versions')!) as Map)['chat'],
      0,
    );

    final validFixture = await File(
      'tests/fixtures/legacy_upgrade/conversations_v0.json',
    ).readAsString();
    await prefs.setString('conversations', validFixture);
    final retry = await DataMigrationService.migrateDataFormatIfNeeded(
      onlyParts: {DataMigrationService.partChat},
    );
    expect(retry.needsMigration, isTrue);
    expect(jsonDecode(prefs.getString('conversations')!), hasLength(1));
  });

  test('legacy Anki note fixture survives application load, save, and reopen',
      () async {
    final firstOpen = AnkiDatabase(basePath: fixtureDirectory.path);
    await firstOpen.open();
    final legacyRow = jsonDecode(
      await File('tests/fixtures/legacy_upgrade/anki_note_schema11.json')
          .readAsString(),
    ) as Map<String, dynamic>;
    await firstOpen.db.insert('notes', legacyRow);
    final loaded = await firstOpen.notes.get(legacyRow['id'] as int);
    expect(loaded, isNotNull);
    expect(loaded!.fields.first, 'Chain rule');
    loaded.addTag('reviewed');
    await firstOpen.notes.update(loaded);
    await firstOpen.close();

    final reloadedDatabase = AnkiDatabase(basePath: fixtureDirectory.path);
    await reloadedDatabase.open();
    final reloaded = await reloadedDatabase.notes.get(legacyRow['id'] as int);
    expect(reloaded, isNotNull);
    expect(reloaded!.guid, 'legacy-guid');
    expect(reloaded.fields, [
      'Chain rule',
      'Differentiate the outer, then inner function.',
    ]);
    expect(reloaded.tags, ['calculus', 'exam-review', 'reviewed']);
    await reloadedDatabase.close();
  });
}
