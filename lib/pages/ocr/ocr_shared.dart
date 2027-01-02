import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:extended_image/extended_image.dart';

import '../../utils/ocr_image_payload.dart';

import '../../widgets/constrained_text.dart';

// ============================================================================
// SelectedImage Model
// ============================================================================

/// Import quality for images sent to OCR.
enum OcrImageImportMode {
  /// Keep source bytes unless OCR validation must normalize orientation.
  automatic,

  /// Keep the existing 2048-pixel, quality-90 import defaults.
  standard,

  /// Use the width and quality selected in the OCR task menu.
  custom,

  /// Ask the picker for original dimensions and quality.
  original;

  double? get maxWidth => this == OcrImageImportMode.standard ? 2048 : null;
  double? get maxHeight => this == OcrImageImportMode.standard ? 2048 : null;
  int? get imageQuality => this == OcrImageImportMode.standard ? 90 : null;
}

/// Represents a single selected image for OCR processing.
class SelectedImage {
  final Uint8List bytes;
  final String format;
  final bool isPrepared;
  final int? width;
  final int? height;

  /// Original source name if imported from system/album, null if temp (camera).
  final String? sourceName;
  final Object _selectionIdentity;

  SelectedImage({required this.bytes, this.format = 'jpeg', this.sourceName})
      : isPrepared = false,
        width = null,
        height = null,
        _selectionIdentity = Object();

  SelectedImage.fromPayload({required OcrImagePayload payload, this.sourceName})
      : bytes = payload.bytes,
        format = payload.format,
        isPrepared = true,
        width = payload.width,
        height = payload.height,
        _selectionIdentity = Object();

  SelectedImage._edited(
    OcrImagePayload payload,
    this.sourceName,
    Object selectionIdentity,
  )   : bytes = payload.bytes,
        format = payload.format,
        isPrepared = true,
        width = payload.width,
        height = payload.height,
        _selectionIdentity = selectionIdentity;

  /// True when [other] is the same selected image, even after an edit replaces
  /// this immutable value with an updated payload.
  bool hasSameSelectionAs(SelectedImage other) =>
      identical(_selectionIdentity, other._selectionIdentity);

  /// Creates an edited image with MIME derived from its output bytes while
  /// retaining the imported filename and selection identity.
  SelectedImage withEditedPayload(OcrImagePayload payload) =>
      SelectedImage._edited(payload, sourceName, _selectionIdentity);
}

// ============================================================================
// ChoiceCard — reusable card with icon, title, subtitle
// ============================================================================

class ChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;
  final bool expandSubtitle;

  const ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
    this.expandSubtitle = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 2),
                    if (expandSubtitle)
                      Text(
                        subtitle,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      )
                    else
                      ConstrainedText(
                        subtitle,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 20, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// ImageGridItem — individual image in grid with tap/remove
// ============================================================================

class ImageGridItem extends StatelessWidget {
  final SelectedImage image;
  final Uint8List? previewBytes;
  final int index;
  final int totalCount;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final bool isDimmed;
  final bool isHoverTarget;

  const ImageGridItem({
    super.key,
    required this.image,
    this.previewBytes,
    required this.index,
    required this.totalCount,
    required this.onTap,
    required this.onRemove,
    this.isDimmed = false,
    this.isHoverTarget = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: isDimmed ? 0.5 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: isHoverTarget
                ? Border.all(color: cs.primary, width: 2.5)
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ExtendedImage.memory(
                  previewBytes ?? image.bytes,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  loadStateChanged: (state) {
                    if (state.extendedImageLoadState == LoadState.failed) {
                      return Container(
                        color: cs.surfaceContainerHigh,
                        child: const Icon(
                          Icons.broken_image,
                          color: Colors.grey,
                        ),
                      );
                    }
                    return null;
                  },
                ),
                Positioned(
                  top: 2,
                  right: 2,
                  child: GestureDetector(
                    onTap: onRemove,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                  ),
                ),
                if (totalCount > 1)
                  Positioned(
                    bottom: 4,
                    left: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
