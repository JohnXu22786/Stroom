import 'dart:async';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/inline_camera_capture.dart';

final Uint8List _pngBytes = Uint8List.fromList(
  image.encodePng(image.Image(width: 12, height: 16)),
);
final Uint8List _largePngBytes = Uint8List.fromList(
  image.encodePng(image.Image(width: 8, height: 4)),
);

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 20; attempt++) {
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  fail('Timed out waiting for ${finder.description}');
}

Future<void> _pumpUntilMissing(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 20; attempt++) {
    await tester.pump();
    if (finder.evaluate().isEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  fail('Timed out waiting for ${finder.description} to disappear');
}

Future<void> _pumpUntilEnabled(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 150; i++) {
    if (tester.any(finder) &&
        tester.widget<IconButton>(finder).onPressed != null) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Timed out waiting for $finder to enable');
}

image.Image _markedPhoto(bool portrait) {
  final photo = image.Image(
    width: portrait ? 120 : 160,
    height: portrait ? 160 : 120,
  );
  for (final p in photo) {
    if (p.x < (portrait ? 15 : 20) ||
        p.x >= photo.width - (portrait ? 15 : 20) ||
        p.y < (portrait ? 20 : 15) ||
        p.y >= photo.height - (portrait ? 20 : 15)) {
      continue;
    }
    final value = 40 +
        (p.x < photo.width ~/ 2 ? 0 : 60) +
        (p.y < photo.height ~/ 2 ? 0 : 120);
    p.setRgb(value, value, value);
  }
  return photo;
}

List<int> _corners(image.Image photo) => [
      for (final y in [5, photo.height - 6])
        for (final x in [5, photo.width - 6])
          (photo.getPixel(x, y).r / 10).round() * 10,
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('camera initialization uses high for the viewfinder', () async {
    final attemptedPresets = <ResolutionPreset>[];
    final disposedPresets = <ResolutionPreset>[];
    final activeControllers = <ResolutionPreset>[];
    final controller = await initializeCameraWithHighFallback(
      create: (preset) {
        attemptedPresets.add(preset);
        return preset;
      },
      initialize: (_) async {},
      dispose: (preset) async => disposedPresets.add(preset),
      onController: activeControllers.add,
    );

    expect(controller, ResolutionPreset.high);
    expect(attemptedPresets, [ResolutionPreset.high]);
    expect(activeControllers, [ResolutionPreset.high]);
    expect(disposedPresets, isEmpty);
  });

  test(
    'camera initialization falls back to medium only after high fails',
    () async {
      final attemptedPresets = <ResolutionPreset>[];
      final disposedPresets = <ResolutionPreset>[];
      final activeControllers = <ResolutionPreset>[];
      final controller = await initializeCameraWithHighFallback(
        create: (preset) {
          attemptedPresets.add(preset);
          return preset;
        },
        initialize: (preset) async {
          if (preset == ResolutionPreset.high) {
            throw StateError('unsupported');
          }
        },
        dispose: (preset) async => disposedPresets.add(preset),
        onController: activeControllers.add,
      );

      expect(controller, ResolutionPreset.medium);
      expect(attemptedPresets, [
        ResolutionPreset.high,
        ResolutionPreset.medium,
      ]);
      expect(activeControllers, [
        ResolutionPreset.high,
        ResolutionPreset.medium,
      ]);
      expect(disposedPresets, [ResolutionPreset.high]);
    },
  );

  test(
    'capture frame processing center-crops landscape and portrait to 3:4',
    () {
      final landscape = image.Image(width: 160, height: 90);
      final portrait = image.Image(width: 90, height: 160);

      for (final source in [landscape, portrait]) {
        final bytes = Uint8List.fromList(image.encodePng(source));
        final result = image.decodeImage(
          applyInlineCameraFrame(bytes, targetAspectRatio: 3 / 4),
        )!;
        expect(result.width / result.height, closeTo(3 / 4, .01));
      }
    },
  );

  test(
    'capture frame processing crops even with no resize or quality options',
    () {
      final bytes = Uint8List.fromList(
        image.encodePng(image.Image(width: 160, height: 90)),
      );
      final result = image.decodeImage(
        applyInlineCameraFrame(bytes, targetAspectRatio: 3 / 4),
      )!;

      expect(result.width, 66);
      expect(result.height, 88);
      expect(result.width / result.height, 3 / 4);
    },
  );

  test('landscape frame processing preserves the exact 4:3 viewport ratio', () {
    final bytes = Uint8List.fromList(
      image.encodePng(image.Image(width: 160, height: 90)),
    );
    final result = image.decodeImage(
      applyInlineCameraFrame(bytes, targetAspectRatio: 4 / 3),
    )!;

    expect(result.width, 120);
    expect(result.height, 90);
    expect(result.width / result.height, 4 / 3);
  });

  test('native 4:3 preserves edges and a narrower preview bounds the crop', () {
    final photo = image.Image(width: 160, height: 120);
    for (final pixel in photo) {
      if (pixel.x == 0 || pixel.x == 159 || pixel.y == 0 || pixel.y == 119) {
        pixel.setRgb(255, 0, 0);
      }
    }
    image.Image frame(int w, int h) => image.decodeImage(
          applyInlineCameraFrame(
            image.encodePng(photo),
            targetAspectRatio: 4 / 3,
            previewAspectWidth: w,
            previewAspectHeight: h,
          ),
        )!;
    final jpeg = image.encodeJpg(photo, quality: 85);
    expect(applyInlineCameraFrame(jpeg, targetAspectRatio: 4 / 3), same(jpeg));
    final native = frame(1280, 960);
    expect((native.width, native.height), (160, 120));
    for (final x in [0, 159]) {
      for (final y in [0, 119]) {
        expect(native.getPixel(x, y).r, 255);
      }
    }
    // 160 * 101 / 180 is just below 90. Rounding the intermediate
    // crop up would include pixels beyond the preview field.
    final limited = frame(180, 101);
    expect((limited.width, limited.height), (116, 87));
    expect(limited.getPixel(0, 0).r, 0);
  });

  test('marked 16:9 preview geometry survives a high megapixel still', () {
    final still = image.Image(width: 4032, height: 3024);
    for (final pixel in still) {
      pixel.setRgb(
        pixel.x < still.width ~/ 2 ? 230 : 20,
        pixel.y < still.height ~/ 2 ? 30 : 210,
        pixel.y < 400 || pixel.y >= 2624 ? 230 : 70,
      );
    }
    final encoded = Uint8List.fromList(image.encodeJpg(still, quality: 85));
    final result = image.decodeImage(
      applyInlineCameraFrame(
        encoded,
        targetAspectRatio: 4 / 3,
        previewAspectWidth: 16,
        previewAspectHeight: 9,
        maxWidth: 1200,
        maxHeight: 900,
      ),
    )!;

    expect((result.width, result.height), (1200, 900));
    expect(result.getPixel(100, 100).r, greaterThan(180));
    expect(result.getPixel(1100, 100).r, lessThan(80));
    expect(result.getPixel(100, 800).r, greaterThan(180));
    expect(result.getPixel(1100, 800).r, lessThan(80));
    expect(result.getPixel(100, 20).b, lessThan(120));
    expect(result.getPixel(100, 880).b, lessThan(120));
  });

  test('still matches a narrower 9:16 preview before viewport cropping', () {
    final compactStill = Uint8List.fromList(
      image.encodePng(image.Image(width: 960, height: 1280)),
    );
    final compactResult = image.decodeImage(
      applyInlineCameraFrame(
        compactStill,
        targetAspectRatio: 3 / 4,
        previewAspectWidth: 1080,
        previewAspectHeight: 1920,
      ),
    )!;
    expect(compactResult.width, 720);
    expect(compactResult.height, 960);

    final bytes = Uint8List.fromList(
      image.encodePng(image.Image(width: 3024, height: 4032)),
    );
    for (final (previewSize, expectedWidth) in [
      (const Size(720, 1280), 2268),
      (const Size(1080, 1921), 2265),
    ]) {
      final result = image.decodeImage(
        applyInlineCameraFrame(
          bytes,
          targetAspectRatio: 3 / 4,
          previewAspectWidth: previewSize.width.toInt(),
          previewAspectHeight: previewSize.height.toInt(),
        ),
      )!;

      expect(result.width, expectedWidth);
      expect(result.height, expectedWidth * 4 ~/ 3);
      expect(result.width / result.height, 3 / 4);
    }
  });

  test('downscaling keeps the exact frame ratio within requested bounds', () {
    final bytes = Uint8List.fromList(
      image.encodePng(image.Image(width: 160, height: 90)),
    );
    final result = image.decodeImage(
      applyInlineCameraFrame(bytes, targetAspectRatio: 3 / 4, maxWidth: 50),
    )!;

    expect(result.width, 48);
    expect(result.height, 64);
    expect(result.width / result.height, 3 / 4);
  });

  test('front camera frame processing mirrors the saved image', () {
    final source = image.Image(width: 4, height: 3);
    source.setPixelRgb(0, 1, 255, 0, 0);
    source.setPixelRgb(3, 1, 0, 0, 255);
    final bytes = Uint8List.fromList(image.encodePng(source));
    final result = image.decodeImage(
      applyInlineCameraFrame(
        bytes,
        targetAspectRatio: 4 / 3,
        mirrorHorizontally: true,
      ),
    )!;

    expect(result.getPixel(0, 1).b, greaterThan(result.getPixel(0, 1).r));
    expect(result.getPixel(3, 1).r, greaterThan(result.getPixel(3, 1).b));
  });

  testWidgets('only a front lens supplies a mirrored Android preview', (
    tester,
  ) async {
    for (final lens in CameraLensDirection.values) {
      final session = InlineCameraSession(
        CameraDescription(
          name: 'camera',
          lensDirection: lens,
          sensorOrientation: 90,
        ),
      );
      expect(
        session.frontPreviewAlreadyMirrored,
        lens == CameraLensDirection.front,
      );
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('sideways sensor and EXIF photos preserve the visible corners', () {
    for (final orientation in [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]) {
      final portrait = orientation == DeviceOrientation.portraitUp;
      final upright = _markedPhoto(portrait);
      for (final (front, sensorAngle, portraitTurns) in [
        (false, 90, 1),
        (true, 270, 3),
        (false, 0, 3),
        (true, 0, 1),
        (false, 180, 1),
        (true, 180, 3),
      ]) {
        final description = CameraDescription(
          name: 'camera',
          lensDirection:
              front ? CameraLensDirection.front : CameraLensDirection.back,
          sensorOrientation: sensorAngle,
        );
        // Landscape-left corresponds to display rotation 0 on a landscape-native
        // device and 90 on a portrait-native device. Reverse for the front lens.
        final displayAngle = (sensorAngle % 180 == 0 ? 0 : 90) +
            (orientation == DeviceOrientation.landscapeRight ? 180 : 0);
        final raw = image.copyRotate(
          upright,
          angle: portrait
              ? -90 * portraitTurns
              : (front ? -displayAngle : displayAngle) - sensorAngle,
        );
        // Landscape captures may carry stale portrait-up EXIF or already
        // have that rotation baked into their pixels.
        for (final tagged in [false, true]) {
          final photo = !portrait && !tagged
              ? image.copyRotate(raw, angle: portraitTurns * 90)
              : raw;
          if (tagged) {
            photo.exif.imageIfd.orientation = portraitTurns == 3 ? 8 : 6;
          }
          final result = image.decodeImage(
            applyInlineCameraFrame(
              image.encodeJpg(photo, quality: 100),
              targetAspectRatio: portrait ? .75 : 4 / 3,
              previewAspectWidth: portrait ? 9 : 16,
              previewAspectHeight: portrait ? 16 : 9,
              mirrorHorizontally: front,
              sensorTurns: inlineCameraSensorTurns(description, orientation),
            ),
          )!;
          expect((
            result.width,
            result.height,
          ), portrait ? (90, 120) : (120, 90));
          expect(
            _corners(result),
            front ? [100, 40, 220, 160] : [40, 100, 160, 220],
          );
        }
      }
    }
  });

  test('review compensates for crop magnification without upscaling', () {
    expect(
      cameraDecodeEdge(1000, const Size(4000, 3000), const Size(2000, 1500)),
      2000,
    );
    expect(
      cameraDecodeEdge(1000, const Size(4000, 3000), const Size(1000, 750)),
      2048,
    );
    expect(
      cameraDecodeEdge(1000, const Size(400, 300), const Size(100, 75)),
      400,
    );
  });

  testWidgets('pending still shows the same preview corners', (tester) async {
    for (final portrait in [true, false]) {
      final upright = _markedPhoto(portrait);
      final boundary = GlobalKey();
      final size = portrait ? const Size(90, 120) : const Size(116, 87);
      final preview = portrait ? const Size(9, 16) : const Size(180, 101);
      if (!portrait) {
        for (final pixel in upright) {
          if (pixel.x == 22 ||
              pixel.x == 137 ||
              pixel.y == 16 ||
              pixel.y == 102) {
            pixel.setRgb(255, 0, 0);
          }
        }
      }
      final bytes = image.encodePng(image.copyRotate(upright, angle: 90));
      await tester.pumpWidget(
        MaterialApp(
          theme: portrait ? ThemeData.dark() : ThemeData.light(),
          home: Center(
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox.fromSize(
                size: size,
                child: InlineCameraPendingStill(
                  targetAspectRatio: size.aspectRatio,
                  bytes: bytes,
                  previewSize: preview,
                  mirror: true,
                  sensorTurns: 3,
                ),
              ),
            ),
          ),
        ),
      );
      final pendingImage = tester.widget<Image>(find.byType(Image));
      final resizedImage = pendingImage.image as ResizeImage;
      expect(
        resizedImage.width,
        (size.longestSide * tester.view.devicePixelRatio).ceil(),
      );
      expect(resizedImage.height, resizedImage.width);
      expect(resizedImage.policy, ResizeImagePolicy.fit);
      await tester.runAsync(() async {
        await precacheImage(
          tester.widget<Image>(find.byType(Image)).image,
          boundary.currentContext!,
        );
      });
      await tester.pump();
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final pixels = await tester.runAsync(() async {
        final frame = await render.toImage();
        final data = await frame.toByteData();
        frame.dispose();
        return image.Image.fromBytes(
          width: size.width.toInt(),
          height: size.height.toInt(),
          bytes: data!.buffer,
          numChannels: 4,
        );
      });
      expect(_corners(pixels!), [100, 40, 220, 160]);

      final saved = image.decodeImage(
        applyInlineCameraFrame(
          bytes,
          targetAspectRatio: size.aspectRatio,
          previewAspectWidth: preview.width.toInt(),
          previewAspectHeight: preview.height.toInt(),
          mirrorHorizontally: true,
          sensorTurns: 3,
        ),
      )!;
      expect((saved.width, saved.height), (size.width, size.height));
      for (final x in [0, saved.width ~/ 2, saved.width - 1]) {
        for (final y in [0, saved.height ~/ 2, saved.height - 1]) {
          expect(pixels.getPixel(x, y).r, closeTo(saved.getPixel(x, y).r, 1));
        }
      }

      // Gallery and OCR can rotate the viewport before processing finishes.
      final pending = tester.widget<InlineCameraPendingStill>(
        find.byType(InlineCameraPendingStill),
      );
      await tester.pumpWidget(
        Center(
          child: SizedBox.fromSize(size: size.flipped, child: pending),
        ),
      );
      final frame = tester.getRect(find.byType(Flow));
      expect(
        frame.size,
        applyBoxFit(BoxFit.contain, size, size.flipped).destination,
      );
      expect(
        frame.center,
        tester.getCenter(find.byType(InlineCameraPendingStill)),
      );
    }
  });

  test('focus points account for preview crop and front mirroring', () {
    const viewport = Size(300, 400);
    const portraitPreview = Size(900, 1600);
    const centerCrop = Rect.fromLTWH(0, 200, 900, 1200);

    expect(
      mapInlineCameraFocusPoint(
        const Offset(150, 0),
        viewport,
        centerCrop,
        portraitPreview,
      ),
      const Offset(.5, .125),
    );
    expect(
      mapInlineCameraFocusPoint(
        const Offset(0, 200),
        viewport,
        centerCrop,
        portraitPreview,
        mirrorHorizontal: true,
      ),
      const Offset(1, .5),
    );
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
      expect(session.captureCalls, 1);
      expect(find.byKey(const ValueKey('inline-camera-still')), findsOneWidget);
      expect(find.byKey(const ValueKey('inline-camera-confirm')), findsNothing);
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey('inline-camera-confirm')),
      );
      expect(previewVisible.value, isFalse);
      expect(
        find.byKey(const ValueKey('inline-camera-confirm')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('inline-camera-confirm')));
      await tester.pump();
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

  testWidgets('rapid shutter taps take one photo per retake', (tester) async {
    final session = _FakeCameraSession();
    final origin = GlobalKey();
    final destination = GlobalKey();
    Future<XFile?>? capture;
    await tester.pumpWidget(
      _cameraHarness(
        originKey: origin,
        destinationKey: destination,
        onOpen: (context) {
          capture = pickPhotoWithStroomCamera(
            context,
            systemPicker: () async => null,
            originKey: origin,
            captureDestinationKey: destination,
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
    final shutter = find.byKey(const ValueKey('inline-camera-shutter'));
    final retake = find.byKey(const ValueKey('inline-camera-retake'));
    for (var shot = 1; shot <= 2; shot++) {
      await tester.tap(shutter);
      await tester.tap(shutter);
      await tester.pump();
      await _pumpUntilFound(tester, retake);
      expect(session.captureCalls, shot);
      await tester.tap(retake);
      await tester.pump();
      expect(shutter, findsOneWidget);
      expect(find.byKey(const ValueKey('inline-camera-confirm')), findsNothing);
    }
    expect(session.initializeCalls, 1);
    Navigator.of(origin.currentContext!).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(await capture, isNull);
  });

  testWidgets(
    'large still keeps full output dimensions after bounded review decode',
    (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final originKey = GlobalKey();
      final destinationKey = GlobalKey();
      final sourceBytes = Uint8List.fromList(
        image.encodePng(image.Image(width: 2048, height: 1536)),
      );
      final session = _FakeCameraSession(
        pictureFuture: Future.value(
          XFile.fromData(sourceBytes, name: 'large-capture.png'),
        ),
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
      await tester.pump(const Duration(milliseconds: 400));
      tester
          .widget<InkWell>(find.byKey(const ValueKey('inline-camera-shutter')))
          .onTap!();
      await tester.pump();
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey('inline-camera-confirm')),
      );

      expect(session.initializeCalls, 1);
      expect(session.captureCalls, 1);
      final cameraSize = tester.getSize(find.byType(InlineCameraCapture));
      final reviewImage = tester.widget<Image>(
        find.byType(Image).hitTestable().first,
      );
      final resizedProvider = reviewImage.image as ResizeImage;
      expect(resizedProvider.width, cameraSize.longestSide.ceil());
      expect(resizedProvider.height, resizedProvider.width);
      expect(resizedProvider.policy, ResizeImagePolicy.fit);

      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 2;
      await tester.pump();
      ui.Image? displayed() =>
          tester.widget<RawImage>(find.byType(RawImage).first).image;
      final firstWidth = displayed()!.width;
      for (var i = 0; i < 40 && displayed()!.width == firstWidth; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(displayed()!.width, greaterThan(firstWidth));

      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('inline-camera-confirm')),
          )
          .onPressed!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final result = await capture;
      expect(result, isNotNull);
      final finalImage = image.decodeImage(await result!.readAsBytes());
      expect(finalImage?.width, 1536);
      expect(finalImage?.height, 2048);
      expect(session.initializeCalls, 1);
      expect(session.captureCalls, 1);
    },
  );

  testWidgets('rapid turns reach editor and attachment after editor cancel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Uint8List? editorBytes;
    Size? editorSize;
    Uint8List? preview;
    XFile? result;
    final camera = _FakeCameraSession(
      pictureFuture: Future.value(
        XFile.fromData(
          image.encodePng(_markedPhoto(true)),
          name: 'capture.png',
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              height: 426,
              child: InlineCameraCapture(
                inOverlay: true,
                testCameraSessions: () async => [camera],
                onOpenAdvancedEditor: (bytes, name, rect, size, save) async {
                  editorBytes = bytes;
                  editorSize = size;
                  return null;
                },
                onCapturedPreview: (bytes) async {
                  preview = bytes;
                },
                onComplete: (file) => result = file,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inline-camera-shutter')));
    final confirm = find.byKey(const ValueKey('inline-camera-confirm'));
    await _pumpUntilFound(tester, confirm);
    await tester.tap(find.byKey(const ValueKey('inline-camera-quick-edit')));
    await tester.pumpAndSettle();
    final original =
        tester.widget<Image>(find.byType(Image)).image as ResizeImage;
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byIcon(Icons.rotate_right).hitTestable());
      await tester.pump();
      expect(tester.widget<Image>(find.byType(Image)).image, original);
      expect(tester.widget<IconButton>(confirm).onPressed, isNotNull);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.auto_awesome));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('camera-editor-preparing')),
      findsOneWidget,
    );
    await _pumpUntilEnabled(tester, confirm);
    expect(editorSize, const Size(160, 120));
    final expected = image.copyRotate(
      image.decodeImage((original.imageProvider as MemoryImage).bytes)!,
      angle: 270,
    );
    expect(image.decodeImage(editorBytes!)!.getBytes(), expected.getBytes());
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    for (var attempt = 0; attempt < 50 && result == null; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(preview, editorBytes);
    expect(await result!.readAsBytes(), preview);
  });

  Future<({Future<XFile?> capture, GlobalKey origin})> openQuickActions(
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    await tester.tap(find.byKey(const ValueKey('inline-camera-shutter')));
    await tester.pump();
    await _pumpUntilFound(
      tester,
      find.byKey(const ValueKey('inline-camera-confirm')),
    );

    await tester.tap(find.byKey(const ValueKey('inline-camera-quick-edit')));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    return (capture: capture!, origin: originKey);
  }

  testWidgets('back during a pending turn prevents editor launch', (
    tester,
  ) async {
    final camera = await openQuickActions(tester);
    final navigator = Navigator.of(camera.origin.currentContext!);
    await tester.tap(find.byIcon(Icons.rotate_right).hitTestable());
    await tester.pump();
    await tester.tap(find.byIcon(Icons.auto_awesome));
    navigator.pop();
    await tester.pump();
    // Let the rotation isolate finish while the dismissal animation is paused.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(navigator.canPop(), isFalse);
    await tester.pump(const Duration(milliseconds: 400));
    expect(await camera.capture, isNull);
  });

  testWidgets('quick crop changes the confirmed photo bytes', (tester) async {
    final capture = (await openQuickActions(tester)).capture;
    final originalProvider = tester.widget<Image>(find.byType(Image)).image;
    await tester.tap(find.byKey(const ValueKey('inline-camera-quick-crop')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('inline-camera-crop-reset')),
      findsOneWidget,
    );
    final cropSelection = find.byKey(
      const ValueKey('inline-camera-crop-selection'),
    );
    final initialSelectionSize = tester.getSize(cropSelection);
    await tester.tap(
      find.byKey(const ValueKey('inline-camera-crop-rotate-right')),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await _pumpUntilEnabled(
      tester,
      find.byKey(const ValueKey('inline-camera-crop-reset')),
    );
    await tester.tap(find.byKey(const ValueKey('inline-camera-crop-reset')));
    await tester.pumpAndSettle();
    expect(tester.getSize(cropSelection), initialSelectionSize);
    await tester.tap(
      find.byKey(const ValueKey('inline-camera-crop-rotate-right')),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await _pumpUntilEnabled(
      tester,
      find.byKey(const ValueKey('inline-camera-crop-cancel')),
    );
    await tester.tap(find.byKey(const ValueKey('inline-camera-crop-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inline-camera-quick-crop')));
    await tester.pumpAndSettle();
    expect(tester.getSize(cropSelection), initialSelectionSize);
    await tester.tap(
      find.byKey(const ValueKey('inline-camera-crop-rotate-right')),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(cropSelection).aspectRatio,
      closeTo((16 * .8) / (12 * .59), .01),
    );
    await tester.tap(find.byKey(const ValueKey('inline-camera-confirm')));
    await tester.pump();
    final cropCommitFrame = find.byKey(
      const ValueKey('inline-camera-crop-commit-frame'),
    );
    await _pumpUntilFound(tester, cropCommitFrame);
    await tester.pump(const Duration(milliseconds: 100));
    expect(cropCommitFrame, findsOneWidget);
    await tester.pumpAndSettle();
    expect(cropCommitFrame, findsNothing);
    expect(tester.widget<Image>(find.byType(Image)).image, originalProvider);
    await _pumpUntilMissing(
      tester,
      find.byKey(const ValueKey('inline-camera-crop-cancel')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('inline-camera-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final result = await capture;
    expect(result, isNotNull);
    final bytes = await tester.runAsync(() => result!.readAsBytes());
    final decoded = image.decodeImage(bytes!);
    expect(decoded?.width, 13);
    expect(decoded?.height, 7);
  });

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

  testWidgets('anchored camera resizes across folds and rotation', (
    tester,
  ) async {
    final originKey = GlobalKey();
    final destinationKey = GlobalKey();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
      findsOneWidget,
    );

    final surface = find.byKey(const ValueKey('inline-camera-overlay-surface'));
    for (final (size, width) in [
      (const Size(390, 844), 366.0),
      (const Size(400, 1000), 376.0),
      (const Size(450, 1000), 418.0),
      (const Size(500, 1000), 460.0),
      (const Size(600, 1000), 504.0),
      (const Size(700, 1000), 546.0),
      (const Size(800, 1000), 600.0),
      (const Size(820, 1000), 615.0),
      (const Size(900, 1000), 640.0),
      (const Size(844, 390), 366 * 4 / 3),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final rect = tester.getRect(surface);
      expect(rect.width, closeTo(width, .001));
      expect(rect.center.dx, closeTo(size.width / 2, .001));
      expect(rect.bottom, closeTo(size.height - 12, .001));
      expect(
        rect.size.aspectRatio,
        closeTo(size.width > size.height ? 4 / 3 : .75, .001),
      );
    }
    await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
    await tester.pumpAndSettle();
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

  testWidgets('More is the only close action for expanded camera options', (
    tester,
  ) async {
    final first = _FakeCameraSession();
    final second = _FakeCameraSession();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        locale: const Locale('zh', 'CN'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 426,
            child: InlineCameraCapture(
              inOverlay: true,
              testCameraSessions: () async => [first, second],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final more = find.byKey(const ValueKey('inline-camera-more'));
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(
      find.descendant(of: more, matching: find.byIcon(Icons.close)),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('inline-camera-flash')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.flash_auto), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inline-camera-switch')));
    await tester.pumpAndSettle();
    expect(second.initialized, isTrue);

    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inline-camera-options')), findsNothing);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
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
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey('inline-camera-confirm')),
      );
      await tester.tap(find.byKey(const ValueKey('inline-camera-confirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(await capture, isNotNull);
      expect((await capture)!.name, fallbackPhoto.name);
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
    await _pumpUntilFound(
      tester,
      find.byKey(const ValueKey('inline-camera-confirm')),
    );
    await tester.tap(find.byKey(const ValueKey('inline-camera-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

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
    await _pumpUntilFound(
      tester,
      find.byKey(const ValueKey('inline-camera-confirm')),
    );
    await tester.tap(find.byKey(const ValueKey('inline-camera-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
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
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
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
  Size? get previewSize => const Size(4, 3);

  @override
  bool get isPreviewPortrait => true;

  @override
  bool get frontPreviewAlreadyMirrored => false;

  @override
  Listenable get previewChanges => Listenable.merge(const []);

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
