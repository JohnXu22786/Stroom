import 'package:flutter/material.dart';

import '../models/chat_message.dart';
import '../pages/attachment_health_page.dart';
import '../l10n/app_localizations.dart';
import '../utils/chat_thumbnail_loader.dart';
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
  final Object? previewHeroTag;
  final VoidCallback? onMore;

  const MessageAttachmentPreview({
    super.key,
    required this.attachment,
    required this.onTap,
    this.previewHeroTag,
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
                          identity: attachment.hash.isNotEmpty
                              ? attachment.hash
                              : attachment.storagePath,
                          fileIcon: _fileIcon(),
                          heroTag: previewHeroTag,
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
  final String identity;
  final IconData fileIcon;
  final Object? heroTag;

  const _ImageThumbnail({
    required this.storagePath,
    required this.identity,
    required this.fileIcon,
    this.heroTag,
  });

  @override
  State<_ImageThumbnail> createState() => _ImageThumbnailState();
}

class _ImageThumbnailState extends State<_ImageThumbnail> {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final preview = ChatThumbnailPreview(
      identity: widget.identity,
      storagePath: widget.storagePath,
      size: 768,
      placeholder: Icon(widget.fileIcon, size: 36, color: cs.onSurfaceVariant),
    );
    final heroTag = widget.heroTag;
    return heroTag == null ? preview : Hero(tag: heroTag, child: preview);
  }
}
