import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/home_page.dart';
import 'package:stroom/providers/theme_provider.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/directory_store.dart';

/// Exercises the ordinary-directory Files page on a phone-sized surface.
/// Every file is created below a fresh temporary root; no user library data
/// or system document picker is touched.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory sandbox;
  late Directory filesRoot;
  late PathProviderPlatform originalPathProvider;

  setUp(() async {
    binding.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();

    sandbox = await Directory.systemTemp.createTemp('stroom-mobile-files-');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _SandboxPathProvider(sandbox.path);
    filesRoot = Directory('${sandbox.path}/files');
    await filesRoot.create(recursive: true);
    await Directory('${filesRoot.path}/source/nested').create(recursive: true);
    await Directory('${filesRoot.path}/destination').create();
    await File('${filesRoot.path}/source/nested/copy.txt')
        .writeAsString('copy fixture');
    await File('${filesRoot.path}/source/nested/move.txt')
        .writeAsString('move fixture');
    await File('${filesRoot.path}/source/nested/rename.txt')
        .writeAsString('rename fixture');

    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open =
        (root) => DirectoryStore.native(root, documentsPath: sandbox.path);
  });

  tearDown(() async {
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
    PathProviderPlatform.instance = originalPathProvider;
    binding.platformDispatcher.clearLocaleTestValue();
    if (await sandbox.exists()) await sandbox.delete(recursive: true);
  });

  testWidgets('mobile Files page handles nested transfers and refreshes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [themeProvider.overrideWith((ref) => ThemeNotifier())],
        child: MaterialApp(
          locale: const Locale('zh', 'CN'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const HomePage(),
        ),
      ),
    );
    Future<void> waitFor(Finder expected, String label) async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (expected.evaluate().isNotEmpty) {
          await tester.pumpAndSettle();
          return;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      fail('Timed out waiting for $label');
    }

    Future<void> waitForFile(String path, bool exists, String label) async {
      final file = File(path);
      for (var attempt = 0; attempt < 100; attempt++) {
        final actual = await tester.runAsync(file.exists);
        if (actual == exists) return;
        await tester.pump(const Duration(milliseconds: 50));
      }
      fail('Timed out waiting for $label');
    }

    Future<void> waitForEnabledButton(Finder button, String label) async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump(const Duration(milliseconds: 50));
        final matches = button.evaluate();
        if (matches.isNotEmpty &&
            tester.widget<OutlinedButton>(button.first).onPressed != null) {
          return;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      fail('Timed out waiting for $label');
    }

    Future<void> waitForDialogCount(int count, String label) async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byType(Dialog).evaluate().length == count) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      final dialogTexts = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.data)
          .whereType<String>()
          .toList();
      fail(
        'Timed out waiting for $label; '
        'dialog count=${find.byType(Dialog).evaluate().length}; '
        'dialog text=$dialogTexts',
      );
    }

    Future<void> waitForEnabledCreateButton(String name) async {
      final button = find.widgetWithText(FilledButton, '创建').last;
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (button.evaluate().isNotEmpty &&
            tester.widget<FilledButton>(button).onPressed != null) {
          return;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      final field = tester.widget<TextField>(find.byType(TextField).last);
      fail(
        'Timed out waiting for the enabled $name folder button; '
        'field=${field.controller?.text}',
      );
    }

    await tester.pumpAndSettle();

    Finder tab(String label) => find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.role == SemanticsRole.tab &&
              widget.properties.label == label,
          description: 'home navigation tab "$label"',
        );

    final filesTab = tab('文件');
    expect(filesTab, findsOneWidget);
    await tester.tap(filesTab);
    await waitFor(find.text('source'), 'the source folder');
    expect(find.text('source'), findsOneWidget);
    expect(find.text('destination'), findsOneWidget);

    // Use the real top-level new menu and folder dialog on the compact layout.
    await tester.tap(find.byTooltip('新建'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建文件夹'));
    await tester.pumpAndSettle();
    final nameField = find.byType(TextField).last;
    await tester.enterText(nameField, 'created-in-app');
    await tester.tap(find.text('创建').last);
    await tester.pumpAndSettle();
    expect(
      await Directory('${filesRoot.path}/created-in-app').exists(),
      isTrue,
    );
    await tester.tap(find.text('根目录').first);
    await waitFor(find.text('source'), 'the Files root');
    expect(find.text('created-in-app'), findsOneWidget);

    // Navigate into a nested source folder and verify cancellation leaves
    // the ordinary source file untouched.
    await tester.tap(find.byKey(const ValueKey('unified-folder-row:source')));
    await waitFor(find.text('nested'), 'the nested source folder');
    await tester.tap(
      find.byKey(const ValueKey('unified-folder-row:source/nested')),
    );
    await waitFor(find.text('copy.txt'), 'the source files');
    await tester.longPress(find.text('copy.txt'));
    await waitFor(find.text('复制'), 'the copy context-menu action');
    await tester.tap(find.text('复制').last);
    await waitFor(find.byType(Dialog), 'the copy destination panel');
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    expect(
      await File('${filesRoot.path}/source/nested/copy.txt').readAsString(),
      'copy fixture',
    );
    expect(
      await File('${filesRoot.path}/destination/copy-target/copy.txt').exists(),
      isFalse,
    );

    // Copy into a nested directory created from the actual destination panel.
    await tester.tap(find.byTooltip('复制').last);
    await waitFor(find.byType(Dialog), 'the copy destination panel');
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byIcon(Icons.home_outlined),
      ),
    );
    await waitFor(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('destination'),
      ),
      'the nested destination folder',
    );
    await tester.tap(
      find
          .descendant(
            of: find.byType(Dialog),
            matching: find.text('destination'),
          )
          .last,
    );
    await waitForEnabledButton(
      find.widgetWithText(OutlinedButton, '创建文件夹'),
      'the destination folder listing',
    );
    await tester.tap(find.byIcon(Icons.create_new_folder_outlined));
    await waitForDialogCount(2, 'the new copy-folder dialog');
    await tester.enterText(find.byType(TextField).last, 'copy-target');
    await tester.pumpAndSettle();
    await waitForEnabledCreateButton('copy-target');
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog).last,
        matching: find.widgetWithText(FilledButton, '创建'),
      ),
    );
    await waitForDialogCount(
      1,
      'the copy destination panel after folder creation',
    );
    await waitFor(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('copy-target'),
      ),
      'the new copy destination',
    );
    await waitForEnabledButton(
      find.widgetWithText(OutlinedButton, '创建文件夹'),
      'the new copy destination listing',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(FilledButton, '复制'),
      ),
    );
    await waitForFile(
      '${filesRoot.path}/destination/copy-target/copy.txt',
      true,
      'the copied destination file',
    );
    expect(
      await File('${filesRoot.path}/source/nested/copy.txt').readAsString(),
      'copy fixture',
    );
    expect(
      await File('${filesRoot.path}/destination/copy-target/copy.txt')
          .readAsString(),
      'copy fixture',
    );
    await tester.tap(find.byTooltip('取消').last);
    await tester.pumpAndSettle();

    // Cancel a move once and confirm it does not remove the source.
    await tester.longPress(find.text('move.txt'));
    await waitFor(find.text('移动'), 'the move context-menu action');
    await tester.tap(find.text('移动').last);
    await waitFor(find.byType(Dialog), 'the move destination panel');
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    expect(
      await File('${filesRoot.path}/source/nested/move.txt').readAsString(),
      'move fixture',
    );

    // Move into a separate new nested destination and verify the source path
    // disappears only after confirmation.
    await tester.tap(find.byTooltip('移动').last);
    await waitFor(find.byType(Dialog), 'the move destination panel');
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byIcon(Icons.home_outlined),
      ),
    );
    await waitFor(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('destination'),
      ),
      'the nested destination folder',
    );
    await tester.tap(
      find
          .descendant(
            of: find.byType(Dialog),
            matching: find.text('destination'),
          )
          .last,
    );
    await waitForEnabledButton(
      find.widgetWithText(OutlinedButton, '创建文件夹'),
      'the destination folder listing',
    );
    await tester.tap(find.byIcon(Icons.create_new_folder_outlined));
    await waitForDialogCount(2, 'the new move-folder dialog');
    await tester.enterText(find.byType(TextField).last, 'move-target');
    await tester.pumpAndSettle();
    await waitForEnabledCreateButton('move-target');
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog).last,
        matching: find.widgetWithText(FilledButton, '创建'),
      ),
    );
    await waitForDialogCount(
      1,
      'the move destination panel after folder creation',
    );
    await waitFor(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('move-target'),
      ),
      'the new move destination',
    );
    await waitForEnabledButton(
      find.widgetWithText(OutlinedButton, '创建文件夹'),
      'the new move destination listing',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(FilledButton, '移动'),
      ),
    );
    await waitForFile(
      '${filesRoot.path}/destination/move-target/move.txt',
      true,
      'the moved destination file',
    );
    await waitForFile(
      '${filesRoot.path}/source/nested/move.txt',
      false,
      'the removed move source',
    );
    expect(
      await File('${filesRoot.path}/destination/move-target/move.txt')
          .readAsString(),
      'move fixture',
    );

    // Rename and Undo are both exercised against the real on-disk file.
    await waitFor(find.text('rename.txt'), 'the rename fixture');
    final renameRow = find
        .ancestor(of: find.text('rename.txt'), matching: find.byType(ListTile))
        .first;
    await tester.tap(
      find.descendant(of: renameRow, matching: find.byIcon(Icons.more_vert)),
    );
    await waitFor(find.text('重命名'), 'the rename context-menu action');
    await tester.tap(find.text('重命名').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'renamed.txt');
    await tester.tap(find.text('重命名').last);
    await waitForFile(
      '${filesRoot.path}/source/nested/renamed.txt',
      true,
      'the renamed file',
    );
    await waitForFile(
      '${filesRoot.path}/source/nested/rename.txt',
      false,
      'the previous name to disappear',
    );
    await waitFor(find.byIcon(Icons.undo), 'the rename undo control');
    await tester.tap(find.byIcon(Icons.undo));
    await waitForFile(
      '${filesRoot.path}/source/nested/rename.txt',
      true,
      'the restored original name',
    );
    await waitForFile(
      '${filesRoot.path}/source/nested/renamed.txt',
      false,
      'the undone name to disappear',
    );
    expect(
      await File('${filesRoot.path}/source/nested/rename.txt').readAsString(),
      'rename fixture',
    );

    // Background the app, change an ordinary file from outside the app, and
    // resume. The resumed screen should reconcile without a refresh button.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await File('${filesRoot.path}/source/nested/background-added.txt')
        .writeAsString('ok');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 350));
    await waitFor(
      find.text('background-added.txt'),
      'the resumed background change',
    );
    expect(find.text('background-added.txt'), findsOneWidget);

    // Rotation keeps the actual Files screen and its top destination panel
    // usable on a narrow landscape phone, then returns to portrait.
    tester.view.physicalSize = const Size(2532, 1170);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, '文件'), findsOneWidget);
    tester.view.physicalSize = const Size(1170, 2532);
    await tester.pumpAndSettle();

    // Re-entering the tab must still show the current ordinary directory.
    await tester.tap(tab('主页'));
    await tester.pumpAndSettle();
    await tester.tap(tab('文件'));
    await tester.pumpAndSettle();
    expect(find.text('background-added.txt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _SandboxPathProvider extends PathProviderPlatform {
  _SandboxPathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}
