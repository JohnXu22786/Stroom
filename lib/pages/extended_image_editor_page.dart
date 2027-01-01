import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:flutter/material.dart';
import '../widgets/island_feedback.dart';
import '../widgets/notification_ball_avoidance.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:extended_image/extended_image.dart';

import '../utils/edit_image_source.dart';
import '../utils/quick_edit_encoder.dart'
    if (dart.library.js_interop) '../utils/quick_edit_encoder_web.dart';
import '../widgets/constrained_text.dart';

/// A quick image editor using [ExtendedImage]'s built-in editor mode.
///
/// The shared route takes ownership of the export on save. Standalone
/// callers keep the editor open while processing and receive the bytes
/// via [Navigator.pop]. Both paths return null on cancellation.
class ExtendedImageEditorPage extends StatefulWidget {
  final Uint8List imageBytes;
  final String fileName;
  final Future<void> Function(Future<Uint8List> Function() render)? onExport;

  const ExtendedImageEditorPage({
    super.key,
    required this.imageBytes,
    required this.fileName,
    this.onExport,
  });

  @override
  State<ExtendedImageEditorPage> createState() =>
      _ExtendedImageEditorPageState();
}

class _ExtendedImageEditorPageState extends State<ExtendedImageEditorPage> {
  final GlobalKey<ExtendedImageEditorState> _editorKey =
      GlobalKey<ExtendedImageEditorState>();

  /// True while the image is being processed in place. While true the
  /// editor stays on screen (a full-screen processing overlay is shown),
  /// leaving is blocked, and the edited bytes are popped once the
  /// pipeline completes.
  bool _isProcessing = false;

  /// True after the user tapped X to close. Latched synchronously before
  /// the pop so a second tap during the exit transition can never pop
  /// the page BELOW the editor. Unlike [_isProcessing] it must NOT show
  /// the processing overlay — closing runs no pipeline.
  bool _isClosing = false;

  /// Closes the editor without saving (X button).
  void _onClose() {
    if (_isProcessing || _isClosing) return;
    setState(() => _isClosing = true);
    Navigator.pop(context, null);
  }

