import 'dart:convert';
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

  Future<Directory> createFiles(WidgetTester tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('browser_rename_isolated_'),
    ))!;
    final store = DirectoryStore.native('files', documentsPath: directory.path);
    await tester.runAsync(() async {
      await Directory('${directory.path}/files').create();
      await File('${directory.path}/files/notes.txt')
          .writeAsBytes(utf8.encode('preview follows renamed file'));
    });
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open = (_) => store;
    return directory;
  }

  Future<void> pumpBrowser(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const UnifiedFilesBrowserPage(initialSelection: 'notes.txt'),
        ),
      ),
    );
    for (var i = 0; i < 100 && find.text('notes.txt').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({'unifiedFiles.preview': true});
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
  });

  tearDown(() {
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
  });

  testWidgets('F2 opens rename and follows the committed file', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = await createFiles(tester);
    addTearDown(() => directory.delete(recursive: true));
    await pumpBrowser(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('notes.txt').first);
    for (
      var i = 0;
      i < 100 && find.text('preview follows renamed file').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.text('preview follows renamed file'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    for (
      var i = 0;
      i < 100 &&
          find.byKey(const Key('fm_rename_file_dialog')).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.byKey(const Key('fm_rename_file_dialog')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('fm_rename_file_input')),
      'renamed',
    );
    await tester.tap(find.byKey(const Key('fm_rename_file_format_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('md').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fm_rename_confirm_btn')));
    await tester.pump();

    final renamedPath = '${directory.path}/files/renamed.md';
    var renamedExists = false;
    for (var i = 0; i < 100 && !renamedExists; i++) {
      renamedExists =
          await tester.runAsync(() => File(renamedPath).exists()) ?? false;
      if (!renamedExists) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
    }
    expect(renamedExists, isTrue);
    for (
      var i = 0;
      i < 100 && find.text('renamed.md').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.text('renamed.md'), findsWidgets);
    expect(
      tester
          .widget<ListTile>(
            find.ancestor(
              of: find.text('renamed.md').first,
              matching: find.byType(ListTile),
            ),
          )
          .selected,
      isTrue,
    );
    for (
      var i = 0;
      i < 100 && find.text('preview follows renamed file').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.text('preview follows renamed file'), findsOneWidget);
    expect(
      await tester.runAsync(
        () => File('${directory.path}/files/renamed.md').readAsBytes(),
      ),
      utf8.encode('preview follows renamed file'),
    );
    expect(tester.takeException(), isNull);
  });
}
