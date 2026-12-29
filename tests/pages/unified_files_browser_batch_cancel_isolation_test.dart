import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('single selected item batch rename can be canceled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('browser_batch_cancel_'),
    ))!;
    addTearDown(() => directory.delete(recursive: true));
    await tester.runAsync(() async {
      await Directory('${directory.path}/files').create();
      await File('${directory.path}/files/alpha.txt').writeAsBytes([1, 2, 3]);
    });
    final store = DirectoryStore.native('files', documentsPath: directory.path);
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open = (_) => store;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const UnifiedFilesBrowserPage(),
        ),
      ),
    );
    for (var i = 0; i < 100 && find.text('alpha.txt').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.text('alpha.txt'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('alpha.txt'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 100));
    final renameButton = find.byKey(const Key('unified-selection-rename'));
    expect(renameButton, findsOneWidget);
    expect(tester.widget<IconButton>(renameButton).onPressed, isNotNull);
    await tester.tap(find.byTooltip('Rename').last);
    for (
      var i = 0;
      i < 100 &&
          find.byKey(const Key('batch_rename_dialog')).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.byKey(const Key('batch_rename_dialog')), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const Key('batch_rename_cancel_btn')),
    );
    await tester.tap(find.byKey(const Key('batch_rename_cancel_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('batch_rename_dialog')), findsNothing);
    expect(find.text('alpha.txt'), findsOneWidget);
    expect(
      await tester.runAsync(
        () => File('${directory.path}/files/alpha.txt').readAsBytes(),
      ),
      [1, 2, 3],
    );
    expect(find.byKey(const Key('unified-selection-rename')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