  Future<void> _onSave() async {
    if (_isProcessing || _isClosing) return;
    final feedback = StroomFeedback.capture(context);
    final strings = AppLocalizations.of(context)!;

    final editorState = _editorKey.currentState;
    if (editorState == null) {
      if (mounted) {
        feedback.show(
          kind: IslandFeedbackKind.warning,
          content: Text(strings.imageEditorNotReady),
        );
      }
      return;
    }

    // Capture everything the pipeline needs synchronously — after the UI
    // is locked the editor state must not be touched.
    final action = editorState.editAction;
    final cropRect = editorState.getCropRect();
    final rawData = editorState.rawImageData;
    final decodedSource = editorState.image;

    Future<Uint8List> render() => processQuickEditImage(
          rawData: rawData,
          cropRect: cropRect,
          action: action,
          decodedSource: decodedSource,
        );
    final export = widget.onExport;
    if (export != null) {
      _isClosing = true;
      await export(render);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        setState(() => _isClosing = false);
      }
      return;
    }
    setState(() => _isProcessing = true);
    try {
      final output = await render();
      if (!mounted) return;
      // Pop with the edited bytes. `_isProcessing` deliberately stays
      // true — the leave controls remain disabled through the exit
      // transition, so a second pop can never be triggered while the
      // route is still on screen.
      Navigator.pop(context, output);
    } catch (e) {
      debugPrint('ExtendedImageEditor save error: $e');
      if (!mounted) return;
      feedback.show(
        kind: IslandFeedbackKind.error,
        content: Text(strings.imageEditorProcessingFailed(e.toString())),
      );
      // Stay on the page and unlock it so the user can retry or close.
      setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // While the image is processed in place the user must not leave —
      // the edited bytes are popped by [_onSave] once processing is done.
      // [_isClosing] additionally latches the exit transition after X so
      // a second pop can never fire while the route is still on screen.
      canPop: !_isProcessing && !_isClosing,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: ConstrainedText(
            AppLocalizations.of(context)!
                .imageEditorQuickTitle(widget.fileName),
            style: const TextStyle(fontSize: 16),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          leading: IconButton(
            icon: const Icon(Icons.close),
            // Blocked while processing or closing — the user cannot leave
            // until the edited bytes are delivered. The leave guard is
            // latched synchronously before the pop so a second tap during
            // the exit transition can never pop the page BELOW the editor.
            onPressed: (_isProcessing || _isClosing) ? null : _onClose,
          ),
          actions: [
            TextButton.icon(
              onPressed: (_isProcessing || _isClosing) ? null : _onSave,
              icon: const Icon(Icons.save, color: Colors.white),
              label: ConstrainedText(
                AppLocalizations.of(context)!.actionSave,
                style: TextStyle(color: Colors.white),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        body: Stack(
          children: [
            ExtendedImage.memory(
              widget.imageBytes,
              fit: BoxFit.contain,
              mode: ExtendedImageMode.editor,
              extendedImageEditorKey: _editorKey,
              initEditorConfigHandler: (_) => EditorConfig(
                maxScale: 5.0,
                cropRectPadding: const EdgeInsets.all(20),
                hitTestSize: 44,
                cropAspectRatio: CropAspectRatios.custom,
                initCropRectType: InitCropRectType.imageRect,
              ),
              loadStateChanged: (state) {
                if (state.extendedImageLoadState == LoadState.failed) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image,
                          size: 48,
                          color: Colors.white54,
                        ),
                        SizedBox(height: 8),
                        Text(
                          AppLocalizations.of(context)!.imageEditorLoadFailed,
                          style: TextStyle(color: Colors.white54),
                        ),
                      ],
                    ),
                  );
                }
                return null;
              },
            ),
            // 全屏处理遮罩：保存按钮点击后图片解码/裁剪/旋转/编码
            // 需要时间，用明显的遮罩 + 文案给出 UI 反馈，避免用户
            // 以为界面卡死。关闭（X）时 [_isClosing] 为 true，不显示。
            if (_isProcessing && !_isClosing)
              Positioned.fill(
                child: AbsorbPointer(
                  child: ColoredBox(
                    color: Colors.black54,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 3,
                          ),
                          SizedBox(height: 16),
                          Text(
                            AppLocalizations.of(context)!.imageEditorProcessing,
                            style: TextStyle(color: Colors.white, fontSize: 15),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        bottomNavigationBar: NotificationAvoidanceObstacle(
          child: Container(
            color: Colors.black,
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).padding.bottom + 8,
              top: 8,
            ),
            child: Row(
              children: [
                Expanded(
                  child: _buildToolButton(
                    icon: Icons.rotate_left,
                    label: AppLocalizations.of(context)!.imageEditorRotateLeft,
                    onTap: (_isProcessing || _isClosing)
                        ? null
                        : () {
                            _editorKey.currentState?.rotate(degree: -90);
                          },
                  ),
                ),
                Expanded(
                  child: _buildToolButton(
                    icon: Icons.rotate_right,
                    label: AppLocalizations.of(context)!.imageEditorRotateRight,
                    onTap: (_isProcessing || _isClosing)
                        ? null
                        : () {
                            _editorKey.currentState?.rotate(degree: 90);
                          },
                  ),
                ),
                Expanded(
                  child: _buildToolButton(
                    icon: Icons.flip,
                    label: AppLocalizations.of(context)!.imageEditorFlip,
                    onTap: (_isProcessing || _isClosing)
                        ? null
                        : () {
                            _editorKey.currentState?.flip();
                          },
                  ),
                ),
                Expanded(
                  child: _buildToolButton(
                    icon: Icons.crop,
                    label: AppLocalizations.of(context)!.imageEditorCrop,
                    onTap: (_isProcessing || _isClosing)
                        ? null
                        : () {
                            // Cropping is always active in editor mode — this
                            // button is informational; the user can drag crop
                            // handles directly.
                          },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolButton({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
  }) {
    // Disabled while processing/closing — dim the row so the buttons
    // don't look tappable.
    final disabled = onTap == null;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(icon, color: disabled ? Colors.white38 : Colors.white, size: 28),
          const SizedBox(height: 4),
          ConstrainedText(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: disabled ? Colors.white38 : Colors.white70,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

/// Runs the crop/rotate/flip pipeline and returns the processed bytes.
///
/// Throws on failure — the caller decides how to surface it (the editor
/// page shows island feedback). [decodedSource] is the full-resolution display
/// frame for [rawData]. A clone keeps it alive without taking ownership.
///
/// 需要重编码时：JPEG 照片源 → 质量 90 的 JPEG；其余源 → 无损 PNG
/// （见 [_isJpegPhotoSource]）。
Future<Uint8List> processQuickEditImage({
  required Uint8List rawData,
  required Rect? cropRect,
  required EditActionDetails? action,
  ui.Image? decodedSource,
}) async {
  final angle = action?.rotateDegrees ?? 0;
  final flip = action?.flipY ?? false;
  final jpeg = _isJpegPhotoSource(rawData);
  final png = inspectStaticPng(rawData);
  // Borrow the display frame only for static sources. For GIF, APNG and
  // other formats keep the original first-frame conversion contract.
  final originalImage = decodedSource != null && (jpeg || png != null)
      ? decodedSource.clone()
      : await _decodeFirstFrame(rawData);
  try {
    return await _renderQuickEdit(
      originalImage,
      rawData,
      cropRect,
      angle,
      flip,
      jpeg,
      png == StaticPng.plain,
    );
  } finally {
    originalImage.dispose();
  }
}

Future<ui.Image> _decodeFirstFrame(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Future<Uint8List> _renderQuickEdit(
  ui.Image originalImage,
  Uint8List rawData,
  Rect? cropRect,
  double angle,
  bool flip,
  bool jpeg,
  bool plainPng,
) async {
  // Snap the crop region to integer pixel bounds (floor/ceil) so the
  // output canvas is pixel-exact and never leaves transparent edges.
  final Rect? snappedCrop = cropRect == null
      ? null
      : Rect.fromLTRB(
          cropRect.left.floorToDouble(),
          cropRect.top.floorToDouble(),
          cropRect.right.ceilToDouble(),
          cropRect.bottom.ceilToDouble(),
        );

  // 关键坐标系说明：extended_image 的 getCropRect() 返回的裁剪框在
  // 旋转后的图像坐标系里（编辑器渲染是顺时针：原图左上角在 +90° 后
  // 位于旋转框架的右上角；翻转则在旋转之后再镜像）。本管线是从原图
  // 采样再旋转画布，所以必须先把这个旋转后的裁剪框反旋转回原图坐标
  // （绕图像中心），否则旋转+裁剪的内容和尺寸都会错。输出尺寸 = 裁剪
  // 框尺寸（本身就是旋转后坐标，90/270° 时按 srcRect 交换宽高还原）。
  final int rot = (angle % 360).round();
  final double imgW = originalImage.width.toDouble();
  final double imgH = originalImage.height.toDouble();

  Rect? srcRect;
  if (snappedCrop != null) {
    // 翻转时（action.flipY），裁剪框在“旋转后再镜像”的显示坐标系里
    // （编辑器的 rotationY 在 rotationZ 之后生效）。先绕显示框架的
    // 竖直中线镜像，再做反旋转；与管线的画布镜像（旋转后镜像）对应。
    Rect crop = snappedCrop;
    if (flip) {
      final double frameW = (rot % 180 != 0) ? imgH : imgW;
      crop = Rect.fromLTWH(
        frameW - crop.right,
        crop.top,
        crop.width,
        crop.height,
      );
    }
    if (rot == 90) {
      srcRect = Rect.fromLTWH(
        crop.top,
        imgH - crop.right,
        crop.height,
        crop.width,
      );
    } else if (rot == 180) {
      srcRect = Rect.fromLTWH(
        imgW - crop.right,
        imgH - crop.bottom,
        crop.width,
        crop.height,
      );
    } else if (rot == 270) {
      srcRect = Rect.fromLTWH(
        imgW - crop.bottom,
        crop.left,
        crop.height,
        crop.width,
      );
    } else {
      // rot == 0：旋转后坐标 == 原图坐标。
      srcRect = crop;
    }
    // getCropRect() 的比例换算可能让边界浮点越界一个 ulp；钳制到图像
    // 边界内，保证输出尺寸不会超过图像、采样不会越界。
    srcRect = Rect.fromLTRB(
      srcRect.left.clamp(0.0, imgW),
      srcRect.top.clamp(0.0, imgH),
      srcRect.right.clamp(0.0, imgW),
      srcRect.bottom.clamp(0.0, imgH),
    );
  }

  // 输出尺寸 = 裁剪区域大小（90/270° 时 srcRect 宽高已交换，再按旋转
  // 交换回来正好等于裁剪框尺寸；裁剪框本身就是旋转后坐标）。没有
  // 裁剪框时输出整图，90/270° 旋转交换宽高。
  final double srcW = srcRect?.width ?? imgW;
  final double srcH = srcRect?.height ?? imgH;
  final bool needsRotation = rot % 180 != 0;
  final int outputWidth = needsRotation ? srcH.round() : srcW.round();
  final int outputHeight = needsRotation ? srcW.round() : srcH.round();

  if (angle % 360 == 0 &&
      !flip &&
      srcW == imgW &&
      srcH == imgH &&
      (plainPng || (jpeg && await plainJpegSize(rawData) != null))) {
    return rawData;
  }

  final output = await _processImage(
    image: originalImage,
    // 反旋转后的原图坐标裁剪框（rot == 0 时等于 snappedCrop）。
    cropRect: srcRect,
    rotateAngle: angle,
    flipX: flip,
    flipY: false,
    outputWidth: outputWidth,
    outputHeight: outputHeight,
    isJpegSource: jpeg,
  );

  if (output == null) {
    throw StateError('处理图片失败');
  }
  return output;
}

/// Process the image: crop, rotate, and flip.
///
/// The caller owns [image].
Future<Uint8List?> _processImage({
  required ui.Image image,
  required Rect? cropRect,
  required double rotateAngle,
  required bool flipX,
  required bool flipY,
  required int outputWidth,
  required int outputHeight,
  required bool isJpegSource,
}) async {
  final srcW = cropRect?.width ?? image.width.toDouble();
  final srcH = cropRect?.height ?? image.height.toDouble();

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  canvas.save();
  // Rotate/flip around the OUTPUT canvas center. [processQuickEditImage]
  // maps the editor's rotated-frame crop rect back into original-image
  // coordinates and sizes the output canvas to the crop region, so
  // drawing the source at 1:1 fills it exactly — the cropped-away area
  // is not part of the output, and nothing is left blank. (The old code
  // translated by drawW/2, drawH/2 — the swapped center when rotated —
  // which shifted the content out of the canvas, clipping two edges.)
  canvas.translate(outputWidth / 2.0, outputHeight / 2.0);
  // Apply flip
  if (flipX) canvas.scale(-1.0, 1.0);
  if (flipY) canvas.scale(1.0, -1.0);
  // Apply rotation
  canvas.rotate(rotateAngle * 3.141592653589793 / 180.0);

  final src = cropRect != null
      ? Rect.fromLTWH(
          cropRect.left,
          cropRect.top,
          cropRect.width,
          cropRect.height,
        )
      : Offset.zero & Size(image.width.toDouble(), image.height.toDouble());
  final dst = Rect.fromLTWH(-srcW / 2.0, -srcH / 2.0, srcW, srcH);

  canvas.drawImageRect(image, src, dst, Paint());
  canvas.restore();

  final ByteData? rgba;
  ui.Picture? picture;
  ui.Image? finalImage;
  try {
    picture = recorder.endRecording();
    finalImage = await picture.toImage(outputWidth, outputHeight);

    // Straight alpha avoids dark fringes on translucent PNG edges.
    rgba = await finalImage.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
  } finally {
    picture?.dispose();
    finalImage?.dispose();
  }
  if (rgba == null) return null;
  return encodeQuickEdit(rgba, outputWidth, outputHeight, jpeg: isJpegSource);
}

/// JPEG 源（FFD8FF 魔数）→ 输出 JPEG q90。
bool _isJpegPhotoSource(Uint8List bytes) {
  return bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;
}
