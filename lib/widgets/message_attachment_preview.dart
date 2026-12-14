import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:extended_image/extended_image.dart';

import '../models/chat_message.dart';
import '../pages/attachment_health_page.dart';
import '../l10n/app_localizations.dart';
import '../services/attachment_storage.dart';
import '../utils/format_file_size.dart';

import 'constrained_text.dart';

/// A larger, clickable attachment preview chip for sent messages.
///
/// Shows a thumbnail for images (loaded async from storage) or a
/// file-type icon for other files, along with the file name and size.
/// Tapping the chip triggers [onTap] to open the full preview.
class MessageAttachmentPreview extends StatelessWidget {
  final Attachment attachment;
  final VoidCallback onTap;

  const MessageAttachmentPreview({
    super.key,
    required this.attachment,
    required this.onTap,
  });

  IconData _fileIcon() {
    switch (attachment.fileType) {
      case 'image':
        return Icons.image_outlined;
      case 'audio':
        return Icons.audiotrack_outlined;
      case 'video':
        return Icons.videocam_outlined;
      case 'document':
        return Icons.insert_drive_file_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (attachment.missingOriginal) {
      final s = AppLocalizations.of(context)!;
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 200),
        child: OutlinedButton.icon(
          icon: const Icon(Icons.link_off),
          label: ConstrainedText(
              '${s.attachmentMissing} · ${s.attachmentRelink} · ${attachment.fileName}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => AttachmentHealthPage(focusId: attachment.id),
          )),
        ),
      );
    }
    final isImage = attachment.fileType == 'image';
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Thumbnail / icon area
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: 48,
                minHeight: 48,
                maxWidth: isImage ? 160 : 80,
                maxHeight: isImage ? 88 : 80,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: cs.outlineVariant, width: 0.5),
                ),
                clipBehavior: Clip.antiAlias,
                child: isImage
                    ? _ImageThumbnail(
                        storagePath: attachment.storagePath,
                        fileIcon: _fileIcon(),
                      )
                    : SizedBox(
                        width: 80,
                        height: 80,
                        child: Icon(
                          _fileIcon(),
                          size: 36,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 4),
            // File name
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isImage ? 160 : 80),
              child: ConstrainedText(
                attachment.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: cs.onSurface,
                ),
              ),
            ),
            // File size
            ConstrainedText(
              formatFileSize(attachment.fileSize),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 9, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// Internal widget that loads and displays an image thumbnail from storage.
/// Uses StatefulWidget to cache the async future and avoid flickering on rebuild.
class _ImageThumbnail extends StatefulWidget {
  final String storagePath;
  final IconData fileIcon;

  const _ImageThumbnail({required this.storagePath, required this.fileIcon});

  @override
  State<_ImageThumbnail> createState() => _ImageThumbnailState();
}

class _ImageThumbnailState extends State<_ImageThumbnail> {
  late Future<Uint8List?> _loadFuture;

  @override
  void initState() {
    super.initState();
    _loadFuture = AttachmentStorage.readFile(widget.storagePath);
  }

  @override
  void didUpdateWidget(covariant _ImageThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storagePath != widget.storagePath) {
      _loadFuture = AttachmentStorage.readFile(widget.storagePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FutureBuilder<Uint8List?>(
      future: _loadFuture,
      builder: (ctx, snap) {
        if (snap.connectionState == ConnectionState.done &&
            snap.hasData &&
            snap.data != null) {
          return ExtendedImage.memory(
            snap.data!,
            fit: BoxFit.contain,
            loadStateChanged: (state) {
              if (state.extendedImageLoadState == LoadState.failed) {
                return Icon(
                  widget.fileIcon,
                  size: 36,
                  color: cs.onSurfaceVariant,
                );
              }
              return null;
            },
          );
        }
        return const SizedBox(
          width: 48,
          height: 48,
          child: Icon(Icons.image_outlined, size: 36),
        );
      },
    );
  }
}
