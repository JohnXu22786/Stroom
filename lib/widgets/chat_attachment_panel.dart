import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';

import '../l10n/app_localizations.dart';
import 'constrained_text.dart';

/// Shows the File Attachment Panel — a modal bottom sheet with file transfer
/// options and optional composer controls.
///
/// [onPickFromCamera] — called when the camera option is tapped.
/// [onPickFromGallery] — called when the gallery option is tapped.
/// [onPickFromFilePicker] — called when the file picker option is tapped.
/// [onPickFromAppFiles] — called when the app internal file option is tapped.
void showChatAttachmentPanel({
  required BuildContext context,
  WidgetBuilder? settings,
  ValueChanged<Widget>? present,
  required VoidCallback onPickFromCamera,
  required VoidCallback onPickFromGallery,
  required VoidCallback onPickFromFilePicker,
  required VoidCallback onPickFromAppFiles,
}) {
  Widget panel(BuildContext ctx) {
    final cs = Theme.of(ctx).colorScheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.min(640.0, MediaQuery.sizeOf(ctx).height * 0.8),
        ),
        child: _DismissibleAttachmentScrollView(
          child: Padding(
            padding: present == null
                ? const EdgeInsets.fromLTRB(16, 12, 16, 32)
                : const EdgeInsets.all(4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Drag handle ──
                if (present == null)
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.grey[350],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                // ── Title ──
                if (settings != null)
                  Row(children: [
                    const SizedBox(width: 48),
                    Expanded(
                        child: ConstrainedText(
                            AppLocalizations.of(ctx)!.chatAddMenu,
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: Theme.of(ctx)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600))),
                    IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        tooltip: AppLocalizations.of(ctx)!.actionClose,
                        icon: Icon(Icons.close, color: cs.primary, size: 19)),
                  ])
                else
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.attach_file_outlined,
                          size: 18,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ConstrainedText(
                          AppLocalizations.of(context)!.chatAttachmentFile,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                SizedBox(height: settings == null ? 20 : 2),

                // ══════════════════════════════════════════════════
                // File action buttons
                // ══════════════════════════════════════════════════
                LayoutBuilder(
                  builder: (context, constraints) {
                    final actions = [
                      _FileActionButton(
                        flat: settings != null,
                        icon: settings == null
                            ? Icons.camera_alt_outlined
                            : CupertinoIcons.camera,
                        label:
                            AppLocalizations.of(context)!.chatAttachmentCamera,
                        color: Colors.orange,
                        onTap: () {
                          Navigator.pop(context);
                          onPickFromCamera();
                        },
                      ),
                      _FileActionButton(
                        flat: settings != null,
                        icon: settings == null
                            ? Icons.photo_library_outlined
                            : CupertinoIcons.photo,
                        label: AppLocalizations.of(context)!
                            .chatAttachmentDeviceGallery,
                        color: Colors.blue,
                        onTap: () {
                          Navigator.pop(context);
                          onPickFromGallery();
                        },
                      ),
                      _FileActionButton(
                        flat: settings != null,
                        icon: settings == null
                            ? Icons.insert_drive_file_outlined
                            : CupertinoIcons.doc,
                        label: AppLocalizations.of(context)!
                            .chatAttachmentDeviceFiles,
                        color: Colors.green,
                        onTap: () {
                          Navigator.pop(context);
                          onPickFromFilePicker();
                        },
                      ),
                      _FileActionButton(
                        flat: settings != null,
                        icon: settings == null
                            ? Icons.folder_outlined
                            : CupertinoIcons.folder,
                        label: AppLocalizations.of(context)!
                            .chatAttachmentAppFiles,
                        color: Colors.purple,
                        onTap: () {
                          Navigator.pop(context);
                          onPickFromAppFiles();
                        },
                      ),
                    ];

                    if (constraints.maxWidth < 320) {
                      return Column(
                        children: [
                          Row(
                            children: [
                              for (final action in actions.take(2))
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: action.withWidth(double.infinity),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              for (final action in actions.skip(2))
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: action.withWidth(double.infinity),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );
                    }

                    return Row(
                      crossAxisAlignment: settings == null
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: actions,
                    );
                  },
                ),
                if (settings != null) ...[
                  Divider(
                      height: 16,
                      thickness: .6,
                      color: cs.outlineVariant.withValues(alpha: .65)),
                  settings(ctx)
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  if (present != null) {
    present(Builder(builder: panel));
    return;
  }
  showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    constraints: modalBottomSheetWidthConstraints(context),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: panel,
  );
}

class _DismissibleAttachmentScrollView extends StatefulWidget {
  const _DismissibleAttachmentScrollView({required this.child});

  final Widget child;

  @override
  State<_DismissibleAttachmentScrollView> createState() =>
      _DismissibleAttachmentScrollViewState();
}

class _DismissibleAttachmentScrollViewState
    extends State<_DismissibleAttachmentScrollView> {
  final ScrollController _scrollController = ScrollController();
  Offset? _dragStart;
  VelocityTracker? _velocityTracker;
  bool _dismissRequested = false;

  bool get _isAtScrollStart =>
      _scrollController.hasClients &&
      _scrollController.position.pixels <=
          _scrollController.position.minScrollExtent + 1;

  void _trackPointer(PointerEvent event) {
    _velocityTracker?.addPosition(event.timeStamp, event.position);
    final start = _dragStart;
    if (start == null || _dismissRequested || !_isAtScrollStart) return;

    final renderObject = context.findRenderObject();
    final viewportHeight = renderObject is RenderBox && renderObject.hasSize
        ? renderObject.size.height
        : 0.0;
    final dragDistance = event.position.dy - start.dy;
    final velocity = _velocityTracker?.getVelocity().pixelsPerSecond.dy ?? 0;
    if (dragDistance >= viewportHeight / 2 || velocity >= 700) {
      _dismissRequested = true;
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        if (_isAtScrollStart) {
          _dragStart = event.position;
          _velocityTracker = VelocityTracker.withKind(event.kind)
            ..addPosition(event.timeStamp, event.position);
        } else {
          _dragStart = null;
          _velocityTracker = null;
        }
        _dismissRequested = false;
      },
      onPointerMove: _trackPointer,
      onPointerUp: (event) {
        _trackPointer(event);
        _dragStart = null;
        _velocityTracker = null;
      },
      onPointerCancel: (_) {
        _dragStart = null;
        _velocityTracker = null;
      },
      child: SingleChildScrollView(
        controller: _scrollController,
        child: widget.child,
      ),
    );
  }
}

/// A large icon button for file actions (camera, gallery, file, app files).
class _FileActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final double width;
  final bool flat;

  const _FileActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.width = 80,
    required this.flat,
  });

  Widget withWidth(double width) => _FileActionButton(
        icon: icon,
        label: label,
        color: color,
        onTap: onTap,
        width: width,
        flat: flat,
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: flat
            ? null
            : BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
                border:
                    Border.all(color: color.withValues(alpha: 0.2), width: 1),
              ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: flat ? .1 : .15),
                  borderRadius: BorderRadius.circular(flat ? 14 : 8),
                ),
                child: icon == CupertinoIcons.photo
                    ? Center(
                        child: CustomPaint(
                            size: const Size.square(20),
                            painter: _GalleryOutline(color)))
                    : Icon(icon, size: flat ? 20 : 24, color: color),
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedText(
              label,
              style: TextStyle(
                fontSize: flat ? 12 : 11,
                fontWeight: FontWeight.w500,
                color: cs.onSurface,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

// The system photo glyph fills the landscape. Match the neighbouring
// camera and folder outlines with a single stroke throughout.
class _GalleryOutline extends CustomPainter {
  const _GalleryOutline(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(
        RRect.fromLTRBR(1, 2.5, 19, 17.5, const Radius.circular(3)), stroke);
    canvas.drawCircle(const Offset(6, 7), 1.55, stroke);
    canvas.drawPath(
        Path()
          ..moveTo(1, 14)
          ..lineTo(6, 10.5)
          ..lineTo(9, 13)
          ..lineTo(14, 8)
          ..lineTo(19, 13),
        stroke);
  }

  @override
  bool shouldRepaint(_GalleryOutline oldDelegate) => oldDelegate.color != color;
}
