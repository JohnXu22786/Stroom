import 'dart:ui' show Tristate;
import 'package:stroom/pages/chat/render/source_atom.dart';
import 'package:gpt_markdown/gpt_markdown.dart' show GptMarkdown;
import 'package:stroom/pages/chat/render/preview.dart';
import 'package:stroom/pages/chat/render/stream_repair.dart';
import 'package:stroom/pages/chat/render/table_syntax.dart';
import 'package:stroom/pages/chat/render/math_syntax.dart';
import 'package:stroom/pages/chat/render/live_markdown_preview.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';
import 'package:stroom/widgets/science/scientific_diagram.dart';
import 'package:flutter/material.dart';
import 'package:stroom/widgets/code_block_source_widget.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/widgets/science/science_renderer.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/render/chat_markdown.dart';
import 'package:stroom/pages/chat/render/markdown_math.dart';
import 'package:stroom/pages/chat/render/source_selection.dart';

Widget host(String data, {bool streaming = false, ChatSearch? search}) =>
    MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: SizedBox(
                width: 340,
                child: SingleChildScrollView(
                    child: ChatMarkdown(
                        data: data, streaming: streaming, search: search))),
          ),
        ));

void main() {
  const reference =
      'See [guide][id] here\n\n| A |\n|---|\n| Z |\n\n[id]: https://example.org';
  test('reference label keeps link source', () {
    final doc = SourceProjection(reference);
    expect(doc.slice(4, 9), '[guide][id]');
    expect(doc.slice(5, 8), 'uid');
    expect(doc.plain, isNot(contains('example.org')));
  });
  testWidgets('reference across table resolves', (tester) async {
    await tester.pumpWidget(host(reference));
    expect(find.textContaining('See guide here', findRichText: true),
        findsOneWidget);
  });
  test('list fences protect grid samples', () {
    const s = '- ```md\n  | A |\n  |---|\n  | Z |\n  ```';
    expect(tableRanges(s), isEmpty);
    expect(boldTableHeaders(s), s);
  });

  test('source intervals keep complete syntax and slice ordinary text', () {
    final doc = SourceProjection(
        r'hello **world** and [world](https://site) with `code` and $x+1$.');
    expect(doc.slice(6, 11), '**world**');
    expect(doc.slice(7, 10), 'orl');
    expect(doc.slice(16, 21), '[world](https://site)');
    expect(doc.slice(27, 31), '`code`');
    expect(doc.slice(36, 37), r'$x+1$');
    expect(doc.slice(37, 16), r'[world](https://site) with `code` and $x+1$');
    expect(SourceProjection(r'**a $x$ b**').slice(2, 3), r'$x$');
    expect(SourceProjection(r'**a $x$ b**').slice(0, 5), r'**a $x$ b**');
  });
  test('mixed formula, table, code and diagram selection retains source', () {
    const source = 'Start **bold** ' +
        r'$x$' +
        '\n\n| Heading | Value |\n|---|---|\n| `code` | ' +
        r'$y$' +
        ' |\n\n```mermaid\ngraph TD\nA-->B\n```\n\nFinish';
    final projection = SourceProjection(source);
    expect(projection.selected(0, projection.plain), source);
  });
  test('match repeated plain text and keep both kinds of math delimiters', () {
    final doc = SourceProjection(r'a $x$ a \(x\) a');
    expect(doc.slice(6, 7), r'\(x\)');
    expect(doc.slice(2, 3), r'$x$');
    expect(SourceProjection(r'only $5 and $10').plain, r'only $5 and $10');
  });
  late List<String> copied;
  setUp(() {
    copied = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copied.add(call.arguments['text'] as String);
      return null;
    });
  });
  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  testWidgets(
      'native toolbar copy of an inline atom returns its original delimiters',
      (tester) async {
    await tester.pumpWidget(host(r'Is $x+y$ a sum?'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(MathFormula));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy').last);
    await tester.pumpAndSettle();
    expect(copied.last, r'$x+y$');
  });
  test('existing break and underline tags preserve source', () {
    const s = 'alpha<br><u>bravo</u> test';
    final doc = SourceProjection(s);
    expect(doc.selected(2, 'pha\nbravo'), 'pha<br><u>bravo</u>');
    final match = SourceProjection(s, search: true).matches('br').single;
    expect(match.start, s.indexOf('bravo'));
  });
  testWidgets('indented code keeps its dollar literals', (tester) async {
    await tester.pumpWidget(host(r'    echo $x$'));
    expect(
        tester
            .widget<CodeBlockSourceView>(find.byType(CodeBlockSourceView))
            .code
            .trim(),
        r'echo $x$');
    expect(find.byType(MathFormula), findsNothing);
  });
  testWidgets('search spanning a URL paints prose and link', (tester) async {
    await tester.pumpWidget(host('See https://example.org',
        search: (query: 'See https', start: 0, current: 0)));
    await tester.pumpAndSettle();
    final parts = <String>[];
    for (final t in tester.widgetList<RichText>(find.bySubtype<RichText>())) {
      t.text.visitChildren((s) {
        if (s is TextSpan && s.style?.backgroundColor == Colors.orangeAccent)
          parts.add(s.text ?? '');
        return true;
      });
    }
    expect(parts.join(), 'See https');
  });
  for (final reversed in [true, false]) {
    testWidgets('drag from display formula across CRLF $reversed',
        (tester) async {
      const formula = r'$$x$$';
      await tester.pumpWidget(host('prefix\r\n' + formula + '\r\nafter'));
      await tester.pumpAndSettle();
      final p = tester.renderObject<RenderParagraph>(find
          .byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText().contains('after'))
          .first);
      final start = p.text.toPlainText().indexOf('after');
      final box = p
          .getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: start + 3))
          .first
          .toRect();
      final a = tester.getRect(find.byType(MathFormula)).centerLeft +
          const Offset(1, 0);
      final b = p.localToGlobal(box.centerRight - const Offset(1, 0));
      final pointer = await tester.startGesture(reversed ? b : a,
          kind: PointerDeviceKind.mouse);
      await pointer.moveTo(reversed ? a : b);
      await tester.pump();
      await pointer.up();
      await tester.pump();
      await ctrl(tester, LogicalKeyboardKey.keyC);
      expect(copied.last, formula + '\r\naft');
    });
    testWidgets('partial heading drag $reversed', (tester) async {
      await tester.pumpWidget(host('# Title\nnext **bold** tail'));
      await tester.pumpAndSettle();
      Offset point(String match, bool left) {
        final p = tester.renderObject<RenderParagraph>(find
            .byWidgetPredicate(
                (w) => w is RichText && w.text.toPlainText().contains(match))
            .first);
        final start = p.text.toPlainText().indexOf(match);
        final box = p
            .getBoxesForSelection(TextSelection(
                baseOffset: start, extentOffset: start + match.length))
            .first
            .toRect();
        return p.localToGlobal(left
            ? box.centerLeft + const Offset(1, 0)
            : box.centerRight - const Offset(1, 0));
      }

      final a = point('Title', true), b = point('bold', false);
      final pointer = await tester.startGesture(reversed ? b : a,
          kind: PointerDeviceKind.mouse);
      await pointer.moveTo(reversed ? a : b);
      await tester.pump();
      await pointer.up();
      await tester.pump();
      await ctrl(tester, LogicalKeyboardKey.keyC);
      expect(copied.last, 'Title\nnext **bold**');
    });

    for (final hardBreak in ['  ', r'\', '<br><br>']) {
      testWidgets('partial drag with hard break $hardBreak $reversed',
          (tester) async {
        final separator =
            hardBreak.startsWith('<') ? hardBreak : '$hardBreak\n';
        await tester
            .pumpWidget(host('prefix **bold**$separator' + r'$x$' + ' tail'));
        await tester.pumpAndSettle();
        final p = tester.renderObject<RenderParagraph>(find
            .byWidgetPredicate(
                (w) => w is RichText && w.text.toPlainText().contains('prefix'))
            .first);
        final box = p
            .getBoxesForSelection(
                const TextSelection(baseOffset: 7, extentOffset: 11))
            .first
            .toRect();
        final a = p.localToGlobal(box.centerLeft + const Offset(1, 0));
        final b = tester.getRect(find.byType(MathFormula)).centerRight -
            const Offset(1, 0);
        final pointer = await tester.startGesture(reversed ? b : a,
            kind: PointerDeviceKind.mouse);
        await pointer.moveTo(reversed ? a : b);
        await tester.pump();
        await pointer.up();
        await tester.pump();
        await ctrl(tester, LogicalKeyboardKey.keyC);
        expect(copied.last, '**bold**$separator' + r'$x$');
      });
    }
    testWidgets('partial drag into streaming emphasis $reversed',
        (tester) async {
      await tester.pumpWidget(host(r'prefix **bold $x$', streaming: true));
      await tester.pumpAndSettle();
      final p = tester.renderObject<RenderParagraph>(find
          .byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText().contains('prefix'))
          .first);
      final box = p
          .getBoxesForSelection(
              const TextSelection(baseOffset: 3, extentOffset: 11))
          .first
          .toRect();
      final a = p.localToGlobal(box.centerLeft + const Offset(1, 0));
      final b = tester.getRect(find.byType(MathFormula)).centerRight -
          const Offset(1, 0);
      final pointer = await tester.startGesture(reversed ? b : a,
          kind: PointerDeviceKind.mouse);
      await pointer.moveTo(reversed ? a : b);
      await tester.pump();
      await pointer.up();
      await tester.pump();
      await ctrl(tester, LogicalKeyboardKey.keyC);
      expect(copied.last, r'fix **bold $x$');
    });

    for (final vertical in [false, true]) {
      testWidgets(
          'drag entirely within formula vertical=$vertical reversed=$reversed',
          (tester) async {
        const expression = r'$\frac{100000}{2} + 200000$';
        await tester.pumpWidget(host('See $expression here'));
        await tester.pumpAndSettle();
        final rect = tester.getRect(find.byType(MathFormula));
        final a = vertical
            ? rect.topCenter + const Offset(0, 3)
            : rect.centerLeft + const Offset(6, 0);
        final b = vertical
            ? rect.bottomCenter - const Offset(0, 3)
            : rect.centerRight - const Offset(6, 0);
        final pointer = await tester.startGesture(reversed ? b : a,
            kind: PointerDeviceKind.mouse);
        await pointer.moveTo(reversed ? a : b);
        await tester.pump();
        await pointer.up();
        await tester.pump();
        await ctrl(tester, LogicalKeyboardKey.keyC);
        expect(copied, contains(expression));
      });
    }
    testWidgets('escaped punctuation drag through math $reversed',
        (tester) async {
      await tester.pumpWidget(host(r'prefix \(+\) $x$ tail'));
      await tester.pumpAndSettle();
      final p = tester.renderObject<RenderParagraph>(find
          .byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText().contains('prefix'))
          .first);
      final box = p
          .getBoxesForSelection(
              const TextSelection(baseOffset: 7, extentOffset: 11))
          .first
          .toRect();
      final a = p.localToGlobal(box.centerLeft + const Offset(1, 0));
      final b = tester.getRect(find.byType(MathFormula)).centerRight -
          const Offset(1, 0);
      final pointer = await tester.startGesture(reversed ? b : a,
          kind: PointerDeviceKind.mouse);
      await pointer.moveTo(reversed ? a : b);
      await tester.pump();
      await pointer.up();
      await tester.pump();
      await ctrl(tester, LogicalKeyboardKey.keyC);
      expect(copied.last, r'\(+\) $x$');
    });

    testWidgets('partial drag into inline $reversed', (tester) async {
      await tester.pumpWidget(host('prefix bold\n' + r'$x$' + ' tail'));
      await tester.pumpAndSettle();
      final p = tester.renderObject<RenderParagraph>(find
          .byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText().contains('prefix'))
          .first);
      final box = p
          .getBoxesForSelection(
              const TextSelection(baseOffset: 7, extentOffset: 11))
          .first
          .toRect();
      final a = p.localToGlobal(box.centerLeft + const Offset(1, 0));
      final b = tester.getRect(find.byType(MathFormula)).centerRight -
          const Offset(1, 0);
      final pointer = await tester.startGesture(reversed ? b : a,
          kind: PointerDeviceKind.mouse);
      await pointer.moveTo(reversed ? a : b);
      await tester.pump();
      await pointer.up();
      await tester.pump();
      await ctrl(tester, LogicalKeyboardKey.keyC);
      expect(copied.last, 'bold\n' + r'$x$');
    });

    for (final formula in [r'$$x$$', r'\begin{equation}x=1\end{equation}']) {
      testWidgets('partial drag into block $formula $reversed', (tester) async {
        await tester
            .pumpWidget(host('prefix **bold**\n' + formula + '\nafter'));
        await tester.pumpAndSettle();
        final p = tester.renderObject<RenderParagraph>(find
            .byWidgetPredicate(
                (w) => w is RichText && w.text.toPlainText().contains('prefix'))
            .first);
        final box = p
            .getBoxesForSelection(
                const TextSelection(baseOffset: 7, extentOffset: 11))
            .first
            .toRect();
        final a = p.localToGlobal(box.centerLeft + const Offset(1, 0));
        final b = tester.getRect(find.byType(MathFormula)).centerRight -
            const Offset(1, 0);
        final pointer = await tester.startGesture(reversed ? b : a,
            kind: PointerDeviceKind.mouse);
        await pointer.moveTo(reversed ? a : b);
        await tester.pump();
        await pointer.up();
        await tester.pump();
        await ctrl(tester, LogicalKeyboardKey.keyC);
        expect(copied.last, '**bold**\n' + formula);
      });
    }
    testWidgets(
        'mouse drag across formula and keyboard copy reversed=$reversed',
        (tester) async {
      await tester.pumpWidget(host(r'abc $x+y$ def'));
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.byType(MathFormula));
      final left = Offset(rect.left - 14, rect.center.dy);
      final right = Offset(rect.right + 14, rect.center.dy);
      final pointer = await tester.startGesture(reversed ? right : left,
          kind: PointerDeviceKind.mouse);
      await pointer.moveTo(reversed ? left : right);
      await tester.pump();
      await pointer.up();
      await tester.pump();
      await ctrl(tester, LogicalKeyboardKey.keyC);
      expect(copied.last, contains(r'$x+y$'));
      await ctrl(tester, LogicalKeyboardKey.keyA);
      await ctrl(tester, LogicalKeyboardKey.keyC);
      expect(copied.last, r'abc $x+y$ def');
    });
  }
  testWidgets(
      'prices stay prose, formula zoom and unfinished display math stays source',
      (tester) async {
    await tester.pumpWidget(host(r'$5 and $10, $z$'));
    expect(find.byType(MathFormula), findsOneWidget);
    await tester.tap(find.byType(MathFormula));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(r'$$\frac{1}{', streaming: true));
    expect(find.byType(MathSource), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final (name, code, visible) in [
    ('escaped bracket', r'[a\]b](https://example.org)', 'a]b'),
    ('multiline label', '[read\nmore](https://example.org)', 'read\nmore'),
    ('nested label', '[array[i]](https://example.org)', 'array[i]'),
    ('HTML entity', '<code>a &lt; b</code>', 'a < b'),
    ('CRLF', '`a\r\nb`', 'a b'),
    ('indentation', '`a\n  b`', 'a b'),
  ]) {
    testWidgets('inline selection copies raw source with $name',
        (tester) async {
      await tester.pumpWidget(host('See $code then $visible'));
      await tester.pumpAndSettle();
      final paragraph = tester.renderObject<RenderParagraph>(find
          .byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText().contains(visible))
          .first);
      final start = paragraph.text.toPlainText().indexOf(visible);
      final boxes = paragraph.getBoxesForSelection(TextSelection(
          baseOffset: start, extentOffset: start + visible.length));
      final pointer = await tester.startGesture(
          paragraph.localToGlobal(
              boxes.first.toRect().centerLeft + const Offset(1, 0)),
          kind: PointerDeviceKind.mouse);
      await pointer.moveTo(paragraph
          .localToGlobal(boxes.last.toRect().centerRight - const Offset(1, 0)));
      await tester.pump();
      await pointer.up();
      await tester.pump();
      await ctrl(tester, LogicalKeyboardKey.keyC);
      expect(copied.last, code);
      final doc = SourceProjection('See $code then $visible');
      expect(doc.slice(4, 5), visible[0]);
    });
  }
  testWidgets('table keeps native math, source copy and fullscreen controls',
      (tester) async {
    const raw = '| Header | Data |\n|---|---|\n| value | ' + r'$x^2$ |';
    await tester.pumpWidget(host(raw));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsOneWidget);
    await tester.tap(find.byIcon(Icons.copy));
    await tester.pump();
    expect(copied.last, raw);
    await tester.tap(find.byIcon(Icons.fullscreen));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'part of a reply across paragraph and inline code is raw Markdown',
      (tester) async {
    const raw = 'abc **bold**\n\nnext `code` def';
    await tester.pumpWidget(host(raw));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byType(ChatMarkdown));
    final pointer = await tester.startGesture(
        rect.topLeft + const Offset(18, 7),
        kind: PointerDeviceKind.mouse);
    await pointer.moveTo(rect.bottomRight - const Offset(10, 7));
    await tester.pump();
    await pointer.up();
    await tester.pump();
    await ctrl(tester, LogicalKeyboardKey.keyC);
    expect(copied.last, contains('**bold**\n\nnext `code`'));
    expect(copied.last, isNot(startsWith('abc')));
  });
  testWidgets('freeze math during selection, resume after dismissal',
      (tester) async {
    await tester.pumpWidget(host(r'one $x$', streaming: true));
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(MathFormula));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(r'one $x$ two $y$', streaming: true));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsOneWidget);
    await tester.tap(find.text('Copy').last);
    await tester.pumpAndSettle();
    expect(copied.last, r'$x$');
    expect(find.byType(MathFormula), findsNWidgets(2));
  });
  testWidgets('suspended topic cannot render or warm obsolete diagrams',
      (tester) async {
    final warm = <String>[];
    final draws = <String>[];
    final renderer = ScienceRenderer((job) async {
      draws.add(job.source);
      return {'svg': '<svg viewBox="0 0 4 4"></svg>'};
    }, warmup: (kind) async => warm.add(kind));
    Future<void> show(bool active) async {
      await tester.pumpWidget(ScienceSession(
          conversation: 'destination',
          active: active,
          temporary: true,
          renderer: renderer,
          child: host('~~~smiles\nCCO\n~~~\n\n~~~tikz\n', streaming: true)));
      await tester.pump();
    }

    await show(false);
    expect(warm, isEmpty);
    expect(draws, isEmpty);
    await show(true);
    expect(warm, ['tex']);
    expect(draws.single.trim(), 'CCO');
  });
  testWidgets('inactive session cannot retry an old failure', (tester) async {
    final renderer =
        ScienceRenderer((_) async => throw const FormatException());
    Future<void> show(bool active) async {
      await tester.pumpWidget(ScienceSession(
          conversation: 'chat',
          active: active,
          temporary: true,
          renderer: renderer,
          child: host('~~~smiles\nCCO\n~~~')));
      await tester.pumpAndSettle();
    }

    await show(true);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    await show(false);
    expect(find.byIcon(Icons.refresh), findsNothing);
  });
  testWidgets('long raw preview prepares only the current drawing fence',
      (tester) async {
    final warm = <String>[];
    final renderer = ScienceRenderer((_) async => fail('partial drawing'),
        now: tester.binding.clock.now, warmup: (kind) async => warm.add(kind));
    Future<void> show(String suffix,
        {bool search = false, String? exact}) async {
      final data = exact ?? ('m ' * 9600) + '\n' + suffix;
      await tester.pumpWidget(ScienceSession(
          conversation: 'chat',
          temporary: false,
          renderer: renderer,
          child: MaterialApp(
              home: Scaffold(
                  body: search
                      ? ChatMarkdown(
                          data: "", livePreview: LiveMarkdownPreview(data))
                      : ChatMarkdown(data: data, incremental: true)))));
      await tester.pump();
      expect(find.textContaining('…'), findsOneWidget);
      expect(find.byType(ScientificDiagram), findsNothing);
    }

    await show('~~~latex\nx^2');
    await show('', exact: ('x' * 8184) + '\n~~~tikz-example\n' + ('x' * 9000));
    await show('', exact: ('x' * 10000) + '~~~tikz\n' + ('x' * 8184));
    await show('~~~~text\n~~~smiles\n');
    await show('~~~smiles\nCC\n~~~\n');
    expect(warm, isEmpty);
    await show('~~~smiles\n');
    expect(warm, ['smiles']);
    await tester.pump(const Duration(seconds: 20));
    await show('~~~smiles\n');
    expect(warm, ['smiles']);
    await show('~~~latex\n\\begin{tikzpicture}', search: true);
    expect(warm, ['smiles', 'tex']);
  });

  testWidgets(
      'growing TeX fence renews preparation before the 15 second idle deadline',
      (tester) async {
    final times = <DateTime>[];
    final now = tester.binding.clock.now;
    final renderer = ScienceRenderer((_) async => fail('partial diagram'),
        now: now, warmup: (_) async => times.add(now()));
    Future<void> show(int count) async {
      await tester.pumpWidget(ScienceSession(
          conversation: 'chat',
          temporary: false,
          renderer: renderer,
          child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(
                  body: ScientificDiagram(
                      language: 'tikz',
                      source: 'x' * count,
                      streaming: true)))));
      await tester.pump();
    }

    for (var count = 1; count <= 5; count++) {
      await show(count);
      await tester.pump(const Duration(seconds: 5));
    }
    expect(times, hasLength(3));
    expect(times[2].difference(times.first), const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 20));
    expect(times, hasLength(3));
  });
  testWidgets('long live replies have a bounded preview until finalized',
      (tester) async {
    final raw = 'start\n' + ('m ' * 9700) + r' end $x$';
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ChatMarkdown(data: raw, incremental: true))));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsNothing);
    expect(find.textContaining('…'), findsOneWidget);
    await tester.pumpWidget(host(r'end $x$'));
    expect(find.byType(MathFormula), findsOneWidget);
  });
  testWidgets(
      'streaming science fences prepare only their engine without sending partial input',
      (tester) async {
    final warm = <String>[];
    final requests = <ScienceRequest>[];
    final renderer = ScienceRenderer((job) async {
      requests.add(job);
      return {'svg': '<svg viewBox="0 0 4 4"></svg>'};
    }, warmup: (kind) async => warm.add(kind));
    Future<void> show(String data) async {
      await tester.pumpWidget(ScienceSession(
          conversation: 'chat',
          temporary: false,
          renderer: renderer,
          child: host(data, streaming: true)));
      await tester.pump();
    }

    await show('ordinary answer');
    await show('~~~dart\nprint(1);');
    await show('~~~latex\nx^2');
    await show('~~~mhchem\n2H2 + O2');
    expect(warm, isEmpty);
    await show('~~~smiles\n');
    expect(warm, ['smiles']);
    await show('~~~smiles\nCC');
    await show('~~~smiles\nCCO');
    await show('~~~latex\n\\begin{tikzpicture}');
    expect(warm, ['smiles', 'tex']);
    expect(requests, isEmpty);
    await show('~~~tikz\n\\draw (0,0)--(1,2);\n~~~');
    expect(requests.single.source.trim(), r'\draw (0,0)--(1,2);');
  });

  testWidgets(
      'mhchem never wraps units as reactions and complex drawings stay structured',
      (tester) async {
    for (final sample in [
      r'\pu{123 kJ}',
      r'2H2 + O2 ->[\pu{300 K}] 2H2O',
      r'\ce{Fe^3+ + e- -> Fe^2+}',
      '2H2 + O2 -> 2H2O'
    ]) {
      await tester.pumpWidget(host('~~~mhchem\n$sample\n~~~'));
      final tex = tester.widget<MathFormula>(find.byType(MathFormula)).tex;
      expect(tex, sample.startsWith('\\') ? sample : '\\ce{$sample}');
      expect(find.byType(MathSource), findsNothing);
    }
    await tester.pumpWidget(host('~~~chemfig\nC-C\n~~~'));
    expect(
        tester
            .widget<ScientificDiagram>(find.byType(ScientificDiagram))
            .language,
        'chemfig');
  });

  testWidgets('closed mhchem is native, complex TeX uses the science renderer',
      (tester) async {
    await tester.pumpWidget(host(r'$$\ce{2H2 + O2 -> 2H2O}$$'));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsOneWidget);
    expect(find.byType(MathSource), findsNothing);
    await tester.pumpWidget(host(r'$$\chemfig{C-C-OH}$$'));
    await tester.pump();
    expect(find.byType(ScientificDiagram), findsOneWidget);
  });

  test('fenced samples, incomplete emphasis and currency keep their meaning',
      () {
    const fence = '```md\n| a | b |\n|---|---|\n\$x\$\n```';
    expect(tableRanges(fence), isEmpty);
    expect(normalizeMath(fence), fence);
    expect(repairStreamingMarkdown('hello **world'), 'hello **world**');
    expect(normalizeMath(r'cost $5 and $10'), r'cost $5 and $10');
  });
  test('stream repair preserves blank-block boundaries and line endings', () {
    expect(
      repairStreamingMarkdown('head\n\nunfinished **open'),
      'head\n\nunfinished **open**',
    );
    expect(
      repairStreamingMarkdown('head\r\n \r\nunfinished **open'),
      'head\r\n \r\nunfinished **open**',
    );
    expect(
      repairStreamingMarkdown('head\n> \nunfinished **open'),
      'head\n> \nunfinished **open**',
    );
    expect(repairStreamingMarkdown('head\n\n'), 'head');
    expect(repairStreamingMarkdown('\nunfinished'), '\nunfinished');
    expect(repairStreamingMarkdown('head\n  '), 'head');
    expect(repairStreamingMarkdown('head\n\u00a0\nunfinished'),
        'head\n\u00a0\nunfinished');
    expect(repairStreamingMarkdown('head\n\ufeff\nunfinished'),
        'head\n\ufeff\nunfinished');
    expect(repairStreamingMarkdown('head\n\u000b\u000c\nunfinished'),
        'head\n\u000b\u000c\nunfinished');
  });
  test('an unmatched currency marker does not absorb a following list', () {
    const source = r'$5' + '\n- item';
    expect(normalizeMath(source, streaming: true), source);
    const prose = r'$5' + '\nThe price is lower-than-before.';
    expect(normalizeMath(prose, streaming: true), prose);
  });
  test('preview reattaches to an excerpt and advances the live sequence', () {
    final preview = LiveMarkdownPreview.fromExcerpt('start', 'end',
        sourceLength: 20000, initialUpdates: 71, lastSequence: 90);
    preview.append('🔵', sequence: 91);
    expect(preview.lastSequence, 91);
    expect(preview.displayFragments.last, 'end🔵');
    expect(preview.displayFragments.first, 'start');
    expect(preview.exceedsBudget, isTrue);
  });
  test('preview cadence does not downgrade equal-length Markdown early', () {
    final preview = LiveMarkdownPreview('');
    for (var i = 0; i < 100; i++) {
      preview.append('a', sequence: i);
    }
    expect(preview.length, 100);
    expect(preview.exceedsBudget, isFalse);
  });
  test('streaming cursor is opt-in for prepared source', () {
    final plain = ChatMarkdown.prepareSource('hello', streaming: true);
    expect(plain, isNot(contains('\uE000')));
    final withCursor = ChatMarkdown.prepareSource(
      'hello',
      streaming: true,
      showCursor: true,
    );
    expect(withCursor, contains('\uE000'));
  });
  testWidgets('streaming Markdown table renders one breathing cursor', (
    tester,
  ) async {
    await tester.pumpWidget(host('| A |\n|---|\n| B |', streaming: true));
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_StreamingCursor',
      ),
      findsOneWidget,
    );
    final cursor = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_StreamingCursor',
    );
    expect(
      tester.getRect(cursor).bottom,
      lessThan(tester.getRect(find.byIcon(Icons.copy)).top),
    );
  });
  testWidgets('open streaming code keeps the cursor outside copied source', (
    tester,
  ) async {
    await tester.pumpWidget(
      host('```dart\nfinal answer = 42;', streaming: true),
    );
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_StreamingCursor',
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<GptMarkdown>(find.byType(GptMarkdown)).data,
      isNot(contains('\uE000')),
    );
  });
  testWidgets('pending display math keeps the cursor outside its source', (
    tester,
  ) async {
    await tester.pumpWidget(host(r'$$x+1', streaming: true));
    await tester.pump();
    expect(find.byType(MathSource), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_StreamingCursor',
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<GptMarkdown>(find.byType(GptMarkdown)).data,
      isNot(contains('\uE000')),
    );
  });
  testWidgets('unchanged Markdown reuses its parsed child', (tester) async {
    await tester.pumpWidget(host('stable reply'));
    final first = tester.widget<GptMarkdown>(find.byType(GptMarkdown));
    await tester.pumpWidget(host('stable reply'));
    final second = tester.widget<GptMarkdown>(find.byType(GptMarkdown));
    expect(identical(first, second), isTrue);
  });
  testWidgets('preview copy sends literal Markdown to system clipboard',
      (tester) async {
    await tester.pumpWidget(host('test'));
    copySource(tester.element(find.byType(ChatMarkdown)), r'**a** \[x\]');
    await tester.pumpAndSettle();
    expect(copied.last, r'**a** \[x\]');
  });

  Future<void> copyTouch(WidgetTester tester, Finder target) async {
    await tester.longPress(target);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy').last);
    await tester.pumpAndSettle();
  }

  testWidgets('identifiers do not shift adjacent formula source',
      (tester) async {
    await tester.pumpWidget(host(r'a_b_c $x$ $y$'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula).first);
    expect(copied.last, r'$x$');
  });
  testWidgets('pending display copy includes opening delimiters',
      (tester) async {
    await tester
        .pumpWidget(host('intro\n\n' + r'$$\frac{1}{', streaming: true));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathSource));
    expect(copied.last, r'$$\frac{1}{');
  });
  testWidgets('a live excerpt selects all the original source', (tester) async {
    final raw = 'first ' + ('a\n' * 8600) + ' last';
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: ChatMarkdown(data: raw, incremental: true)))));
    await tester.pumpAndSettle();
    await tester.longPressAt(const Offset(14, 8));
    await tester.pumpAndSettle();
    await ctrl(tester, LogicalKeyboardKey.keyA);
    await ctrl(tester, LogicalKeyboardKey.keyC);
    expect(copied.last.length, raw.length);
    expect(copied.last, raw);
  });
  testWidgets('search keeps table order and image and link destinations intact',
      (tester) async {
    const source =
        'word [label](https://word.test)\n\n| Header |\n| --- |\n| word |\n\nword ![icon](assets/images/tray_icon.png)';
    for (final i in [0, 1, 2]) {
      await tester.pumpWidget(
          host(source, search: (query: 'word', start: 0, current: i)));
      await tester.pumpAndSettle();
      expect(
          tester.widgetList<GptMarkdown>(find.byType(GptMarkdown)).first.data,
          contains('[label](https://word.test)'));
      final active =
          tester.widgetList<RichText>(find.bySubtype<RichText>()).expand((t) {
        final found = <String>[];
        t.text.visitChildren((span) {
          if (span.style?.backgroundColor == Colors.orangeAccent)
            found.add(t.text.toPlainText());
          return true;
        });
        return found;
      });
      expect(active, hasLength(1));
      expect(active.single, ['word label', 'word', 'word \uFFFC'][i]);
    }
    await tester.pumpWidget(
        host(source, search: (query: 'tray', start: 0, current: 0)));
    await tester.pumpAndSettle();
    final image = tester.widget<Image>(find.byType(Image).first);
    expect(
        (image.image as AssetImage).assetName, 'assets/images/tray_icon.png');
  });
  testWidgets('closing heading hashes are silent for search and selection',
      (tester) async {
    const s = '## Title ######\n\nC# ' + r'$x$ \(x\)';
    await tester.pumpWidget(host(s));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula).first);
    expect(copied.last, r'$x$');
    expect(SourceProjection(s, search: true).matches('#').single.start,
        s.indexOf('C#') + 1);
  });
  test('angle links retain delimiters only for full labels', () {
    final doc = SourceProjection('See <https://word.org> here');
    expect(doc.selected(4, 'https://word.org'), '<https://word.org>');
    expect(doc.selected(12, 'word'), 'word');
  });
  testWidgets('missing image preserves the alt label', (tester) async {
    await tester.pumpWidget(host('![Circuit connections](missing.png)'));
    await tester.pumpAndSettle();
    expect(find.text('Circuit connections'), findsOneWidget);
    expect(find.bySemanticsLabel('Circuit connections'), findsOneWidget);
  });
  testWidgets('same unfinished science fence finalizes', (tester) async {
    for (final streaming in [true, false]) {
      await tester.pumpWidget(host('```smiles\nCCO', streaming: streaming));
      await tester.pump(const Duration(seconds: 21));
      expect(
          tester
              .widget<ScientificDiagram>(find.byType(ScientificDiagram))
              .streaming,
          streaming);
    }
  });
  testWidgets('URL-only highlights refresh in place', (tester) async {
    const s = 'https://word.org https://word.org';
    await tester.pumpWidget(host(s));
    for (final current in [0, 1]) {
      await tester.pumpWidget(
          host(s, search: (query: 'word', start: 0, current: current)));
      await tester.pumpAndSettle();
      final parts = <Color?>[];
      for (final t in tester.widgetList<RichText>(find.bySubtype<RichText>())) {
        t.text.visitChildren((s) {
          if (s is TextSpan && s.text == 'word')
            parts.add(s.style?.backgroundColor);
          return true;
        });
      }
      expect(
          parts,
          current == 0
              ? [Colors.orangeAccent, Colors.yellow]
              : [Colors.yellow, Colors.orangeAccent]);
    }
  });
  testWidgets('same-line triple backticks leave following blocks intact',
      (tester) async {
    const s = '```abc```\n\n' + r'$x$' + '\n\n| A |\n|---|\n| y |';
    await tester.pumpWidget(host(s));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, r'$x$');
  });
  testWidgets('trimmed padding does not shift duplicate formula',
      (tester) async {
    await tester.pumpWidget(host(r'  $x$ \(x\) end'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula).last);
    expect(copied.last, r'\(x\)');
  });
  testWidgets('dollar tokens in image and link targets are literal',
      (tester) async {
    const uri = r'https://example.org/$token$.png';
    const s =
        r'![chart](https://example.org/$token$.png) [formula $x$](https://example.org/$token$.png)';
    await tester.pumpWidget(host(s));
    final image = tester.widget<Image>(find.byType(Image).first);
    expect((image.image as NetworkImage).url, uri);
    expect(tester.widget<GptMarkdown>(find.byType(GptMarkdown)).data,
        contains(r'[formula \(x\)](' + uri + ')'));
    expect(find.byType(MathFormula), findsOneWidget);
  });
  testWidgets('streamed inequality leaves trailing prose', (tester) async {
    await tester.pumpWidget(host(r'If $x<y$ then continue', streaming: true));
    expect(find.byType(MathFormula), findsOneWidget);
    expect(find.textContaining('then continue', findRichText: true),
        findsOneWidget);
  });
  testWidgets('earlier paragraphs survive 65 append events', (tester) async {
    final preview = LiveMarkdownPreview(r'$x$' + '\n\n');
    for (int i = 0; i < 65; i++) {
      preview.append('a');
    }
    await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
                body: ChatMarkdown(
                    data: '', livePreview: preview, streaming: true)))));
    await tester.pumpAndSettle();
    expect(preview.exceedsBudget, isFalse);
    expect(find.byType(GptMarkdown), findsOneWidget);
    expect(find.byType(MathFormula), findsOneWidget);
  });
  test('preview prefix stays contiguous when it splits an emoji', () {
    final a = 'a' * 8191;
    final preview = LiveMarkdownPreview(a + '😀')..append('b' * 8192);
    expect(preview.displayFragments.first, a);
  });
  testWidgets('continuation indent keeps repeated formula offsets',
      (tester) async {
    await tester.pumpWidget(host('first\n' + r'  $x$ \(x\)'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula).last);
    expect(copied.last, r'\(x\)');
  });
  testWidgets('URL underscores keep repeated formula offsets', (tester) async {
    await tester.pumpWidget(host(r'https://example.org/_abc_/doc $x$ \(x\)'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula).first);
    expect(copied.last, r'$x$');
  });
  testWidgets('search in a parenthesized URL preserves its tap destination',
      (tester) async {
    const url = 'https://example.org/wiki/Function_(mathematics)';
    String? opened;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      opened = call.arguments['url'] as String?;
      return true;
    });
    await tester.pumpWidget(
        host(url, search: (query: 'mathematics', start: 0, current: 0)));
    await tester.pumpAndSettle();
    final p = tester.renderObject<RenderParagraph>(find
        .byWidgetPredicate((w) =>
            w is RichText && w.text.toPlainText().contains('mathematics'))
        .last);
    final start = p.text.toPlainText().indexOf('mathematics');
    final box = p
        .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: start + 2))
        .first
        .toRect();
    await tester.tapAt(p.localToGlobal(box.center));
    await tester.pump();
    expect(opened, url);
  });
  testWidgets('www dollar tokens preserve their tap destination',
      (tester) async {
    const url = r'www.example.org/$x$.png';
    String? opened;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      opened = call.arguments['url'] as String?;
      return true;
    });
    for (final search in [false, true]) {
      opened = null;
      await tester.pumpWidget(host(url,
          search: search ? (query: 'png', start: 0, current: 0) : null));
      await tester.pumpAndSettle();
      final p = tester.renderObject<RenderParagraph>(find
          .byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText().contains('png'))
          .last);
      final start = p.text.toPlainText().indexOf('png');
      final box = p
          .getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: start + 2))
          .first
          .toRect();
      await tester.tapAt(p.localToGlobal(box.center));
      await tester.pump();
      expect(opened, 'http://' + url);
    }
  });
  testWidgets('checkboxes preserve repeated formula offsets', (tester) async {
    for (final marker in ['[ ]', '[x]', '(x)', '( )']) {
      await tester.pumpWidget(host('- $marker ' + r'$x$ \(x\) end'));
      await tester.pumpAndSettle();
      await copyTouch(tester, find.byType(MathFormula).last);
      expect(copied.last, r'\(x\)');
    }
  });
  for (final first in [r'$5', r'$5/kg', 'https://example.org']) {
    testWidgets('compact formula cell after $first stays separate',
        (tester) async {
      final row = '|$first|' + r'$x$|';
      await tester.pumpWidget(host('|A|Math|\n|---|---|\n' + row));
      await tester.pumpAndSettle();
      expect(find.byType(Table), findsOneWidget);
      expect(find.textContaining(first, findRichText: true), findsWidgets);
      expect(find.byType(MathFormula), findsOneWidget);
      await copyTouch(tester, find.byType(MathFormula));
      expect(copied.last, r'$x$');
      expect(splitCells(row), ['', first, r'$x$', '']);
    });
  }
  testWidgets('price and unit keep three compact table cells before math',
      (tester) async {
    const row = r'|$5|USD|$x$|';
    await tester.pumpWidget(host('|A|Unit|Math|\n|---|---|---|\n' + row));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$5', findRichText: true), findsWidgets);
    expect(find.textContaining('USD', findRichText: true), findsWidgets);
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, r'$x$');
    expect(splitCells(row), ['', r'$5', 'USD', r'$x$', '']);
    expect(splitCells(r'|$2|x|$|'), ['', r'$2|x|$', '']);
  });
  testWidgets(
      'adjacent absolute value and variable remain independent prose math',
      (tester) async {
    await tester.pumpWidget(host(r'$2|x|$，$y$'));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsNWidgets(2));
    await copyTouch(tester, find.byType(MathFormula).first);
    expect(copied.last, r'$2|x|$');
  });
  testWidgets('Chinese prose separates price and following formula',
      (tester) async {
    const raw = r'价格为$5，公式为$x+1$。';
    await tester
        .pumpWidget(host(raw, search: (query: '公式', start: 0, current: 0)));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$5，公式为', findRichText: true), findsWidgets);
    expect(ChatMarkdown.searchSource(raw), contains('公式为'));
    expect(find.byType(MathFormula), findsOneWidget);
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, r'$x+1$');
  });
  testWidgets('escaped parentheses remain in copied link destinations',
      (tester) async {
    const link = r'[guide](https://example.org/a\)b)';
    await tester.pumpWidget(host('See $link now'));
    await tester.pumpAndSettle();
    await copyTouch(
        tester, find.textContaining('See guide now', findRichText: true).last);
    expect(copied.last, link);
    const withMath = r'[guide](https://example.org/a\)b$x$)';
    expect(normalizeMath(withMath), withMath);
  });
  testWidgets('interval punctuation leaves the next formula visible',
      (tester) async {
    const raw = r'For x in [0,1]: $x^2$ is bounded.';
    await tester.pumpWidget(host(raw));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsOneWidget);
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, r'$x^2$');
    const reference = r'[site]: /path/$x$';
    expect(normalizeMath(reference), reference);
  });
  testWidgets('empty adjacent link stays outside formula copy', (tester) async {
    await tester.pumpWidget(host(r'before $x$[](https://example.org) after'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, r'$x$');
  });
  testWidgets('absolute value in a setext heading is not a table',
      (tester) async {
    await tester.pumpWidget(host('Intro\n\n' + r'$|x|$' + '\n---\n\nTail'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen), findsNothing);
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, r'$|x|$');
  });
  testWidgets('emphasis after price leaves the next formula visible',
      (tester) async {
    await tester.pumpWidget(host(r'Cost $5 and **$x$** today'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining(r'Cost $5 and ', findRichText: true), findsWidgets);
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, r'**$x$**');
  });
  testWidgets('completed rows remain while a mixed pipe table streams',
      (tester) async {
    const grid = 'A | B\n--- | ---\n| 1 | 2 |';
    for (final suffix in ['', '\n| 3 | 4 |']) {
      await tester.pumpWidget(host(grid + suffix, streaming: true));
      await tester.pumpAndSettle();
      expect(find.byType(Table), findsOneWidget);
      expect(find.textContaining('2', findRichText: true), findsWidgets);
      if (suffix.isNotEmpty)
        expect(find.textContaining('4', findRichText: true), findsWidgets);
    }
  });
  testWidgets('formula semantics expose selection and dismissal',
      (tester) async {
    await tester.pumpWidget(host(r'Before $x$ after'));
    await tester.pumpAndSettle();
    Tristate selected() => tester
        .getSemantics(find.byType(SourceAtom))
        .getSemanticsData()
        .flagsCollection
        .isSelected;
    await tester.longPress(find.byType(MathFormula));
    await tester.pumpAndSettle();
    expect(selected(), Tristate.isTrue);
    await tester.tap(find.text('Copy').last);
    await tester.pumpAndSettle();
    expect(selected(), Tristate.isFalse);
  });
  testWidgets('HTML attributes retain literal dollar paths and labels',
      (tester) async {
    const raw = r'<img src="assets/$x$.png" alt="Plot"> then $x$';
    await tester.pumpWidget(host(raw));
    await tester.pumpAndSettle();
    expect(find.text('Plot'), findsOneWidget);
    expect(find.byType(MathFormula), findsOneWidget);
    expect(normalizeMath(raw), contains(r'assets/$x$.png'));
  });
  testWidgets('pipe literals stay inside table math and code', (tester) async {
    const raw = r'| $|y|$ | `a|b` |' + '\n|---|---|\n' + r'| $|x|$ | z |';
    await tester.pumpWidget(host(raw));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    await copyTouch(tester, find.byType(MathFormula).last);
    expect(copied.last, r'$|x|$');
  });
  test('partial label boundaries omit unselected syntax', () {
    final link = SourceProjection('See [guide](https://example.org) now');
    expect(link.slice(6, 13), 'ide now');
    expect(link.slice(0, 7), 'See gui');
    expect(SourceProjection('See [a **bold**](url) now').slice(6, 14),
        '**bold** now');
    expect(SourceProjection('**bold** after').slice(2, 10), 'ld after');
    expect(
        SourceProjection('See **bold** after').slice(4, 14), '**bold** after');
  });
  test('option syntax is excluded from the search index', () {
    expect(ChatMarkdown.searchSource('(x) done\n\nx'), 'done\n\nx');
    expect(ChatMarkdown.searchSource('- [x] done\n\nx'), '- done\n\nx');
  });
  testWidgets('quoted repeated formulas retain source order', (tester) async {
    for (final prefix in ['> a\n> b\n> c\n> ', 'prefix <!-- invisible --> ']) {
      await tester.pumpWidget(host(prefix + r'$x$ \(x\)'));
      await tester.pumpAndSettle();
      await copyTouch(tester, find.byType(MathFormula).first);
      expect(copied.last, r'$x$');
      await copyTouch(tester, find.byType(MathFormula).last);
      expect(copied.last, r'\(x\)');
    }
  });
  testWidgets('angle label in shortcut references avoids overlapping edits',
      (tester) async {
    const source =
        'See [<https://example.org>]\n\n[<https://example.org>]: https://target.org';
    await tester.pumpWidget(
        host(source, search: (query: 'example', start: 0, current: 0)));
    expect(tester.takeException(), isNull);
  });
  testWidgets('comment delimiters never consume the visible display',
      (tester) async {
    const raw = r'<!-- $$ -->' + '\n\n' + r'$$x$$';
    for (final live in [true, false]) {
      await tester.pumpWidget(host(raw, streaming: live));
      await tester.pumpAndSettle();
      expect(find.byType(MathFormula), findsOneWidget);
      await copyTouch(tester, find.byType(MathFormula));
      // This is the entire visible message, so preserve its original source.
      expect(copied.last, raw);
      await tester.pumpWidget(host(raw + '\n\nTail', streaming: live));
      await tester.pumpAndSettle();
      await copyTouch(tester, find.byType(MathFormula));
      expect(copied.last, r'$$x$$');
    }
  });
  testWidgets('HTML code and comments protect literal table rows',
      (tester) async {
    const grid = '| A |\n|---|\n| B |';
    await tester.pumpWidget(host('<pre><code>\n$grid\n</code></pre>'));
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsNothing);
    await tester.tap(find.byIcon(Icons.copy));
    await tester.pump();
    expect(copied.last.trim(), grid);
    await tester.pumpWidget(host('<!--\n$grid\n-->\n\nvisible'));
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsNothing);
    expect(find.textContaining('| B |', findRichText: true), findsNothing);
    expect(find.textContaining('visible', findRichText: true), findsWidgets);
  });
  testWidgets('HTML comments cannot supply visible formula source',
      (tester) async {
    await tester.pumpWidget(host(r'A <!-- $x$ --> \(x\) B'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, r'\(x\)');
  });
  testWidgets('multiline math and single-dollar environments render and copy',
      (tester) async {
    const multiline = r'$x +' + '\n' + r'y$';
    const structured = r'$\begin{aligned}' +
        '\n' +
        'x&=1\\' +
        '\n' +
        r'y&=2' +
        '\n' +
        r'\end{aligned}$';
    const matrix = r'\begin{matrix}a&b\\c&d\end{matrix}';
    const scenario = r'$\begin{cases}' +
        '\n' +
        r'2v_{\text{甲}}=v_{\text{乙}}' +
        '\\' +
        '\n' +
        r'v_{\text{甲}}+v_{\text{乙}}=v_0' +
        '\n' +
        r'\end{cases}$';

    for (final source in [
      multiline,
      r'$x +' + '\r\n' + r'y$',
      r'\(x +' + '\n' + r'y\)',
      r'\[x +' + '\n' + r'y\]',
      r'$$x +' + '\n' + r'y$$',
    ]) {
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();
      expect(find.byType(MathFormula), findsOneWidget, reason: source);
      expect(find.byType(MathSource), findsNothing, reason: source);
      await copyTouch(tester, find.byType(MathFormula));
      expect(copied.last, source);
    }

    await tester.pumpWidget(host('$structured\n$matrix\n$scenario'));
    await tester.pumpAndSettle();
    final formulas = tester.widgetList<MathFormula>(find.byType(MathFormula));
    expect(formulas, hasLength(3));
    expect(formulas.every((formula) => formula.display), isTrue);
    expect(find.byType(MathSource), findsNothing);
    expect(formulas.first.tex, contains('x&=1\\\\\n'));
    for (var i = 0; i < formulas.length; i++) {
      await copyTouch(tester, find.byType(MathFormula).at(i));
    }
    expect(copied.sublist(copied.length - 3), [structured, matrix, scenario]);
    expect(normalizeMath(r'$$x' + '\n' + r'y$$'), contains(r'\['));
    expect(normalizeMath(r'\(x' + '\n' + r'y\)'), contains(r'\('));
    expect(normalizeMath(r'$\begin{cases}x=1\\', streaming: true),
        contains(pendingMathLanguage));
    expect(normalizeMath(r'$x +' + '\n' + 'y', streaming: true),
        contains(pendingMathLanguage));
    expect(normalizeMath(r'\(x +' + '\n' + 'y', streaming: true),
        contains(pendingMathLanguage));
    const invalidStreamingOpen = r'$ \begin{cases} note';
    expect(normalizeMath(invalidStreamingOpen, streaming: true),
        invalidStreamingOpen);
    const invalidMatchedEnv = r'\(\begin{cases} note\)';
    expect(normalizeMath(invalidMatchedEnv), invalidMatchedEnv);
    expect(normalizeMath(r'$x$ \frac{1}', streaming: true), r'\(x\) \frac{1}');
    expect(normalizeMath(r'$5 and $10' + '\n' + 'price', streaming: true),
        isNot(contains(pendingMathLanguage)));
    const fenced = r'$x' + '\n' + '```' + '\n' + r'y$' + '\n' + '```';
    expect(normalizeMath(fenced), fenced);
  });

  test('math delimiters stop at backtick and tilde fences', () {
    for (final fence in ['```', '~~~']) {
      for (final source in [
        r'$x +' + '\n' + fence + '\n' + r'y$' + '\n' + fence,
        r'$$x +' + '\n' + fence + '\n' + r'y$$' + '\n' + fence,
        r'\(x +' + '\n' + fence + '\n' + r'y\)' + '\n' + fence,
        r'\[x +' + '\n' + fence + '\n' + r'y\]' + '\n' + fence,
        r'\begin{align}' +
            '\n' +
            r'x&=1' +
            '\n' +
            fence +
            '\n' +
            r'y&=2' +
            '\n' +
            r'\end{align}' +
            '\n' +
            fence,
      ]) {
        expect(normalizeMath(source, streaming: true), source, reason: source);
      }
    }
  });

  testWidgets('display environments stay math and copy original syntax',
      (tester) async {
    final rowBreakCases = [
      r'\begin{gather}x=1' + '\\' + '\n' + r'y=2\end{gather}',
      r'\begin{flalign}x&=1' + '\\' + '\n' + r'y&=2\end{flalign}',
      r'\begin{matrix}a&b' + '\\' + '\n' + r'c&d\end{matrix}',
    ];
    for (final source in rowBreakCases) {
      expect(normalizeMath(source), contains('\\\\\n'));
    }
    for (final raw in [
      r'\begin{equation}x=1\end{equation}',
      r'\begin{align}x&=1\\y&=2\end{align}',
      r'\begin{gather}x=1\\y=2\end{gather}',
      ...rowBreakCases,
    ]) {
      await tester.pumpWidget(
          host(raw + '\n\nx', search: (query: 'x', start: 0, current: 0)));
      await tester.pumpAndSettle();
      expect(find.byType(MathFormula), findsOneWidget);
      expect(find.byType(MathSource), findsNothing);
      await copyTouch(tester, find.byType(MathFormula));
      expect(copied.last, raw);
      expect(normalizeMath('`' + raw + '`'), '`' + raw + '`');
    }
  });
  testWidgets(
      'indented math fence copies its full source without trailing prose',
      (tester) async {
    const fence = '  ```math\nx+1\n```';
    await tester.pumpWidget(host(fence + '\n\nTail'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, fence);
  });
  test('long unmatched emphasis keeps the trailing styled run and formula', () {
    final raw = '*word ' * 5000 + '**end** ' + r'$x$';
    final timer = Stopwatch()..start();
    final doc = SourceProjection(raw);
    final last = doc.plain.length;
    expect(doc.slice(last - 5, last), '**end** ' + r'$x$');
    expect(timer.elapsed, lessThan(const Duration(seconds: 2)));
  });
  test('multiplication inside strong emphasis retains full source', () {
    final doc = SourceProjection('A **2*3** B');
    expect(doc.selected(2, '2*3'), '**2*3**');
    expect(doc.matches('3').single.start, 6);
  });
  test('hidden comments use the same search boundaries as projected text', () {
    const s = 'foo<!-- note -->bar foobar';
    expect(ChatMarkdown.searchSource(s), 'foo\n\nbar foobar');
    expect(SourceProjection(s, search: true).matches('foobar').single.start,
        s.lastIndexOf('foobar'));
  });
  testWidgets('blank lines and indentation inside display math stay atomic',
      (tester) async {
    const formula = r'$$' + '\n\n    x^2 + y^2\n' + r'$$';
    final prefix = formula.substring(0, formula.length - 3);
    await tester.pumpWidget(host('Intro\n\n' + prefix, streaming: true));
    await tester.pumpAndSettle();
    expect(find.byType(MathSource), findsOneWidget);
    await copyTouch(tester, find.byType(MathSource));
    expect(copied.last, prefix);
    await tester.pumpWidget(host('Intro\n\n' + formula + '\n\nTail'));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsOneWidget);
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, formula);
  });
  testWidgets('multiline display math keeps suffix text', (tester) async {
    for (final s in [
      r'\begin{equation}' + '\nx=1\n' + r'\end{equation} Therefore',
      r'$$' + '\nx=1\n' + r'$$ Therefore',
      r'\[' + '\nx=1\n' + r'\] Therefore'
    ]) {
      await tester.pumpWidget(host(s));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('Therefore', findRichText: true), findsWidgets);
      expect(find.byType(MathFormula), findsOneWidget);
    }
  });
  testWidgets('repeated words after display math keep the correct emphasis',
      (tester) async {
    await tester.pumpWidget(host('a\n' + r'$$x$$' + '\n**one** one tail'));
    await tester.pumpAndSettle();
    for (final index in [0, 1]) {
      final p = tester.renderObject<RenderParagraph>(find
          .byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText().contains('one tail'))
          .last);
      final start = p.text.toPlainText().indexOf('one') + index * 4;
      final box = p
          .getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: start + 3))
          .first
          .toRect();
      await tester.longPressAt(p.localToGlobal(box.center));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy').last);
      await tester.pumpAndSettle();
      expect(copied.last, index == 0 ? '**one**' : 'one');
    }
  });
  testWidgets('duplicate image sources keep distinct labels', (tester) async {
    await tester.pumpWidget(host('![Front](missing.png) ![Back](missing.png)'));
    await tester.pumpAndSettle();
    expect(find.text('Front'), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
    await tester.tap(find.text('Front'));
    await tester.pumpAndSettle();
    expect(find.text('Front'), findsNWidgets(2));
  });
  testWidgets('search escaped pipe retains table cells', (tester) async {
    const s = '| A | B |\n|---|---|\n' + r'| left\|right | end |';
    await tester
        .pumpWidget(host(s, search: (query: '|', start: 0, current: 0)));
    await tester.pumpAndSettle();
    expect(find.textContaining('left|right', findRichText: true), findsWidgets);
    expect(find.textContaining('end', findRichText: true), findsWidgets);
    final highlighted = <String>[];
    for (final t in tester.widgetList<RichText>(find.bySubtype<RichText>())) {
      t.text.visitChildren((s) {
        if (s is TextSpan && s.style?.backgroundColor == Colors.orangeAccent)
          highlighted.add(s.text ?? '');
        return true;
      });
    }
    expect(highlighted, ['|']);
  });
  test('inline HTML retains selected tags and skips hidden punctuation', () {
    const s = 'A <b>bold</b> B';
    final doc = SourceProjection(s);
    expect(doc.selected(2, 'bold'), '<b>bold</b>');
    expect(doc.selected(2, 'bol'), 'bol');
    expect(SourceProjection(s, search: true).matches('b').length, 2);
    expect(ChatMarkdown.searchSource(s), isNot(contains('<b>')));
  });
  testWidgets('untrusted image dimensions stay finite', (tester) async {
    await tester.pumpWidget(
        host('<img src="assets/images/tray_icon.png" height="Infinity">'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(Image)).height, isPositive);
    expect(tester.getSize(find.byType(Image)).height.isFinite, isTrue);
  });
  testWidgets('appending a second image retains distinct alt labels',
      (tester) async {
    const front = '![Front](missing.png)';
    await tester.pumpWidget(host(front, streaming: true));
    await tester.pumpAndSettle();
    await tester
        .pumpWidget(host('$front\n\n![Back](missing.png)', streaming: true));
    await tester.pumpAndSettle();
    expect(find.text('Front'), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
  });
  testWidgets(
      'partial search of a two-character entity preserves its other character',
      (tester) async {
    for (final query in ['', 'f', 'j']) {
      await tester.pumpWidget(host('f &fjlig;',
          search: query.isEmpty ? null : (query: query, start: 0, current: 0)));
      await tester.pumpAndSettle();
      expect(find.textContaining('f fj', findRichText: true), findsWidgets);
    }
  });
  testWidgets('escaped dollar at display end preserves the next formula',
      (tester) async {
    const formula = r'$$5\$$$';
    await tester.pumpWidget(host(formula, streaming: true));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsOneWidget);
    await tester.pumpWidget(host(formula + '\n\n' + r'$$x$$', streaming: true));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsNWidgets(2));
    await copyTouch(tester, find.byType(MathFormula).first);
    expect(copied.last, formula);
  });
  for (final (format, body) in [
    (
      'markdown',
      '[![badge](assets/images/tray_icon.png)](https://example.org)'
    ),
    (
      'html',
      '<a href="https://example.org"><img src="assets/images/tray_icon.png" alt="badge"></a>'
    ),
  ]) {
    testWidgets('$format linked image taps follow the enclosing destination',
        (tester) async {
      String? opened;
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        opened = call.arguments['url'] as String?;
        return true;
      });
      await tester.pumpWidget(host(body));
      await tester.pumpAndSettle();
      final image = find.byType(Image).first;
      await tester.runAsync(() => precacheImage(
          tester.widget<Image>(image).image, tester.element(image)));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Image).first);
      await tester.pumpAndSettle();
      expect(opened, 'https://example.org');
      expect(find.byType(InteractiveViewer), findsNothing);
      opened = null;
      Focus.of(tester.element(find.byType(Image).first)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, 'https://example.org');
      expect(find.byType(InteractiveViewer), findsNothing);
    });
  }
  testWidgets('Enter activates a standalone image with an empty label',
      (tester) async {
    await tester.pumpWidget(host('![](assets/images/tray_icon.png)'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      if (Focus.of(tester.element(find.byType(Image).first)).hasPrimaryFocus)
        break;
    }
    final focusRing = find.ancestor(
        of: find.byType(Image).first,
        matching: find.byWidgetPredicate((w) =>
            w is DecoratedBox &&
            w.position == DecorationPosition.foreground &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).border != null));
    expect(focusRing, findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });
  test('reference around a linked image retains its source and destination',
      () {
    const image = '[![badge](missing.png)][docs]';
    const s = 'See $image here\n\n[docs]: https://example.org';
    final projection = SourceProjection(s);
    expect(projection.selected(4, '\uFFFC'), image);
    expect(projection.imageLabels['missing.png']!.single.target,
        'https://example.org');
  });
  testWidgets('linked image failure shows label and maps to original source',
      (tester) async {
    const image = '[![badge](missing.png)](https://example.org)';
    const s = 'See $image here';
    await tester.pumpWidget(host(s));
    await tester.pumpAndSettle();
    expect(find.text('badge'), findsOneWidget);
    expect(SourceProjection(s).selected(4, '\uFFFC'), image);
    expect(SourceProjection(s, search: true).matches('example'), isEmpty);
  });
  testWidgets('asset image taps open a zoomable preview', (tester) async {
    await tester.pumpWidget(host('![asset](assets/images/tray_icon.png)'));
    await tester.pumpAndSettle();
    final image = find.byType(Image).first;
    await tester.runAsync(() => precacheImage(
        tester.widget<Image>(image).image, tester.element(image)));
    await tester.pumpAndSettle();
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });
  testWidgets('language-prefixed Mermaid remains a diagram', (tester) async {
    await tester.pumpWidget(host('```language-mermaid\ngraph TD\nA-->B\n```'));
    await tester.pump();
    expect(find.byType(MermaidRenderWidget), findsOneWidget);
  });

  testWidgets('decoded entities preserve selection of the next formula',
      (tester) async {
    await tester.pumpWidget(host(r'&amp; $x$ $y$'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula).last);
    expect(copied.last, r'$y$');
  });
  testWidgets('searching punctuation keeps the table intact', (tester) async {
    const source = 'A-B\n\n| X | Y |\n|---|---|\n| x | y |';
    await tester
        .pumpWidget(host(source, search: (query: '-', start: 0, current: 0)));
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsOneWidget);
    expect(tester.widgetList<GptMarkdown>(find.byType(GptMarkdown)).last.data,
        contains('|---|---|'));
  });
  testWidgets('wide inline math scrolls in a narrow table cell',
      (tester) async {
    final tex = r'$' + ('a+' * 30) + r'x$';
    await tester.pumpWidget(
        host('row\n\n| Header | Other |\n|---|---|\n| $tex | end |'));
    await tester.pumpAndSettle();
    final scroll = find.descendant(
        of: find.byType(MathFormula), matching: find.byType(Scrollable));
    expect(scroll, findsOneWidget);
    final position = tester.state<ScrollableState>(scroll).position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(position.viewportDimension, lessThanOrEqualTo(260));
    expect(tester.takeException(), isNull);
  });

  test('outer emphasis closing a nested italic run keeps both markers', () {
    const input = 'before **bold *inner*** after';
    final projection = SourceProjection(input);
    expect(projection.plain, 'before bold inner after');
    expect(projection.selected(7, 'bold inner'), '**bold *inner***');
    expect(projection.selected(12, 'inner'), '*inner*');
    expect(projection.selected(13, 'nn'), 'nn');
    expect(SourceProjection('before *italic **bold*** after').plain,
        'before italic bold after');
  });
  testWidgets(
      'search marks decoded entities and visible bare URLs without splitting links',
      (tester) async {
    for (final pair in [
      ('A &amp; B & C', '&'),
      ('See https://example.org, please,', ','),
      ('See <https://word.org> https://word.org', 'word'),
      ('person@example.org https://word.org word', 'word'),
      ('https://localhost https://word.org word', 'word'),
      ('# https://other.org\n\nhttps://word.org word', 'word'),
      ('https://word.org word', 'word')
    ]) {
      for (final current in [0, 1]) {
        await tester.pumpWidget(host(pair.$1,
            search: (query: pair.$2, start: 0, current: current)));
        await tester.pumpAndSettle();
        final matches = <Color?>[];
        for (final t
            in tester.widgetList<RichText>(find.bySubtype<RichText>())) {
          t.text.visitChildren((span) {
            if (span is TextSpan && span.text == pair.$2)
              matches.add(span.style?.backgroundColor);
            return true;
          });
        }
        expect(
            matches,
            current == 0
                ? [Colors.orangeAccent, Colors.yellow]
                : [Colors.yellow, Colors.orangeAccent]);
      }
    }
  });
  testWidgets(
      'table with CRLF retains controls and long pressing a cell formula selects just that formula',
      (tester) async {
    const raw = '| A | B | \r\n|---|---|\r\n| x | ' + r'$y^2$ |';
    await tester.pumpWidget(host(raw));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, r'$y^2$');
    await tester.tap(find.byIcon(Icons.copy));
    await tester.pump();
    expect(copied.last, raw);
  });
  testWidgets('keep selected incomplete formula when finalizing the reply',
      (tester) async {
    const raw = 'intro\n\n' + r'$$\frac{1}{';
    await tester.pumpWidget(host(raw, streaming: true));
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(MathSource));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(raw + r'2}$$'));
    await tester.pumpAndSettle();
    expect(find.byType(MathSource), findsOneWidget);
    await tester.tap(find.text('Copy').last);
    await tester.pumpAndSettle();
    expect(copied.last, r'$$\frac{1}{');
    expect(find.byType(MathFormula), findsOneWidget);
  });
  testWidgets('adjacent display blocks keep their own delimiters',
      (tester) async {
    await tester.pumpWidget(host(r'$$x$$' + '\n' + r'\[x\]'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula).last);
    expect(copied.last, r'\[x\]');
  });
  testWidgets('list continuations keep display math and diagram fences',
      (tester) async {
    const math = r'$$x^2$$';
    const fence = '    ```mermaid\n    graph TD\n    A-->B\n    ```';
    await tester.pumpWidget(host('1. Solve\n\n    $math\n\n2. Continue'));
    await tester.pumpAndSettle();
    expect(find.byType(MathFormula), findsOneWidget);
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, math);
    const text = '1. Solve\n\n$fence\n\n2. Continue';
    await tester.pumpWidget(host(text));
    await tester.pump();
    expect(find.byType(MermaidRenderWidget), findsOneWidget);
    final doc = SourceProjection(text);
    expect(doc.selected(doc.plain.lastIndexOf('\uFFFC'), '\uFFFC'), fence);
  });
  testWidgets('quote markers never shift current search highlights',
      (tester) async {
    const text = '>quote\n\nx > y';
    await tester
        .pumpWidget(host(text, search: (query: '>', start: 0, current: 0)));
    await tester.pumpAndSettle();
    expect(find.textContaining('>quote', findRichText: true), findsNothing);
    expect(SourceProjection(text, search: true).matches('>').single.start,
        text.lastIndexOf('>'));
    expect(SourceProjection('> - # title', search: true).matches('#'), isEmpty);
  });
  testWidgets('arithmetic with spaces remains selectable next to prices',
      (tester) async {
    for (final expr in [r'$2 - 1$', r'$1 / 2$', r'$3 * 4$']) {
      await tester.pumpWidget(host(r'$5 and $10, ' + expr));
      await tester.pumpAndSettle();
      expect(find.byType(MathFormula), findsOneWidget);
      await copyTouch(tester, find.byType(MathFormula));
      expect(copied.last, expr);
    }
  });
  for (final prefix in [
    'https://example.org&nbsp;',
    'mailto:?subject=Hello',
    'xmpp:chat'
  ]) {
    testWidgets('$prefix keeps active URL search on the real hit',
        (tester) async {
      await tester.pumpWidget(host('$prefix https://word.org',
          search: (query: 'word', start: 0, current: 0)));
      await tester.pumpAndSettle();
      final hits = <String?>[];
      for (final t in tester.widgetList<RichText>(find.bySubtype<RichText>())) {
        t.text.visitChildren((s) {
          if (s is TextSpan && s.style?.backgroundColor == Colors.orangeAccent)
            hits.add(s.text);
          return true;
        });
      }
      expect(hits, ['word']);
    });
  }
  testWidgets('appending a URL preserves the previous active highlight',
      (tester) async {
    for (final path in ['', '/path']) {
      await tester.pumpWidget(host('https://word.org\n\nhttps://word.org$path',
          streaming: true, search: (query: 'word', start: 0, current: 0)));
      await tester.pumpAndSettle();
      final colors = <Color?>[];
      for (final t in tester.widgetList<RichText>(find.bySubtype<RichText>())) {
        t.text.visitChildren((s) {
          if (s is TextSpan && s.text == 'word')
            colors.add(s.style?.backgroundColor);
          return true;
        });
      }
      expect(colors, [Colors.orangeAccent, Colors.yellow]);
    }
  });
  testWidgets('arithmetic symbols alone copy original dollar delimiters',
      (tester) async {
    for (final expr in [r'$+$', r'$$+$$']) {
      await tester.pumpWidget(host('Use ' + expr + ' here'));
      await tester.pumpAndSettle();
      expect(find.byType(MathFormula), findsOneWidget);
      expect(find.byType(MathSource), findsNothing);
      await copyTouch(tester, find.byType(MathFormula));
      expect(copied.last, expr);
    }
  });
  testWidgets('HTML code keeps literal dollar syntax for preview and copy',
      (tester) async {
    const code = r'echo $x$';
    await tester.pumpWidget(host('<pre><code>$code</code></pre>'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<CodeBlockSourceView>(find.byType(CodeBlockSourceView))
            .code
            .trim(),
        code);
    await tester.tap(find.byIcon(Icons.copy));
    await tester.pump();
    expect(copied.last.trim(), code);
    await tester.pumpWidget(host('Use <code>$code</code> here'));
    await tester.pumpAndSettle();
    expect(find.textContaining(code, findRichText: true), findsWidgets);
  });
  testWidgets('same math in two list items keeps its own delimiters',
      (tester) async {
    await tester.pumpWidget(host(r'- $x$' + '\n' + r'- \(x\)' + '\n- end'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula).last);
    expect(copied.last, r'\(x\)');
  });
  test('escaped punctuation keeps the styled run', () {
    final p = SourceProjection(r'before **a\!b** after');
    expect(p.selected(7, 'a!b'), r'**a\!b**');
  });
  testWidgets('shortcut search keeps the link', (tester) async {
    for (final suffix in ['', '[]']) {
      await tester.pumpWidget(host(
          'See [guide]$suffix here\n\n[guide]: https://example.org',
          search: (query: 'guide', start: 0, current: 0)));
      expect(find.textContaining('See guide here', findRichText: true),
          findsOneWidget);
    }
  });
  testWidgets('formula zoom is keyboard accessible', (tester) async {
    await tester.pumpWidget(host(r'abc $x+y$'));
    await tester.pumpAndSettle();
    final node = Focus.of(tester.element(find.byType(MathFormula)));
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  test('quoted fenced diagram retains container prefixes on copy', () {
    const diagram = '> ```mermaid\n> graph TD\n> A-->B\n> ```';
    final doc = SourceProjection('before\n\n$diagram\n\nafter');
    expect(doc.selected(6, '\uFFFC'), diagram);
  });
  test('padded and multiline code spans project normalized visible text', () {
    expect(
        SourceProjection('before ` foo ` after').selected(7, 'foo'), '` foo `');
    expect(SourceProjection('before ` foo\nbar ` after').selected(7, 'foo bar'),
        '` foo\nbar `');
  });
  test('a cross-paragraph match never consumes a real hit', () {
    final hit = SourceProjection('a\n\naa', search: true).matches('aa').single;
    expect(hit.start, 3);
    expect(hit.end, 5);
  });
  testWidgets('denied clipboard shows localized failure instead of success',
      (tester) async {
    await tester.pumpWidget(host('test'));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        throw PlatformException(code: 'clipboard_denied');
      return null;
    });
    final context = tester.element(find.byType(ChatMarkdown));
    copySource(context, 'raw');
    await tester.pumpAndSettle();
    expect(find.text(AppLocalizations.of(context)!.chatCopied), findsNothing);
    expect(find.textContaining('clipboard_denied'), findsOneWidget);
  });

  testWidgets('emphasis does not consume multiplication inside math or code',
      (tester) async {
    await tester.pumpWidget(host(r'A **$a*b$** B'));
    await tester.pumpAndSettle();
    await copyTouch(tester, find.byType(MathFormula));
    expect(copied.last, contains(r'$a*b$'));
    final projection = SourceProjection(r'A **`a*b` plus $x*y$** B');
    expect(projection.plain, 'A a*b plus \uFFFC B');
    expect(projection.selected(2, 'a*b'), '`a*b`');
  });
  test('divider punctuation cannot receive a search directive', () {
    for (final rule in ['---', '* * *', '___']) {
      final source = 'top\n\n$rule\n\nA' + rule[0] + 'B';
      final match =
          SourceProjection(source, search: true).matches(rule[0]).single;
      expect(match.start, source.length - 2);
    }
  });
  testWidgets('math and grid controls survive a preceding CRLF fence',
      (tester) async {
    const raw = '```text\r\nfoo\r\n```\r\n\r\n' +
        r'$x$' +
        '\r\n\r\n| a | b |\r\n|---|---|\r\n| 1 | 2 |';
    expect(normalizeMath(raw), contains(r'\(x\)'));
    expect(repairStreamingMarkdown('$raw\r\n\r\n**unfinished'),
        endsWith('**unfinished**'));
    expect(tableRanges(raw).length, 1);
    await tester.pumpWidget(host(raw));
    await tester.pump();
    expect(find.byType(MathFormula), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
  });
  testWidgets('rounded block selections follow the visible card corners',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: SelectionArea(
          child: ChatMarkdown(data: '```text\nhello\n```'),
        ),
      ),
    ));

    final atom = tester.widget<SourceAtom>(find.byType(SourceAtom).first);
    expect(atom.selectionBorderRadius, BorderRadius.circular(8));

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: SelectionArea(child: ChatMarkdown(data: r'$x$')),
      ),
    ));
    final formulaAtom =
        tester.widget<SourceAtom>(find.byType(SourceAtom).first);
    expect(formulaAtom.selectionBorderRadius, isNull);
  });
}
