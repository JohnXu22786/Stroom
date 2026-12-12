import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/history_604_before.dart' as before;
import 'package:stroom/widgets/history_604_after.dart' as after;
Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized();
 final js = await rootBundle.loadString('assets/vendor/mermaid.min.js');
 for (final variant in ['before', 'after']) {
  for (var run = 0; run < 10; run++) {
   final watch = Stopwatch()..start();
   final html = variant == 'before'
     ? before.MermaidRenderWidget.buildMermaidHtml('graph TD\nA[Start] --> B[Done]', inlineMermaidJs: js)
     : after.MermaidRenderWidget.buildMermaidHtml('graph TD\nA[Start] --> B[Done]', inlineMermaidJs: js);
   watch.stop();
   debugPrint('METRIC_604 variant=$variant iteration=$run micros=${watch.elapsedMicroseconds} htmlChars=${html.length}');
  }
 }
 runApp(const Experiment());
}
class Experiment extends StatefulWidget { const Experiment({super.key}); @override State<Experiment> createState() => _ExperimentState(); }
class _ExperimentState extends State<Experiment> {
 bool old = true;
 @override Widget build(BuildContext context) => MaterialApp(
  locale: const Locale('en', 'US'), supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: SafeArea(child: Column(children: [
   Row(children: [TextButton(onPressed: () => setState(() => old = true), child: const Text('BEFORE')), TextButton(onPressed: () { debugPrint('EXPERIMENT_AFTER_SELECTED'); setState(() => old = false); }, child: const Text('AFTER'))]),
   SizedBox(height: 450, child: old ? const before.MermaidRenderWidget(mermaidCode: 'graph TD\nA[Start] --> B[Done]',height: 450) : const after.MermaidRenderWidget(mermaidCode: 'graph TD\nA[Start] --> B[Done]',height: 450)),
  ]))));
}
