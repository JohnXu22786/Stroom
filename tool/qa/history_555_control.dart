import 'dart:async';
import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/history_555_before.dart' as before;
import 'package:stroom/widgets/history_555_after.dart' as after;
void main() => runApp(const Experiment());
class Experiment extends StatefulWidget { const Experiment({super.key}); @override State<Experiment> createState() => _ExperimentState(); }
class _ExperimentState extends State<Experiment> {
 String? version; bool streaming = true; Timer? timer;
 void start(String selected) {
  timer?.cancel(); debugPrint('EXPERIMENT_SELECTED_$selected');
  setState(() { version = selected; streaming = true; });
  timer = Timer(const Duration(seconds: 10), () { if (!mounted) return; debugPrint('EXPERIMENT_STREAM_FINISHED'); setState(() => streaming = false); });
 }
 @override void dispose() { timer?.cancel(); super.dispose(); }
 @override Widget build(BuildContext context) {
  const code = 'graph TD\nA[Start] --> B[Done]';
  const closed = '```mermaid\ngraph TD\nA[Start] --> B[Done]\n```\ncontinuing text';
  Widget item(String message) {
   if (version == null) return const SizedBox.shrink();
   final config = version == 'before'
     ? before.codeBlockPreConfig(isDark: false, isStreaming: streaming)
     : after.buildMessageMarkdownConfig(isDark: false, conversationIsStreaming: streaming, streamingMsgId: 'active', messageId: message, streamingText: closed).pre;
   debugPrint('EXPERIMENT_MESSAGE_$message');
   return config.builder!(code, 'mermaid');
  }
  return MaterialApp(locale: const Locale('en', 'US'), supportedLocales: AppLocalizations.supportedLocales,
   localizationsDelegates: AppLocalizations.localizationsDelegates,
   home: Scaffold(body: SafeArea(child: Column(children: [
    Row(children: [TextButton(onPressed: () => start('before'), child: const Text('BEFORE')), TextButton(onPressed: () => start('after'), child: const Text('AFTER'))]),
    Text(streaming ? 'STREAMING' : 'COMPLETE'), Expanded(child: SingleChildScrollView(child: Column(children: [const Text('OLD MESSAGE'), item('old'), const Text('ACTIVE CLOSED'), item('active')]))),
   ]))));
 }
}
