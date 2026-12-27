import 'dart:ui' show Tristate;
import 'package:flutter/material.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/mermaid_chart_page.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

Widget app(
        {String? code,
        bool dark = false,
        Locale locale = const Locale('en')}) =>
    MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: MermaidChartPage(initialCode: code));
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('matching participant names remain distinguishable in messages',
      (t) async {
    const code =
        'sequenceDiagram\nparticipant A as User\nparticipant B as User\nA->>B: Hi';
    await t.pumpWidget(app(code: code));
    await t.pumpAndSettle();
    await t.tap(find.text('User (A) · User (B) · Hi'));
    await t.pumpAndSettle();
    for (final id in ['A', 'B']) {
      expect(find.text('User ($id)'), findsNWidgets(2));
    }
  });
  testWidgets(
      'compact split warns when a keyboard obscures the full error banner',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(800, 360);
    addTearDown(t.view.reset);
    const code = 'graph TD\n A --> B';
    await t.pumpWidget(app(code: code));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit + Preview'));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 200);
    await t.enterText(find.byType(TextField), 'graph TD\n A --> [');
    await t.pump(const Duration(seconds: 1));
    expect(t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source, code);
    expect(find.byTooltip(RegExp('Last valid preview')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('automatic milestone conflicts identify the task ID in the sheet',
      (t) async {
    const code = 'gantt\n Build :task0, 2026-01-28, 6d';
    await t.pumpWidget(app(code: code));
    await t.pumpAndSettle();
    await t.tap(find.text('Milestone'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.textContaining('Rename this task ID in code first · task0'),
        findsOneWidget);
    expect(t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source, code);
  });

  testWidgets(
      'Gantt validation reveals the invalid date and protects referenced IDs',
      (t) async {
    const code = 'gantt\n Build :a, 2026-01-28, 6d\n Test :b, after a, 3d';
    await t.pumpWidget(app(code: code));
    await t.pumpAndSettle();
    await t.tap(find.text('Build · a · 2026-01-28 · 6'));
    await t.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(t.widget<TextField>(fields.at(1)).readOnly, isTrue);
    await t.enterText(fields.first, 'Changed');
    await t.enterText(fields.at(2), '2026-02-30');
    t.view.viewInsets = FakeViewPadding(bottom: 270 * t.view.devicePixelRatio);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(fields.at(2)).decoration!.errorText, isNotEmpty);
    expect(t.widget<TextField>(fields.first).controller!.text, 'Changed');
    expect(t.getBottomLeft(fields.at(2)).dy, lessThanOrEqualTo(330));
  });

  testWidgets('TB is announced and selected as top to bottom in split mode',
      (t) async {
    await t.pumpWidget(app(code: 'graph TB\n A --> B'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit + Preview'));
    await t.pumpAndSettle();
    expect(t.getSemantics(find.byIcon(Icons.south)).value, 'Top to bottom');
    await t.tap(find.byTooltip('Direction'));
    await t.pumpAndSettle();
    expect(
        t.getSemantics(find.text('Top to bottom')).flagsCollection.isSelected,
        Tristate.isTrue);
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('new messages select displayed participants and serialize IDs',
      (t) async {
    const code =
        'sequenceDiagram\nparticipant 用户 as User\nparticipant 系统 as System\n用户->>系统: Request';
    await t.pumpWidget(app(code: code));
    await t.pumpAndSettle();
    expect(find.text('User · System · Request'), findsOneWidget);
    await t.tap(find.text('Message'));
    await t.pumpAndSettle();
    await t.tap(find.text('System').first);
    await t.pumpAndSettle();
    await t.tap(find.text('User').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source,
        contains('系统->>用户: Hello'));
  });
  testWidgets('pie value toggle tracks inline and standalone showData',
      (t) async {
    for (final header in ['pie showData', 'pie\n showData']) {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(app(code: '$header\n "One": 5'));
      await t.pumpAndSettle();
      final hide = find.text('Hide values');
      expect(hide, findsOneWidget);
      await t.ensureVisible(hide);
      await t.pumpAndSettle();
      expect(t.getSemantics(hide).flagsCollection.isToggled, Tristate.isTrue);
      await t.tap(hide);
      await t.pumpAndSettle();
      expect(find.text('Show values'), findsOneWidget);
      expect(t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source,
          isNot(contains('showData')));
    }
  });

  testWidgets('code actions use the current German locale', (t) async {
    await t.pumpWidget(
        app(code: 'graph TD\n A --> B', locale: const Locale('de')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Ansichtsmodus wechseln'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bearbeiten'));
    await t.pumpAndSettle();
    await t.tap(find.text('Knoten hinzufügen'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
        contains('NewNode'));
  });

  testWidgets('short landscape keyboard keeps source and form fields usable',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(640, 320);
    addTearDown(t.view.reset);
    await t.pumpWidget(app(code: 'graph TD\n A-->B'));
    await t.pumpAndSettle();
    await t.tap(find.text('Add step'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Test');
    t.view.viewInsets = const FakeViewPadding(bottom: 220);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.ensureVisible(find.text('Done'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit'));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 220);
    await t.enterText(find.byType(TextField), 'graph TD\n A --> [');
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byType(TextField)).height, greaterThan(24));
  });

  testWidgets(
      'weekly Gantt navigation follows dependencies without changing source',
      (t) async {
    const code = 'gantt\n Build :a, 2026-01-28, 6d\n Test :b, after a, 3d';
    await t.pumpWidget(app(code: code));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.calendar_view_week));
    await t.pumpAndSettle();
    expect(find.text('January 2026'), findsOneWidget);
    expect(find.text('Test'), findsNothing);
    await t.tap(find.byIcon(Icons.chevron_right).first);
    await t.pumpAndSettle();
    expect(find.text('February 2026'), findsOneWidget);
    expect(find.text('Test'), findsOneWidget);
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, code);
  });
  testWidgets('manual horizontal divider resizes on a narrow phone', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 740);
    addTearDown(t.view.reset);
    await t.pumpWidget(app(code: 'graph LR\nA --> B'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Side by side'));
    await t.pumpAndSettle();
    final divider = find.byKey(const ValueKey('split-drag'));
    final x = t.getCenter(divider).dx;
    await t.drag(divider, const Offset(55, 0));
    await t.pumpAndSettle();
    expect(t.getCenter(divider).dx, greaterThan(x));
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'stacked input survives a keyboard with less height than the divider',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(640, 320);
    addTearDown(t.view.reset);
    await t.pumpWidget(app(code: 'graph TD\nA-->B'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Stacked'));
    await t.pumpAndSettle();
    await t.showKeyboard(find.byType(TextField));
    t.view.padding = const FakeViewPadding(top: 24);
    t.view.viewInsets = const FakeViewPadding(bottom: 220);
    await t.pumpAndSettle();
    expect(t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue);
    expect(t.getSize(find.byType(TextField)).height, greaterThan(12));
    expect(t.takeException(), isNull);
  });
  testWidgets('incomplete architecture declaration keeps the previous scene',
      (t) async {
    const code =
        'architecture-beta\nservice app(server)[App]\nservice db(database)[DB]';
    await t.pumpWidget(app(code: code));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit + Preview'));
    await t.pumpAndSettle();
    await t.enterText(
        find.byType(TextField), code.substring(0, code.length - 1));
    await t.pump(const Duration(seconds: 1));
    expect(t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source, code);
    await t.enterText(find.byType(TextField), '$code in');
    await t.pump(const Duration(seconds: 1));
    expect(t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source, code);
    await t.enterText(find.byType(TextField), '$code\napp:R --> L:');
    await t.pump(const Duration(seconds: 1));
    expect(t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source, code);
    const quoted = '$code\nservice api(("API (v2)"))[Gateway]';
    await t.enterText(find.byType(TextField), quoted);
    await t.pump(const Duration(seconds: 1));
    expect(
        t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source, quoted);
    await t.enterText(find.byType(TextField), '$quoted\njunction router in');
    await t.pump(const Duration(seconds: 1));
    expect(
        t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source, quoted);
  });
  testWidgets('incomplete radar curve keeps the previous scene and chart type',
      (t) async {
    const flow = 'graph TD\nA-->B';
    const radar =
        'radar-beta\naxis A, B, C\ncurve Team {1, 2, 3}\ncurve Peers {2, 3, 4}';
    await t.pumpWidget(app(code: flow));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit + Preview'));
    await t.pumpAndSettle();
    for (final source in [flow, radar]) {
      await t.enterText(find.byType(TextField), source);
      await t.pump(const Duration(seconds: 1));
      for (final broken in [
        radar.substring(0, radar.length - 1),
        radar.replaceFirst('2, 3, 4', '2, 3'),
        'radar-beta\naxis A, B'
      ]) {
        await t.enterText(find.byType(TextField), broken);
        await t.pump(const Duration(seconds: 1));
        expect(t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source,
            source);
        expect(find.textContaining('Last valid preview'), findsOneWidget);
      }
    }
  });
  testWidgets('partial Git, Venn and data metadata drafts keep the last scene',
      (t) async {
    const flow = 'graph TD\nA-->B';
    await t.pumpWidget(app(code: flow));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit + Preview'));
    await t.pumpAndSettle();
    for (final draft in [
      'gitGraph\ncommit\ncommi',
      'venn-beta\nset A:20\nset B:30\nunion A,B["Overlap"]:',
      'eventmodeling\ntf 1 ui app "Open"\ndata Sample {\ntf 2 evt paid "Paid"'
    ]) {
      await t.enterText(find.byType(TextField), draft);
      await t.pump(const Duration(seconds: 1));
      expect(
          t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source, flow);
    }
  });
  testWidgets('paste offers snippets only for identified diagrams', (t) async {
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    await t.tap(find.text('Paste code'));
    await t.pumpAndSettle();
    expect(find.text('Add node'), findsNothing);
    await t.enterText(find.byType(TextField), 'graph LR\nA-->B');
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Add node'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'unknown');
    await t.pump();
    expect(find.text('Add node'), findsNothing);
  });
  testWidgets('choose once, visual edit, undo, redo, then re-detect from code',
      (t) async {
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('chart-flowchart')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('chart-pie')), findsNothing);
    await t.tap(find.text('Add step'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Approval');
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.undo));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.redo));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit + Preview'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
        contains('Approval'));
    const pie = 'pie\n "Data": 50';
    await t.enterText(find.byType(TextField), pie);
    await t.pump(const Duration(seconds: 1));
    expect(
        t
            .widget<MermaidRenderWidget>(find.byType(MermaidRenderWidget))
            .mermaidCode,
        pie);
    await t.enterText(find.byType(TextField), 'not valid');
    await t.pump(const Duration(seconds: 1));
    expect(
        t
            .widget<MermaidRenderWidget>(find.byType(MermaidRenderWidget))
            .mermaidCode,
        pie);
    expect(find.byIcon(Icons.error_outline), findsWidgets);
    await t.enterText(find.byType(TextField), '');
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('FormatException'), findsNothing);
    expect(find.textContaining('Last valid preview'), findsOneWidget);
    expect(
        t
            .widget<MermaidRenderWidget>(find.byType(MermaidRenderWidget))
            .mermaidCode,
        pie);
  });
  testWidgets('stacked split resizes and swaps without keyboard rotation',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 740);
    addTearDown(t.view.reset);
    await t.pumpWidget(
        app(code: 'graph TD\n A-->B\n${'%% comment\n' * 60}', dark: true));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit + Preview'));
    await t.pumpAndSettle();
    final preview = find.byType(MermaidRenderWidget);
    final height = t.getSize(preview).height;
    await t.drag(find.byKey(const ValueKey('split-drag')), const Offset(0, 55));
    await t.pumpAndSettle();
    expect(t.getSize(preview).height, greaterThan(height));
    await t.showKeyboard(find.byType(TextField));
    await t.pumpAndSettle();
    final scroll =
        t.widget<TextField>(find.byType(TextField)).scrollController!;
    scroll.jumpTo(100);
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.swap_vert));
    await t.pumpAndSettle();
    expect(t.getCenter(preview).dy,
        greaterThan(t.getCenter(find.byType(TextField)).dy));
    expect(t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue);
    expect(t.widget<TextField>(find.byType(TextField)).scrollController!.offset,
        closeTo(100, 1));
    t.view.viewInsets = const FakeViewPadding(bottom: 400);
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.swap_vert), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'small-screen inspector keeps submit visible with the keyboard open',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(350, 610);
    addTearDown(t.view.reset);
    await t
        .pumpWidget(app(code: 'sequenceDiagram\n A->>B: Original', dark: true));
    await t.pumpAndSettle();
    await t.tap(find.text('A · B · Original'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Updated');
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    expect(t.getBottomLeft(find.text('Done')).dy, lessThan(310));
    await t.tap(find.text('Done'));
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(find.text('A · B · Updated'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'a saved split preference reopens without changing diagram direction',
      (t) async {
    const code = 'graph LR\n A-->B';
    await t.pumpWidget(app(code: code));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Stacked'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.swap_vert));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    await t.pumpWidget(app(code: code));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit + Preview'));
    await t.pumpAndSettle();
    expect(t.getCenter(find.byType(MermaidRenderWidget)).dy,
        greaterThan(t.getCenter(find.byType(TextField)).dy));
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, code);
  });

  testWidgets(
      'compact visual editor allows item changes and redoing invalid history',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(600, 320);
    addTearDown(t.view.reset);
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    await t.tap(find.text('Paste code'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'pie\n "Sales": 12');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Visual editor'));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.edit_outlined), findsWidgets);
    await t.tap(find.byIcon(Icons.undo));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.redo));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.edit_outlined).first);
    await t.pumpAndSettle();
    expect(find.text('Sales · 12'), findsOneWidget);
  });

  testWidgets(
      'RTL horizontal divider follows the pointer before and after swapping',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        locale: Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: MermaidChartPage(
            initialCode: 'graph LR\n A --> B', initialShowPreview: true)));
    await t.pumpAndSettle();
    final field = t.widget<TextField>(find.byType(TextField));
    field.controller!.selection = const TextSelection.collapsed(offset: 10);
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.text('2')).style!.fontWeight, FontWeight.bold);
    final divider = find.byKey(const ValueKey('split-drag'));
    for (var i = 0; i < 2; i++) {
      final x = t.getCenter(divider).dx;
      await t.drag(divider, const Offset(60, 0));
      await t.pumpAndSettle();
      expect(t.getCenter(divider).dx, greaterThan(x));
      await t.tap(find.byIcon(Icons.swap_horiz));
      await t.pumpAndSettle();
    }
  });

  testWidgets(
      'split direction changes only the flow and dark palette has a backdrop',
      (t) async {
    await t.pumpWidget(app(code: 'graph TD\n A --> B'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Switch view mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit + Preview'));
    await t.pumpAndSettle();
    final drag = find.byKey(const ValueKey('split-drag'));
    final pos = t.getCenter(drag);
    await t.tap(find.byTooltip('Direction'));
    await t.pumpAndSettle();
    await t.tap(find.text('Left to right'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
        startsWith('graph LR'));
    expect(t.getCenter(drag), pos);
    await t.enterText(
        find.byType(TextField), '%%{init: {"theme":"dark"}}%%\npie\n "A":12');
    await t.pumpAndSettle();
    final canvas =
        t.widget<ColoredBox>(find.byKey(const ValueKey('mermaid-backdrop')));
    expect(ThemeData.estimateBrightnessForColor(canvas.color), Brightness.dark);
  });

  testWidgets('selection distinguishes nodes and unlabeled edges', (t) async {
    await t.pumpWidget(app(code: 'graph LR\n A[Same] --> B[Same]'));
    await t.pumpAndSettle();
    MermaidDiagram diagram() =>
        t.widget<MermaidDiagram>(find.byType(MermaidDiagram));
    diagram().onNodeTap!('B', null);
    await t.pumpAndSettle();
    expect(diagram().nodePaintOverrides.keys, ['B']);
    expect(find.textContaining(' · B'), findsOneWidget);
    await t.tap(find.byType(CloseButton).last);
    await t.pumpAndSettle();
    expect(diagram().nodePaintOverrides, isEmpty);
    diagram().onEdgeTap!('B', 'A', 0);
    await t.pumpAndSettle();
    expect(diagram().linkPaintOverrides, isEmpty);
    diagram().onEdgeTap!('A', 'B', 0);
    await t.pumpAndSettle();
    expect(diagram().linkPaintOverrides.keys, [0]);
    expect(find.textContaining('A → B'), findsOneWidget);
  });

  testWidgets('packet labels have a light drawing surface in dark mode',
      (t) async {
    await t.pumpWidget(app(code: 'packet-beta\n 0-7: "Bytes"', dark: true));
    await t.pumpAndSettle();
    final diagram = t.widget<MermaidDiagram>(find.byType(MermaidDiagram));
    expect(
        ThemeData.estimateBrightnessForColor(
            Color(diagram.theme!.background.value)),
        Brightness.light);
  });

  testWidgets('explicit dark theme cannot obscure hardcoded black labels',
      (t) async {
    await t.pumpWidget(app(
        code: '%%{init: {"theme":"dark"}}%%\npacket-beta\n 0-7: "Bytes"',
        dark: true));
    await t.pumpAndSettle();
    final canvas =
        t.widget<ColoredBox>(find.byKey(const ValueKey('mermaid-backdrop')));
    expect(
        ThemeData.estimateBrightnessForColor(canvas.color), Brightness.light);
  });

  testWidgets('Wardley labels have a light drawing surface in dark mode',
      (t) async {
    await t.pumpWidget(
        app(code: 'wardley-beta\ncomponent App [0.3, 0.8]', dark: true));
    await t.pumpAndSettle();
    final diagram = t.widget<MermaidDiagram>(find.byType(MermaidDiagram));
    expect(
        ThemeData.estimateBrightnessForColor(
            Color(diagram.theme!.background.value)),
        Brightness.light);
  });

  testWidgets(
      'inspector restores the selected color and keeps unmatched styles',
      (t) async {
    const style = 'style B fill:#112233,color:#fafafa';
    await t.pumpWidget(app(code: 'graph LR\n A --> B\n $style'));
    await t.pumpAndSettle();
    await t.tap(find.text('Style'));
    await t.pumpAndSettle();
    await t.tap(find.text('Color 3'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    await t.tap(find.text('Style'));
    await t.pumpAndSettle();
    expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Color 3'))
            .selected,
        isTrue);
    await t.tap(find.text('B · B'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(t.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source,
        contains(style));
  });
}
