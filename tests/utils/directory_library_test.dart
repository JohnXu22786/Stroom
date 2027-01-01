import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:stroom/providers/text_provider.dart';
import 'package:stroom/providers/tts_state_provider.dart';
import 'package:stroom/providers/video_provider.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/utils/audio_source_text_saver.dart';
import 'package:stroom/pages/video_gallery_web_source.dart';
import 'package:stroom/pages/gallery_viewer_page.dart'
    show saveEditedGalleryImageRecord;
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/batch_rename.dart';
import 'package:stroom/widgets/batch_rename_dialog.dart'
    show batchRenameFileItem;
import 'package:stroom/utils/batch_rename_execution.dart';
import 'batch_rename_test.dart' show bridge, file, dir;
import 'directory_library_web_race_stub.dart'
    if (dart.library.js_interop) 'directory_library_web_race_web.dart'
    as webRace;
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/file_record.dart';
import 'package:stroom/utils/image_manifest.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/video_manifest.dart';
import 'package:stroom/utils/tts_audio_saver.dart';

class _UnreadableSource extends DirectoryStore {
  _UnreadableSource.native(String base)
      : super.native('tts_audio', documentsPath: base);
  _UnreadableSource.web(String db) : super.web('tts_audio', databaseName: db);
  @override
  Future<Uint8List> read(String path, {int? maxBytes}) async =>
      throw Exception('unreadable');
}

class _UnreadablePrimary extends DirectoryStore {
  final String primaryPath;
  _UnreadablePrimary.native(String base, this.primaryPath)
      : super.native('tts_audio', documentsPath: base);
  _UnreadablePrimary.web(String db, this.primaryPath)
      : super.web('tts_audio', databaseName: db);
  @override
  Future<Uint8List> read(String path, {int? maxBytes}) async {
    if (path == primaryPath)
      throw StateError('primary payload must not be read');
    return super.read(path, maxBytes: maxBytes);
  }
}

class _FailStat extends DirectoryStore {
  _FailStat.native(String base) : super.native('texts', documentsPath: base);
  _FailStat.web(String db) : super.web('texts', databaseName: db);
  @override
  Future<DirectoryFileStat> stat(String path) async =>
      throw Exception('stat failed');
}

class _FailDelete extends DirectoryStore {
  String failure = 'clip.wav.txt';
  _FailDelete.native(String base)
      : super.native('tts_audio', documentsPath: base);
  _FailDelete.web(String db) : super.web('tts_audio', databaseName: db);

  @override
  Future<void> delete(String path,
      {bool fileOnly = false, bool folderOnly = false}) async {
    if (path == failure) throw StateError('Delete failed');
    await super.delete(path, fileOnly: fileOnly, folderOnly: folderOnly);
  }
}

class _ReplaceAudioOnCompanion extends DirectoryStore {
  _ReplaceAudioOnCompanion.native(String base)
      : super.native('tts_audio', documentsPath: base);
  _ReplaceAudioOnCompanion.web(String db)
      : super.web('tts_audio', databaseName: db);

  bool replaced = false;

  @override
  Future<String> writeCreatedWithVersion(
    String path,
    Uint8List bytes,
    DateTime modified, {
    bool reserveCompanion = false,
    Uint8List? expectedBytes,
    String? expectedFingerprint,
    ({String source, String version})? expected,
    Future<void> Function(String stagedPath, String targetPath)? beforeStage,
    String? webReceiptKey,
    Future<Uint8List> Function(String targetPath)? webReceipt,
    Future<void> Function()? afterDestinationCheck,
  }) async {
    if (path == 'lesson.wav.txt' && !replaced) {
      replaced = true;
      await write(
        'lesson.wav',
        Uint8List.fromList([7, 8, 9]),
        replace: true,
      );
    }
    return super.writeCreatedWithVersion(
      path,
      bytes,
      modified,
      reserveCompanion: reserveCompanion,
      expected: expected,
      expectedBytes: expectedBytes,
      expectedFingerprint: expectedFingerprint,
      beforeStage: beforeStage,
      webReceiptKey: webReceiptKey,
      webReceipt: webReceipt,
      afterDestinationCheck: afterDestinationCheck,
    );
  }
}

class _ReplaceAudioBeforeSourceEdit extends DirectoryStore {
  _ReplaceAudioBeforeSourceEdit.native(String base, this.audioPath)
      : databaseName = null,
        super.native('tts_audio', documentsPath: base);
  _ReplaceAudioBeforeSourceEdit.web(String db, this.audioPath)
      : databaseName = db,
        super.web('tts_audio', databaseName: db);

  final String audioPath;
  final String? databaseName;
  bool replaced = false;
  bool retainedVersion = false;
  String? previousVersion;
  String? replacementVersion;

