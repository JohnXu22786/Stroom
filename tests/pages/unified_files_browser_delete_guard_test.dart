import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/unified_files_browser_page.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';

class _DeleteGuardStore extends DirectoryStore {
  _DeleteGuardStore(String documentsPath, this.initialStat)
      : super.native('files', documentsPath: documentsPath);

  final FileStat initialStat;

  @override
  Future<DirectorySnapshot> scanSnapshot() async => (
        files: {
          'copy-me.txt': (
            size: initialStat.size,
            modified: initialStat.modified,
          ),
        },
        folders: const <String>{},
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('delete confirmation rejects a changed file snapshot', (
    tester,
  ) async {
    final base = await tester.runAsync(
      () => Directory.systemTemp.createTemp('stroom-unified-delete-stale-'),
    );
    expect(base, isNotNull);
    addTearDown(() async => base?.delete(recursive: true));
    final rootPath = '${base!.path}/files';
    await tester.runAsync(() async {
      final root = Directory(rootPath);
      await root.create(recursive: true);
      await File('$rootPath/copy-me.txt').writeAsString('original');
    });
    final initialStat = await tester.runAsync(
      () => File('$rootPath/copy-me.txt').stat(),
    );
    final store = _DeleteGuardStore(base.path, initialStat!);
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open = (_) => store;
    addTearDown(() {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const UnifiedFilesBrowserPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('copy-me.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete').last);

    for (var index = 0; index < 3000; index++) {
      if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
    }
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.runAsync(
      () => File('$rootPath/copy-me.txt').writeAsString('replacement content'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    for (var index = 0; index < 3000; index++) {
      if (find
          .textContaining('Unable to access 1 selected file')
          .evaluate()
          .isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
    }
    expect(find.textContaining('Unable to access 1 selected file'),
        findsOneWidget);
    expect(
      await tester.runAsync(() => File('$rootPath/copy-me.txt').readAsString()),
      'replacement content',
    );
  });
}
