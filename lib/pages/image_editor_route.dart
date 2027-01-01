import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../l10n/app_localizations.dart';
import 'extended_image_editor_page.dart';
import 'image_editor_page.dart';

enum ImageEditAction { crop, edit }

/// Keep diagnostic text separate from the localized save failure reason.
class ImageSaveFailure extends StateError {
  ImageSaveFailure(super.message, this.describe);

  final String Function(AppLocalizations) describe;

  static String reason(AppLocalizations strings, Object error) =>
      error is ImageSaveFailure ? error.describe(strings) : error.toString();
}

/// Pop immediately after the destination is confirmed. The owner keeps its
/// own thumbnail pending until the export AND the subsequent write finish.
Future<ImageEditorResult?> openImageEditor(
  BuildContext context, {
  required ImageEditAction action,
  required Uint8List imageBytes,
  required String fileName,
  bool showSaveDialog = false,
  VoidCallback? onSaving,
  ValueChanged<Object>? onFailure,
}) async {
  final feedback = StroomFeedback.capture(context);
  final strings = AppLocalizations.of(context)!;
  final route = _EditorRoute(action, imageBytes, fileName, showSaveDialog);
  final export = await Navigator.push<_Export>(context, route);
  if (export == null) return null;
  try {
    if (context.mounted) onSaving?.call();
    final bytes = await export.bytes;
    if (bytes.isEmpty) {
      throw ImageSaveFailure('Empty image', (s) => s.imageEditorLoadFailed);
    }
    return ImageEditorResult(editedBytes: bytes, isSaveAs: export.isSaveAs);
  } catch (error) {
    if (onFailure != null) {
      onFailure(error);
    } else if (context.mounted) {
      feedback.status(
        kind: FeedbackKind.error,
        content: Text(
          strings.imageEditorProcessingFailed(
            ImageSaveFailure.reason(strings, error),
          ),
        ),
      );
    }
    return null;
  } finally {
    route.finishExport();
  }
}

class _Export {
  final Future<Uint8List> bytes;
  final bool isSaveAs;
  _Export(this.bytes, this.isSaveAs);
}

Future<void> _save(
    BuildContext context, bool ask, Future<Uint8List> Function() render) async {
  final destination =
      ask ? await showImageSaveDialog(context) : SaveAction.overwrite;
  if (destination == null ||
      destination == SaveAction.cancel ||
      !context.mounted ||
      ModalRoute.of(context)?.isCurrent != true) {
    return;
  }
  Navigator.pop(
      context, _Export(Future.sync(render), destination == SaveAction.saveAs));
}

/// Pro captures a live repaint boundary and owns export workers until dispose.
/// Hold the exiting route in its reverse (non-interactive) transition while
/// capture finishes. Translate it outside the viewport so it can still paint.
/// Quick edit owns its decoded frame and can dispose immediately.
class _EditorRoute extends MaterialPageRoute<_Export> {
  _EditorRoute(this.action, Uint8List bytes, String name, bool ask)
      : super(
          allowSnapshotting: false,
          builder: (context) => action == ImageEditAction.crop
              ? ExtendedImageEditorPage(
                  imageBytes: bytes,
                  fileName: name,
                  onExport: (render) => _save(context, ask, render))
              : ImageEditorPage(
                  imageBytes: bytes,
                  showSaveDialog: ask,
                  onExport: (render) => _save(context, ask, render)),
        );

  final ImageEditAction action;
  bool _capturing = false;

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  bool didPop(_Export? result) {
    _capturing = result != null && action == ImageEditAction.edit;
    final popped = super.didPop(result);
    if (_capturing) {
      // An intermediate value both stops the reverse animation and notifies
      // the modal barrier and transition builder that this route is exiting.
      controller!.value = 0.5;
    } else if (result != null) {
      controller!.value = 0;
    }
    return popped;
  }

  @override
  Widget buildModalBarrier() =>
      _capturing ? const SizedBox.shrink() : super.buildModalBarrier();

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    return ExcludeSemantics(
        excluding: _capturing,
        child: FractionalTranslation(
            translation: _capturing ? const Offset(2, 0) : Offset.zero,
            child: super.buildTransitions(
                context, animation, secondaryAnimation, child)));
  }

  void finishExport() {
    if (_capturing && navigator != null) controller!.value = 0;
  }
}

class ImageSaveProgress extends StatelessWidget {
  const ImageSaveProgress(
      {super.key, required this.saving, required this.child});
  final bool saving;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.passthrough, children: [
      child,
      if (saving)
        Positioned.fill(
            child: IgnorePointer(
                child: Center(
          key: const Key('pending_image_save'),
          child: DecoratedBox(
            decoration: const BoxDecoration(
                color: Colors.black54, shape: BoxShape.circle),
            child: Padding(
                padding: const EdgeInsets.all(6),
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                      semanticsLabel:
                          AppLocalizations.of(context)!.imageEditorDoneLoading),
                )),
          ),
        ))),
    ]);
  }
}
