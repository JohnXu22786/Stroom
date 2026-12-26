import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/file_manifest.dart';

import '../support/directory_fixtures.dart';

import 'package:stroom/utils/tts_audio_saver.dart';

void main() {
  useTestDirectories();

  test('TTS retries keep independent source text and audio', () async {
    final input = AudioRecord(
      name: 'speech',
      hash: '',
      format: 'wav',
      size: 2,
      createdAt: DateTime.now(),
    );
    final data = Uint8List.fromList([1, 2]);
    final first = await writeTtsAudioAndPublish(
      input,
      data,
      utf8.encode('one'),
    );
    final next = await writeTtsAudioAndPublish(input, data, utf8.encode('two'));
    expect(first.id, 'speech.wav');
    expect(next.id, isNot(first.id));
    await FileManifest.deleteRecord(first.id);
    expect(await FileManifest.readFile(first.textStoragePath), isNull);
    expect(await FileManifest.readFile(next.id), data);
    expect(
      await FileManifest.readFile(next.textStoragePath),
      utf8.encode('two'),
    );
  });
}
