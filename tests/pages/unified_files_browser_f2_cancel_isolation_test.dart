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

  testWidgets(
    'F2 format selection can be canceled without changing file or preview',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('browser_f2_cancel_'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      await tester.runAsync(() async {
        await Directory('${directory.path}/files').create();
        await File('${directory.path}/files/notes.txt')
            .writeAsBytes(utf8.encode('preview remains on original file'));
      });
      final store = DirectoryStore.native(
        'files',
        documentsPath: directory.path,
      );
      DirectoryMode.enabled = true;
      DirectoryMode.unified = true;
      DirectoryMode.open = (_) => store;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const UnifiedFilesBrowserPage(initialSelection: 'notes.txt'),
          ),
        ),
      );
      for (
        var i = 0;
        i < 100 && find.text('notes.txt').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.tap(find.text('notes.txt').first);
      for (
        var i = 0;
        i < 100 &&
            find.text('preview remains on original file').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.text('preview remains on original file'), findsOneWidget);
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
      await tester.tap(find.byKey(const Key('fm_rename_file_format_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('md').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm_rename_cancel_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fm_rename_file_dialog')), findsNothing);
      expect(find.text('notes.txt'), findsWidgets);
      expect(find.text('preview remains on original file'), findsOneWidget);
      expect(
        tester
            .widget<ListTile>(
              find.ancestor(
                of: find.text('notes.txt').first,
                matching: find.byType(ListTile),
              ),
            )
            .selected,
        isTrue,
      );
      expect(
        await tester.runAsync(
          () => File('${directory.path}/files/notes.txt').readAsBytes(),
        ),
        utf8.encode('preview remains on original file'),
      );
      expect(
        await tester.runAsync(
          () => File('${directory.path}/files/notes.md').exists(),
        ),
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
