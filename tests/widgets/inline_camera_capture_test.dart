import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/inline_camera_capture.dart';

final Uint8List _pngBytes = Uint8List.fromList(
  image.encodePng(image.Image(width: 1, height: 1)),
);
final Uint8List _largePngBytes = Uint8List.fromList(
  image.encodePng(image.Image(width: 8, height: 4)),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'anchors to the composer and animates a captured photo into its attachment slot',
    (tester) async {
      final originKey = GlobalKey();
      final destinationKey = GlobalKey();
      final previewVisible = ValueNotifier(false);
      final session = _FakeCameraSession();
      Future<XFile?>? capture;

      await tester.pumpWidget(
        _cameraHarness(
          originKey: originKey,
          destinationKey: destinationKey,
          previewVisible: previewVisible,
          onOpen: (context) {
            capture = pickPhotoWithStroomCamera(
              context,
              systemPicker: () async => null,
              originKey: originKey,
              captureDestinationKey: destinationKey,
              onCapturedPreview: (_) async {
                previewVisible.value = true;
              },
              testCameraSessions: () async => [session],
              testPlatform: TargetPlatform.android,
            );
          },
        ),
      );

      final originRect = tester.getRect(find.byKey(originKey));
      await tester.tap(find.byKey(const ValueKey('open-camera')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      final surface = find.byKey(
        const ValueKey('inline-camera-overlay-surface'),
      );
      expect(surface, findsOneWidget);

      final openingRect = tester.getRect(surface);
      expect((openingRect.center - originRect.center).distance, lessThan(1));
      await tester.pump(const Duration(milliseconds: 175));
      final openingMidpoint = tester.getRect(surface);
      await tester.pump(const Duration(milliseconds: 200));
      final cameraRect = tester.getRect(surface);
      expect(openingMidpoint, isNot(originRect));
      expect(openingMidpoint, isNot(cameraRect));

      await tester.tap(find.byKey(const ValueKey('inline-camera-shutter')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(previewVisible.value, isTrue);
      await tester.pump(const Duration(milliseconds: 175));
      final captureMidpoint = tester.getRect(surface);
      final destinationRect = tester.getRect(find.byKey(destinationKey));
      expect(captureMidpoint, isNot(cameraRect));
      expect(captureMidpoint, isNot(destinationRect));

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(await capture, isNotNull);
      expect(
        find.byKey(const ValueKey('inline-camera-overlay-surface')),
        findsNothing,
      );
      previewVisible.dispose();
    },
  );

  testWidgets('back cancels the camera overlay and returns no image', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    final session = _FakeCameraSession();
    Future<XFile?>? capture;

    await tester.pumpWidget(
      _cameraHarness(
        originKey: originKey,
        destinationKey: destinationKey,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => null,
            originKey: originKey,
            captureDestinationKey: destinationKey,
            testCameraSessions: () async => [session],
            testPlatform: TargetPlatform.android,
          );
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-camera')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(session.initialized, isTrue);
    final originRect = tester.getRect(find.byKey(originKey));
    final cameraRect = tester.getRect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
    );
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('inline-camera-back')))
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
    await tester.pump();
    final closingSurface = find.byKey(
      const ValueKey('inline-camera-overlay-surface'),
    );
    expect(closingSurface, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 175));
    final closingMidpoint = tester.getRect(closingSurface);
    expect(closingMidpoint, isNot(originRect));
    expect(closingMidpoint, isNot(cameraRect));
    await tester.pump(const Duration(milliseconds: 200));
    expect(await capture, isNull);
    expect(closingSurface, findsNothing);
    expect(find.text('Draft remains here'), findsOneWidget);
  });

  testWidgets('system back reverses the camera from its current frame', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    Future<XFile?>? capture;

    await tester.pumpWidget(
      _cameraHarness(
        originKey: originKey,
        destinationKey: destinationKey,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => null,
            originKey: originKey,
            captureDestinationKey: destinationKey,
            testCameraSessions: () async => [_FakeCameraSession()],
            testPlatform: TargetPlatform.android,
          );
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-camera')));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 175));
    final openingMidpoint = tester.getRect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
    );

    await tester.binding.handlePopRoute();
    await tester.pump();
    final reverseMidpoint = tester.getRect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
    );
    await tester.pump(const Duration(milliseconds: 175));
    final laterReverseFrame = tester.getRect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
    );
    expect(laterReverseFrame, isNot(openingMidpoint));
    expect(laterReverseFrame, isNot(reverseMidpoint));

    await tester.pump(const Duration(milliseconds: 200));
    expect(await capture, isNull);
    expect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
      findsNothing,
    );
  });

  testWidgets('reduced motion removes a cancelled camera overlay immediately', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    Future<XFile?>? capture;

    await tester.pumpWidget(
      _cameraHarness(
        originKey: originKey,
        destinationKey: destinationKey,
        disableAnimations: true,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => null,
            originKey: originKey,
            captureDestinationKey: destinationKey,
            testCameraSessions: () async => [_FakeCameraSession()],
            testPlatform: TargetPlatform.android,
          );
        },
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open-camera')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
    await tester.pump();
    expect(await capture, isNull);
    expect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
      findsNothing,
    );
  });

  testWidgets('camera overlay blocks controls behind its transparent area', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    final session = _FakeCameraSession();
    Future<XFile?>? capture;
    var backgroundActionCalls = 0;
    var sessionFactoryCalls = 0;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _cameraHarness(
        originKey: originKey,
        destinationKey: destinationKey,
        onBackgroundTap: () => backgroundActionCalls++,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => null,
            originKey: originKey,
            captureDestinationKey: destinationKey,
            testCameraSessions: () async {
              sessionFactoryCalls++;
              return [session];
            },
          );
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-camera')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(
      find.byKey(const ValueKey('underlying-action')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(backgroundActionCalls, 0);
    expect(sessionFactoryCalls, 1);

    await tester.tap(find.byKey(const ValueKey('inline-camera-more')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('inline-camera-options')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(await capture, isNull);
  });

  testWidgets('short camera surfaces keep cancel and shutter separate', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    final session = _FakeCameraSession();
    Future<XFile?>? capture;
    tester.view.physicalSize = const Size(200, 260);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _cameraHarness(
        originKey: originKey,
        destinationKey: destinationKey,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => null,
            originKey: originKey,
            captureDestinationKey: destinationKey,
            testCameraSessions: () async => [session],
          );
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-camera')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));

    final cancelRect = tester.getRect(
      find.byKey(const ValueKey('inline-camera-back')),
    );
    final shutterRect = tester.getRect(
      find.byKey(const ValueKey('inline-camera-shutter')),
    );
    expect(cancelRect.overlaps(shutterRect), isFalse);
    expect(find.byKey(const ValueKey('inline-camera-more')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(await capture, isNull);
  });

  testWidgets('camera is released on pause and reopened on resume', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    final session = _FakeCameraSession();
    Future<XFile?>? capture;

    await tester.pumpWidget(
      _cameraHarness(
        originKey: originKey,
        destinationKey: destinationKey,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => null,
            originKey: originKey,
            captureDestinationKey: destinationKey,
            testCameraSessions: () async => [session],
          );
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-camera')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(session.initializeCalls, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.pump();
    expect(session.disposeCalls, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));

    expect(session.initializeCalls, 2);
    await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(await capture, isNull);
  });

  testWidgets('resume retries camera startup after background invalidation', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    final firstInitialization = Completer<void>();
    final first = _FakeCameraSession(
      initializeFuture: firstInitialization.future,
    );
    final resumed = _FakeCameraSession();
    Future<XFile?>? capture;
    var sessionFactoryCalls = 0;

    await tester.pumpWidget(
      _cameraHarness(
        originKey: originKey,
        destinationKey: destinationKey,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => null,
            originKey: originKey,
            captureDestinationKey: destinationKey,
            testCameraSessions: () async {
              sessionFactoryCalls++;
              return [sessionFactoryCalls == 1 ? first : resumed];
            },
          );
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-camera')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(first.initializeCalls, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.pump();
    expect(first.disposeCalls, 1);
    firstInitialization.complete();
    await tester.pump();
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(sessionFactoryCalls, 2);
    expect(resumed.initialized, isTrue);

    await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(await capture, isNull);
  });

  testWidgets(
    'initialization failure offers the explicit system camera fallback',
    (tester) async {
      final originKey = GlobalKey();
      final destinationKey = GlobalKey();
      final failed = _FakeCameraSession(initializeError: StateError('denied'));
      final fallbackPhoto = XFile.fromData(
        Uint8List.fromList(_pngBytes),
        name: 'fallback.png',
      );
      Future<XFile?>? capture;
      var systemPickerCalls = 0;

      await tester.pumpWidget(
        _cameraHarness(
          originKey: originKey,
          destinationKey: destinationKey,
          onOpen: (context) {
            capture = pickPhotoWithStroomCamera(
              context,
              systemPicker: () async {
                systemPickerCalls++;
                return fallbackPhoto;
              },
              originKey: originKey,
              captureDestinationKey: destinationKey,
              testCameraSessions: () async => [failed],
              testPlatform: TargetPlatform.android,
            );
          },
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-camera')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Open system camera'), findsOneWidget);
      await tester.tap(find.text('Open system camera'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(await capture, same(fallbackPhoto));
      expect(systemPickerCalls, 1);
    },
  );

  testWidgets('system camera fallback preserves OCR capture options', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    final failed = _FakeCameraSession(initializeError: StateError('denied'));
    final fallbackPhoto = XFile.fromData(
      Uint8List.fromList(_largePngBytes),
      name: 'fallback.png',
      mimeType: 'image/png',
    );
    Future<XFile?>? capture;

    await tester.pumpWidget(
      _cameraHarness(
        originKey: originKey,
        destinationKey: destinationKey,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => fallbackPhoto,
            originKey: originKey,
            captureDestinationKey: destinationKey,
            maxWidth: 4,
            maxHeight: 2,
            imageQuality: 60,
            testCameraSessions: () async => [failed],
            testPlatform: TargetPlatform.android,
          );
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-camera')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(
      find.byKey(const ValueKey('inline-camera-system-fallback')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    final result = await capture;
    expect(result, isNotNull);
    expect(result!.mimeType, 'image/jpeg');
    final decoded = image.decodeImage(await result.readAsBytes());
    expect(decoded?.width, 4);
    expect(decoded?.height, 2);
  });

  testWidgets('unsupported flash does not break lens switching or capture', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    final first = _FakeCameraSession(flashError: UnsupportedError('flash'));
    final second = _FakeCameraSession(flashError: UnsupportedError('flash'));
    Future<XFile?>? capture;

    await tester.pumpWidget(
      _cameraHarness(
        originKey: originKey,
        destinationKey: destinationKey,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => null,
            originKey: originKey,
            captureDestinationKey: destinationKey,
            testCameraSessions: () async => [first, second],
            testPlatform: TargetPlatform.android,
          );
        },
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-camera')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('inline-camera-more')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('inline-camera-switch')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(second.initialized, isTrue);
    expect(find.text('Camera unavailable'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('inline-camera-shutter')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(await capture, isNotNull);
  });

  testWidgets(
    'capture errors release the shutter and keep fallback available',
    (tester) async {
      final originKey = GlobalKey();
      final destinationKey = GlobalKey();
      final captureCompleter = Completer<XFile>();
      final session = _FakeCameraSession(
        pictureFuture: captureCompleter.future,
      );
      Future<XFile?>? capture;

      await tester.pumpWidget(
        _cameraHarness(
          originKey: originKey,
          destinationKey: destinationKey,
          onOpen: (context) {
            capture = pickPhotoWithStroomCamera(
              context,
              systemPicker: () async => null,
              originKey: originKey,
              captureDestinationKey: destinationKey,
              testCameraSessions: () async => [session],
              testPlatform: TargetPlatform.android,
            );
          },
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-camera')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('inline-camera-shutter')));
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('inline-camera-shutter')),
        warnIfMissed: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(session.captureCalls, 1);

      captureCompleter.completeError(StateError('capture failed'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Open system camera'), findsOneWidget);
      expect(session.captureCalls, 1);
      await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(await capture, isNull);
    },
  );
}

Widget _cameraHarness({
  required GlobalKey originKey,
  required GlobalKey destinationKey,
  required void Function(BuildContext context) onOpen,
  ValueNotifier<bool>? previewVisible,
  VoidCallback? onBackgroundTap,
  bool disableAnimations = false,
}) =>
    MaterialApp(
      locale: const Locale('en', 'US'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Column(
            children: [
              Expanded(
                child: Align(
                  alignment: onBackgroundTap == null
                      ? Alignment.center
                      : Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Draft remains here'),
                        if (onBackgroundTap != null)
                          TextButton(
                            key: const ValueKey('underlying-action'),
                            onPressed: onBackgroundTap,
                            child: const Text('Underlying action'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                key: originKey,
                width: 120,
                height: 52,
                child: TextButton(
                  key: const ValueKey('open-camera'),
                  onPressed: () => onOpen(context),
                  child: const Text('Open'),
                ),
              ),
            ],
          ),
          bottomNavigationBar: previewVisible == null
              ? const SizedBox(height: 12)
              : ValueListenableBuilder<bool>(
                  valueListenable: previewVisible,
                  builder: (context, visible, _) => visible
                      ? SizedBox(
                          key: destinationKey,
                          width: 56,
                          height: 60,
                          child: const ColoredBox(color: Colors.blue),
                        )
                      : const SizedBox(height: 12),
                ),
        ),
      ),
    );

class _FakeCameraSession implements InlineCameraSession {
  _FakeCameraSession({
    this.initializeError,
    this.flashError,
    this.pictureFuture,
    this.initializeFuture,
  });

  final Object? initializeError;
  final Object? flashError;
  final Future<XFile>? pictureFuture;
  final Future<void>? initializeFuture;
  bool initialized = false;
  int initializeCalls = 0;
  int disposeCalls = 0;
  int captureCalls = 0;

  @override
  bool get isBackCamera => true;

  @override
  bool get isInitialized => initialized;

  @override
  Widget get preview => const ColoredBox(color: Colors.black87);

  @override
  Future<void> initialize() async {
    initializeCalls++;
    if (initializeError != null) throw initializeError!;
    await initializeFuture;
    initialized = true;
  }

  @override
  Future<XFile> takePicture() {
    captureCalls++;
    return pictureFuture ??
        Future.value(
          XFile.fromData(Uint8List.fromList(_pngBytes), name: 'capture.png'),
        );
  }

  @override
  Future<void> setFlashMode(FlashMode mode) async {
    if (flashError != null) throw flashError!;
  }

  @override
  Future<void> setFocusPoint(Offset point) async {}

  @override
  Future<void> setExposurePoint(Offset point) async {}

  @override
  Future<double> getMinZoomLevel() async => 1;

  @override
  Future<double> getMaxZoomLevel() async => 4;

  @override
  Future<void> setZoomLevel(double value) async {}

  @override
  Future<void> dispose() async {
    disposeCalls++;
    initialized = false;
  }
}
