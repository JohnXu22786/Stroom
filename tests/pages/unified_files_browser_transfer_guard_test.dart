import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/unified_files_browser_page.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';

class _GuardStore extends DirectoryStore {
  _GuardStore(String path) : super.native('files', documentsPath: path);

  Completer<void>? gate;
  Object? failure;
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
      {bool dark = false, bool nested = false}) async {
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
      if (nested) {
        await File('$root/Parent/Child/note.txt').writeAsString('nested');
        await Directory('$root/ParentTwo').create();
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

  Future<void> drag(WidgetTester tester, String path) async {
    final handle = find
        .byWidgetPredicate((w) => w is Draggable<String> && w.data == path)
        .first;
    final gesture = await tester.startGesture(tester.getCenter(handle),
        kind: PointerDeviceKind.mouse);
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(tree('Dest')));
    await tester.pump();
    await gesture.up();
    await tester.pump();
  }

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
    int? scansAtCommit;
    DirectoryMode.prepareChange = (_, from, to) async {
      scansAtCommit ??= store.scans;
    };
    await command(tester, LogicalKeyboardKey.keyV);
    await until(tester, () => scansAtCommit != null);
    expect(scansAtCommit, before);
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
