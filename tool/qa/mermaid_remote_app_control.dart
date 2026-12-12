import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

void main() => runApp(const MaterialApp(
  locale: Locale('en', 'US'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: SafeArea(child: DiagramControl())),
));
class DiagramControl extends StatefulWidget {
  const DiagramControl({super.key});
  @override
  State<DiagramControl> createState() => _DiagramControlState();
}
class _DiagramControlState extends State<DiagramControl> {
  int index = 0;
  final diagrams = const [
    'graph TD\nA[Start] --> B[Done]',
    'sequenceDiagram\nAlice->>Bob: Hello',
    'classDiagram\nAnimal <|-- Duck',
    'stateDiagram-v2\n[*] --> Ready',
    'erDiagram\nCUSTOMER ||--o{ ORDER : places',
  ];
  @override
  Widget build(BuildContext context) => Column(children: [
    SizedBox(width: double.infinity, child: TextButton(
      onPressed: () => setState(() { index = (index + 1) % diagrams.length; }),
      child: const Text('NEXT_DIAGRAM'),
    )),
    Expanded(child: MermaidRenderWidget(mermaidCode: diagrams[index])),
  ]);
}
