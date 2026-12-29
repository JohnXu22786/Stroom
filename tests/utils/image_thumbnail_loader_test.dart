import '../support/directory_fixtures.dart';

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/image_manifest.dart';
import 'package:stroom/utils/image_thumbnail_loader.dart';

/// Creates a valid green PNG of [width]×[height] via the real engine.
///
/// Must be called from `tester.runAsync` — engine image work never
/// completes inside the widget-test FakeAsync zone.
Future<Uint8List> _createEnginePng({int width = 8, int height = 8}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF00FF00),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return byteData!.buffer.asUint8List();
}

/// Decodes PNG bytes and returns their (width, height) in pixels.
Future<(int, int)> _decodeSize(Uint8List pngBytes) async {
  final codec = await ui.instantiateImageCodec(pngBytes);
  try {
    final frame = await codec.getNextFrame();
    final size = (frame.image.width, frame.image.height);
    frame.image.dispose();
    return size;
  } finally {
    codec.dispose();
  }
}

void main() {
  useTestDirectories();

  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    ImageThumbnailLoader.clear();
    ImageThumbnailLoader.generationCount = 0;
  });
  test('one decode per path version, no thumbnail files', () async {
    final file = await ImageManifest.library.save(
      '',
      'photo',
      'png',
      await _createEnginePng(),
    );
    final thumbs = await Future.wait(
      List.generate(3, (_) => ImageThumbnailLoader.loadThumbnail(file)),
    );
    expect(thumbs.first, isNotNull);
    expect(ImageThumbnailLoader.generationCount, 1);
    expect((await ImageManifest.loadRecords()).single.id, file.id);
    await ImageManifest.deleteRecord(file.id);
    final changed = await ImageManifest.library.save(
      '',
      'photo',
      'png',
      Uint8List(1),
    );
    expect(await ImageThumbnailLoader.loadThumbnail(changed), isNull);
    expect(ImageThumbnailLoader.generationCount, 2);
    await ImageManifest.deleteRecord(changed.id);
    ImageThumbnailLoader.clear();
    expect(await ImageThumbnailLoader.loadThumbnail(file), isNull);
  });
  group('scaling', () {
    testWidgets(
        'generateThumbnail returns null for undecodable bytes instead '
        'of falling back to the original (avoids caching full images)', (
      tester,
    ) async {
      final result = await tester.runAsync(
        () => ImageThumbnailLoader.generateThumbnail(
          Uint8List.fromList(List<int>.generate(64, (i) => 0x42)),
        ),
      );
      expect(result, isNull);
    });

    testWidgets(
        'generateThumbnail decodes a real image to a bounded PNG '
        'without upscaling small sources', (tester) async {
      final png = await tester.runAsync(_createEnginePng);
      final result = await tester.runAsync(
        () => ImageThumbnailLoader.generateThumbnail(png!, maxDimension: 256),
      );
      expect(result, isNotNull);
      expect(result!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      final (w, h) = (await tester.runAsync(() => _decodeSize(result)))!;
      expect(
        (w, h),
        (8, 8),
        reason: 'small sources must be kept at intrinsic size, not upscaled',
      );
    });

    testWidgets(
        'generateThumbnail keeps the aspect ratio of wide images '
        '(regression: forcing 256×256 decode squashed panoramas)', (
      tester,
    ) async {
      final png = await tester.runAsync(
        () => _createEnginePng(width: 800, height: 200),
      );
      final result = await tester.runAsync(
        () => ImageThumbnailLoader.generateThumbnail(png!, maxDimension: 256),
      );
      expect(result, isNotNull);
      final (w, h) = (await tester.runAsync(() => _decodeSize(result!)))!;
      expect(w, 256);
      expect(
        h,
        64,
        reason: 'wide image must keep its 4:1 ratio, not be squashed into '
            'a 256×256 square',
      );
    });

    testWidgets(
        'generateThumbnail keeps the aspect ratio of tall images '
        '(regression: forcing 256×256 decode stretched portraits)', (
      tester,
    ) async {
      final png = await tester.runAsync(
        () => _createEnginePng(width: 200, height: 800),
      );
      final result = await tester.runAsync(
        () => ImageThumbnailLoader.generateThumbnail(png!, maxDimension: 256),
      );
      expect(result, isNotNull);
      final (w, h) = (await tester.runAsync(() => _decodeSize(result!)))!;
      expect(h, 256);
      expect(
        w,
        64,
        reason: 'tall image must keep its 1:4 ratio, not be stretched into '
            'a 256×256 square',
      );
    });
  });
}