  @override
  Future<String> edit(
    String path,
    Uint8List bytes, {
    required String source,
    required String before,
    required Future<void> Function(String) prepare,
    Uint8List? expectedBytes,
    String? expectedFingerprint,
    String? guardPath,
    String? guardVersion,
    Uint8List? guardBytes,
    String? guardFingerprint,
    Future<void> Function()? afterPrimaryGuardCheck,
  }) async {
    if (path.startsWith('$audioPath.') && path.toLowerCase().endsWith('.txt')) {
      replaced = true;
      final previous = await stat(audioPath);
      previousVersion = await version(audioPath);
      await write(audioPath, Uint8List.fromList([9]),
          replace: true, exact: true);
      if (kIsWeb) {
        await webRace.replaceWithSameModified(
          databaseName!,
          'tts_audio/$audioPath',
          Uint8List.fromList([9]),
          previous.modified,
        );
        replacementVersion = await version(audioPath);
        retainedVersion = replacementVersion == previousVersion;
      } else {
        await File((await nativePath(audioPath))!)
            .setLastModified(previous.modified);
        replacementVersion = await version(audioPath);
        retainedVersion = replacementVersion == previousVersion;
      }
    }
    return super.edit(
      path,
      bytes,
      source: source,
      before: before,
      prepare: prepare,
      expectedBytes: expectedBytes,
      expectedFingerprint: expectedFingerprint,
      guardPath: guardPath,
      guardVersion: guardVersion,
      guardBytes: guardBytes,
      guardFingerprint: guardFingerprint,
      afterPrimaryGuardCheck: afterPrimaryGuardCheck,
    );
  }
}

