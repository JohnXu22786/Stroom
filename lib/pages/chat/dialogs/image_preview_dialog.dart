import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:stroom/l10n/app_localizations.dart';

import '../../../widgets/constrained_text.dart';

/// Opens the chat image viewer without waiting for the original file read.
/// [sourceImage] is the image already visible in chat; it stays on screen while
/// [dataLoader] reads and decodes the original. Failed reads can be retried.
void showImagePreviewDialog({
  required BuildContext context,
  required String fileName,
  Uint8List? data,
  Uint8List? sourceImage,
  Future<Uint8List?> Function()? dataLoader,
  Object? sourceHeroTag,
}) {
  assert(
    data != null || dataLoader != null,
    'showImagePreviewDialog requires either data or dataLoader',
  );
  final reducedMotion = MediaQuery.disableAnimationsOf(context);
  Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      barrierDismissible: true,
      barrierColor: Colors.black,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 300),
      reverseTransitionDuration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => _ChatImagePreviewDialog(
        fileName: fileName,
        data: data,
        sourceImage: sourceImage,
        dataLoader: dataLoader,
        sourceHeroTag: sourceHeroTag,
      ),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class _ChatImagePreviewDialog extends StatefulWidget {
  final String fileName;
  final Uint8List? data;
  final Uint8List? sourceImage;
  final Future<Uint8List?> Function()? dataLoader;
  final Object? sourceHeroTag;

  const _ChatImagePreviewDialog({
    required this.fileName,
    this.data,
    this.sourceImage,
    this.dataLoader,
    this.sourceHeroTag,
  });

  @override
  State<_ChatImagePreviewDialog> createState() =>
      _ChatImagePreviewDialogState();
}

class _ChatImagePreviewDialogState extends State<_ChatImagePreviewDialog> {
  Uint8List? _loadedData;
  Uint8List? _displayData;
  bool _displayingOriginal = false;
  bool _loading = false;
  bool _fullResolution = false;
  bool _fullResolutionLoading = false;
  int? _originalDecodeWidth;
  Object? _loadError;
  int _requestGeneration = 0;
  final _transformController = TransformationController();

  bool get _isSvg => widget.fileName.toLowerCase().endsWith('.svg');

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onTransformChanged);
    final data = widget.data;
    if (data != null && data.isNotEmpty) {
      _loadedData = data;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_prepareOriginal(data));
      });
    } else if (widget.dataLoader != null) {
      _loadOriginal();
    } else {
      _loadError = StateError('Image data is empty');
    }
  }

  Future<void> _loadOriginal() async {
    final loader = widget.dataLoader;
    if (loader == null || _loading) return;
    final request = ++_requestGeneration;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final bytes = await loader();
      if (!mounted || request != _requestGeneration) return;
      if (bytes == null || bytes.isEmpty) {
        setState(() {
          _loading = false;
          _loadError = StateError('Image data is empty');
        });
        return;
      }
      _loadedData = bytes;
      await _prepareOriginal(bytes, request: request);
    } catch (error) {
      if (!mounted || request != _requestGeneration) return;
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  Future<void> _prepareOriginal(Uint8List bytes, {int? request}) async {
    try {
      if (!_isSvg) {
        final decodeWidth = await _boundedDecodeWidth(bytes);
        if (!mounted || (request != null && request != _requestGeneration)) {
          return;
        }
        await _precacheDecoded(_resizedProvider(bytes, decodeWidth));
        _originalDecodeWidth = decodeWidth;
      }
      if (!mounted || (request != null && request != _requestGeneration)) {
        return;
      }
      setState(() {
        _displayData = bytes;
        _displayingOriginal = true;
        _loading = false;
        _loadError = null;
      });
      if (_transformController.value.getMaxScaleOnAxis() > 1.1) {
        _showFullResolution();
      }
    } catch (error) {
      if (!mounted || (request != null && request != _requestGeneration)) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  Future<int> _boundedDecodeWidth(Uint8List bytes) async {
    final size = MediaQuery.sizeOf(context);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final screenExtent =
        ((size.width > size.height ? size.width : size.height) * pixelRatio)
            .round()
            .clamp(1, 4096);
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final imageExtent = descriptor.width > descriptor.height
          ? descriptor.width
          : descriptor.height;
      if (imageExtent <= screenExtent) return descriptor.width;
      return (descriptor.width * screenExtent / imageExtent).round().clamp(
        1,
        descriptor.width,
      );
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  ImageProvider<Object> _resizedProvider(Uint8List bytes, int width) =>
      ResizeImage(MemoryImage(bytes), width: width);

  Future<void> _showFullResolution() async {
    final bytes = _loadedData;
    if (bytes == null || _fullResolution || _fullResolutionLoading || _isSvg) {
      return;
    }
    _fullResolutionLoading = true;
    try {
      await _precacheDecoded(MemoryImage(bytes));
      if (!mounted) return;
      setState(() {
        _fullResolution = true;
        _displayData = bytes;
        _displayingOriginal = true;
      });
    } catch (_) {
      // Keep the decoded screen-sized image visible when the larger decode
      // cannot be made available.
    } finally {
      _fullResolutionLoading = false;
    }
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
    _requestGeneration++;
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.sourceImage?.isNotEmpty == true
        ? widget.sourceImage
        : null;
    final visible = _displayData ?? source;
    final child = visible == null
        ? (_loadError == null
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                )
              : _BrokenImage(
                  onRetry: widget.dataLoader == null ? null : _loadOriginal,
                ))
        : _buildImage(visible);

    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: widget.sourceHeroTag == null
                ? child
                : Hero(tag: widget.sourceHeroTag!, child: child),
          ),
          if (_loading && visible != null)
            const Positioned(
              bottom: 24,
              left: 0,
              right: 0,
              child: Center(
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white70,
                  ),
                ),
              ),
            ),
          if (_loadError != null && visible != null)
            Positioned(
              bottom: 56,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.tonalIcon(
                  onPressed: _loadOriginal,
                  icon: const Icon(Icons.refresh),
                  label: Text(AppLocalizations.of(context)!.actionRetry),
                ),
              ),
            ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            right: 8,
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
        ],
      ),
    );
  }

  Widget _buildImage(Uint8List bytes) {
    if (_isSvg && _displayingOriginal) {
      return InteractiveViewer(
        minScale: 0.5,
        maxScale: 4,
        child: SvgPicture.memory(
          bytes,
          fit: BoxFit.contain,
          placeholderBuilder: (_) => const SizedBox(),
          errorBuilder: (_, error, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _loadError != null) return;
              setState(() {
                _loadError = error;
                _displayData = widget.sourceImage;
                _displayingOriginal = false;
                _loading = false;
              });
            });
            return _BrokenImage(
              onRetry: widget.dataLoader == null ? null : _loadOriginal,
            );
          },
        ),
      );
    }
    final provider = _fullResolution || !_displayingOriginal
        ? MemoryImage(bytes)
        : _resizedProvider(bytes, _originalDecodeWidth!);
    final size = MediaQuery.sizeOf(context);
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
                key: ValueKey((_displayingOriginal, _fullResolution)),
                image: provider,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const _BrokenImage(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrokenImage extends StatelessWidget {
  final VoidCallback? onRetry;

  const _BrokenImage({this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image, size: 48, color: Colors.white54),
          SizedBox(height: 8),
          Text(
            AppLocalizations.of(context)!.chatImageLoadFailed,
            style: TextStyle(color: Colors.white54),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(AppLocalizations.of(context)!.actionRetry),
            ),
          ],
        ],
      ),
    );
  }
}
