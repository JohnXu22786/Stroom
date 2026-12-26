import 'package:flutter/material.dart';
import 'package:stroom/widgets/mermaid_canvas.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/l10n/app_localizations.dart';

/// Opens a full-screen native Mermaid canvas for chat previews.
void showMermaidPreviewDialog({
  required BuildContext context,
  required String mermaidCode,
}) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final strings = AppLocalizations.of(dialogContext)!;
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            scrolledUnderElevation: 0,
            title: ConstrainedText(strings.chatMermaidPreview, maxLines: 1),
            actions: [
              IconButton(
                tooltip:
                    MaterialLocalizations.of(dialogContext).closeButtonTooltip,
                onPressed: () => Navigator.of(dialogContext).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          body: mermaidCode.trim().isEmpty
              ? Center(child: Text(strings.mermaidEditorEmptyChart))
              : MermaidCanvas(
                  source: mermaidCode,
                  errorBuilder: (context, error) => Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        '${strings.mermaidRenderErrorPrefix('')}${error.toString()}',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      );
    },
  );
}
