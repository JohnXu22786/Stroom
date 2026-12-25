import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/directory_cutover_migration.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/startup_preferences.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/web_file_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('browser cutover publishes a staged ordinary directory tree', () async {
    final plan = DirectoryMigrationPlan.build(
      root: 'pictures',
      files: [
        LegacyDirectoryFile(
          id: 'old-picture',
          folder: 'album',
          fileName: 'photo.jpg',
          legacyStoragePath: 'pictures/old-hash.jpg',
          bytes: Uint8List.fromList([3, 2, 1]),
        ),
      ],
      folders: const {'empty'},
    );
    await DirectoryCutoverCoordinator.migrateWeb(
      plans: {'pictures': plan},
      rewriteReferences: (_, _) async {},
    );
    expect(await DirectoryCutoverCoordinator.completed(), isTrue);
    final staging = DirectoryStore.web(
      'pictures',
      databaseName: 'stroom_directories_migration',
    );
    expect(await staging.scanFiles(), isEmpty);
    final pictures = await DirectoryMode.store('pictures');
    expect(await pictures.read('album/photo.jpg'), [3, 2, 1]);
    expect((await pictures.list('')).any((entry) => entry.path == 'empty' && entry.isFolder), isTrue);
  });

  test('directory mode Web backup restores ordinary tree paths and empty folders', () async {
    const databaseName = 'stroom_directory_backup_roundtrip_test';
    SharedPreferences.setMockInitialValues({});
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    DirectoryMode.enabled = true;
    DirectoryMode.open = (root) => DirectoryStore.web(root, databaseName: databaseName);
    addTearDown(() {
      DirectoryMode.enabled = false;
      DirectoryMode.open = null;
      StartupPreferences.debugUseLegacyPreferencesForTesting = false;
    });

    final pictures = await DirectoryMode.store('pictures');
    await pictures.createFolder('nested', exact: true);
    await pictures.createFolder('nested/empty', exact: true);
    await pictures.write('nested/photo.jpg', Uint8List.fromList([1, 2, 3]), exact: true);
    final audio = await DirectoryMode.store('tts_audio');
    await audio.write('voice.wav', Uint8List.fromList([4, 5]), exact: true);
    await audio.write('voice.wav.txt', Uint8List.fromList(utf8.encode('spoken')), exact: true);
    final attachments = await DirectoryMode.store('attachments');
    await attachments.createFolder('chat', exact: true);
    await attachments.write('chat/file.bin', Uint8List.fromList([6, 7]), exact: true);

    final bytes = await BackupService.buildBackupBytesForTest();
    final archive = ZipDecoder().decodeBytes(bytes);
    expect(archive.files.any((file) => file.name == 'stroom_manifest.json'), isFalse);
    expect(archive.files.any((file) => file.name == 'directory_manifest.json'), isTrue);
    expect(archive.files.any((file) => file.name == 'pictures/nested/photo.jpg'), isTrue);
    expect(archive.files.any((file) => file.name == 'tts_audio/voice.wav.txt'), isTrue);
    expect(archive.files.any((file) => file.name == 'attachments/chat/file.bin'), isTrue);
    final directoryMetadata = jsonDecode(utf8.decode(
      archive.files.singleWhere((file) => file.name == 'directory_manifest.json').content as List<int>,
    )) as Map<String, dynamic>;
    final pictureFolders = (directoryMetadata['folders'] as Map<String, dynamic>)['pictures'] as List;
    expect(pictureFolders, contains('nested/empty'));
    expect(pictureFolders, isNot(contains('nested')));

    await BackupService.restoreFromBytesForTest(
      bytes,
      selection: const BackupSelection(
        chatRecordsAndAttachments: true,
        settings: true,
        pictures: true,
        audio: true,
        videos: true,
        texts: true,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      ),
      skipPostRestoreMigration: true,
    );
    expect(await pictures.read('nested/photo.jpg'), [1, 2, 3]);
    expect(await audio.read('voice.wav.txt'), utf8.encode('spoken'));
    expect(await attachments.read('chat/file.bin'), [6, 7]);
    expect((await pictures.list('nested')).any((entry) => entry.path == 'nested/empty' && entry.isFolder), isTrue);

    final text = await DirectoryMode.store('texts');
    await text.createFolder('nested', exact: true);
    await text.write('nested/result.txt', Uint8List.fromList([9]), exact: true);
    await WebFileStore.write('background/tasks.json', Uint8List.fromList(
      utf8.encode(jsonEncode([
        {
          'downloadedFilePath': 'stroom-app-data:/texts/nested/result.txt',
          'outputVersion': '1:0',
        },
      ])),
    ));
    await BackupService.reconcileRestoredTaskOutputVersionsForTest(
      const BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: false,
        audio: false,
        videos: false,
        texts: true,
        tasks: true,
        ankiData: false,
        browserCookies: false,
      ),
    );
    final taskBytes = await WebFileStore.read('background/tasks.json');
    final tasks = jsonDecode(utf8.decode(taskBytes!)) as List;
    expect(tasks.single['outputVersion'], await text.version('nested/result.txt'));
  });
}
