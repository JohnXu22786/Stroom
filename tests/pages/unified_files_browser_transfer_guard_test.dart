import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/catcatch/models/media_kind.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/files_page_shared.dart';
import 'package:stroom/pages/unified_files_browser_page.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';

class _GuardStore extends DirectoryStore {
  _GuardStore(String path) : super.native('files', documentsPath: path);

  Completer<void>? gate;
  Object? failure;
  int rootLists = 0;
  @override
  Future<List<DirectoryEntry>> list([String folder = '', int? matchingSize]) {
    if (folder.isEmpty) rootLists++;
    return super.list(folder, matchingSize);
  }

  int probeVersions = 0;
  @override
  Future<String> nativeProbeVersion(String nativePath) async {
    final version = await super.nativeProbeVersion(nativePath);
    probeVersions++;
    return version;
  }

  Completer<void>? digestGate;
  int fingerprints = 0;
  @override
  Future<String> fingerprint(String path) async {
    if (digestGate != null && path.endsWith('a.mp3.TXT')) {
      final gate = digestGate!;
      digestGate = null;
      await gate.future;
      throw DirectoryEntryUnavailable(path);
    }
    final digest = await super.fingerprint(path);
    fingerprints++;
    return digest;
  }

  int scans = 0;
  int versionReads = 0;
  @override
  Future<DirectorySnapshot> scanSnapshot() async {
    final snapshot = await super.scanSnapshot();
    scans++;
    return snapshot;
  }

  @override
  Future<String> version(String path) async {
    versionReads++;
    await gate?.future;
    if (failure != null) throw failure!;
    return super.version(path);
  }
}

