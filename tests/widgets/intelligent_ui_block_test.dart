import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/widgets/intelligent_ui/intelligent_ui_block.dart';

void main() {
  testWidgets('only explicit complete actions create visible drafts', (
    tester,
  ) async {
    final drafts = <String>[];
    Widget build(String source, bool complete) => MaterialApp(
          home: Scaffold(
            body: IntelligentUiBlock(
              scopeId: 'actions',
              enabled: true,
              complete: complete,
              source: source,
              onSubmit: drafts.add,
            ),
          ),
        );
    const ask = 'root = Col([Button("Ask", @ToAssistant("Explain this"))])';
    await tester.pumpWidget(build(ask, false));
    await tester.pumpWidget(build(ask, true));
    expect(drafts, isEmpty);
    await tester.tap(find.text('Ask'));
    await tester.pump();
    expect(drafts, ['Explain this']);
    const invalid = 'root = UnknownComponent("bad")';
    await tester.pumpWidget(build(invalid, true));
    expect(find.text(invalid), findsOneWidget);
    expect(drafts, hasLength(1));
  });

  testWidgets('renders a valid OpenUI response in the active theme', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: Colors.teal),
        home: const Scaffold(
          body: IntelligentUiBlock(
            source: 'root = Card([Title("A small report"), Text("Ready")])',
            scopeId: 'topic/message/0',
            enabled: true,
            complete: true,
          ),
        ),
      ),
    );

    expect(find.text('A small report'), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disabled history displays selectable source without controls', (
    tester,
  ) async {
    const source = 'root = Button("Continue", {type: "ToAssistant"})';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IntelligentUiBlock(
            source: source,
            scopeId: 'topic/history/0',
            enabled: false,
            complete: true,
          ),
        ),
      ),
    );

    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.text(source), findsOneWidget);
    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('renders at narrow width without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IntelligentUiBlock(
            source: 'root = Card([Title("A narrow report"), Text("Ready")])',
            scopeId: 'topic/narrow/0',
            enabled: true,
            complete: true,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('supports local controls, charts and constrained SVG', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: IntelligentUiBlock(
            source:
                r'''root = Card([Slider($goal, 0, 100, 5, "Goal"), Chart("bar", [{month: "Jan", cups: 8}, {month: "Feb", cups: 12}], "month", ["cups"]), Svg([Rect(8, 8, 40, 20, "primary")], "0 0 64 40")])
$goal = 40''',
            scopeId: 'topic/report/0',
            enabled: true,
            complete: true,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Goal'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps a touched control value when streamed source grows', (
    tester,
  ) async {
    var source =
        r'''root = Card([Slider($goal, 0, 100, 5, "Goal"), Text("Value " + $goal)])
$goal = 40''';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                IntelligentUiBlock(
                  source: source,
                  scopeId: 'topic/streaming/0',
                  enabled: true,
                  complete: false,
                ),
                TextButton(
                  onPressed: () => setState(() {
                    source = source.replaceFirst('])', ', Caption("More")])');
                  }),
                  child: const Text('append'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final slider = find.bySemanticsLabel('Goal');
    expect(slider, findsOneWidget);
    expect(find.text('Value 40'), findsOneWidget);
    await tester.drag(slider, const Offset(120, 0));
    await tester.pump();
    final valueAfterDrag =
        tester.widget<Text>(find.textContaining('Value ')).data;
    expect(valueAfterDrag, isNot('Value 40'));
    await tester.tap(find.text('append'));
    await tester.pump();
    expect(find.text('More'), findsOneWidget);
    expect(
      tester.widget<Text>(find.textContaining('Value ')).data,
      valueAfterDrag,
    );
    expect(tester.takeException(), isNull);
  });
}
