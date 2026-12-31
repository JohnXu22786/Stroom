import 'dart:typed_data';

import 'package:flutter/material.dart';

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
  Rect? cameraSourceRect,
  Size? cameraImageSize,
  Duration? cameraTransitionDuration,
  VoidCallback? onExportStarted,
}) async {
  final route = _EditorRoute(
    action,
    imageBytes,
    fileName,
    showSaveDialog,
    cameraSourceRect,
    cameraImageSize,
    cameraTransitionDuration,
    onExportStarted,
  );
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
      final strings = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            strings.imageEditorProcessingFailed(
              ImageSaveFailure.reason(strings, error),
            ),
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
  BuildContext context,
  bool ask,
  Future<Uint8List> Function() render,
  VoidCallback? onExportStarted,
) async {
  final destination = ask
      ? await showImageSaveDialog(context)
      : SaveAction.overwrite;
  if (destination == null ||
      destination == SaveAction.cancel ||
      !context.mounted ||
      ModalRoute.of(context)?.isCurrent != true) {
    return;
  }
  onExportStarted?.call();
  Navigator.pop(
    context,
    _Export(Future.sync(render), destination == SaveAction.saveAs),
  );
}

/// Pro captures a live repaint boundary and owns export workers until dispose.
/// Hold the exiting route in its reverse (non-interactive) transition while
/// capture finishes. Translate it outside the viewport so it can still paint.
/// Quick edit owns its decoded frame and can dispose immediately.
class _EditorRoute extends MaterialPageRoute<_Export> {
  _EditorRoute(
    this.action,
    Uint8List bytes,
    String name,
    bool ask,
    this.cameraSourceRect,
    this.cameraImageSize,
    this.cameraTransitionDuration,
    this.onExportStarted,
  ) : imageBytes = bytes,
      super(
        allowSnapshotting: false,
        builder: (context) => action == ImageEditAction.crop
            ? ExtendedImageEditorPage(
                imageBytes: bytes,
                fileName: name,
                onExport: (render) =>
                    _save(context, ask, render, onExportStarted),
              )
            : ImageEditorPage(
                imageBytes: bytes,
                showSaveDialog: ask,
                onExport: (render) =>
                    _save(context, ask, render, onExportStarted),
              ),
      );

  final ImageEditAction action;
  final Uint8List imageBytes;
  final Rect? cameraSourceRect;
  final Size? cameraImageSize;
  final Duration? cameraTransitionDuration;
  final VoidCallback? onExportStarted;
  bool _capturing = false;

  @override
  Duration get transitionDuration =>
      cameraSourceRect != null && cameraTransitionDuration != null
      ? cameraTransitionDuration!
      : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      cameraSourceRect != null && cameraTransitionDuration != null
      ? cameraTransitionDuration!
      : super.reverseTransitionDuration;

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
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final source = cameraSourceRect;
    if (_capturing) {
      return ExcludeSemantics(
        excluding: true,
        child: FractionalTranslation(
          translation: const Offset(2, 0),
          child: super.buildTransitions(
            context,
            animation,
            secondaryAnimation,
            child,
          ),
        ),
      );
    }
    if (source == null) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    final media = MediaQuery.of(context);
    final screen = media.size;
    final available = Rect.fromLTRB(
      0,
      media.padding.top + 72,
      screen.width,
      screen.height - media.padding.bottom - 110,
    );
    final imageAspect = cameraImageSize == null || cameraImageSize!.height == 0
        ? (media.orientation == Orientation.portrait ? 3 / 4 : 4 / 3)
        : cameraImageSize!.width / cameraImageSize!.height;
    final fit = applyBoxFit(
      BoxFit.contain,
      Size(available.width, available.width / imageAspect),
      available.size,
    );
    final destination = Rect.fromCenter(
      center: available.center,
      width: fit.destination.width,
      height: fit.destination.height,
    );
    final tween = RectTween(begin: source, end: destination);
    final imageProgress = CurvedAnimation(
      parent: animation,
      curve: Curves.easeInOutCubic,
    );
    final editorOpacity = CurvedAnimation(
      parent: animation,
      curve: const Interval(.82, 1, curve: Curves.easeInOutCubic),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: animation.value < 1,
          child: ExcludeSemantics(
            excluding: animation.value < 1,
            child: Opacity(opacity: editorOpacity.value, child: child),
          ),
        ),
        AnimatedBuilder(
          animation: Listenable.merge([animation, editorOpacity]),
          builder: (context, _) {
            final rect = tween.evaluate(imageProgress) ?? destination;
            return Positioned.fromRect(
              rect: rect,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 1 - editorOpacity.value,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      26 * (1 - animation.value),
                    ),
                    child: Image.memory(imageBytes, fit: BoxFit.contain),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  void finishExport() {
    if (_capturing && navigator != null) controller!.value = 0;
  }
}

class ImageSaveProgress extends StatelessWidget {
  const ImageSaveProgress({
    super.key,
    required this.saving,
    required this.child,
  });
  final bool saving;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        if (saving)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                key: const Key('pending_image_save'),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                        semanticsLabel: AppLocalizations.of(context)!
                            .imageEditorDoneLoading,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
