import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/utils/edited_image_metadata.dart';
import 'package:stroom/utils/image_manifest.dart';

void main() {
  final source = Uint8List.fromList(
    List.generate(256 * 1024 + 5, (i) => i % 251),
  );
  test(
    'edited attachments retain hash and base64 across chunk edges',
    () async {
      for (var offset = 1; offset <= 3; offset++) {
        final bytes = Uint8List.sublistView(source, offset);
        final data = await prepareEditedImageMetadata(
          bytes,
          includeBase64: true,
        );
        expect(data.hash, AttachmentStorage.computeHash(bytes));
        expect(data.base64Data, base64Encode(bytes));
      }
    },
  );

  test('gallery computes only the content key', () async {
    final data = await prepareEditedImageMetadata(source);
    expect(data.hash, computeImageHash(source));
    expect(data.base64Data, isNull);
  });
}
