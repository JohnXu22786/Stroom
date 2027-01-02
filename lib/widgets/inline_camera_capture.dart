import 'dart:async';
import 'dart:developer' show TimelineTask;
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:image/image.dart' as image;
import 'package:flutter/foundation.dart'
    show
        kDebugMode,
        kIsWeb,
        defaultTargetPlatform,
        TargetPlatform,
        debugPrint,
        visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:image_picker/image_picker.dart';

import 'camera_photo_file_stub.dart'
    if (dart.library.io) 'camera_photo_file_io.dart' as camera_photo_file;

import '../l10n/app_localizations.dart';
import '../pages/image_editor_route.dart';
import '../services/camera_capture_preferences.dart';

typedef SystemCameraPicker = Future<XFile?> Function();

/// Releases camera-owned processed files after the caller has copied their bytes.
Future<void> cleanupCameraPhotoFile(XFile file) =>
    camera_photo_file.deleteOwnedCameraPhoto(file.path);

abstract interface class InlineCameraSession {
  factory InlineCameraSession(CameraDescription description) =
      _CameraControllerSession;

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

typedef InlineCameraSessionFactory = Future<List<InlineCameraSession>>
    Function();

@visibleForTesting
Future<T> initializeCameraWithHighFallback<T>({
  required T Function(ResolutionPreset preset) create,
  required Future<void> Function(T controller) initialize,
  required Future<void> Function(T controller) dispose,
  required void Function(T controller) onController,
  void Function(Object error)? onFallback,
}) async {
  // Keep the live viewfinder responsive; the native camera plugin requests the
  // highest supported still resolution independently.
  var controller = create(ResolutionPreset.high);
  onController(controller);
  try {
    await initialize(controller);
    return controller;
  } catch (error) {
    onFallback?.call(error);
    await dispose(controller);
    controller = create(ResolutionPreset.medium);
    onController(controller);
    await initialize(controller);
    return controller;
  }
}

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
  bool Function()? isCaptureCurrent,
  Future<void> Function(Uint8List bytes)? onCapturedPreview,
  Future<void> Function(Uint8List bytes)? onCapturedPreviewUpdated,
  VoidCallback? onCapturedPreviewLanded,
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
      isCaptureCurrent: isCaptureCurrent,
      systemPicker: systemPicker,
      onCapturedPreview: onCapturedPreview,
      onCapturedPreviewUpdated: onCapturedPreviewUpdated,
      onCapturedPreviewLanded: onCapturedPreviewLanded,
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
  required bool Function()? isCaptureCurrent,
  required SystemCameraPicker systemPicker,
  required Future<void> Function(Uint8List bytes)? onCapturedPreview,
  required Future<void> Function(Uint8List bytes)? onCapturedPreviewUpdated,
  required VoidCallback? onCapturedPreviewLanded,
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

  final transitionDuration = MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 350);
  final result = Completer<XFile?>();
  final cameraKey = GlobalKey<_AnchoredInlineCameraState>();
  late final OverlayEntry entry;
  late final LocalHistoryEntry history;
  var finished = false;
  final cameraVisible = ValueNotifier(true);

  void finish(XFile? file) {
    if (finished) return;
    finished = true;
    if (!result.isCompleted) result.complete(file);
    entry.remove();
    history.remove();
    cameraVisible.dispose();
  }

  entry = OverlayEntry(
    builder: (overlayContext) {
      final cameraRect = _cameraPanel(MediaQuery.of(overlayContext));
      return _AnchoredInlineCamera(
        key: cameraKey,
        origin: origin,
        originKey: originKey,
        cameraRect: cameraRect,
        destinationKey: captureDestinationKey,
        isCaptureCurrent: isCaptureCurrent,
        overlayBox: overlayBox,
        duration: transitionDuration,
        systemPicker: systemPicker,
        onCapturedPreview: onCapturedPreview,
        onCapturedPreviewUpdated: onCapturedPreviewUpdated,
        onCapturedPreviewLanded: onCapturedPreviewLanded,
        visible: cameraVisible,
        onOpenAdvancedEditor:
            (bytes, fileName, sourceRect, imageSize, onSaveStarted) async {
          cameraVisible.value = false;
          var saveStarted = false;
          try {
            final result = await _launchAdvancedEditor(
              context,
              bytes,
              fileName: fileName,
              sourceRect: sourceRect ?? cameraRect,
              surfaceRect: cameraRect,
              imageSize: imageSize,
              onSaveStarted: () async {
                saveStarted = true;
                cameraVisible.value = true;
                await onSaveStarted();
              },
            );
            return result;
          } finally {
            if (!finished && !saveStarted) cameraVisible.value = true;
          }
        },
        testCameraSessions: testCameraSessions,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        imageQuality: imageQuality,
        onComplete: finish,
      );
    },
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

Rect _cameraPanel(MediaQueryData media) {
  final window = media.size;
  final w = window.width;
  final preferred = switch (w) {
    <= 400 => w - 24,
    <= 500 => 376 + (w - 400) * .84,
    <= 600 => 460 + (w - 500) * .44,
    <= 700 => 504 + (w - 600) * .42,
    <= 800 => 546 + (w - 700) * .54,
    _ => math.min(640.0, w * .75),
  };
  final safe = media.viewPadding;
  final top = math.max(12.0, safe.top + 8);
  final bottom = window.height -
      math.max(12.0, math.max(safe.bottom, media.viewInsets.bottom) + 8);
  final aspect = media.orientation == Orientation.portrait ? .75 : 4 / 3;
  final width = math.max(
    0.0,
    math.min(
      preferred,
      math.min(w - safe.horizontal - 24, (bottom - top) * aspect),
    ),
  );
  final height = width / aspect;
  return Rect.fromLTWH(
    safe.left + (w - safe.horizontal - width) / 2,
    bottom - height,
    width,
    height,
  );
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
    required this.originKey,
    required this.cameraRect,
    required this.destinationKey,
    required this.isCaptureCurrent,
    required this.overlayBox,
    required this.duration,
    required this.systemPicker,
    required this.onCapturedPreview,
    required this.onCapturedPreviewUpdated,
    required this.onCapturedPreviewLanded,
    required this.visible,
    required this.onOpenAdvancedEditor,
    required this.testCameraSessions,
    required this.maxWidth,
    required this.maxHeight,
    required this.imageQuality,
    required this.onComplete,
  });

  final Rect origin;
  final GlobalKey originKey;
  final Rect cameraRect;
  final GlobalKey destinationKey;
  final bool Function()? isCaptureCurrent;
  final RenderBox overlayBox;
  final Duration duration;
  final SystemCameraPicker systemPicker;
  final Future<void> Function(Uint8List bytes)? onCapturedPreview;
  final Future<void> Function(Uint8List bytes)? onCapturedPreviewUpdated;
  final VoidCallback? onCapturedPreviewLanded;
  final ValueNotifier<bool> visible;
  final Future<Uint8List?> Function(
    Uint8List bytes,
    String fileName,
    Rect? sourceRect,
    Size? imageSize,
    Future<void> Function() onSaveStarted,
  ) onOpenAdvancedEditor;
  final InlineCameraSessionFactory? testCameraSessions;
  final double? maxWidth;
  final double? maxHeight;
  final int? imageQuality;
  final ValueChanged<XFile?> onComplete;

  @override
  State<_AnchoredInlineCamera> createState() => _AnchoredInlineCameraState();
}

