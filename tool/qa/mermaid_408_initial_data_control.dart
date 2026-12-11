import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/mermaid_408_before_page.dart' as before;
import 'package:stroom/pages/mermaid_408_initial_data_page.dart' as after;
void main() => runApp(const Experiment());
class Experiment extends StatefulWidget { const Experiment({super.key}); @override State<Experiment> createState() => _ExperimentState(); }
class _ExperimentState extends State<Experiment> {
 bool old = true;
 @override Widget build(BuildContext context) => MaterialApp(
  locale: const Locale('zh', 'CN'), supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: SafeArea(child: Column(children: [
   Row(children: [TextButton(onPressed: () => setState(() => old = true), child: const Text('BEFORE')), TextButton(onPressed: () { debugPrint('EXPERIMENT_AFTER_SELECTED'); setState(() => old = false); }, child: const Text('AFTER'))]),
   Expanded(child: old ? const before.MermaidChartPage(initialCode: 'graph TD\nA[Start] --> B[Done]') : const after.MermaidChartPage(initialCode: 'graph TD\nA[Start] --> B[Done]')),
  ]))));
}
