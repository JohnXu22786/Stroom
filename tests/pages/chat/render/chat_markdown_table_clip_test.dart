import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/render/chat_markdown.dart';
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
                child: ChatMarkdown(data: _table, selectable: false),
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
          await File('$captureDir/chat-markdown-${brightness.name}.png')
              .writeAsBytes(png.buffer.asUint8List());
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
