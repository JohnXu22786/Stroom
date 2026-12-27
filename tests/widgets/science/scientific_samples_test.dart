@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/science/science_renderer.dart';
import 'package:stroom/widgets/science/scientific_diagram.dart';
import 'package:stroom/widgets/science/science_worker_native.dart';

/// Pass `--dart-define=SCIENCE_SAMPLES=<renderer output directory>` to
/// exercise the actual offline engine's paired SVG and PNG exports.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'bootstrap is offline and resolves only the bundled libraries',
    () async {
      final html = await scienceDocument();
      expect(html, contains("script-src 'nonce-"));
      expect(html, contains('window.renderScience'));
      expect(html, isNot(contains('<script src=')));
      for (final path in [
        'engine.js',
        'glyphs.js',
        'smiles.min.js',
        '../mermaid.min.js',
      ]) {
        expect(html, contains('load("$path")'));
        expect(await scienceAsset([path]), isNotEmpty);
      }
      for (final path in [
        '../../config',
        'file:///tmp/file',
        'https://example.org',
      ]) {
        expect(await scienceAsset([path]), isNull);
      }
    },
  );

  const directory = String.fromEnvironment('SCIENCE_SAMPLES');
  if (directory.isEmpty) return;
  for (final file in Directory(
    directory,
  ).listSync().whereType<File>().where((f) => f.path.endsWith('.svg'))) {
    final name = file.uri.pathSegments.last.split('.').first;
    final language = name.split('-').first;
    final raster = language == 'mermaid' || language == 'smiles';
    final svg = file.readAsStringSync();
    final png = File('$directory/$name.png').readAsBytesSync();
    testWidgets('offline sample $name paints visible pixels', (tester) async {
      final renderer = ScienceRenderer(
        (job) async => {'svg': svg, 'png': base64Encode(png)},
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: name.endsWith('-dark') ? ThemeData.dark() : ThemeData.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: ScientificDiagram(
              language: language,
              source: name,
              streaming: false,
              renderer: renderer,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final child = find.byType(raster ? Image : SvgPicture);
      expect(child, findsOneWidget);
      if (raster) {
        await tester.runAsync(
          () => precacheImage(
            tester.widget<Image>(child).image,
            tester.element(child),
          ),
        );
        await tester.pumpAndSettle();
      }
      final painted = tester.widget(child);
      await tester.pumpWidget(
        RepaintBoundary(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: painted,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byType(RepaintBoundary).first,
      );
      final count = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        image.dispose();
        int pixels = 0;
        for (int i = 3; i < bytes.lengthInBytes; i += 4) {
          if (bytes.getUint8(i) > 0) pixels++;
        }
        return pixels;
      });
      expect(count, greaterThan(100));
      expect(count, lessThan(800 * 600));
    });
  }
}
