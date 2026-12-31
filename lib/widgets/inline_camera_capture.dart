import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:image/image.dart' as image;
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:image_picker/image_picker.dart';

import '../l10n/app_localizations.dart';
import '../services/camera_capture_preferences.dart';

typedef SystemCameraPicker = Future<XFile?> Function();

abstract interface class InlineCameraSession {
  bool get isBackCamera;
  bool get isInitialized;
  bool get isPreviewPortrait;
  bool get frontPreviewAlreadyMirrored;
  Listenable get previewChanges;
  Size? get previewSize;
  Widget get preview;

  Future<void> initialize();
  Future<XFile> takePicture();
  Future<void> setFlashMode(FlashMode mode);
  Future<void> setFocusPoint(Offset point);
  Future<void> setExposurePoint(Offset point);
  Future<double> getMinZoomLevel();
  Future<double> getMaxZoomLevel();
  Future<void> setZoomLevel(double value);
  Future<void> dispose();
}

typedef InlineCameraSessionFactory =
    Future<List<InlineCameraSession>> Function();

@visibleForTesting
bool shouldUseStroomCamera(
  CameraCaptureMode mode, {
  required TargetPlatform platform,
  required bool isWeb,
}) =>
    !isWeb &&
    mode == CameraCaptureMode.stroom &&
    (platform == TargetPlatform.android || platform == TargetPlatform.iOS);

/// Opens the shared Stroom camera surface on Android and iOS. Chat supplies
/// composer and attachment anchors so it can expand into the conversation and
/// return the captured preview to its pending-attachment slot. Gallery and OCR
/// use the same camera controls in a bottom-anchored surface.
Future<XFile?> pickPhotoWithStroomCamera(
  BuildContext context, {
  required SystemCameraPicker systemPicker,
  GlobalKey? originKey,
  GlobalKey? captureDestinationKey,
  Future<void> Function(Uint8List bytes)? onCapturedPreview,
  double? maxWidth,
  double? maxHeight,
  int? imageQuality,
  TargetPlatform? testPlatform,
  InlineCameraSessionFactory? testCameraSessions,
}) async {
  CameraCaptureMode mode;
  try {
    mode = await CameraCapturePreferences.read();
  } catch (_) {
    return _pickSystemPhoto(
      systemPicker,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
    );
  }
  if (!context.mounted) return null;
  if (testCameraSessions == null &&
      !shouldUseStroomCamera(
        mode,
        platform: testPlatform ?? defaultTargetPlatform,
        isWeb: kIsWeb,
      )) {
    return _pickSystemPhoto(
      systemPicker,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
    );
  }

  if (originKey != null && captureDestinationKey != null) {
    final result = await _showAnchoredCamera(
      context,
      originKey: originKey,
      captureDestinationKey: captureDestinationKey,
      systemPicker: systemPicker,
      onCapturedPreview: onCapturedPreview,
      testCameraSessions: testCameraSessions,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
    );
    if (result != null || !context.mounted) return result;
    // If the composer is no longer in the tree, its capture session was
    // dismissed during navigation. Do not unexpectedly open another surface.
    if (originKey.currentContext == null) return null;
    return null;
  }

  return showModalBottomSheet<XFile>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => InlineCameraCapture(
      systemPicker: systemPicker,
      testCameraSessions: testCameraSessions,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
    ),
  );
}

Future<XFile?> _showAnchoredCamera(
  BuildContext context, {
  required GlobalKey originKey,
  required GlobalKey captureDestinationKey,
  required SystemCameraPicker systemPicker,
  required Future<void> Function(Uint8List bytes)? onCapturedPreview,
  required InlineCameraSessionFactory? testCameraSessions,
  required double? maxWidth,
  required double? maxHeight,
  required int? imageQuality,
}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final overlayBox = overlay.context.findRenderObject();
  if (overlayBox is! RenderBox || !overlayBox.hasSize) return null;
  final origin = _rectForKey(originKey, overlayBox);
  if (origin == null || origin.isEmpty) return null;

  final media = MediaQuery.of(context);
  final safeTop = math.max(12.0, media.padding.top + 8);
  final safeBottom = math.max(12.0, media.padding.bottom + 8);
  final availableHeight = math.max(
    1.0,
    overlayBox.size.height - safeTop - safeBottom,
  );
  final width = math
      .min(
        math.min(overlayBox.size.width - 24, 640),
        availableHeight *
            (media.orientation == Orientation.portrait ? .75 : 4 / 3),
      )
      .toDouble();
  final cameraSize = Size(
    width,
    width * (media.orientation == Orientation.portrait ? 4 / 3 : .75),
  );
  final cameraRect = Rect.fromLTWH(
    (overlayBox.size.width - cameraSize.width) / 2,
    overlayBox.size.height - safeBottom - cameraSize.height,
    cameraSize.width,
    cameraSize.height,
  );
  final transitionDuration = MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 350);
  final result = Completer<XFile?>();
  final cameraKey = GlobalKey<_AnchoredInlineCameraState>();
  late final OverlayEntry entry;
  late final LocalHistoryEntry history;
  var finished = false;

  void finish(XFile? file) {
    if (finished) return;
    finished = true;
    if (!result.isCompleted) result.complete(file);
    entry.remove();
    history.remove();
  }

  entry = OverlayEntry(
    builder: (_) => _AnchoredInlineCamera(
      key: cameraKey,
      origin: origin,
      cameraRect: cameraRect,
      destinationKey: captureDestinationKey,
      overlayBox: overlayBox,
      duration: transitionDuration,
      systemPicker: systemPicker,
      onCapturedPreview: onCapturedPreview,
      testCameraSessions: testCameraSessions,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
      onComplete: finish,
    ),
  );
  history = LocalHistoryEntry(
    onRemove: () {
      final camera = cameraKey.currentState;
      if (camera == null) {
        finish(null);
      } else {
        camera.dismiss();
      }
    },
  );
  ModalRoute.of(context)?.addLocalHistoryEntry(history);
  overlay.insert(entry);
  return result.future;
}

