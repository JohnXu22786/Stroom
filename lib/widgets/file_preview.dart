import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:extended_image/extended_image.dart';

import '../models/chat_message.dart';
import '../utils/format_file_size.dart';

import 'constrained_text.dart';

class FilePreviewChip extends StatelessWidget {
  final Attachment attachment;
  final Uint8List? imageBytes;
  final bool immediateImage;
  final VoidCallback? onRemove;
  final VoidCallback? onTap;

  const FilePreviewChip({
    super.key,
    required this.attachment,
    this.imageBytes,
    this.immediateImage = false,
    this.onRemove,
    this.onTap,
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
    final isImage = attachment.fileType == 'image' && imageBytes != null;
    final cs = Theme.of(context).colorScheme;

    return Container(
      constraints: const BoxConstraints(maxWidth: 300),
      margin: const EdgeInsets.only(right: 8),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: isImage ? 64 : 48,
                    height: 48,
                    child: isImage
                        ? immediateImage
                              ? Image.memory(
                                  imageBytes!,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                  errorBuilder: (_, __, ___) =>
                                      const Icon(Icons.image_outlined),
                                )
                              : ExtendedImage.memory(
                                  imageBytes!,
                                  fit: BoxFit.cover,
                                  loadStateChanged: (state) {
                                    if (state.extendedImageLoadState ==
                                        LoadState.failed) {
                                      return const Icon(Icons.image_outlined);
                                    }
                                    return null;
                                  },
                                )
                        : ColoredBox(
                            color: cs.surfaceContainerHighest,
                            child: Icon(
                              _fileIcon(),
                              size: 24,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: isImage ? 120 : 136,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedText(
                        attachment.fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: cs.onSurface),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatFileSize(attachment.fileSize),
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onRemove != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: MaterialLocalizations.of(context)
                        .deleteButtonTooltip,
                    onPressed: onRemove,
                    icon: Icon(Icons.close, color: cs.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
