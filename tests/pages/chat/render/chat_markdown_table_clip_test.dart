import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/render/chat_markdown.dart';
import 'package:stroom/pages/chat/render/chat_markdown_table.dart';
import 'package:stroom/pages/chat/render/markdown_math.dart';

const _table = '| Header | Value |\n|---|---|\n| body | content |';

Color _pixel(ui.Image image, ByteData pixels, int x, int y) {
  final offset = (y * image.width + x) * 4;
  return Color.fromARGB(
    pixels.getUint8(offset + 3),
    pixels.getUint8(offset),
    pixels.getUint8(offset + 1),
    pixels.getUint8(offset + 2),
  );
}

Future<(RenderRepaintBoundary, Offset)> _renderTable(
  WidgetTester tester,
  GlobalKey key, {
  required Brightness brightness,
  String data = _table,
  TextDirection textDirection = TextDirection.ltr,
}) async {
  final colors =
      ColorScheme.fromSeed(
        seedColor: Colors.blue,
        brightness: brightness,
      ).copyWith(
        surface: Colors.white,
        surfaceContainerHigh: const Color(0xffff8000),
        outlineVariant: Colors.black,
      );
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ThemeData(colorScheme: colors, useMaterial3: true),
      home: Scaffold(
        backgroundColor: colors.surface,
        body: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: colors.surface,
              child: SizedBox(
                width: 340,
                child: Directionality(
                  textDirection: textDirection,
                  child: ChatMarkdown(data: data, selectable: false),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final table = tester.renderObject<RenderTable>(find.byType(Table));
  final tableOrigin = boundary.globalToLocal(table.localToGlobal(Offset.zero));
  return (boundary, tableOrigin);
}

Future<void> _expectHtmlRoundedPixels(
  WidgetTester tester, {
  required RenderRepaintBoundary boundary,
  required RenderBox table,
  required Color surface,
  required String captureName,
}) async {
  final tableOrigin = boundary.globalToLocal(table.localToGlobal(Offset.zero));
  final capture = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final pixels = (await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final captureDir = Platform.environment['ROUND_FILL_CAPTURE_DIR'] ?? '';
    if (png != null && captureDir.isNotEmpty) {
      Directory(captureDir).createSync(recursive: true);
      File('$captureDir/$captureName')
          .writeAsBytesSync(png.buffer.asUint8List());
    }
    return (image, pixels);
  });
  final (image, pixels) = capture!;
  expect(
    _pixel(
      image,
      pixels,
      (tableOrigin.dx + 2).toInt(),
      (tableOrigin.dy + 2).toInt(),
    ),
    surface,
  );
  expect(
    _pixel(
      image,
      pixels,
      (tableOrigin.dx + 20).toInt(),
      (tableOrigin.dy + 4).toInt(),
    ),
    surface,
    reason: 'the HTML fallback header fill should stay inside rounded corners',
  );
  expect(
    _pixel(
      image,
      pixels,
      (tableOrigin.dx + table.size.width / 2).toInt(),
      tableOrigin.dy.toInt(),
    ),
    isNot(surface),
    reason: 'the HTML table outline should remain visible',
  );
  image.dispose();
}

void main() {
  testWidgets('rounded table header fill stays inside the real table corners', (
    tester,
  ) async {
    final captureDir = Platform.environment['ROUND_FILL_CAPTURE_DIR'] ?? '';
    final samples = <(Brightness, Color, Color)>[];
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final key = GlobalKey();
      final (boundary, tableOrigin) = await _renderTable(
        tester,
        key,
        brightness: brightness,
      );
      final capture = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        final pixels = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        if (captureDir.isNotEmpty) {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await Directory(captureDir).create(recursive: true);
          File('$captureDir/3-rework-chat-markdown-${brightness.name}.png')
              .writeAsBytesSync(png.buffer.asUint8List());
        }
        return (image, pixels);
      });
      final (image, data) = capture!;

      final corner = tableOrigin + const Offset(2, 2);
      final interior = tableOrigin + const Offset(20, 4);
      samples.add((
        brightness,
        _pixel(image, data, corner.dx.toInt(), corner.dy.toInt()),
        _pixel(image, data, interior.dx.toInt(), interior.dy.toInt()),
      ));
      // The corner is outside the 12 dp arc; the interior point is within the
      // header fill, clear of its text. Both come from the real ChatMarkdown.
      expect(
        find.byType(Scrollable),
        findsWidgets,
        reason: 'the table should keep its horizontal scroll viewport',
      );

      image.dispose();
    }
    for (final (brightness, corner, interior) in samples) {
      expect(
        corner,
        Colors.white,
        reason: '$brightness table corner should show the page surface',
      );
      expect(
        interior,
        const Color(0xffff8000),
        reason: '$brightness table header should retain its fill',
      );
    }
  });

  testWidgets('nested Markdown table fills stay inside rounded corners', (
    tester,
  ) async {
    const nestedTables = [
      '> | Header | Value |\n> |---|---|\n> | [quoted link](https://quote.example) | '
          r'$x$'
          ' |',
      '- Nested table\n\n  | Header | Value |\n  |---|---|\n  | '
          '[listed link](https://list.example) | '
          r'$y$'
          ' |',
    ];
    final opened = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          opened.add(call.arguments['url'] as String);
          return true;
        });
    for (final data in nestedTables) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        final key = GlobalKey();
        final (boundary, tableOrigin) = await _renderTable(
          tester,
          key,
          brightness: brightness,
          data: data,
        );
        expect(find.byType(ChatMarkdownTable), findsOneWidget);
        expect(find.byType(Table), findsOneWidget);
        expect(find.byType(MathFormula), findsOneWidget);
        final link = data.startsWith('>') ? 'quoted link' : 'listed link';
        await tester.tap(find.text(link, findRichText: true));
        await tester.pump();
        expect(
          opened.last,
          data.startsWith('>')
              ? 'https://quote.example'
              : 'https://list.example',
        );

        final capture = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final pixels = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final captureDir =
              Platform.environment['ROUND_FILL_CAPTURE_DIR'] ?? '';
          if (png != null && captureDir.isNotEmpty) {
            Directory(captureDir).createSync(recursive: true);
            final nesting = data.startsWith('>') ? 'quote' : 'list';
            File('$captureDir/3-rework-nested-$nesting-${brightness.name}.png')
                .writeAsBytesSync(png.buffer.asUint8List());
          }
          return (image, pixels);
        });
        final (image, pixels) = capture!;
        final corner = tableOrigin + const Offset(2, 2);
        final interior = tableOrigin + const Offset(20, 4);
        expect(
          _pixel(image, pixels, corner.dx.toInt(), corner.dy.toInt()),
          Colors.white,
          reason:
              '$brightness nested table corners should show the page surface',
        );
        expect(
          _pixel(image, pixels, interior.dx.toInt(), interior.dy.toInt()),
          const Color(0xffff8000),
          reason: '$brightness nested table header should retain its fill',
        );
        image.dispose();
      }
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('nested Markdown tables scroll to the end in RTL', (
    tester,
  ) async {
    final source =
        '> | Header | Value |\n> |---|---|\n> | short | ${'wide ' * 30} |';
    await _renderTable(
      tester,
      GlobalKey(),
      brightness: Brightness.light,
      data: source,
      textDirection: TextDirection.rtl,
    );

    expect(find.byType(ChatMarkdownTable), findsOneWidget);
    expect(
      tester.widget<Table>(find.byType(Table)).textDirection,
      TextDirection.rtl,
    );
    final horizontal = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.left,
    );
    expect(horizontal, findsOneWidget);
    final scroll = tester.state<ScrollableState>(horizontal);
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(scroll.position.pixels, scroll.position.maxScrollExtent);
  });

  testWidgets('HTML tables keep spans and rich cell content in the fallback', (
    tester,
  ) async {
    const source =
        '<table><thead><tr><th colspan="3">Group header</th></tr></thead>'
        '<tbody><tr><td rowspan="2">Rows</td><td>'
        '[HTML link](https://html.example)</td><td>value</td></tr>'
        '<tr><td>continued</td><td>last</td></tr></tbody></table>';
    final opened = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          opened.add(call.arguments['url'] as String);
          return true;
        });
    final colors = ColorScheme.fromSeed(seedColor: Colors.blue).copyWith(
      surface: Colors.white,
      surfaceContainerHigh: const Color(0xffff8000),
      outlineVariant: Colors.black,
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(colorScheme: colors, useMaterial3: true),
        home: Scaffold(
          backgroundColor: colors.surface,
          body: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: colors.surface,
                child: SizedBox(
                  width: 340,
                  child: ChatMarkdown(data: source, selectable: false),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ChatMarkdownTable), findsNothing);
    expect(find.byType(MathFormula), findsNothing);
    expect(find.text('Group header', findRichText: true), findsOneWidget);
    expect(find.text('Rows', findRichText: true), findsOneWidget);
    final headerCenter = tester.getCenter(
      find.text('Group header', findRichText: true),
    );
    final firstColumnCenter = tester.getCenter(
      find.text('Rows', findRichText: true),
    );
    final secondColumnCenter = tester.getCenter(
      find.text('last', findRichText: true),
    );
    final firstRowCenter = tester.getCenter(
      find.text('value', findRichText: true),
    );
    final continuationCenter = tester.getCenter(
      find.text('continued', findRichText: true),
    );
    expect(
      (headerCenter.dx - (firstColumnCenter.dx + secondColumnCenter.dx) / 2)
          .abs(),
      lessThan(8),
      reason: 'the HTML colspan should center its header across both columns',
    );
    expect(
      firstColumnCenter.dy,
      greaterThan(firstRowCenter.dy),
      reason: 'the HTML rowspan should center its content after the first row',
    );
    expect(
      firstColumnCenter.dy,
      lessThan(continuationCenter.dy),
      reason: 'the HTML rowspan should center its content across both rows',
    );

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final table = tester.renderObject<RenderBox>(
      find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_HtmlTableLayout',
      ),
    );
    await _expectHtmlRoundedPixels(
      tester,
      boundary: boundary,
      table: table,
      surface: Colors.white,
      captureName: '3-rework-html-light.png',
    );

    await tester.tap(find.text('HTML link', findRichText: true));
    await tester.pump();
    expect(opened, ['https://html.example']);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('HTML fallback corners remain rounded in dark theme', (
    tester,
  ) async {
    const source =
        '<table><thead><tr><th>Header</th></tr></thead>'
        '<tbody><tr><td>body</td></tr></tbody></table>';
    final surface = const Color(0xff15171a);
    final colors =
        ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.dark,
        ).copyWith(
          surface: surface,
          surfaceContainerHigh: const Color(0xffff8000),
          outlineVariant: const Color(0xffc4c7cc),
        );
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(colorScheme: colors, useMaterial3: true),
        home: Scaffold(
          backgroundColor: surface,
          body: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: surface,
                child: SizedBox(
                  width: 340,
                  child: ChatMarkdown(data: source, selectable: false),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ChatMarkdownTable), findsNothing);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final table = tester.renderObject<RenderBox>(
      find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_HtmlTableLayout',
      ),
    );
    await _expectHtmlRoundedPixels(
      tester,
      boundary: boundary,
      table: table,
      surface: surface,
      captureName: '3-rework-html-dark.png',
    );
  });

  testWidgets('separate identical-label tables keep their own links', (
    tester,
  ) async {
    const source =
        '| Header | Link |\n|---|---|\n| first | [open](https://first.example) |\n\n'
        '| Header | Link |\n|---|---|\n| second | [open](https://second.example) |';
    final opened = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          opened.add(call.arguments['url'] as String);
          return true;
        });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: SizedBox(width: 340, child: ChatMarkdown(data: source)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ChatMarkdownTable), findsNWidgets(2));
    final links = find.text('open', findRichText: true);
    expect(links, findsNWidgets(2));
    await tester.tap(links.first);
    await tester.pump();
    await tester.tap(links.last);
    await tester.pump();
    expect(opened, ['https://first.example', 'https://second.example']);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('table cells retain link destinations and inline math', (
    tester,
  ) async {
    const source =
        '| Header | Value |\n|---|---|\n| [open source](https://example.org) | ' +
        r'$x$' +
        ' |';
    String? opened;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          opened = call.arguments['url'] as String?;
          return true;
        });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: SizedBox(width: 340, child: ChatMarkdown(data: source)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MathFormula), findsOneWidget);
    expect(find.text('open source', findRichText: true), findsOneWidget);
    await tester.tap(find.text('open source', findRichText: true));
    await tester.pump();
    expect(opened, 'https://example.org');
  });

  testWidgets('wide ChatMarkdown tables still scroll horizontally', (
    tester,
  ) async {
    final longCell = 'wide ' * 20;
    final source = '| Header | Value |\n|---|---|\n| $longCell | end |';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: SizedBox(
            width: 340,
            child: ChatMarkdown(data: source, selectable: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final horizontal = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.right,
    );
    final scroll = tester.state<ScrollableState>(horizontal);
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    await tester.drag(horizontal, const Offset(-100, 0));
    await tester.pump();
    expect(scroll.position.pixels, greaterThan(0));
  });

  testWidgets('wide desktop tables keep the horizontal scrollbar', (
    tester,
  ) async {
    final longCell = 'wide ' * 20;
    final source = '| Header | Value |\n|---|---|\n| $longCell | end |';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(platform: TargetPlatform.macOS),
        home: Scaffold(
          body: SizedBox(
            width: 340,
            child: ChatMarkdown(data: source, selectable: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final horizontal = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.right,
    );
    expect(find.byType(Scrollbar), findsOneWidget);
    final scroll = tester.state<ScrollableState>(horizontal);
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    await tester.drag(horizontal, const Offset(-100, 0));
    await tester.pump();
    expect(scroll.position.pixels, greaterThan(0));
  });
}