Rect? _rectForKey(GlobalKey key, RenderBox overlayBox) {
  final renderObject = key.currentContext?.findRenderObject();
  if (renderObject is! RenderBox || !renderObject.hasSize) return null;
  final origin = renderObject.localToGlobal(Offset.zero);
  final overlayOrigin = overlayBox.localToGlobal(Offset.zero);
  return Rect.fromLTWH(
    origin.dx - overlayOrigin.dx,
    origin.dy - overlayOrigin.dy,
    renderObject.size.width,
    renderObject.size.height,
  );
}

class _AnchoredInlineCamera extends StatefulWidget {
  const _AnchoredInlineCamera({
    super.key,
    required this.origin,
    required this.cameraRect,
    required this.destinationKey,
    required this.overlayBox,
    required this.duration,
    required this.systemPicker,
    required this.onCapturedPreview,
    required this.testCameraSessions,
    required this.maxWidth,
    required this.maxHeight,
    required this.imageQuality,
    required this.onComplete,
  });

  final Rect origin;
  final Rect cameraRect;
  final GlobalKey destinationKey;
  final RenderBox overlayBox;
  final Duration duration;
  final SystemCameraPicker systemPicker;
  final Future<void> Function(Uint8List bytes)? onCapturedPreview;
  final InlineCameraSessionFactory? testCameraSessions;
  final double? maxWidth;
  final double? maxHeight;
  final int? imageQuality;
  final ValueChanged<XFile?> onComplete;

  @override
  State<_AnchoredInlineCamera> createState() => _AnchoredInlineCameraState();
}

class _AnchoredInlineCameraState extends State<_AnchoredInlineCamera> {
  late Rect _rect = widget.origin;
  bool _animatingToCapture = false;
  bool _overlayVisible = false;
  bool _completionStarted = false;
  Orientation? _orientation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orientation = MediaQuery.orientationOf(context);
    final previous = _orientation;
    _orientation = orientation;
    if (previous != null && previous != orientation && !_completionStarted) {
      dismiss();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          _rect = widget.cameraRect;
          _overlayVisible = true;
        });
      }
    });
  }

  Future<void> _complete(XFile? file) async {
    if (_completionStarted) return;
    _completionStarted = true;
    if (file == null && widget.duration > Duration.zero && mounted) {
      setState(() {
        _overlayVisible = false;
        _rect = widget.origin;
      });
      await Future<void>.delayed(widget.duration);
    }
    widget.onComplete(file);
  }

  void dismiss() => unawaited(_complete(null));

  Future<void> _animateCapturePreview(Uint8List bytes) async {
    await widget.onCapturedPreview?.call(bytes);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final destination = _rectForKey(widget.destinationKey, widget.overlayBox);
    setState(() {
      _animatingToCapture = true;
      _overlayVisible = false;
      _rect = destination != null && !destination.isEmpty
          ? destination
          : Rect.fromCenter(
              center: widget.cameraRect.center,
              width: widget.cameraRect.width * .22,
              height: widget.cameraRect.height * .22,
            );
    });
    if (widget.duration > Duration.zero) {
      await Future<void>.delayed(widget.duration);
    }
  }

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: BlockSemantics(
      child: Stack(
        children: [
          const Positioned.fill(
            child: ModalBarrier(
              color: Colors.transparent,
              dismissible: false,
              barrierSemanticsDismissible: false,
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                key: const ValueKey('inline-camera-overlay-dimming'),
                opacity: _overlayVisible ? .36 : 0,
                duration: widget.duration,
                curve: Curves.easeOutCubic,
                child: const ColoredBox(color: Colors.black),
              ),
            ),
          ),
          AnimatedPositioned.fromRect(
            key: const ValueKey('inline-camera-overlay-position'),
            rect: _rect,
            duration: widget.duration,
            curve: Curves.easeInOutCubic,
            child: Container(
              key: const ValueKey('inline-camera-overlay-surface'),
              color: Colors.transparent,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox.fromSize(
                    size: widget.cameraRect.size,
                    child: InlineCameraCapture(
                      inOverlay: true,
                      transitionDuration: widget.duration,
                      systemPicker: widget.systemPicker,
                      onCapturedPreview: _animateCapturePreview,
                      onComplete: _complete,
                      testCameraSessions: widget.testCameraSessions,
                      maxWidth: widget.maxWidth,
                      maxHeight: widget.maxHeight,
                      imageQuality: widget.imageQuality,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_animatingToCapture)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(color: Colors.black.withValues(alpha: .01)),
              ),
            ),
        ],
      ),
    ),
  );
}

