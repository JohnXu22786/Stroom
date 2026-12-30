import 'dart:convert';

import 'file_manifest.dart';
import 'directory_store.dart';

bool canStoreAudioSource(String path) =>
    DirectoryStore.isValidPath('$path.txt');

Future<({String text, String version})> readAudioSourceText(
  String audioFilePath, {
  String? companionPath,
  String? expectedVersion,
  String? expectedSource,
}) async {
  if (!canStoreAudioSource(audioFilePath)) return (text: '', version: '');
  if (companionPath != null &&
      (companionPath.length != audioFilePath.length + 4 ||
          !companionPath.startsWith(audioFilePath) ||
          companionPath.substring(audioFilePath.length).toLowerCase() !=
              '.txt')) {
    throw DirectoryEntryUnavailable(companionPath);
  }

  final textFilePath = companionPath ?? '$audioFilePath.txt';
  final store = await FileManifest.library.store;
  if (expectedVersion != null &&
      await store.version(audioFilePath) != expectedVersion) {
    throw DirectoryEntryUnavailable(audioFilePath);
  }
  final version = await FileManifest.library.sourceVersion(
    audioFilePath,
    companionPath: companionPath,
  );
  if (expectedSource != null && version != expectedSource) {
    throw DirectoryEntryUnavailable(textFilePath);
  }
  final bytes = await FileManifest.readFile(textFilePath);
  final primaryChanged = expectedVersion != null &&
      await store.version(audioFilePath) != expectedVersion;
  final sourceChanged = version !=
      await FileManifest.library.sourceVersion(
        audioFilePath,
        companionPath: companionPath,
      );
  if (primaryChanged || sourceChanged) {
    throw DirectoryEntryUnavailable(textFilePath);
  }
  return (
    text: bytes == null ? '' : utf8.decode(bytes, allowMalformed: true),
    version: version,
  );
}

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
  String? companionPath,
  String? expectedVersion,
  String? expectedSource,
  void Function(String)? onSaved,
}) async {
  return FileManifest.library.saveSourceText(
    audioFilePath,
    text,
    expectedVersion: expectedVersion,
    expectedSource: expectedSource,
    companionPath: companionPath,
    onSaved: onSaved,
  );
}
