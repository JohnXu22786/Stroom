import '../support/directory_fixtures.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/files_page.dart';
import 'package:stroom/pages/files_page_shared.dart';
import 'package:stroom/pages/unified_files_browser_page.dart';
import 'package:stroom/services/manifest_database.dart';

Widget _buildTestApp() {
  return const ProviderScope(
    child: MaterialApp(
      locale: Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      home: FilesPage(isEmbeddedInHome: true),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    ),
  );
}

void main() {
  useTestDirectories(widgets: true);
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });

  group('FilesPage tab navigation - widget tests', () {
    testWidgets('opens the unified browser while legacy tabs stay available', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('统一文件浏览器'));
      await tester.pumpAndSettle();
      expect(find.byType(UnifiedFilesBrowserPage), findsOneWidget);
      expect(find.text('文件'), findsOneWidget);
      await tester.tap(find.byKey(const Key('unified-browser-back')));
      await tester.pumpAndSettle();
      expect(find.byType(FilesPage), findsOneWidget);
    });

    testWidgets('Tab stays in the unified browser until it closes', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('统一文件浏览器'));
      await tester.pumpAndSettle();
      T? focusedAncestor<T extends Widget>() => FocusManager
          .instance
          .primaryFocus
          ?.context
          ?.findAncestorWidgetOfExactType<T>();
      for (var index = 0; index < 15; index++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(focusedAncestor<UnifiedFilesBrowserPage>(), isNotNull);
      }
      await tester.tap(find.byKey(const Key('unified-browser-back')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(focusedAncestor<FilesPage>(), isNotNull);
    });

    testWidgets('opening unified browser clears legacy text focus', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: Stack(
                children: [
                  FilesPage(isEmbeddedInHome: true),
                  Positioned(
                    left: 16,
                    bottom: 16,
                    width: 240,
                    child: TextField(
                      key: Key('focus-test-field'),
                      focusNode: focusNode,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final textField = find.byKey(const Key('focus-test-field'));
      expect(textField, findsOneWidget);
      await tester.tap(textField);
      await tester.showKeyboard(textField);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.byTooltip('统一文件浏览器'));
      await tester.pumpAndSettle();
      expect(find.byType(UnifiedFilesBrowserPage), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(focusNode.hasFocus, isFalse);
    });

    testWidgets('standalone files route allows system Back at browser root', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(body: Center(child: Text('Home base'))),
            routes: {'/files': (_) => const FilesPage()},
          ),
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Home base'))).pushNamed('/files');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('统一文件浏览器'));
      await tester.pumpAndSettle();
      expect(find.byType(UnifiedFilesBrowserPage), findsOneWidget);
      await tester.tap(find.byKey(const Key('unified-browser-back')));
      await tester.pumpAndSettle();
      expect(find.byType(UnifiedFilesBrowserPage), findsNothing);
      expect(find.widgetWithText(Tab, '文本'), findsOneWidget);
      await tester.tap(find.byTooltip('统一文件浏览器'));
      await tester.pumpAndSettle();
      expect(find.byType(UnifiedFilesBrowserPage), findsOneWidget);
      final didPop = await Navigator.of(tester.element(find.byType(FilesPage)))
          .maybePop();
      expect(didPop, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Home base'), findsOneWidget);
      expect(find.byType(FilesPage), findsNothing);
    });

    testWidgets(
      'Files reset while unified browser is open stays at root on close',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(TabBar)),
        );
        container.read(filesPageCurrentFolderProvider.notifier).state =
            'legacy/deep';
        await tester.pump();
        await tester.tap(find.byTooltip('统一文件浏览器'));
        await tester.pump();
        container.read(fileTabFolderResetSignalProvider(0).notifier).state++;
        await tester.pump();
        await tester.tap(find.byKey(const Key('unified-browser-back')));
        await tester.pumpAndSettle();
        expect(container.read(filesPageCurrentFolderProvider), isEmpty);
      },
    );

    testWidgets('localizes tab labels and reorder controls in English', (
      tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            locale: Locale('en', 'US'),
            supportedLocales: AppLocalizations.supportedLocales,
            home: FilesPage(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(Tab, 'Text'), findsOneWidget);
      expect(find.widgetWithText(Tab, 'Audio'), findsOneWidget);
      expect(find.widgetWithText(Tab, 'Images'), findsOneWidget);
      expect(find.widgetWithText(Tab, 'Videos'), findsOneWidget);

      await tester.longPress(find.byKey(const Key('files_tab_bar_gesture')));
      await tester.pumpAndSettle();
      expect(find.text('Reorder Tabs'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('localizes reorder controls in Simplified Chinese', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.longPress(find.byKey(const Key('files_tab_bar_gesture')));
      await tester.pumpAndSettle();
      expect(find.text('排序标签'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('确定'), findsOneWidget);
    });

    testWidgets('double-tap on same tab increments reset signal', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Get reset signal value before double-tap
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TabBar)),
      );
      final initialReset = container.read(fileTabFolderResetSignalProvider(0));

      // Find the text tab in the TabBar
      final textTab = find.widgetWithText(Tab, '文本');
      expect(textTab, findsOneWidget);

      // First tap on text tab to set _lastTappedLogicalTabIndex to 0
      await tester.tap(textTab);
      await tester.pumpAndSettle();

      // Reset signal should still be unchanged (first tap on the
      // currently-shown tab should NOT reset - it just records the index)
      expect(
        container.read(fileTabFolderResetSignalProvider(0)),
        equals(initialReset),
        reason: 'First tap should NOT reset the tab',
      );

      // Second tap on same text tab should trigger reset
      await tester.tap(textTab);
      await tester.pumpAndSettle();

      // Reset signal should now be incremented
      expect(
        container.read(fileTabFolderResetSignalProvider(0)),
        equals(initialReset + 1),
        reason: 'Second tap SHOULD increment reset signal',
      );
    });

    testWidgets('slow repeat tap on same tab does not reset folder', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(TabBar)),
      );
      final initialReset = container.read(fileTabFolderResetSignalProvider(0));
      final textTab = find.widgetWithText(Tab, '文本');

      await tester.tap(textTab);
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.tap(textTab);
      await tester.pumpAndSettle();

      expect(
        container.read(fileTabFolderResetSignalProvider(0)),
        initialReset,
        reason: 'A later ordinary tap should not reset the folder',
      );
    });

    testWidgets('switching tabs and back does NOT trigger reset signal', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // First tap on text tab to set _lastTappedLogicalTabIndex to 0
      final textTab = find.widgetWithText(Tab, '文本');
      await tester.tap(textTab);
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(TabBar)),
      );

      // Get reset signal values before switching
      final textResetBefore = container.read(
        fileTabFolderResetSignalProvider(0),
      );
      final audioResetBefore = container.read(
        fileTabFolderResetSignalProvider(1),
      );

      // Switch to audio tab
      final audioTab = find.widgetWithText(Tab, '音频');
      await tester.tap(audioTab);
      await tester.pumpAndSettle();

      // Switch back to text tab
      await tester.tap(textTab);
      await tester.pumpAndSettle();

      // Text tab reset signal should NOT have changed
      expect(
        container.read(fileTabFolderResetSignalProvider(0)),
        equals(textResetBefore),
        reason:
            'Switching to audio tab and back should NOT trigger text tab reset',
      );

      // Audio tab reset signal should also NOT have changed
      expect(
        container.read(fileTabFolderResetSignalProvider(1)),
        equals(audioResetBefore),
        reason: 'Audio tab reset signal should not have changed',
      );
    });

    testWidgets(
      'reorder keeps the viewed tab and does not spuriously reset on first tap',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(TabBar)),
        );

        // 先切到音频标签（逻辑标签 1）
        await tester.tap(find.widgetWithText(Tab, '音频'));
        await tester.pumpAndSettle();

        // 长按标签栏打开排序对话框
        // （该对话框此前会因 ReorderableListView 的 shrinkWrap 视口
        // 在 AlertDialog intrinsic 测量下崩溃 —— 必须能正常渲染）
        await tester.longPress(find.byKey(const Key('files_tab_bar_gesture')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('files_reorder_dialog')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '排序对话框必须能正常渲染');

        // 通过排序回调模拟把「文本」拖到「音频」之后。
        // onReorderItem 的 newIndex 已是移除后的索引：
        // 真实拖拽中框架会传 (0, 1)。
        final listView = tester.widget<ReorderableListView>(
          find.byType(ReorderableListView),
        );
        listView.onReorderItem?.call(0, 1);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('files_reorder_confirm_btn')));
        await tester.pumpAndSettle();

        // 顺序变为 音频/文本/图片/视频，且当前查看的标签（音频）保持不变
        expect(container.read(fileTabOrderProvider), [1, 0, 2, 3]);

        // 排序后第一次点按当前标签不得触发「双击重置」误判
        final resetBefore = container.read(fileTabFolderResetSignalProvider(1));
        await tester.tap(find.widgetWithText(Tab, '音频'));
        await tester.pumpAndSettle();
        expect(
          container.read(fileTabFolderResetSignalProvider(1)),
          resetBefore,
          reason: '排序后的第一次点按不应触发重置信号',
        );

        // 连续第二次点按才触发重置
        await tester.tap(find.widgetWithText(Tab, '音频'));
        await tester.pumpAndSettle();
        expect(
          container.read(fileTabFolderResetSignalProvider(1)),
          resetBefore + 1,
        );
      },
    );
  });
}
