import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'package:pro_image_editor/features/main_editor/widgets/main_editor_appbar.dart';

import '../widgets/constrained_text.dart';

// ====================================================================
// Public types
// ====================================================================

/// Result returned by the image editor.
///
/// [editedBytes] contains the edited image bytes.
/// [isSaveAs] is `true` when the user chose "另存为" (save as new copy),
/// and `false` when the user chose "覆盖" (overwrite original).
class ImageEditorResult {
  final Uint8List editedBytes;
  final bool isSaveAs;

  const ImageEditorResult({required this.editedBytes, required this.isSaveAs});
}

/// Actions for save/discard dialogs.
///
/// Public for testability.
enum SaveAction {
  overwrite,
  saveAs,
  cancel,

  /// Save the original photo (camera flow, no edits made).
  save,

  /// Discard the original photo (camera flow).
  discard,
}

/// Shows the save-as/overwrite dialog and returns the user's choice.
///
/// Extracted as a standalone function for testability.
Future<SaveAction?> showImageSaveDialog(BuildContext context) {
  return showDialog<SaveAction>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.grey[900],
      title: ConstrainedText(
        AppLocalizations.of(context)!.imageEditorSaveImageTitle,
        style: TextStyle(color: Colors.white),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: Text(
        AppLocalizations.of(context)!.imageEditorSaveImagePrompt,
        style: TextStyle(color: Colors.white70),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, SaveAction.cancel),
          child: ConstrainedText(
            AppLocalizations.of(context)!.actionCancel,
            style: TextStyle(color: Colors.white54),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, SaveAction.overwrite),
          child: ConstrainedText(
            AppLocalizations.of(context)!.imageEditorOverwrite,
            style: TextStyle(color: Colors.blue),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, SaveAction.saveAs),
          child: ConstrainedText(
            AppLocalizations.of(context)!.imageEditorSaveAs,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

/// Shows a save-or-discard dialog for photos taken from camera.
///
/// This is shown when the user presses X in the main editor without having
/// made any edits, and the photo came from the camera (not gallery).
///
/// Returns [SaveAction.save] to keep the original photo,
/// [SaveAction.discard] to discard it, or [SaveAction.cancel] to return
/// to the editor.
Future<SaveAction?> showDiscardOrSaveDialog(BuildContext context) {
  return showDialog<SaveAction>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.grey[900],
      title: ConstrainedText(
        AppLocalizations.of(context)!.imageEditorSavePhotoTitle,
        style: TextStyle(color: Colors.white),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: Text(
        AppLocalizations.of(context)!.imageEditorSavePhotoPrompt,
        style: TextStyle(color: Colors.white70),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, SaveAction.cancel),
          child: ConstrainedText(
            AppLocalizations.of(context)!.actionCancel,
            style: TextStyle(color: Colors.white54),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, SaveAction.discard),
          child: ConstrainedText(
            AppLocalizations.of(context)!.imageEditorDiscard,
            style: TextStyle(color: Colors.redAccent),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, SaveAction.save),
          child: ConstrainedText(
            AppLocalizations.of(context)!.actionSave,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

// ====================================================================
// ImageEditorPage
// ====================================================================

/// Builds the [ProImageEditorConfigs] used by [ImageEditorPage].
///
/// Extracted as a standalone function for testability.
///
/// - The main editor's top-right button is a **save** icon ([Icons.save]):
///   pressing it saves the edited image (via the save dialog). Sub-editors
///   (crop, paint, text, ...) keep their checkmark confirm buttons
///   ([Icons.done] by default) — a checkmark means "apply this edit",
///   the save icon means "save the image".
/// - The built-in loading dialog (shown while the final image is being
///   generated) uses a localized message so the user gets clear feedback
///   during the processing.
ProImageEditorConfigs buildImageEditorConfigs(AppLocalizations strings) {
  return ProImageEditorConfigs(
    designMode: ImageEditorDesignMode.material,
    mainEditor: MainEditorConfigs(icons: MainEditorIcons(doneIcon: Icons.save)),
    i18n: I18n(
      done: strings.actionSave,
      doneLoadingMsg: strings.imageEditorDoneLoading,
    ),
  );
}

/// Image editor page powered by [ProImageEditor].
///
/// Takes [imageBytes] as input, applies edits, and pops with an
/// [ImageEditorResult] (or pops with `null` if cancelled).
///
/// When [fromCamera] is `true`, pressing X without editing will prompt
/// the user to save or discard the original photo instead of silently
/// discarding it.
class ImageEditorPage extends StatefulWidget {
  final Uint8List imageBytes;
  final bool fromCamera;
  final Future<void> Function(Future<Uint8List> Function() render)? onExport;

  /// When `true` (default), shows the save dialog (overwrite / save-as) after
  /// editing completes. When `false`, the edited bytes are returned directly
  /// without asking the user (used by OCR page to overwrite in-memory data).
  final bool showSaveDialog;

  const ImageEditorPage({
    super.key,
    required this.imageBytes,
    this.fromCamera = false,
    this.onExport,
    this.showSaveDialog = true,
  });

  @override
  State<ImageEditorPage> createState() => _ImageEditorPageState();
}

class _ImageEditorPageState extends State<ImageEditorPage> {
  /// Holds the edited image bytes after editing is complete.
  Uint8List? _editedBytes;

  /// Called when the user completes editing inside [ProImageEditor].
  Future<void> _onImageEditingComplete(Uint8List bytes) async {
    _editedBytes = bytes;
  }

  /// Called when the editor is about to close.
  ///
  /// For sub-editor modes (blur, crop, etc.), we let the sub-editor close
  /// by popping from the Navigator (the sub-editor is pushed as a route
  /// on the same Navigator when [enableSubEditorPage] is false).
  ///
  /// For the main editor mode:
  /// - If edits were made, show the save dialog.
  /// - If no edits were made and the photo came from camera, show a
  ///   save-or-discard dialog to avoid losing the captured photo.
  /// - Otherwise (no edits, gallery source), pop with `null`.
  void _onCloseEditor(EditorMode editorMode) {
    // Sub-editor modes — pop the sub-editor route from the Navigator.
    if (editorMode != EditorMode.main) {
      Navigator.pop(context);
      return;
    }

    if (_editedBytes != null && !widget.showSaveDialog) {
      // showSaveDialog is false — return bytes directly (OCR flow).
      final bytes = _editedBytes;
      if (bytes != null) {
        Navigator.pop(
          context,
          ImageEditorResult(editedBytes: bytes, isSaveAs: false),
        );
      } else {
        Navigator.pop(context, null);
      }
      return;
    }

    if (_editedBytes != null) {
      // Editing completed — show the save dialog.
      _showSaveDialog();
    } else if (widget.fromCamera) {
      // Came from camera with no edits — ask whether to save the original.
      _showDiscardOrSaveDialog();
    } else {
      // User cancelled — pop with null.
      Navigator.pop(context, null);
    }
  }

  /// Shows the save dialog and pops the page with the user's choice.
  Future<void> _showSaveDialog() async {
    if (!mounted) return;

    final result = await showImageSaveDialog(context);

    if (!mounted) return;

    if (result == null || result == SaveAction.cancel) {
      // User cancelled the save dialog — return to editor.
      return;
    }

    final bytes = _editedBytes;
    if (bytes == null) return;

    Navigator.pop(
      context,
      ImageEditorResult(
        editedBytes: bytes,
        isSaveAs: result == SaveAction.saveAs,
      ),
    );
  }

  /// Shows the save-or-discard dialog for camera-originated photos.
  Future<void> _showDiscardOrSaveDialog() async {
    if (!mounted) return;

    final result = await showDiscardOrSaveDialog(context);

    if (!mounted) return;

    if (result == null || result == SaveAction.cancel) {
      // User cancelled — return to editor.
      return;
    }

    if (result == SaveAction.save) {
      // Save the original (unedited) photo.
      Navigator.pop(
        context,
        ImageEditorResult(editedBytes: widget.imageBytes, isSaveAs: false),
      );
    } else {
      // Discard — pop with null.
      Navigator.pop(context, null);
    }
  }

  bool _saving = false;

  Future<void> _save(ProImageEditorState editor) async {
    if (_saving ||
        editor.isSubEditorOpen ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _saving = true;
    // Pro handles shortcuts globally, even under the destination dialog.
    editor.removeKeyEventListener();
    try {
      await widget.onExport!(() async {
        await editor.commitInlineTextEdit();
        if (!editor.mounted) return Uint8List(0);
        editor.layerInteractionManager.clearSelectedLayers();
        await WidgetsBinding.instance.endOfFrame;
        if (!editor.mounted || editor.isSubEditorOpen) return Uint8List(0);
        return editor.captureEditorImage();
      });
    } finally {
      if (mounted &&
          editor.mounted &&
          ModalRoute.of(context)?.isCurrent == true) {
        editor.initKeyEventListener();
        _saving = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    var configs = buildImageEditorConfigs(AppLocalizations.of(context)!);
    // Reuse the plugin's toolbar, but call its public capture API directly:
    // doneEditing installs a modal loading overlay on the shared Navigator.
    if (widget.onExport != null) {
      configs = configs.copyWith(mainEditor: configs.mainEditor.copyWith(
        widgets: MainEditorWidgets(appBar: (editor, stream) {
          if (editor.hasSelectedLayers &&
              configs.layerInteraction.hideToolbarOnInteraction) {
            return null;
          }
          return ReactiveAppbar(
              stream: stream,
              builder: (_) => MainEditorAppBar(
                    configs: configs,
                    i18n: configs.i18n,
                    closeEditor: editor.closeEditor,
                    undoAction: editor.undoAction,
                    redoAction: editor.redoAction,
                    doneEditing: () => _save(editor),
                    isInitialized:
                        editor.sizesManager.originalImageSize != null,
                    stateManager: editor.stateManager,
                  ));
        }),
      ));
    }
    return ProImageEditor.memory(
      widget.imageBytes,
      callbacks: ProImageEditorCallbacks(
        onImageEditingComplete: _onImageEditingComplete,
        onCloseEditor: _onCloseEditor,
      ),
      configs: configs,
    );
  }
}
