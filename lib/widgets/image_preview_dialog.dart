import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import 'package:extended_image/extended_image.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../pages/image_editor_route.dart';
import 'constrained_text.dart';

export '../pages/image_editor_route.dart' show ImageSaveProgress;

Future<int?> _initialDecodeWidth(BuildContext context, Uint8List bytes) async {
  if (bytes.isEmpty) return null;
  final size = MediaQuery.sizeOf(context);
  final pixelRatio = MediaQuery.devicePixelRatioOf(context);
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final extent =
        ((size.width > size.height ? size.width : size.height) *
                pixelRatio)
            .round()
            .clamp(1, 4096);
    final imageExtent = math.max(descriptor.width, descriptor.height);
    return imageExtent <= extent
        ? descriptor.width
        : (descriptor.width * extent / imageExtent).round().clamp(
            1,
            descriptor.width,
          );
  } catch (_) {
    return null;
  } finally {
    descriptor?.dispose();
    buffer?.dispose();
  }
}

/// Preview a pending image and edit it without overwriting the source file.
Future<Uint8List?> previewAndEditImage(
  BuildContext context, {
  required Uint8List imageBytes,
  required String fileName,
  Uint8List? sourceImage,
  Object? sourceHeroTag,
  VoidCallback? onSaving,
}) async {
  final reducedMotion = MediaQuery.disableAnimationsOf(context);
  final initialDecodeWidth =
      fileName.toLowerCase().endsWith('.svg') || sourceImage != null
      ? null
      : await _initialDecodeWidth(context, imageBytes);
  if (!context.mounted) return null;
  final action = await Navigator.of(context, rootNavigator: true)
      .push<ImageEditAction>(
        PageRouteBuilder<ImageEditAction>(
          opaque: true,
          barrierDismissible: true,
          barrierColor: Colors.black87,
          barrierLabel: MaterialLocalizations.of(context)
              .modalBarrierDismissLabel,
          transitionDuration: reducedMotion
              ? Duration.zero
              : const Duration(milliseconds: 300),
          reverseTransitionDuration: reducedMotion
              ? Duration.zero
              : const Duration(milliseconds: 260),
          pageBuilder: (_, _, _) => ImagePreviewDialog(
            imageData: imageBytes,
            sourceImage: sourceImage,
            initialDecodeWidth: initialDecodeWidth,
            fileName: fileName,
            sourceHeroTag: sourceHeroTag,
          ),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
  if (action == null || !context.mounted) return null;

  final result = await openImageEditor(
    context,
    action: action,
    onSaving: onSaving,
    useRootNavigator: true,
    imageBytes: imageBytes,
    fileName: fileName,
  );
  final edited = result?.editedBytes;
  return identical(edited, imageBytes) ? null : edited;
}

/// Full-screen image preview dialog with close, crop, and edit buttons.
///
/// Uses [ExtendedImage] (from the `extended_image` package) for built-in
/// pinch-to-zoom, pan, and double-tap zoom gestures — no need for
/// [InteractiveViewer] or a separate image cache.
///
/// For SVG images, uses [SvgPicture.memory] with [InteractiveViewer].
///
/// Returns the selected [ImageEditAction], or null when dismissed.
///
/// Parameters:
///   [imageData]   — The image bytes to display. If null or empty,
///                   a "broken image" error state is shown.
///   [fileName]    — Display name shown at the bottom of the screen.
class ImagePreviewDialog extends StatefulWidget {
  final Uint8List? imageData;
  final Uint8List? sourceImage;
  final int? initialDecodeWidth;
  final String fileName;
  final Object? sourceHeroTag;

  const ImagePreviewDialog({
    super.key,
    required this.imageData,
    required this.fileName,
    this.sourceImage,
    this.initialDecodeWidth,
    this.sourceHeroTag,
  });

  @override
  State<ImagePreviewDialog> createState() => _ImagePreviewDialogState();
}

class _ImagePreviewDialogState extends State<ImagePreviewDialog> {
  bool _fullResolution = false;
  bool _fullResolutionLoading = false;
  bool _originalReady = false;
  bool _originalFailed = false;
  int? _decodeWidth;
  final _transformController = TransformationController();

  @override
  void initState() {
    super.initState();
    _decodeWidth = widget.initialDecodeWidth;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.imageData != null) _prepareOriginal();
    });
    _transformController.addListener(_onTransformChanged);
  }

  Future<void> _prepareOriginal() async {
    final bytes = widget.imageData;
    if (bytes == null || bytes.isEmpty) return;
    try {
      if (!_isSvg) {
        final width = _decodeWidth ?? await _initialDecodeWidth(context, bytes);
        if (width == null) throw StateError('Unable to read image dimensions');
        if (!mounted) return;
        if (_decodeWidth == null) setState(() => _decodeWidth = width);
        await _precacheDecoded(ResizeImage(MemoryImage(bytes), width: width));
      }
      if (mounted) setState(() => _originalReady = true);
    } catch (_) {
      if (mounted) setState(() => _originalFailed = true);
    }
  }

  Future<void> _showFullResolution() async {
    final bytes = widget.imageData;
    if (bytes == null || _fullResolution || _fullResolutionLoading || _isSvg) {
      return;
    }
    _fullResolutionLoading = true;
    try {
      await _precacheDecoded(MemoryImage(bytes));
      if (mounted) setState(() => _fullResolution = true);
    } catch (_) {
      // Keep the source or screen-sized image visible on decode failure.
    } finally {
      _fullResolutionLoading = false;
    }
  }

  void _markOriginalFailed() {
    if (_originalFailed || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_originalFailed) setState(() => _originalFailed = true);
    });
  }

  void _retryOriginal() {
    final bytes = widget.imageData;
    if (bytes == null || bytes.isEmpty) return;
    setState(() {
      _originalFailed = false;
      _originalReady = false;
      _decodeWidth = widget.initialDecodeWidth;
    });
    _prepareOriginal();
  }

  void _onTransformChanged() {
    if (_transformController.value.getMaxScaleOnAxis() > 1.1) {
      _showFullResolution();
    }
  }

  Future<void> _precacheDecoded(ImageProvider<Object> provider) async {
    Object? decodeError;
    await precacheImage(
      provider,
      context,
      onError: (error, _) => decodeError = error,
    );
    if (decodeError != null) throw decodeError!;
  }

  void _onDoubleTap() {
    if (_transformController.value.getMaxScaleOnAxis() > 1.1) {
      _transformController.value = Matrix4.identity();
      return;
    }
    final size = MediaQuery.sizeOf(context);
    final center = Offset(size.width / 2, size.height / 2);
    _transformController.value = Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(3, 3, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
    _showFullResolution();
  }

  @override
  void dispose() {
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    super.dispose();
  }

  bool get _isSvg => widget.fileName.toLowerCase().endsWith('.svg');

  @override
  Widget build(BuildContext context) {
    final content = _buildContent(context);
    return Dialog(
      backgroundColor: Colors.black,
      insetPadding: EdgeInsets.zero,
      child: Stack(
        children: [
          Center(
            child: widget.sourceHeroTag == null
                ? content
                : Hero(tag: widget.sourceHeroTag!, child: content),
          ),
          // Close button (top left)
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 8,
            child: Container(
              decoration: const BoxDecoration(
                color: Color(0x66000000),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
          // Crop + Edit buttons (top right) — only for non-SVG.
          if (!_isSvg)
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              right: 8,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      color: Color(0x66000000),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: const Icon(
                        Icons.crop,
                        color: Colors.white,
                        size: 24,
                      ),
                      tooltip: AppLocalizations.of(context)!.imagePreviewCrop,
                      onPressed: () =>
                          Navigator.pop(context, ImageEditAction.crop),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: const BoxDecoration(
                      color: Color(0x66000000),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: const Icon(
                        Icons.edit,
                        color: Colors.white,
                        size: 24,
                      ),
                      tooltip: AppLocalizations.of(context)!.imagePreviewEdit,
                      onPressed: () =>
                          Navigator.pop(context, ImageEditAction.edit),
                    ),
                  ),
                ],
              ),
            ),
          if (_originalFailed)
            Positioned(
              bottom: 56,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.tonalIcon(
                  onPressed: _retryOriginal,
                  icon: const Icon(Icons.refresh),
                  label: Text(AppLocalizations.of(context)!.actionRetry),
                ),
              ),
            ),
          // Bottom file-name
          Positioned(
            bottom: 16,
            left: 16,
            right: 16,
            child: ConstrainedText(
              widget.fileName,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (_originalFailed)
            Positioned(
              bottom: 56,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.tonalIcon(
                  onPressed: _retryOriginal,
                  icon: const Icon(Icons.refresh),
                  label: Text(AppLocalizations.of(context)!.actionRetry),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final original = widget.imageData;
    if (original == null || original.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.broken_image, size: 48, color: Colors.white54),
            SizedBox(height: 8),
            Text(
              AppLocalizations.of(context)!.imagePreviewLoadFailed,
              style: TextStyle(color: Colors.white54),
            ),
          ],
        ),
      );
    }
    // A composer preview always has its original in memory. If no cached
    // thumbnail was supplied, paint that image immediately while the bounded
    // provider warms; picker flows must not wait on an indeterminate spinner.
    final data = _originalReady && !_originalFailed
        ? widget.imageData
        : (widget.sourceImage ??
              (_decodeWidth == null ? null : widget.imageData));
    if (data == null || data.isEmpty) {
      return _originalFailed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.broken_image, size: 48, color: Colors.white54),
                  SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context)!.imagePreviewLoadFailed,
                    style: TextStyle(color: Colors.white54),
                  ),
                ],
              ),
            )
          : const Center(child: CircularProgressIndicator(color: Colors.white));
    }

    final showingRasterSource = _originalFailed && widget.sourceImage != null;
    if (_isSvg && !showingRasterSource) {
      return InteractiveViewer(
        minScale: 0.5,
        maxScale: 4.0,
        child: Center(
          child: SvgPicture.memory(
            data,
            fit: BoxFit.contain,
            placeholderBuilder: (_) => const SizedBox(),
            errorBuilder: (_, _, _) {
              _markOriginalFailed();
              return const Icon(Icons.broken_image, color: Colors.white54);
            },
          ),
        ),
      );
    }

    if (showingRasterSource) {
      return InteractiveViewer(
        minScale: 0.5,
        maxScale: 4,
        child: Image.memory(widget.sourceImage!, fit: BoxFit.contain),
      );
    }

    final size = MediaQuery.sizeOf(context);
    final boundedOriginalReady =
        _originalReady || (widget.sourceImage == null && _decodeWidth != null);
    final ImageProvider<Object> provider = _fullResolution
        ? MemoryImage(widget.imageData!) as ImageProvider<Object>
        : boundedOriginalReady && _decodeWidth != null
        ? ResizeImage(MemoryImage(data), width: _decodeWidth!)
        : MemoryImage(data) as ImageProvider<Object>;
    return GestureDetector(
      onDoubleTap: _onDoubleTap,
      child: InteractiveViewer(
        transformationController: _transformController,
        minScale: 0.5,
        maxScale: 4,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Center(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              child: Image(
                key: ValueKey((_originalReady, _fullResolution)),
                image: provider,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.broken_image,
                  size: 48,
                  color: Colors.white54,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
