import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'storage_service.dart';

import '../utils/directory_store.dart';
import '../utils/file_manifest.dart' show AudioRecord;
import '../utils/image_manifest.dart' show ImageRecord;
import '../utils/text_manifest.dart' show TextRecord;
import '../utils/video_manifest.dart' show VideoRecord;
import '../utils/web_file_store.dart';
import 'manifest_database.dart';

/// Read-only bridge used only while converting an installation from the
/// hash-era ManifestDatabase and storage paths into directory files.
abstract final class LegacyDirectoryReader {
  static Future<List<ImageRecord>> images() async =>
      (await ManifestDatabase.getAllImageRecords())
          .map(ImageRecord.fromMap)
          .toList();

  static Future<List<VideoRecord>> videos() async =>
      (await ManifestDatabase.getAllVideoRecords())
          .map(VideoRecord.fromMap)
          .toList();

  static Future<List<TextRecord>> texts() async =>
      (await ManifestDatabase.getAllTextRecords())
          .map(TextRecord.fromMap)
          .toList();

  static Future<List<AudioRecord>> audio() async =>
      (await ManifestDatabase.getAllAudioRecords())
          .map(AudioRecord.fromMap)
          .toList();

  static Future<List<String>> imageFolders() =>
      ManifestDatabase.getAllFolders(recordTable: ManifestTables.imageRecords);

  static Future<List<String>> videoFolders() =>
      ManifestDatabase.getAllFolders(recordTable: ManifestTables.videoRecords);

  static Future<List<String>> textFolders() =>
      ManifestDatabase.getAllFolders(recordTable: ManifestTables.textRecords);

  static Future<List<String>> audioFolders() =>
      ManifestDatabase.getAllFolders(recordTable: ManifestTables.audioRecords);

  /// Reads one hash-era path. Missing legacy bytes return null so cutover can
  /// fail closed; invalid paths and I/O failures remain visible to startup.
  static Future<Uint8List?> read(String root, String relativePath) async {
    if (!DirectoryStore.isValidPath(relativePath)) {
      throw ArgumentError.value(relativePath, 'relativePath');
    }
    if (kIsWeb || WebFileStore.isTestMode) {
      return WebFileStore.read('$root/$relativePath');
    }
    final documents = await AppStorage.directory;
    final store = DirectoryStore.native(root, documentsPath: documents);
    try {
      return await store.read(relativePath);
    } on DirectoryEntryUnavailable {
      return null;
    }
  }
}
