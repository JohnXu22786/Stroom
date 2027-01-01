import 'dart:typed_data';

import 'package:image/image.dart' as image;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/image_editor_route.dart';
import 'package:stroom/widgets/image_preview_dialog.dart';

/// Create a small valid PNG (1x1 white pixel) for use in widget tests.
/// ExtendedImage and Image.memory need structurally valid image bytes.
Uint8List _createValidPng() {
  // Minimal PNG (1x1 pixel, 8-bit grayscale)
  final png = <int>[
    0x89, 0x50, 0x4E, 0x47, // PNG signature
    0x0D, 0x0A, 0x1A, 0x0A, // CR+LF+CtrlZ+LF
    0x00, 0x00, 0x00, 0x0D, // IHDR chunk length = 13
    0x49, 0x48, 0x44, 0x52, // "IHDR" type
    0x00, 0x00, 0x00, 0x01, // width = 1
    0x00, 0x00, 0x00, 0x01, // height = 1
    0x08, 0x00, // bit depth = 8, color type = Grayscale
    0x00, 0x00, 0x00, // compression, filter, interlace (defaults)
    0x0A, 0xFC, 0xFF, 0xFD, // IHDR CRC
    0x00, 0x00, 0x00, 0x0A, // IDAT chunk length = 10
    0x49, 0x44, 0x41, 0x54, // "IDAT" type
    0x08, 0xD7, 0x63, 0x68,
    0x37, 0x60, 0x48, 0x01,
    0x00, 0x00, 0x12, 0xE3,
    0x01, 0x6F, // IDAT data + CRC
    0x00, 0x00, 0x00, 0x00, // IEND chunk length = 0
    0x49, 0x45, 0x4E, 0x44, // "IEND"
    0xAE, 0x42, 0x60, 0x82, // IEND CRC
  ];
  return Uint8List.fromList(png);
}

Uint8List _createLargePng() {
  final picture = image.fill(
    image.Image(width: 1200, height: 800),
    color: image.ColorRgb8(220, 40, 70),
  );
  return Uint8List.fromList(image.encodePng(picture));
}

