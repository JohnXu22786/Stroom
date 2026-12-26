import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/startup_preferences.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/web_file_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('directory mode native backup restores ordinary tree paths and empty folders', () async {
    SharedPreferences.setMockInitialValues({});
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    WebFileStore.enableTestMode();
    final docs = await Directory.systemTemp.createTemp(
      'stroom-directory-backup-',
    );
    DirectoryMode.enabled = true;
    DirectoryMode.open = (root) =>
        DirectoryStore.native(root, documentsPath: docs.path);
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.open = null;
      StartupPreferences.debugUseLegacyPreferencesForTesting = false;
      WebFileStore.disableTestMode();
      await docs.delete(recursive: true);
    });

    final pictures = await DirectoryMode.store('pictures');
    await pictures.createFolder('nested', exact: true);
    await pictures.createFolder('nested/empty', exact: true);
    await pictures.write(
      'nested/photo.jpg',
      Uint8List.fromList([1, 2, 3]),
      exact: true,
    );
    final audio = await DirectoryMode.store('tts_audio');
    await audio.write('voice.wav', Uint8List.fromList([4, 5]), exact: true);
    await audio.write(
      'voice.wav.txt',
      Uint8List.fromList(utf8.encode('spoken')),
      exact: true,
    );
    final attachments = await DirectoryMode.store('attachments');
    await attachments.createFolder('chat', exact: true);
    await attachments.write(
      'chat/file.bin',
      Uint8List.fromList([6, 7]),
      exact: true,
    );

    const selection = BackupSelection(
      chatRecordsAndAttachments: true,
      settings: true,
      pictures: true,
      audio: true,
      videos: true,
      texts: true,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final bytes = await BackupService.buildBackupBytesForTest(
      selection: selection,
    );
    final archive = ZipDecoder().decodeBytes(bytes);
    expect(
      archive.files.any((file) => file.name == 'stroom_manifest.json'),
      isFalse,
    );
    expect(
      archive.files.any((file) => file.name == 'directory_manifest.json'),
      isTrue,
    );
    expect(
      archive.files.any((file) => file.name == 'pictures/nested/photo.jpg'),
      isTrue,
    );
    await BackupService.restoreFromBytesForTest(
      bytes,
      selection: selection,
      skipPostRestoreMigration: true,
    );
    expect(await pictures.read('nested/photo.jpg'), [1, 2, 3]);
    expect(await audio.read('voice.wav.txt'), utf8.encode('spoken'));
    expect(await attachments.read('chat/file.bin'), [6, 7]);
    expect(
      (await pictures.list('nested'))
          .any((entry) => entry.path == 'nested/empty' && entry.isFolder),
      isTrue,
    );

    const hash = '0123456789abcdef0123456789abcdef';
    final legacyArchive = Archive();
    void addJson(String name, Object value) {
      final content = utf8.encode(jsonEncode(value));
      legacyArchive.addFile(ArchiveFile(name, content.length, content));
    }

    addJson('manifest.json', {
      'version': 2,
      'createdAt': DateTime(2025).toIso8601String(),
      'appVersion': 'legacy-test',
      'dataParts': ['pictures'],
    });
    addJson('stroom_manifest.json', {
      'image_records': [
        {
          'id': 'legacy-hash',
          'name': 'legacy',
          'hash': hash,
          'format': 'jpg',
          'folder': 'Old',
          'size': 2,
          'created_at': DateTime(2025).toIso8601String(),
          'modified_at': DateTime(2025).toIso8601String(),
        },
      ],
      'image_folders': ['Old'],
    });
    legacyArchive.addFile(ArchiveFile('pictures/$hash.jpg', 2, [8, 9]));
    for (final name in [
      '${hash}_thumb.png',
      '${hash}_thumb_v2.png',
      'own_thumb.png',
    ]) {
      legacyArchive.addFile(ArchiveFile('pictures/$name', 2, [4, 5]));
    }
    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(legacyArchive)),
      selection: const BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: true,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      ),
      skipPostRestoreMigration: true,
    );
    expect(await pictures.read('Old/legacy.jpg'), [8, 9]);
    expect(
      (await pictures.scanFiles()).keys,
      unorderedEquals(['Old/legacy.jpg', 'own_thumb.png']),
    );
  });
}
