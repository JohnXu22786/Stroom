import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stroom/feedback/stroom_feedback.dart';
import 'package:stroom/l10n/app_localizations.dart';

Future<void> copySource(BuildContext context, String text) async {
  final l = AppLocalizations.of(context)!;
  String? error;
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } catch (exception) {
    error = l.codeCopyFailed(exception.toString());
  }
  if (!context.mounted) return;
  StroomFeedback.showText(
    context,
    error ?? l.chatCopied,
    kind: error == null ? IslandFeedbackKind.success : IslandFeedbackKind.error,
    duration: Duration(seconds: error == null ? 1 : 3),
  );
}

/// Rebuild for the destination surface; never reparent the inline render box.
void previewContent(BuildContext context, WidgetBuilder build,
    {String? source}) {
  showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (context) => Dialog.fullscreen(
            child: SafeArea(
                child: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (source != null)
                  IconButton(
                      onPressed: () => copySource(context, source),
                      tooltip: AppLocalizations.of(context)!.chatCopy,
                      icon: const Icon(Icons.copy)),
                const CloseButton(),
              ]),
              Expanded(
                  child: ClipRect(
                      child: LayoutBuilder(
                builder: (context, viewport) => InteractiveViewer(
                    minScale: .4,
                    maxScale: 8,
                    boundaryMargin: const EdgeInsets.all(24),
                    constrained: false,
                    child: ConstrainedBox(
                        constraints: BoxConstraints(
                            minWidth: viewport.maxWidth,
                            minHeight: viewport.maxHeight),
                        child: Center(
                            child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Builder(builder: build))))),
              ))),
            ])),
          ));
}
