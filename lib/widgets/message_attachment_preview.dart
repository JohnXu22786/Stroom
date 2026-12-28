import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:extended_image/extended_image.dart';

import '../models/chat_message.dart';
import '../pages/attachment_health_page.dart';
import '../l10n/app_localizations.dart';
import '../services/attachment_storage.dart';
import '../utils/format_file_size.dart';

import 'constrained_text.dart';

/// A compact, clickable attachment card for sent messages.
///
/// Shows a thumbnail for images (loaded async from storage) or a
/// file-type icon for other files, along with the file name and size.
/// Tapping the chip triggers [onTap] to open the full preview.
class MessageAttachmentPreview extends StatelessWidget {
  final Attachment attachment;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  const MessageAttachmentPreview({
    super.key,
    required this.attachment,
    required this.onTap,
    this.onMore,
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
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => AttachmentHealthPage(focusId: attachment.id),
            ),
          ),
        ),
      );
    }
    final isImage = attachment.fileType == 'image';
    final cs = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      margin: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: isImage
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(16),
                      ),
                      child: SizedBox(
                        height: 168,
                        child: _ImageThumbnail(
                          storagePath: attachment.storagePath,
                          fileIcon: _fileIcon(),
                        ),
                      ),
                    ),
                    _details(context, cs, isImage: true),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 56,
                          height: 56,
                          child: ColoredBox(
                            color: cs.surfaceContainerHighest,
                            child: Icon(
                              _fileIcon(),
                              size: 28,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: _details(context, cs, isImage: false)),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _details(
    BuildContext context,
    ColorScheme cs, {
    required bool isImage,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(isImage ? 12 : 0, 8, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedText(
                  attachment.fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  formatFileSize(attachment.fileSize),
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ),
          ),
          if (onMore != null)
            IconButton(
              tooltip: MaterialLocalizations.of(context).showMenuTooltip,
              onPressed: onMore,
              icon: Icon(Icons.more_vert, color: cs.onSurfaceVariant),
            ),
        ],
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
            fit: BoxFit.cover,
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