void main() {
  group('ImagePreviewDialog', () {
    final validPng = _createValidPng();

    Widget buildDialog({
      Uint8List? imageData,
      Uint8List? sourceImage,
      String fileName = 'test.jpg',
    }) {
      return MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: ImagePreviewDialog(
            imageData: imageData,
            sourceImage: sourceImage,
            fileName: fileName,
          ),
        ),
      );
    }

    /// Pump the dialog and wait for frames.
    Future<void> pumpDialog(
      WidgetTester tester, {
      Uint8List? imageData,
      Uint8List? sourceImage,
      String fileName = 'test.jpg',
    }) async {
      await tester.pumpWidget(
        buildDialog(
          imageData: imageData,
          sourceImage: sourceImage,
          fileName: fileName,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    // ================================================================
    // Basic rendering
    // ================================================================

    testWidgets('shows error state when imageData is null', (tester) async {
      await pumpDialog(tester, imageData: null);

      expect(
        find.byIcon(Icons.broken_image),
        findsOneWidget,
        reason: 'broken_image icon when imageData is null',
      );
      expect(
        find.text('无法加载图片'),
        findsOneWidget,
        reason: 'Error text when imageData is null',
      );
    });

    // ================================================================
    // Interaction: buttons
    // ================================================================

    testWidgets('close button pops dialog with null', (tester) async {
      ImageEditAction? result;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<ImageEditAction>(
                  context: context,
                  builder: (_) => ImagePreviewDialog(
                    imageData: validPng,
                    fileName: 'test.jpg',
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();

      expect(result, isNull);
    });

    testWidgets(
      'double tap switches the decoded image to original resolution',
      (tester) async {
        await pumpDialog(
          tester,
          imageData: _createLargePng(),
          sourceImage: validPng,
        );
        final viewport = find.byType(InteractiveViewer);
        expect(viewport, findsOneWidget);
        final imageFinder = find.descendant(
          of: viewport,
          matching: find.byType(Image),
        );
        await tester.tap(viewport);
        await tester.pump(const Duration(milliseconds: 40));
        await tester.tap(viewport);
        await tester.pump(const Duration(milliseconds: 400));

        expect(
          tester
              .widgetList<Image>(imageFinder)
              .any((image) => image.image is MemoryImage),
          isTrue,
        );
      },
    );

    testWidgets('keeps the source image after original decode failure', (
      tester,
    ) async {
      final brokenBytes = Uint8List.fromList(<int>[1, 2, 3, 4]);
      await pumpDialog(tester, imageData: brokenBytes, sourceImage: validPng);

      final viewport = find.byType(InteractiveViewer);
      expect(viewport, findsOneWidget);
      final image = tester.widget<Image>(
        find.descendant(of: viewport, matching: find.byType(Image)).first,
      );
      expect((image.image as MemoryImage).bytes, validPng);

      await tester.tap(viewport);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(viewport);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(
        (tester
                    .widget<Image>(
                      find
                          .descendant(
                            of: viewport,
                            matching: find.byType(Image),
                          )
                          .first,
                    )
                    .image
                as MemoryImage)
            .bytes,
        validPng,
      );
    });

    testWidgets('uses a bounded provider while original decode warms', (
      tester,
    ) async {
      await pumpDialog(tester, imageData: _createLargePng());
      final viewport = find.byType(InteractiveViewer);
      expect(viewport, findsOneWidget);
      final image = tester.widget<Image>(
        find.descendant(of: viewport, matching: find.byType(Image)).first,
      );
      expect(image.image, isA<ResizeImage>());
    });

    testWidgets('crop button returns its action', (tester) async {
      ImageEditAction? result;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<ImageEditAction>(
                  context: context,
                  builder: (_) => ImagePreviewDialog(
                    imageData: validPng,
                    fileName: 'test.jpg',
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byIcon(Icons.crop));
      await tester.pump();

      expect(result, ImageEditAction.crop);
    });

    testWidgets('edit button returns its action', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      ImageEditAction? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<ImageEditAction>(
                  context: context,
                  builder: (_) => ImagePreviewDialog(
                    imageData: validPng,
                    fileName: 'test.jpg',
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();

      expect(result, ImageEditAction.edit);
    });

    testWidgets('crop and edit buttons are always enabled', (tester) async {
      ImageEditAction? result;
      bool? dialogClosed;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<ImageEditAction>(
                  context: context,
                  builder: (_) => ImagePreviewDialog(
                    imageData: validPng,
                    fileName: 'test.jpg',
                  ),
                );
                dialogClosed = true;
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump();

      // Crop button should be enabled immediately
      final cropIcon = find.byIcon(Icons.crop);
      final cropButton = tester.widget<IconButton>(
        find.ancestor(of: cropIcon, matching: find.byType(IconButton)),
      );
      expect(
        cropButton.onPressed,
        isNotNull,
        reason: 'Crop button should be enabled',
      );

      // Tapping crop button immediately returns its action
      await tester.tap(cropIcon);
      await tester.pump();
      expect(
        dialogClosed,
        isTrue,
        reason: 'Dialog should close immediately after tapping crop button',
      );
      expect(result, ImageEditAction.crop);
    });

    // ================================================================
    // SVG files: crop and edit buttons hidden
    // ================================================================

    testWidgets('SVG files hide crop and edit buttons', (tester) async {
      await pumpDialog(tester, imageData: validPng, fileName: 'image.svg');

      // Close button should still be present
      expect(find.byIcon(Icons.close), findsOneWidget);
      // Crop and edit buttons should NOT be present for SVG
      expect(find.byIcon(Icons.crop), findsNothing);
      expect(find.byIcon(Icons.edit), findsNothing);
    });

    // ================================================================
    // Dialog lifecycle safety
    // ================================================================

    testWidgets('rapid open/close does not crash', (tester) async {
      for (int i = 0; i < 3; i++) {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  await showDialog<ImageEditAction>(
                    context: context,
                    builder: (_) => ImagePreviewDialog(
                      imageData: validPng,
                      fileName: 'test.jpg',
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pump();
        await tester.pump();

        await tester.tap(find.byIcon(Icons.close));
        await tester.pump();
      }
      // Test passes if no crash
    });
  });
}
