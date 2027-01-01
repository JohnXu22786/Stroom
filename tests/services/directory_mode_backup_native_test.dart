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

import '../catcatch/init_only_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('unified selective backup categorizes shared containers by content',
      () async {
    SharedPreferences.setMockInitialValues({});
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    WebFileStore.enableTestMode();
    final docs = await Directory.systemTemp.createTemp(
      'stroom-unified-media-backup-',
    );
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open =
        (root) => DirectoryStore.native(root, documentsPath: docs.path);
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
      StartupPreferences.debugUseLegacyPreferencesForTesting = false;
      WebFileStore.disableTestMode();
      await docs.delete(recursive: true);
    });

    final store = await DirectoryMode.store('files');
    final voiceBytes =
        await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
    await store.write('voice.avi', voiceBytes, exact: true);
    await store.write(
      'movie.avi',
      await File('tests/fixtures/catcatch/video_only.avi').readAsBytes(),
      exact: true,
    );
    final videoSample = await aviFirstSampleChunk('video_only.avi');
    await store.write(
      'large_movie.avi',
      Uint8List.fromList(await aviWithMovieChunks(
        'video_only.avi',
        [for (var i = 0; i < 4097; i++) ...videoSample],
      )),
      exact: true,
    );

    const audioOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: true,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final audioBackupBytes =
        await BackupService.buildBackupBytesForTest(selection: audioOnly);
    final audioArchive = ZipDecoder().decodeBytes(audioBackupBytes);
    expect(audioArchive.files.any((file) => file.name == 'tts_audio/voice.avi'),
        isTrue);
    expect(audioArchive.files.any((file) => file.name == 'tts_audio/movie.avi'),
        isFalse);
    expect(
        audioArchive.files
            .any((file) => file.name == 'tts_audio/large_movie.avi'),
        isFalse);

    await store.write('new_voice.avi', voiceBytes, exact: true);
    await store.write('movie.avi', Uint8List.fromList([9]), replace: true);
    await BackupService.restoreFromBytesForTest(
      audioBackupBytes,
      selection: audioOnly,
      skipPostRestoreMigration: true,
    );
    expect(await store.read('voice.avi'), voiceBytes);
    expect((await store.scanFiles()).keys, isNot(contains('new_voice.avi')));
    expect(await store.read('movie.avi'), [9]);

    const videoOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: true,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final videoArchive = ZipDecoder().decodeBytes(
      await BackupService.buildBackupBytesForTest(selection: videoOnly),
    );
    expect(videoArchive.files.any((file) => file.name == 'videos/movie.avi'),
        isTrue);
    expect(
        videoArchive.files.any((file) => file.name == 'videos/large_movie.avi'),
        isTrue);
    expect(videoArchive.files.any((file) => file.name == 'videos/voice.avi'),
        isFalse);
  });

  test('unified selective backups match companions by exact primary spelling',
      () async {
    SharedPreferences.setMockInitialValues({});
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    WebFileStore.enableTestMode();
    final docs = await Directory.systemTemp.createTemp(
      'stroom-unified-audio-companion-',
    );
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open =
        (root) => DirectoryStore.native(root, documentsPath: docs.path);
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
      StartupPreferences.debugUseLegacyPreferencesForTesting = false;
      WebFileStore.disableTestMode();
      await docs.delete(recursive: true);
    });

    final files = await DirectoryMode.store('files');
    await files.write('voice.wav', Uint8List.fromList([5]), exact: true);
    await files.write('voice.wav.TXT', Uint8List.fromList([6]), exact: true);
    await files.write('Lesson.wav', Uint8List.fromList([1]), exact: true);
    await files.write('lesson.wav.txt', Uint8List.fromList([2]), exact: true);
    const audioOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: true,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    const textOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: true,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );

    for (final normalizedName in ['cafe\u0301', 'caf\u00e9']) {
      // macOS normalizes directory entries, so keep equivalent spellings in
      // separate scenarios instead of asking one directory to contain both.
      final companionName =
          normalizedName == 'cafe\u0301' ? 'caf\u00e9' : 'cafe\u0301';
      await files.write('$normalizedName.wav', Uint8List.fromList([3]),
          exact: true);
      await files.write('$companionName.wav.TXT', Uint8List.fromList([4]),
          exact: true);
      for (final selection in [audioOnly, textOnly]) {
        final buffered = ZipDecoder().decodeBytes(
          await BackupService.buildBackupBytesForTest(selection: selection),
        );
        final outputPath = '${docs.path}/selected-${selection.audio}.zip';
        await BackupService.createBackup(
          outputPath: outputPath,
          selection: selection,
        );
        final streamed = ZipDecoder().decodeBytes(
          await File(outputPath).readAsBytes(),
        );
        for (final archive in [buffered, streamed]) {
          final names = archive.files.map((entry) => entry.name);
          expect(names.contains('tts_audio/voice.wav.TXT'), selection.audio);
          expect(names, isNot(contains('texts/voice.wav.TXT')));
          expect(
            archive.files.any((entry) => entry.name == 'tts_audio/Lesson.wav'),
            selection.audio,
          );
          expect(
            archive.files.any((entry) => entry.name == 'texts/lesson.wav.txt'),
            selection.texts,
          );
          expect(
            archive.files
                .any((entry) => entry.name == 'tts_audio/lesson.wav.txt'),
            isFalse,
          );
          expect(
            archive.files.any(
                (entry) => entry.name == 'tts_audio/$companionName.wav.TXT'),
            isFalse,
          );
          expect(
            archive.files
                .any((entry) => entry.name == 'texts/$companionName.wav.TXT'),
            selection.texts,
          );
        }
      }
      await files.delete('$normalizedName.wav');
      await files.delete('$companionName.wav.TXT');
    }
  });

  test(
      'directory mode native backup restores ordinary tree paths and empty folders',
      () async {
    SharedPreferences.setMockInitialValues({});
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    WebFileStore.enableTestMode();
    final docs = await Directory.systemTemp.createTemp(
      'stroom-directory-backup-',
    );
    DirectoryMode.enabled = true;
    DirectoryMode.open =
        (root) => DirectoryStore.native(root, documentsPath: docs.path);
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

  test(
      'unified backup keeps one copy of each file and selective restore preserves other types',
      () async {
    SharedPreferences.setMockInitialValues({});
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    WebFileStore.enableTestMode();
    final docs = await Directory.systemTemp.createTemp(
      'stroom-unified-directory-backup-',
    );
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open =
        (root) => DirectoryStore.native(root, documentsPath: docs.path);
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
      StartupPreferences.debugUseLegacyPreferencesForTesting = false;
      WebFileStore.disableTestMode();
      await docs.delete(recursive: true);
    });

    final files = await DirectoryMode.store('texts');
    await files.createFolder('shared', exact: true);
    await files.createFolder('shared/empty', exact: true);
    await files.write('shared/photo.jpg', Uint8List.fromList([1]), exact: true);
    await files.write('shared/note.txt', Uint8List.fromList([2]), exact: true);
    await files.write(
      'shared/unknown.bin',
      Uint8List.fromList([3]),
      exact: true,
    );
    await files.write('shared/voice.wav', Uint8List.fromList([4]), exact: true);
    await files.write(
      'shared/VOICE.WAV.txt',
      Uint8List.fromList([5]),
      exact: true,
    );
    await files.write(
      'shared/straße.wav',
      Uint8List.fromList([4, 1]),
      exact: true,
    );
    await files.write(
      'shared/STRASSE.WAV.txt',
      Uint8List.fromList([5, 1]),
      exact: true,
    );
    await files.write(
      'shared/café.wav',
      Uint8List.fromList([4, 2]),
      exact: true,
    );
    await files.write(
      'shared/cafe\u0301.wav.txt',
      Uint8List.fromList([5, 2]),
      exact: true,
    );
    await files.write('shared/README', Uint8List.fromList([6]), exact: true);
    await files.write(
      'shared/README.txt',
      Uint8List.fromList([7]),
      exact: true,
    );

    const streamingSelection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final streamingPath = '${docs.path}/unified-streaming.zip';
    WebFileStore.disableTestMode();
    try {
      await BackupService.createBackup(
        outputPath: streamingPath,
        selection: streamingSelection,
      );
    } finally {
      WebFileStore.enableTestMode();
    }
    final streamingArchive = ZipDecoder().decodeBytes(
      await File(streamingPath).readAsBytes(),
    );
    expect(
      streamingArchive.files
          .where((file) => file.name.endsWith('photo.jpg'))
          .length,
      1,
    );
    expect(
      streamingArchive.files
          .where((file) => file.name.endsWith('unknown.bin'))
          .length,
      1,
    );

    final all = await BackupService.buildBackupBytesForTest();
    final archive = ZipDecoder().decodeBytes(all);
    final manifest = jsonDecode(
      utf8.decode(
        archive.files
            .singleWhere((file) => file.name == 'manifest.json')
            .content as List<int>,
      ),
    ) as Map<String, dynamic>;
    expect(
      archive.files.where((file) => file.name.endsWith('photo.jpg')).length,
      1,
    );
    expect(
      archive.files.where((file) => file.name.endsWith('note.txt')).length,
      1,
    );
    expect(
      archive.files.where((file) => file.name.endsWith('unknown.bin')).length,
      1,
    );
    expect(
      archive.files.where((file) => file.name.endsWith('VOICE.WAV.txt')).length,
      1,
    );
    expect(
      archive.files
          .where((file) => file.name.endsWith('STRASSE.WAV.txt'))
          .length,
      1,
    );
    expect(
      archive.files
          .where((file) => file.name.endsWith('cafe\u0301.wav.txt'))
          .length,
      1,
    );
    expect(
      archive.files.where((file) => file.name.endsWith('README.txt')).length,
      1,
    );
    final unknownInventory = (manifest['fileInventories']
        as Map<String, dynamic>)[_unifiedUnknownArchivePrefix] as List;
    expect(
      unknownInventory.map((entry) => (entry as Map)['path']),
      contains('$_unifiedUnknownArchivePrefix/shared/unknown.bin'),
    );
    const fullLibraries = BackupSelection(
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final corrupted = Uint8List.fromList(all);
    final unknownDataOffset = _zipLocalEntryDataOffset(
      corrupted,
      '$_unifiedUnknownArchivePrefix/shared/unknown.bin',
    );
    corrupted[unknownDataOffset] ^= 0xff;
    await files.write(
      'shared/unknown.bin',
      Uint8List.fromList([8]),
      replace: true,
    );
    await expectLater(
      BackupService.restoreFromBytesForTest(
        corrupted,
        selection: fullLibraries,
        skipPostRestoreMigration: true,
      ),
      throwsA(isA<BackupValidationException>()),
    );
    expect(await files.read('shared/unknown.bin'), [8]);
    final incompleteArchive = Archive();
    for (final entry in archive.files.where(
      (file) => file.name != '$_unifiedUnknownArchivePrefix/shared/unknown.bin',
    )) {
      incompleteArchive.addFile(
        ArchiveFile(entry.name, entry.size, entry.content),
      );
    }
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(incompleteArchive)),
        selection: fullLibraries,
        skipPostRestoreMigration: true,
      ),
      throwsA(isA<BackupValidationException>()),
    );
    expect(await files.read('shared/unknown.bin'), [8]);
    final malformedInventoryArchive = Archive();
    for (final entry in archive.files) {
      if (entry.name == 'manifest.json') {
        final malformedManifest = jsonDecode(
          utf8.decode(entry.content as List<int>),
        ) as Map<String, dynamic>;
        malformedManifest['fileInventories'] = <dynamic>[];
        final content = utf8.encode(jsonEncode(malformedManifest));
        malformedInventoryArchive.addFile(
          ArchiveFile(entry.name, content.length, content),
        );
      } else {
        malformedInventoryArchive.addFile(
          ArchiveFile(entry.name, entry.size, entry.content),
        );
      }
    }
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(malformedInventoryArchive)),
        selection: fullLibraries,
        skipPostRestoreMigration: true,
      ),
      throwsA(isA<BackupValidationException>()),
    );
    expect(await files.read('shared/unknown.bin'), [8]);
    final legacyUnknownManifest = Archive();
    for (final entry in archive.files) {
      if (entry.name == 'manifest.json') {
        final legacyManifest = jsonDecode(
          utf8.decode(entry.content as List<int>),
        ) as Map<String, dynamic>;
        legacyManifest.remove('fileInventoryVersion');
        legacyManifest.remove('fileInventories');
        final content = utf8.encode(jsonEncode(legacyManifest));
        legacyUnknownManifest.addFile(
          ArchiveFile(entry.name, content.length, content),
        );
      } else {
        legacyUnknownManifest.addFile(
          ArchiveFile(entry.name, entry.size, entry.content),
        );
      }
    }
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(legacyUnknownManifest)),
        selection: fullLibraries,
        skipPostRestoreMigration: true,
      ),
      throwsA(isA<BackupValidationException>()),
    );
    expect(await files.read('shared/unknown.bin'), [8]);

    const textOnly = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: true,
      tasks: false,
      ankiData: false,
      browserCookies: false,
    );
    final textBackup = await BackupService.buildBackupBytesForTest(
      selection: textOnly,
    );
    final textBackupArchive = ZipDecoder().decodeBytes(textBackup);
    final textFolderManifest = jsonDecode(
      utf8.decode(
        textBackupArchive
            .singleWhere((entry) => entry.name == 'directory_manifest.json')
            .content as List<int>,
      ),
    ) as Map<String, dynamic>;
    expect(
      (textFolderManifest['folders'] as Map<String, dynamic>)['texts'],
      isEmpty,
    );

    await files.write(
      'shared/photo.jpg',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.write(
      'shared/note.txt',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.write(
      'shared/unknown.bin',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.write(
      'shared/voice.wav',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.write(
      'shared/VOICE.WAV.txt',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.write(
      'shared/README.txt',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.delete('shared/note.txt', fileOnly: true);
    await files.createFolder('shared/note.txt', exact: true);
    await files.write(
      'shared/note.txt/child.bin',
      Uint8List.fromList([10]),
      exact: true,
    );
    await BackupService.restoreFromBytesForTest(
      all,
      selection: fullLibraries,
      skipPostRestoreMigration: true,
    );
    expect(await files.read('shared/photo.jpg'), [1]);
    expect(await files.read('shared/note.txt'), [2]);
    expect(await files.read('shared/unknown.bin'), [3]);
    expect(await files.read('shared/voice.wav'), [4]);
    expect(await files.read('shared/VOICE.WAV.txt'), [5]);
    expect(await files.read('shared/straße.wav'), [4, 1]);
    expect(await files.read('shared/STRASSE.WAV.txt'), [5, 1]);
    expect(await files.read('shared/café.wav'), [4, 2]);
    expect(await files.read('shared/cafe\u0301.wav.txt'), [5, 2]);
    expect(await files.read('shared/README.txt'), [7]);

    await files.createFolder('shared/legacy-empty', exact: true);
    final legacyFullWithoutUnknownInventory = Archive();
    for (final entry in archive.files) {
      if (entry.name.startsWith('$_unifiedUnknownArchivePrefix/')) continue;
      if (entry.name == 'manifest.json') {
        final legacyManifest = jsonDecode(
          utf8.decode(entry.content as List<int>),
        ) as Map<String, dynamic>;
        legacyManifest.remove('fileInventoryVersion');
        legacyManifest.remove('fileInventories');
        final content = utf8.encode(jsonEncode(legacyManifest));
        legacyFullWithoutUnknownInventory.addFile(
          ArchiveFile(entry.name, content.length, content),
        );
      } else if (entry.name == 'directory_manifest.json') {
        final directoryManifest = jsonDecode(
          utf8.decode(entry.content as List<int>),
        ) as Map<String, dynamic>;
        (directoryManifest['folders'] as Map<String, dynamic>).remove(
          _unifiedUnknownArchivePrefix,
        );
        final content = utf8.encode(jsonEncode(directoryManifest));
        legacyFullWithoutUnknownInventory.addFile(
          ArchiveFile(entry.name, content.length, content),
        );
      } else {
        legacyFullWithoutUnknownInventory.addFile(
          ArchiveFile(entry.name, entry.size, entry.content),
        );
      }
    }
    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(
        ZipEncoder().encode(legacyFullWithoutUnknownInventory),
      ),
      selection: fullLibraries,
      skipMissingCategories: true,
      skipPostRestoreMigration: true,
    );
    expect(await files.read('shared/unknown.bin'), [3]);
    expect(
      (await files.list(
        'shared',
      ))
          .any(
              (entry) => entry.path == 'shared/legacy-empty' && entry.isFolder),
      isTrue,
    );

    await files.write(
      'shared/photo.jpg',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.write(
      'shared/unknown.bin',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.write(
      'shared/voice.wav',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.write(
      'shared/VOICE.WAV.txt',
      Uint8List.fromList([9]),
      replace: true,
    );
    await files.write(
      'shared/README.txt',
      Uint8List.fromList([9]),
      replace: true,
    );
    await BackupService.restoreFromBytesForTest(
      textBackup,
      selection: textOnly,
      skipPostRestoreMigration: true,
    );
    expect(await files.read('shared/note.txt'), [2]);
    expect(await files.read('shared/photo.jpg'), [9]);
    expect(await files.read('shared/unknown.bin'), [9]);
    expect(await files.read('shared/voice.wav'), [9]);
    expect(await files.read('shared/VOICE.WAV.txt'), [5]);
    expect(await files.read('shared/README.txt'), [7]);

    await BackupService.clearSelectedData(
      const BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        pictures: false,
        audio: true,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      ),
    );
    expect(await files.read('shared/README.txt'), [7]);
    await expectLater(
      files.read('shared/voice.wav'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(await files.read('shared/VOICE.WAV.txt'), [5]);
    await expectLater(
      files.read('shared/straße.wav'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(await files.read('shared/STRASSE.WAV.txt'), [5, 1]);
    await expectLater(
      files.read('shared/café.wav'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(await files.read('shared/cafe\u0301.wav.txt'), [5, 2]);

    final unselectedCollision = Archive()
      ..addFile(
        ArchiveFile(
          'manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 3,
                  'createdAt': DateTime(2025).toIso8601String(),
                  'appVersion': 'legacy-test',
                  'dataParts': ['texts'],
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 3,
              'createdAt': DateTime(2025).toIso8601String(),
              'appVersion': 'legacy-test',
              'dataParts': ['texts'],
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'directory_manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 1,
                  'folders': {'texts': <String>[]},
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 1,
              'folders': {'texts': <String>[]},
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile('texts/shared/PHOTO.JPG', 1, Uint8List.fromList([4])),
      );
    BackupService.restorePathsCaseInsensitiveForTesting = true;
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(unselectedCollision)),
        selection: textOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    BackupService.restorePathsCaseInsensitiveForTesting = null;
    expect(await files.read('shared/photo.jpg'), [9]);
    expect(
      (await files.list('shared'))
          .any((entry) => entry.path == 'shared/empty' && entry.isFolder),
      isTrue,
    );

    await files.write(
      'shared/prefix-conflict',
      Uint8List.fromList([6]),
      exact: true,
    );
    final livePrefixCollision = Archive()
      ..addFile(
        ArchiveFile(
          'manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 3,
                  'createdAt': DateTime(2025).toIso8601String(),
                  'appVersion': 'legacy-test',
                  'dataParts': ['texts'],
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 3,
              'createdAt': DateTime(2025).toIso8601String(),
              'appVersion': 'legacy-test',
              'dataParts': ['texts'],
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'directory_manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 1,
                  'folders': {'texts': <String>[]},
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 1,
              'folders': {'texts': <String>[]},
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'texts/shared/prefix-conflict/note.txt',
          1,
          Uint8List.fromList([3]),
        ),
      );
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(livePrefixCollision)),
        selection: textOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await files.read('shared/prefix-conflict'), [6]);
    expect(await files.read('shared/note.txt'), [2]);

    await files.createFolder('shared/folder-name.txt', exact: true);
    await files.write(
      'shared/folder-name.txt/nested.txt',
      Uint8List.fromList([6, 1]),
      exact: true,
    );
    final selectedPrefixCollision = Archive()
      ..addFile(
        ArchiveFile(
          'manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 3,
                  'createdAt': DateTime(2025).toIso8601String(),
                  'appVersion': 'legacy-test',
                  'dataParts': ['texts'],
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 3,
              'createdAt': DateTime(2025).toIso8601String(),
              'appVersion': 'legacy-test',
              'dataParts': ['texts'],
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'directory_manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 1,
                  'folders': {'texts': <String>[]},
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 1,
              'folders': {'texts': <String>[]},
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile('texts/shared/folder-name.txt', 1, Uint8List.fromList([3])),
      );
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(selectedPrefixCollision)),
        selection: textOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await files.read('shared/folder-name.txt/nested.txt'), [6, 1]);

    await files.createFolder('shared/empty-target.txt', exact: true);
    final emptyFolderCollision = Archive();
    for (final entry in selectedPrefixCollision.files) {
      if (entry.name == 'texts/shared/folder-name.txt') {
        emptyFolderCollision.addFile(
          ArchiveFile(
            'texts/shared/empty-target.txt',
            entry.size,
            entry.content,
          ),
        );
      } else {
        emptyFolderCollision.addFile(
          ArchiveFile(entry.name, entry.size, entry.content),
        );
      }
    }
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(emptyFolderCollision)),
        selection: textOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(
      (await files.list('shared')).any(
        (entry) => entry.path == 'shared/empty-target.txt' && entry.isFolder,
      ),
      isTrue,
    );

    await files.createFolder('shared/STRASSE.TXT', exact: true);
    await files.write(
      'shared/STRASSE.TXT/nested.bin',
      Uint8List.fromList([6, 4]),
      exact: true,
    );
    final expandingCaseCollision = Archive()
      ..addFile(
        ArchiveFile(
          'manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 3,
                  'createdAt': DateTime(2025).toIso8601String(),
                  'appVersion': 'legacy-test',
                  'dataParts': ['texts'],
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 3,
              'createdAt': DateTime(2025).toIso8601String(),
              'appVersion': 'legacy-test',
              'dataParts': ['texts'],
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'directory_manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 1,
                  'folders': {'texts': <String>[]},
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 1,
              'folders': {'texts': <String>[]},
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile('texts/shared/straße.txt', 1, Uint8List.fromList([3])),
      );
    BackupService.restorePathsCaseInsensitiveForTesting = true;
    BackupService.restorePathsCaseExpansionInsensitiveForTesting = true;
    try {
      await expectLater(
        BackupService.restoreFromBytesForTest(
          Uint8List.fromList(ZipEncoder().encode(expandingCaseCollision)),
          selection: textOnly,
          skipMissingCategories: true,
        ),
        throwsA(isA<DataManagementPreflightException>()),
      );
    } finally {
      BackupService.restorePathsCaseInsensitiveForTesting = null;
      BackupService.restorePathsCaseExpansionInsensitiveForTesting = null;
    }
    expect(await files.read('shared/STRASSE.TXT/nested.bin'), [6, 4]);

    await files.write(
      'shared/folder-conflict',
      Uint8List.fromList([6, 2]),
      exact: true,
    );
    final liveFolderCollision = Archive()
      ..addFile(
        ArchiveFile(
          'manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 3,
                  'createdAt': DateTime(2025).toIso8601String(),
                  'appVersion': 'legacy-test',
                  'dataParts': ['texts'],
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 3,
              'createdAt': DateTime(2025).toIso8601String(),
              'appVersion': 'legacy-test',
              'dataParts': ['texts'],
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'directory_manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 1,
                  'folders': {
                    'texts': ['shared/folder-conflict'],
                  },
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 1,
              'folders': {
                'texts': ['shared/folder-conflict'],
              },
            }),
          ),
        ),
      );
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(liveFolderCollision)),
        selection: textOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await files.read('shared/folder-conflict'), [6, 2]);

    await files.write(
      'shared/legacy-folder-collision',
      Uint8List.fromList([6, 5]),
      exact: true,
    );
    final legacyFolderCollision = Archive();
    void addLegacyJson(String name, Object value) {
      final content = utf8.encode(jsonEncode(value));
      legacyFolderCollision.addFile(ArchiveFile(name, content.length, content));
    }

    addLegacyJson('manifest.json', {
      'version': 2,
      'createdAt': DateTime(2025).toIso8601String(),
      'appVersion': 'legacy-test',
      'dataParts': ['texts'],
    });
    addLegacyJson('stroom_manifest.json', {
      'text_records': <Map<String, Object>>[],
      'text_folders': ['shared/legacy-folder-collision'],
    });
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(legacyFolderCollision)),
        selection: textOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(await files.read('shared/legacy-folder-collision'), [6, 5]);

    await files.write(
      'shared/selected-folder.txt',
      Uint8List.fromList([6, 3]),
      exact: true,
    );
    final selectedFileToFolderRestore = Archive()
      ..addFile(
        ArchiveFile(
          'manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 3,
                  'createdAt': DateTime(2025).toIso8601String(),
                  'appVersion': 'legacy-test',
                  'dataParts': ['texts'],
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 3,
              'createdAt': DateTime(2025).toIso8601String(),
              'appVersion': 'legacy-test',
              'dataParts': ['texts'],
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'directory_manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 1,
                  'folders': {
                    'texts': ['shared/selected-folder.txt'],
                  },
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 1,
              'folders': {
                'texts': ['shared/selected-folder.txt'],
              },
            }),
          ),
        ),
      );
    await BackupService.restoreFromBytesForTest(
      Uint8List.fromList(ZipEncoder().encode(selectedFileToFolderRestore)),
      selection: textOnly,
      skipMissingCategories: true,
    );
    expect(
      (await files.list('shared')).any(
        (entry) => entry.path == 'shared/selected-folder.txt' && entry.isFolder,
      ),
      isTrue,
    );
    final archiveFileFolderCollision = Archive();
    for (final entry in selectedFileToFolderRestore.files) {
      archiveFileFolderCollision.addFile(
        ArchiveFile(entry.name, entry.size, entry.content),
      );
    }
    archiveFileFolderCollision.addFile(
      ArchiveFile(
        'texts/shared/selected-folder.txt',
        1,
        Uint8List.fromList([3]),
      ),
    );
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(archiveFileFolderCollision)),
        selection: textOnly,
        skipMissingCategories: true,
      ),
      throwsA(isA<DataManagementPreflightException>()),
    );
    expect(
      (await files.list('shared')).any(
        (entry) => entry.path == 'shared/selected-folder.txt' && entry.isFolder,
      ),
      isTrue,
    );

    await files.write(
      'shared/collision.txt',
      Uint8List.fromList([7]),
      exact: true,
    );
    final legacyCollision = Archive()
      ..addFile(
        ArchiveFile(
          'manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 3,
                  'createdAt': DateTime(2025).toIso8601String(),
                  'appVersion': 'legacy-test',
                  'dataParts': ['pictures', 'texts'],
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 3,
              'createdAt': DateTime(2025).toIso8601String(),
              'appVersion': 'legacy-test',
              'dataParts': ['pictures', 'texts'],
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'directory_manifest.json',
          utf8
              .encode(
                jsonEncode({
                  'version': 1,
                  'folders': {'pictures': <String>[], 'texts': <String>[]},
                }),
              )
              .length,
          utf8.encode(
            jsonEncode({
              'version': 1,
              'folders': {'pictures': <String>[], 'texts': <String>[]},
            }),
          ),
        ),
      )
      ..addFile(
        ArchiveFile(
          'pictures/shared/collision.txt',
          1,
          Uint8List.fromList([1]),
        ),
      )
      ..addFile(
        ArchiveFile('texts/shared/collision.txt', 1, Uint8List.fromList([2])),
      );
    await expectLater(
      BackupService.restoreFromBytesForTest(
        Uint8List.fromList(ZipEncoder().encode(legacyCollision)),
        selection: const BackupSelection(
          chatRecordsAndAttachments: false,
          settings: false,
          pictures: true,
          audio: false,
          videos: false,
          texts: true,
          tasks: false,
          ankiData: false,
          browserCookies: false,
        ),
        skipMissingCategories: true,
      ),
      throwsA(isA<Exception>()),
    );
    expect(await files.read('shared/collision.txt'), [7]);

    await BackupService.clearSelectedData(
      const BackupSelection(
        chatRecordsAndAttachments: false,
        settings: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      ),
    );
    expect(await files.read('shared/unknown.bin'), [9]);
    expect(
      (await files.list('shared'))
          .any((entry) => entry.path == 'shared/empty' && entry.isFolder),
      isFalse,
    );
  });
}

const _unifiedUnknownArchivePrefix = 'unclassified_files';

int _zipLocalEntryDataOffset(Uint8List zip, String path) {
  final expectedName = utf8.encode(path);
  for (var offset = 0; offset + 30 <= zip.length; offset++) {
    if (zip[offset] != 0x50 ||
        zip[offset + 1] != 0x4b ||
        zip[offset + 2] != 0x03 ||
        zip[offset + 3] != 0x04) {
      continue;
    }
    final header = ByteData.sublistView(zip, offset, offset + 30);
    final nameLength = header.getUint16(26, Endian.little);
    final extraLength = header.getUint16(28, Endian.little);
    final nameStart = offset + 30;
    var matches = nameLength == expectedName.length;
    for (var index = 0; matches && index < nameLength; index++) {
      matches = zip[nameStart + index] == expectedName[index];
    }
    if (matches) return nameStart + nameLength + extraLength;
    offset = nameStart + nameLength + extraLength - 1;
  }
  throw StateError('ZIP entry not found: $path');
}
