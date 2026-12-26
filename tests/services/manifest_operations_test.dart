import 'package:stroom/services/directory_library.dart';
import 'package:stroom/utils/file_record.dart';

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/video_manifest.dart';
import 'package:stroom/utils/image_manifest.dart';

import '../support/directory_fixtures.dart';

void main() {
  useTestDirectories();

  for (final library in <DirectoryLibrary<FileRecord>>[
    FileManifest.library,
    ImageManifest.library,
    TextManifest.library,
    VideoManifest.library,
  ]) {
    test(
      '${library.root} concurrent saves never share a file or overwrite siblings',
      () async {
        final bytes = Uint8List.fromList([1, 2, 3]);
        final copies = await Future.wait(
          List.generate(4, (_) => library.save('', 'data', 'bin', bytes)),
        );
        expect(copies.map((r) => r.id).toSet(), hasLength(4));
        await library.deleteFiles([copies.first.id, copies.last.id]);
        expect(await library.read(copies.first.id), isNull);
        expect(await library.read(copies[1].id), bytes);
        expect(await library.read(copies[2].id), bytes);
        expect((await library.records()).length, 2);
      },
    );
    test('${library.root} invalid names fail before publishing', () async {
      await expectLater(
        library.save('', '../outside', 'bin', Uint8List(0)),
        throwsArgumentError,
      );
      expect(await library.records(), isEmpty);
    });
  }
}
