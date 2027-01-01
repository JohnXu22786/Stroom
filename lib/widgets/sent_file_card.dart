import 'package:characters/characters.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import '../models/chat_message.dart';
import '../utils/format_file_size.dart';

/// Compact attachment card used for non-media files in sent chat messages.
class SentFileCard extends StatelessWidget {
  final Attachment attachment;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  const SentFileCard({
    super.key,
    required this.attachment,
    required this.onTap,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final availableWidth = LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth =
            constraints.hasBoundedWidth ? constraints.maxWidth : screenWidth;
        final width =
            maxWidth < screenWidth * 2 / 3 ? maxWidth : screenWidth * 2 / 3;
        return UnconstrainedBox(
          alignment: AlignmentDirectional.centerStart,
          constrainedAxis: Axis.vertical,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: _card(context, colors),
          ),
        );
      },
    );
    return availableWidth;
  }

  Widget _card(BuildContext context, ColorScheme colors) {
    final borderRadius = BorderRadius.circular(12);
    final sizeLabel = formatFileSize(attachment.fileSize);
    final card = Material(
      key: const ValueKey('sent-file-card-surface'),
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: borderRadius,
        side: BorderSide(color: colors.outlineVariant, width: 0.7),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: borderRadius,
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 68;
            final inset =
                constraints.maxWidth < 48 ? 2.0 : (compact ? 4.0 : 8.0);
            final badgeSize = !compact
                ? 30.0
                : constraints.maxWidth < 28
                    ? 0.0
                    : constraints.maxWidth < 48
                        ? 16.0
                        : 24.0;
            final gap = compact
                ? (constraints.maxWidth < 48
                    ? 0.0
                    : (constraints.maxWidth - inset * 2 - badgeSize)
                        .clamp(0, 4)
                        .toDouble())
                : 8.0;
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: inset, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (badgeSize >= 16)
                    _FileTypeBadge(
                      attachment: attachment,
                      colors: colors,
                      size: badgeSize,
                    ),
                  SizedBox(width: gap),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final nameStyle = Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w500,
                                      color: colors.onSurface,
                                    ) ??
                                const TextStyle(fontWeight: FontWeight.w500);
                            final sizeStyle = Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                        color: colors.onSurfaceVariant) ??
                                const TextStyle();
                            final scaler = MediaQuery.textScalerOf(context);
                            final direction = Directionality.of(context);
                            final sizePainter = TextPainter(
                              text: TextSpan(
                                  text: '· $sizeLabel', style: sizeStyle),
                              maxLines: 1,
                              textDirection: direction,
                              textScaler: scaler,
                            )..layout();
                            final sizeWidth = sizePainter.width;
                            sizePainter.dispose();
                            final inlineTitleWidth =
                                constraints.maxWidth - sizeWidth - 6;
                            final inlineTitle = _middleEllipsis(
                              attachment.fileName,
                              inlineTitleWidth,
                              nameStyle,
                              scaler,
                              direction,
                            );
                            final inline = inlineTitleWidth >= 0 &&
                                (attachment.fileName == inlineTitle ||
                                    !inlineTitle.startsWith('…'));
                            final title = inline
                                ? inlineTitle
                                : _middleEllipsis(
                                    attachment.fileName,
                                    constraints.maxWidth,
                                    nameStyle,
                                    scaler,
                                    direction,
                                  );
                            final titleText = Text(
                              title,
                              key: const ValueKey('sent-file-name'),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.clip,
                              style: nameStyle,
                            );
                            return Tooltip(
                              message: attachment.fileName,
                              triggerMode: TooltipTriggerMode.manual,
                              child: Semantics(
                                label: attachment.fileName,
                                child: ExcludeSemantics(
                                  child: inline
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                              fit: FlexFit.loose,
                                              child: titleText,
                                            ),
                                            const SizedBox(width: 6),
                                            Text('· $sizeLabel',
                                                maxLines: 1,
                                                softWrap: false,
                                                style: sizeStyle),
                                          ],
                                        )
                                      : Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            titleText,
                                            _fileSizeLabel(
                                              context,
                                              sizeLabel,
                                              sizeStyle,
                                              constraints.maxWidth,
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  if (onMore != null) ...[
                    const SizedBox(width: 2),
                    IconButton(
                      tooltip: MaterialLocalizations.of(context)
                          .showMenuTooltip,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 36,
                        height: 36,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: onMore,
                      icon: Icon(
                        Icons.more_vert,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
    final more = onMore;
    if (more == null) return card;
    final action = CustomSemanticsAction(
      label: MaterialLocalizations.of(context).showMenuTooltip,
    );
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.contextMenu): _ShowMoreIntent(),
        SingleActivator(LogicalKeyboardKey.f10, shift: true): _ShowMoreIntent(),
      },
      child: Actions(
        actions: {
          _ShowMoreIntent: CallbackAction<_ShowMoreIntent>(
            onInvoke: (_) {
              more();
              return null;
            },
          ),
        },
        child: FocusableActionDetector(
          child: Semantics(
            customSemanticsActions: {action: more},
            child: GestureDetector(
              onSecondaryTap: more,
              child: card,
            ),
          ),
        ),
      ),
    );
  }

  String _middleEllipsis(
    String value,
    double maxWidth,
    TextStyle style,
    TextScaler textScaler,
    TextDirection direction,
  ) {
    final clusters = value.characters.toList();
    if (clusters.isEmpty) return value;
    bool fits(String candidate) {
      final painter = TextPainter(
        text: TextSpan(text: candidate, style: style),
        maxLines: 1,
        textDirection: direction,
        textScaler: textScaler,
      )..layout();
      final fitsWidth = painter.width <= maxWidth;
      painter.dispose();
      return fitsWidth;
    }

    if (fits(value)) return value;

    final extensionIndex = value.lastIndexOf('.');
    var suffix = extensionIndex < 0 ? '' : value.substring(extensionIndex);
    if (extensionIndex >= 0) {
      final stem = value.substring(0, extensionIndex);
      final version = RegExp(r'\d{1,4}(?:[-_][^._-]+)*$').firstMatch(stem);
      if (version != null) {
        var start = version.start;
        if (start > 0 && stem[start - 1].toLowerCase() == 'v') start--;
        suffix = '${stem.substring(start)}$suffix';
      }
    }
    final suffixCount =
        suffix.characters.length.clamp(0, clusters.length).toInt();

    var startCount = 1;
    var endCount = suffixCount;
    var candidate = '${clusters.first}…'
        '${clusters.skip(clusters.length - endCount).join()}';
    if (!fits(candidate)) {
      startCount = 0;
      while (endCount > 0 &&
          !fits('…${clusters.skip(clusters.length - endCount).join()}')) {
        endCount--;
      }
      if (endCount == 0) return '…';
    }
    var addToStart = true;
    var startFailed = false;
    var endFailed = false;
    while (startCount + endCount < clusters.length) {
      if (startFailed && endFailed) break;
      final canAddStart =
          !startFailed && startCount < clusters.length - endCount;
      final canAddEnd = !endFailed && endCount < clusters.length - startCount;
      if (addToStart && !canAddStart || !addToStart && !canAddEnd) {
        addToStart = !addToStart;
        continue;
      }
      final testStart = startCount + (addToStart ? 1 : 0);
      final testEnd = endCount + (addToStart ? 0 : 1);
      candidate = '${clusters.take(testStart).join()}…'
          '${clusters.skip(clusters.length - testEnd).join()}';
      if (!fits(candidate)) {
        if (addToStart) {
          startFailed = true;
        } else {
          endFailed = true;
        }
        addToStart = !addToStart;
        continue;
      }
      startCount = testStart;
      endCount = testEnd;
      startFailed = false;
      endFailed = false;
      addToStart = !addToStart;
    }
    return '${clusters.take(startCount).join()}…'
        '${clusters.skip(clusters.length - endCount).join()}';
  }

  Widget _fileSizeLabel(
    BuildContext context,
    String value,
    TextStyle style,
    double availableWidth,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: value, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final fits = painter.width <= availableWidth;
    painter.dispose();
    if (fits) return Text(value, style: style);
    return Semantics(
      label: value,
      child: ExcludeSemantics(
        child: Wrap(
          children: value.characters
              .map((cluster) => Text(cluster, style: style))
              .toList(),
        ),
      ),
    );
  }
}

