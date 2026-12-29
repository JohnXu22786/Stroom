import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/providers/tts_state_provider.dart';
import 'package:stroom/utils/audio_utils.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/utils/file_record.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/video_manifest.dart';
import 'package:stroom/utils/image_manifest.dart';

import '../support/directory_fixtures.dart';

void main() {
  useTestDirectories();

  test('audio provider derives WAV duration again after a folder move',
      () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final audio = FileManifest.library;
    await audio.createFolder('before');
    await audio.createFolder('after');
    await audio.save('before', 'voice', 'wav', pcmToWav(Uint8List(96000)));
    final notifier = container.read(audioRecordsProvider.notifier);
    await notifier.loadRecords();
    expect(container.read(audioRecordsProvider).single.duration, 2);
    await audio.moveFolder('before', 'after');
    await notifier.loadRecords();
    final record = container.read(audioRecordsProvider).single;
    expect(record.id, 'after/before/voice.wav');
    expect(record.duration, 2);
  });

  for (final library in <DirectoryLibrary<FileRecord>>[
    FileManifest.library,
    ImageManifest.library,
    TextManifest.library,
    VideoManifest.library,
  ]) {
    test(
      '${library.root} moves nested folders and preserves independent copies',
      () async {
        await library.createFolder('from');
        await library.createFolder('from/empty');
        await library.createFolder('to');
        final bytes = utf8.encode('payload');
        await library.save('from', 'file', 'bin', bytes);
        await library.moveFolder('from', 'to', copy: true);
        expect(
          await library.folders(),
          containsAll(['from/empty', 'to/from/empty']),
        );
        await library.delete('from/file.bin');
        expect(await library.read('to/from/file.bin'), bytes);
        await library.delete('from', folder: true);
        await library.moveFolder('to/from', '');
        expect(await library.folders(), {'from', 'from/empty', 'to'});
        expect((await library.records()).single.id, 'from/file.bin');
      },
    );
  }
}
