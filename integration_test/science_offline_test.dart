import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:stroom/widgets/science/science_cache.dart';
import 'package:stroom/widgets/science/science_renderer.dart';
import 'package:stroom/widgets/science/science_worker_native.dart' as worker;

/// Exercises the engine and assets in the installed app. No network, plugins
/// mocked by the test runner, or pre-rendered fixtures are required.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // A simulator can report accessibility as enabled after launch. The live
  // binding then holds a platform semantics handle that WidgetTester reports
  // as leaked at teardown. This test renders no widgets, so detach the
  // platform semantics callback for the lifetime of the test app.
  ui.PlatformDispatcher.instance.onSemanticsEnabledChanged = null;
  // Simulator CI launches the test app directly, without a VM service.
  if (const bool.fromEnvironment('SCIENCE_REPORT')) {
    binding.allTestsPassed.future.then((passed) {
      final report = File('${Directory.systemTemp.path}/science-result');
      final success = passed && binding.results.isNotEmpty;
      report.writeAsStringSync(success ? 'passed' : binding.results.toString());
    });
  }

  testWidgets('offline scientific diagrams render in the host engine',
      (tester) async {
    final renderer = ScienceRenderer.shared;
    final owner = 'smoke-${DateTime.now().microsecondsSinceEpoch}';
    final restarted = ScienceRenderer(
        (_) async => throw StateError('missed persistent result'),
        disk: ScienceCache());
    addTearDown(() => renderer.forget({owner}));
    addTearDown(() => renderer.reset?.call());
    // Cold WebView startup on CI runners can take longer than one render.
    await worker.prepare('tex').timeout(const Duration(seconds: 90));
    await expectLater(
        renderer
            .render((language: 'tikz', source: r'\input{bad}', dark: false)),
        throwsUnsupportedError);

    for (final (language, source) in [
      ('smiles', 'CC(=O)Oc1ccccc1C(=O)O'),
      ('tikz', r'\begin{tikzpicture}\draw (0,0)--(3,2);\end{tikzpicture}'),
      (
        'tikz',
        r'\tdplotsetmaincoords{60}{120}\begin{tikzpicture}[tdplot_main_coords]\draw[->] (0,0,0)--(1,2,3);\end{tikzpicture}'
      ),
      ('chemfig', r'\chemfig{H_3C-CH_2-OH}'),
      ('mhchem', r'\ce{2H2 + O2 -> 2H2O}'),
      ('latex', r'$$\frac{a+b}{c}=\sqrt{x}$$'),
      (
        'pgfplots',
        r'\begin{axis}[width=5cm]\addplot[domain=-2:2,samples=20]{x^2};\end{axis}'
      ),
    ]) {
      printOnFailure('Rendering $language');
      if (language == 'smiles' || language == 'tikz') {
        // Call the underlying endpoint so a speculative failure can't be
        // hidden by the normal on-demand initialization path.
        await worker
            .prepare(language == 'smiles' ? 'smiles' : 'tex')
            .timeout(const Duration(seconds: 20));
      }
      final job =
          (language: language, source: source, dark: language != 'smiles');
      final result = await renderer.render(job, conversation: owner);
      final cached = await restarted.render(job, conversation: owner);
      expect(cached.svg, result.svg);
      expect(cached.png, result.png);
      expect(result.svg, contains('viewBox='), reason: language);
      final codec = await ui.instantiateImageCodec(result.png!);
      final image = (await codec.getNextFrame()).image;
      final pixels = (await image.toByteData())!.buffer.asUint32List();
      expect(pixels.any((value) => value != pixels.first), isTrue,
          reason: '$language rendered a blank canvas');
      image.dispose();
      codec.dispose();
    }
    if (Platform.isLinux) {
      // A cancelled child must not leave the next request on an expired pipe.
      worker.reset();
      await worker.prepare('tex').timeout(const Duration(seconds: 20));
      final next = await worker.render('latex', 'a+b', false);
      expect(next, containsPair('png', isNotEmpty));
    }
  }, semanticsEnabled: false);
}
