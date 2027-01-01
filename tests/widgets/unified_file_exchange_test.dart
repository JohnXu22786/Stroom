import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/widgets/unified_file_exchange.dart';

import '../fake_file_picker.dart';

class _PickedFilesPlatform extends FilePickerPlatform {
  _PickedFilesPlatform(this.files);

  final List<PlatformFile> files;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async =>
      files;
}

class _CompanionRaceStore extends DirectoryStore {
  _CompanionRaceStore.native(
    String documentsPath,
    this.conflictPath, {
    this.replaceAudio = false,
    this.deleteAudio = false,
    this.sameVersion = false,
    this.createCompanionConflict = true,
  })  : basePath = documentsPath,
        super.native('files', documentsPath: documentsPath);

  final String basePath;
  final String conflictPath;
  final bool replaceAudio;
  final bool deleteAudio;
  final bool sameVersion;
  final bool createCompanionConflict;
  bool injected = false;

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
    if (path == conflictPath && !injected) {
      injected = true;
      if (sameVersion) {
        final file = File('$basePath/files/lesson.wav');
        final time = await file.lastModified();
        await file.writeAsBytes([9]);
        await file.setLastModified(time);
      }
      if (deleteAudio) await delete('lesson.wav', fileOnly: true);
      if (replaceAudio) {
        await write('lesson.wav', Uint8List.fromList([7, 8, 9]), replace: true);
      }
      if (createCompanionConflict) {
        await write(path, Uint8List.fromList([9]), exact: true);
      }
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

class _CountingStore extends DirectoryStore {
  _CountingStore(String path) : super.native('files', documentsPath: path);

  final listings = <String>[];

  @override
  Future<List<DirectoryEntry>> list([String folder = '', int? matchingSize]) {
    listings.add(folder);
    return super.list(folder, matchingSize);
  }
}

void main() {
  late Directory source;
  late Directory docs;
  late DirectoryStore store;

  setUp(() async {
    source = await Directory.systemTemp.createTemp('file_exchange_source_');
    docs = await Directory.systemTemp.createTemp('file_exchange_docs_');
    store = DirectoryStore.native('files', documentsPath: docs.path);
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open = (_) => store;
  });

  tearDown(() async {
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
    await source.delete(recursive: true);
    await docs.delete(recursive: true);
  });

  test(
    'imports nested files and empty folders without replacing existing files',
    () async {
      await store.createFolder('incoming');
      await store.write('incoming/report.txt', Uint8List.fromList([9]));
      final changes = <DirectoryChange>[];
      final subscription = DirectoryMode.changes.listen(changes.add);
      addTearDown(subscription.cancel);

      final result = await UnifiedFileExchange.importEntries(
        destinationFolder: 'incoming',
        entries: [
          UnifiedImportEntry.file(
            'reports/2025/report.txt',
            Uint8List.fromList([1, 2, 3]),
          ),
          UnifiedImportEntry.folder('empty/archive'),
        ],
      );

      expect(result.importedFiles, 1);
      expect(result.importedFolders, 4);
      expect(result.failures, isEmpty);
      expect(await store.read('incoming/report.txt'), [9]);
      expect(await store.read('incoming/reports/2025/report.txt'), [1, 2, 3]);
      expect(
        (await store.list('incoming/empty')).single.path,
        'incoming/empty/archive',
      );
      expect(changes, isNotEmpty);
      expect(changes.every((change) => change.root == 'files'), isTrue);
    },
  );

  test(
    'import progress starts before slow work and reports completion',
    () async {
      final progress = <(int, int, String)>[];
      final result = await UnifiedFileExchange.importEntries(
        destinationFolder: '',
        entries: [
          UnifiedImportEntry.file('progress.txt', Uint8List.fromList([1])),
        ],
        onProgress: (completed, total, path) {
          progress.add((completed, total, path));
        },
      );

      expect(result.succeeded, isTrue);
      expect(progress.first, (0, 1, 'progress.txt'));
      expect(progress.last, (1, 1, 'progress.txt'));
      expect(await store.read('progress.txt'), [1]);
    },
  );

  test(
    'batch exchange reserves both export names across mapped folders',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final bytes = Uint8List.fromList([1]);
      await store.createFolder('recordings');
      await store.write('recordings/song.mov', bytes);
      await store.write('recordings/song.mov.Txt', bytes);
      final selection = await UnifiedFileExchange.collectSelectionForExport(
        store: store,
        snapshot: await store.scanSnapshot(),
        selectedPaths: ['recordings/song.mov'],
        audioPaths: ['recordings/song.mov'],
      );
      await File('${docs.path}/song.mov').writeAsString('keep');
      await File('${docs.path}/a.wav').writeAsString('keep');
      await File('${docs.path}/b.wav.Txt').writeAsString('keep');
      await File('${docs.path}/c.wav.TXT').writeAsString('keep');
      await Directory('${docs.path}/nested').create();
      final result = await UnifiedFileExchange.exportSelection(
        destinationDirectory: docs.path,
        archiveFileName: 'batch.zip',
        audioPaths: selection.audioPaths,
        files: {
          ...selection.files,
          'a.wav.TXT': bytes,
          'a.wav': bytes,
          'a (1).wav.txt': bytes,
          'b.wav': bytes,
          'b.wav.Txt': bytes,
          'b (1).wav': bytes,
          'c.wav': bytes,
          'nested/a.wav': bytes,
          'nested/a.wav.txt': bytes,
        },
      );
      expect(result.succeeded, isTrue, reason: result.error?.toString());
      for (final path in [
        'song (1).mov',
        'song (1).mov.Txt',
        'a (2).wav',
        'a (2).wav.TXT',
        'a (1).wav.txt',
        'b (2).wav',
        'b (2).wav.Txt',
        'b (1).wav',
        'c (1).wav',
        'nested (1)/a.wav',
        'nested (1)/a.wav.txt',
      ]) {
        expect(await File('${docs.path}/$path').readAsBytes(), bytes);
      }
      for (final path in ['a.wav', 'b.wav.Txt', 'c.wav.TXT']) {
        expect(await File('${docs.path}/$path').readAsString(), 'keep');
      }
    },
  );

  test('batch exchange rejects ambiguous snapshot companions', () async {
    await store.write('a.wav', Uint8List(1));
    await store.write('a.wav.txt', Uint8List(1));
    final snapshot = await store.scanSnapshot();
    snapshot.files['a.wav.TXT'] = snapshot.files['a.wav.txt']!;
    await expectLater(
      UnifiedFileExchange.collectSelectionForExport(
        store: store,
        snapshot: snapshot,
        selectedPaths: ['a.wav'],
        audioPaths: ['a.wav'],
      ),
      throwsStateError,
    );
  });

  test('batch exchange lists each import parent only once', () async {
    final counting = _CountingStore(docs.path);
    DirectoryMode.open = (_) => counting;
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        for (final parent in ['left', 'right'])
          for (var i = 0; i < 32; i++)
            UnifiedImportEntry.file('$parent/$i.wav', Uint8List(1)),
      ],
    );
    expect(result.importedFiles, 64);
    expect(counting.listings, unorderedEquals(['left', 'right']));
  });

  test('exports mixed trees without replacing existing files', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final destination = await Directory.systemTemp.createTemp(
      'file_exchange_export_',
    );
    addTearDown(() => destination.delete(recursive: true));
    await File('${destination.path}/report.txt').writeAsString('keep');
    await Directory('${destination.path}/nested').create();
    await File('${destination.path}/nested/keep.txt').writeAsString('keep');

    final result = await UnifiedFileExchange.exportSelection(
      destinationDirectory: destination.path,
      archiveFileName: 'export.zip',
      files: {
        'report.txt': Uint8List.fromList([1, 2, 3]),
        'nested/data.bin': Uint8List.fromList([4]),
        r'nested\more.bin': Uint8List.fromList([5]),
      },
      folders: const ['empty', ''],
    );

    expect(result.succeeded, isTrue, reason: result.error?.toString());
    expect(result.exportedFiles, 3);
    expect(result.exportedFolders, 2);
    expect(await File('${destination.path}/report.txt').readAsString(), 'keep');
    expect(await File('${destination.path}/report (1).txt').readAsBytes(), [
      1,
      2,
      3,
    ]);
    expect(
      await File('${destination.path}/nested (1)/data.bin').readAsBytes(),
      [4],
    );
    expect(
      await File('${destination.path}/nested (1)/more.bin').readAsBytes(),
      [5],
    );
    expect(await Directory('${destination.path}/empty').exists(), isTrue);
  });

  test(
    'page export collection preserves nested names and audio companions',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final destination = await Directory.systemTemp.createTemp(
        'file_exchange_nested_names_',
      );
      addTearDown(() => destination.delete(recursive: true));
      await store.createFolder('source');
      await store.createFolder('source/left');
      await store.createFolder('source/right');
      await store.createFolder('source/left/empty');
      await store.createFolder('source/right/empty');
      await store.write('source/left/report.txt', Uint8List.fromList([1, 2]));
      await store.write('source/right/report.txt', Uint8List.fromList([3, 4]));
      await store.write('source/left/voice.wav', Uint8List.fromList([5, 6]));
      await store.write(
        'source/left/voice.wav.txt',
        Uint8List.fromList([7, 8]),
      );
      await store.createFolder('source/singles');
      await store.write('source/singles/voice2.wav', Uint8List.fromList([9]));
      await store.write(
        'source/singles/voice2.wav.TXT',
        Uint8List.fromList([10, 11]),
      );
      final snapshot = await store.scanSnapshot();
      final selection = await UnifiedFileExchange.collectSelectionForExport(
        store: store,
        snapshot: snapshot,
        selectedPaths: const [
          'source/left',
          'source/left/report.txt',
          'source/right',
          'source/left/voice.wav',
          'source/singles/voice2.wav',
        ],
        audioPaths: const [
          'source/left/voice.wav',
          'source/singles/voice2.wav',
        ],
      );
      expect(selection.files.keys.toSet(), {
        'left/report.txt',
        'right/report.txt',
        'left/voice.wav',
        'left/voice.wav.txt',
        'singles/voice2.wav',
        'singles/voice2.wav.TXT',
      });
      expect(selection.folders, containsAll(['left/empty', 'right/empty']));
      final result = await UnifiedFileExchange.exportSelection(
        destinationDirectory: destination.path,
        archiveFileName: 'export.zip',
        files: selection.files,
        folders: selection.folders,
      );

      expect(result.succeeded, isTrue, reason: result.error?.toString());
      expect(await File('${destination.path}/left/report.txt').readAsBytes(), [
        1,
        2,
      ]);
      expect(await File('${destination.path}/right/report.txt').readAsBytes(), [
        3,
        4,
      ]);
      expect(
        await File('${destination.path}/left/voice.wav.txt').readAsBytes(),
        [7, 8],
      );
      expect(
        await File('${destination.path}/singles/voice2.wav.TXT').readAsBytes(),
        [10, 11],
      );
      expect(result.exportedFolders, 5);
      expect(Directory('${destination.path}/right/empty').existsSync(), isTrue);
    },
  );

  test(
    'desktop export suffixes remain within the component size limit',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final destination = await Directory.systemTemp.createTemp(
        'file_exchange_long_export_',
      );
      addTearDown(() => destination.delete(recursive: true));
      final longName = '${'n' * 251}.txt';
      await File('${destination.path}/$longName').writeAsBytes([1]);

      final result = await UnifiedFileExchange.exportSelection(
        destinationDirectory: destination.path,
        archiveFileName: 'export.zip',
        files: {
          longName: Uint8List.fromList([2]),
        },
      );

      final suffixedName = '${'n' * 247} (1).txt';
      expect(result.succeeded, isTrue, reason: result.error?.toString());
      expect(await File('${destination.path}/$suffixedName').readAsBytes(), [
        2,
      ]);
    },
  );

  test(
    'empty desktop export returns cancelled without creating output',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final destination = await Directory.systemTemp.createTemp(
        'file_exchange_empty_export_',
      );
      addTearDown(() => destination.delete(recursive: true));

      final result = await UnifiedFileExchange.exportSelection(
        destinationDirectory: destination.path,
        archiveFileName: 'export.zip',
        files: const {},
        folders: const [],
      );

      expect(result.cancelled, isTrue);
      expect(result.exportedFiles, 0);
      expect(result.outputDirectory, isNull);
      expect(await destination.list().toList(), isEmpty);
    },
  );

  test('imports audio source text as one keep-both family', () async {
    await store.write('lesson.wav', Uint8List.fromList([9]), exact: true);
    await store.write('lesson.wav.txt', Uint8List.fromList([8]), exact: true);
    final changes = <DirectoryChange>[];
    final subscription = DirectoryMode.changes.listen(changes.add);
    addTearDown(subscription.cancel);

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('lesson.wav'), [9]);
    expect(await store.read('lesson.wav.txt'), [8]);
    expect(await store.read('lesson (1).wav'), [1]);
    expect(await store.read('lesson (1).wav.txt'), [2]);
    expect(changes.map((change) => change.from),
        containsAll(['lesson (1).wav', 'lesson (1).wav.txt']));
  });

  test('paired collision names leave room for the companion extension',
      () async {
    final audioName = '${'a' * 247}.wav';
    await store.write(audioName, Uint8List.fromList([9]), exact: true);
    await store.write('$audioName.txt', Uint8List.fromList([8]), exact: true);

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('$audioName.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
        UnifiedImportEntry.file(audioName, Uint8List.fromList([1]),
            familyGroup: 'source'),
      ],
    );

    final imported = (await store.scanFiles())
        .keys
        .where((path) => path != audioName && path != '$audioName.txt')
        .toList();
    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(imported, hasLength(2));
    expect(imported.any((path) => path.endsWith('.wav')), isTrue);
    expect(imported.any((path) => path.endsWith('.wav.txt')), isTrue);
    expect(
        imported.every((path) => path.split('/').last.length <= 255), isTrue);
  });

  test('paired collisions keep existing case aliases intact', () async {
    await store.write('Lesson.wav', Uint8List.fromList([9]), exact: true);
    await store.write('Lesson.wav.txt', Uint8List.fromList([8]), exact: true);

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('Lesson.wav'), [9]);
    expect(await store.read('Lesson.wav.txt'), [8]);
    expect(await store.read('lesson (1).wav'), [1]);
    expect(await store.read('lesson (1).wav.txt'), [2]);
  });

  test('paired collisions keep existing canonical Unicode aliases intact',
      () async {
    await store.write('café.wav', Uint8List.fromList([9]), exact: true);
    await store.write('café.wav.txt', Uint8List.fromList([8]), exact: true);
    const sourceAudio = 'cafe\u0301.wav';

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('$sourceAudio.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
        UnifiedImportEntry.file(sourceAudio, Uint8List.fromList([1]),
            familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('café.wav'), [9]);
    expect(await store.read('café.wav.txt'), [8]);
    expect(await store.read('cafe\u0301 (1).wav'), [1]);
    expect(await store.read('cafe\u0301 (1).wav.txt'), [2]);
  });

  test('paired collision names cap oversized UTF-8 source names', () async {
    final audioName = '${'🎵' * 64}.wav';

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('$audioName.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
        UnifiedImportEntry.file(audioName, Uint8List.fromList([1]),
            familyGroup: 'source'),
      ],
    );

    final imported = (await store.scanFiles()).keys.toList();
    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(imported, hasLength(2));
    expect(imported.any((path) => path.endsWith('.wav')), isTrue);
    expect(imported.any((path) => path.endsWith('.wav.txt')), isTrue);
    expect(imported.every((path) => utf8.encode(path).length <= 255), isTrue);
  });

  test('cancelling an audio family write removes its first new file', () async {
    var checks = 0;
    final progress = <(int, String)>[];
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
      ],
      shouldContinue: () => ++checks < 6,
      onProgress: (completed, _, path) => progress.add((completed, path)),
    );

    expect(result.cancelled, isTrue);
    expect(result.importedFiles, 0);
    expect(await store.list(), isEmpty);
    expect(progress.where((update) => update.$1 > 0), [
      (1, 'lesson.wav'),
      (2, 'lesson.wav.txt'),
    ]);
  });

  test('standalone text stays independent of an existing audio file', () async {
    await store.write('lesson.wav', Uint8List.fromList([9]), exact: true);

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2])),
      ],
    );

    expect(result.importedFiles, 1);
    expect(result.failures, isEmpty);
    expect(await store.read('lesson.wav'), [9]);
    expect((await store.scanFiles()).keys, isNot(contains('lesson.wav.txt')));
    expect(await store.read('lesson.wav (1).txt'), [2]);
  });

  test('standalone audio skips an existing orphan companion name', () async {
    await store.write('lesson.wav.txt', Uint8List.fromList([8]), exact: true);

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1])),
      ],
    );

    expect(result.importedFiles, 1);
    expect(result.failures, isEmpty);
    expect((await store.scanFiles()).keys, isNot(contains('lesson.wav')));
    expect(await store.read('lesson (1).wav'), [1]);
    expect(await store.read('lesson.wav.txt'), [8]);
  });

  test('same-named root files from different folders never pair', () async {
    final first = File('${source.path}/first/lesson.wav');
    final second = File('${source.path}/second/lesson.wav.txt');
    await first.parent.create(recursive: true);
    await second.parent.create(recursive: true);
    await first.writeAsBytes([1]);
    await second.writeAsBytes([2]);

    final collected = await UnifiedFileExchange.collectNativeDropEntries([
      first.path,
      second.path,
    ]);
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: collected.entries,
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect((await store.scanFiles()).keys, contains('lesson (1).wav'));
    expect((await store.scanFiles()).keys, contains('lesson.wav.txt'));
    expect((await store.scanFiles()).keys, isNot(contains('lesson.wav')));
  });

  test('duplicate exact companion entries do not form an ambiguous family',
      () async {
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([3]),
            familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 3);
    expect(result.failures, isEmpty);
    expect((await store.scanFiles()).keys, isNot(contains('lesson.wav')));
    expect(await store.read('lesson (1).wav'), [1]);
    expect(await store.read('lesson.wav.txt'), [2]);
    expect(await store.read('lesson.wav (1).txt'), [3]);
  });

  test('case alias audio entries do not form an ambiguous family', () async {
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('Lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([3]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
      ],
    );

    final files = await store.scanFiles();
    expect(result.importedFiles, 3);
    expect(result.failures, isEmpty);
    expect(await store.read('lesson.wav.txt'), [2]);
    final audioPaths =
        files.keys.where((path) => path.endsWith('.wav')).toList();
    expect(audioPaths, hasLength(2));
    final audioBytes = await Future.wait(audioPaths.map(store.read));
    expect(audioBytes.map((bytes) => bytes.single).toSet(), {1, 3});
    expect(
      files.keys.where((path) => path.endsWith('.wav.txt')),
      ['lesson.wav.txt'],
    );
  });

  test('failed companion read does not write half an audio family', () async {
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
        UnifiedImportEntry.fileFromSource('lesson.wav.txt', () async {
          throw StateError('source disappeared');
        }, familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 0);
    expect(result.failures, hasLength(2));
    expect(await store.list(), isEmpty);
  });

  test('companion race rolls back only the imported audio and retries',
      () async {
    final raceStore = _CompanionRaceStore.native(docs.path, 'lesson.wav.txt');
    DirectoryMode.open = (_) => raceStore;

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await raceStore.read('lesson.wav.txt'), [9]);
    await expectLater(
      raceStore.read('lesson.wav'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(await raceStore.read('lesson (1).wav'), [1]);
    expect(await raceStore.read('lesson (1).wav.txt'), [2]);
  });

  test('companion rollback preserves a user replacement of the audio',
      () async {
    final raceStore = _CompanionRaceStore.native(
      docs.path,
      'lesson.wav.txt',
      replaceAudio: true,
    );
    DirectoryMode.open = (_) => raceStore;

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await raceStore.read('lesson.wav'), [7, 8, 9]);
    expect(await raceStore.read('lesson.wav.txt'), [9]);
    expect(await raceStore.read('lesson (1).wav'), [1]);
    expect(await raceStore.read('lesson (1).wav.txt'), [2]);
  });

  test('companion write aborts after a user deletes the primary', () async {
    final raceStore = _CompanionRaceStore.native(
      docs.path,
      'lesson.wav.txt',
      deleteAudio: true,
      createCompanionConflict: false,
    );
    DirectoryMode.open = (_) => raceStore;

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('keep.md', Uint8List.fromList([4])),
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 1);
    expect(result.failures, hasLength(2));
    expect(await raceStore.read('keep.md'), [4]);
    expect((await raceStore.scanFiles()).keys, ['keep.md']);
    await expectLater(
      raceStore.read('lesson.wav.txt'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(
        (await raceStore.scanFiles()).keys, isNot(contains('lesson (1).wav')));
    expect((await raceStore.scanFiles()).keys,
        isNot(contains('lesson (1).wav.txt')));
  });

  test('companion write aborts after same-version replacement', () async {
    final raceStore = _CompanionRaceStore.native(
      docs.path,
      'lesson.wav.txt',
      sameVersion: true,
      createCompanionConflict: false,
    );
    DirectoryMode.open = (_) => raceStore;

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 0);
    expect(result.failures, hasLength(2));
    expect(await raceStore.read('lesson.wav'), [9]);
    await expectLater(
      raceStore.read('lesson.wav.txt'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(
        (await raceStore.scanFiles()).keys, isNot(contains('lesson (1).wav')));
    expect((await raceStore.scanFiles()).keys,
        isNot(contains('lesson (1).wav.txt')));
  });

  test('companion write aborts after a user replaces the primary', () async {
    final raceStore = _CompanionRaceStore.native(
      docs.path,
      'lesson.wav.txt',
      replaceAudio: true,
      createCompanionConflict: false,
    );
    DirectoryMode.open = (_) => raceStore;

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'source'),
        UnifiedImportEntry.file('lesson.wav.txt', Uint8List.fromList([2]),
            familyGroup: 'source'),
      ],
    );

    expect(result.importedFiles, 0);
    expect(result.failures, hasLength(2));
    expect(await raceStore.read('lesson.wav'), [7, 8, 9]);
    await expectLater(
      raceStore.read('lesson.wav.txt'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(
        (await raceStore.scanFiles()).keys, isNot(contains('lesson (1).wav')));
    expect((await raceStore.scanFiles()).keys,
        isNot(contains('lesson (1).wav.txt')));
  });

  test('typed standalone text cannot become a recording source', () async {
    await store.write('Lesson.wav', Uint8List.fromList([1]));
    final text = await TextManifest.library
        .save('', 'lesson.wav', 'txt', utf8.encode('note'));
    expect(text.id, 'lesson.wav (2).txt');
    expect(await store.read(text.id), utf8.encode('note'));
  });

  test('standalone text avoids canonically equivalent audio', () async {
    await store.write('café.wav', Uint8List.fromList([1]));
    final text = await TextManifest.library
        .save('', 'cafe\u0301.wav', 'txt', utf8.encode('note'));
    expect(text.id, 'cafe\u0301.wav (2).txt');
  });

  test('text collision checks audio-only containers in nested folders',
      () async {
    await store.createFolder('album', exact: true);
    final audioBytes =
        await File('tests/fixtures/catcatch/audio_only.mov').readAsBytes();
    await store.write('album/song.mov', audioBytes, exact: true);

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: 'album',
      entries: [
        UnifiedImportEntry.file('song.mov.txt', Uint8List.fromList([2])),
      ],
    );

    expect(result.importedFiles, 1);
    expect(result.failures, isEmpty);
    expect(await store.read('album/song.mov'), audioBytes);
    expect(
        (await store.scanFiles()).keys, isNot(contains('album/song.mov.txt')));
    expect(await store.read('album/song.mov (1).txt'), [2]);
  });

  test('unknown picker source paths do not pair a text file with audio',
      () async {
    final previousPicker = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previousPicker);
    FilePickerPlatform.instance = _PickedFilesPlatform([
      FakePlatformFile(
        name: 'lesson.wav',
        bytes: Uint8List.fromList([1]),
      ),
      FakePlatformFile(
        name: 'lesson.wav.txt',
        bytes: Uint8List.fromList([2]),
      ),
    ]);

    final result = await UnifiedFileExchange.pickAndImport(
      destinationFolder: '',
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('lesson (1).wav'), [1]);
    expect(await store.read('lesson.wav.txt'), [2]);
  });

  test('native picker pairs files with a verified shared source directory',
      () async {
    final audio = File('${source.path}/lesson.wav');
    final companion = File('${source.path}/lesson.wav.txt');
    await audio.writeAsBytes([1]);
    await companion.writeAsBytes([2]);
    final previousPicker = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previousPicker);
    FilePickerPlatform.instance = _PickedFilesPlatform([
      FakePlatformFile(
          name: audio.uri.pathSegments.last, localPath: audio.path),
      FakePlatformFile(
        name: companion.uri.pathSegments.last,
        localPath: companion.path,
      ),
    ]);

    final result = await UnifiedFileExchange.pickAndImport(
      destinationFolder: '',
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('lesson.wav'), [1]);
    expect(await store.read('lesson.wav.txt'), [2]);
  });

  test('native picker probes ambiguous audio containers before pairing',
      () async {
    final audio = File('${source.path}/audio_only.mov');
    final audioText = File('${source.path}/audio_only.mov.txt');
    final video = File('${source.path}/video_only.mov');
    final videoText = File('${source.path}/video_only.mov.txt');
    await File('tests/fixtures/catcatch/audio_only.mov').copy(audio.path);
    await audioText.writeAsBytes([2]);
    await File('tests/fixtures/catcatch/video_only.mov').copy(video.path);
    await videoText.writeAsBytes([4]);
    await store.write('audio_only.mov', Uint8List.fromList([9]), exact: true);
    await store.write(
      'audio_only.mov.txt',
      Uint8List.fromList([8]),
      exact: true,
    );
    await store.write('video_only.mov', Uint8List.fromList([7]), exact: true);

    final previousPicker = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previousPicker);
    FilePickerPlatform.instance = _PickedFilesPlatform([
      FakePlatformFile(
          name: audio.uri.pathSegments.last, localPath: audio.path),
      FakePlatformFile(
        name: audioText.uri.pathSegments.last,
        localPath: audioText.path,
      ),
      FakePlatformFile(
          name: video.uri.pathSegments.last, localPath: video.path),
      FakePlatformFile(
        name: videoText.uri.pathSegments.last,
        localPath: videoText.path,
      ),
    ]);

    final result = await UnifiedFileExchange.pickAndImport(
      destinationFolder: '',
    );

    expect(result.importedFiles, 4);
    expect(result.failures, isEmpty);
    expect(await store.read('audio_only.mov'), [9]);
    expect(await store.read('audio_only.mov.txt'), [8]);
    expect(
      await store.read('audio_only (1).mov'),
      await audio.readAsBytes(),
    );
    expect(await store.read('audio_only (1).mov.txt'), [2]);
    expect(await store.read('video_only.mov'), [7]);
    expect(await store.read('video_only (1).mov'), await video.readAsBytes());
    expect(await store.read('video_only.mov.txt'), [4]);
  });

  test('standalone probed audio avoids an orphan source-text path', () async {
    final audio = File('${source.path}/song.mov');
    await File('tests/fixtures/catcatch/audio_only.mov').copy(audio.path);
    await store.write('song.mov.txt', Uint8List.fromList([8]), exact: true);
    final previousPicker = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previousPicker);
    FilePickerPlatform.instance = _PickedFilesPlatform([
      FakePlatformFile(
          name: audio.uri.pathSegments.last, localPath: audio.path),
    ]);

    final result = await UnifiedFileExchange.pickAndImport(
      destinationFolder: '',
    );

    expect(result.importedFiles, 1);
    expect(result.failures, isEmpty);
    expect((await store.scanFiles()).keys, isNot(contains('song.mov')));
    expect(await store.read('song.mov.txt'), [8]);
    expect(await store.read('song (1).mov'), await audio.readAsBytes());
  });

  test('ordinary text avoids an existing probed audio container path',
      () async {
    final audioBytes =
        await File('tests/fixtures/catcatch/audio_only.mov').readAsBytes();
    await store.write('song.mov', audioBytes, exact: true);

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('song.mov.txt', Uint8List.fromList([2])),
      ],
    );

    expect(result.importedFiles, 1);
    expect(result.failures, isEmpty);
    expect(await store.read('song.mov'), audioBytes);
    expect((await store.scanFiles()).keys, isNot(contains('song.mov.txt')));
    expect(await store.read('song.mov (1).txt'), [2]);
  });

  test('native drop probes ambiguous audio containers before pairing',
      () async {
    final audio = File('${source.path}/audio_only.mov');
    final companion = File('${source.path}/audio_only.mov.txt');
    await File('tests/fixtures/catcatch/audio_only.mov').copy(audio.path);
    await companion.writeAsBytes([2]);

    final result = await UnifiedFileExchange.importDroppedPaths(
      destinationFolder: '',
      paths: [audio.path, companion.path],
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('audio_only.mov'), await audio.readAsBytes());
    expect(await store.read('audio_only.mov.txt'), [2]);
  });

  test('native directory drop pairs exact sibling audio source text', () async {
    final folder = Directory('${source.path}/lesson');
    await folder.create();
    await File('${folder.path}/lesson.wav').writeAsBytes([1]);
    await File('${folder.path}/lesson.wav.txt').writeAsBytes([2]);

    final result = await UnifiedFileExchange.importDroppedPaths(
      destinationFolder: '',
      paths: [folder.path],
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('lesson/lesson.wav'), [1]);
    expect(await store.read('lesson/lesson.wav.txt'), [2]);
  });

  test('imports distinct same-named files with keep-both names', () async {
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('report.bin', Uint8List.fromList([1])),
        UnifiedImportEntry.file('report.bin', Uint8List.fromList([2])),
      ],
    );

    expect(result.importedFiles, 2);
    expect(await store.read('report.bin'), [1]);
    expect(await store.read('report (1).bin'), [2]);
  });

  test(
    'imports backslash paths using their validated normalized path',
    () async {
      final result = await UnifiedFileExchange.importEntries(
        destinationFolder: '',
        entries: [
          UnifiedImportEntry.file(
            r'nested\file.bin',
            Uint8List.fromList([7, 8]),
          ),
        ],
      );

      expect(result.succeeded, isTrue);
      expect(await store.read('nested/file.bin'), [7, 8]);
    },
  );

  test('same-named dropped directories keep separate trees', () async {
    final first = Directory('${source.path}/first/collection');
    final second = Directory('${source.path}/second/collection');
    await first.create(recursive: true);
    await second.create(recursive: true);
    await File('${first.path}/one.bin').writeAsBytes([1]);
    await File('${second.path}/two.bin').writeAsBytes([2]);

    final result = await UnifiedFileExchange.importDroppedPaths(
      destinationFolder: '',
      paths: [first.path, second.path],
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('collection/one.bin'), [1]);
    expect(await store.read('collection (1)/two.bin'), [2]);
  });

  test(
    'native drop traversal stops when its owner is no longer active',
    () async {
      final collected = await UnifiedFileExchange.collectNativeDropEntries([
        source.path,
      ], shouldContinue: () => false);

      expect(collected.entries, isEmpty);
      expect(collected.failures, isEmpty);
    },
  );

  test('native lazy reads reject a source replaced with a symlink', () async {
    final dropped = File('${source.path}/dropped.bin');
    final target = File('${source.path}/target.bin');
    await dropped.writeAsBytes([1]);
    await target.writeAsBytes([2]);
    final collected = await UnifiedFileExchange.collectNativeDropEntries([
      dropped.path,
    ]);
    await dropped.delete();
    try {
      await Link(dropped.path).create(target.path);
    } on FileSystemException {
      return;
    }

    await expectLater(
      collected.entries.single.readBytes!(),
      throwsA(isA<FileSystemException>()),
    );
  });

  test(
    'native lazy reads reject a directory replaced with a symlink',
    () async {
      final selected = Directory('${source.path}/selected');
      final outside = Directory('${source.path}/outside');
      await Directory('${selected.path}/nested').create(recursive: true);
      await Directory('${outside.path}/nested').create(recursive: true);
      await File('${selected.path}/nested/item.bin').writeAsBytes([1]);
      await File('${outside.path}/nested/item.bin').writeAsBytes([2]);
      final collected = await UnifiedFileExchange.collectNativeDropEntries([
        selected.path,
      ]);
      await selected.delete(recursive: true);
      try {
        await Link(selected.path).create(outside.path);
      } on FileSystemException {
        return;
      }

      final item = collected.entries.singleWhere(
        (entry) => entry.path.endsWith('nested/item.bin'),
      );
      await expectLater(item.readBytes!(), throwsA(isA<FileSystemException>()));
    },
  );

  test('native drop does not traverse a selected symlink root', () async {
    final outside = Directory('${source.path}/root_target');
    await Directory('${outside.path}/nested').create(recursive: true);
    await File('${outside.path}/nested/item.bin').writeAsBytes([3]);
    final droppedLink = Link('${source.path}/root_link');
    try {
      await droppedLink.create(outside.path);
    } on FileSystemException {
      return;
    }

    final collected = await UnifiedFileExchange.collectNativeDropEntries([
      droppedLink.path,
    ]);

    expect(collected.entries, isEmpty);
  });

  test('import cancellation stops creating later empty folders', () async {
    var checks = 0;
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: const [
        UnifiedImportEntry.folder('batch/first'),
        UnifiedImportEntry.folder('batch/second'),
      ],
      shouldContinue: () => ++checks < 5,
    );

    expect(result.cancelled, isTrue);
    expect(result.importedFolders, 1);
    expect((await store.list()).map((entry) => entry.path), ['batch']);
  });

  test(
    'cancellation during final lazy read returns cancelled result',
    () async {
      var active = true;
      final result = await UnifiedFileExchange.importEntries(
        destinationFolder: '',
        entries: [
          UnifiedImportEntry.fileFromSource('final.bin', () async {
            active = false;
            throw StateError('target disposed');
          }),
        ],
        shouldContinue: () => active,
      );

      expect(result.cancelled, isTrue);
      expect(result.failures, isEmpty);
      expect(
        (await store.list()).any((entry) => entry.path == 'final.bin'),
        isFalse,
      );
    },
  );

  test('queued folder creation rechecks cancellation before commit', () async {
    final gate = Completer<void>();
    final held = DirectoryMode.change('files', '', '', () => gate.future);
    var active = true;
    final importing = UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: const [UnifiedImportEntry.folder('queued')],
      shouldContinue: () => active,
    );
    await Future<void>.delayed(Duration.zero);
    active = false;
    gate.complete();
    await held;

    final result = await importing;
    expect(result.cancelled, isTrue);
    expect((await store.list()).map((entry) => entry.path), isEmpty);
  });

  test('long valid files and folders can still resolve collisions', () async {
    final longFile = '${'f' * 251}.txt';
    final longFolder = 'd' * 255;
    await store.write(longFile, Uint8List.fromList([1]), exact: true);
    await store.createFolder(longFolder, exact: true);

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file(longFile, Uint8List.fromList([2])),
        UnifiedImportEntry.folder(longFolder),
      ],
    );

    expect(result.importedFiles, 1);
    expect(result.importedFolders, 1);
    expect(result.failures, isEmpty);
    expect(await store.read('${'f' * 247} (1).txt'), [2]);
    expect(
      (await store.list()).any((entry) => entry.path == '${'d' * 251} (1)'),
      isTrue,
    );
  });

  testWidgets('drop wrapper reports when the platform has no system drop', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var reportedUnavailable = false;

    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedFileDropTarget(
          onDrop: (_) async {},
          onUnsupportedPlatform: () => reportedUnavailable = true,
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();

    expect(UnifiedFileDropTarget.supportsSystemDrop, isFalse);
    expect(reportedUnavailable, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('drop wrapper reports handler capture errors', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    Object? reportedError;
    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedFileDropTarget(
          onDrop: (_) async {},
          captureDropHandler: () => throw StateError('no destination'),
          onDropError: (error) => reportedError = error,
          child: const SizedBox.expand(),
        ),
      ),
    );
    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    target.onDragDone!(
      DropDoneDetails(
        files: [DropItemFile('/tmp/dropped.txt')],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await tester.pump();

    expect(reportedError, isA<StateError>());
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'imports dropped directory bytes and skips links and duplicate descendants',
    () async {
      final nested = Directory('${source.path}/folder/nested');
      await nested.create(recursive: true);
      final payload = File('${nested.path}/data.bin');
      await payload.writeAsBytes([4, 5, 6]);
      await Directory('${source.path}/folder/empty').create();
      final selectedFolder = Directory('${source.path}/folder');
      final link = Link('${source.path}/folder/linked');
      try {
        await link.create(source.path);
      } on FileSystemException {
        // Some platforms do not allow creating symlinks in test sandboxes.
      }

      final result = await UnifiedFileExchange.importDroppedPaths(
        destinationFolder: '',
        paths: [selectedFolder.path, payload.path],
      );

      expect(result.importedFiles, 1);
      expect(result.importedFolders, 3);
      expect(await store.read('folder/nested/data.bin'), [4, 5, 6]);
      expect((await store.list('folder/empty')), isEmpty);
      expect((await store.scanSnapshot()).files.keys, [
        'folder/nested/data.bin',
      ]);
    },
  );
}
