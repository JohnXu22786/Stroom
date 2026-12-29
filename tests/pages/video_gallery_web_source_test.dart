import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/video_gallery_web_source.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/video_manifest.dart';
import 'package:stroom/utils/web_file_store.dart';

import 'video_gallery_web_source_test_blob_bytes_stub.dart'
    if (dart.library.js_interop) 'video_gallery_web_source_test_blob_bytes_web.dart'
    as blob_bytes;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('creates and revokes a blob URL for stored video bytes', skip: !kIsWeb,
      () async {
    WebFileStore.enableTestMode();
    DirectoryMode.enabled = true;
    DirectoryMode.open = (root) =>
        DirectoryStore.web(root, databaseName: 'video_gallery_web_source_test');
    addTearDown(() {
      DirectoryMode.enabled = false;
      DirectoryMode.open = null;
      WebFileStore.disableTestMode();
    });

    const manifestBytes = [0, 1, 2, 3];
    const key = 'videos/sample.mp4';
    await WebFileStore.write(key, Uint8List.fromList([9, 9, 9]));
    final record = await VideoManifest.library.save(
      '',
      'sample',
      'mp4',
      Uint8List.fromList(manifestBytes),
    );
    expect(record.id, 'sample.mp4');

    final source = await createVideoGalleryWebSource(
      'videos/${record.id}',
      'video/mp4',
    );

    expect(source, startsWith('blob:'));
    final bytes = await blob_bytes.readVideoSourceBytes(source!);
    expect(bytes, orderedEquals(manifestBytes));
    revokeVideoGalleryWebSource(source);
  });

  test('returns null when video bytes are missing or empty', skip: !kIsWeb,
      () async {
    WebFileStore.enableTestMode();
    DirectoryMode.enabled = true;
    DirectoryMode.open = (root) =>
        DirectoryStore.web(root, databaseName: 'video_gallery_web_source_test');
    addTearDown(() {
      DirectoryMode.enabled = false;
      DirectoryMode.open = null;
      WebFileStore.disableTestMode();
    });
    await WebFileStore.write('videos/missing.mp4', Uint8List.fromList([9]));
    await WebFileStore.write('videos/empty.mp4', Uint8List.fromList([9]));
    final emptyRecord = await VideoManifest.library.save(
      '',
      'empty',
      'mp4',
      Uint8List(0),
    );
    expect(emptyRecord.id, 'empty.mp4');

    expect(
      await createVideoGalleryWebSource('videos/missing.mp4', 'video/mp4'),
      isNull,
    );
    expect(
      await createVideoGalleryWebSource(
          'videos/${emptyRecord.id}', 'video/mp4'),
      isNull,
    );
    revokeVideoGalleryWebSource(null);
  });
}
