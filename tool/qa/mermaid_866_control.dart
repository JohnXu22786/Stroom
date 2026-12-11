import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/mermaid_866_before.dart' as before;
import 'package:stroom/widgets/mermaid_866_after.dart' as after;
void main() => runApp(const Experiment());
class Experiment extends StatefulWidget { const Experiment({super.key}); @override State<Experiment> createState() => _ExperimentState(); }
class _ExperimentState extends State<Experiment> {
 bool old = true; bool updated = false; bool empty = false;
 @override void initState() { super.initState(); Future<void>.delayed(const Duration(seconds: 8), () { if (mounted) { debugPrint('EXPERIMENT_CLEARED'); setState(() => empty = true); } }); Future<void>.delayed(const Duration(seconds: 10), () { if (mounted) { debugPrint('EXPERIMENT_RESTORED'); setState(() { empty = false; updated = true; }); } }); }
 @override Widget build(BuildContext context) { final code = empty ? '' : updated ? 'graph TD\nC[NEW] --> D[RESULT]' : 'graph TD\nA[OLD] --> B[RESULT]'; return MaterialApp(
  locale: const Locale('zh', 'CN'), supportedLocales: AppLocalizations.supportedLocales, localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: SafeArea(child: Column(children: [
   Row(children: [TextButton(onPressed: () => setState(() => old = true), child: const Text('BEFORE')), TextButton(onPressed: () { debugPrint('EXPERIMENT_AFTER_SELECTED'); setState(() => old = false); }, child: const Text('AFTER'))]),
   SizedBox(height: 450, child: old ? before.MermaidRenderWidget(mermaidCode: code,height: 450) : after.MermaidRenderWidget(mermaidCode: code,height: 450)),
  ])))); }
}
