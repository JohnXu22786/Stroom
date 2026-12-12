import 'dart:async';
import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/history_442_before.dart' as before;
import 'package:stroom/widgets/history_442_after.dart' as after;
void main() => runApp(const Experiment());
class Experiment extends StatefulWidget { const Experiment({super.key}); @override State<Experiment> createState() => _ExperimentState(); }
class _ExperimentState extends State<Experiment> {
 String? version; bool streaming = true; int tick = 0; Timer? timer;
 void start(String selected) {
  timer?.cancel(); debugPrint('EXPERIMENT_SELECTED_$selected');
  setState(() { version = selected; streaming = true; tick = 0; });
  timer = Timer.periodic(const Duration(seconds: 2), (t) {
   if (!mounted) return;
   setState(() { tick++; if (tick == 5) { streaming = false; debugPrint('EXPERIMENT_STREAM_FINISHED'); t.cancel(); } });
  });
 }
 @override void dispose() { timer?.cancel(); super.dispose(); }
 @override Widget build(BuildContext context) {
  final code = 'graph TD\nA[Start] --> B[Done]\n%% update $tick';
  final content = version == 'before'
   ? before.codeBlockPreConfig(isDark: false).builder!(code, 'mermaid')
   : version == 'after' ? after.codeBlockPreConfig(isDark: false, isStreaming: streaming).builder!(code, 'mermaid') : const SizedBox.shrink();
  return MaterialApp(locale: const Locale('en', 'US'), supportedLocales: AppLocalizations.supportedLocales,
   localizationsDelegates: AppLocalizations.localizationsDelegates,
   home: Scaffold(body: SafeArea(child: Column(children: [
    Row(children: [TextButton(onPressed: () => start('before'), child: const Text('BEFORE')), TextButton(onPressed: () => start('after'), child: const Text('AFTER'))]),
    Text(streaming ? 'STREAMING' : 'COMPLETE'), Expanded(child: SingleChildScrollView(child: content)),
   ]))));
 }
}
