import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/video_manifest.dart';
import 'package:stroom/utils/image_manifest.dart';

import '../support/directory_fixtures.dart';

void main() {
  useTestDirectories();

  final libraries = [
    FileManifest.library,
    ImageManifest.library,
    TextManifest.library,
    VideoManifest.library,
  ];
  for (final library in libraries) {
    test(
      '${library.root} isolates empty folders and same named files',
      () async {
        for (final l in libraries) {
          await l.createFolder('same');
          await l.save('same', 'name', 'bin', utf8.encode(l.root));
        }
        await library.delete('same', folder: true);
        expect(await library.folders(), isEmpty);
        for (final other in libraries.where((l) => l != library)) {
          expect(await other.folders(), {'same'});
          expect(await other.read('same/name.bin'), utf8.encode(other.root));
        }
      },
    );
  }
}