class _AnchoredInlineCameraState extends State<_AnchoredInlineCamera> {
  final _captureKey = GlobalKey<_InlineCameraCaptureState>();
  late Rect _rect = widget.origin;
  bool _animatingToCapture = false;
  bool _overlayVisible = false;
  bool _completionStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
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
        _rect =
            _rectForKey(widget.originKey, widget.overlayBox) ?? widget.origin;
      });
      await Future<void>.delayed(widget.duration);
    }
    if (file == null) {
      // Keep the composer session reserved while a dismissed export settles.
      if (mounted) widget.visible.value = false;
      await _captureKey.currentState?._exportSettled;
    }
    widget.onComplete(file);
  }

  void _restoreAfterAdvancedFailure() {
    if (!mounted) return;
    if (widget.isCaptureCurrent?.call() == false) {
      dismiss();
      return;
    }
    widget.visible.value = true;
    setState(() {
      _animatingToCapture = false;
      _overlayVisible = true;
    });
  }

  void dismiss() {
    // Cancel pending edits before the overlay starts its reverse animation.
    final capture = _captureKey.currentState;
    if (capture == null) {
      unawaited(_complete(null));
    } else {
      capture._finish(null);
    }
  }

  Future<void> _animateCapturePreview(Uint8List bytes) async {
    final composerTransition = widget.onCapturedPreview?.call(bytes);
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
    await composerTransition;
    if (widget.duration > Duration.zero) {
      await Future<void>.delayed(widget.duration);
    }
    widget.onCapturedPreviewLanded?.call();
    if (mounted) widget.visible.value = false;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: widget.visible,
        builder: (context, visible, _) => Positioned.fill(
          child: BlockSemantics(
            blocking: visible,
            child: Stack(
              children: [
                if (visible)
                  const Positioned.fill(
                    child: ModalBarrier(
                      color: Colors.transparent,
                      dismissible: false,
                      barrierSemanticsDismissible: false,
                    ),
                  ),
                if (visible)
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
                  rect: _overlayVisible ? widget.cameraRect : _rect,
                  duration: widget.duration,
                  curve: Curves.easeInOutCubic,
                  child: IgnorePointer(
                    ignoring: !visible,
                    child: Opacity(
                      opacity: visible ? 1 : 0,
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
                                key: _captureKey,
                                inOverlay: true,
                                transitionDuration: widget.duration,
                                systemPicker: widget.systemPicker,
                                onCapturedPreview: _animateCapturePreview,
                                onCapturedPreviewUpdated:
                                    widget.onCapturedPreviewUpdated,
                                onCapturedPreviewLanded:
                                    widget.onCapturedPreviewLanded,
                                onAdvancedEditorFailure:
                                    _restoreAfterAdvancedFailure,
                                onOpenAdvancedEditor:
                                    widget.onOpenAdvancedEditor,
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
                  ),
                ),
                if (visible && _animatingToCapture)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                          color: Colors.black.withValues(alpha: .01)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

@visibleForTesting
class InlineCameraCapture extends StatefulWidget {
  @visibleForTesting
  static Future<void> Function()? beforeExportForTesting;

  @visibleForTesting
  const InlineCameraCapture({
    super.key,
    this.testPreview,
    this.testCameraSessions,
    this.systemPicker,
    this.onCapturedPreview,
    this.onCapturedPreviewUpdated,
    this.onCapturedPreviewLanded,
    this.onAdvancedEditorFailure,
    this.onOpenAdvancedEditor,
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
  final Future<void> Function(Uint8List bytes)? onCapturedPreviewUpdated;
  final VoidCallback? onCapturedPreviewLanded;
  final VoidCallback? onAdvancedEditorFailure;
  final Future<Uint8List?> Function(
    Uint8List bytes,
    String fileName,
    Rect? sourceRect,
    Size? imageSize,
    Future<void> Function() onSaveStarted,
  )? onOpenAdvancedEditor;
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
  final List<XFile> _ownedCaptureFiles = [];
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
  bool _quickActionsExpanded = false;
  bool _cropMode = false;
  Rect? _cropRect;
  // Pixel bounds in the original framed (and mirrored) photo, before quick turns.
  Rect? _selection;
  InlineCameraPendingStill? _frame;
  int _decodeEdge = 1;
  bool _reviewControlsHidden = false;
  bool _advancedEditorOpen = false;
  int _rotationQuarterTurns = 0;
  int _rotationTransitionDirection = 1;
  int _rotationTransitionGeneration = 0;
  int _cropDraftTurns = 0;
  Size? _cropDraftImageSize;
  bool _editingImage = false;
  Size? _imageSize;
  Offset? _cropDragStart;
  bool _takingPicture = false;
  InlineCameraPendingStill? _pendingStill;
  Uint8List? _capturedBytes;
  Uint8List? _cropTransitionSource;
  Rect? _cropTransitionRect;
  Size? _cropTransitionImageSize;
  XFile? _capturedFile;
  final GlobalKey _capturePreviewKey = GlobalKey();
  final GlobalKey _cameraSurfaceKey = GlobalKey();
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
      if (_capturedBytes == null) unawaited(_openCamera());
    }
  }

  Future<List<InlineCameraSession>> _loadCameras() async {
    final testFactory = widget.testCameraSessions;
    if (testFactory != null) return testFactory();
    final cameras = await availableCameras();
    final sessions = cameras.map(InlineCameraSession.new).toList();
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
      _recordPreviewMetrics(controller);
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

  void _recordPreviewMetrics(InlineCameraSession controller) {
    _cameraMetric(
      'preview_available',
      lens: controller.isBackCamera ? 'back' : 'front',
      preview: controller.previewSize,
      format: 'jpeg',
      preset: controller is _CameraControllerSession
          ? controller.activePreviewPreset
          : null,
    );
  }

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
      _recordPreviewMetrics(controller);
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
    final timing = TimelineTask()..start('Inline camera capture');
    final captureClock = Stopwatch()..start();
    _cameraMetric(
      'shutter_pressed',
      lens: controller.isBackCamera ? 'back' : 'front',
      preview: controller.previewSize,
      format: 'jpeg',
    );
    setState(() {
      _busy = true;
      _takingPicture = true;
    });
    try {
      final request = controller.takePicture();
      final shutterDuration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 100);
      if (shutterDuration > Duration.zero) {
        setState(() => _shutterFlash = true);
        timing.instant('Shutter feedback');
        unawaited(
          Future<void>.delayed(shutterDuration).then((_) {
            if (mounted) setState(() => _shutterFlash = false);
          }),
        );
      }
      final previewSize = _previewSize(controller);
      final mirror = !controller.isBackCamera;
      final sensorTurns = controller is _CameraControllerSession
          ? controller.sensorTurns
          : mirror
              ? 3
              : 1;
      final targetAspectRatio =
          MediaQuery.orientationOf(context) == Orientation.portrait
              ? 3 / 4
              : 4 / 3;
      _cameraMetric(
        'still_bounds_requested',
        preview: previewSize,
        bound: '${widget.maxWidth ?? 'none'}x${widget.maxHeight ?? 'none'}',
      );
      final source = await request;
      timing.instant('Native capture complete');
      _cameraMetric(
        'native_capture_complete',
        elapsedMs: captureClock.elapsedMilliseconds,
        lens: controller.isBackCamera ? 'back' : 'front',
        preview: previewSize,
        format: 'jpeg',
      );
      final Uint8List original;
      try {
        if (!mounted || _finishing || _finished) return;
        original = await source.readAsBytes();
      } finally {
        if (controller is _CameraControllerSession) {
          unawaited(camera_photo_file.releaseNativeCapture(source));
        }
      }
      _cameraMetric(
        'still_bytes_ready',
        byteCount: original.length,
        format: image.findFormatForData(original).name,
      );
      if (!mounted || _finishing || _finished) return;
      final edge = _panelEdge(context, _cameraSurfaceKey.currentContext!.size!);
      final frame = InlineCameraPendingStill(
        key: const ValueKey('inline-camera-still'),
        bytes: original,
        targetAspectRatio: targetAspectRatio,
        previewSize: previewSize,
        mirror: mirror,
        sensorTurns: sensorTurns,
        decodeEdge: edge,
      );
      setState(() => _pendingStill = frame);
      final originalSize = await _decodeStill(original, edge, context);
      if (!mounted || _finishing || _finished) return;
      final turns = _stillTurns(originalSize, previewSize, sensorTurns);
      final imageSize = _frameRect(
        turns.isOdd ? originalSize.flipped : originalSize,
        previewSize,
        targetAspectRatio,
      ).size;
      if (imageSize.isEmpty) throw const FormatException('Empty frame');
      _cameraMetric('still_source_dimensions', dimensions: originalSize);
      if (controller is _CameraControllerSession &&
          identical(controller, _controller)) {
        unawaited(controller.freeze());
      }
      timing.instant('Review image ready');
      _cameraMetric(
        'editable_ready',
        elapsedMs: captureClock.elapsedMilliseconds,
        dimensions: imageSize,
      );
      setState(() {
        _pendingStill = null;
        _takingPicture = false;
        _capturedBytes = original;
        _frame = frame;
        _decodeEdge = edge;
        _reviewControlsHidden = false;
        _capturedFile = source;
        _busy = false;
        _quickActionsExpanded = false;
        _cropMode = false;
        _cropRect = null;
        _rotationQuarterTurns = 0;
        _imageSize = imageSize;
      });
      unawaited(_sharpenReview());
    } catch (error) {
      _cameraMetric('capture_failed', reason: error.runtimeType.toString());
      await _disposeController();
      if (mounted && !_finished) {
        setState(() {
          _pendingStill = null;
          _takingPicture = false;
          _error = error;
          _busy = false;
          _finishing = false;
        });
      }
    } finally {
      captureClock.stop();
      timing.finish();
    }
  }

  Future<void> _confirmCapture() async {
    final file = _capturedFile;
    final bytes = _capturedBytes;
    if (file == null ||
        bytes == null ||
        _finishing ||
        _finished ||
        _editingImage) {
      return;
    }
    final transitionTiming = TimelineTask()..start('Inline camera return');
    transitionTiming.instant('Return transition started');
    setState(() {
      _finishing = true;
      _reviewControlsHidden = true;
    });
    try {
      final callback = widget.onCapturedPreview;
      final thumbnail = callback != null &&
              (widget.testCameraSessions == null ||
                  widget.onCapturedPreviewUpdated != null)
          ? await _thumbnail()
          : null;
      if (!mounted || _finished) return;
      final transition = thumbnail == null ? null : callback!(thumbnail);
      final (output, _) = await (
        _reviewBytes(bytes),
        transition ?? Future<void>.value(),
      ).wait;
      if (!mounted || _finished) return;
      if (!widget.inOverlay && ModalRoute.of(context)?.isActive == false) {
        return;
      }
      final confirmed = widget.inOverlay && _frame != null
          ? _memoryPhoto(output)
          : _frame == null && identical(output, bytes)
              ? file
              : await _saveProcessedPhoto(
                  output,
                  file,
                  synchronousForTest: widget.testCameraSessions != null,
                );
      _trackOwnedCaptureFile(confirmed);
      if (!mounted || _finished) {
        await _cleanupOwnedCaptureFiles();
        return;
      }
      if (transition == null) {
        await callback?.call(output);
      }
      transitionTiming.instant('Return transition preview delivered');
      if (mounted) _finish(confirmed);
    } catch (error) {
      if (mounted && !_finished) {
        setState(() {
          _finishing = false;
          _reviewControlsHidden = false;
          _error = error;
        });
      }
    } finally {
      if (mounted && !_finished && !_finishing) {
        widget.onAdvancedEditorFailure?.call();
      }
      transitionTiming.finish();
    }
  }

  void _toggleCrop() {
    if (_finishing || _editingImage) return;
    if (_cropMode) {
      _restoreCropDraft(exitCrop: true);
      return;
    }
    setState(() {
      _rotationTransitionGeneration = 0;
      _cropDraftTurns = _rotationQuarterTurns;
      _cropDraftImageSize = _imageSize;
      _cropMode = true;
      _quickActionsExpanded = true;
      _cropRect ??= const Rect.fromLTRB(.1, .18, .9, .77);
    });
  }

  void _restoreCropDraft({required bool exitCrop}) {
    final turnDelta = (_rotationQuarterTurns - _cropDraftTurns + 4) % 4;
    setState(() {
      if (turnDelta == 1 || turnDelta == 3) {
        _rotationTransitionDirection = turnDelta == 1 ? -1 : 1;
        _rotationTransitionGeneration++;
      }
      _rotationQuarterTurns = _cropDraftTurns;
      _imageSize = _cropDraftImageSize ?? _imageSize;
      _editingImage = false;
      if (exitCrop) {
        _cropDraftImageSize = null;
        _cropMode = false;
        _editingImage = false;
      }
    });
  }

  void _rotateQuick(int direction) {
    if (_capturedBytes == null || _finishing || _editingImage) return;
    setState(() {
      _rotationQuarterTurns = (_rotationQuarterTurns + direction) % 4;
      _rotationTransitionDirection = direction;
      _rotationTransitionGeneration++;
      _imageSize = _imageSize?.flipped;
      _cropRect = null;
    });
  }

  Future<Uint8List?> _thumbnail() async {
    final boundary = _capturePreviewKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || boundary.size.isEmpty) {
      return null;
    }
    final shot = await boundary.toImage(
      pixelRatio: 192 / boundary.size.longestSide,
    );
    try {
      final data = await shot.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      shot.dispose();
    }
  }

  Future<void>? _exportSettled;

  Future<T> _trackExport<T>(Future<T> task) {
    _exportSettled = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }

  Future<Uint8List> _reviewBytes(Uint8List bytes) =>
      _trackExport(_exportPhoto(bytes));

  Future<Uint8List> _exportPhoto(Uint8List bytes) async {
    final beforeExport = InlineCameraCapture.beforeExportForTesting;
    if (beforeExport != null) await beforeExport();
    final frame = _frame;
    if (_selection == null && _rotationQuarterTurns == 0) {
      if (frame == null) return bytes;
      final original = _BoundedCaptureImage.originalSizes[bytes];
      if (!frame.mirror &&
          original != null &&
          original == _imageSize &&
          widget.imageQuality == null &&
          (widget.maxWidth == null || original.width <= widget.maxWidth!) &&
          (widget.maxHeight == null || original.height <= widget.maxHeight!)) {
        return bytes;
      }
    }
    final result = await _applyCaptureOptions(
      bytes,
      maxWidth: frame == null ? null : widget.maxWidth,
      maxHeight: frame == null ? null : widget.maxHeight,
      imageQuality: frame == null ? null : widget.imageQuality,
      targetAspectRatio: frame?.targetAspectRatio,
      previewAspectWidth: frame?.previewSize?.width.round(),
      previewAspectHeight: frame?.previewSize?.height.round(),
      mirrorHorizontally: frame?.mirror ?? false,
      sensorTurns: frame?.sensorTurns,
      selection: _selection,
      quickTurns: _rotationQuarterTurns,
      synchronousForTest: widget.testCameraSessions != null,
    );
    return result.$1;
  }

  void _applyCrop() {
    if (_capturedBytes == null || _finishing || _editingImage) return;
    setState(() {
      _cropTransitionSource = _capturedBytes;
      _rotationTransitionGeneration = 0;
      _cropTransitionRect = _cropRect ?? const Rect.fromLTRB(.1, .18, .9, .77);
      _cropTransitionImageSize = _imageSize;
      _cropMode = false;
      _reviewControlsHidden = true;
    });
  }

  void _finishCropTransition() {
    final size = _cropTransitionImageSize;
    final crop = _cropTransitionRect;
    if (!mounted || size == null || crop == null) return;
    final x = (size.width * crop.left).round().clamp(0, size.width.toInt() - 1);
    final y = (size.height * crop.top).round().clamp(
          0,
          size.height.toInt() - 1,
        );
    var rect = Rect.fromLTWH(
      x.toDouble(),
      y.toDouble(),
      (crop.width * size.width)
          .round()
          .clamp(1, size.width.toInt() - x)
          .toDouble(),
      (crop.height * size.height)
          .round()
          .clamp(1, size.height.toInt() - y)
          .toDouble(),
    );
    final result = rect.size;
    var bounds = size;
    for (var i = 0; i < _rotationQuarterTurns; i++) {
      rect = Rect.fromLTWH(
        rect.top,
        bounds.width - rect.right,
        rect.height,
        rect.width,
      );
      bounds = bounds.flipped;
    }
    setState(() {
      _selection = rect.shift(_selection?.topLeft ?? Offset.zero);
      _imageSize = result;
      _cropDraftImageSize = null;
      _cropRect = null;
      _quickActionsExpanded = true;
      _reviewControlsHidden = false;
      _cropTransitionSource = null;
      _cropTransitionRect = null;
      _cropTransitionImageSize = null;
    });
    unawaited(_sharpenReview());
  }

  bool _sharpening = false;
  int _lastPanelEdge = 0;

  // Coalesce repeated crop commits while the decoder is busy. Keep the current
  // provider mounted until its higher-resolution replacement has a frame.
  Future<void> _sharpenReview() async {
    if (_sharpening) return;
    _sharpening = true;
    try {
      while (mounted && !_finishing && _capturedBytes != null) {
        final bytes = _capturedBytes!;
        final original = _BoundedCaptureImage.originalSizes[bytes]!;
        final panel = _panelEdge(
          context,
          _cameraSurfaceKey.currentContext!.size!,
        );
        final edge = cameraDecodeEdge(panel, original, _imageSize!);
        if (edge <= _decodeEdge) break;
        await _decodeStill(bytes, edge, context);
        if (!mounted || _finishing || bytes != _capturedBytes) {
          unawaited(_BoundedCaptureImage(bytes, edge).evict());
          continue;
        }
        final previous = _BoundedCaptureImage(bytes, _decodeEdge);
        setState(() => _decodeEdge = edge);
        unawaited(previous.evict());
      }
    } catch (_) {
      // A failed refinement must not invalidate a usable capture.
    } finally {
      _sharpening = false;
    }
  }

  void _resizeCropCorner(
    Offset delta,
    Size photoBounds,
    Rect fallback,
    bool top,
    bool left,
  ) {
    final current = _cropRect ?? fallback;
    final dx = delta.dx / photoBounds.width;
    final dy = delta.dy / photoBounds.height;
    const minimum = .2;
    var l = current.left;
    var r = current.right;
    var t = current.top;
    var b = current.bottom;
    if (left) {
      l = (l + dx).clamp(0.0, r - minimum);
    } else {
      r = (r + dx).clamp(l + minimum, 1.0);
    }
    if (top) {
      t = (t + dy).clamp(0.0, b - minimum);
    } else {
      b = (b + dy).clamp(t + minimum, 1.0);
    }
    setState(() => _cropRect = Rect.fromLTRB(l, t, r, b));
  }

  Future<void> _openAdvancedEditor() async {
    final source = _capturedBytes;
    if (source == null || _finishing || _editingImage) return;
    setState(() {
      _editingImage = true;
      _reviewControlsHidden = true;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _finishing) return;
    final Uint8List bytes;
    final Uint8List? thumbnail;
    try {
      thumbnail = widget.onCapturedPreview != null &&
              (widget.testCameraSessions == null ||
                  widget.onCapturedPreviewUpdated != null)
          ? await _thumbnail()
          : null;
      if (!mounted || _finishing) return;
      bytes = await _reviewBytes(source);
    } catch (error) {
      if (mounted) {
        setState(() {
          _editingImage = false;
          _reviewControlsHidden = false;
          _error = error;
        });
      }
      return;
    }
    if (!mounted || _finishing) return;
    if (!widget.inOverlay && ModalRoute.of(context)?.isActive == false) return;
    final renderObject = _capturePreviewKey.currentContext?.findRenderObject();
    Rect? sourceRect;
    if (renderObject is RenderBox && renderObject.hasSize) {
      final fitted = applyBoxFit(
        BoxFit.contain,
        _imageSize ?? renderObject.size,
        renderObject.size,
      ).destination;
      sourceRect = Rect.fromCenter(
        center: renderObject.localToGlobal(
          renderObject.size.center(Offset.zero),
        ),
        width: fitted.width,
        height: fitted.height,
      );
    }
    final surfaceObject = _cameraSurfaceKey.currentContext?.findRenderObject();
    final surfaceRect = surfaceObject is RenderBox && surfaceObject.hasSize
        ? surfaceObject.localToGlobal(Offset.zero) & surfaceObject.size
        : null;
    setState(() {
      _reviewControlsHidden = true;
      _advancedEditorOpen = true;
      _editingImage = false;
      _rotationTransitionGeneration = 0;
    });
    var saveStarted = false;
    Future<void> onSaveStarted() async {
      saveStarted = true;
      if (mounted) {
        setState(() {
          _reviewControlsHidden = true;
          _advancedEditorOpen = false;
        });
      }
      await widget.onCapturedPreview?.call(thumbnail ?? bytes);
    }

    final output = await _trackExport(
      widget.onOpenAdvancedEditor == null
          ? _launchAdvancedEditor(
              context,
              bytes,
              fileName: _capturedFile?.name ?? 'camera.jpg',
              sourceRect: sourceRect,
              surfaceRect: surfaceRect,
              imageSize: _imageSize,
              onSaveStarted: onSaveStarted,
            )
          : widget.onOpenAdvancedEditor!(
              bytes,
              _capturedFile?.name ?? 'camera.jpg',
              sourceRect,
              _imageSize,
              onSaveStarted,
            ),
    );
    if (_finished) return;
    if (output == null && mounted && !saveStarted) {
      setState(() {
        _reviewControlsHidden = false;
        _advancedEditorOpen = false;
      });
    }
    if (output == null && mounted && saveStarted) {
      setState(() {
        _reviewControlsHidden = false;
        _advancedEditorOpen = false;
      });
      widget.onAdvancedEditorFailure?.call();
    }
    if (output != null && mounted) {
      try {
        if (saveStarted &&
            widget.inOverlay &&
            widget.onCapturedPreviewUpdated != null) {
          final preview = await _editedThumbnail(output);
          if (!mounted || _finished) return;
          await widget.onCapturedPreviewUpdated!(preview);
          if (mounted && !_finished) _finish(_memoryPhoto(output));
          return;
        }
        final imageSize = await _decodeStill(output, _decodeEdge, context);
        if (!mounted) return;
        final editedFile = widget.inOverlay
            ? _memoryPhoto(output)
            : widget.testCameraSessions != null
                ? XFile.fromData(output,
                    name: 'camera.jpg', mimeType: 'image/jpeg')
                : await _writeCameraPhotoToTemp(
                    output,
                    _capturedFile ??
                        XFile('camera.jpg', mimeType: 'image/jpeg'),
                  );
        _trackOwnedCaptureFile(editedFile);
        if (!mounted) {
          await _cleanupOwnedCaptureFiles();
          return;
        }
        if (saveStarted && thumbnail == null) {
          await widget.onCapturedPreviewUpdated?.call(output);
        }
        if (!mounted) {
          await _cleanupOwnedCaptureFiles();
          return;
        }
        setState(() {
          _capturedBytes = output;
          _capturedFile = editedFile;
          _selection = null;
          _frame = null;
          _rotationQuarterTurns = 0;
          _imageSize = imageSize;
          _cropRect = null;
          _cropMode = false;
        });
        if (saveStarted) {
          _finish(_capturedFile!);
        } else {
          await _confirmCapture();
        }
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _finishing = false;
          _reviewControlsHidden = false;
          _error = error;
        });
        widget.onAdvancedEditorFailure?.call();
      }
    }
  }

  void _retake() {
    if (_busy || _finishing) return;
    _evictStill();
    unawaited(_cleanupOwnedCaptureFiles());
    setState(() {
      _capturedBytes = null;
      _selection = null;
      _frame = null;
      _reviewControlsHidden = false;
      _capturedFile = null;
      _imageSize = null;
      _rotationQuarterTurns = 0;
      _cropDraftImageSize = null;
      _cropRect = null;
      _cropMode = false;
      _quickActionsExpanded = false;
      _editingImage = false;
      _error = null;
    });
    final controller = _controller;
    if (controller is _CameraControllerSession) {
      unawaited(controller.thaw());
    } else if (controller == null && !_inactive) {
      unawaited(_openCamera());
    }
  }

  Widget _photo(Uint8List bytes) => RotatedBox(
        quarterTurns: _rotationQuarterTurns,
        child: Flow(
          delegate: _PendingStillFit(
            bytes,
            _frame?.previewSize,
            _frame?.mirror ?? false,
            _frame?.sensorTurns ?? 0,
            _frame?.targetAspectRatio,
            _selection,
          ),
          children: [
            Image(
              image: _BoundedCaptureImage(bytes, _decodeEdge),
              gaplessPlayback: true,
            ),
          ],
        ),
      );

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
      final pickedFile = await (widget.systemPicker?.call() ??
          ImagePicker().pickImage(source: ImageSource.camera));
      final file = await _applyPickedFileOptions(
        pickedFile,
        maxWidth: widget.maxWidth,
        maxHeight: widget.maxHeight,
        imageQuality: widget.imageQuality,
        synchronousForTest: widget.testCameraSessions != null,
      );
      if (file != null) _trackOwnedCaptureFile(file);
      if (!mounted || _finishing || _finished) {
        await _cleanupOwnedCaptureFiles();
        return;
      }
      if (file == null) {
        _finish(null);
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted || _finishing || _finished) {
        await _cleanupOwnedCaptureFiles();
        return;
      }
      _decodeEdge = _panelEdge(
        context,
        _cameraSurfaceKey.currentContext!.size!,
      );
      final imageSize = await _decodeStill(bytes, _decodeEdge, context);
      if (!mounted || _finishing || _finished) {
        await _cleanupOwnedCaptureFiles();
        return;
      }
      setState(() {
        _capturedBytes = bytes;
        _selection = null;
        _frame = null;
        _capturedFile = file;
        _busy = false;
        _quickActionsExpanded = false;
        _cropMode = false;
        _cropRect = null;
        _rotationQuarterTurns = 0;
        _imageSize = imageSize;
      });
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
    unawaited(_cleanupOwnedCaptureFiles(preserve: file));
    final onComplete = widget.onComplete;
    if (onComplete != null) {
      onComplete(file);
    } else if (mounted) {
      Navigator.of(context).pop<XFile>(file);
    }
  }

  void _trackOwnedCaptureFile(XFile file) {
    if (camera_photo_file.isOwnedCameraPhoto(file.path) &&
        !_ownedCaptureFiles.any((entry) => entry.path == file.path)) {
      _ownedCaptureFiles.add(file);
    }
  }

  Future<void> _cleanupOwnedCaptureFiles({XFile? preserve}) async {
    final files = List<XFile>.from(_ownedCaptureFiles);
    _ownedCaptureFiles.clear();
    for (final file in files) {
      if (preserve?.path == file.path) continue;
      try {
        await camera_photo_file.deleteOwnedCameraPhoto(file.path);
      } catch (_) {
        // Temp-file cleanup must not block capture completion or disposal.
      }
    }
  }

  void _evictStill() {
    final bytes = _capturedBytes ?? _pendingStill?.bytes;
    if (bytes != null) {
      unawaited(
        _BoundedCaptureImage(
          bytes,
          _pendingStill?.decodeEdge ?? _decodeEdge,
        ).evict(),
      );
    }
  }

  @override
  void dispose() {
    _evictStill();
    WidgetsBinding.instance.removeObserver(this);
    _cameraGeneration++;
    unawaited(_cleanupOwnedCaptureFiles());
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
        key: _cameraSurfaceKey,
        color: Colors.black,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final edge = _panelEdge(context, constraints.biggest);
            if (_capturedBytes != null && edge > _lastPanelEdge) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) unawaited(_sharpenReview());
              });
            }
            _lastPanelEdge = edge;
            final compactCamera = constraints.maxWidth < 220;
            final compactReview = constraints.maxWidth < 330;
            final compactCrop = constraints.maxWidth < 220;
            final reviewInset = compactReview
                ? math.min(4.0, constraints.maxWidth * .02)
                : 16.0;
            final confirmDiameter = compactReview
                ? math.min(60.0, constraints.maxWidth * .28)
                : 70.0;
            final cropInset =
                compactCrop ? math.min(4.0, constraints.maxWidth * .02) : 12.0;
            final cropConfirmDiameter =
                compactCrop ? math.min(56.0, constraints.maxWidth * .3) : 70.0;
            // Keep a single row on very narrow screens; the compact hit targets
            // shrink below the usual size when the layout cannot fit otherwise.
            final cropActionSize = compactCrop
                ? (constraints.maxWidth - 2 * cropInset - cropConfirmDiameter) /
                    2
                : 52.0;
            // Preserve the one-row quick controls at physically impossible
            // widths, accepting reduced touch targets there.
            final reviewButtonWidth = compactReview
                ? ((constraints.maxWidth -
                            confirmDiameter -
                            2 * reviewInset -
                            2) /
                        4)
                    .clamp(16.0, 56.0)
                : 56.0;
            return Stack(
              fit: StackFit.expand,
              children: [
                if (_capturedBytes != null &&
                    !_advancedEditorOpen &&
                    _cropTransitionSource == null)
                  GestureDetector(
                    onTap: () {
                      if (_cropMode) return;
                      setState(
                        () => _quickActionsExpanded = !_quickActionsExpanded,
                      );
                    },
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(_rotationTransitionGeneration),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 230),
                      curve: Curves.easeInOutCubic,
                      tween: Tween<double>(
                        begin: _rotationTransitionGeneration == 0
                            ? 0
                            : (_rotationTransitionDirection > 0 ? -.25 : .25),
                        end: 0,
                      ),
                      onEnd: () {
                        if (mounted && _rotationTransitionGeneration != 0) {
                          setState(() => _rotationTransitionGeneration = 0);
                        }
                      },
                      builder: (context, turns, child) => LayoutBuilder(
                        builder: (context, constraints) {
                          final viewport = Size(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          final finalSize = applyBoxFit(
                            BoxFit.contain,
                            _imageSize ?? viewport,
                            viewport,
                          ).destination;
                          final sourceSize = applyBoxFit(
                            BoxFit.contain,
                            Size(
                              _imageSize?.height ?? viewport.height,
                              _imageSize?.width ?? viewport.width,
                            ),
                            viewport,
                          ).destination;
                          final t = 1 - (turns.abs() / .25).clamp(0.0, 1.0);
                          final childSize = Size.lerp(
                            Size(sourceSize.height, sourceSize.width),
                            finalSize,
                            t,
                          )!;
                          return Center(
                            child: Transform.rotate(
                              angle: turns * math.pi * 2,
                              child: SizedBox(
                                width: childSize.width,
                                height: childSize.height,
                                child: child,
                              ),
                            ),
                          );
                        },
                      ),
                      child: RepaintBoundary(
                        key: _capturePreviewKey,
                        child: _photo(_capturedBytes!),
                      ),
                    ),
                  ),
                if (_cropTransitionSource case final source?)
                  Positioned.fill(
                    child: _CropCommitTransition(
                      photo: _photo(source),
                      crop: _cropTransitionRect!,
                      imageSize: _cropTransitionImageSize!,
                      onComplete: _finishCropTransition,
                    ),
                  ),
                if (_capturedBytes != null)
                  Positioned.fill(
                    child: AnimatedOpacity(
                      opacity: _cropMode ? 1 : 0,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      curve: Curves.easeInOutCubic,
                      child: IgnorePointer(
                        ignoring: !_cropMode,
                        child: LayoutBuilder(
                          builder: (context, cropConstraints) {
                            final crop = _cropRect ??
                                const Rect.fromLTRB(.1, .18, .9, .77);
                            final photoSize = applyBoxFit(
                              BoxFit.contain,
                              _imageSize ??
                                  Size(
                                    cropConstraints.maxWidth,
                                    cropConstraints.maxHeight,
                                  ),
                              Size(
                                cropConstraints.maxWidth,
                                cropConstraints.maxHeight,
                              ),
                            ).destination;
                            final photoBounds = Rect.fromCenter(
                              center: Offset(
                                cropConstraints.maxWidth / 2,
                                cropConstraints.maxHeight / 2,
                              ),
                              width: photoSize.width,
                              height: photoSize.height,
                            );
                            final cropBounds = Rect.fromLTRB(
                              photoBounds.left + crop.left * photoBounds.width,
                              photoBounds.top + crop.top * photoBounds.height,
                              photoBounds.left + crop.right * photoBounds.width,
                              photoBounds.top +
                                  crop.bottom * photoBounds.height,
                            );
                            String handlePositionValue({
                              required bool top,
                              required bool left,
                              Offset movement = Offset.zero,
                            }) {
                              const minimum = .2;
                              final x = ((left ? crop.left : crop.right) +
                                      movement.dx / photoBounds.width)
                                  .clamp(
                                left ? 0.0 : crop.left + minimum,
                                left ? crop.right - minimum : 1.0,
                              );
                              final y = ((top ? crop.top : crop.bottom) +
                                      movement.dy / photoBounds.height)
                                  .clamp(
                                top ? 0.0 : crop.top + minimum,
                                top ? crop.bottom - minimum : 1.0,
                              );
                              return '${(x * 100).round()}%, ${(y * 100).round()}%';
                            }

                            return Stack(
                              children: [
                                Positioned.fill(
                                  child: CustomPaint(
                                    painter: _CropMaskPainter(cropBounds),
                                  ),
                                ),
                                AnimatedPositioned.fromRect(
                                  key: const ValueKey(
                                    'inline-camera-crop-selection',
                                  ),
                                  rect: cropBounds,
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                          ? Duration.zero
                                          : const Duration(milliseconds: 220),
                                  curve: Curves.easeInOutCubic,
                                  child: GestureDetector(
                                    onPanStart: (_) => _cropDragStart = Offset(
                                      crop.left,
                                      crop.top,
                                    ),
                                    onPanUpdate: (details) {
                                      final start = _cropDragStart;
                                      if (start == null) return;
                                      final current = _cropRect ?? crop;
                                      final dx =
                                          details.delta.dx / photoBounds.width;
                                      final dy =
                                          details.delta.dy / photoBounds.height;
                                      setState(() {
                                        final next = Rect.fromLTWH(
                                          (current.left + dx).clamp(
                                            0.0,
                                            1 - current.width,
                                          ),
                                          (current.top + dy).clamp(
                                            0.0,
                                            1 - current.height,
                                          ),
                                          current.width,
                                          current.height,
                                        );
                                        _cropRect = next;
                                      });
                                    },
                                    onPanEnd: (_) => _cropDragStart = null,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        DecoratedBox(
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color: Colors.white,
                                              width: 2,
                                            ),
                                          ),
                                          child: CustomPaint(
                                            painter: _CropGridPainter(),
                                          ),
                                        ),
                                        Positioned(
                                          left: 1,
                                          top: 1,
                                          child: _CropCornerHandle(
                                            top: true,
                                            left: true,
                                            positionValue: handlePositionValue(
                                              top: true,
                                              left: true,
                                            ),
                                            increasedValue: handlePositionValue(
                                              top: true,
                                              left: true,
                                              movement: const Offset(-4, -4),
                                            ),
                                            decreasedValue: handlePositionValue(
                                              top: true,
                                              left: true,
                                              movement: const Offset(4, 4),
                                            ),
                                            label: AppLocalizations.of(context)!
                                                .imageEditorCrop,
                                            onResize: (delta) =>
                                                _resizeCropCorner(
                                              delta,
                                              photoBounds.size,
                                              crop,
                                              true,
                                              true,
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          right: 1,
                                          top: 1,
                                          child: _CropCornerHandle(
                                            top: true,
                                            left: false,
                                            positionValue: handlePositionValue(
                                              top: true,
                                              left: false,
                                            ),
                                            increasedValue: handlePositionValue(
                                              top: true,
                                              left: false,
                                              movement: const Offset(4, -4),
                                            ),
                                            decreasedValue: handlePositionValue(
                                              top: true,
                                              left: false,
                                              movement: const Offset(-4, 4),
                                            ),
                                            label: AppLocalizations.of(context)!
                                                .imageEditorCrop,
                                            onResize: (delta) =>
                                                _resizeCropCorner(
                                              delta,
                                              photoBounds.size,
                                              crop,
                                              true,
                                              false,
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          left: 1,
                                          bottom: 1,
                                          child: _CropCornerHandle(
                                            top: false,
                                            left: true,
                                            positionValue: handlePositionValue(
                                              top: false,
                                              left: true,
                                            ),
                                            increasedValue: handlePositionValue(
                                              top: false,
                                              left: true,
                                              movement: const Offset(-4, 4),
                                            ),
                                            decreasedValue: handlePositionValue(
                                              top: false,
                                              left: true,
                                              movement: const Offset(4, -4),
                                            ),
                                            label: AppLocalizations.of(context)!
                                                .imageEditorCrop,
                                            onResize: (delta) =>
                                                _resizeCropCorner(
                                              delta,
                                              photoBounds.size,
                                              crop,
                                              false,
                                              true,
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          right: 1,
                                          bottom: 1,
                                          child: _CropCornerHandle(
                                            top: false,
                                            left: false,
                                            positionValue: handlePositionValue(
                                              top: false,
                                              left: false,
                                            ),
                                            increasedValue: handlePositionValue(
                                              top: false,
                                              left: false,
                                              movement: const Offset(4, 4),
                                            ),
                                            decreasedValue: handlePositionValue(
                                              top: false,
                                              left: false,
                                              movement: const Offset(-4, -4),
                                            ),
                                            label: AppLocalizations.of(context)!
                                                .imageEditorCrop,
                                            onResize: (delta) =>
                                                _resizeCropCorner(
                                              delta,
                                              photoBounds.size,
                                              crop,
                                              false,
                                              false,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: 12,
                                  top: 12,
                                  child: _reviewIcon(
                                    key: const ValueKey(
                                      'inline-camera-crop-rotate-left',
                                    ),
                                    icon: Icons.rotate_left,
                                    label: AppLocalizations.of(context)!
                                        .imageEditorRotateLeft,
                                    onPressed: () => _rotateQuick(-1),
                                  ),
                                ),
                                Positioned(
                                  right: 12,
                                  top: 12,
                                  child: _reviewIcon(
                                    key: const ValueKey(
                                      'inline-camera-crop-rotate-right',
                                    ),
                                    icon: Icons.rotate_right,
                                    label: AppLocalizations.of(context)!
                                        .imageEditorRotateRight,
                                    onPressed: () => _rotateQuick(1),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                if (_editingImage)
                  Positioned(
                    key: const ValueKey('camera-editor-preparing'),
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      semanticsLabel: strings.imageEditorDoneLoading,
                    ),
                  ),
                if (_capturedBytes != null && _error != null)
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 12,
                    child: Material(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          strings.imageEditorLoadFailed,
                          style: TextStyle(
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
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
                        final previewSize =
                            _previewSize(controller) ?? viewport;
                        final fittedCrop = _visibleFrame(
                          previewSize,
                          null,
                          viewport,
                        );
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
                              ],
                            )
                          : const SizedBox(
                              key: ValueKey('inline-camera-options-empty'),
                            ),
                    ),
                  ),
                if (_capturedBytes == null)
                  Positioned(
                    left: 16,
                    top: compactCamera ? 16 : null,
                    bottom: compactCamera ? null : 16,
                    child: _roundAction(
                      key: const ValueKey('inline-camera-back'),
                      icon: Icons.arrow_back,
                      label: strings.inlineCameraBack,
                      onPressed:
                          _busy || _finishing ? null : () => _finish(null),
                    ),
                  ),
                if (_capturedBytes == null)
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
                if (_capturedBytes != null)
                  Positioned(
                    left: _cropMode ? cropInset : reviewInset,
                    right: _cropMode ? cropInset : reviewInset,
                    bottom: 12,
                    child: AnimatedOpacity(
                      opacity: _reviewControlsHidden ? 0 : 1,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 150),
                      child: IgnorePointer(
                        ignoring: _reviewControlsHidden,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            AnimatedSwitcher(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 220),
                              switchInCurve: Curves.easeInOutCubic,
                              switchOutCurve: Curves.easeInOutCubic,
                              transitionBuilder: (child, animation) =>
                                  IgnorePointer(
                                ignoring:
                                    animation.status == AnimationStatus.reverse,
                                child: FadeTransition(
                                  opacity: animation,
                                  child: ScaleTransition(
                                    scale: Tween<double>(
                                      begin: .94,
                                      end: 1,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                              ),
                              child: _reviewLeftAction(
                                strings,
                                cropMode: _cropMode,
                                expanded: _quickActionsExpanded,
                                buttonWidth: reviewButtonWidth,
                                cropActionSize: cropActionSize,
                                compactCrop: compactCrop,
                              ),
                            ),
                            _reviewConfirm(
                              strings,
                              onPressed:
                                  _cropMode ? _applyCrop : _confirmCapture,
                              diameter: _cropMode
                                  ? cropConfirmDiameter
                                  : confirmDiameter,
                            ),
                            AnimatedSwitcher(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 220),
                              switchInCurve: Curves.easeInOutCubic,
                              switchOutCurve: Curves.easeInOutCubic,
                              transitionBuilder: (child, animation) =>
                                  IgnorePointer(
                                ignoring:
                                    animation.status == AnimationStatus.reverse,
                                child: FadeTransition(
                                  opacity: animation,
                                  child: ScaleTransition(
                                    scale: Tween<double>(
                                      begin: .94,
                                      end: 1,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                              ),
                              child: _reviewRightAction(
                                strings,
                                cropMode: _cropMode,
                                expanded: _quickActionsExpanded,
                                buttonWidth: reviewButtonWidth,
                                cropActionSize: cropActionSize,
                                compactCrop: compactCrop,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (_capturedBytes == null && !compactCamera)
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
                if (_pendingStill case final still?) still,
                if (_takingPicture && _pendingStill == null)
                  ColoredBox(
                    color: Colors.black38,
                    child: Center(
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        semanticsLabel: strings.imageEditorDoneLoading,
                      ),
                    ),
                  )
                else if (!_takingPicture &&
                    _busy &&
                    controller?.isInitialized == true)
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
    final media = MediaQuery.of(context);
    final panel = _cameraPanel(media);
    return Padding(
      padding: EdgeInsets.only(
        bottom: math.max(0.0, media.size.height - panel.bottom),
      ),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: panel.width,
            maxHeight: panel.height,
          ),
          child: AspectRatio(
            aspectRatio:
                media.orientation == Orientation.portrait ? .75 : 4 / 3,
            child: cameraBody,
          ),
        ),
      ),
    );
  }

  Widget _reviewLeftAction(
    AppLocalizations strings, {
    required bool cropMode,
    required bool expanded,
    required double buttonWidth,
    required double cropActionSize,
    required bool compactCrop,
  }) {
    if (cropMode) {
      return _reviewIcon(
        key: const ValueKey('inline-camera-crop-cancel'),
        icon: Icons.close,
        label: strings.actionCancel,
        onPressed: _toggleCrop,
        minimumSize: compactCrop ? Size(cropActionSize, cropActionSize) : null,
      );
    }
    if (expanded) {
      return _reviewCapsule([
        (Icons.crop, strings.imageEditorCrop, _toggleCrop),
        (
          Icons.rotate_left,
          strings.imageEditorRotateLeft,
          () => _rotateQuick(-1),
        ),
      ], buttonWidth: buttonWidth);
    }
    return _reviewIcon(
      key: const ValueKey('inline-camera-retake'),
      icon: Icons.refresh,
      label: strings.actionRetry,
      onPressed: _retake,
    );
  }

  Widget _reviewRightAction(
    AppLocalizations strings, {
    required bool cropMode,
    required bool expanded,
    required double buttonWidth,
    required double cropActionSize,
    required bool compactCrop,
  }) {
    if (cropMode) {
      return _reviewIcon(
        key: const ValueKey('inline-camera-crop-reset'),
        icon: Icons.restart_alt,
        label: strings.actionRetry,
        minimumSize: compactCrop ? Size(cropActionSize, cropActionSize) : null,
        onPressed: () {
          _restoreCropDraft(exitCrop: false);
          setState(() => _cropRect = const Rect.fromLTRB(.1, .18, .9, .77));
        },
      );
    }
    if (expanded) {
      return _reviewCapsule([
        (
          Icons.rotate_right,
          strings.imageEditorRotateRight,
          () => _rotateQuick(1),
        ),
        (Icons.auto_awesome, strings.actionEdit, _openAdvancedEditor),
      ], buttonWidth: buttonWidth);
    }
    return _reviewIcon(
      key: const ValueKey('inline-camera-quick-edit'),
      icon: Icons.edit_outlined,
      label: strings.actionEdit,
      onPressed: () => setState(() => _quickActionsExpanded = true),
    );
  }

  Widget _reviewConfirm(
    AppLocalizations strings, {
    VoidCallback? onPressed,
    double diameter = 70,
  }) =>
      Semantics(
        button: true,
        label: strings.actionSave,
        child: Container(
          width: diameter,
          height: diameter,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
          ),
          child: IconButton.filled(
            key: const ValueKey('inline-camera-confirm'),
            onPressed: _finishing || _editingImage
                ? null
                : (onPressed ?? _confirmCapture),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF25334A),
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
            ),
            icon: const Icon(Icons.check, size: 32),
          ),
        ),
      );

  Widget _reviewIcon({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    Size? minimumSize,
  }) =>
      IconButton.filledTonal(
        key: key,
        tooltip: label,
        onPressed: _finishing || _editingImage ? null : onPressed,
        style: IconButton.styleFrom(
          backgroundColor: const Color(0xD922242B),
          foregroundColor: Colors.white,
          minimumSize: minimumSize ?? const Size(52, 52),
        ),
        icon: Icon(icon),
      );

  Widget _reviewCapsule(
    List<(IconData, String, VoidCallback)> actions, {
    required double buttonWidth,
  }) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xD922242B),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) Container(width: 1, height: 24, color: Colors.white24),
              IconButton(
                key: actions[i].$1 == Icons.crop
                    ? const ValueKey('inline-camera-quick-crop')
                    : null,
                tooltip: actions[i].$2,
                onPressed: _finishing || _editingImage ? null : actions[i].$3,
                constraints: BoxConstraints.tightFor(
                  width: buttonWidth,
                  height: 52,
                ),
                color: Colors.white,
                icon: Icon(actions[i].$1),
              ),
            ],
          ],
        ),
      );

  Widget _roundAction({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) =>
      Padding(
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

Future<Uint8List?> _launchAdvancedEditor(
  BuildContext context,
  Uint8List bytes, {
  required String fileName,
  required Future<void> Function() onSaveStarted,
  Rect? sourceRect,
  Rect? surfaceRect,
  Size? imageSize,
}) async {
  Future<void>? transition;
  final result = await openImageEditor(
    context,
    action: ImageEditAction.edit,
    imageBytes: bytes,
    fileName: fileName,
    showSaveDialog: false,
    cameraSourceRect: sourceRect,
    cameraSurfaceRect: surfaceRect,
    cameraImageSize: imageSize,
    cameraTransitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 420),
    useRootNavigator: true,
    onExportStarted: () => transition = onSaveStarted(),
  );
  await transition;
  return result?.editedBytes;
}

class _CropMaskPainter extends CustomPainter {
  const _CropMaskPainter(this.crop);
  final Rect crop;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black45);
    canvas.drawRect(crop, Paint()..blendMode = BlendMode.clear);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CropMaskPainter oldDelegate) =>
      oldDelegate.crop != crop;
}

class _CropGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .55)
      ..strokeWidth = 1;
    for (var i = 1; i <= 2; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CropGridPainter oldDelegate) => false;
}

class _CropCommitTransition extends StatefulWidget {
  const _CropCommitTransition({
    required this.photo,
    required this.crop,
    required this.imageSize,
    required this.onComplete,
  });

  final Widget photo;
  final Rect crop;
  final Size imageSize;
  final VoidCallback onComplete;

  @override
  State<_CropCommitTransition> createState() => _CropCommitTransitionState();
}

class _CropCommitTransitionState extends State<_CropCommitTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) widget.onComplete();
      });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (MediaQuery.disableAnimationsOf(context)) {
          _controller.value = 1;
        } else {
          _controller.forward();
        }
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final viewport = Size(constraints.maxWidth, constraints.maxHeight);
          final photoSize = applyBoxFit(
            BoxFit.contain,
            widget.imageSize,
            viewport,
          ).destination;
          final photo = Rect.fromCenter(
            center: viewport.center(Offset.zero),
            width: photoSize.width,
            height: photoSize.height,
          );
          final selected = Rect.fromLTRB(
            photo.left + widget.crop.left * photo.width,
            photo.top + widget.crop.top * photo.height,
            photo.left + widget.crop.right * photo.width,
            photo.top + widget.crop.bottom * photo.height,
          );
          final aspect = selected.width / selected.height;
          final destinationSize = applyBoxFit(
            BoxFit.contain,
            Size(viewport.width, viewport.width / aspect),
            viewport,
          ).destination;
          final destination = Rect.fromCenter(
            center: viewport.center(Offset.zero),
            width: destinationSize.width,
            height: destinationSize.height,
          );
          final finalScale = destination.width / selected.width;
          final finalImageRect = Rect.fromLTWH(
            destination.left - (selected.left - photo.left) * finalScale,
            destination.top - (selected.top - photo.top) * finalScale,
            photo.width * finalScale,
            photo.height * finalScale,
          );
          return AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = Curves.easeInOutCubic.transform(_controller.value);
              final frame = Rect.lerp(photo, destination, t)!;
              final imageRect = Rect.lerp(photo, finalImageRect, t)!;
              return ClipRect(
                child: Stack(
                  children: [
                    Positioned.fromRect(
                      key: const ValueKey('inline-camera-crop-commit-frame'),
                      rect: frame,
                      child: ClipRect(
                        child: Stack(
                          children: [
                            Positioned.fromRect(
                              rect: imageRect.shift(-frame.topLeft),
                              child: widget.photo,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
}

class _CropCornerHandle extends StatelessWidget {
  const _CropCornerHandle({
    required this.top,
    required this.left,
    required this.label,
    required this.positionValue,
    required this.increasedValue,
    required this.decreasedValue,
    required this.onResize,
  });
  final bool top;
  final bool left;
  final String label;
  final String positionValue;
  final String increasedValue;
  final String decreasedValue;
  final ValueChanged<Offset> onResize;

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        value: positionValue,
        increasedValue: increasedValue,
        decreasedValue: decreasedValue,
        button: true,
        onIncrease: () => onResize(Offset(left ? -4 : 4, top ? -4 : 4)),
        onDecrease: () => onResize(Offset(left ? 4 : -4, top ? 4 : -4)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (details) => onResize(details.delta),
          child: SizedBox(
            width: 32,
            height: 32,
            child: CustomPaint(
              painter: _CropCornerPainter(top: top, left: left),
            ),
          ),
        ),
      );
}

class _CropCornerPainter extends CustomPainter {
  const _CropCornerPainter({required this.top, required this.left});
  final bool top;
  final bool left;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.square;
    final x = left ? 1.5 : size.width - 1.5;
    final y = top ? 1.5 : size.height - 1.5;
    final dx = left ? 9.0 : -9.0;
    final dy = top ? 9.0 : -9.0;
    canvas.drawLine(Offset(x, y), Offset(x + dx, y), paint);
    canvas.drawLine(Offset(x, y), Offset(x, y + dy), paint);
  }

  @override
  bool shouldRepaint(_CropCornerPainter oldDelegate) =>
      oldDelegate.top != top || oldDelegate.left != left;
}

@visibleForTesting
Offset mapInlineCameraFocusPoint(
  Offset local,
  Size viewport,
  Rect sourceCrop,
  Size sourceSize, {
  bool mirrorHorizontal = false,
}) =>
    Offset(
      (mirrorHorizontal
              ? 1 -
                  (sourceCrop.left +
                          local.dx / viewport.width * sourceCrop.width) /
                      sourceSize.width
              : (sourceCrop.left +
                      local.dx / viewport.width * sourceCrop.width) /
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
  bool synchronousForTest = false,
}) async {
  if (file == null ||
      (maxWidth == null && maxHeight == null && imageQuality == null)) {
    return file;
  }
  final bytes = await file.readAsBytes();
  final (processedBytes, _, _) = await _applyCaptureOptions(
    bytes,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    imageQuality: imageQuality,
    synchronousForTest: synchronousForTest,
  );
  return _saveProcessedPhoto(
    processedBytes,
    file,
    synchronousForTest: synchronousForTest,
  );
}

Future<Uint8List> _editedThumbnail(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (w, h) {
      final scale = math.min(1.0, 192 / math.max(w, h));
      return ui.TargetImageSize(
        width: math.max(1, (w * scale).round()),
        height: math.max(1, (h * scale).round()),
      );
    },
  );
  try {
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const FormatException('Empty editor preview');
      return data.buffer.asUint8List();
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

XFile _memoryPhoto(Uint8List bytes) {
  final png = image.findFormatForData(bytes) == image.ImageFormat.png;
  return XFile.fromData(
    bytes,
    mimeType: png ? 'image/png' : 'image/jpeg',
    name: png ? 'camera.png' : 'camera.jpg',
  );
}

Future<XFile> _saveProcessedPhoto(
  Uint8List processedBytes,
  XFile file, {
  required bool synchronousForTest,
}) async {
  final mimeType =
      image.findFormatForData(processedBytes) == image.ImageFormat.png
          ? 'image/png'
          : 'image/jpeg';
  return synchronousForTest
      ? _testPhotoFile(processedBytes, file, mimeType: mimeType)
      : _writeCameraPhotoToTemp(
          processedBytes,
          XFile(file.path, name: file.name, mimeType: mimeType),
        );
}

Future<XFile> _writeCameraPhotoToTemp(Uint8List bytes, XFile source) async {
  return camera_photo_file.writeCameraPhotoToTemp(bytes, source);
}

XFile _testPhotoFile(Uint8List bytes, XFile source, {String? mimeType}) {
  return camera_photo_file.testPhotoFile(bytes, source, mimeType: mimeType);
}

Future<(Uint8List, Size, Size)> _applyCaptureOptions(
  Uint8List bytes, {
  double? maxWidth,
  double? maxHeight,
  int? imageQuality,
  double? targetAspectRatio,
  int? previewAspectWidth,
  int? previewAspectHeight,
  bool mirrorHorizontally = false,
  int? sensorTurns,
  Rect? selection,
  int quickTurns = 0,
  bool synchronousForTest = false,
}) async {
  (Uint8List, Size, Size) process() => _applyCaptureOptionsSync(
        bytes,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        imageQuality: imageQuality,
        targetAspectRatio: targetAspectRatio,
        previewAspectWidth: previewAspectWidth,
        previewAspectHeight: previewAspectHeight,
        mirrorHorizontally: mirrorHorizontally,
        sensorTurns: sensorTurns,
        selection: selection,
        quickTurns: quickTurns,
      );
  if (synchronousForTest || kIsWeb) return process();
  return Isolate.run(process);
}

(Uint8List, Size, Size) _applyCaptureOptionsSync(
  Uint8List bytes, {
  double? maxWidth,
  double? maxHeight,
  int? imageQuality,
  double? targetAspectRatio,
  int? previewAspectWidth,
  int? previewAspectHeight,
  bool mirrorHorizontally = false,
  int? sensorTurns,
  Rect? selection,
  int quickTurns = 0,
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
  // JPEG decoding already bakes EXIF. Only correct a remaining axis mismatch.
  final orientation = decoded.exif.imageIfd.orientation;
  final upright = orientation == null || orientation == 1
      ? decoded
      : image.bakeOrientation(decoded);
  final sourceSize = Size(decoded.width.toDouble(), decoded.height.toDouble());
  final preview = previewAspectWidth == null || previewAspectHeight == null
      ? null
      : Size(previewAspectWidth.toDouble(), previewAspectHeight.toDouble());
  final turns = _stillTurns(
    Size(upright.width.toDouble(), upright.height.toDouble()),
    preview,
    sensorTurns ?? (mirrorHorizontally ? 3 : 1),
  );
  final oriented =
      turns == 0 ? upright : image.copyRotate(upright, angle: turns * 90);
  final cropped = targetAspectRatio == null
      ? oriented
      : _cropCameraFrame(oriented, preview, targetAspectRatio);
  final mirrored = mirrorHorizontally ? image.flipHorizontal(cropped) : cropped;
  final selected = selection == null
      ? mirrored
      : image.copyCrop(
          mirrored,
          x: selection.left.toInt(),
          y: selection.top.toInt(),
          width: selection.width.toInt(),
          height: selection.height.toInt(),
        );
  final framed = quickTurns == 0
      ? selected
      : image.copyRotate(selected, angle: quickTurns * 90);
  final int width;
  final int height;
  if (targetAspectRatio != null && selection == null && quickTurns == 0) {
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
  final size = Size(width.toDouble(), height.toDouble());
  final resized = width != framed.width || height != framed.height;
  if (!mirrorHorizontally &&
      identical(framed, decoded) &&
      !resized &&
      imageQuality == null) {
    return (bytes, sourceSize, size);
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
    return (
      image.encodeJpg(output, quality: imageQuality ?? 100),
      sourceSize,
      size,
    );
  }
  return (image.encodePng(output, level: 6), sourceSize, size);
}

@visibleForTesting
Uint8List applyInlineCameraFrame(
  Uint8List bytes, {
  required double targetAspectRatio,
  int? previewAspectWidth,
  int? previewAspectHeight,
  bool mirrorHorizontally = false,
  int? sensorTurns,
  double? maxWidth,
  double? maxHeight,
}) =>
    _applyCaptureOptionsSync(
      bytes,
      targetAspectRatio: targetAspectRatio,
      previewAspectWidth: previewAspectWidth,
      previewAspectHeight: previewAspectHeight,
      mirrorHorizontally: mirrorHorizontally,
      sensorTurns: sensorTurns,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
    ).$1;

// CameraX and AVFoundation apply zoom before delivering both streams.
// Without sensor crop metadata, map the actual preview's centered field into
// the upright still, then apply the same cover fit used by the viewfinder.
// Keep fractional bounds until the single pixel crop.
Size _visibleFrame(Size source, Size? preview, Size viewport) {
  final field = preview == null
      ? source
      : applyBoxFit(BoxFit.cover, source, preview).source;
  return applyBoxFit(BoxFit.cover, field, viewport).source;
}

Rect _frameRect(Size size, Size? preview, double aspect) {
  if (!aspect.isFinite || aspect <= 0 || (preview?.isEmpty ?? false)) {
    throw ArgumentError('Invalid camera frame dimensions.');
  }
  final ratio = aspect < 1 ? const Size(3, 4) : const Size(4, 3);
  final visible = _visibleFrame(size, preview, ratio);
  final units =
      (math.min(visible.width / ratio.width, visible.height / ratio.height) +
              1e-9)
          .floor();
  final width = units * ratio.width;
  final height = units * ratio.height;
  return Rect.fromLTWH(
    ((size.width - width) / 2).floorToDouble(),
    ((size.height - height) / 2).floorToDouble(),
    width,
    height,
  );
}

image.Image _cropCameraFrame(image.Image source, Size? preview, double aspect) {
  final size = Size(source.width.toDouble(), source.height.toDouble());
  final crop = _frameRect(size, preview, aspect);
  if (crop.isEmpty) {
    throw const FormatException('Captured photo is too small to crop.');
  }
  if (crop.size == size) return source;
  return image.copyCrop(
    source,
    x: crop.left.toInt(),
    y: crop.top.toInt(),
    width: crop.width.toInt(),
    height: crop.height.toInt(),
  );
}

@visibleForTesting
int cameraDecodeEdge(int panel, Size original, Size visible) =>
    (panel * original.longestSide / visible.longestSide).ceil().clamp(
          1,
          math.min(2048, original.longestSide.toInt()),
        );

// Allow either sensor orientation. One decoded RGBA image costs at most 16 MiB.
int _panelEdge(BuildContext context, Size size) =>
    (size.longestSide * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(
          1,
          2048,
        );

Future<Size> _decodeStill(
  Uint8List bytes,
  int edge,
  BuildContext context,
) async {
  Object? failure;
  await precacheImage(
    _BoundedCaptureImage(bytes, edge),
    context,
    onError: (error, _) => failure = error,
  );
  if (failure != null) throw failure!;
  return _BoundedCaptureImage.originalSizes[bytes]!;
}

// Remember the EXIF-oriented size from the decoder before ResizeImage rounds
// its bounded dimensions. Weak keys preserve cache hits without retaining shots.
class _BoundedCaptureImage extends ResizeImage {
  _BoundedCaptureImage(this.bytes, int edge)
      : super(
          MemoryImage(bytes),
          width: edge,
          height: edge,
          policy: ResizeImagePolicy.fit,
        );

  final Uint8List bytes;
  static final originalSizes = Expando<Size>();

  @override
  ImageStreamCompleter loadImage(
    ResizeImageKey key,
    ImageDecoderCallback decode,
  ) =>
      super.loadImage(key, (
        ui.ImmutableBuffer buffer, {
        ui.TargetImageSizeCallback? getTargetSize,
      }) {
        return decode(
          buffer,
          getTargetSize: (width, height) {
            originalSizes[bytes] = Size(width.toDouble(), height.toDouble());
            return getTargetSize!(width, height);
          },
        );
      });
}

@visibleForTesting
class InlineCameraPendingStill extends StatelessWidget {
  const InlineCameraPendingStill({
    super.key,
    required this.bytes,
    required this.previewSize,
    required this.targetAspectRatio,
    required this.mirror,
    required this.sensorTurns,
    this.decodeEdge,
  });

  final Uint8List bytes;
  final Size? previewSize;
  final double targetAspectRatio;
  final bool mirror;
  final int sensorTurns;

  final int? decodeEdge;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => Center(
          child: AspectRatio(
            aspectRatio: targetAspectRatio,
            child: Flow(
              delegate: _PendingStillFit(
                bytes,
                previewSize,
                mirror,
                sensorTurns,
                targetAspectRatio,
                null,
              ),
              children: [
                Image(
                  image: _BoundedCaptureImage(
                    bytes,
                    decodeEdge ?? _panelEdge(context, constraints.biggest),
                  ),
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      );
}

Size? _previewSize(InlineCameraSession controller) {
  final size = controller.previewSize;
  return controller.isPreviewPortrait ? size?.flipped : size;
}

// Flutter decodes the pending image with EXIF applied. Use its natural size
// to match the still processor without another full decode on the UI thread.
class _PendingStillFit extends FlowDelegate {
  _PendingStillFit(
    this.bytes,
    this.previewSize,
    this.mirror,
    this.sensorTurns,
    this.aspect,
    this.selection,
  );
  final double? aspect;
  final Rect? selection;

  final Uint8List bytes;

  final Size? previewSize;
  final bool mirror;
  final int sensorTurns;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints();

  @override
  void paintChildren(FlowPaintingContext context) {
    final source = context.getChildSize(0)!;
    if (source.isEmpty || context.size.isEmpty) return;
    final original = _BoundedCaptureImage.originalSizes[bytes] ?? source;
    final turns = _stillTurns(original, previewSize, sensorTurns);
    final oriented = turns.isOdd ? original.flipped : original;
    final frame = aspect == null
        ? Offset.zero & oriented
        : _frameRect(oriented, previewSize, aspect!);
    final region = selection ?? (Offset.zero & frame.size);
    final crop = region.shift(
      Offset(
        frame.left + (mirror ? frame.width - region.right - region.left : 0),
        frame.top,
      ),
    );
    if (crop.isEmpty) return;
    final scale = context.size.width / crop.width;
    final offset = oriented.center(Offset.zero) - crop.center;
    context.paintChild(
      0,
      transform: Matrix4.identity()
        ..translateByDouble(
          context.size.width / 2,
          context.size.height / 2,
          0,
          1,
        )
        ..scaleByDouble(mirror ? -scale : scale, scale, 1, 1)
        ..translateByDouble(offset.dx, offset.dy, 0, 1)
        ..rotateZ(turns * math.pi / 2)
        ..scaleByDouble(
          original.width / source.width,
          original.height / source.height,
          1,
          1,
        )
        ..translateByDouble(-source.width / 2, -source.height / 2, 0, 1),
    );
  }

  @override
  bool shouldRepaint(_PendingStillFit oldDelegate) =>
      aspect != oldDelegate.aspect ||
      selection != oldDelegate.selection ||
      bytes != oldDelegate.bytes ||
      previewSize != oldDelegate.previewSize ||
      mirror != oldDelegate.mirror ||
      sensorTurns != oldDelegate.sensorTurns;
}

int _stillTurns(Size source, Size? preview, int sensorTurns) {
  if (preview == null ||
      source.width == source.height ||
      preview.width == preview.height ||
      (source.width > source.height) == (preview.width > preview.height)) {
    return 0;
  }
  return sensorTurns;
}

@visibleForTesting
int inlineCameraSensorTurns(
  CameraDescription camera,
  DeviceOrientation orientation,
) {
  final sensor = camera.sensorOrientation ~/ 90;
  final front = camera.lensDirection == CameraLensDirection.front;
  // For landscape-native sensors portrait-up corresponds to a 90 degree
  // display rotation. CameraX subtracts it for rear lenses and adds it for front.
  final portraitTurns = sensor.isOdd ? sensor : (sensor + (front ? 1 : 3)) % 4;
  // Landscape-left is display rotation 0 on landscape-native devices and
  // 90 on portrait-native devices. Correct portrait-up pixels before mirroring.
  final clockwiseLeft = sensor.isEven ? !front : front;
  return switch (orientation) {
    DeviceOrientation.portraitUp => portraitTurns,
    DeviceOrientation.portraitDown => (portraitTurns + 2) % 4,
    DeviceOrientation.landscapeLeft => clockwiseLeft ? 1 : 3,
    DeviceOrientation.landscapeRight => clockwiseLeft ? 3 : 1,
  };
}

class _CameraControllerSession implements InlineCameraSession {
  _CameraControllerSession(this._description);

  final CameraDescription _description;
  CameraController? _controller;
  ResolutionPreset _activePreset = ResolutionPreset.high;

  String get activePreviewPreset => _activePreset.name;

  CameraController _createController(ResolutionPreset preset) {
    _activePreset = preset;
    return CameraController(
      _description,
      preset,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
  }

  CameraController get _activeController =>
      _controller ??= _createController(ResolutionPreset.high);

  @override
  bool get isBackCamera =>
      _description.lensDirection == CameraLensDirection.back;

  @override
  bool get isInitialized => _controller?.value.isInitialized == true;

  DeviceOrientation get _previewOrientation {
    final value = _controller?.value;
    return value?.previewPauseOrientation ??
        value?.lockedCaptureOrientation ??
        value?.deviceOrientation ??
        DeviceOrientation.portraitUp;
  }

  @override
  bool get isPreviewPortrait {
    final orientation = _previewOrientation;
    return orientation == DeviceOrientation.portraitUp ||
        orientation == DeviceOrientation.portraitDown;
  }

  // Both CameraX and AVFoundation mirror their front preview textures.
  @override
  bool get frontPreviewAlreadyMirrored =>
      _description.lensDirection == CameraLensDirection.front &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  int get sensorTurns =>
      inlineCameraSensorTurns(_description, _previewOrientation);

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
    await initializeCameraWithHighFallback<CameraController>(
      create: _createController,
      initialize: (controller) => controller.initialize(),
      dispose: (controller) => controller.dispose(),
      onController: (controller) => _controller = controller,
      onFallback: (error) => _cameraMetric(
        'preview_preset_fallback',
        lens: isBackCamera ? 'back' : 'front',
        format: 'jpeg',
        reason: error.runtimeType.toString(),
      ),
    );
  }

  Future<void> _previewChange = Future.value();

  Future<void> freeze() =>
      _previewChange = _activeController.pausePreview().catchError((_) {});

  Future<void> thaw() async {
    await _previewChange;
    try {
      await _controller?.resumePreview();
    } catch (_) {
      // Some platforms do not implement preview suspension.
    }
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

void _cameraMetric(
  String event, {
  String? lens,
  String? format,
  String? reason,
  String? preset,
  String? bound,
  Size? preview,
  Size? dimensions,
  int? elapsedMs,
  int? byteCount,
}) {
  if (!kDebugMode) return;
  final fields = <String, Object?>{
    if (lens != null) 'lens': lens,
    if (format != null) 'format': format,
    if (reason != null) 'reason_type': reason,
    if (preset != null) 'preset': preset,
    if (bound != null) 'bound': bound,
    if (preview != null)
      'preview': '${preview.width.round()}x${preview.height.round()}',
    if (dimensions != null)
      'dimensions': '${dimensions.width.round()}x${dimensions.height.round()}',
    if (elapsedMs != null) 'elapsed_ms': elapsedMs,
    if (byteCount != null) 'bytes': byteCount,
  };
  debugPrint('[CameraMetrics] $event $fields');
}
