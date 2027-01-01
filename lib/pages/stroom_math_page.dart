import 'package:flutter/material.dart';
import 'package:visual_math/visual_math.dart';

import '../l10n/app_localizations.dart';
import '../widgets/constrained_text.dart';

/// Stroom's app shell for the shared math workspace.
class StroomMathPage extends StatefulWidget {
  const StroomMathPage({super.key});

  @override
  State<StroomMathPage> createState() => _StroomMathPageState();
}

class _StroomMathPageState extends State<StroomMathPage> {
  final _controller = MathDrawingController();
  final _editorKey = GlobalKey<MathDrawingPageState>();

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        title: ConstrainedText(strings.homeMathTitle, maxLines: 1),
        actions: [
          IconButton(
            tooltip: strings.add,
            icon: const Icon(Icons.add),
            onPressed: () => _editorKey.currentState?.addAndFocusFormula(),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: MathDrawingPage(
          key: _editorKey,
          controller: _controller,
          options: const MathWorkspaceOptions(showScaffold: false),
        ),
      ),
    );
  }
}
