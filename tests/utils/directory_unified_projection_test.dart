import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:path/path.dart' as p;
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/image_manifest.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/video_manifest.dart';

void main() {
  late Directory base;

  setUp(() async {
    if (!kIsWeb) base = await Directory.systemTemp.createTemp();
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open = (root) => kIsWeb
        ? DirectoryStore.web(root, databaseName: 'unified_projection_test')
        : DirectoryStore.native(root, documentsPath: base.path);
  });

  tearDown(() async {
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
    if (kIsWeb) {
      await idbFactoryBrowser.deleteDatabase('unified_projection_test');
    } else {
      await base.delete(recursive: true);
    }
  });

  test(
    'typed libraries share files while filtering records by extension',
    () async {
      final files = await DirectoryMode.store('files');
      await files.write('photo.png', Uint8List.fromList([1]));
      await files.write('indexed.wbmp', Uint8List.fromList([16]));
      await files.write('clip.mp4', Uint8List.fromList([2]));
      await files.write('screen.flv', Uint8List.fromList([11]));
      await files.write('voice.wav', Uint8List.fromList([3]));
      await files.write('voice.pcm', Uint8List.fromList([8]));
      await files.write('voice.aiff', Uint8List.fromList([12]));
      await files.write('narration.weba', Uint8List.fromList([9]));
      await files.write('notes.txt', Uint8List.fromList([4]));
      await files.write('captions.srt', Uint8List.fromList([17]));
      await files.write('config.json', Uint8List.fromList([13]));
      await files.write('readme.go', Uint8List.fromList([14]));
      await files.write('notes.makefile', Uint8List.fromList([18]));
      await files.write('component.astro', Uint8List.fromList([15]));
      await files.write('unknown.bin', Uint8List.fromList([5]));
      await files.write('voice.wav.txt', Uint8List.fromList([6]));
      await files.write('voice.pcm.txt', Uint8List.fromList([10]));
      await files.write('orphan.wav.txt', Uint8List.fromList([7]));

      expect(
        (await ImageManifest.library.records()).map((r) => r.id),
        unorderedEquals(['photo.png', 'indexed.wbmp']),
      );
      expect(
        (await VideoManifest.library.records()).map((r) => r.id),
        unorderedEquals(['clip.mp4', 'screen.flv']),
      );
      expect(
        (await FileManifest.library.records()).map((r) => r.id),
        unorderedEquals([
          'voice.wav',
          'voice.pcm',
          'voice.aiff',
          'narration.weba',
        ]),
      );
      expect(
        (await TextManifest.library.records()).map((r) => r.id),
        unorderedEquals([
          'notes.txt',
          'captions.srt',
          'config.json',
          'readme.go',
          'notes.makefile',
          'component.astro',
          'orphan.wav.txt',
        ]),
      );
      expect(
        (await files.scanFiles()).keys,
        containsAll(['unknown.bin', 'photo.png']),
      );
      expect(
        (await DirectoryLibrary<TextRecord>(
          'files',
          TextRecord.fromMap,
        ).records())
            .map((record) => record.id),
        containsAll(['unknown.bin', 'voice.wav.txt']),
      );
    },
  );

  test(
    'typed folder deletion preserves files from other projections',
    () async {
      final files = await DirectoryMode.store('files');
      await files.createFolder('shared', exact: true);
      await files.write('shared/photo.png', Uint8List.fromList([1]));
      await files.write('shared/notes.txt', Uint8List.fromList([2]));
      await files.write('shared/unknown.bin', Uint8List.fromList([3]));
      await files.write('shared/voice.pcm', Uint8List.fromList([4]));
      await files.write('shared/voice.pcm.txt', Uint8List.fromList([5]));
      await files.write('shared/clip.mp4', Uint8List.fromList([6]));

      await ImageManifest.library.delete('shared', folder: true);

      expect(await files.read('shared/notes.txt'), Uint8List.fromList([2]));
      expect(await files.read('shared/unknown.bin'), Uint8List.fromList([3]));
      await expectLater(
        ImageManifest.library.delete('shared/clip.mp4'),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      await TextManifest.library.delete('shared', folder: true);
      expect(await files.read('shared/voice.pcm'), Uint8List.fromList([4]));
      expect(await files.read('shared/voice.pcm.txt'), Uint8List.fromList([5]));
      await expectLater(
        TextManifest.library.delete('shared/voice.pcm.txt'),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      await FileManifest.library.delete('shared', folder: true);
      expect(await files.read('shared/clip.mp4'), Uint8List.fromList([6]));
      await expectLater(
        files.read('shared/photo.png'),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
    },
  );

  test(
      'logical roots share files, attachments stay separate, and raw stores remain available',
      () async {
    final changes = <DirectoryChange>[];
    final subscription = DirectoryMode.changes.listen(changes.add);
    addTearDown(subscription.cancel);
    expect((await DirectoryMode.store('pictures')).root, 'files');
    expect((await DirectoryMode.store('attachments')).root, 'attachments');
    expect((await DirectoryMode.rawStore('pictures')).root, 'pictures');

    await DirectoryMode.change('pictures', 'old.png', 'new.png', () async {});
    expect(changes.single.root, 'files');
  });

  test('same-path content edits notify visible library views', () async {
    final changes = <DirectoryChange>[];
    final subscription = DirectoryMode.changes.listen(changes.add);
    addTearDown(subscription.cancel);

    await DirectoryMode.change('texts', 'notes.txt', 'notes.txt', () async {});

    expect(changes, [(root: 'files', from: 'notes.txt', to: 'notes.txt')]);
  });

  test('failed directory changes preserve the original exception', () async {
    await expectLater(
      DirectoryMode.change('texts', 'source.txt', 'target.txt', () async {
        throw StateError('write failed');
      }),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'write failed',
        ),
      ),
    );
    expect(DirectoryMode.activeChange, isNull);
  });

  test(
    'published writes notify views when the output path is not known',
    () async {
      final changes = <DirectoryChange>[];
      final subscription = DirectoryMode.changes.listen(changes.add);
      addTearDown(subscription.cancel);

      await DirectoryMode.output(() async {});

      expect(changes, [(root: '*', from: '', to: null)]);
    },
  );

  test('serialized reads do not notify visible library views', () async {
    final changes = <DirectoryChange>[];
    final subscription = DirectoryMode.changes.listen(changes.add);
    addTearDown(subscription.cancel);

    expect(await DirectoryMode.read(() async => 7), 7);
    expect(changes, isEmpty);
  });

  test('metadata snapshots include empty folders for reconciliation', () async {
    final files = await DirectoryMode.store('files');
    await files.createFolder('empty');

    final created = await files.scanSnapshot();
    expect(created.files, isEmpty);
    expect(created.folders, {'empty'});

    await files.move('empty', 'renamed', folder: true);
    final renamed = await files.scanSnapshot();
    expect(renamed.folders, {'renamed'});

    await files.delete('renamed', folderOnly: true);
    expect((await files.scanSnapshot()).folders, isEmpty);
  });

  test('metadata snapshots continue across bounded pages', () async {
    final files = await DirectoryMode.store('files');
    await files.createFolder('nested');
    await files.createFolder('empty');
    for (var index = 0; index < 5; index++) {
      await files.write('nested/file-$index.txt', Uint8List.fromList([index]));
    }

    DirectorySnapshotScanCursor? cursor;
    late DirectorySnapshotPage page;
    var pages = 0;
    do {
      page = await files.scanSnapshotPage(cursor: cursor, maxEntries: 2);
      cursor = page.cursor;
      pages++;
    } while (cursor != null);

    expect(pages, greaterThan(1));
    expect(page.snapshot.files.keys, hasLength(5));
    expect(page.snapshot.folders, {'nested', 'empty'});
  });

  test(
    'metadata snapshots skip externally created invalid directories',
    () async {
      final files = await DirectoryMode.store('files');
      if (kIsWeb) {
        await files.list();
        final database = await idbFactoryBrowser.open(
          'unified_projection_test',
        );
        try {
          final transaction = database.transaction('entries', idbModeReadWrite);
          await transaction.objectStore('entries').put(true, 'files/bad:name/');
          await transaction.completed;
        } finally {
          database.close();
        }
      } else if (Platform.isWindows) {
        return;
      } else {
        await Directory('${base.path}/files/bad:name').create(recursive: true);
      }

      final snapshot = await files.scanSnapshot();

      expect(snapshot.folders, isNot(contains('bad:name')));
      expect(snapshot.files.keys, isNot(contains('bad:name')));
    },
  );

  test('locate maps physical shared paths to typed adapters', () async {
    final path = kIsWeb
        ? 'files/notes.txt'
        : p.join(await AppStorage.directory, 'files', 'notes.txt');
    expect(await DirectoryMode.locate(path), (
      root: 'texts',
      relative: 'notes.txt',
    ));
    final mediaPath = kIsWeb
        ? 'files/recording.mpeg'
        : p.join(await AppStorage.directory, 'files', 'recording.mpeg');
    expect(await DirectoryMode.locate(mediaPath), (
      root: 'files',
      relative: 'recording.mpeg',
    ));
  });

  test('legacy audio records still exclude companion text files', () async {
    DirectoryMode.unified = false;
    final audio = await DirectoryMode.store('tts_audio');
    await audio.write('voice.wav', Uint8List.fromList([1]));
    await audio.write('voice.wav.txt', Uint8List.fromList([2]));
    expect(
      (await FileManifest.library.records()).map((record) => record.id),
      unorderedEquals(['voice.wav']),
    );
  });
}
