import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/utils/chat_thumbnail_loader.dart';

Future<Uint8List> _png(int width, int height) async {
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
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(ChatThumbnailLoader.clearForTesting);

  test(
    'decodes at bounded dimensions and warm remount avoids source read',
    () async {
      final original = await _png(1600, 400);
      var reads = 0;
      final thumb = await ChatThumbnailLoader.load(
        identity: 'revision-a',
        readSource: () async {
          reads++;
          return original;
        },
      );
      expect(thumb, isNotNull);
      final codec = await ui.instantiateImageCodec(thumb!);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 256);
      expect(frame.image.height, 64);
      frame.image.dispose();
      codec.dispose();
      expect(ChatThumbnailLoader.peek('revision-a'), same(thumb));
      expect(
        await ChatThumbnailLoader.load(
          identity: 'revision-a',
          readSource: () async {
            reads++;
            return original;
          },
        ),
        same(thumb),
      );
      expect(reads, 1);
    },
  );

  test(
    'deduplicates delayed concurrent reads for the same content tier',
    () async {
      final gate = Completer<void>();
      final source = await _png(80, 40);
      var reads = 0;
      Future<Uint8List?> read() async {
        reads++;
        await gate.future;
        return source;
      }

      final first = ChatThumbnailLoader.load(
        identity: 'shared',
        readSource: read,
      );
      final second = ChatThumbnailLoader.load(
        identity: 'shared',
        readSource: read,
      );
      await Future<void>.delayed(Duration.zero);
      gate.complete();
      expect(await first, isNotNull);
      expect(await second, isNotNull);
      expect(reads, 1);
    },
  );

  test(
    'visible loads jump prefetch and the pending queue stays bounded',
    () async {
      ChatThumbnailLoader.diskReadForTesting = (_) async => null;
      final gate = Completer<void>();
      final readOrder = <String>[];
      final active = List.generate(
        3,
        (index) => ChatThumbnailLoader.load(
          identity: 'active-$index',
          readSource: () async {
            await gate.future;
            return null;
          },
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final prefetch = List.generate(
        48,
        (index) => ChatThumbnailLoader.load(
          identity: 'prefetch-$index',
          visible: false,
          readSource: () async {
            readOrder.add('prefetch-$index');
            return null;
          },
        ),
      );
      final promoted = ChatThumbnailLoader.load(
        identity: 'prefetch-0',
        readSource: () async {
          readOrder.add('visible-first');
          return null;
        },
      );

      final visibleQueue = List.generate(
        48,
        (index) => ChatThumbnailLoader.load(
          identity: 'visible-$index',
          readSource: () async => null,
        ),
      );
      expect(
        await ChatThumbnailLoader.load(
          identity: 'overflow-visible',
          readSource: () async => null,
        ),
        isNull,
      );

      gate.complete();
      await Future.wait([...active, promoted, ...prefetch, ...visibleQueue]);
      expect(readOrder.first, 'prefetch-0');
    },
  );

  test('new content identity does not reuse stale thumbnail bytes', () async {
    final first = await ChatThumbnailLoader.load(
      identity: 'old-revision',
      readSource: () async => _png(40, 40),
    );
    final second = await ChatThumbnailLoader.load(
      identity: 'new-revision',
      readSource: () async => _png(80, 20),
    );
    expect(first, isNot(same(second)));
    expect(ChatThumbnailLoader.peek('old-revision'), same(first));
    expect(ChatThumbnailLoader.peek('new-revision'), same(second));
  });

  test('deleting a source invalidates a delayed thumbnail result', () async {
    final gate = Completer<void>();
    final source = await _png(64, 32);
    const storagePath = 'attachments/lifecycle-test.png';
    // ignore: invalid_use_of_visible_for_testing_member
    AttachmentStorage.deleteFileOverrideForTesting = (_) async => true;
    final loading = ChatThumbnailLoader.load(
      identity: 'lifecycle-hash',
      storagePath: storagePath,
      readSource: () async {
        await gate.future;
        return source;
      },
    );
    await Future<void>.delayed(Duration.zero);
    expect(await AttachmentStorage.deleteFile(storagePath), isTrue);
    gate.complete();
    expect(await loading, isNull);
    expect(ChatThumbnailLoader.peek('lifecycle-hash'), isNull);
    // ignore: invalid_use_of_visible_for_testing_member
    AttachmentStorage.resetOverridesForTesting();
  });

  test(
    'path tracking stays bounded and cold deletion clears disk identity',
    () async {
      const hash = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      final bytes = Uint8List.fromList([1, 2, 3]);
      ChatThumbnailLoader.seedForTesting(hash, bytes);
      for (var i = 0; i < 200; i++) {
        await ChatThumbnailLoader.load(
          identity: hash,
          storagePath: 'attachments/${hash}_$i.png',
          readSource: () async => null,
        );
      }
      expect(ChatThumbnailLoader.identityMappingCountForTesting, 160);
      expect(ChatThumbnailLoader.peek(hash), same(bytes));

      // The oldest path has left the bounded map, so deletion uses the content
      // hash embedded in the attachment storage name to clear its cache entry.
      // ignore: invalid_use_of_visible_for_testing_member
      AttachmentStorage.deleteFileOverrideForTesting = (_) async => true;
      expect(
        await AttachmentStorage.deleteFile('attachments/${hash}_0.png'),
        isTrue,
      );
      expect(ChatThumbnailLoader.peek(hash), isNull);
      // ignore: invalid_use_of_visible_for_testing_member
      AttachmentStorage.resetOverridesForTesting();
    },
  );

  test(
    'source read failure is retried after a transient missing file',
    () async {
      var reads = 0;
      final first = await ChatThumbnailLoader.load(
        identity: 'later-available',
        readSource: () async {
          reads++;
          return null;
        },
      );
      final source = await _png(40, 20);
      final second = await ChatThumbnailLoader.load(
        identity: 'later-available',
        readSource: () async {
          reads++;
          return source;
        },
      );
      expect(first, isNull);
      expect(second, isNotNull);
      expect(reads, 2);
    },
  );

  test('corrupt image bytes use the bounded negative cache', () async {
    var reads = 0;
    Future<Uint8List?> read() async {
      reads++;
      return Uint8List.fromList([1, 2, 3]);
    }

    expect(
      await ChatThumbnailLoader.load(identity: 'corrupt', readSource: read),
      isNull,
    );
    expect(
      await ChatThumbnailLoader.load(identity: 'corrupt', readSource: read),
      isNull,
    );
    expect(reads, 1);
  });

  test('corrupt disk thumbnail falls back to the valid source', () async {
    ChatThumbnailLoader.diskReadForTesting =
        (_) async => Uint8List.fromList([1, 2, 3]);
    ChatThumbnailLoader.diskWriteForTesting = (_, _) async {};
    final source = await _png(80, 40);
    var reads = 0;
    final thumbnail = await ChatThumbnailLoader.load(
      identity: 'disk-corruption',
      readSource: () async {
        reads++;
        return source;
      },
    );
    expect(thumbnail, isNotNull);
    expect(reads, 1);
  });

  testWidgets('warm small tile stays visible while larger tier loads', (
    tester,
  ) async {
    late Uint8List small;
    late Uint8List large;
    await tester.runAsync(() async {
      small = await _png(256, 128);
      large = await _png(768, 384);
    });
    ChatThumbnailLoader.seedForTesting('same-content', small);
    final diskReadGate = Completer<void>();
    ChatThumbnailLoader.diskReadForTesting = (_) async {
      await diskReadGate.future;
      return large;
    };
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          child: ChatThumbnailPreview(
            identity: 'same-content',
            bytes: small,
            size: 768,
          ),
        ),
      ),
    );
    final visibleWhileLoading = tester.widget<Image>(find.byType(Image));
    expect((visibleWhileLoading.image as MemoryImage).bytes, same(small));
    await tester.runAsync(() async {
      diskReadGate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    final upgraded = tester.widget<Image>(find.byType(Image));
    expect((upgraded.image as MemoryImage).bytes, isNot(same(small)));
  });

  testWidgets('immediate decode clamps the longest source dimension', (
    tester,
  ) async {
    late Uint8List portrait;
    await tester.runAsync(() async {
      portrait = await _png(400, 3000);
    });
    final diskReadGate = Completer<void>();
    ChatThumbnailLoader.diskReadForTesting = (_) async {
      await diskReadGate.future;
      return null;
    };
    await tester.pumpWidget(
      MaterialApp(
        home: ChatThumbnailPreview(
          identity: 'tall-camera-photo',
          bytes: portrait,
          size: 256,
          immediate: true,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    final image = tester.widget<Image>(find.byType(Image));
    final resized = image.image as ResizeImage;
    expect(resized.width, 34);
    expect(resized.height, 256);
    diskReadGate.complete();
  });

  testWidgets('pending bytes warm the same hash used by the sent bubble', (
    tester,
  ) async {
    late Uint8List original;
    await tester.runAsync(() async {
      original = await _png(640, 480);
    });
    ChatThumbnailLoader.diskReadForTesting = (_) async => null;
    ChatThumbnailLoader.diskWriteForTesting = (_, _) async {};
    await tester.pumpWidget(
      MaterialApp(
        home: ChatThumbnailPreview(
          identity: 'pending-sent-hash',
          bytes: original,
          size: 256,
        ),
      ),
    );
    var sentSourceReads = 0;
    final sentTier = await tester.runAsync(
      () => ChatThumbnailLoader.load(
        identity: 'pending-sent-hash',
        size: 768,
        readSource: () async {
          sentSourceReads++;
          return null;
        },
      ),
    );
    expect(sentTier, isNotNull);
    expect(sentSourceReads, 0);
  });
}
