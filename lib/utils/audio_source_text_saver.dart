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

  final store = await FileManifest.library.store;
  if (expectedVersion != null &&
      await store.version(audioFilePath) != expectedVersion) {
    throw DirectoryEntryUnavailable(audioFilePath);
  }
  final textFilePath = await FileManifest.library.sourcePath(
    audioFilePath,
    companionPath: companionPath,
  );
  final version = textFilePath == null ? '' : await store.version(textFilePath);
  if (expectedSource != null && version != expectedSource) {
    throw DirectoryEntryUnavailable(textFilePath ?? '$audioFilePath.txt');
  }
  final bytes =
      textFilePath == null ? null : await FileManifest.readFile(textFilePath);
  final primaryChanged = expectedVersion != null &&
      await store.version(audioFilePath) != expectedVersion;
  final currentTextPath = await FileManifest.library.sourcePath(
    audioFilePath,
    companionPath: companionPath,
  );
  final sourceChanged = currentTextPath != textFilePath ||
      (currentTextPath != null &&
          (await store.version(currentTextPath)) != version);
  if (primaryChanged || sourceChanged) {
    throw DirectoryEntryUnavailable(textFilePath ?? '$audioFilePath.txt');
  }
  return (
    text: bytes == null ? '' : utf8.decode(bytes, allowMalformed: true),
    version: version,
  );
}

/// A player may have replaced the source since the tab last loaded records.
Future<String> readRegenerationText(AudioRecord file) async {
  // A valid audio filename can already occupy the full component limit.
  if (!canStoreAudioSource(file.storagePath)) return '';
  return (await readAudioSourceText(file.storagePath)).text;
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