class _ShowMoreIntent extends Intent {
  const _ShowMoreIntent();
}

class _FileTypeBadge extends StatelessWidget {
  final Attachment attachment;
  final ColorScheme colors;
  final double size;

  const _FileTypeBadge({
    required this.attachment,
    required this.colors,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final extension = attachment.fileName.split('.').last.toLowerCase();
    final isPdf =
        extension == 'pdf' || attachment.mimeType == 'application/pdf';
    if (isPdf) {
      final labelFits =
          MediaQuery.textScalerOf(context).scale(9) <= size * 0.45;
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: labelFits
            ? Text(
                'PDF',
                style: TextStyle(
                  color: colors.onErrorContainer,
                  fontSize: size < 24 ? 6 : 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              )
            : Icon(
                Icons.picture_as_pdf_outlined,
                size: size * 0.7,
                color: colors.onErrorContainer,
              ),
      );
    }
    final icon = switch (extension) {
      'doc' || 'docx' || 'odt' => Icons.description_outlined,
      'xls' || 'xlsx' || 'csv' => Icons.table_chart_outlined,
      'ppt' || 'pptx' => Icons.slideshow_outlined,
      'zip' || 'gz' || '7z' || 'rar' => Icons.folder_zip_outlined,
      'txt' || 'md' || 'rtf' => Icons.article_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
    return SizedBox(
      width: size,
      height: size,
      child: Icon(icon,
          size: size < 22 ? size * 0.75 : 22, color: colors.onSurfaceVariant),
    );
  }
}
