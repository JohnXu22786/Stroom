import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../models/chat_message.dart';
import '../utils/chat_thumbnail_loader.dart';
import 'pending_video_thumbnail.dart';

/// A compact, horizontally scrollable row of media sent with a user message.
///
/// The viewport shrinks to fit a short row and grows to the available message
/// width when there are more thumbnails, leaving the next item partially
/// visible as an affordance to scroll.
class SentMediaStrip extends StatelessWidget {
  const SentMediaStrip({
    super.key,
    required this.attachments,
    required this.onTap,
    required this.onMore,
    required this.heroTagFor,
  });

  static const double thumbnailSize = 72;
  static const double spacing = 6;

  final List<Attachment> attachments;
  final ValueChanged<Attachment> onTap;
  final ValueChanged<Attachment> onMore;
  final Object? Function(Attachment) heroTagFor;

  @override
  Widget build(BuildContext context) {
    if (attachments.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = attachments.length * thumbnailSize +
            (attachments.length - 1) * spacing;
        final viewportWidth = contentWidth < constraints.maxWidth
            ? contentWidth
            : constraints.maxWidth;
        return Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            key: const ValueKey('user-message-media-strip'),
            width: viewportWidth,
            height: thumbnailSize,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                dragDevices: const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                },
              ),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  itemCount: attachments.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(width: spacing),
                  itemBuilder: (context, index) {
                    final attachment = attachments[index];
                    return _SentMediaThumbnail(
                      key: ValueKey('sent-media-attachment-${attachment.id}'),
                      attachment: attachment,
                      heroTag: heroTagFor(attachment),
                      onTap: () => onTap(attachment),
                      onMore: () => onMore(attachment),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SentMediaThumbnail extends StatelessWidget {
  const _SentMediaThumbnail({
    super.key,
    required this.attachment,
    required this.heroTag,
    required this.onTap,
    required this.onMore,
  });

  final Attachment attachment;
  final Object? heroTag;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final identity =
        attachment.hash.isNotEmpty ? attachment.hash : attachment.storagePath;
    final thumbnail = attachment.fileType == 'video'
        ? PendingVideoThumbnail(attachment: attachment, compact: false)
        : ChatThumbnailPreview(
            identity: identity,
            storagePath: attachment.storagePath,
            size: 256,
            placeholder: const Icon(Icons.image_outlined, size: 28),
          );
    final taggedThumbnail = attachment.fileType == 'image' && heroTag != null
        ? Hero(tag: heroTag!, child: thumbnail)
        : thumbnail;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: SentMediaStrip.thumbnailSize,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              label: attachment.fileName,
              image: true,
              button: true,
              onTap: onTap,
              onLongPress: onMore,
              customSemanticsActions: {
                CustomSemanticsAction(
                  label: MaterialLocalizations.of(context).showMenuTooltip,
                ): onMore,
              },
              child: GestureDetector(
                onLongPress: onMore,
                onSecondaryTap: onMore,
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: InkWell(
                    onTap: onTap,
                    child: taggedThumbnail,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
