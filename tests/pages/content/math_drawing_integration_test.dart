import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/home_page.dart';
import 'package:stroom/pages/stroom_math_page.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:visual_math/visual_math.dart';

void main() {
  testWidgets(
    'Home Math embeds an editable 2D/3D workspace and releases it on back',
    (tester) async {
      // Fuchsia exercises the package's supported source-editor fallback, so
      // this test can verify entered text without a native WebView runtime.
      debugDefaultTargetPlatformOverride = TargetPlatform.fuchsia;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final originalPhysicalSize = tester.view.physicalSize;
      final originalDevicePixelRatio = tester.view.devicePixelRatio;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.physicalSize = originalPhysicalSize;
        tester.view.devicePixelRatio = originalDevicePixelRatio;
      });

      try {
        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              locale: Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: HomePage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mathModule = find.text('函数绘图');
        await tester.ensureVisible(mathModule);
        await tester.tap(mathModule);
        await tester.pumpAndSettle();

        expect(find.byType(StroomMathPage), findsOneWidget);
        expect(find.widgetWithText(AppBar, '函数绘图'), findsOneWidget);
        expect(find.byType(MathDrawingPage), findsOneWidget);
        final workspace = tester.widget<MathDrawingPage>(
          find.byType(MathDrawingPage),
        );
        expect(workspace.options.showScaffold, isFalse);
        expect(workspace.options.persistence.enabled, isFalse);
        expect(workspace.options.presentation.reserveFormulaRow, isTrue);
        expect(workspace.initialMathematicalMode, isNull);
        expect(
          workspace.options.presentation.labels.fallbackToEnglish,
          isFalse,
        );
        final controller = workspace.controller!;
        expect(controller.activeView, ViewMode.mode2D);

        // The package's source editor fallback lets this integration test cover
        // actual formula entry without depending on a platform MathLive WebView.
        await tester.enterText(find.byType(TextField).first, 'x^2');
        await tester.pumpAndSettle();
        expect(controller.formulas.single.rawExpression, 'x^2');

        await tester.tap(find.byTooltip('添加'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, 'sin(x)');
        await tester.pumpAndSettle();
        expect(controller.formulas.map((formula) => formula.rawExpression), [
          'x^2',
          'sin(x)',
        ]);

        tester.view.physicalSize = const Size(844, 390);
        await tester.pumpAndSettle();
        expect(controller.formulas.map((formula) => formula.rawExpression), [
          'x^2',
          'sin(x)',
        ]);
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();

        await tester.tap(find.text('3D'));
        await tester.pumpAndSettle();
        expect(controller.activeView, ViewMode.mode3D);
        expect(controller.formulas.map((formula) => formula.rawExpression), [
          'x^2',
          'sin(x)',
        ]);
        await tester.tap(find.text('2D'));
        await tester.pumpAndSettle();
        expect(controller.activeView, ViewMode.mode2D);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(controller.snapshot, isNull);
        expect(mathModule, findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const StroomMathPage(),
          ),
        );
        await tester.pumpAndSettle();
        final englishWorkspace = tester.widget<MathDrawingPage>(
          find.byType(MathDrawingPage),
        );
        expect(
          englishWorkspace.options.presentation.labels.fallbackToEnglish,
          isTrue,
        );
        expect(
          englishWorkspace.options.presentation.labels.formulaLabel,
          'Formula {index}',
        );
        expect(
          englishWorkspace.options.presentation.labels.resolve('重试公式编辑器'),
          'Retry formula editor',
        );
        final englishError =
            englishWorkspace.options.presentation.errorBuilder!(
          tester.element(find.byType(MathDrawingPage)),
          '公式编辑器加载失败，可切换到源码继续编辑。',
        ) as Tooltip;
        expect(
          englishError.message,
          'Math editor failed to load. Switch to source mode to continue.',
        );
        expect(
          (englishError.child as ConstrainedText).data,
          'Math editor failed to load.',
        );
        final chineseError = workspace.options.presentation.errorBuilder!(
          tester.element(find.byType(MathDrawingPage)),
          '公式编辑器加载失败，可切换到源码继续编辑。',
        ) as Tooltip;
        expect(
          chineseError.message,
          '公式编辑器加载失败，可切换到源码继续编辑。',
        );
        expect(
          (chineseError.child as ConstrainedText).data,
          '公式编辑器加载失败。',
        );

        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MathDrawingPage(
                          initialShowWebView: false,
                          options: MathWorkspaceOptions(
                            persistence: MathWorkspacePersistence(
                              enabled: false,
                            ),
                          ),
                        ),
                      ),
                    ),
                    child: const Text('Open Math'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open Math'));
        await tester.pumpAndSettle();
        final mathFormulaField = find.byType(MathFormulaField).first;
        await tester.ensureVisible(mathFormulaField);
        await tester.tap(mathFormulaField);
        await tester.pumpAndSettle();
        expect(find.byType(MathKeyboard), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(MathDrawingPage), findsOneWidget);
        expect(find.byType(MathKeyboard), findsNothing);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Open Math'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
