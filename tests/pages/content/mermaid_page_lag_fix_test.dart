import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/mermaid_chart_page.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

Widget _buildTestApp({String? initialCode, bool initialShowPreview = false}) {
  return ProviderScope(
    child: MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      home: MermaidChartPage(
        initialCode: initialCode ?? 'graph TD\n  A-->B',
        initialShowPreview: initialShowPreview,
      ),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    TextManifest.invalidateCache();
  });

  group('MermaidChartPage - lag fix: native preview', () {
    testWidgets('page renders without WebView initially for smooth transition',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(initialShowPreview: false));
      await tester.pump();

      expect(find.byType(TextField), findsOneWidget);
      expect(find.byIcon(Icons.code), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('split mode shows MermaidRenderWidget without platform crash',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(initialShowPreview: true));

      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(MermaidRenderWidget), findsOneWidget);
      expect(tester.takeException(), isNull);

      expect(find.byType(MermaidDiagram), findsOneWidget);
    });

    testWidgets('switching from edit to split mode shows MermaidRenderWidget',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(initialShowPreview: false));
      await tester.pump();

      expect(find.byIcon(Icons.code), findsOneWidget);
      expect(find.byType(MermaidRenderWidget), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('切换视图模式'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('编辑+预览'), findsOneWidget);
      await tester.tap(find.text('编辑+预览'));
      await tester.pump();

      expect(find.byType(MermaidRenderWidget), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mode switching does not freeze', (tester) async {
      await tester.pumpWidget(_buildTestApp(initialShowPreview: false));
      await tester.pump();

      for (int i = 0; i < 3; i++) {
        final toggleButton = find.byTooltip('切换视图模式');
        if (toggleButton.evaluate().isNotEmpty) {
          await tester.tap(toggleButton, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tapAt(const Offset(10, 10));
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('MermaidChartPage - error handling', () {
    testWidgets('save with empty content shows error', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      final textField = find.byType(TextField).first;
      await tester.enterText(textField, '');
      await tester.pump();

      await tester.tap(find.byIcon(Icons.save));
      await tester.pump();

      expect(find.text('图表内容为空，无法保存'), findsOneWidget);
    });
  });

  group('MermaidChartPage - code editor stability', () {
    testWidgets('editing code does not cause widget tree rebuild loop',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(initialShowPreview: false));
      await tester.pump();

      final textField = find.byType(TextField).first;
      await tester.enterText(textField, 'graph TD\n  A-->B');
      await tester.pump();

      final controller = tester.widget<TextField>(textField).controller;
      expect(controller?.text, contains('graph TD'));

      expect(tester.takeException(), isNull);
    });
  });
}
