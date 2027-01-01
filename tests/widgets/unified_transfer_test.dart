import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/catcatch/models/media_kind.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/widgets/unified_destination_panel.dart';
import 'package:stroom/widgets/unified_transfer.dart';

void main() {
  test('transfer ancestry probes path segments, independent of batch size', () {
    final roots = {for (var i = 0; i < 10000; i++) 'root/$i'};
    var probes = 0;
    bool contains(String path) {
      probes++;
      return roots.contains(path);
    }

    for (final root in roots) {
      expect(hasTransferAncestor('$root/sub/leaf', contains), isTrue);
      expect(hasTransferAncestor('${root}x/leaf', contains), isFalse);
    }
    expect(probes, 40000);
    expect(hasTransferAncestor('root/1/${'a/' * 1000}file', contains), isTrue);
    expect(probes, 41001);
  });

  late DirectoryStore store;
  UnifiedTransferResult? result;
  final confirm = find.byType(FilledButton).last;
  final skip = find.text('Skip');

  setUp(() async {
    result = null;
    final base = await Directory.systemTemp.createTemp();
    addTearDown(() => base.delete(recursive: true));
    store = DirectoryStore.native('files', documentsPath: base.path);
    DirectoryMode.open = (_) => store;
    addTearDown(() => DirectoryMode.open = null);
    await store.createFolder('Dest');
    await store.write('a', Uint8List.fromList([1]));
    await store.write('b', Uint8List.fromList([2]));
    await store.write('Dest/b', Uint8List.fromList([3]));
  });

  Future<void> settle(WidgetTester tester, [bool Function()? ready]) async {
    await tester.pump();
    for (var i = 0; i < 3000; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready?.call() ??
          find.byType(LinearProgressIndicator).evaluate().isEmpty) {
        await tester.pumpAndSettle();
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
    }
    fail('Transfer did not settle');
  }

  Future<void> tap(
    WidgetTester tester,
    Finder target, [
    bool Function()? ready,
  ]) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await settle(tester, ready);
  }

  bool done() => result != null;
  bool conflict() => skip.hitTestable().evaluate().isNotEmpty;

  Future<void> open(
    WidgetTester tester,
    List<String> files, {
    bool move = false,
    List<String> folders = const [],
    String? destinationFolder,
    Set<String> Function()? currentAudioPaths,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: move ? ThemeData.dark() : ThemeData.light(),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showUnifiedTransfer(
                  context,
                  initialFolder: 'Dest',
                  operation: move
                      ? UnifiedDestinationOperation.move
                      : UnifiedDestinationOperation.copy,
                  sourceFolders: folders,
                  sourceFiles: files,
                  currentAudioPaths: currentAudioPaths,
                  expectedCompanions:
                      currentAudioPaths == null ? null : const {},
                  destinationFolder: destinationFolder,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tap(tester, find.text('Open'));
  }

  testWidgets(
      'conflict refresh reclassification survives an inconclusive probe',
      (tester) async {
    var kind = CatCatchMediaKind.video;
    var current = <String>{};
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async => kind;
    addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
    await tester.runAsync(() async {
      await store.write('movie.mov', Uint8List.fromList([1]));
      await store.write('Dest/movie.mov', Uint8List.fromList([2]));
    });
    await open(tester, ['movie.mov'],
        move: true,
        destinationFolder: 'Dest',
        currentAudioPaths: () => current);
    await settle(tester, conflict);
    current = {'movie.mov'};
    kind = CatCatchMediaKind.other;
    await tap(tester, confirm, done);
    expect(result!.error, isA<DirectoryEntryUnavailable>());
    expect(result!.completed, isEmpty);
    await tester.runAsync(() async {
      expect(await store.read('movie.mov'), [1]);
      expect(await store.read('Dest/movie.mov'), [2]);
      expect(
          (await store.scanSnapshot()).files.containsKey('Dest/movie (2).mov'),
          isFalse);
    });
  });

  testWidgets('nested folder creation waits for final copy confirmation', (
    tester,
  ) async {
    await open(tester, ['a']);
    await tap(tester, find.byIcon(Icons.create_new_folder_outlined));
    await tester.enterText(find.byType(TextField), 'New');
    await tester.pump();
    await tap(tester, confirm);
    await tester.runAsync(
      () async => expect(await store.list('Dest/New'), isEmpty),
    );
    await tap(tester, confirm, done);
    expect(result!.completed, {'a': 'Dest/New/a'});
    await tester.runAsync(() async {
      expect(await store.read('Dest/New/a'), [1]);
      expect(await store.read('a'), [1]);
    });
  });

  testWidgets('direct paste destination skips the destination picker', (
    tester,
  ) async {
    await open(tester, ['a'], destinationFolder: 'Dest');
    await settle(tester, done);
    expect(find.text('Copy'), findsNothing);
    expect(result!.completed, {'a': 'Dest/a'});
    await tester.runAsync(() async {
      expect(await store.read('Dest/a'), [1]);
    });
  });

  testWidgets('mixed move skips existing parent and conflict then keeps both', (
    tester,
  ) async {
    await tester.runAsync(() => store.write('Dest/a', Uint8List.fromList([4])));
    await open(tester, ['Dest/a', 'a', 'b'], move: true);
    await tap(tester, confirm, conflict);
    await tap(tester, skip);
    await tap(tester, confirm, conflict);
    await tap(tester, confirm, done);
    expect(result!.skipped, ['Dest/a', 'a']);
    expect(result!.completed, {'b': 'Dest/b (2)'});
    await tester.runAsync(() async {
      expect(await store.read('a'), [1]);
      expect(await store.read('Dest/b'), [3]);
      expect(await store.read('Dest/a'), [4]);
      expect(await store.read('Dest/b (2)'), [2]);
      expect((await store.list()).map((e) => e.path), isNot(contains('b')));
    });
  });

  testWidgets('late cancellation prevents earlier nonconflicting writes', (
    tester,
  ) async {
    await open(tester, ['a', 'b']);
    await tap(tester, confirm, conflict);
    await tap(tester, find.text('Cancel'), done);
    expect(result!.cancelled, isTrue);
    expect(result!.completed, isEmpty);
    await tester.runAsync(
      () async => expect((await store.list('Dest')).single.path, 'Dest/b'),
    );
  });

  testWidgets('reused replace prompts again for a protected source', (
    tester,
  ) async {
    await tester.runAsync(() => store.write('Dest/a', Uint8List.fromList([4])));
    await tester.runAsync(() async {
      await store.write('c', Uint8List.fromList([5]));
      await store.write('Dest/c', Uint8List.fromList([6]));
    });
    await open(tester, ['a', 'b', 'Dest/b', 'c']);
    await tap(tester, confirm, conflict);
    await tap(tester, find.text('Replace'));
    await tap(tester, find.byType(Checkbox));
    await tap(tester, confirm);
    await tap(tester, confirm, conflict);
    expect(find.text('Replace'), findsNothing);
    await tap(tester, confirm, conflict);
    expect(find.text('Replace'), findsNothing);
    await tap(tester, confirm, done);
    expect(result!.completed, {
      'a': 'Dest/a',
      'b': 'Dest/b (2)',
      'Dest/b': 'Dest/b (3)',
      'c': 'Dest/c',
    });
    await tester.runAsync(() async {
      expect(await store.read('Dest/a'), [1]);
      expect(await store.read('Dest/b'), [3]);
      expect(await store.read('Dest/c'), [5]);
      expect(await store.read('Dest/b (2)'), [2]);
      expect(await store.read('Dest/b (3)'), [3]);
    });
  });

  testWidgets('late destination collision returns partial progress and error', (
    tester,
  ) async {
    await open(tester, ['a', 'b']);
    await tap(tester, confirm, conflict);
    await tester.runAsync(
      () => store.write('Dest/b (2)', Uint8List.fromList([9])),
    );
    await tap(tester, confirm, done);
    expect(result!.completed, {'a': 'Dest/a'});
    expect(result!.error, isA<DirectoryConflict>());
    expect(result!.failedSource, 'b');
    await tester.runAsync(
      () async => expect(await store.read('Dest/b (2)'), [9]),
    );
  });

  testWidgets('planned folder prevents replacing an audio companion family', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.createFolder('song.mp3.txt');
      await store.write('song.mp3', Uint8List.fromList([1]));
      await store.write('Dest/song.mp3', Uint8List.fromList([2]));
    });
    await open(tester, ['song.mp3'], folders: ['song.mp3.txt']);
    await tap(tester, confirm, conflict);
    expect(find.text('Replace'), findsNothing);
    await tap(tester, confirm, done);
    expect(result!.completed, {
      'song.mp3.txt': 'Dest/song.mp3.txt',
      'song.mp3': 'Dest/song (2).mp3',
    });
    await tester.runAsync(() async {
      expect(await store.read('Dest/song.mp3'), [2]);
      expect(await store.read('Dest/song (2).mp3'), [1]);
    });
  });
}
