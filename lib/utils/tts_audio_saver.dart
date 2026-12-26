import 'dart:typed_data';

import 'file_manifest.dart';

Future<AudioRecord> writeTtsAudioAndPublish(
  AudioRecord record,
  Uint8List audioData,
  Uint8List? textData,
) async {
  return FileManifest.library.save(
    record.folder,
    record.name,
    record.format,
    audioData,
    sourceText: textData,
  );
}
