import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/file_manifest.dart';

import '../../support/directory_fixtures.dart';

import 'package:stroom/utils/audio_source_text_saver.dart';

void main() {
  useTestDirectories();

  test(
    'selected text can be used as a source beside a nested recording',
    () async {
      await FileManifest.addFolder('folder');
      final audio = await FileManifest.library.save(
        'folder',
        'voice',
        'mp3',
        Uint8List(1),
      );
      final text = await TextManifest.library.save(
        '',
        'note',
        'txt',
        utf8.encode('こんにちは'),
      );
      final contents = await TextManifest.readText(text.id);
      await saveAudioSourceText(audio.id, contents!);
      expect(await readRegenerationText(audio), contents);
      await TextManifest.deleteRecord(text.id);
      expect(await TextManifest.readText(text.id), isNull);
      expect(await readRegenerationText(audio), contents);
      await putBytes(
        FileManifest.library,
        audio.textStoragePath,
        Uint8List.fromList([255]),
      );
      expect(await readRegenerationText(audio), '�');
    },
  );
}
