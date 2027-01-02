// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/utils/pending_video_thumbnail_loader.dart';
import 'package:stroom/widgets/pending_video_thumbnail.dart';
import 'package:stroom/utils/pending_video_thumbnail_loader_stub.dart'
    if (dart.library.io) 'package:stroom/utils/pending_video_thumbnail_loader_io.dart'
    if (dart.library.html) 'package:stroom/utils/pending_video_thumbnail_loader_web.dart'
    as platform;

void main() {
  tearDown(() {
    AttachmentStorage.resetOverridesForTesting();
    PendingVideoThumbnail.frameLoaderOverride = null;
    PendingVideoThumbnail.clearCacheForTesting();
  });

  testWidgets('shows a safe video fallback when stored bytes are unavailable',
      (tester) async {
    final attachment = Attachment(
      fileName: 'clip.mp4',
      mimeType: 'video/mp4',
      fileType: 'video',
      hash: 'clip-hash',
      storagePath: 'attachments/clip.mp4',
      fileSize: 128,
      missingOriginal: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox.square(
            dimension: 96,
            child:
                PendingVideoThumbnail(attachment: attachment, compact: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('platform loader returns a fallback when no stored bytes exist',
      () async {
    final frame = await platform.loadPendingVideoFrame(
      storagePath: '',
      readBytes: () async => null,
    );

    expect(frame.bytes, isNull);
    expect(frame.duration, isNull);
  });

  testWidgets('deduplicates concurrent poster and duration loads',
      (tester) async {
    final loadResult = Completer<PendingVideoFrame>();
    var loadCount = 0;
    PendingVideoThumbnail.frameLoaderOverride = (_) {
      loadCount++;
      return loadResult.future;
    };
    final attachment = Attachment(
      fileName: 'shared.mp4',
      mimeType: 'video/mp4',
      fileType: 'video',
      hash: 'shared-video',
      storagePath: 'attachments/shared.mp4',
      fileSize: 128,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Expanded(
                child: PendingVideoThumbnail(
                  attachment: attachment,
                  compact: false,
                ),
              ),
              Expanded(
                child: PendingVideoThumbnail(
                  attachment: attachment,
                  compact: false,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(loadCount, 1);

    loadResult.complete(
      const PendingVideoFrame(bytes: null, duration: Duration(seconds: 28)),
    );
    await tester.pumpAndSettle();

    expect(find.text('0:28'), findsNWidgets(2));
  });

  testWidgets('discards a poster load invalidated by attachment deletion',
      (tester) async {
    final loadResult = Completer<PendingVideoFrame>();
    PendingVideoThumbnail.frameLoaderOverride = (_) => loadResult.future;
    AttachmentStorage.deleteFileOverrideForTesting = (_) async => true;
    final attachment = Attachment(
      fileName: 'removed.mp4',
      mimeType: 'video/mp4',
      fileType: 'video',
      hash: 'removed-video',
      storagePath: 'attachments/removed.mp4',
      fileSize: 128,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox.square(
            dimension: 96,
            child:
                PendingVideoThumbnail(attachment: attachment, compact: false),
          ),
        ),
      ),
    );
    await AttachmentStorage.deleteFile(attachment.storagePath);
    loadResult.complete(
      const PendingVideoFrame(bytes: null, duration: Duration(seconds: 28)),
    );
    await tester.pumpAndSettle();

    expect(find.text('0:28'), findsNothing);
  });
}
