import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

void main() => runApp(const MaterialApp(
  locale: Locale('en', 'US'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: SafeArea(child: Column(children: [
    Expanded(child: MermaidRenderWidget(mermaidCode: 'graph TD\nA[Start] --> B[Done]')),
    Expanded(child: MermaidRenderWidget(mermaidCode: 'sequenceDiagram\nAlice->>Bob: Hello')),
    Expanded(child: MermaidRenderWidget(mermaidCode: 'classDiagram\nAnimal <|-- Duck')),
    Expanded(child: MermaidRenderWidget(mermaidCode: 'stateDiagram-v2\n[*] --> Ready')),
    Expanded(child: MermaidRenderWidget(mermaidCode: 'erDiagram\nCUSTOMER ||--o{ ORDER : places')),
  ]))),
));
