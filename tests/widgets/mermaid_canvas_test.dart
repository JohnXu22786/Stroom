import 'dart:ui' show Tristate;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/mermaid_canvas.dart';
import 'package:stroom/utils/mermaid_extra.dart';

void main() {
  test('event model fixed light surfaces keep dark labels and arrows', () {
    final theme = diagramTheme(ThemeData.dark(), 'eventModeling');
    for (final color in [theme.textColor, theme.lineColor]) {
      expect(ThemeData.estimateBrightnessForColor(Color(color.value)),
          Brightness.dark);
    }
  });
  testWidgets('Ishikawa cause boxes do not overlap across branch pairs',
      (t) async {
    for (final extra in [
      '',
      '\n  Quality checks\n  Delivery process\n  Escalation'
    ]) {
      await t.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
              body: MermaidCanvas(
                  source: '${extraTemplates["ishikawa"]}$extra'))));
      await t.pumpAndSettle();
      final boxes = <Rect>[];
      final painters = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is ScenePainter);
      for (final element in painters.evaluate()) {
        final paint = (element.widget as CustomPaint).painter as ScenePainter;
        final box = element.renderObject! as RenderBox;
        for (final node in paint.scene.nodes.whereType<core.SceneShape>()) {
          if (node.geometry case core.RectGeometry(:final rect)) {
            final bounds = Rect.fromPoints(
                box.localToGlobal(Offset(rect.left, rect.top)),
                box.localToGlobal(Offset(rect.right, rect.bottom)));
            for (final other in boxes) {
              expect(bounds.overlaps(other), isFalse,
                  reason: '$bounds overlaps $other');
            }
            boxes.add(bounds);
          }
        }
      }
      expect(boxes, hasLength(extra.isEmpty ? 3 : 6));
    }
  });
  for (final type in ['cynefin', 'c4', 'kanban']) {
    testWidgets('$type uses contrasting ink and surfaces under dark themes',
        (t) async {
      for (final directive in ['', '%%{init: {"theme":"dark"}}%%\n']) {
        final source = '$directive${extraTemplates[type]}';
        await t.pumpWidget(MaterialApp(
            theme: ThemeData.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: MermaidCanvas(source: source))));
        await t.pumpAndSettle();
        final diagram = t.widget<MermaidDiagram>(find.byType(MermaidDiagram));
        final coreTheme = core.Mermaid(
            measurer: const FlutterTextMeasurer(), theme: diagram.theme);
        final effective = coreTheme.themeFor(diagram.source);
        final scene = coreTheme.render(diagram.source);
        final background = (scene.background?.value ?? 0) == 0
            ? t
                .widget<ColoredBox>(
                    find.byKey(const ValueKey('mermaid-backdrop')))
                .color
            : Color(scene.background!.value);
        expect(
            ThemeData.estimateBrightnessForColor(background), Brightness.light);
        for (final ink in [
          effective.textColor,
          effective.primaryTextColor,
          effective.titleColor
        ]) {
          expect(ThemeData.estimateBrightnessForColor(Color(ink.value)),
              Brightness.dark);
        }
        if (type == 'kanban') {
          for (final fill in effective.cScale) {
            final hsl = HSLColor.fromColor(Color(fill.value));
            final heading =
                hsl.withLightness((hsl.lightness + .1).clamp(0, 1)).toColor();
            final ratio = (heading.computeLuminance() + .05) /
                (const Color(0xff333333).computeLuminance() + .05);
            expect(ratio, greaterThanOrEqualTo(4.5));
          }
        }
      }
    });
  }

  testWidgets(
      'transparent Wardley canvas uses a light backdrop with theme variables',
      (t) async {
    await t.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: MermaidCanvas(
                source:
                    '%%{init: {"theme":"dark","themeVariables":{"background":"#111111"}}}%%\nwardley-beta\ncomponent App [0.3, 0.8]'))));
    await t.pumpAndSettle();
    final box =
        t.widget<ColoredBox>(find.byKey(const ValueKey('mermaid-backdrop')));
    expect(ThemeData.estimateBrightnessForColor(box.color), Brightness.light);
  });
  testWidgets(
      'Event Modeling retains contrast when the source requests a dark theme',
      (t) async {
    const source =
        '%%{init: {"theme":"dark"}}%%\neventmodeling\ntf 1 ui checkout "Checkout form"';
    await t.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: MermaidCanvas(source: source))));
    await t.pumpAndSettle();
    final diagram = t.widget<MermaidDiagram>(find.byType(MermaidDiagram));
    final effective = core.Mermaid(
            measurer: const FlutterTextMeasurer(), theme: diagram.theme)
        .themeFor(diagram.source);
    expect(t.widget<MermaidCanvas>(find.byType(MermaidCanvas)).source, source);
    for (final color in [effective.textColor, effective.lineColor]) {
      expect(ThemeData.estimateBrightnessForColor(Color(color.value)),
          Brightness.dark);
    }
  });
  testWidgets('preview offers activation only for linked nodes', (t) async {
    await t.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: MermaidCanvas(
                source: 'graph TD\nA --> B\nclick A "https://example.com"'))));
    await t.pumpAndSettle();
    final plain =
        t.widget<Semantics>(find.byKey(const ValueKey('mermaid-node:B')));
    expect(plain.properties.onTap, isNull);
    final link = find.byKey(const ValueKey('mermaid-link:A'));
    expect(link, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    expect(t.getSemantics(link).flagsCollection.isFocused, Tristate.isTrue);
  });

  testWidgets(
      'zoom and fit preserve native canvas hit testing in a scrollable chat',
      (t) async {
    String? selected;
    await t.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: ListView(children: [
          SizedBox(
              height: 300,
              child: MermaidCanvas(
                  source: 'graph TD\n  A[Start]',
                  onNodeTap: (id, link) => selected = id)),
          const SizedBox(height: 1000),
        ]))));
    await t.pumpAndSettle();
    final canvas = find.byType(MermaidCanvas);
    await t.tap(find.byIcon(Icons.zoom_in));
    await t.pumpAndSettle();
    final controller = t
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    expect(controller.value.getMaxScaleOnAxis(), greaterThan(1));
    await t.drag(canvas, const Offset(0, -70));
    await t.pumpAndSettle();
    expect(t.getTopLeft(canvas).dy, 0);
    await t.tap(find.byIcon(Icons.fit_screen));
    await t.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), 1);
    await t.tap(canvas);
    await t.pumpAndSettle();
    expect(selected, 'A');
  });

  testWidgets(
      'wheel scroll and modified zoom are independent and zoom out compounds',
      (t) async {
    await t.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: ListView(children: const [
          SizedBox(
              height: 300,
              child: MermaidCanvas(source: 'graph LR\nA-->B', editor: true)),
          SizedBox(height: 1600)
        ]))));
    await t.pumpAndSettle();
    final canvas = find.byType(MermaidCanvas);
    for (int i = 0; i < 2; i++) {
      await t.tap(find.byIcon(Icons.remove));
      await t.pumpAndSettle();
    }
    expect(find.text('64%'), findsOneWidget);
    Future<void> scroll() async {
      await t.sendEventToBinding(PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: t.getCenter(canvas),
          scrollDelta: const Offset(0, 40)));
      await t.pumpAndSettle();
    }

    await scroll();
    expect(t.getTopLeft(canvas).dy, -40);
    expect(find.text('64%'), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await scroll();
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(t.getTopLeft(canvas).dy, -40);
    expect(find.text('64%'), findsNothing);
  });

  testWidgets('long diagrams can zoom back to natural size', (t) async {
    final source =
        'graph TD\n${List.generate(72, (i) => 'A$i --> A${i + 1}').join('\n')}';
    await t.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body:
                SizedBox(height: 180, child: MermaidCanvas(source: source)))));
    await t.pumpAndSettle();
    expect(t.widget<InteractiveViewer>(find.byType(InteractiveViewer)).maxScale,
        greaterThan(10));
  });

  testWidgets(
      'trackpad pan works and viewport and source changes refit the scene',
      (t) async {
    Future<void> show(double width, String code) async {
      await t.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
              body: SizedBox(
                  width: width,
                  height: 300,
                  child: MermaidCanvas(source: code)))));
      await t.pumpAndSettle();
    }

    const code = 'graph TD\n A --> B';
    await show(600, code);
    final viewer = find.byType(InteractiveViewer);
    final c = t.widget<InteractiveViewer>(viewer).transformationController!;
    final pad = await t.createGesture(kind: PointerDeviceKind.trackpad);
    final center = t.getCenter(viewer);
    await pad.panZoomStart(center);
    for (final x in [30.0, 60.0, 90.0]) {
      await pad.panZoomUpdate(center, pan: Offset(x, 0));
      await t.pump();
    }
    await pad.panZoomEnd();
    await t.pumpAndSettle();
    expect(c.value.getTranslation().x, greaterThan(0));
    await t.tap(find.byIcon(Icons.zoom_in));
    await t.pumpAndSettle();
    await show(180, code);
    expect(c.value, Matrix4.identity());
    await t.tap(find.byIcon(Icons.zoom_in));
    await t.pumpAndSettle();
    await show(180, 'pie\n "A": 5');
    expect(c.value, Matrix4.identity());
  });
}
