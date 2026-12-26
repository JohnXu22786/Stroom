import 'dart:convert';


import 'file_manifest.dart';
import 'directory_store.dart';

bool canStoreAudioSource(String path) =>
    DirectoryStore.isValidPath('$path.txt');

/// A player may have replaced the source since the tab last loaded records.
Future<String> readRegenerationText(AudioRecord file) async {
  final companion = '${file.storagePath}.txt';
  // A valid audio filename can already occupy the full component limit.
  if (!canStoreAudioSource(file.storagePath)) return '';
  final bytes = await FileManifest.library.read(companion);
  return bytes == null ? '' : utf8.decode(bytes, allowMalformed: true);
}

Future<void> saveAudioSourceText(
  String audioFilePath,
  String text, {
  String? expectedVersion,
  String? expectedSource,
  void Function(String)? onSaved,
}) async {
  return FileManifest.library.saveSourceText(
    audioFilePath,
    text,
    expectedVersion: expectedVersion,
    expectedSource: expectedSource,
    onSaved: onSaved,
  );
}
