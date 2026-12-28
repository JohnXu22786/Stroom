import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:stroom/widgets/science/science_renderer.dart';
import 'package:stroom/widgets/science/science_worker_native.dart' as worker;

/// Exercises the engine and assets in the installed app. No network, plugins
/// mocked by the test runner, or pre-rendered fixtures are required.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Simulator CI launches the test app directly, without a VM service.
  if (const bool.fromEnvironment('SCIENCE_REPORT')) {
    binding.allTestsPassed.future.then((passed) {
      final report = File('${Directory.systemTemp.path}/science-result');
      final success = passed && binding.results.isNotEmpty;
      report.writeAsStringSync(success ? 'passed' : binding.results.toString());
    });
  }

  testWidgets('offline scientific diagrams render in the host engine', (
    tester,
  ) async {
    var collectWebviewMetrics = true;
    final renderMetrics = <({double elapsedMs, String measurement})>[];
    final renderer = ScienceRenderer((job) async {
      final stopwatch = Stopwatch()..start();
      final response = await worker.render(job.language, job.source, job.dark);
      stopwatch.stop();
      final elapsedMs = response is Map ? response['elapsedMs'] : null;
      if (collectWebviewMetrics) {
        if (const bool.fromEnvironment('SCIENCE_BENCHMARK')) {
          expect(elapsedMs, isA<num>(), reason: 'WebView SVG timer');
        }
        renderMetrics.add((
          elapsedMs: elapsedMs is num
              ? elapsedMs.toDouble()
              : stopwatch.elapsedMicroseconds / 1000,
          measurement: elapsedMs is num
              ? 'drawTex_to_svg'
              : 'worker_call_fallback',
        ));
      }
      return response;
    }, reset: worker.reset);
    addTearDown(() => renderer.reset?.call());
    Future<void> expectVisible(ScienceResult result, String reason) async {
      expect(result.svg, contains('viewBox='), reason: reason);
      final codec = await ui.instantiateImageCodec(result.png!);
      final image = (await codec.getNextFrame()).image;
      final pixels = (await image.toByteData())!.buffer.asUint32List();
      expect(
        pixels.any((value) => value != pixels.first),
        isTrue,
        reason: '$reason rendered a blank canvas',
      );
      image.dispose();
      codec.dispose();
    }

    final rssBeforeBytes = ProcessInfo.currentRss;
    final samples = <Map<String, Object>>[];
    final results = <(String, ScienceResult)>[];
    final fixtures = [
      (
        'tikz',
        'tikz',
        r'\begin{tikzpicture}\draw[->] (0,0)--(3,0)--(3,2)--cycle;\node {50\%};\end{tikzpicture} % ignored',
      ),
      (
        'tikz-3d',
        'tikz',
        r'\tdplotsetmaincoords{60}{120}\begin{tikzpicture}[tdplot_main_coords]\draw[->] (0,0,0) -- (1,2,3);\end{tikzpicture}',
      ),
      ('chemfig', 'chemfig', r'\chemfig{H_3C-CH_2-OH}'),
      ('mhchem', 'mhchem', r'\ce{2H2 + O2 -> 2H2O}'),
      ('latex', 'latex', r'$$\frac{a+b}{c}=\sqrt{x}$$'),
      (
        'pgfplots',
        'pgfplots',
        r'\begin{axis}[width=5cm]\addplot[domain=-2:2,samples=20]{x^2};\end{axis}',
      ),
    ];
    for (final (name, language, source) in fixtures) {
      printOnFailure('Rendering $name');
      final result = await renderer.render((
        language: language,
        source: source,
        dark: false,
      ));
      final timing = renderMetrics.removeAt(0);
      samples.add({
        'fixture': name,
        'elapsed_ms': timing.elapsedMs,
        'measurement': timing.measurement,
      });
      expect(result.svg, contains('viewBox='), reason: name);
      expect(result.png, isNotNull, reason: name);
      results.add((name, result));
    }
    final report = {
      'engine': 'system_webview',
      'platform': Platform.operatingSystem,
      'samples': samples,
      'current_rss_before_bytes': rssBeforeBytes,
      'current_rss_after_bytes': ProcessInfo.currentRss,
      'max_rss_bytes': ProcessInfo.maxRss,
      'timing_scope': 'drawTex_to_svg includes TeX worker startup and stops before PNG export; no Flutter image-codec decode',
      'memory_scope': 'Flutter test host only; WKWebView/WebView2/WebKitGTK child processes may be excluded',
    };
    final json = jsonEncode(report);
    if (const bool.fromEnvironment('SCIENCE_REPORT')) {
      File('${Directory.systemTemp.path}/science-metrics.json')
          .writeAsStringSync(json);
    }
    // Desktop and Android runners expose this as a check-run annotation. The
    // iOS launcher also copies the JSON sidecar after the app exits.
    print('::notice title=System WebView benchmark::$json');
    for (final (name, result) in results) {
      await expectVisible(result, name);
    }

    // Preserve platform coverage for the non-TeX worker and dark rendering
    // without mixing either case into the cross-engine TeX measurements.
    collectWebviewMetrics = false;
    await expectLater(
      renderer.render((language: 'tikz', source: r'\input{bad}', dark: false)),
      throwsUnsupportedError,
    );
    for (final (name, language, source) in fixtures) {
      final dark = await renderer.render((
        language: language,
        source: source,
        dark: true,
      ));
      await expectVisible(dark, 'dark $name');
    }
    final smiles = await renderer.render((
      language: 'smiles',
      source: 'CC(=O)Oc1ccccc1C(=O)O',
      dark: false,
    ));
    await expectVisible(smiles, 'SMILES');
  });
}
