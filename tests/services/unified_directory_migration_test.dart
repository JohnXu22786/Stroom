import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/directory_cutover_migration.dart';
import 'package:stroom/services/unified_directory_migration.dart';
import 'package:stroom/utils/directory_store.dart';

void main() {
  test('allocates colliding folders and keeps each subtree distinct', () {
    final plans = {
      'texts': DirectoryMigrationPlan.build(
        root: 'texts',
        folders: const {'Work/Empty'},
        files: [
          LegacyDirectoryFile(
            id: 'text',
            folder: 'Work',
            fileName: 'note.txt',
            legacyStoragePath: 'texts/hash.txt',
            bytes: Uint8List.fromList([1]),
          ),
        ],
      ),
      'pictures': DirectoryMigrationPlan.build(
        root: 'pictures',
        folders: const {'Work/Empty'},
        files: [
          LegacyDirectoryFile(
            id: 'picture',
            folder: 'Work',
            fileName: 'note.txt',
            legacyStoragePath: 'pictures/hash.txt',
            bytes: Uint8List.fromList([2]),
          ),
        ],
      ),
    };

    final plan = UnifiedDirectoryMigrationPlan.build(plans);

    expect(plan.files.map((item) => item.path).toSet(), {
      'Work/note.txt',
      'Work (2)/note.txt',
    });
    expect(plan.folders, containsAll({'Work/Empty', 'Work (2)/Empty'}));
    expect(plan.targetFor('pictures', 'Work'), 'Work');
    expect(plan.targetFor('texts', 'Work'), 'Work (2)');
    expect(plan.targetFor('texts', 'Work/note.txt'), 'Work (2)/note.txt');
  });

  test(
    'allocates audio first and reserves sidecar names around ordinary text',
    () {
      final plans = {
        'texts': DirectoryMigrationPlan.build(
          root: 'texts',
          files: [
            LegacyDirectoryFile(
              id: 'plain',
              folder: '',
              fileName: 'voice.wav.txt',
              legacyStoragePath: 'texts/plain',
              bytes: Uint8List.fromList([3]),
            ),
          ],
        ),
        'tts_audio': DirectoryMigrationPlan.build(
          root: 'tts_audio',
          files: [
            LegacyDirectoryFile(
              id: 'audio',
              folder: '',
              fileName: 'voice.wav',
              legacyStoragePath: 'tts_audio/audio',
              bytes: Uint8List.fromList([1]),
              companionBytes: Uint8List.fromList([2]),
            ),
            LegacyDirectoryFile(
              id: 'other',
              folder: '',
              fileName: 'other.wav',
              legacyStoragePath: 'tts_audio/other',
              bytes: Uint8List.fromList([4]),
              companionAvailable: false,
            ),
          ],
        ),
      };

      final plan = UnifiedDirectoryMigrationPlan.build(plans);

      expect(plan.targetFor('tts_audio', 'voice.wav'), 'voice.wav');
      expect(plan.targetFor('tts_audio', 'voice.wav.txt'), 'voice.wav.txt');
      expect(plan.targetFor('texts', 'voice.wav.txt'), 'voice.wav (2).txt');
      expect(plan.targetFor('texts', 'voice.wav.txt'), isNot('voice.wav.txt'));
    },
  );

  test(
    'preserves adjacent orphan text files without false sidecar reservations',
    () {
      final plan = UnifiedDirectoryMigrationPlan.build({
        'tts_audio': DirectoryMigrationPlan.build(
          root: 'tts_audio',
          files: [
            for (final path in const ['note.txt', 'note.txt.txt'])
              LegacyDirectoryFile(
                id: path,
                folder: '',
                fileName: path,
                legacyStoragePath: 'tts_audio/$path',
                bytes: Uint8List.fromList([path.length]),
              ),
          ],
        ),
      });

      expect(plan.targetFor('tts_audio', 'note.txt'), 'note.txt');
      expect(plan.targetFor('tts_audio', 'note.txt.txt'), 'note.txt.txt');
    },
  );

  test(
    'uses conservative case folding for existing files and folder names',
    () {
      final plan = UnifiedDirectoryMigrationPlan.build({
        'texts': DirectoryMigrationPlan.build(
          root: 'texts',
          folders: const {'notes'},
          files: [
            LegacyDirectoryFile(
              id: 'text',
              folder: 'notes',
              fileName: 'REPORT.TXT',
              legacyStoragePath: 'texts/report',
              bytes: Uint8List.fromList([1]),
            ),
          ],
        ),
      }, existing: const DirectoryStoreSnapshot(files: {'notes/report.txt'}));

      expect(plan.targetFor('texts', 'notes'), 'notes');
      expect(
        plan.targetFor('texts', 'notes/REPORT.TXT'),
        'notes/REPORT (2).TXT',
      );
    },
  );

  test(
    'fits suffixed and audio-companion names within portable byte limits',
    () {
      final audioName = '${'a' * 247}.wav';
      final plan = UnifiedDirectoryMigrationPlan.build({
        'tts_audio': DirectoryMigrationPlan.build(
          root: 'tts_audio',
          files: [
            LegacyDirectoryFile(
              id: 'audio',
              folder: '',
              fileName: audioName,
              legacyStoragePath: 'tts_audio/$audioName',
              bytes: Uint8List.fromList([1]),
            ),
          ],
        ),
      });

      final target = plan.targetFor('tts_audio', audioName)!;
      expect(utf8.encode(target).length, lessThanOrEqualTo(251));
      expect(utf8.encode('$target.txt').length, lessThanOrEqualTo(255));
    },
  );

  test('allocates a collision for a valid name with a very long extension', () {
    final name = 'a.${'b' * 252}';
    final plan = UnifiedDirectoryMigrationPlan.build({
      'texts': DirectoryMigrationPlan.build(
        root: 'texts',
        files: [
          LegacyDirectoryFile(
            id: 'text',
            folder: '',
            fileName: name,
            legacyStoragePath: 'texts/source',
            bytes: Uint8List.fromList([1]),
          ),
        ],
      ),
    }, existing: DirectoryStoreSnapshot(files: {name}));

    final target = plan.targetFor('texts', name)!;
    expect(target, 'a2.${'b' * 252}');
    expect(utf8.encode(target).length, lessThanOrEqualTo(255));
  });

  test('continues numbering when one digit suffixes fill the byte budget', () {
    final name = 'a.${'b' * 253}';
    final extension = '.${'b' * 253}';
    final occupied = {
      name,
      for (var number = 2; number <= 9; number++) '$number$extension',
    };
    final plan = UnifiedDirectoryMigrationPlan.build({
      'texts': DirectoryMigrationPlan.build(
        root: 'texts',
        files: [
          LegacyDirectoryFile(
            id: 'text',
            folder: '',
            fileName: name,
            legacyStoragePath: 'texts/source',
            bytes: Uint8List.fromList([1]),
          ),
        ],
      ),
    }, existing: DirectoryStoreSnapshot(files: occupied));

    final target = plan.targetFor('texts', name)!;
    expect(target, 'b$extension');
    expect(utf8.encode(target).length, 255);
  });

  test('builds and stages directly from ordinary v1 stores', () async {
    final documents = await Directory.systemTemp.createTemp();
    addTearDown(() => documents.delete(recursive: true));
    final textStore = DirectoryStore.native(
      'texts',
      documentsPath: documents.path,
    );
    final audioStore = DirectoryStore.native(
      'tts_audio',
      documentsPath: documents.path,
    );
    final filesStore = DirectoryStore.native(
      'files',
      documentsPath: documents.path,
    );
    await textStore.createFolder('Work', exact: true);
    await textStore.createFolder('Work/Empty', exact: true);
    await textStore.write(
      'Work/note.txt',
      Uint8List.fromList([1]),
      exact: true,
    );
    await textStore.write(
      'guard.wav.txt',
      Uint8List.fromList([2]),
      exact: true,
    );
    await textStore.write('ordinary.txt', Uint8List.fromList([3]), exact: true);
    await audioStore.write('speech.wav', Uint8List.fromList([4]), exact: true);
    await audioStore.write(
      'speech.wav.TXT',
      Uint8List.fromList([5]),
      exact: true,
    );
    await audioStore.write('orphan.txt', Uint8List.fromList([6]), exact: true);
    await filesStore.write('guard.wav', Uint8List.fromList([7]), exact: true);

    final plan = await UnifiedDirectoryMigrationPlan.fromStores(
      sources: {'texts': textStore, 'tts_audio': audioStore},
      destination: filesStore,
    );
    await UnifiedDirectoryMigrationStager.stage(plan, filesStore);

    final audioPath = plan.targetFor('tts_audio', 'speech.wav')!;
    expect(await filesStore.read(audioPath), [4]);
    expect(await filesStore.read('$audioPath.txt'), [5]);
    expect(plan.targetFor('tts_audio', 'speech.wav.TXT'), '$audioPath.txt');
    expect(await filesStore.read(plan.targetFor('tts_audio', 'orphan.txt')!), [
      6,
    ]);
    expect(await filesStore.read(plan.targetFor('texts', 'guard.wav.txt')!), [
      2,
    ]);
    expect(plan.targetFor('texts', 'guard.wav.txt'), 'guard.wav (2).txt');
    expect(plan.folders, contains('Work/Empty'));
    expect(await filesStore.read('guard.wav'), [7]);
  });

  test(
      'retry reuses a journaled audio primary when its sidecar was not yet published',
      () async {
    final documents = await Directory.systemTemp.createTemp();
    addTearDown(() => documents.delete(recursive: true));
    final audio = DirectoryStore.native(
      'tts_audio',
      documentsPath: documents.path,
    );
    final files = DirectoryStore.native('files', documentsPath: documents.path);
    await audio.write('clip.wav', Uint8List.fromList([1]), exact: true);
    await audio.write('clip.wav.txt', Uint8List.fromList([2]), exact: true);
    await files.write('clip.wav', Uint8List.fromList([1]), exact: true);

    final plan = await UnifiedDirectoryMigrationPlan.fromStores(
      sources: {'tts_audio': audio},
      destination: files,
      retryTargets: {(root: 'tts_audio', from: 'clip.wav'): 'clip.wav'},
    );
    await UnifiedDirectoryMigrationStager.stage(plan, files);

    expect(plan.files.single.path, 'clip.wav');
    expect(plan.files.single.companionPath, 'clip.wav.txt');
    expect(await files.read('clip.wav'), [1]);
    expect(await files.read('clip.wav.txt'), [2]);
    expect((await files.scanFiles()).keys.toSet(), {
      'clip.wav',
      'clip.wav.txt',
    });
  });

  test(
    'retry stops when an unowned audio sidecar slot becomes occupied',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final audio = DirectoryStore.native(
        'tts_audio',
        documentsPath: documents.path,
      );
      final files = DirectoryStore.native(
        'files',
        documentsPath: documents.path,
      );
      await audio.write('clip.wav', Uint8List.fromList([1]), exact: true);
      await audio.write('clip.wav.txt', Uint8List.fromList([2]), exact: true);
      await files.write('clip.wav', Uint8List.fromList([1]), exact: true);
      await files.write('clip.wav.txt', Uint8List.fromList([9]), exact: true);

      await expectLater(
        UnifiedDirectoryMigrationPlan.fromStores(
          sources: {'tts_audio': audio},
          destination: files,
          retryTargets: {(root: 'tts_audio', from: 'clip.wav'): 'clip.wav'},
        ),
        throwsA(isA<DirectoryConflict>()),
      );

      expect((await files.scanFiles()).keys.toSet(), {
        'clip.wav',
        'clip.wav.txt',
      });
      expect(await files.read('clip.wav'), [1]);
      expect(await files.read('clip.wav.txt'), [9]);
    },
  );

  test('retry does not reuse an empty folder without its ownership marker',
      () async {
    final documents = await Directory.systemTemp.createTemp();
    addTearDown(() => documents.delete(recursive: true));
    final pictures = DirectoryStore.native(
      'pictures',
      documentsPath: documents.path,
    );
    final files = DirectoryStore.native('files', documentsPath: documents.path);
    await pictures.createFolder('library', exact: true);
    await pictures.write(
      'library/new.txt',
      Uint8List.fromList([1]),
      exact: true,
    );
    // Model a user deleting the prior migration folder and recreating it empty.
    await files.createFolder('library', exact: true);

    final plan = await UnifiedDirectoryMigrationPlan.fromStores(
      sources: {'pictures': pictures},
      destination: files,
      retryTargets: {(root: 'pictures', from: 'library'): 'library'},
    );

    expect(plan.folders, contains('library (2)'));
    expect(plan.files.single.path, 'library (2)/new.txt');
  });

  test(
      'stages exact bytes, empty directories, and never overwrites existing files',
      () async {
    final documents = await Directory.systemTemp.createTemp();
    addTearDown(() => documents.delete(recursive: true));
    final store = DirectoryStore.native('files', documentsPath: documents.path);
    await store.createFolder('Existing', exact: true);
    await store.write(
      'Existing/keep.bin',
      Uint8List.fromList([9]),
      exact: true,
    );
    final plan = UnifiedDirectoryMigrationPlan.build({
      'texts': DirectoryMigrationPlan.build(
        root: 'texts',
        folders: const {'Existing/empty'},
        files: [
          LegacyDirectoryFile(
            id: 'old',
            folder: 'Existing',
            fileName: 'keep.bin',
            legacyStoragePath: 'texts/hash',
            bytes: Uint8List.fromList([1]),
          ),
        ],
      ),
    }, existing: await UnifiedDirectoryMigrationPlan.snapshot(store));

    await UnifiedDirectoryMigrationStager.stage(plan, store);

    expect(plan.files.single.path, 'Existing (2)/keep.bin');
    expect(await store.read('Existing/keep.bin'), [9]);
    expect(await store.read('Existing (2)/keep.bin'), [1]);
    expect((await store.list('Existing (2)/empty')), isEmpty);
  });

  test(
    'staging failure leaves all sources and prior destination bytes intact',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final sourceRoot = Directory('${documents.path}/texts')..createSync();
      File('${sourceRoot.path}/source.txt').writeAsBytesSync([1, 2, 3]);
      final store = DirectoryStore.native(
        'files',
        documentsPath: documents.path,
      );
      await store.createFolder('safe', exact: true);
      await store.write(
        'safe/present.txt',
        Uint8List.fromList([7]),
        exact: true,
      );
      final plan = UnifiedDirectoryMigrationPlan.build({
        'texts': DirectoryMigrationPlan.build(
          root: 'texts',
          files: [
            LegacyDirectoryFile(
              id: 'new',
              folder: 'safe',
              fileName: 'present.txt',
              legacyStoragePath: 'texts/source.txt',
              bytes: Uint8List.fromList([1, 2, 3]),
            ),
          ],
        ),
      }, existing: await UnifiedDirectoryMigrationPlan.snapshot(store));
      await expectLater(
        UnifiedDirectoryMigrationStager.stage(
          plan,
          store,
          beforeWrite: (path) async {
            if (path.endsWith('present.txt')) {
              throw StateError('injected write failure');
            }
          },
        ),
        throwsStateError,
      );

      expect(File('${sourceRoot.path}/source.txt').readAsBytesSync(), [
        1,
        2,
        3,
      ]);
      expect(await store.read('safe/present.txt'), [7]);
    },
  );
}
