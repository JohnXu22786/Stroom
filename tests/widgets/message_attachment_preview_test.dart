// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/utils/chat_thumbnail_loader.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/message_attachment_preview.dart';

Future<Uint8List> _png(WidgetTester tester, int width, int height) async {
  late Uint8List bytes;
  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..color = const ui.Color(0xff4267ac),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    bytes = data!.buffer.asUint8List();
  });
  return bytes;
}

void main() {
  tearDown(AttachmentStorage.resetOverridesForTesting);
  tearDown(ChatThumbnailLoader.clearForTesting);

  group('MessageAttachmentPreview', () {
    Attachment createImageAttachment() {
      return Attachment(
        fileName: 'test.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'abc123',
        storagePath: '/tmp/test.png',
        fileSize: 1024,
      );
    }

    Widget buildPreview({required Attachment attachment, VoidCallback? onTap}) {
      return MaterialApp(
        home: Scaffold(
          body: MessageAttachmentPreview(
            attachment: attachment,
            onTap: onTap ?? () {},
          ),
        ),
      );
    }

    testWidgets('onTap is called when tapped', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        buildPreview(
          attachment: createImageAttachment(),
          onTap: () => tapped = true,
        ),
      );

      await tester.pump();

      await tester.tap(find.byType(MessageAttachmentPreview));
      await tester.pump();

      expect(tapped, isTrue);
    });

    testWidgets('reloads the thumbnail when its storage path changes', (
      tester,
    ) async {
      final imageBytes = await _png(tester, 96, 64);
      final readPaths = <String>[];
      ChatThumbnailLoader.diskReadForTesting = (_) async => null;
      ChatThumbnailLoader.diskWriteForTesting = (_, _) async {};
      AttachmentStorage.readFileOverrideForTesting = (path) {
        readPaths.add(path);
        return Future.value(imageBytes);
      };

      Attachment attachmentAt(String storagePath, String fileName) =>
          Attachment(
            fileName: fileName,
            mimeType: 'image/png',
            fileType: 'image',
            hash: 'abc123',
            storagePath: storagePath,
            fileSize: 1024,
          );

      Widget buildPreview(Attachment attachment) => MaterialApp(
            home: Scaffold(
              body: MessageAttachmentPreview(
                  attachment: attachment, onTap: () {}),
            ),
          );

      await tester.pumpWidget(
        buildPreview(attachmentAt('/tmp/first.png', 'first.png')),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();

      expect(readPaths, ['/tmp/first.png']);
      expect(find.byType(Image), findsOneWidget);
      final originalPreviewBytes =
          (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes;

      await tester.pumpWidget(
        buildPreview(attachmentAt('/tmp/second.png', 'second.png')),
      );
      await tester.pump();

      expect(readPaths, ['/tmp/first.png']);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        same(originalPreviewBytes),
      );

      await tester.pumpWidget(
        buildPreview(attachmentAt('/tmp/second.png', 'renamed.png')),
      );
      await tester.pump();
      expect(readPaths, ['/tmp/first.png']);
    });

    testWidgets(
      'different content clears old preview and ignores a delayed stale result',
      (tester) async {
        final oldBytes = await _png(tester, 100, 60);
        final newBytes = await _png(tester, 60, 100);
        final oldLoad = Completer<Uint8List?>();
        final newLoad = Completer<Uint8List?>();
        final readPaths = <String>[];
        ChatThumbnailLoader.clearForTesting();
        ChatThumbnailLoader.diskReadForTesting = (_) async => null;
        ChatThumbnailLoader.diskWriteForTesting = (_, _) async {};
        ChatThumbnailLoader.seedForTesting('old-content', oldBytes);
        AttachmentStorage.readFileOverrideForTesting = (path) {
          readPaths.add(path);
          return switch (path) {
            '/tmp/old.png' => oldLoad.future,
            '/tmp/new.png' => newLoad.future,
            _ => Future.value(null),
          };
        };

        Attachment attachment(String hash, String storagePath) => Attachment(
              fileName: '$hash.png',
              mimeType: 'image/png',
              fileType: 'image',
              hash: hash,
              storagePath: storagePath,
              fileSize: 1024,
            );

        await tester.pumpWidget(
          buildPreview(attachment: attachment('old-content', '/tmp/old.png')),
        );
        await tester.pump();
        expect(readPaths, ['/tmp/old.png']);
        expect(find.byType(Image), findsOneWidget);

        await tester.pumpWidget(
          buildPreview(attachment: attachment('new-content', '/tmp/new.png')),
        );
        await tester.pump();
        expect(readPaths, ['/tmp/old.png', '/tmp/new.png']);
        expect(find.byType(Image), findsNothing);

        newLoad.complete(newBytes);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        final newPreview = tester.widget<Image>(find.byType(Image));
        final newPreviewBytes = (newPreview.image as MemoryImage).bytes;

        oldLoad.complete(oldBytes);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        expect(
          (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
          same(newPreviewBytes),
        );
      },
    );

    testWidgets('keeps fitting file names unchanged', (tester) async {
      final att = Attachment(
        fileName: 'notes.txt',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'ghi789',
        storagePath: '/tmp/long.png',
        fileSize: 100,
      );

      await tester.pumpWidget(buildPreview(attachment: att));
      await tester.pump();

      final label = tester.widget<ConstrainedText>(
        find.byType(ConstrainedText).first,
      );
      expect(label.data, 'notes.txt');
    });

    testWidgets('bounds the complete long file name for overflow display', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const longName = 'a-very-long-attachment-name.png';
      final att = Attachment(
        fileName: longName,
        mimeType: 'image/png',
        fileType: 'document',
        hash: 'ghi789',
        storagePath: '/tmp/long.png',
        fileSize: 100,
      );

      await tester.pumpWidget(buildPreview(attachment: att));
      await tester.pump();

      final label = tester.widget<ConstrainedText>(
        find.byType(ConstrainedText).first,
      );
      expect(label.data, longName);
      expect(
        tester.getSize(find.byType(ConstrainedText).first).width,
        lessThanOrEqualTo(240),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
