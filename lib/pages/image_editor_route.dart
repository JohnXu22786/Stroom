import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'extended_image_editor_page.dart';
import 'image_editor_page.dart';

enum ImageEditAction { crop, edit }

/// Both editors return null on cancellation. Only gallery edits need a
/// destination choice. Chat and OCR replace the selected image in memory.
Future<ImageEditorResult?> openImageEditor(
  BuildContext context, {
  required ImageEditAction action,
  required Uint8List imageBytes,
  required String fileName,
  bool showSaveDialog = false,
}) async {
  switch (action) {
    case ImageEditAction.edit:
      return Navigator.push<ImageEditorResult>(
        context,
        MaterialPageRoute(
          builder: (_) => ImageEditorPage(
            imageBytes: imageBytes,
            showSaveDialog: showSaveDialog,
          ),
        ),
      );
    case ImageEditAction.crop:
      final bytes = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(
          builder: (_) => ExtendedImageEditorPage(
            imageBytes: imageBytes,
            fileName: fileName,
          ),
        ),
      );
      if (bytes == null || !context.mounted) return null;
      final destination = showSaveDialog
          ? await showImageSaveDialog(context)
          : SaveAction.overwrite;
      if (destination == null || destination == SaveAction.cancel) return null;
      return ImageEditorResult(
        editedBytes: bytes,
        isSaveAs: destination == SaveAction.saveAs,
      );
  }
}
