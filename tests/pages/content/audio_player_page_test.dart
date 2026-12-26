import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/file_manifest.dart';

import '../../support/directory_fixtures.dart';

import 'package:stroom/utils/audio_source_text_saver.dart';

void main() {
  useTestDirectories();

  test('source follows its recording and never changes the audio', () async {
    final data = Uint8List.fromList([1, 2]);
    final file = await FileManifest.library.save('', '音频', 'wav', data);
    expect(await readRegenerationText(file), '');
    for (final text in ['Hello', '中文', '']) {
      await saveAudioSourceText(file.id, text);
      expect(await readRegenerationText(file), text);
      expect(await FileManifest.readFile(file.id), data);
    }
    await FileManifest.deleteRecord(file.id);
    expect(await FileManifest.readFile(file.textStoragePath), isNull);
  });
}
