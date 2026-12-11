import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'mermaid_identical_local_widget.dart' as current;
import 'mermaid_identical_network_widget.dart' as initial;
void main() => runApp(const Experiment());
class Experiment extends StatefulWidget { const Experiment({super.key}); @override State<Experiment> createState() => _ExperimentState(); }
class _ExperimentState extends State<Experiment> {
 bool legacy = true;
 @override Widget build(BuildContext context) => MaterialApp(
  locale: const Locale('en', 'US'), supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: SafeArea(child: Column(children: [
   Row(children: [ TextButton(onPressed: () => setState(() => legacy = true), child: const Text('INITIAL')), TextButton(onPressed: () { debugPrint('EXPERIMENT_LOCAL_SELECTED'); setState(() => legacy = false); }, child: const Text('CURRENT')) ]),
   SizedBox(height: 450, child: legacy ? const initial.MermaidRenderWidget(mermaidCode: 'graph TD\nA[Start] --> B[Done]',height: 450) : const current.MermaidRenderWidget(mermaidCode: 'graph TD\nA[Start] --> B[Done]',height: 450)),
  ]))));
}
