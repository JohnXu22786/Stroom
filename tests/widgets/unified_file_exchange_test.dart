import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/widgets/unified_file_exchange.dart';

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
