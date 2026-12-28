import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/code_block_source_widget.dart';
import 'package:stroom/widgets/science/science_renderer.dart';
import 'package:stroom/widgets/science/scientific_diagram.dart';

const svg = '<svg viewBox="0 0 4 4"><circle cx="2" cy="2" r="1"/></svg>';
const request = (language: 'smiles', source: 'CO', dark: false);

void main() {
  test('serializes, coalesces, caches by theme and evicts oldest', () async {
    final calls = <ScienceRequest>[];
    final gate = Completer<void>();
    final renderer = ScienceRenderer(
      (job) async {
        calls.add(job);
        await gate.future;
        return {'svg': svg};
      },
      capacity: 1,
      maxPending: 2,
    );
    final first = renderer.render(request);
    final duplicate = renderer.render(request);
    final dark = renderer.render((
      language: 'smiles',
      source: 'CO',
      dark: true,
    ));
    await expectLater(
      renderer.render((language: 'smiles', source: 'O', dark: true)),
      throwsStateError,
    );
    expect(calls, [request]);
    gate.complete();
    expect(await first, await duplicate);
    await dark;
    await renderer.render(request);
    await renderer.render(request);
    expect(calls.map((job) => job.dark), [false, true, false]);
  });

  test(
    'invalid inputs, unsafe SVG and oversized images never enter cache',
    () async {
      int calls = 0;
      final renderer = ScienceRenderer((job) async {
        calls++;
        return {'svg': job.source};
      });
      for (final source in ['', 'a' * 8193]) {
        await expectLater(
          renderer.render((language: 'latex', source: source, dark: false)),
          throwsFormatException,
        );
      }
      await expectLater(
        renderer.render((language: 'html', source: 'x', dark: false)),
        throwsFormatException,
      );
      expect(calls, 0);
      for (final source in [
        '<svg><script/></svg>',
        '<svg><image href="https://example.org"/></svg>',
        'nope',
      ]) {
        await expectLater(
          renderer.render((language: 'tikz', source: source, dark: true)),
          throwsFormatException,
        );
      }
      expect(calls, 3);
    },
  );

  test('raster data URL is decoded and large dimensions rejected', () async {
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
    final bytes = base64Decode(png);
    final renderer = ScienceRenderer(
      (job) async => {
        'svg': svg,
        'png': 'data:image/png;base64,${base64Encode(bytes)}',
      },
    );
    final image = await renderer.render(request);
    expect(image.svg, svg);
    expect(image.png, orderedEquals(bytes));
    bytes[16] = 1;
    await expectLater(
      renderer.render((language: 'tikz', source: 'x', dark: false)),
      throwsFormatException,
    );
  });

  testWidgets('prefers paths and falls back for markers and masks', (
    tester,
  ) async {
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
    final renderer = ScienceRenderer(
      (job) async => {'svg': job.source, 'png': png},
    );
    for (final source in [svg, '<svg><marker/></svg>', '<svg><mask/></svg>']) {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: ScientificDiagram(
              language: 'tikz',
              source: source,
              streaming: false,
              renderer: renderer,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(SvgPicture),
        source == svg ? findsOneWidget : findsNothing,
      );
      expect(find.byType(Image), source == svg ? findsNothing : findsOneWidget);
    }
  });

  test('a timeout releases the queue for retry', () async {
    int calls = 0;
    final renderer = ScienceRenderer((job) async {
      if (++calls == 1) await Completer<void>().future;
      return {'svg': svg};
    }, timeout: const Duration(milliseconds: 10));
    await expectLater(
      renderer.render(request),
      throwsA(isA<TimeoutException>()),
    );
    expect((await renderer.render(request)).svg, svg);
  });

  testWidgets('unsupported block stays copyable at large text scale', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: const SizedBox(
              width: 280,
              child: ScientificDiagram(
                language: 'unsupported',
                source: 'display this',
                streaming: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.copy), findsOneWidget);
    expect(
      tester.widget<CodeBlockSourceView>(find.byType(CodeBlockSourceView)).code,
      'display this',
    );
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.refresh))
            .onPressed,
        isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('diagram language limits prevent dispatch and retry',
      (tester) async {
    var calls = 0;
    final renderer = ScienceRenderer((_) async {
      calls++;
      throw const FormatException();
    });
    for (final (language, input) in [
      ('smiles', 'O' * 257),
      ('tikz', 'A' * 8193),
    ]) {
      await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
              body: ScientificDiagram(
                  language: language,
                  source: input,
                  streaming: false,
                  renderer: renderer))));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(
          tester
              .widget<CodeBlockSourceView>(find.byType(CodeBlockSourceView))
              .code,
          input);
      expect(
          tester
              .widget<IconButton>(
                  find.widgetWithIcon(IconButton, Icons.refresh))
              .onPressed,
          isNull);
    }
  });
  testWidgets('permanent input rejection keeps source and disables retry',
      (tester) async {
    final renderer = ScienceRenderer((_) async => {'unsupported': true});
    await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
            body: ScientificDiagram(
                language: 'smiles',
                source: 'C C',
                streaming: false,
                renderer: renderer))));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<CodeBlockSourceView>(find.byType(CodeBlockSourceView))
            .code,
        'C C');
    expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.refresh))
            .onPressed,
        isNull);
  });
  testWidgets('unsupported platform and oversized source disable retry',
      (tester) async {
    final renderer =
        ScienceRenderer((_) async => throw UnsupportedError('platform'));
    for (final input in ['CO', 'O' * 8193]) {
      await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
              body: ScientificDiagram(
                  language: 'smiles',
                  source: input,
                  streaming: false,
                  renderer: renderer))));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<CodeBlockSourceView>(find.byType(CodeBlockSourceView))
              .code,
          input);
      expect(
          tester
              .widget<IconButton>(
                  find.widgetWithIcon(IconButton, Icons.refresh))
              .onPressed,
          isNull);
    }
  });
  for (final fail in [true, false]) {
    testWidgets('active source selection defers diagram result fail=$fail',
        (tester) async {
      final gate = Completer<void>();
      final renderer = ScienceRenderer((_) async {
        await gate.future;
        if (fail) throw const FormatException();
        return {'svg': svg};
      });
      await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
              body: ScientificDiagram(
                  language: 'smiles',
                  source: 'CCCC',
                  streaming: false,
                  renderer: renderer))));
      await tester.pump();
      final editable = find.byType(EditableText);
      await tester.longPress(editable);
      await tester.pump(const Duration(milliseconds: 300));
      final state = tester.state(editable);
      expect(
          tester
              .widget<EditableText>(editable)
              .controller
              .selection
              .isCollapsed,
          isFalse);
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.state(editable), same(state));
      expect(
          tester
              .widget<EditableText>(editable)
              .controller
              .selection
              .isCollapsed,
          isFalse);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(fail ? find.byIcon(Icons.refresh) : find.byType(SvgPicture),
          findsOneWidget);
    });
  }
  testWidgets('compact toolbar reserves the diagram viewport below it', (
    tester,
  ) async {
    final renderer = ScienceRenderer(
        (_) async => {'svg': '<svg viewBox="0 0 333 198"><path d="M0 0L333 198"/></svg>'});
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: SizedBox(
          width: 400,
          child: ScientificDiagram(
            language: 'tikz',
            source: r'\draw (0,0)--(1,1);',
            streaming: false,
            renderer: renderer,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final toolbar = tester.getRect(find.byIcon(Icons.fullscreen));
    final diagram = tester.getRect(find.byType(SvgPicture));
    expect(diagram.top, greaterThanOrEqualTo(toolbar.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('streaming, stale results, source, zoom, dialog and theme', (
    tester,
  ) async {
    final calls = <ScienceRequest>[];
    final gate = Completer<void>();
    final renderer = ScienceRenderer((job) async {
      calls.add(job);
      await gate.future;
      if (job.source == 'bad') throw const FormatException();
      return {'svg': svg};
    });
    Future<void> show(
      String code, {
      bool streaming = false,
      bool dark = false,
    }) =>
        tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            themeAnimationDuration: Duration.zero,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 240,
                  child: ScientificDiagram(
                    source: code,
                    language: 'smiles',
                    streaming: streaming,
                    renderer: renderer,
                  ),
                ),
              ),
            ),
          ),
        );
    await show('CO', streaming: true);
    expect(find.byType(CodeBlockSourceView), findsOneWidget);
    expect(calls, isEmpty);
    await show('CO');
    await show('bad');
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsNothing);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(calls.last.source, 'bad');
    await show('CO', dark: true);
    await tester.pumpAndSettle();
    expect(calls.last.dark, isTrue);
    expect(find.byType(SvgPicture), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.zoom_in));
    await tester.pump();
    expect(
      tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value
          .getMaxScaleOnAxis(),
      greaterThan(1),
    );
    final controller = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    controller.value = Matrix4.diagonal3Values(8, 8, 1);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.zoom_out));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.fullscreen));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_horiz).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.code));
    await tester.pumpAndSettle();
    expect(find.byType(CodeBlockSourceView), findsOneWidget);
    await tester.tap(find.byIcon(Icons.copy));
    await tester.pump();
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.byIcon(Icons.image));
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(calls, hasLength(4));
  });
}
