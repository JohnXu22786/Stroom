import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/unified_files_browser_page.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
  });
  tearDown(() {
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
  });

  testWidgets(
    'batch rename can be undone and stale undo preserves external edits',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final temp = await tester.runAsync(
        () => Directory.systemTemp.createTemp('browser_batch_rename'),
      );
      final nativeTemp = temp!;
      addTearDown(() => nativeTemp.delete(recursive: true));
      final store = DirectoryStore.native(
        'files',
        documentsPath: nativeTemp.path,
      );
      DirectoryMode.open = (_) => store;
      await tester.runAsync(() async {
        await Directory('${nativeTemp.path}/files').create();
        await File('${nativeTemp.path}/files/alpha.txt')
            .writeAsBytes([1, 2, 3]);
        await File('${nativeTemp.path}/files/beta.txt').writeAsBytes([4, 5, 6]);
      });
      DirectoryMode.enabled = true;
      DirectoryMode.unified = true;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('en', 'US'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const UnifiedFilesBrowserPage(),
          ),
        ),
      );
      Future<void> waitForUi(bool Function() ready, String description) async {
        for (var i = 0; i < 200; i++) {
          if (ready()) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        fail('Timed out waiting for $description');
      }

      Future<void> waitForFiles(List<String> names, String description) async {
        for (var i = 0; i < 200; i++) {
          final exists = await tester.runAsync(
            () async => Future.wait(
              names.map(
                (name) => File('${nativeTemp.path}/files/$name').exists(),
              ),
            ).then((results) => results.every((value) => value)),
          );
          if (exists == true) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        fail('Timed out waiting for $description');
      }

      await waitForUi(
        () => find.text('alpha.txt').evaluate().isNotEmpty,
        'the initial file listing',
      );
      expect(find.text('alpha.txt'), findsWidgets);

      Future<void> selectBatch() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.tap(find.text('alpha.txt').first);
        await tester.tap(find.text('beta.txt').first);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byKey(const Key('unified-selection-rename')));
        await waitForUi(
          () => find
              .byKey(const Key('batch_rename_dialog'))
              .evaluate()
              .isNotEmpty,
          'the batch rename dialog',
        );
        expect(find.byKey(const Key('batch_rename_dialog')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('batch_num_switch')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('batch_num_switch')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Switch>(find.byKey(const Key('batch_num_switch')))
              .value,
          isTrue,
        );
        final previewTab = find.byKey(const Key('batch_preview_tab'));
        if (previewTab.evaluate().isNotEmpty) {
          await tester.tap(previewTab);
          await tester.pumpAndSettle();
        }
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('batch_rename_apply_btn')),
              )
              .onPressed,
          isNotNull,
        );
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('batch_rename_apply_btn')));
          await tester.pump(const Duration(milliseconds: 300));
        });
      }

      Future<void> waitForBatchNames() async {
        await waitForUi(
          () => find.byKey(const Key('batch_run_close')).evaluate().isNotEmpty,
          'batch rename completion',
        );
        await waitForFiles([
          '1_alpha.txt',
          '2_beta.txt',
        ], 'the numbered batch rename targets');
      }

      await selectBatch();
      await waitForBatchNames();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('batch_run_close')), findsOneWidget);
      tester
          .widget<FilledButton>(find.byKey(const Key('batch_run_close')))
          .onPressed!
          .call();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('batch_run_dialog')), findsNothing);
      final browserUndo = find.ancestor(
        of: find.byIcon(Icons.undo),
        matching: find.byType(IconButton),
      );
      await waitForUi(
        () =>
            browserUndo.evaluate().isNotEmpty &&
            tester.widget<IconButton>(browserUndo).onPressed != null,
        'the browser undo control',
      );
      expect(browserUndo, findsOneWidget);
      expect(tester.widget<IconButton>(browserUndo).onPressed, isNotNull);
      await tester.tap(browserUndo);
      await waitForUi(
        () => find.byKey(const Key('batch_run_undo')).evaluate().isNotEmpty,
        'the undo action in the results dialog',
      );
      expect(find.byKey(const Key('batch_run_undo')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('batch_run_undo')));
      tester
          .widget<TextButton>(find.byKey(const Key('batch_run_undo')))
          .onPressed!
          .call();
      await tester.pump();
      await tester.pump();
      await waitForUi(
        () => find.byKey(const Key('batch_run_undoing')).evaluate().isNotEmpty,
        'undo progress to start',
      );
      await waitForFiles(['alpha.txt', 'beta.txt'], 'the restored filenames');
      for (var i = 0; i < 100; i++) {
        if (find.byKey(const Key('batch_run_close')).evaluate().isNotEmpty &&
            find.byKey(const Key('batch_run_undoing')).evaluate().isEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      for (var closeIndex = 0; closeIndex < 3; closeIndex++) {
        final closeButtons = find.byKey(const Key('batch_run_close'));
        if (closeButtons.evaluate().isEmpty) {
          break;
        }
        tester.widget<FilledButton>(closeButtons.first).onPressed!.call();
        await tester.pump(const Duration(milliseconds: 300));
      }
      for (var i = 0; i < 100; i++) {
        if (find
            .byKey(const Key('unified-selection-rename'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 300));
      final alpha = await tester.runAsync(
        () => File('${nativeTemp.path}/files/alpha.txt').readAsBytes(),
      );
      final beta = await tester.runAsync(
        () => File('${nativeTemp.path}/files/beta.txt').readAsBytes(),
      );
      expect(alpha, [1, 2, 3]);
      expect(beta, [4, 5, 6]);
      for (var i = 0;
          i < 100 && find.text('alpha.txt').evaluate().isEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.text('alpha.txt'), findsWidgets);
      expect(find.byKey(const Key('unified-selection-rename')), findsOneWidget);

      await selectBatch();
      await waitForBatchNames();
      await tester.pump(const Duration(milliseconds: 300));
      tester
          .widget<FilledButton>(find.byKey(const Key('batch_run_close')))
          .onPressed!
          .call();
      await tester.pumpAndSettle();
      for (var i = 0; i < 100; i++) {
        if (find.byIcon(Icons.undo).evaluate().isNotEmpty &&
            tester
                    .widget<IconButton>(
                      find.ancestor(
                        of: find.byIcon(Icons.undo),
                        matching: find.byType(IconButton),
                      ),
                    )
                    .onPressed !=
                null) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.runAsync(
        () => File('${nativeTemp.path}/files/1_alpha.txt')
            .writeAsBytes([9, 8, 7, 6, 5], flush: true),
      );
      expect(find.byIcon(Icons.undo), findsOneWidget);
      final staleUndoButton = find.ancestor(
        of: find.byIcon(Icons.undo),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(staleUndoButton).onPressed, isNotNull);
      tester.widget<IconButton>(staleUndoButton).onPressed!.call();
      await waitForUi(
        () => find.byType(SnackBar).evaluate().isNotEmpty,
        'stale undo feedback',
      );
      expect(find.byType(SnackBar), findsOneWidget);
      final external = await tester.runAsync(
        () => File('${nativeTemp.path}/files/1_alpha.txt').readAsBytes(),
      );
      expect(external, [9, 8, 7, 6, 5]);
      expect(
        await tester.runAsync(
          () => File('${nativeTemp.path}/files/1_alpha.txt').exists(),
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
