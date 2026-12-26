import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/pages/chat/widgets/turn_process.dart';
import 'package:stroom/widgets/llm/process_row.dart';

void main() {
  final thought = ReasoningSegment(sectionIndex: 0);
  final answer = TextSegment('answer');
  ToolCallSegment tool(String id,
          [ToolCallStatus status = ToolCallStatus.completed]) =>
      ToolCallSegment(ToolCallData(
          id: id, name: 'read$id', arguments: {'path': 'abc'}, status: status));
  test('live preview waits for a complete first line of the newest paragraph',
      () {
    const text = '  **Start**\r\nmore\r\n \r\n**Next**';
    expect(thinkingPreview(text, active: false), 'Start');
    expect(thinkingPreview(text, active: true), 'Start');
    expect(thinkingPreview('$text\nmore', active: true), 'Next');
    expect(thinkingPreview('unfinished', active: true), isEmpty);
  });
  test('only a trailing answer stays outside the completed process', () {
    final fold = planTurn(
        [thought, TextSegment('checking'), tool('a'), thought, answer])!;
    expect(fold.answerIndex, 4);
    expect(fold.messages, 1);
    expect(fold.tools, 1);
    expect(planTurn([thought, answer, tool('a')])!.answerIndex, isNull);
    expect(planTurn([thought, thought])!.thoughts, 2);
  });
  test('single thought, live and failed turns have no completed wrap', () {
    expect(planTurn([thought, answer]), isNull);
    expect(planTurn([thought, tool('a'), ErrorSegment('oops')]), isNull);
    for (final status in [
      ToolCallStatus.pending,
      ToolCallStatus.running,
      ToolCallStatus.error
    ]) {
      expect(planTurn([thought, tool('a', status), answer]), isNull);
    }
    expect(
        planTurn(
            [tool('a'), ReasoningSegment(sectionIndex: 1, isStreaming: true)]),
        isNull);
  });
  Widget page(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: SizedBox(width: 260, child: child)));
  testWidgets(
      'thought overflow fades and tool previews use ellipsis until expanded',
      (tester) async {
    final preview = 'long ' * 45;
    await tester.pumpWidget(page(ProcessRow(
        label: 'Thinking',
        icon: const Icon(Icons.psychology_outlined),
        expanded: false,
        onToggle: () {},
        preview: preview,
        child: const SizedBox.shrink())));
    expect(
        find.descendant(
            of: find.byType(ProcessRow), matching: find.byType(ShaderMask)),
        findsOneWidget);
    await tester.pumpWidget(page(ToolGroup(tools: [
      for (final id in ['a', 'b', 'c']) tool(id).data
    ])));
    await tester.tap(find.byType(ProcessRow));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(ProcessRow), matching: find.byType(ShaderMask)),
        findsNothing);
    await tester.pumpWidget(page(ToolGroup(tools: [
      for (final id in ['a', 'b', 'c'])
        ToolCallData(
            id: id,
            name: 'read$id',
            arguments: {'path': preview},
            status: ToolCallStatus.completed)
    ])));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(ProcessRow), matching: find.byType(ShaderMask)),
        findsNothing);
    final previews = tester.widgetList<Text>(find.text(preview.trim()));
    expect(previews, hasLength(3));
    for (final line in previews) {
      expect(line.overflow, TextOverflow.ellipsis);
    }
    await tester.tap(find.text('reada'));
    await tester.pumpAndSettle();
    expect(find.text(preview.trim()), findsNWidgets(2));
  });
  testWidgets(
      'expanding a narrow summary reveals all counts at large text scale',
      (tester) async {
    await tester.pumpWidget(page(MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: TurnProcess(
            plan: (answerIndex: null, messages: 2, tools: 3, thoughts: 1),
            children: const [Text('detail')]))));
    final label = find.textContaining(' · ');
    final singleLine = tester.getSize(label).height;
    await tester.tap(find.byType(ProcessRow));
    await tester.pumpAndSettle();
    expect(tester.getSize(label).height, greaterThan(singleLine));
    expect(
        find.descendant(
            of: find.byType(ProcessRow), matching: find.byType(ShaderMask)),
        findsNothing);
  });
  testWidgets('a group reveals three completed tools in source order',
      (tester) async {
    await tester.pumpWidget(page(ToolGroup(tools: [
      for (final id in ['a', 'b', 'c']) tool(id).data
    ])));
    expect(find.text('reada'), findsNothing);
    await tester.tap(find.byType(ProcessRow));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('reada')).dy,
        lessThan(tester.getTopLeft(find.text('readb')).dy));
    expect(tester.getTopLeft(find.text('readb')).dy,
        lessThan(tester.getTopLeft(find.text('readc')).dy));
    final group = find.byType(ToolGroup);
    final openHeight = tester.getSize(group).height;
    await tester.tap(find.byIcon(Icons.layers_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    expect(find.text('reada'), findsOneWidget);
    final halfway = tester.getSize(group).height;
    expect(halfway, lessThan(openHeight));
    await tester.pumpAndSettle();
    expect(find.text('reada'), findsNothing);
    expect(tester.getSize(group).height, lessThan(halfway));
  });
}