void main() {
  late Directory base;
  const db = 'stroom_library_test';
  final bytes = Uint8List.fromList([1, 2]);
  DirectoryStore open(String root) => kIsWeb
      ? DirectoryStore.web(root, databaseName: db)
      : DirectoryStore.native(root, documentsPath: base.path);

  setUp(() async {
    if (!kIsWeb) base = await Directory.systemTemp.createTemp();
    DirectoryMode.enabled = true;
    DirectoryMode.open = open;
  });
  tearDown(() async {
    DirectoryMode.enabled = false;
    DirectoryMode.open = null;
    DirectoryMode.onChange = null;
    if (kIsWeb) {
      await idbFactoryBrowser.deleteDatabase(db);
    } else {
      await base.delete(recursive: true);
    }
  });

  if (!kIsWeb) {
    for (final swap in [false, true]) {
      test('failed native registration cleans only its own import, swap=$swap',
          () async {
        DirectoryMode.unified = true;
        addTearDown(() => DirectoryMode.unified = false);
        final source = await File('${base.path}/download').writeAsBytes(bytes);
        final target = File('${base.path}/files/clip.wav');
        final subscription = DirectoryStore.invalidations.listen((event) {
          if (event.path != 'clip.wav' ||
              !target.existsSync() ||
              File('${target.path}.txt').existsSync()) {
            return;
          }
          if (swap) {
            final modified = target.lastModifiedSync();
            target.deleteSync();
            target
              ..writeAsBytesSync([9, 8])
              ..setLastModifiedSync(modified);
          }
          File('${target.path}.txt').writeAsBytesSync(bytes);
        });
        addTearDown(subscription.cancel);
        await expectLater(
            FileManifest.library
                .importNativeFile(source.path, '', 'clip', 'wav', () => false),
            throwsA(isA<DirectoryConflict>()));
        expect(target.existsSync(), swap);
        if (swap) expect(target.readAsBytesSync(), [9, 8]);
      });
    }
    for (final late in [false, true]) {
      test('native safety unified audio reserves companion, late=$late',
          () async {
        DirectoryMode.unified = true;
        addTearDown(() => DirectoryMode.unified = false);
        final store = open('files');
        final source = await File('${base.path}/download').writeAsBytes(bytes);
        const companion = 'clip.wav.txt';
        if (!late) await store.write(companion, bytes);
        var published = false;
        final subscription = DirectoryStore.invalidations.listen((event) {
          if (event.path == 'clip.wav') {
            published |= File('${base.path}/files/clip.wav').existsSync();
          }
        });
        addTearDown(subscription.cancel);
        final imported = FileManifest.library
            .importNativeFile(source.path, '', 'clip', 'wav', () {
          if (late) {
            File('${base.path}/files/$companion').writeAsBytesSync(bytes);
          }
          return false;
        });
        if (late) {
          await expectLater(imported, throwsA(isA<DirectoryConflict>()));
        } else {
          expect((await imported).id, 'clip (2).wav');
        }
        expect(published, isFalse);
        expect(await store.read(companion), bytes);
        expect((await store.scanFiles()).keys, isNot(contains('clip.wav')));
      });
    }
  }

  test('committed in-place edit still succeeds when metadata is unavailable',
      () async {
    final store = open('texts');
    await store.write('notes.txt', bytes);
    DirectoryMode.open =
        (_) => kIsWeb ? _FailStat.web(db) : _FailStat.native(base.path);
    final saved = await TextManifest.library
        .replace('notes.txt', '', 'notes', 'txt', Uint8List(3));
    expect(saved.size, 3);
    expect(await store.read(saved.id), Uint8List(3));
  });

  test('gallery edits create independent copies for multibyte source names',
      () async {
    final original =
        await ImageManifest.library.save('', '文' * 83, 'jpg', bytes);
    final first = await saveEditedGalleryImageRecord(original, Uint8List(3),
        isSaveAs: true);
    final second = await saveEditedGalleryImageRecord(original, Uint8List(4),
        isSaveAs: true);
    final store = open('pictures');
    expect(await store.read(original.id), bytes);
    expect(await store.read(first.id), Uint8List(3));
    expect(await store.read(second.id), Uint8List(4));
    expect(first.name, endsWith('_edited'));
    expect(second.name, endsWith(' (2)'));
  });

  test('long multibyte collision preserves room for the audio companion',
      () async {
    final name = '文' * 82;
    final audio = FileManifest.library;
    final record = await audio.save('', name, 'wav', bytes,
        sourceText: Uint8List.fromList([65]));
    await audio.copyFile(record.id, '', name);
    final directImport = await audio.save(
      '',
      name,
      'wav',
      Uint8List.fromList([3, 4, 5]),
    );
    final records = await audio.records();
    expect(records, hasLength(3));
    final copied = records.singleWhere(
      (item) => item.id != record.id && item.id != directImport.id,
    );
    for (final item in records) {
      expect(utf8.encode(item.id).length, lessThanOrEqualTo(251));
      expect(utf8.encode('${item.id}.txt').length, lessThanOrEqualTo(255));
    }
    expect(await readRegenerationText(record), 'A');
    expect(await readRegenerationText(copied), 'A');
    expect(await readRegenerationText(directImport), isEmpty);
    expect(await audio.read(directImport.id), [3, 4, 5]);
  });

  test('audio save skips an existing audio and source-text family', () async {
    final store = open('tts_audio');
    await store.write('lesson.wav', Uint8List.fromList([7]), exact: true);
    await store.write('lesson.wav.txt', Uint8List.fromList([9]), exact: true);

    final saved = await FileManifest.library.save('', 'lesson', 'wav', bytes);

    expect(saved.id, 'lesson (2).wav');
    expect(await store.read('lesson.wav'), [7]);
    expect(await store.read('lesson.wav.txt'), [9]);
    expect(await store.read(saved.id), bytes);
  });

  test('audio save preserves a replacement made before companion publish',
      () async {
    final raceStore = kIsWeb
        ? _ReplaceAudioOnCompanion.web(db)
        : _ReplaceAudioOnCompanion.native(base.path);
    DirectoryMode.open = (_) => raceStore;

    await expectLater(
      FileManifest.library.save(
        '',
        'lesson',
        'wav',
        Uint8List.fromList([1]),
        sourceText: Uint8List.fromList([2]),
      ),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );

    expect(await raceStore.read('lesson.wav'), [7, 8, 9]);
    await expectLater(
      raceStore.read('lesson.wav.txt'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
  });

  test('storage root failure is distinct from a missing entry', () async {
    final library = FileManifest.library;
    expect(await library.read('missing.wav.txt'), isNull);
    expect(await library.resolve('missing.wav'), isNull);
    DirectoryMode.open = (_) => throw StateError('Invalid storage root');
    await expectLater(library.read('missing.wav.txt'), throwsStateError);
    await expectLater(library.resolve('missing.wav'), throwsStateError);
  });

  test('a valid file with a whitespace stem can be edited, copied and restored',
      () async {
    final store = open('texts');
    await store.write(' .txt', bytes);
    final library = TextManifest.library;
    final item = (await library.records()).single;
    expect(item.name, ' ');
    await library.replace(item.id, '', item.name, item.format, Uint8List(3));
    await library.copyFile(item.id, '');
    await library.renameFile(item.id, 'new');
    await library.renameFile('new.txt', item.name);
    expect(await store.read(item.id), Uint8List(3));
    expect(await library.records(), hasLength(2));
  });

  test('unreadable source cannot be overwritten', () async {
    final item = await FileManifest.library
        .save('', 'audio', 'wav', bytes, sourceText: Uint8List.fromList([65]));
    DirectoryMode.open = (_) => kIsWeb
        ? _UnreadableSource.web(db)
        : _UnreadableSource.native(base.path);
    await expectLater(saveAudioSourceText(item.id, 'replace'), throwsException);
    expect(await open('tts_audio').read('audio.wav.txt'), [65]);
  });

  test('long audio name without room for a companion has no source text',
      () async {
    final saved = await FileManifest.library.save('', 'a' * 248, 'wav', bytes);
    expect(canStoreAudioSource(saved.id), isFalse);
    expect(await readRegenerationText(saved), isEmpty);
  });

  test('new save does not leave a file if destination stat fails', () async {
    final store = open('texts');
    DirectoryMode.open =
        (_) => kIsWeb ? _FailStat.web(db) : _FailStat.native(base.path);
    await expectLater(
        TextManifest.library.save('', 'notes', 'txt', bytes), throwsException);
    expect(await store.list(), isEmpty);
  });

  test('replacement rolls back the new file if destination stat fails',
      () async {
    final store = open('texts');
    await store.write('old.txt', bytes);
    DirectoryMode.open =
        (_) => kIsWeb ? _FailStat.web(db) : _FailStat.native(base.path);
    await expectLater(
        TextManifest.library.replace('old.txt', '', 'new', 'txt', Uint8List(3)),
        throwsException);
    expect((await store.list()).single.path, 'old.txt');
    expect(await store.read('old.txt'), bytes);
  });

  test('case-only edit does not silently overwrite the source', () async {
    final library = TextManifest.library;
    await library.save('', 'Report', 'MD', bytes);
    await expectLater(
        library.replace('Report.MD', '', 'report', 'md', Uint8List(0)),
        throwsA(isA<DirectoryConflict>()));
    expect(await open('texts').read('Report.MD'), bytes);
  });

  test('ordered change hooks cannot overtake a delayed predecessor', () async {
    final library = TextManifest.library;
    await library.save('', 'a', 'txt', bytes);
    final started = Completer<void>();
    final release = Completer<void>();
    final changes = <String>[];
    DirectoryMode.onChange = (_, from, to) async {
      if (from == 'a.txt') {
        started.complete();
        await release.future;
      }
      changes.add(from);
    };
    final first = library.renameFile('a.txt', 'b');
    await started.future;
    final second = library.renameFile('b.txt', 'c');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    release.complete();
    await Future.wait([first, second]);
    expect(changes, ['a.txt', 'b.txt']);
  });

  test('refresh sees outside edits and format changes preserve bytes',
      () async {
    final store = open('texts');
    await store.createFolder('docs');
    await store.write('docs/a.txt', bytes);
    final provider = TextRecordsNotifier();
    addTearDown(provider.dispose);
    await provider.loadRecords();
    await provider.renameRecord('docs/a.txt', 'b', format: 'md');
    expect(await store.read('docs/b.md'), bytes);
    await store.write('docs/b.md', Uint8List(5), replace: true);
    final record = (await TextManifest.loadRecordsStrict()).single;
    expect(record.storagePath, 'docs/b.md');
    expect(record.size, 5);
    expect(record.format, 'md');
    expect(await TextManifest.saveTextRecordIfUnique(record, 'no'), isFalse);
    await TextManifest.updateTextRecord(record, 'edited');
    expect(await TextManifest.readText(record.storagePath), 'edited');
    await store.delete(record.id);
    expect(await TextManifest.loadRecords(), isEmpty);
  });

  test('image copies have independent bytes and deletion is file only',
      () async {
    final DirectoryLibrary<ImageRecord> library = ImageManifest.library;
    await library.save('', 'one', 'jpg', bytes);
    await library.copyFile('one.jpg', '', 'two');
    await open('pictures').write('one.jpg', Uint8List(0), replace: true);
    expect(await ImageManifest.readFile('two.jpg'), bytes);
    await ImageManifest.deleteRecords(['one.jpg', 'two.jpg']);
    expect(await ImageManifest.loadRecords(), isEmpty);
    await ImageManifest.addFolder('one.jpg');
    await expectLater(ImageManifest.deleteRecord('one.jpg'), throwsStateError);
    expect(await ImageManifest.getAllFolders(), {'one.jpg'});
  });

  test('video folder operations preserve empty children and notify moves',
      () async {
    final changes = <String>[];
    DirectoryMode.onChange = (root, old, target) async {
      changes.add('$root:$old:$target');
    };
    final provider = VideoRecordsNotifier();
    addTearDown(provider.dispose);
    await provider.createFolder('a');
    await provider.createFolder('a/empty');
    await provider.createFolder('b');
    await open('videos').write('a/movie.mp4', bytes);
    await provider.copyFolder('a', 'b');
    await provider.renameFolder('b/a', 'copy');
    await provider.deleteFolder('a');
    expect(
        await VideoManifest.getAllFolders(), {'b', 'b/copy', 'b/copy/empty'});
    expect((await VideoManifest.loadRecords()).single.storagePath,
        'b/copy/movie.mp4');
    if (kIsWeb) {
      final key = await VideoManifest.readFilePath('b/copy/movie.mp4');
      final url = await createVideoGalleryWebSource(key!, 'video/mp4');
      expect(url, startsWith('blob:'));
      revokeVideoGalleryWebSource(url);
    }
    expect(changes, ['videos:b/a:b/copy', 'videos:a:null']);
  });

  test('audio scan leaves companion contents for on-demand reads', () async {
    await FileManifest.library
        .save('', 'clip', 'wav', bytes, sourceText: Uint8List.fromList([65]));
    final item = (await FileManifest.loadRecords()).single;
    expect(item.sourceText, isEmpty);
    expect(await readRegenerationText(item), 'A');
  });

  test('audio companion follows rename, copy and delete without overwriting',
      () async {
    final record = await writeTtsAudioAndPublish(
        AudioRecord(
            name: 'song',
            hash: '',
            format: 'wav',
            createdAt: DateTime.now(),
            size: 2),
        bytes,
        Uint8List.fromList([65]));
    expect(record.id, 'song.wav');
    await FileManifest.renameRecord(record.id, 'track');
    await FileManifest.library.copyFile('track.wav', '', 'copy');
    await FileManifest.deleteRecord('track.wav');
    expect(
        await readRegenerationText((await FileManifest.loadRecords()).single),
        'A');
    final store = open('tts_audio');
    await store.write('occupied.wav.txt', bytes);
    await expectLater(FileManifest.renameRecord('copy.wav', 'occupied'),
        throwsA(isA<DirectoryConflict>()));
    expect(await store.read('occupied.wav.txt'), bytes);
    expect(await store.read('copy.wav'), bytes);
    expect(await store.read('copy.wav.txt'), [65]);
    final stale = (await FileManifest.loadRecords()).single;
    await saveAudioSourceText('copy.wav', 'edited');
    expect(await readRegenerationText(stale), 'edited');
    expect(
        await readRegenerationText((await FileManifest.loadRecords()).single),
        'edited');
  });

  test('typed audio operations retain and remove mixed-case companions',
      () async {
    final audio = FileManifest.library;
    final store = open('tts_audio');
    await audio.save('', 'mixed', 'wav', bytes);
    await File('${base.path}/tts_audio/mixed.wav.TXT')
        .writeAsBytes(Uint8List.fromList([65]));

    await audio.copyFile('mixed.wav', '', 'copy');
    expect(await store.read('copy.wav.TXT'), [65]);
    await audio.renameFile('mixed.wav', 'renamed');
    expect(await store.read('renamed.wav.TXT'), [65]);
    expect(
        await File('${base.path}/tts_audio/mixed.wav.TXT').exists(), isFalse);
    await audio.delete('renamed.wav');
    expect(
        await File('${base.path}/tts_audio/renamed.wav.txt').exists(), isFalse);
    expect(await store.read('copy.wav.TXT'), [65]);

    await audio.save('', 'ambiguous', 'wav', bytes);
    await store.write('ambiguous.wav.txt', Uint8List.fromList([2]),
        exact: true);
    await File('${base.path}/tts_audio/ambiguous.wav.TXT')
        .writeAsBytes(Uint8List.fromList([3]));
    await expectLater(
      readAudioSourceText('ambiguous.wav'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    await expectLater(
      audio.delete('ambiguous.wav'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(await store.read('ambiguous.wav.txt'), [2]);
    expect(await store.read('ambiguous.wav.TXT'), [3]);
  }, skip: kIsWeb);

  test('batch rename moves exact-spelling audio companion with .TXT suffix',
      () async {
    final audio = FileManifest.library;
    final store = open('tts_audio');
    await audio.save('', 'track', 'wav', bytes);
    await store.write('track.wav.TXT', Uint8List.fromList([65]), exact: true);

    Future<BatchRenameSnapshot> read() async => BatchRenameSnapshot(
          [
            for (final record in await audio.records())
              batchRenameFileItem(record)
          ],
          await audio.folders(),
          companions: await audio.companionPaths(),
        );
    final initial = await read();
    final plan = computeBatchRenamePlan(
      items: initial.files,
      allFiles: initial.files,
      allFolders: initial.folders,
      companions: initial.companions,
      bridge: bridge,
      config: const BatchRenameConfig(),
      overrides: {initial.files.single.key: 'renamed'},
    );
    expect(plan.canApply, isTrue);
    final result = await executeBatchRename(
      plan: plan,
      bridge: bridge,
      readSnapshot: read,
      renameFile: audio.renameFile,
      renameFolder: audio.renameFolder,
    );
    expect(result.error, isNull);
    expect(await store.read('renamed.wav.TXT'), [65]);
    expect((await store.list()).map((entry) => entry.path),
        isNot(contains('track.wav.TXT')));
  });

  test('audio source save does not read primary payload', () async {
    final audio = FileManifest.library;
    final item = await audio.save('', 'large', 'wav', bytes,
        sourceText: Uint8List.fromList([65]));
    DirectoryMode.open = (_) => kIsWeb
        ? _UnreadablePrimary.web(db, item.id)
        : _UnreadablePrimary.native(base.path, item.id);

    await expectLater(saveAudioSourceText(item.id, 'updated'), completes);
    expect(
        await open('tts_audio').read('large.wav.txt'), utf8.encode('updated'));
  });

  test('source edits reject a primary replaced during publication', () async {
    final library = FileManifest.library;
    var original = await library.save(
      '',
      'source-race',
      'wav',
      Uint8List.fromList([1]),
      sourceText: Uint8List.fromList([65]),
    );
    if (!kIsWeb) {
      final primary = await open('tts_audio').nativePath(original.id);
      await File(primary!).setLastModified(DateTime.fromMillisecondsSinceEpoch(
          DateTime.now().millisecondsSinceEpoch - 1000));
      original = (await library.records()).single;
    }
    final store = open('tts_audio');
    final sourceVersion = await library.sourceVersion(original.id);
    final racingStore = kIsWeb
        ? _ReplaceAudioBeforeSourceEdit.web(db, original.id)
        : _ReplaceAudioBeforeSourceEdit.native(base.path, original.id);
    DirectoryMode.open = (_) => racingStore;

    await expectLater(
      saveAudioSourceText(
        original.id,
        'must not publish',
        expectedVersion: original.fileVersion,
        expectedSource: sourceVersion,
      ),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(racingStore.replaced, isTrue);
    expect(racingStore.retainedVersion, isTrue,
        reason:
            '${racingStore.previousVersion} != ${racingStore.replacementVersion}');
    expect(await store.read('source-race.wav'), Uint8List.fromList([9]));
    expect(await store.read('source-race.wav.txt'), Uint8List.fromList([65]));
  });

  test('file size and modification time persist across fresh library scans',
      () async {
    final before = DateTime.now().subtract(const Duration(seconds: 2));
    await open('texts').write('report.md', bytes);
    final first = (await TextManifest.loadRecords()).single;
    final second = (await TextManifest.loadRecords()).single;
    expect(second.modifiedAt, first.modifiedAt);
    expect(first.modifiedAt.isAfter(before), isTrue);
    expect(second.size, 2);
  });

  for (final folder in ['a', ' a']) {
    test(
        'batch rename updates path keys and undo restores nested files in "$folder"',
        () async {
      final store = open('texts');
      await store.createFolder(folder);
      await store.write('$folder/n.TXT', bytes);
      Future<BatchRenameSnapshot> read() async => BatchRenameSnapshot([
            for (final r in await TextManifest.loadRecords())
              batchRenameFileItem(r)
          ], await TextManifest.getAllFolders());
      final initial = await read();
      final plan = computeBatchRenamePlan(
          items: [dir(folder), ...initial.files],
          allFiles: initial.files,
          allFolders: initial.folders,
          bridge: bridge,
          config: const BatchRenameConfig(
              insert: BatchInsertOp(enabled: true, text: 'new_')));
      final preview = plan.results.singleWhere((r) => !r.item.isFolder);
      expect(preview.oldDisplay, 'n.TXT');
      expect(preview.newDisplay, 'new_n.TXT');
      final result = await executeBatchRename(
          plan: plan,
          bridge: bridge,
          readSnapshot: read,
          renameFile: TextManifest.renameRecord,
          renameFolder: TextManifest.library.renameFolder);
      expect(result.error, isNull);
      expect(await store.read('new_$folder/new_n.TXT'), bytes);
      final change = result.completed.singleWhere((e) => !e.forward.isFolder);
      expect(change.sourcePath, '$folder/n.TXT');
      expect(change.targetPath, '$folder/new_n.TXT');
      final undo = await undoBatchRename(
          execution: result,
          readSnapshot: read,
          renameFile: TextManifest.renameRecord,
          renameFolder: TextManifest.library.renameFolder);
      expect(undo.error, isNull);
      expect(await store.read('$folder/n.TXT'), bytes);
    });
  }

  test('export names retain the extension spelling or lack of one', () async {
    final store = open('texts');
    await store.write('README', bytes);
    await store.write('Document.MD', bytes);
    final records = await TextManifest.loadRecords();
    expect(records.map((r) => r.visibleFileName),
        unorderedEquals(['README', 'Document.MD']));
  });

  test(
      'batch preview and execution share a case-insensitive file and folder namespace',
      () async {
    final store = open('texts');
    await store.write('a.txt', bytes);
    await store.createFolder('REPORT.TXT');
    await store.write('Report (2).txt', bytes);
    Future<BatchRenameSnapshot> read() async => BatchRenameSnapshot(
        (await TextManifest.loadRecords()).map(batchRenameFileItem).toList(),
        await TextManifest.getAllFolders());
    final initial = await read();
    final item = initial.files.firstWhere((e) => e.id == 'a.txt');
    BatchRenamePlan preview(BatchRenameConflictStrategy strategy) =>
        computeBatchRenamePlan(
            items: [item],
            config: BatchRenameConfig(conflictStrategy: strategy),
            bridge: bridge,
            allFolders: initial.folders,
            allFiles: initial.files,
            overrides: {item.key: 'report'});
    expect(preview(BatchRenameConflictStrategy.block).canApply, isFalse);
    final plan = preview(BatchRenameConflictStrategy.numberSuffix);
    expect(plan.results.single.newDisplay, 'report (3).txt');
    final result = await executeBatchRename(
        plan: plan,
        bridge: bridge,
        readSnapshot: read,
        renameFile: TextManifest.renameRecord,
        renameFolder: TextManifest.library.renameFolder);
    expect(result.error, isNull);
    expect(await store.read('report (3).txt'), bytes);
  });

  test('external case variants never strand an audio move', () async {
    final audio = FileManifest.library;
    await audio.save('', 'a', 'wav', bytes, sourceText: bytes);
    final twin = File('${base.path}/tts_audio/A.wav');
    if (await twin.exists()) return;
    await twin.writeAsBytes([66]);
    final store = open('tts_audio');
    await store.write('b.wav.txt', Uint8List(4));
    await expectLater(
        audio.renameFile('a.wav', 'b'), throwsA(isA<DirectoryConflict>()));
    expect(await store.read('a.wav'), bytes);
    expect(await store.read('A.wav'), [66]);
    expect(await store.read('a.wav.txt'), bytes);
    expect(await store.read('b.wav.txt'), Uint8List(4));
    expect(await audio.read('b.wav'), isNull);
  }, skip: kIsWeb);

  test('batch rejects source case variants that would block undo', () {
    final item = file('a.txt', 'a');
    final plan = computeBatchRenamePlan(
        items: [item],
        config: const BatchRenameConfig(),
        bridge: bridge,
        allFolders: {},
        allFiles: [item, file('A.txt', 'A')],
        overrides: {item.key: 'new'});
    expect(plan.canApply, isFalse);
  });

  test('audio batch validates companion destinations before the first write',
      () async {
    final audio = FileManifest.library;
    await audio.save('', 'a', 'wav', bytes);
    await audio.save('', 'b', 'wav', bytes, sourceText: bytes);
    final store = open('tts_audio');
    Future<BatchRenameSnapshot> read() async => BatchRenameSnapshot(
        (await audio.records()).map(batchRenameFileItem).toList(), {},
        companions: await audio.companionPaths());
    final initial = await read();
    BatchRenamePlan preview(String next, {Set<String> folders = const {}}) =>
        computeBatchRenamePlan(
            items: initial.files,
            config: const BatchRenameConfig(),
            bridge: bridge,
            allFolders: folders,
            allFiles: initial.files,
            companions: initial.companions,
            overrides: {
              for (final item in initial.files)
                item.key: item.name == 'a' ? 'ok' : next
            });
    final writes = <String>[];
    Future<BatchRenameExecution> run(BatchRenamePlan plan) =>
        executeBatchRename(
            plan: plan,
            bridge: bridge,
            readSnapshot: read,
            renameFile: (from, to) async {
              writes.add(from);
              await audio.renameFile(from, to);
            },
            renameFolder: audio.renameFolder);
    expect(preview('second', folders: {'a.wav.txt'}).canApply, isFalse);
    final tooLong = preview('文' * 83);
    expect(tooLong.canApply, isFalse);
    expect((await run(tooLong)).error, isNotNull);
    final valid = preview('second');
    expect(valid.canApply, isTrue);
    await store.write('second.wav.txt', bytes);
    expect((await run(valid)).error, isNotNull);
    expect(writes, isEmpty);
    await store.delete('second.wav.txt');
    final applied = await run(valid);
    expect(applied.error, isNull);
    expect(await store.read('second.wav.txt'), bytes);
    final undo = await undoBatchRename(
        execution: applied,
        readSnapshot: read,
        renameFile: audio.renameFile,
        renameFolder: audio.renameFolder);
    expect(undo.error, isNull);
    expect(await store.read('b.wav.txt'), bytes);
  });

  test('invalid physical names block preview and prevent any writes', () async {
    final items = [file('a.txt', 'a'), file('b.txt', 'b')];
    final initial = BatchRenameSnapshot(items, {});
    for (final invalid in ['文' * 84, '.stroom-tmp-file']) {
      final plan = computeBatchRenamePlan(
          items: items,
          config: const BatchRenameConfig(),
          bridge: bridge,
          allFolders: {},
          allFiles: items,
          overrides: {items.first.key: 'ok', items.last.key: invalid});
      final writes = <String>[];
      final result = await executeBatchRename(
          plan: plan,
          bridge: bridge,
          readSnapshot: () async => initial,
          renameFile: (from, to) async => writes.add(to),
          renameFolder: TextManifest.library.renameFolder);
      expect(writes, isEmpty);
      expect(plan.canApply, isFalse);
      expect(plan.results.last.error, isNotNull);
      expect(result.error, isNotNull);
    }
  });

  test('batch rename frees occupied paths and rejects cycles before writing',
      () async {
    final store = open('texts');
    await store.write('a.txt', bytes);
    await store.write('b.txt', Uint8List(0));
    await store.write('x.txt', bytes);
    await store.createFolder('folder.txt');
    Future<BatchRenameSnapshot> read() async => BatchRenameSnapshot(
        [for (final r in await TextManifest.loadRecords()) file(r.id, r.name)],
        await TextManifest.getAllFolders());
    Future<BatchRenameExecution> run(Map<String, String> targets) async {
      final initial = await read();
      final items = [for (final name in targets.keys) file('$name.txt', name)];
      final plan = computeBatchRenamePlan(
          items: items,
          allFiles: initial.files,
          allFolders: initial.folders,
          bridge: bridge,
          config: const BatchRenameConfig(),
          overrides: {for (final item in items) item.key: targets[item.name]!});
      if (targets['b'] == 'a') {
        expect(plan.canApply, isFalse);
        expect(
            plan.results.where((r) => r.error != null).map((r) => r.item.name),
            unorderedEquals(['a', 'b']));
      }
      return executeBatchRename(
          plan: plan,
          bridge: bridge,
          readSnapshot: read,
          renameFile: TextManifest.renameRecord,
          renameFolder: TextManifest.library.renameFolder);
    }

    expect((await run({'x': 'y', 'a': 'b', 'b': 'a'})).error,
        'batchDlgConflictError');
    expect((await run({'x': 'y', 'a': 'folder'})).error, isNotNull);
    expect(await store.read('x.txt'), bytes);
    final result = await run({'a': 'b', 'b': 'c'});
    expect(result.error, isNull);
    expect(await store.read('b.txt'), bytes);
    expect(await store.read('c.txt'), isEmpty);
  });

  test('recording collision returns the actual saved name', () async {
    await FileManifest.library.save('', 'recording', 'm4a', bytes);
    final saved =
        await FileManifest.library.save('', 'recording', 'm4a', bytes);
    expect(saved.name, 'recording (2)');
    expect(saved.id, 'recording (2).m4a');
  });

  test('post-save scan failure does not undo successful audio generation',
      () async {
    final notifier = AudioRecordsNotifier();
    addTearDown(notifier.dispose);
    await FileManifest.library.save('', 'recording', 'm4a', bytes);
    DirectoryMode.open = (_) => throw Exception('disk offline');
    await notifier.refreshAfterSave();
    DirectoryMode.open = open;
    await notifier.loadRecords();
    expect(notifier.state.single.name, 'recording');
  });

  test('numbered audio primary cannot become a companion after shortening',
      () async {
    final audio = FileManifest.library;
    final format = 'txt${' ' * 245}x';
    final item = await audio.save('', 'a', format, bytes);
    await audio.save('', 'a (2)', '', bytes);
    await expectLater(
        audio.save('', 'a', format, bytes), throwsA(isA<DirectoryConflict>()));
    await expectLater(
        audio.copyFile(item.id, ''), throwsA(isA<DirectoryConflict>()));
    expect(await audio.read('a (2).txt'), isNull);
    expect(await audio.records(), hasLength(2));
  });

  test('audio primary cannot be saved, copied or renamed as a companion',
      () async {
    final library = FileManifest.library;
    await library.save('', 'recording', '', bytes);
    await expectLater(
        library.save('', 'song.wav.txt', '', bytes), throwsArgumentError);
    await expectLater(
        library.renameFile('recording', 'song.wav.TXT'), throwsArgumentError);
    await expectLater(
        library.copyFile('recording', '', 'song.wav.txt'), throwsArgumentError);
    expect(await open('tts_audio').read('recording'), bytes);
  });

  test('extensionless batch cannot add an extension that undo would preserve',
      () async {
    final item = file('README', 'README', format: '');
    final snapshot = BatchRenameSnapshot([item], {});
    final plan = computeBatchRenamePlan(
        items: [item],
        allFiles: [item],
        allFolders: {},
        bridge: bridge,
        config: const BatchRenameConfig(),
        overrides: {item.key: 'README.v2'});
    expect(plan.canApply, isFalse);
    expect(plan.results.single.error, isNotNull);
    final writes = <String>[];
    final result = await executeBatchRename(
        plan: plan,
        bridge: bridge,
        readSnapshot: () async => snapshot,
        renameFile: (id, name) async => writes.add(name),
        renameFolder: TextManifest.library.renameFolder);
    expect(result.error, isNotNull);
    expect(writes, isEmpty);
  });

  test('rollback keeps audio and source text if either deletion fails',
      () async {
    final store = kIsWeb ? _FailDelete.web(db) : _FailDelete.native(base.path);
    DirectoryMode.open = (_) => store;
    final changes = <String>[];
    DirectoryMode.onChange = (root, path, target) async => changes.add(path);
    final record = await FileManifest.library
        .save('', 'clip', 'wav', bytes, sourceText: bytes);
    final original = await FileManifest.library.replacementVersion(record);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    for (final failing in ['clip.wav.txt', 'clip.wav']) {
      store.failure = failing;
      await expectLater(
          FileManifest.deleteRecord('clip.wav'), throwsStateError);
      expect(await store.read('clip.wav'), bytes);
      expect(await store.read('clip.wav.txt'), bytes);
      expect(await FileManifest.library.replacementVersion(record), original);
      expect(changes, isEmpty);
    }
    if (!kIsWeb) {
      final twin = File('${base.path}/tts_audio/CLIP.WAV.TXT');
      if (!await twin.exists()) {
        await twin.writeAsBytes([66]);
        await expectLater(FileManifest.deleteRecord('clip.wav'),
            throwsA(isA<DirectoryConflict>()));
        expect(await store.read('clip.wav.txt'), bytes);
        expect(await twin.readAsBytes(), [66]);
        expect(changes, isEmpty);
        await twin.delete();
      }
    }
    store.failure = '';
    await FileManifest.deleteRecord('clip.wav');
    expect(changes, ['clip.wav']);
    expect(await store.list(), isEmpty);
  });

  test('text rename retains extension case when the format is unchanged',
      () async {
    final store = open('texts');
    await store.write('note.MD', bytes);
    final provider = TextRecordsNotifier();
    addTearDown(provider.dispose);
    await provider.renameRecord('note.MD', 'draft', format: 'md');
    expect(await store.read('draft.MD'), bytes);
  });
}
