import 'dart:typed_data';

/// A logical file or folder imported relative to its dropped or picked root.
class UnifiedImportEntry {
  const UnifiedImportEntry.file(this.path, this.bytes)
      : readBytes = null,
        isFolder = false;
  const UnifiedImportEntry.fileFromSource(this.path, this.readBytes)
      : bytes = null,
        isFolder = false;
  const UnifiedImportEntry.folder(this.path)
      : bytes = null,
        readBytes = null,
        isFolder = true;

  final String path;
  final Uint8List? bytes;
  final Future<Uint8List> Function()? readBytes;
  final bool isFolder;
}
