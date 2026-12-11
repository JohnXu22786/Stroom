import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';
void main() => runApp(const Experiment());
class Experiment extends StatelessWidget {
  const Experiment({super.key});
  @override Widget build(BuildContext context) => MaterialApp(
    locale: const Locale('en', 'US'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: const Scaffold(body: SafeArea(child: SizedBox(height: 450, child:
      MermaidRenderWidget(mermaidCode: 'graph TD\nA[Start] --> B[Done]')))));
}
