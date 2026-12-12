import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/dialogs/history_942_before.dart' as before;
import 'package:stroom/pages/chat/dialogs/history_942_after.dart' as after;
void main() => runApp(const Experiment());
class Experiment extends StatelessWidget { const Experiment({super.key}); @override Widget build(BuildContext context) => MaterialApp(
 locale: const Locale('zh', 'CN'), supportedLocales: AppLocalizations.supportedLocales,
 localizationsDelegates: AppLocalizations.localizationsDelegates,
 home: Scaffold(body: SafeArea(child: Builder(builder: (context) => Row(children: [
  TextButton(onPressed: () { debugPrint('EXPERIMENT_BEFORE_SELECTED'); before.showMermaidPreviewDialog(context: context, mermaidCode: 'graph TD\nA[Start] --> B[Done]'); }, child: const Text('BEFORE')),
  TextButton(onPressed: () { debugPrint('EXPERIMENT_AFTER_SELECTED'); after.showMermaidPreviewDialog(context: context, mermaidCode: 'graph TD\nA[Start] --> B[Done]'); }, child: const Text('AFTER')),
 ])))));
}