@visibleForTesting
class InlineCameraCapture extends StatefulWidget {
  @visibleForTesting
  const InlineCameraCapture({
    super.key,
    this.testPreview,
    this.testCameraSessions,
    this.systemPicker,
    this.onCapturedPreview,
    this.maxWidth,
    this.maxHeight,
    this.imageQuality,
    this.onComplete,
    this.inOverlay = false,
    this.transitionDuration = const Duration(milliseconds: 350),
  });

  @visibleForTesting
  final Widget? testPreview;
  final InlineCameraSessionFactory? testCameraSessions;
  @visibleForTesting
  final SystemCameraPicker? systemPicker;
  @visibleForTesting
  final Future<void> Function(Uint8List bytes)? onCapturedPreview;
  final double? maxWidth;
  final double? maxHeight;
  final int? imageQuality;
  @visibleForTesting
  final ValueChanged<XFile?>? onComplete;
  @visibleForTesting
  final bool inOverlay;
  @visibleForTesting
  final Duration transitionDuration;

  @override
  State<InlineCameraCapture> createState() => _InlineCameraCaptureState();
}

class _InlineCameraCaptureState extends State<InlineCameraCapture>
    with WidgetsBindingObserver {
  InlineCameraSession? _controller;
  List<InlineCameraSession> _cameras = const [];
  Future<void> _cameraDisposal = Future<void>.value();
  int _cameraIndex = 0;
  bool _busy = false;
  bool _expanded = false;
  double _zoom = 1;
  double _baseZoom = 1;
  FlashMode _flash = FlashMode.off;
  Object? _error;
  bool _inactive = false;
  bool _finishing = false;
  bool _finished = false;
  bool _shutterFlash = false;
  Uint8List? _capturedBytes;
  int _cameraGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.testPreview == null) unawaited(_openCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _inactive = true;
      _cameraGeneration++;
      unawaited(_disposeController());
    } else if (state == AppLifecycleState.resumed && mounted && !_finishing) {
      _inactive = false;
      unawaited(_openCamera());
    }
  }

  Future<List<InlineCameraSession>> _loadCameras() async {
    final testFactory = widget.testCameraSessions;
    if (testFactory != null) return testFactory();
    final cameras = await availableCameras();
    final sessions = cameras
        .map((camera) => _CameraControllerSession(camera))
        .toList();
    sessions.sort((a, b) {
      if (a.isBackCamera == b.isBackCamera) return 0;
      return a.isBackCamera ? -1 : 1;
    });
    return sessions;
  }

  Future<void> _openCamera() async {
    if (_busy || _finishing || _finished || _controller != null) return;
    final generation = ++_cameraGeneration;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _cameraDisposal;
      if (!_isCurrent(generation)) return;
      final cameras = await _loadCameras();
      if (!_isCurrent(generation)) return;
      if (cameras.isEmpty) throw StateError('No camera is available');
      _cameras = cameras;
      _cameraIndex = cameras.indexWhere((camera) => camera.isBackCamera);
      if (_cameraIndex < 0) _cameraIndex = 0;
      final controller = cameras[_cameraIndex];
      _controller = controller;
      await controller.initialize();
      if (!_isCurrent(generation) || !identical(_controller, controller)) {
        if (identical(_controller, controller)) await _disposeController();
        return;
      }
      // Flash varies by camera and platform. A camera that cannot configure a
      // flash must still be usable and switchable.
      try {
        await controller.setFlashMode(_flash);
      } catch (_) {}
    } catch (error) {
      if (_isCurrent(generation)) {
        _error = error;
        await _disposeController();
      }
    } finally {
      if (mounted) {
        if (generation == _cameraGeneration) {
          setState(() => _busy = false);
        } else if (_inactive) {
          setState(() => _busy = false);
        } else if (!_inactive && !_finishing && _controller == null) {
          setState(() => _busy = false);
          unawaited(_openCamera());
        }
      }
    }
  }

  bool _isCurrent(int generation) =>
      mounted &&
      !_finishing &&
      !_finished &&
      !_inactive &&
      generation == _cameraGeneration;

  Future<void> _disposeController() async {
    final controller = _controller;
    _controller = null;
    if (controller == null) {
      await _cameraDisposal;
      return;
    }
    _cameraDisposal = _cameraDisposal
        .catchError((_) {})
        .then((_) => controller.dispose())
        .catchError((_) {});
    await _cameraDisposal;
  }

  Future<void> _flipCamera() async {
    if (_cameras.length < 2 || _busy || _finishing || _finished) return;
    final generation = ++_cameraGeneration;
    setState(() => _busy = true);
    await _disposeController();
    if (!_isCurrent(generation)) {
      if (mounted && !_inactive && !_finishing && _controller == null) {
        setState(() => _busy = false);
        unawaited(_openCamera());
      } else if (mounted && _inactive) {
        setState(() => _busy = false);
      }
      return;
    }
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    final controller = _cameras[_cameraIndex];
    _controller = controller;
    try {
      await controller.initialize();
      if (!_isCurrent(generation) || !identical(_controller, controller)) {
        if (identical(_controller, controller)) await _disposeController();
        return;
      }
      try {
        await controller.setFlashMode(_flash);
      } catch (_) {}
      _zoom = _baseZoom = 1;
      _error = null;
    } catch (error) {
      if (_isCurrent(generation)) {
        _error = error;
        await _disposeController();
      }
    } finally {
      if (mounted) {
        if (generation == _cameraGeneration) {
          setState(() => _busy = false);
        } else if (_inactive) {
          setState(() => _busy = false);
        } else if (!_inactive && !_finishing && _controller == null) {
          setState(() => _busy = false);
          unawaited(_openCamera());
        }
      }
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || _busy || _finishing) return;
    const modes = [FlashMode.off, FlashMode.auto, FlashMode.always];
    final currentIndex = modes.indexOf(_flash);
    final next = modes[(currentIndex + 1) % modes.length];
    try {
      await controller.setFlashMode(next);
      if (mounted && identical(_controller, controller)) {
        setState(() => _flash = next);
      }
    } catch (_) {
      // Some front cameras and emulators do not support flash. Leave the
      // current mode unchanged so camera switching and capture stay available.
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null ||
        !controller.isInitialized ||
        _busy ||
        _finishing ||
        _finished) {
      return;
    }
    setState(() => _busy = true);
    try {
      final shutterDuration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 100);
      if (shutterDuration > Duration.zero) {
        setState(() => _shutterFlash = true);
        await Future<void>.delayed(shutterDuration);
        if (!mounted || _finishing || _finished) return;
        setState(() => _shutterFlash = false);
      }
      final nativePreviewSize = controller.previewSize;
      final previewAspectWidth = nativePreviewSize == null
          ? null
          : (controller.isPreviewPortrait
                    ? nativePreviewSize.height
                    : nativePreviewSize.width)
                .round();
      final previewAspectHeight = nativePreviewSize == null
          ? null
          : (controller.isPreviewPortrait
                    ? nativePreviewSize.width
                    : nativePreviewSize.height)
                .round();
      final targetAspectRatio =
          MediaQuery.orientationOf(context) == Orientation.portrait
          ? 3 / 4
          : 4 / 3;
      var file = await controller.takePicture();
      if (!mounted || _finishing || _finished) return;
      file = (await _applyPickedFileOptions(
        file,
        maxWidth: widget.maxWidth,
        maxHeight: widget.maxHeight,
        imageQuality: widget.imageQuality,
        targetAspectRatio: targetAspectRatio,
        previewAspectWidth: previewAspectWidth,
        previewAspectHeight: previewAspectHeight,
        mirrorHorizontally: !controller.isBackCamera,
        synchronousForTest: widget.testCameraSessions != null,
      ))!;
      if (!mounted || _finishing || _finished) return;
      final bytes = await file.readAsBytes();
      if (!mounted || _finishing || _finished) return;
      setState(() {
        _capturedBytes = bytes;
        _finishing = true;
      });
      final onCapturedPreview = widget.onCapturedPreview;
      if (onCapturedPreview != null) {
        await onCapturedPreview(bytes);
      } else if (widget.transitionDuration > Duration.zero) {
        await Future<void>.delayed(widget.transitionDuration);
      }
      if (mounted) _finish(file);
    } catch (error) {
      await _disposeController();
      if (mounted && !_finished) {
        setState(() {
          _error = error;
          _busy = false;
          _finishing = false;
        });
      }
    }
  }

  Future<void> _focus(
    Offset local,
    Size viewport,
    Rect sourceCrop,
    Size sourceSize,
  ) async {
    final controller = _controller;
    if (controller == null || !controller.isInitialized) return;
    final point = mapInlineCameraFocusPoint(
      local,
      viewport,
      sourceCrop,
      sourceSize,
      mirrorHorizontal: !controller.isBackCamera,
    );
    try {
      await controller.setFocusPoint(point);
    } catch (_) {}
    try {
      await controller.setExposurePoint(point);
    } catch (_) {}
  }

  Future<void> _zoomTo(double value) async {
    final controller = _controller;
    if (controller == null || !controller.isInitialized) return;
    try {
      final min = await controller.getMinZoomLevel();
      final max = await controller.getMaxZoomLevel();
      final zoom = value.clamp(min, max);
      await controller.setZoomLevel(zoom);
      if (mounted && identical(_controller, controller)) {
        setState(() => _zoom = zoom);
      }
    } catch (_) {}
  }

  Future<void> _systemFallback() async {
    if (_busy || _finishing || _finished) return;
    setState(() => _busy = true);
    try {
      final pickedFile =
          await (widget.systemPicker?.call() ??
              ImagePicker().pickImage(source: ImageSource.camera));
      final file = await _applyPickedFileOptions(
        pickedFile,
        maxWidth: widget.maxWidth,
        maxHeight: widget.maxHeight,
        imageQuality: widget.imageQuality,
        synchronousForTest: widget.testCameraSessions != null,
      );
      if (!mounted || _finishing || _finished) return;
      if (file == null) {
        _finish(null);
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted || _finishing || _finished) return;
      setState(() {
        _capturedBytes = bytes;
        _finishing = true;
      });
      final onCapturedPreview = widget.onCapturedPreview;
      if (onCapturedPreview != null) {
        await onCapturedPreview(bytes);
      } else if (widget.transitionDuration > Duration.zero) {
        await Future<void>.delayed(widget.transitionDuration);
      }
      if (mounted) _finish(file);
    } catch (error) {
      if (mounted && !_finished) {
        setState(() {
          _error = error;
          _busy = false;
          _finishing = false;
        });
      }
    }
  }

  void _finish(XFile? file) {
    if (_finished) return;
    _finished = true;
    _finishing = true;
    final onComplete = widget.onComplete;
    if (onComplete != null) {
      onComplete(file);
    } else if (mounted) {
      Navigator.of(context).pop<XFile>(file);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraGeneration++;
    unawaited(_disposeController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context)!;
    final controller = _controller;
    final cameraBody = ClipRRect(
      key: const ValueKey('inline-camera-surface'),
      borderRadius: BorderRadius.circular(26),
      child: Material(
        color: Colors.black,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compactCamera = constraints.maxWidth < 220;
            return Stack(
              fit: StackFit.expand,
              children: [
                if (_capturedBytes != null)
                  widget.onCapturedPreview == null
                      ? AnimatedScale(
                          duration: widget.transitionDuration,
                          scale: .22,
                          child: AnimatedOpacity(
                            duration: widget.transitionDuration,
                            opacity: .35,
                            child: Image.memory(
                              _capturedBytes!,
                              fit: BoxFit.cover,
                            ),
                          ),
                        )
                      : Image.memory(_capturedBytes!, fit: BoxFit.cover),
                if (_capturedBytes == null && widget.testPreview != null)
                  widget.testPreview!,
                if (_capturedBytes == null &&
                    widget.testPreview == null &&
                    controller?.isInitialized == true)
                  ListenableBuilder(
                    listenable: controller!.previewChanges,
                    builder: (context, _) => LayoutBuilder(
                      builder: (context, constraints) {
                        final viewport = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        final nativeSize = controller.previewSize;
                        final previewSize = nativeSize == null
                            ? viewport
                            : controller.isPreviewPortrait
                            ? Size(nativeSize.height, nativeSize.width)
                            : nativeSize;
                        final fittedCrop = applyBoxFit(
                          BoxFit.cover,
                          previewSize,
                          viewport,
                        ).source;
                        final crop = Rect.fromCenter(
                          center: previewSize.center(Offset.zero),
                          width: fittedCrop.width,
                          height: fittedCrop.height,
                        );
                        return GestureDetector(
                          onScaleStart: (_) => _baseZoom = _zoom,
                          onScaleUpdate: (details) =>
                              _zoomTo(_baseZoom * details.scale),
                          onTapDown: (details) => _focus(
                            details.localPosition,
                            viewport,
                            crop,
                            previewSize,
                          ),
                          child: Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.diagonal3Values(
                              controller.isBackCamera ||
                                      controller.frontPreviewAlreadyMirrored
                                  ? 1
                                  : -1,
                              1,
                              1,
                            ),
                            child: ClipRect(
                              child: FittedBox(
                                fit: BoxFit.cover,
                                child: SizedBox.fromSize(
                                  size: previewSize,
                                  child: controller.preview,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                if (_capturedBytes == null &&
                    widget.testPreview == null &&
                    controller?.isInitialized != true)
                  Center(
                    child: _error == null
                        ? const CircularProgressIndicator()
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.no_photography_outlined,
                                color: Colors.white,
                                size: 40,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                strings.inlineCameraUnavailable,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                              TextButton.icon(
                                key: const ValueKey(
                                  'inline-camera-system-fallback',
                                ),
                                onPressed: _busy ? null : _systemFallback,
                                icon: const Icon(Icons.open_in_new),
                                label: Text(strings.inlineCameraOpenSystem),
                              ),
                            ],
                          ),
                  ),
                if (_capturedBytes == null && _expanded && !compactCamera)
                  Positioned(
                    right: 12,
                    top: 12,
                    child: AnimatedSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(.15, 0),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: _expanded
                          ? Column(
                              key: const ValueKey('inline-camera-options'),
                              children: [
                                _roundAction(
                                  key: const ValueKey('inline-camera-flash'),
                                  icon: _flash == FlashMode.off
                                      ? Icons.flash_off
                                      : _flash == FlashMode.auto
                                      ? Icons.flash_auto
                                      : Icons.flash_on,
                                  label: strings.inlineCameraFlash,
                                  onPressed: _busy ? null : _toggleFlash,
                                ),
                                const SizedBox(height: 10),
                                _roundAction(
                                  key: const ValueKey('inline-camera-switch'),
                                  icon: Icons.cameraswitch_outlined,
                                  label: strings.inlineCameraSwitch,
                                  onPressed: _busy ? null : _flipCamera,
                                ),
                                const SizedBox(height: 10),
                                _roundAction(
                                  key: const ValueKey(
                                    'inline-camera-close-options',
                                  ),
                                  icon: Icons.close,
                                  label: strings.inlineCameraCloseOptions,
                                  onPressed: () =>
                                      setState(() => _expanded = false),
                                ),
                              ],
                            )
                          : const SizedBox(
                              key: ValueKey('inline-camera-options-empty'),
                            ),
                    ),
                  ),
                Positioned(
                  left: 16,
                  top: compactCamera ? 16 : null,
                  bottom: compactCamera ? null : 16,
                  child: _roundAction(
                    key: const ValueKey('inline-camera-back'),
                    icon: Icons.arrow_back,
                    label: strings.inlineCameraBack,
                    onPressed: _busy || _finishing ? null : () => _finish(null),
                  ),
                ),
                Positioned(
                  bottom: 12,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Semantics(
                      button: true,
                      label: strings.inlineCameraTakePhoto,
                      child: InkWell(
                        key: const ValueKey('inline-camera-shutter'),
                        customBorder: const CircleBorder(),
                        onTap: _busy || _finishing ? null : _capture,
                        child: Container(
                          width: 70,
                          height: 70,
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                          ),
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (!compactCamera)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: _roundAction(
                      key: const ValueKey('inline-camera-more'),
                      icon: _expanded ? Icons.close : Icons.more_horiz,
                      label: _expanded
                          ? strings.inlineCameraCloseOptions
                          : strings.inlineCameraMoreOptions,
                      onPressed: _busy || _finishing
                          ? null
                          : () => setState(() => _expanded = !_expanded),
                    ),
                  ),
                if (_busy && controller?.isInitialized == true)
                  const Positioned.fill(
                    child: ColoredBox(color: Color(0x22FFFFFF)),
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _shutterFlash ? .82 : 0,
                      duration: const Duration(milliseconds: 100),
                      child: const ColoredBox(color: Colors.white),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );

    if (widget.inOverlay) return SizedBox.expand(child: cameraBody);
    final height = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 640, maxHeight: height * .88),
          child: AspectRatio(
            aspectRatio:
                MediaQuery.orientationOf(context) == Orientation.portrait
                ? 3 / 4
                : 4 / 3,
            child: cameraBody,
          ),
        ),
      ),
    );
  }

  Widget _roundAction({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) => Padding(
    padding: const EdgeInsets.all(2),
    child: IconButton.filledTonal(
      key: key,
      onPressed: onPressed,
      tooltip: label,
      style: IconButton.styleFrom(
        backgroundColor: const Color(0xCC24282E),
        foregroundColor: Colors.white,
        minimumSize: const Size(52, 52),
      ),
      icon: Icon(icon),
    ),
  );
}

@visibleForTesting
Offset mapInlineCameraFocusPoint(
  Offset local,
  Size viewport,
  Rect sourceCrop,
  Size sourceSize, {
  bool mirrorHorizontal = false,
}) => Offset(
  (mirrorHorizontal
          ? 1 -
                (sourceCrop.left +
                        local.dx / viewport.width * sourceCrop.width) /
                    sourceSize.width
          : (sourceCrop.left + local.dx / viewport.width * sourceCrop.width) /
                sourceSize.width)
      .clamp(0.0, 1.0),
  ((sourceCrop.top + local.dy / viewport.height * sourceCrop.height) /
          sourceSize.height)
      .clamp(0.0, 1.0),
);

Future<XFile?> _pickSystemPhoto(
  SystemCameraPicker systemPicker, {
  double? maxWidth,
  double? maxHeight,
  int? imageQuality,
}) async {
  final file = await systemPicker();
  return _applyPickedFileOptions(
    file,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    imageQuality: imageQuality,
  );
}

Future<XFile?> _applyPickedFileOptions(
  XFile? file, {
  double? maxWidth,
  double? maxHeight,
  int? imageQuality,
  double? targetAspectRatio,
  int? previewAspectWidth,
  int? previewAspectHeight,
  bool mirrorHorizontally = false,
  bool synchronousForTest = false,
}) async {
  if (file == null ||
      (maxWidth == null &&
          maxHeight == null &&
          imageQuality == null &&
          targetAspectRatio == null &&
          previewAspectWidth == null &&
          !mirrorHorizontally)) {
    return file;
  }
  final bytes = await file.readAsBytes();
  final processedBytes = await _applyCaptureOptions(
    bytes,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    imageQuality: imageQuality,
    targetAspectRatio: targetAspectRatio,
    previewAspectWidth: previewAspectWidth,
    previewAspectHeight: previewAspectHeight,
    mirrorHorizontally: mirrorHorizontally,
    synchronousForTest: synchronousForTest,
  );
  final mimeType =
      image.findFormatForData(processedBytes) == image.ImageFormat.png
      ? 'image/png'
      : 'image/jpeg';
  return XFile.fromData(processedBytes, name: file.name, mimeType: mimeType);
}

Future<Uint8List> _applyCaptureOptions(
  Uint8List bytes, {
  double? maxWidth,
  double? maxHeight,
  int? imageQuality,
  double? targetAspectRatio,
  int? previewAspectWidth,
  int? previewAspectHeight,
  bool mirrorHorizontally = false,
  bool synchronousForTest = false,
}) async {
  if (synchronousForTest) {
    return _applyCaptureOptionsSync(
      bytes,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
      targetAspectRatio: targetAspectRatio,
      previewAspectWidth: previewAspectWidth,
      previewAspectHeight: previewAspectHeight,
      mirrorHorizontally: mirrorHorizontally,
    );
  }
  try {
    return await Isolate.run(
      () => _applyCaptureOptionsSync(
        bytes,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        imageQuality: imageQuality,
        targetAspectRatio: targetAspectRatio,
        previewAspectWidth: previewAspectWidth,
        previewAspectHeight: previewAspectHeight,
        mirrorHorizontally: mirrorHorizontally,
      ),
    );
  } catch (_) {
    return _applyCaptureOptionsSync(
      bytes,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
      targetAspectRatio: targetAspectRatio,
      previewAspectWidth: previewAspectWidth,
      previewAspectHeight: previewAspectHeight,
      mirrorHorizontally: mirrorHorizontally,
    );
  }
}

Uint8List _applyCaptureOptionsSync(
  Uint8List bytes, {
  double? maxWidth,
  double? maxHeight,
  int? imageQuality,
  double? targetAspectRatio,
  int? previewAspectWidth,
  int? previewAspectHeight,
  bool mirrorHorizontally = false,
}) {
  final decoded = image.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Could not process the captured photo.');
  }
  if ((maxWidth != null && maxWidth <= 0) ||
      (maxHeight != null && maxHeight <= 0) ||
      (imageQuality != null && (imageQuality < 0 || imageQuality > 100))) {
    throw ArgumentError('Invalid image capture options.');
  }
  final oriented = image.bakeOrientation(decoded);
  final previewFramed =
      previewAspectWidth == null || previewAspectHeight == null
      ? oriented
      : _centerCropToAspect(
          oriented,
          previewAspectWidth / previewAspectHeight,
          aspectWidth: previewAspectWidth,
          aspectHeight: previewAspectHeight,
        );
  final cropped = targetAspectRatio == null
      ? previewFramed
      : _centerCropToAspect(previewFramed, targetAspectRatio);
  final framed = mirrorHorizontally ? image.flipHorizontal(cropped) : cropped;
  final int width;
  final int height;
  if (targetAspectRatio != null) {
    final ratioWidth = targetAspectRatio < 1 ? 3 : 4;
    final ratioHeight = targetAspectRatio < 1 ? 4 : 3;
    var ratioUnits = math.min(
      framed.width ~/ ratioWidth,
      framed.height ~/ ratioHeight,
    );
    if (maxWidth != null) {
      ratioUnits = math.min(ratioUnits, maxWidth.floor() ~/ ratioWidth);
    }
    if (maxHeight != null) {
      ratioUnits = math.min(ratioUnits, maxHeight.floor() ~/ ratioHeight);
    }
    if (ratioUnits < 1) {
      throw const FormatException(
        'Capture size is too small for the requested bounds.',
      );
    }
    width = ratioUnits * ratioWidth;
    height = ratioUnits * ratioHeight;
  } else {
    var scale = 1.0;
    if (maxWidth != null && framed.width > maxWidth) {
      scale = math.min(scale, maxWidth / framed.width);
    }
    if (maxHeight != null && framed.height > maxHeight) {
      scale = math.min(scale, maxHeight / framed.height);
    }
    width = math.max(1, (framed.width * scale).round());
    height = math.max(1, (framed.height * scale).round());
  }
  final resized = width != framed.width || height != framed.height;
  if (identical(framed, decoded) && !resized && imageQuality == null) {
    return bytes;
  }
  final output = resized
      ? image.copyResize(
          framed,
          width: width,
          height: height,
          interpolation: image.Interpolation.average,
        )
      : framed;
  if (imageQuality != null ||
      image.findFormatForData(bytes) != image.ImageFormat.png) {
    return Uint8List.fromList(
      image.encodeJpg(output, quality: imageQuality ?? 100),
    );
  }
  return Uint8List.fromList(image.encodePng(output, level: 6));
}

@visibleForTesting
Uint8List applyInlineCameraFrame(
  Uint8List bytes, {
  required double targetAspectRatio,
  int? previewAspectWidth,
  int? previewAspectHeight,
  bool mirrorHorizontally = false,
  double? maxWidth,
  double? maxHeight,
}) => _applyCaptureOptionsSync(
  bytes,
  targetAspectRatio: targetAspectRatio,
  previewAspectWidth: previewAspectWidth,
  previewAspectHeight: previewAspectHeight,
  mirrorHorizontally: mirrorHorizontally,
  maxWidth: maxWidth,
  maxHeight: maxHeight,
);

image.Image _centerCropToAspect(
  image.Image source,
  double targetAspectRatio, {
  int? aspectWidth,
  int? aspectHeight,
}) {
  if (!targetAspectRatio.isFinite || targetAspectRatio <= 0) {
    throw ArgumentError.value(targetAspectRatio, 'targetAspectRatio');
  }
  final sourceAspectRatio = source.width / source.height;
  if ((sourceAspectRatio - targetAspectRatio).abs() < .0001) return source;
  if (aspectWidth != null || aspectHeight != null) {
    if (aspectWidth == null ||
        aspectHeight == null ||
        aspectWidth <= 0 ||
        aspectHeight <= 0) {
      throw ArgumentError('Both preview aspect dimensions must be positive.');
    }
    final width = sourceAspectRatio > targetAspectRatio
        ? (source.height * targetAspectRatio).round().clamp(1, source.width)
        : source.width;
    final height = sourceAspectRatio > targetAspectRatio
        ? source.height
        : (source.width / targetAspectRatio).round().clamp(1, source.height);
    return image.copyCrop(
      source,
      x: (source.width - width) ~/ 2,
      y: (source.height - height) ~/ 2,
      width: width,
      height: height,
    );
  }
  final ratioWidth = aspectWidth ?? (targetAspectRatio < 1 ? 3 : 4);
  final ratioHeight = aspectHeight ?? (targetAspectRatio < 1 ? 4 : 3);
  if (ratioWidth <= 0 || ratioHeight <= 0) {
    throw ArgumentError('Aspect dimensions must be positive.');
  }
  final ratioUnits = math.min(
    source.width ~/ ratioWidth,
    source.height ~/ ratioHeight,
  );
  final width = ratioUnits * ratioWidth;
  final height = ratioUnits * ratioHeight;
  if (width < 1 || height < 1) {
    throw const FormatException('Captured photo is too small to crop.');
  }
  return image.copyCrop(
    source,
    x: (source.width - width) ~/ 2,
    y: (source.height - height) ~/ 2,
    width: width,
    height: height,
  );
}

class _CameraControllerSession implements InlineCameraSession {
  _CameraControllerSession(this._description);

  final CameraDescription _description;
  CameraController? _controller;

  CameraController _createController(ResolutionPreset preset) =>
      CameraController(
        _description,
        preset,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

  CameraController get _activeController =>
      _controller ??= _createController(ResolutionPreset.max);

  @override
  bool get isBackCamera =>
      _description.lensDirection == CameraLensDirection.back;

  @override
  bool get isInitialized => _controller?.value.isInitialized == true;

  @override
  bool get isPreviewPortrait {
    final controller = _controller;
    if (controller == null) return true;
    final orientation =
        controller.value.previewPauseOrientation ??
        controller.value.lockedCaptureOrientation ??
        controller.value.deviceOrientation;
    return orientation == DeviceOrientation.portraitUp ||
        orientation == DeviceOrientation.portraitDown;
  }

  @override
  bool get frontPreviewAlreadyMirrored =>
      !isBackCamera && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Listenable get previewChanges => _activeController;

  @override
  Size? get previewSize {
    final size = _controller?.value.previewSize;
    return size == null ? null : Size(size.width, size.height);
  }

  @override
  Widget get preview => CameraPreview(_activeController);

  @override
  Future<void> initialize() async {
    var controller = _activeController;
    try {
      await controller.initialize();
    } catch (_) {
      await controller.dispose();
      if (defaultTargetPlatform != TargetPlatform.iOS) {
        controller = _createController(ResolutionPreset.high);
        _controller = controller;
        await controller.initialize();
        return;
      }

      controller = _createController(ResolutionPreset.medium);
      _controller = controller;
      try {
        await controller.initialize();
      } catch (_) {
        await controller.dispose();
        controller = _createController(ResolutionPreset.high);
        _controller = controller;
        await controller.initialize();
        return;
      }
      if (_isFourThree(controller.value.previewSize)) return;

      await controller.dispose();
      controller = _createController(ResolutionPreset.max);
      _controller = controller;
      try {
        await controller.initialize();
      } catch (_) {
        await controller.dispose();
        controller = _createController(ResolutionPreset.high);
        _controller = controller;
        await controller.initialize();
      }
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.iOS ||
        _isFourThree(controller.value.previewSize)) {
      return;
    }

    await controller.dispose();
    controller = _createController(ResolutionPreset.medium);
    _controller = controller;
    try {
      await controller.initialize();
    } catch (_) {
      await controller.dispose();
      controller = _createController(ResolutionPreset.max);
      _controller = controller;
      try {
        await controller.initialize();
      } catch (_) {
        await controller.dispose();
        controller = _createController(ResolutionPreset.high);
        _controller = controller;
        await controller.initialize();
      }
      return;
    }
    if (!_isFourThree(controller.value.previewSize)) {
      await controller.dispose();
      controller = _createController(ResolutionPreset.max);
      _controller = controller;
      try {
        await controller.initialize();
      } catch (_) {
        await controller.dispose();
        controller = _createController(ResolutionPreset.high);
        _controller = controller;
        await controller.initialize();
      }
    }
  }

  bool _isFourThree(Size? size) {
    if (size == null || size.isEmpty) return false;
    return ((math.max(size.width, size.height) /
                    math.min(size.width, size.height)) -
                4 / 3)
            .abs() <
        .01;
  }

  @override
  Future<XFile> takePicture() => _activeController.takePicture();

  @override
  Future<void> setFlashMode(FlashMode mode) =>
      _activeController.setFlashMode(mode);

  @override
  Future<void> setFocusPoint(Offset point) =>
      _activeController.setFocusPoint(point);

  @override
  Future<void> setExposurePoint(Offset point) =>
      _activeController.setExposurePoint(point);

  @override
  Future<double> getMinZoomLevel() => _activeController.getMinZoomLevel();

  @override
  Future<double> getMaxZoomLevel() => _activeController.getMaxZoomLevel();

  @override
  Future<void> setZoomLevel(double value) =>
      _activeController.setZoomLevel(value);

  @override
  Future<void> dispose() async {
    final controller = _controller;
    _controller = null;
    if (controller != null) await controller.dispose();
  }
}
