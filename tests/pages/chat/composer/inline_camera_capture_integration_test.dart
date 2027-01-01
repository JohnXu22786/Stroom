import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as image;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/utils/chat_thumbnail_loader.dart';
import 'package:stroom/widgets/inline_camera_capture.dart';

Future<void> _pumpUntilVisible(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 150; i++) {
    if (tester.any(finder)) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Timed out waiting for $finder');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('chat camera cancel returns focus and keeps the draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final camera = _FakeCameraSession();

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Column(
              children: [
                const Expanded(child: SizedBox.expand()),
                ChatComposerWidget(
                  onSend: (_, __) {},
                  onStop: () {},
                  onModelSelected: (_) {},
                  onEnabledToolsChanged: (_) {},
                  testCameraSessions: () async => [camera],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final input = find.byType(TextField).first;
    await tester.tap(input);
    await tester.enterText(input, 'draft text');
    await tester.pump();
    final focusNode =
        tester.widget<EditableText>(find.byType(EditableText).first).focusNode;
    expect(focusNode.hasFocus, isTrue);

    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
      findsOneWidget,
    );
    expect(camera.initialized, isTrue);
    await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(find.text('draft text'), findsOneWidget);
    expect(focusNode.hasFocus, isTrue);
    expect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
      findsNothing,
    );
  });

  Future<void> confirmPhoto(WidgetTester tester,
      {bool cancel = false, bool back = false}) async {
    final export = Completer<void>();
    if (cancel) {
      InlineCameraCapture.beforeExportForTesting = () => export.future;
      addTearDown(() => InlineCameraCapture.beforeExportForTesting = null);
    }
    final thumbnailDiskRead = Completer<Uint8List?>();
    ChatThumbnailLoader.clearMemory();
    ChatThumbnailLoader.diskReadForTesting = (_) => thumbnailDiskRead.future;
    ChatThumbnailLoader.diskWriteForTesting = (_, _) async {};
    addTearDown(() {
      if (!thumbnailDiskRead.isCompleted) thumbnailDiskRead.complete(null);
      ChatThumbnailLoader.diskReadForTesting = null;
      ChatThumbnailLoader.diskWriteForTesting = null;
      ChatThumbnailLoader.clearMemory();
    });
    final tempRoot = Directory.systemTemp.createTempSync('stroom_camera_');
    final previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProviderPlatform(tempRoot.path);
    addTearDown(() {
      PathProviderPlatform.instance = previousPathProvider;
      tempRoot.deleteSync(recursive: true);
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final photo = Uint8List.fromList(
      image.encodePng(image.Image(width: 3, height: 4)),
    );
    final camera = _FakeCameraSession(
      picture: Future.value(
        XFile.fromData(
          photo,
          path: '/tmp/camera.png',
          name: 'camera.png',
          mimeType: 'image/png',
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Column(
              children: [
                const Expanded(child: SizedBox.expand()),
                ChatComposerWidget(
                  onSend: (_, __) {},
                  onStop: () {},
                  onModelSelected: (_) {},
                  onEnabledToolsChanged: (_) {},
                  testCameraSessions: () async => [camera],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('inline-camera-shutter')));
    await tester.pump();
    expect(camera.captureCalls, 1);
    await _pumpUntilVisible(
      tester,
      find.byKey(const ValueKey('inline-camera-confirm')),
    );
    final cameraPreview = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
                'camera_capture_preview_item',
              ),
    );
    expect(cameraPreview, findsNothing);
    await tester.tap(find.byKey(const ValueKey('inline-camera-confirm')));
    await tester.pump();
    await tester.pump();
    await _pumpUntilVisible(tester, cameraPreview);
    expect(cameraPreview, findsOneWidget);
    expect(
      find.descendant(of: cameraPreview, matching: find.byType(Image)),
      findsOneWidget,
    );
    if (cancel) {
      final remove = find.byKey(const ValueKey('cancel-camera-preview'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ChatThumbnailPreview), findsNothing);
      if (back) {
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const ValueKey('inline-camera-overlay-surface')),
            findsOneWidget);
      } else {
        await tester.tap(remove);
      }
      export.completeError(StateError('late export failure'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(cameraPreview, findsNothing);
      expect(find.byKey(const ValueKey('inline-camera-overlay-surface')),
          findsNothing);
      return;
    }
    final handoffBytes = (tester
            .widget<Image>(
              find
                  .descendant(
                    of: cameraPreview,
                    matching: find.byType(Image),
                  )
                  .first,
            )
            .image as MemoryImage)
        .bytes;

    await tester.pump(const Duration(milliseconds: 175));
    expect(
      find.descendant(of: cameraPreview, matching: find.byType(Image)),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(
      find.descendant(of: cameraPreview, matching: find.byType(Image)),
      findsOneWidget,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 75)),
    );
    await tester.pump();
    await _pumpUntilVisible(tester, find.byType(ChatThumbnailPreview));
    await tester.pump(const Duration(milliseconds: 100));
    final finalChipImage = tester.widget<Image>(
      find
          .descendant(
            of: cameraPreview,
            matching: find.byType(Image),
          )
          .first,
    );
    expect((finalChipImage.image as MemoryImage).bytes, handoffBytes);
    expect(thumbnailDiskRead.isCompleted, isFalse);
    final cameraMotionWrappers =
        tester.widgetList<Padding>(find.byType(Padding)).where(
              (padding) =>
                  padding.key?.runtimeType ==
                      const ValueKey<String>('').runtimeType &&
                  (padding.key as ValueKey<String>).value.startsWith(
                        'camera_capture_preview_item_',
                      ),
            );
    expect(cameraMotionWrappers, hasLength(1));
  }

  testWidgets('captured thumbnail stays visible through attachment import',
      (tester) => confirmPhoto(tester));
  testWidgets('system back holds the camera session until export stops',
      (tester) => confirmPhoto(tester, cancel: true, back: true));
  testWidgets('cancel pending camera preview discards completed export',
      (tester) => confirmPhoto(tester, cancel: true));
}

class _FakeCameraSession implements InlineCameraSession {
  _FakeCameraSession({this.picture});

  final Future<XFile>? picture;
  bool initialized = false;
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
    initialized = true;
  }

  @override
  Future<XFile> takePicture() {
    captureCalls++;
    return picture ?? Future.error(StateError('Capture was not requested'));
  }

  @override
  Future<void> setFlashMode(FlashMode mode) async {}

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
    initialized = false;
  }
}

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => root;

  @override
  Future<String> getTemporaryPath() async => root;
}
