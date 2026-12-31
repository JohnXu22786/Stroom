import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/batch_rename.dart';
import 'package:stroom/utils/batch_rename_execution.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/folder_path_utils.dart';
import 'package:stroom/utils/manifest_bridge.dart';
import 'package:stroom/widgets/unified_rename.dart';

Widget _app(Widget child) => MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: child),
    );

void main() {
  late Directory temp;
  late DirectoryStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('unified_rename_test');
    store = DirectoryStore.native('files', documentsPath: temp.path);
    DirectoryMode.open = (root) {
      expect(root, 'files');
      return store;
    };
  });

  tearDown(() async {
    DirectoryMode.open = null;
    DirectoryMode.prepareChange = null;
    DirectoryMode.onChange = null;
    await temp.delete(recursive: true);
  });

  test(
    'mixed rename preserves audio companion and refuses stale undo',
    () async {
      await store.createFolder('album');
      await store.write('album/track.wav', Uint8List.fromList([1, 2, 3]));
      await store.write('album/track.wav.txt', Uint8List.fromList([4, 5]));
      await store.write('album/readme.bin', Uint8List.fromList([6]));

      final session = await UnifiedRenameAdapter.renamePaths({
        'album/track.wav': 'album/song.wav',
        'album/readme.bin': 'album/notes.bin',
      });
      expect(session.changes.map((c) => (c.oldPath, c.newPath)), [
        ('album/track.wav', 'album/song.wav'),
        ('album/readme.bin', 'album/notes.bin'),
      ]);
      expect(await store.read('album/song.wav.txt'), [4, 5]);

      await store.write(
        'album/song.wav.txt',
        Uint8List.fromList([9]),
        replace: true,
      );
      await expectLater(
        session.validateUndo(),
        throwsA(isA<UnifiedRenameStaleState>()),
      );
      expect(await store.read('album/song.wav.txt'), [9]);
    },
  );

  test('audio-only AVI rename moves its text companion', () async {
    final fixture =
        await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
    await store.write('clip.avi', Uint8List.fromList(fixture));
    await store.write('clip.avi.txt', Uint8List.fromList([65]));

    final session = await UnifiedRenameAdapter.renamePaths({
      'clip.avi': 'renamed.avi',
    });

    expect(await store.read('renamed.avi.txt'), [65]);
    expect((await store.scanFiles()).containsKey('clip.avi.txt'), isFalse);
    expect(session.changes.single.newPath, 'renamed.avi');
  });

  test('single rename preserves uppercase companion suffix in undo history',
      () async {
    final fixture =
        await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
    await store.write('clip.avi', Uint8List.fromList(fixture));
    await File('${temp.path}/files/clip.avi.TXT')
        .writeAsBytes(Uint8List.fromList([65]));

    final session = await UnifiedRenameAdapter.renamePaths({
      'clip.avi': 'renamed.avi',
    });

    expect(await store.read('renamed.avi.TXT'), [65]);
    expect(session.canUndo, isTrue);
    await session.validateUndo();
  });

  test('single rename fails closed on duplicate companion suffixes', () async {
    final fixture =
        await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
    await store.write('duplicate.avi', Uint8List.fromList(fixture));
    await store.write('duplicate.avi.txt', Uint8List.fromList([2]));
    await File('${temp.path}/files/duplicate.avi.TXT')
        .writeAsBytes(Uint8List.fromList([3]));

    await expectLater(
      UnifiedRenameAdapter.renamePaths({'duplicate.avi': 'renamed.avi'}),
      throwsA(isA<DirectoryConflict>()),
    );
    expect(await store.read('duplicate.avi'), Uint8List.fromList(fixture));
    expect(await store.read('duplicate.avi.txt'), [2]);
    expect(
      await File('${temp.path}/files/duplicate.avi.TXT').readAsBytes(),
      [3],
    );
    expect((await store.scanFiles()).containsKey('renamed.avi'), isFalse);
  });

  testWidgets('undo of audio-only AVI rename moves its text companion back',
      (tester) async {
    final fixture =
        File('tests/fixtures/catcatch/audio_only.avi').readAsBytesSync();
    late UnifiedRenameSession session;
    await tester.runAsync(() async {
      await store.write('clip.avi', Uint8List.fromList(fixture));
      await store.write('clip.avi.txt', Uint8List.fromList([65]));
      session = await UnifiedRenameAdapter.renamePaths({
        'clip.avi': 'renamed.avi',
      });
    });
    await tester.pumpWidget(_app(const SizedBox.shrink()));
    await tester.runAsync(
      () => session.undo(tester.element(find.byType(Scaffold))),
    );
    final result = await tester.runAsync(() async {
      final files = await store.scanFiles();
      return (
        companion: files.containsKey('clip.avi.txt')
            ? await store.read('clip.avi.txt')
            : null,
        renamedExists: files.containsKey('renamed.avi.txt'),
      );
    });
    expect(result!.companion, [65]);
    expect(result.renamedExists, isFalse);
  });

  testWidgets('undo preserves uppercase audio companion suffix',
      (tester) async {
    final fixture =
        File('tests/fixtures/catcatch/audio_only.avi').readAsBytesSync();
    late UnifiedRenameSession session;
    await tester.runAsync(() async {
      await store.write('upper.avi', Uint8List.fromList(fixture));
      await File('${temp.path}/files/upper.avi.TXT')
          .writeAsBytes(Uint8List.fromList([65]));
      session = await UnifiedRenameAdapter.renamePaths({
        'upper.avi': 'renamed.avi',
      });
    });
    await tester.pumpWidget(_app(const SizedBox.shrink()));
    await tester.runAsync(
      () => session.undo(tester.element(find.byType(Scaffold))),
    );
    final result = await tester.runAsync(() async {
      final files = await store.scanFiles();
      return (
        originalCompanion: files.containsKey('upper.avi.TXT')
            ? await File('${temp.path}/files/upper.avi.TXT').readAsBytes()
            : null,
        renamedCompanionExists:
            files.keys.any((path) => path.toLowerCase() == 'renamed.avi.txt'),
      );
    });
    expect(result!.originalCompanion, [65]);
    expect(result.renamedCompanionExists, isFalse);
  });

  test('folder undo rejects newly added descendants', () async {
    await store.createFolder('source');
    final session = await UnifiedRenameAdapter.renamePaths({
      'source': 'archive',
    });
    await store.createFolder('archive/new-child');
    await expectLater(
      session.validateUndo(),
      throwsA(isA<UnifiedRenameStaleState>()),
    );
  });

  test('undo refuses a companion created after an audio rename', () async {
    await store.write('solo.wav', Uint8List.fromList([1]));
    final session = await UnifiedRenameAdapter.renamePaths({
      'solo.wav': 'renamed.wav',
    });
    await store.write('renamed.wav.txt', Uint8List.fromList([2]));
    await expectLater(
      session.validateUndo(),
      throwsA(isA<UnifiedRenameStaleState>()),
    );
  });

  test('undo recognizes uppercase audio companion suffixes', () async {
    await store.write('upper.wav', Uint8List.fromList([1]));
    final session = await UnifiedRenameAdapter.renamePaths({
      'upper.wav': 'renamed-upper.wav',
    });
    await store.write('renamed-upper.wav.TXT', Uint8List.fromList([2]));
    await expectLater(
      session.validateUndo(),
      throwsA(isA<UnifiedRenameStaleState>()),
    );
  });

  test('folder and nested rename history validates before undo', () async {
    await store.createFolder('root');
    await store.createFolder('root/child');
    await store.write('root/child/track.wav', Uint8List.fromList([1]));
    await store.write('root/child/track.wav.txt', Uint8List.fromList([2]));
    final session = await UnifiedRenameAdapter.renamePaths({
      'root/child': 'root/inner',
      'root': 'archive',
    });
    expect(await store.read('archive/inner/track.wav'), [1]);
    expect(await store.read('archive/inner/track.wav.txt'), [2]);
    await session.validateUndo();
  });

  test(
    'mapping conflicts are rejected before any rename is committed',
    () async {
      await store.write('a.bin', Uint8List.fromList([1]));
      await store.write('b.bin', Uint8List.fromList([2]));
      await expectLater(
        UnifiedRenameAdapter.renamePaths({
          'a.bin': 'same.bin',
          'b.bin': 'same.bin',
        }),
        throwsArgumentError,
      );
      expect(await store.read('a.bin'), [1]);
      expect(await store.read('b.bin'), [2]);
    },
  );

  test('changed targets are not adopted into undo history', () async {
    await store.write('source.bin', Uint8List.fromList([1]));
    DirectoryMode.onChange = (root, from, to) async {
      if (root == 'files' && to == 'renamed.bin') {
        await store.write(to!, Uint8List.fromList([9, 9]), replace: true);
      }
    };
    final session = await UnifiedRenameAdapter.renamePaths({
      'source.bin': 'renamed.bin',
    });
    DirectoryMode.onChange = null;
    expect(session.canUndo, isFalse);
    await expectLater(
      session.validateUndo(),
      throwsA(isA<UnifiedRenameStaleState>()),
    );
    expect(await store.read('renamed.bin'), [9, 9]);
  });

  test(
    'single-name extension normalization preserves repeated current suffix',
    () {
      expect(
        UnifiedRenameAdapter.normalizeSingleFileName(
          'b.txt.txt',
          'a',
          'txt',
          'txt',
        ),
        'b.txt',
      );
      expect(
        UnifiedRenameAdapter.normalizeSingleFileName(
          'b.md.txt',
          'a',
          'txt',
          'md',
        ),
        'b',
      );
      expect(
        UnifiedRenameAdapter.singleFileTargetPath(
          'a.txt',
          'b.txt.txt',
          'a',
          'txt',
          'txt',
        ),
        'b.txt.txt',
      );
      expect(
        UnifiedRenameAdapter.singleFileTargetPath(
          'README.TXT',
          'README',
          'README',
          'txt',
          'txt',
        ),
        isNull,
      );
      final longBaseName = 'a' * 111;
      expect(
        UnifiedRenameAdapter.singleFileTargetPath(
          '$longBaseName.txt',
          longBaseName,
          longBaseName,
          'txt',
          'txt',
        ),
        isNull,
      );
      expect(
        UnifiedRenameAdapter.singleFileTargetPath(
          'a.txt',
          'a.txt',
          'a',
          'txt',
          'txt',
        ),
        isNull,
      );
      expect(
        UnifiedRenameAdapter.singleFileTargetPath(
          'a.txt',
          'a.txt',
          'a',
          'txt',
          'txt',
        ),
        isNull,
      );
    },
  );

  test('batch snapshot follows uppercase audio companion renames', () {
    final snapshot = BatchRenameSnapshot(
      const [
        BatchRenameItem(
          id: 'track.wav',
          isFolder: false,
          name: 'track',
          format: 'wav',
        ),
      ],
      const {},
      companions: const {'track.wav.TXT'},
    );
    final renamed = snapshot.renamed(
      const BatchRenameEntry(
        isFolder: false,
        id: 'track.wav',
        newBaseName: 'renamed',
      ),
    );
    expect(renamed.companions, {'renamed.wav.TXT'});
  });

  test('batch snapshot does not rename a case-distinct primary companion', () {
    final snapshot = BatchRenameSnapshot(
      const [
        BatchRenameItem(
          id: 'track.wav',
          isFolder: false,
          name: 'track',
          format: 'wav',
        ),
      ],
      const {},
      companions: const {'track.wav.TXT', 'Track.wav.txt'},
    );
    final renamed = snapshot.renamed(
      const BatchRenameEntry(
        isFolder: false,
        id: 'track.wav',
        newBaseName: 'renamed',
      ),
    );

    expect(renamed.companions, {'renamed.wav.TXT', 'Track.wav.txt'});
  });

  test('single-folder input accepts its full relative path as a no-op', () {
    expect(
      UnifiedRenameAdapter.normalizeSingleFolderName(
        'parent/child',
        'parent/child',
        'child',
      ),
      isNull,
    );
    expect(
      UnifiedRenameAdapter.normalizeSingleFolderName(
        ' leading',
        'parent/ leading',
        ' leading',
      ),
      isNull,
    );
  });

  test('created-time template stays unavailable without creation metadata', () {
    const item = BatchRenameItem(
      id: 'notes.txt',
      isFolder: false,
      name: 'notes',
      format: 'txt',
      createdAt: null,
      modifiedAt: null,
    );
    final plan = computeBatchRenamePlan(
      items: const [item],
      config: const BatchRenameConfig(
        template: BatchTemplateOp(enabled: true, pattern: '{created}'),
      ),
      bridge: ManifestBridge(
        getFolderBaseName: FolderPathUtils.getFolderBaseName,
        getParentFolderPath: FolderPathUtils.getParentFolderPath,
        getChildFolderPaths: FolderPathUtils.getChildFolderPaths,
        validateFolderName: FolderPathUtils.validateFolderName,
        getAllDescendantFolderPaths:
            FolderPathUtils.getAllDescendantFolderPaths,
      ),
      allFolders: const {},
      allFiles: const [item],
    );
    expect(plan.canApply, isFalse);
    expect(plan.results.single.error, isNotNull);
  });

  testWidgets('single rename validates file and folder name limits', (
    tester,
  ) async {
    late AppLocalizations strings;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) {
            strings = AppLocalizations.of(context)!;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(
      UnifiedRenameAdapter.validateSingleFileName('a' * 111, strings),
      strings.batchDlgNameTooLong(strings.batchDlgFileName, '110'),
    );
    expect(
      UnifiedRenameAdapter.validateSingleFileName(
        'a' * 111,
        strings,
        allowExistingOverlength: true,
      ),
      isNull,
    );
    expect(
      UnifiedRenameAdapter.validateSingleFolderName('a' * 101, strings),
      strings.batchDlgNameTooLong(strings.batchDlgFolderName, '100'),
    );
    expect(UnifiedRenameAdapter.validateSingleFileName('a', strings), isNull);
  });

  testWidgets('single rename input exposes format choices when supported', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'notes');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => UnifiedRenameFileDialog(
                controller: controller,
                initialFormat: 'txt',
                formatOptions: const ['txt', 'md'],
              ),
            ),
            child: const Text('rename'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('rename'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('fm_rename_file_format_dropdown')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('validation failures remain visible and allow retry', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'notes');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => UnifiedRenameFileDialog(
                controller: controller,
                initialFormat: 'txt',
                formatOptions: const ['txt'],
                validate: (_, _) async => throw StateError('source changed'),
              ),
            ),
            child: const Text('rename'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('rename'));
    await tester.pumpAndSettle();
    final confirm = find.byKey(const Key('fm_rename_confirm_btn'));
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    final context = tester.element(
      find.byKey(const Key('fm_rename_file_dialog')),
    );
    expect(
      find.text(AppLocalizations.of(context)!.batchDlgConflictError),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
  });

  testWidgets('editable controls stay disabled while async validation runs', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'notes');
    final validation = Completer<String?>();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => UnifiedRenameFileDialog(
                controller: controller,
                initialFormat: 'txt',
                formatOptions: const ['txt', 'md'],
                validate: (_, _) => validation.future,
              ),
            ),
            child: const Text('rename'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('rename'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm_rename_confirm_btn')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('fm_rename_file_input')))
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const Key('fm_rename_file_format_dropdown')),
          )
          .onChanged,
      isNull,
    );
    validation.complete(null);
    await tester.pumpAndSettle();
  });
}