void main() {
  late _GuardStore store;
  late String root;
  Finder tree(String path) => find.byKey(Key('unified-folder-tree:$path'));

  Future<void> until(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 1000; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 30));
      if (ready()) return;
    }
    fail('Browser did not settle');
  }

  void browserTest(String name, WidgetTesterCallback body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        // Drain native work before the next widget test starts a new fake clock.
        var drained = false;
        DirectoryMode.settled
            .then((_) => store.scanSnapshot())
            .then((_) => drained = true);
        await until(tester, () => drained);
      }
    });
  }

  Future<void> open(WidgetTester tester,
      {bool dark = false, bool nested = false, String? audio}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'unifiedFiles.preview': false});
    final directory =
        (await tester.runAsync(() => Directory.systemTemp.createTemp()))!;
    addTearDown(() => directory.delete(recursive: true));
    root = '${directory.path}/files';
    await tester.runAsync(() async {
      await Directory('$root/Dest').create(recursive: true);
      await Directory('$root/Parent/Child').create(recursive: true);
      if (audio != null) {
        await Directory('$root/Songs').create();
        await File('$root/Songs/a.mp3').writeAsString('audio');
        if (audio == 'pair') {
          await File('$root/Songs/d.mp3').writeAsString('second');
          await File('$root/Songs/d.mp3.txt').writeAsString('notes');
        }
        if (audio == 'folder') {
          await Directory('$root/Songs/a.mp3.txt').create();
        }
        if (audio == 'standalone') {
          await File('$root/Songs/movie.mov.txt').writeAsString('notes');
        }
        if (audio == 'mov') {
          await File('$root/Songs/movie.mov').writeAsString('audio');
        }
        if (audio != 'add' && audio != 'folder') {
          await File('$root/Songs/a.mp3.TXT').writeAsString('text');
        }
        if (audio == 'ambiguous') {
          await File('$root/Songs/a.mp3.txt').writeAsString('other');
        }
        for (final file in ['b.txt', 'c.txt']) {
          await File('$root/Songs/$file').writeAsString(file);
        }
      }
      if (nested) {
        await File('$root/Parent/Child/note.txt').writeAsString('nested');
        await Directory('$root/ParentTwo').create();
        await Directory('$root/Parent/ParentChild').create();
        await File('$root/Parent/ParentChild/note').writeAsString('content');
        await File('$root/Parent.txt').writeAsString('peer');
      }
      for (final name in ['a', 'b', 'c']) {
        await File('$root/$name.txt').writeAsString(name);
      }
    });
    store = _GuardStore(directory.path);
    DirectoryMode.enabled = DirectoryMode.unified = true;
    DirectoryMode.open = (_) => store;
    addTearDown(() {
      DirectoryMode.enabled = DirectoryMode.unified = false;
      DirectoryMode.open = null;
      DirectoryMode.prepareChange = null;
      DirectoryMode.onChange = null;
    });
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const UnifiedFilesBrowserPage(),
    )));
    await until(tester, () => find.text('a.txt').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
  }

  Future<void> command(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  Future<void> select(WidgetTester tester, List<Finder> items) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    for (final item in items) {
      await tester.tap(item);
      await tester.pump();
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> drag(WidgetTester tester, String path,
      {Future<void> Function()? beforeDrop}) async {
    final handle = find
        .byWidgetPredicate((w) => w is Draggable<String> && w.data == path)
        .first;
    final gesture = await tester.startGesture(tester.getCenter(handle),
        kind: PointerDeviceKind.mouse);
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(tree('Dest')));
    await tester.pump();
    await beforeDrop?.call();
    await gesture.up();
    await tester.pump();
  }

  for (final action in ['Copy', 'Move', 'stale']) {
    browserTest('search item menu transfers disjoint roots: $action',
        (tester) async {
      await open(tester, nested: true, dark: action == 'Move');
      if (action == 'Move') {
        tester.view.physicalSize = const Size(440, 900);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Parent');
      await tester.tap(find.text('Search').last);
      await tester.pumpAndSettle();
      final parent = find.byKey(const Key('unified-folder-row:Parent'));
      await select(tester, [
        parent,
        find.byKey(const Key('unified-folder-row:Parent/ParentChild')),
        find.text('Parent.txt').first,
      ]);
      await tester.longPress(parent);
      final menu = find.widgetWithText(
          PopupMenuItem<String>, action == 'Move' ? 'Move' : 'Copy');
      await until(tester, () => menu.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      final dest =
          find.descendant(of: find.byType(Dialog), matching: find.text('Dest'));
      await until(tester, () => dest.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      if (action == 'stale') {
        await tester.runAsync(() =>
            File('$root/Parent/ParentChild/note').writeAsString('changed'));
      }
      await tester.tap(dest);
      await until(
          tester,
          () =>
              find.byKey(const ValueKey('Dest')).evaluate().isNotEmpty &&
              find.byType(LinearProgressIndicator).evaluate().isEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      final peer = File('$root/Dest/Parent.txt');
      await until(
          tester,
          () =>
              find.byType(SnackBar).evaluate().isNotEmpty || peer.existsSync());
      if (action == 'stale') {
        expect(peer.existsSync(), isFalse);
        expect(Directory('$root/Dest/Parent').existsSync(), isFalse);
      } else {
        expect(peer.readAsStringSync(), 'peer');
        expect(File('$root/Dest/Parent/ParentChild/note').readAsStringSync(),
            'content');
        expect(Directory('$root/Dest/ParentChild').existsSync(), isFalse);
        expect(Directory('$root/Parent').existsSync(), action == 'Copy');
      }
    });
  }

  for (final prune in [true, false]) {
    browserTest('delayed companion digest after rename prune=$prune',
        (tester) async {
      await open(tester, audio: 'pair');
      await tester.tap(tree('Songs'));
      await tester.pumpAndSettle();
      await select(
          tester, [find.text('a.mp3'), find.text('b.txt'), find.text('d.mp3')]);
      final gate = store.digestGate = Completer<void>();
      await command(tester, LogicalKeyboardKey.keyC);
      await until(tester, () => store.digestGate == null);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      if (prune) {
        await select(tester, [find.text('a.mp3')]);
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        final input = find.byKey(const Key('fm_rename_file_input'));
        await until(tester, () => input.evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        await tester.enterText(input, 'changed');
        await tester.tap(find.byKey(const Key('fm_rename_confirm_btn')));
        await until(
            tester, () => find.text('changed.mp3').evaluate().isNotEmpty);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      gate.complete();
      await tester.tap(tree('Dest'));
      await tester.pumpAndSettle();
      final collision = File('$root/Dest/d.mp3');
      DirectoryMode.onChange = (_, from, to) async {
        if (to == 'Dest/b.txt') await collision.writeAsString('occupied');
      };
      await command(tester, LogicalKeyboardKey.keyV);
      await until(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(File('$root/Dest/b.txt').existsSync(), prune);
      expect(collision.existsSync(), prune);
      if (prune) {
        // The successful root must be pruned, but the pending audio family
        // still needs its original digest when the paste is retried.
        DirectoryMode.onChange = null;
        await tester.runAsync(collision.delete);
        await command(tester, LogicalKeyboardKey.keyV);
      }
      final copied = File('$root/Dest/d.mp3.txt');
      await until(
          tester,
          () =>
              !prune ||
              copied.existsSync() ||
              find.text('Skip').evaluate().isNotEmpty);
      expect(File('$root/Dest/a.mp3').existsSync(), isFalse);
      expect(copied.existsSync(), prune);
      if (prune) expect(copied.readAsStringSync(), 'notes');
    });
  }

  for (final dragSource in [true, false]) {
    browserTest('reject changed tree after selection drag=$dragSource',
        (tester) async {
      await open(tester);
      await select(tester, [tree('Parent')]);
      Future<void> change() async {
        await tester
            .runAsync(() => File('$root/Parent/new').writeAsString('new'));
      }

      if (dragSource) {
        await drag(tester, 'Parent', beforeDrop: change);
      } else {
        await tester.tap(find.byTooltip('Move').last);
        final dest = find.descendant(
            of: find.byType(Dialog), matching: find.text('Dest'));
        await until(tester, () => dest.evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        await change();
        await tester.tap(dest);
        await until(
            tester,
            () =>
                find.byKey(const ValueKey('Dest')).evaluate().isNotEmpty &&
                find.byType(LinearProgressIndicator).evaluate().isEmpty);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FilledButton).last);
      }
      await until(
          tester,
          () =>
              find.byType(SnackBar).evaluate().isNotEmpty ||
              Directory('$root/Dest/Parent').existsSync());
      expect(File('$root/Parent/new').existsSync(), isTrue);
    });
  }

  browserTest('rename cancel discards file replaced by directory',
      (tester) async {
    await open(tester);
    await select(tester, [find.text('a.txt')]);
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    final cancel = find.byKey(const Key('fm_rename_cancel_btn'));
    await until(tester, () => cancel.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    final before = store.scans;
    await tester.runAsync(() async {
      await File('$root/a.txt').delete();
      await Directory('$root/a.txt').create();
    });
    // ignore: invalid_use_of_visible_for_testing_member
    tester.container().read(filesRefreshSignalProvider.notifier).state++;
    await until(tester, () => store.scans > before);
    await tester.pumpAndSettle();
    await tester.tap(cancel);
    await until(tester, () => store.scans > before + 1);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unified-selection-rename')), findsNothing);
  });

  browserTest('folder named like companion remains actionable', (tester) async {
    await open(tester, audio: 'folder');
    await tester.tap(tree('Songs'));
    await tester.pumpAndSettle();
    await select(tester, [find.text('a.mp3.txt').last]);
    expect(
        tester
            .widget<IconButton>(
                find.byKey(const Key('unified-selection-rename')))
            .onPressed,
        isNotNull);
  });

  for (final primaryFolder in ['Songs', 'Dest']) {
    browserTest('clipboard observes refreshed audio in $primaryFolder',
        (tester) async {
      addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
      await open(tester, audio: 'standalone');
      await tester.tap(tree('Songs'));
      await tester.pumpAndSettle();
      await select(tester, [find.text('movie.mov.txt')]);
      await command(tester, LogicalKeyboardKey.keyX);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.tap(tree('Dest'));
      await tester.pumpAndSettle();
      await tester.runAsync(
          () => File('$root/$primaryFolder/movie.mov').writeAsString('audio'));
      // Wait for classification as well as the directory listing.
      DirectoryLibrary.audioProbeOverrideForTesting =
          (_) async => CatCatchMediaKind.audio;
      await DirectoryMode.output(() async {});
      await until(tester, () => store.probeVersions >= 2);
      await tester.pumpAndSettle();
      await command(tester, LogicalKeyboardKey.keyV);
      final hidden = File('$root/Dest/movie.mov.txt');
      final renamed = File('$root/Dest/movie.mov (2).txt');
      if (primaryFolder == 'Dest') {
        await until(
            tester,
            () =>
                hidden.existsSync() || find.text('Skip').evaluate().isNotEmpty);
        expect(hidden.existsSync(), isFalse);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FilledButton).last);
      }
      await until(
          tester,
          () =>
              hidden.existsSync() ||
              renamed.existsSync() ||
              find.byType(SnackBar).evaluate().isNotEmpty);
      expect(hidden.existsSync(), isFalse);
      expect(
          primaryFolder == 'Songs'
              ? File('$root/Songs/movie.mov.txt').readAsStringSync()
              : renamed.readAsStringSync(),
          'notes');
    });
  }

  browserTest('refresh during conflict preserves a newly paired source',
      (tester) async {
    addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
    await open(tester, audio: 'standalone');
    await tester.runAsync(
        () => File('$root/Dest/movie.mov.txt').writeAsString('existing'));
    await tester.tap(tree('Songs'));
    await tester.pumpAndSettle();
    await select(tester, [find.text('movie.mov.txt')]);
    await command(tester, LogicalKeyboardKey.keyX);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(tree('Dest'));
    await tester.pumpAndSettle();
    await command(tester, LogicalKeyboardKey.keyV);
    await until(tester, () => find.text('Skip').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    DirectoryLibrary.audioProbeOverrideForTesting =
        (_) async => CatCatchMediaKind.audio;
    await tester
        .runAsync(() => File('$root/Songs/movie.mov').writeAsString('audio'));
    await DirectoryMode.output(() async {});
    await until(tester, () => store.probeVersions >= 2);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).last);
    final source = File('$root/Songs/movie.mov.txt');
    await until(
        tester,
        () =>
            !source.existsSync() ||
            find.byType(SnackBar).evaluate().isNotEmpty);
    expect(source.readAsStringSync(), 'notes');
    expect(File('$root/Dest/movie.mov.txt').readAsStringSync(), 'existing');
  });

  browserTest('clipboard rejects reclassified movie', (tester) async {
    var kind = CatCatchMediaKind.video;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async => kind;
    addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
    await open(tester, audio: 'mov');
    await tester.tap(tree('Songs'));
    await tester.pumpAndSettle();
    await select(tester, [find.text('movie.mov')]);
    await command(tester, LogicalKeyboardKey.keyC);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(tree('Dest'));
    await tester.pumpAndSettle();
    kind = CatCatchMediaKind.audio;
    await command(tester, LogicalKeyboardKey.keyV);
    await until(
        tester,
        () =>
            find.byType(SnackBar).evaluate().isNotEmpty ||
            File('$root/Dest/movie.mov').existsSync());
    expect(File('$root/Dest/movie.mov').existsSync(), isFalse);
  });

  for (final change in ['preserved', 'replace', 'add', 'remove', 'ambiguous']) {
    browserTest('audio clipboard rejects companion $change after refresh',
        (tester) async {
      await open(tester, audio: change, dark: change == 'replace');
      await tester.tap(tree('Songs'));
      await tester.pumpAndSettle();
      await select(tester, [find.text('b.txt'), find.text('a.mp3')]);
      await command(
          tester,
          change == 'replace'
              ? LogicalKeyboardKey.keyC
              : LogicalKeyboardKey.keyX);
      if (change == 'preserved') {
        // Finish the asynchronous copy-time read before the external write.
        await until(tester, () => store.fingerprints > 0);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.tap(tree('Dest'));
      await tester.pumpAndSettle();
      final before = store.scans;
      await tester.runAsync(() async {
        final sidecar = File('$root/Songs/a.mp3.TXT');
        if (change == 'preserved') {
          final modified = await sidecar.lastModified();
          await sidecar.writeAsString('edit');
          await sidecar.setLastModified(modified);
        } else if (change == 'remove') {
          await sidecar.delete();
        } else if (change == 'ambiguous') {
          await File('$root/Songs/a.mp3.txt').delete();
        } else {
          await sidecar.writeAsString('new text');
        }
      });
      await DirectoryMode.output(() async {});
      await until(tester, () => store.scans > before);
      await tester.pumpAndSettle();
      await command(tester, LogicalKeyboardKey.keyV);
      await until(
          tester,
          () =>
              find.byType(SnackBar).evaluate().isNotEmpty ||
              File('$root/Dest/b.txt').existsSync());
      expect(File('$root/Dest/b.txt').existsSync(), isFalse);
      expect(File('$root/Songs/a.mp3').existsSync(), isTrue);
    });
  }

  browserTest('audio batch drag survives companion pruning after Ctrl+A',
      (tester) async {
    await open(tester, audio: 'move');
    await tester.tap(tree('Songs'));
    await tester.pumpAndSettle();
    await command(tester, LogicalKeyboardKey.keyA);
    expect(find.text('4 files, 0 subfolders'), findsWidgets);
    final gate = Completer<void>();
    var secondStarted = false;
    DirectoryMode.prepareChange = (_, from, to) async {
      if (from == 'Songs/b.txt') {
        secondStarted = true;
        await gate.future;
      }
    };
    final before = store.scans;
    await drag(tester, 'Songs/a.mp3');
    try {
      await until(
          tester,
          () =>
              secondStarted &&
              store.scans > before &&
              find.text('a.mp3.TXT').evaluate().isEmpty &&
              find.text('2 files, 0 subfolders').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(File('$root/Dest/c.txt').existsSync(), isFalse);
      expect(File('$root/Dest/a.mp3.TXT').readAsStringSync(), 'text');
    } finally {
      gate.complete();
    }
    await until(tester, () => File('$root/Dest/c.txt').existsSync());
  });

  for (final key in [LogicalKeyboardKey.keyC, LogicalKeyboardKey.keyX]) {
    browserTest('Ctrl+${key.keyLabel} rejects a refreshed replacement',
        (tester) async {
      await open(tester, dark: key == LogicalKeyboardKey.keyX);
      await select(tester, [find.text('a.txt')]);
      await command(tester, key);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.tap(tree('Dest'));
      await tester.pumpAndSettle();
      final before = store.scans;
      await tester
          .runAsync(() => File('$root/a.txt').writeAsString('replacement'));
      await DirectoryMode.output(() async {});
      await until(tester, () => store.scans > before);
      await tester.pumpAndSettle();
      await command(tester, LogicalKeyboardKey.keyV);
      await until(
          tester,
          () =>
              find.byType(SnackBar).evaluate().isNotEmpty ||
              File('$root/Dest/a.txt').existsSync());
      expect(find.textContaining('Unable to access 1 selected file'),
          findsOneWidget);
      expect(File('$root/Dest/a.txt').existsSync(), isFalse);
    });
  }

  browserTest('cut reports rollback and retains only pending paths for retry',
      (tester) async {
    await open(tester);
    await select(tester, [find.text('a.txt'), find.text('b.txt')]);
    await command(tester, LogicalKeyboardKey.keyX);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(tree('Dest'));
    await tester.pumpAndSettle();
    DirectoryMode.prepareChange = (_, from, to) async {
      if (from == 'b.txt') {
        DirectoryMode.rollback = () async => throw const FileSystemException(
            'Recovery required', '/temp/recover');
        throw StateError('commit failed');
      }
    };
    await command(tester, LogicalKeyboardKey.keyV);
    await until(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
    expect(find.textContaining('/temp/recover'), findsOneWidget);
    expect(File('$root/Dest/a.txt').existsSync(), isTrue);
    DirectoryMode.prepareChange = null;
    await command(tester, LogicalKeyboardKey.keyV);
    await until(tester, () => File('$root/Dest/b.txt').existsSync());
  });

  browserTest('copy retries only unfinished sources after a late collision',
      (tester) async {
    await open(tester);
    await select(tester, [find.text('a.txt'), find.text('b.txt')]);
    await command(tester, LogicalKeyboardKey.keyC);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(tree('Dest'));
    await tester.pumpAndSettle();
    final collision = File('$root/Dest/b.txt');
    DirectoryMode.onChange = (_, from, to) async {
      if (to == 'Dest/a.txt') await collision.writeAsString('occupied');
    };
    await command(tester, LogicalKeyboardKey.keyV);
    await until(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
    expect(File('$root/Dest/a.txt').readAsStringSync(), 'a');
    expect(collision.readAsStringSync(), 'occupied');
    DirectoryMode.onChange = null;
    await tester.runAsync(collision.delete);
    await command(tester, LogicalKeyboardKey.keyV);
    await until(
        tester,
        () =>
            collision.existsSync() || find.text('Skip').evaluate().isNotEmpty);
    expect(find.text('Skip'), findsNothing);
    expect(collision.readAsStringSync(), 'b');
  });

  browserTest('dragging parent and selected descendant moves a single tree',
      (tester) async {
    await open(tester);
    await tester.tap(
        find.descendant(of: tree('Parent'), matching: find.byType(IconButton)));
    await tester.pumpAndSettle();
    await select(tester, [tree('Parent'), tree('Parent/Child')]);
    await drag(tester, 'Parent');
    await until(
        tester, () => Directory('$root/Dest/Parent/Child').existsSync());
    expect(Directory('$root/Dest/Child').existsSync(), isFalse);
  });

  browserTest('reappearing pruned source cancels remaining moves',
      (tester) async {
    await open(tester);
    await select(
        tester, [find.text('a.txt'), find.text('b.txt'), find.text('c.txt')]);
    final first = Completer<void>();
    final second = Completer<void>();
    var started = false;
    DirectoryMode.onChange = (_, from, to) async {
      if (from == 'a.txt') await first.future;
    };
    DirectoryMode.prepareChange = (_, from, to) async {
      if (from == 'b.txt') {
        started = true;
        await second.future;
      }
    };
    await drag(tester, 'a.txt');
    try {
      await until(tester, () => find.text('a.txt').evaluate().isEmpty);
      first.complete();
      await until(tester, () => started);
      await tester
          .runAsync(() => File('$root/a.txt').writeAsString('replacement'));
      tester.container().read(filesRefreshSignalProvider.notifier).state++;
      await until(tester, () => find.text('a.txt').evaluate().isNotEmpty);
    } finally {
      if (!first.isCompleted) first.complete();
      second.complete();
    }
    await until(
        tester,
        () =>
            find.text('b.txt').evaluate().isEmpty &&
            DirectoryMode.activeChange == null);
    await tester.pumpAndSettle();
    expect(File('$root/c.txt').existsSync(), isTrue);
  });

  for (final cancel in [false, true]) {
    browserTest('batch drag with refresh and cancel=$cancel', (tester) async {
      await open(tester);
      await select(
          tester, [find.text('a.txt'), find.text('b.txt'), find.text('c.txt')]);
      final gate = Completer<void>();
      var secondStarted = false;
      DirectoryMode.prepareChange = (_, from, to) async {
        if (from == 'b.txt') {
          secondStarted = true;
          await gate.future;
        }
      };
      await drag(tester, 'a.txt');
      final before = store.scans;

      try {
        await until(tester, () => secondStarted && store.scans > before);
        await tester.pumpAndSettle();
        if (cancel) await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } finally {
        gate.complete();
      }
      await tester.pump();
      if (cancel) {
        await until(
            tester,
            () =>
                File('$root/Dest/b.txt').existsSync() &&
                DirectoryMode.activeChange == null);
        expect(File('$root/c.txt').existsSync(), isTrue);
      } else {
        await until(tester, () => File('$root/Dest/c.txt').existsSync());
        expect(File('$root/Dest/b.txt').existsSync(), isTrue);
      }
    });
  }

  browserTest('F2 validation allows refresh to prune deleted selections',
      (tester) async {
    await open(tester);
    await select(tester, [find.text('a.txt')]);
    store.gate = Completer<void>();
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    final before = store.scans;
    await tester.runAsync(() => File('$root/a.txt').delete());
    await DirectoryMode.output(() async {});
    await until(tester, () => store.scans > before);
    store.gate!.complete();
    await until(
        tester,
        () => find
            .byKey(const Key('unified-selection-rename'))
            .evaluate()
            .isEmpty);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unified-selection-rename')), findsNothing);
  });

  browserTest('folder paste validates multiple trees without a library rescan',
      (tester) async {
    await open(tester, nested: true);
    await select(tester, [tree('Parent'), tree('ParentTwo')]);
    await command(tester, LogicalKeyboardKey.keyX);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(tree('Dest'));
    await tester.pumpAndSettle();
    // Let the browser finish its initial metadata reconciliation before
    // measuring scans started by the paste itself.
    var ready = false;
    store.list().then((_) => ready = true);
    await until(tester, () => ready);
    final before = store.scans;
    store.rootLists = 0;
    int? listsAtCommit;
    int? scansAtCommit;
    DirectoryMode.prepareChange = (_, from, to) async {
      listsAtCommit ??= store.rootLists;
      scansAtCommit ??= store.scans;
    };
    await command(tester, LogicalKeyboardKey.keyV);
    await until(tester, () => scansAtCommit != null);
    expect(scansAtCommit, before);
    expect(listsAtCommit, 1);
    await until(tester, () => Directory('$root/Dest/ParentTwo').existsSync());
    expect(
        File('$root/Dest/Parent/Child/note.txt').readAsStringSync(), 'nested');
  });

  browserTest('cut rejects a replacement folder with different descendants',
      (tester) async {
    await open(tester);
    await select(tester, [tree('Parent')]);
    await command(tester, LogicalKeyboardKey.keyX);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(tree('Dest'));
    await tester.pumpAndSettle();
    final before = store.scans;
    await tester.runAsync(() async {
      await Directory('$root/Parent').delete(recursive: true);
      await Directory('$root/Parent/New').create(recursive: true);
    });
    await DirectoryMode.output(() async {});
    await until(tester, () => store.scans > before);
    await command(tester, LogicalKeyboardKey.keyV);
    await until(
        tester,
        () =>
            find.byType(SnackBar).evaluate().isNotEmpty ||
            Directory('$root/Dest/Parent').existsSync());
    expect(find.textContaining('Unable to access 1 selected file'),
        findsOneWidget);
    expect(Directory('$root/Parent/New').existsSync(), isTrue);
  });

  browserTest('F2 twice during validation opens only one rename',
      (tester) async {
    await open(tester);
    await select(tester, [find.text('a.txt')]);
    store.gate = Completer<void>();
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    expect(store.versionReads, 1);
    store.gate!.complete();
    final dialog =
        find.byKey(const Key('fm_rename_file_dialog'), skipOffstage: false);
    await until(tester, () => dialog.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.tap(find.byKey(const Key('fm_rename_cancel_btn')));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });

  browserTest('validation I/O errors survive selection changes',
      (tester) async {
    await open(tester);
    await select(tester, [find.text('a.txt')]);
    store.gate = Completer<void>();
    store.failure = const FileSystemException('Read failed', '/temp/io');
    await tester.tap(find.byTooltip('Move').last);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    store.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('/temp/io'), findsOneWidget);
  });
}
