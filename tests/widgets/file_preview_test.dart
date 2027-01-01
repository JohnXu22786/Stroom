import 'dart:async';
import 'dart:io';

import 'package:image/image.dart' as image;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/file_preview.dart';
import 'package:stroom/widgets/message_attachment_preview.dart';
import 'package:stroom/utils/chat_thumbnail_loader.dart';

void main() {
  setUpAll(() async {
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    if (flutterRoot == null) return;
    final fontDirectory = '$flutterRoot/bin/cache/artifacts/material_fonts';
    for (final (family, fileName) in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
    ]) {
      final bytes = File('$fontDirectory/$fileName').readAsBytesSync();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes))))
          .load();
    }
  });

  testWidgets('FilePreviewChip keeps fitting names unchanged', (tester) async {
    final attachment = _attachment('notes.txt');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FilePreviewChip(attachment: attachment)),
      ),
    );

    final label = tester.widget<ConstrainedText>(find.byType(ConstrainedText));
    expect(label.data, 'notes.txt');
    expect(
      tester.getSize(find.byType(ConstrainedText)).width,
      lessThanOrEqualTo(136),
    );
  });

  testWidgets(
    'keeps a decoded camera preview while the final thumb is pending',
    (tester) async {
      final diskRead = Completer<Uint8List?>();
      ChatThumbnailLoader.diskReadForTesting = (_) => diskRead.future;
      ChatThumbnailLoader.diskWriteForTesting = (_, _) async {};
      addTearDown(() {
        ChatThumbnailLoader.diskReadForTesting = null;
        ChatThumbnailLoader.diskWriteForTesting = null;
      });
      final handoffPng = _colorPng(220, 30, 30);
      final finalPng = _colorPng(30, 80, 220);
      var consumed = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FilePreviewChip(
              attachment: Attachment(
                fileName: 'camera.png',
                mimeType: 'image/png',
                fileType: 'image',
                hash: 'camera-final-hash-unique',
                storagePath: '/tmp/camera-final.png',
                fileSize: finalPng.length,
              ),
              imageBytes: finalPng,
              immediateImage: true,
              transitionImageBytes: handoffPng,
              onTransitionImageConsumed: () => consumed++,
            ),
          ),
        ),
      );

      final previewImage = tester.widget<Image>(find.byType(Image).first);
      expect(previewImage.key, const ValueKey('camera-final-hash-unique'));
      expect(previewImage.image, isA<MemoryImage>());
      expect((previewImage.image as MemoryImage).bytes, handoffPng);
      expect(find.byIcon(Icons.image_outlined), findsNothing);
      expect(consumed, 0);
      await tester.pump(const Duration(milliseconds: 100));
      final stillVisible = tester.widget<Image>(find.byType(Image).first);
      expect((stillVisible.image as MemoryImage).bytes, handoffPng);
      diskRead.complete(null);
      await tester.pump();
    },
  );

  testWidgets('consumes the camera handoff once the final thumbnail is warm', (
    tester,
  ) async {
    ChatThumbnailLoader.diskReadForTesting = (_) async => null;
    ChatThumbnailLoader.diskWriteForTesting = (_, _) async {};
    addTearDown(() {
      ChatThumbnailLoader.diskReadForTesting = null;
      ChatThumbnailLoader.diskWriteForTesting = null;
    });
    const identity = 'camera-final-warm-hash-unique';
    final handoffPng = _colorPng(220, 30, 30);
    final finalPng = _colorPng(30, 80, 220);
    ChatThumbnailLoader.seedForTesting(identity, finalPng, size: 256);
    var consumed = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FilePreviewChip(
            attachment: Attachment(
              fileName: 'camera.png',
              mimeType: 'image/png',
              fileType: 'image',
              hash: identity,
              storagePath: '/tmp/camera-final-warm.png',
              fileSize: finalPng.length,
            ),
            imageBytes: finalPng,
            immediateImage: true,
            transitionImageBytes: handoffPng,
            onTransitionImageConsumed: () => consumed++,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(consumed, 1);
    final finalImage = tester.widget<Image>(find.byType(Image).first);
    expect(finalImage.key, const ValueKey(identity));
  });

  testWidgets(
    'FilePreviewChip bounds the full name for shared overflow display',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const longName = 'a-very-long-attachment-name.txt';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FilePreviewChip(attachment: _attachment(longName)),
          ),
        ),
      );

      final label = tester.widget<ConstrainedText>(
        find.byType(ConstrainedText),
      );
      expect(label.data, longName);
      expect(tester.getSize(find.byType(ConstrainedText)).width, 136);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders the attachment previews at 320x640 in light theme', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const fileName = 'a-very-long-attachment-name-that-clips.txt';
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FilePreviewChip(attachment: _attachment(fileName)),
              MessageAttachmentPreview(
                attachment: _attachment(fileName),
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/bounded_attachment_previews_320x640.png'),
    );
  });

  testWidgets(
    'keeps the full name bounded with German locale and larger text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const name = 'sehr-langer-deutscher-anlagen-dateiname.txt';
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          themeMode: ThemeMode.dark,
          locale: const Locale('de', 'DE'),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('de', 'DE')],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: Scaffold(
            body: MessageAttachmentPreview(
              attachment: _attachment(name),
              onTap: () {},
            ),
          ),
        ),
      );

      expect(
        tester.widget<ConstrainedText>(find.byType(ConstrainedText).first).data,
        name,
      );
      expect(
        tester.getSize(find.byType(ConstrainedText).first).width,
        lessThanOrEqualTo(240),
      );
      expect(tester.takeException(), isNull);
    },
  );
}

Attachment _attachment(String name) => Attachment(
      fileName: name,
      mimeType: 'text/plain',
      fileType: 'document',
      hash: 'hash',
      storagePath: '/tmp/$name',
      fileSize: 1024,
    );

Uint8List _colorPng(int red, int green, int blue) {
  final bitmap = image.fill(
    image.Image(width: 12, height: 8),
    color: image.ColorRgb8(red, green, blue),
  );
  return Uint8List.fromList(image.encodePng(bitmap));
}
