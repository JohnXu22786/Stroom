import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:path/path.dart' as p;
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Opens a save dialog filtered to [extensions] and writes [bytes] to the
/// selected location.
///
/// Desktop file_picker 13 save dialogs no longer forward extension filters to
/// their platform interface, so use file_selector there. Browser and mobile
/// save flows keep file_picker's byte-save behavior; the suggested filename
/// includes the selected extension.
Future<Uri?> saveFileWithType({
  required String fileName,
  required Uint8List bytes,
  required List<String> extensions,
  String? dialogTitle,
  String mimeType = 'application/octet-stream',
  String? initialDirectory,
}) async {
  final isDesktop = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows);
  if (!isDesktop) {
    return FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType,
      dialogTitle: dialogTitle,
      initialDirectory: initialDirectory,
    );
  }

  final location = await getSaveLocation(
    acceptedTypeGroups: [XTypeGroup(extensions: extensions)],
    initialDirectory: initialDirectory,
    suggestedName: fileName,
  );
  if (location == null) return null;

  await XFile.fromData(
    bytes,
    mimeType: mimeType,
    name: fileName,
  ).saveTo(location.path);
  return Uri.file(location.path);
}

/// Formats a save location for a user-facing message.
///
/// Local save dialogs return `file:` URIs while web save flows may return a
/// `blob:` or `data:` URI. Preserve the familiar filesystem path for local
/// files and show the URI for browser-managed downloads.
String filePickerLocationLabel(Uri location) {
  if (location.scheme == 'file') return location.toFilePath();
  return location.toString();
}

// Normalize canonical Unicode equivalents and case variants to one key.
// Decomposition exposes Greek iota-subscript case folds. Avoid uppercase
// expansions elsewhere when they merge distinct names.
String _exportPathComparisonKey(String path) => unorm.nfc(
      unorm.nfd(path).runes.map((rune) {
        if (rune == 0x0345) return 'ι';
        final character = String.fromCharCode(rune);
        final uppercase = character.toUpperCase();
        final expands = uppercase.runes.length > 1;
        final isGreek = rune >= 0x1F00 && rune <= 0x1FFF;
        return expands && !isGreek
            ? character.toLowerCase()
            : uppercase.toLowerCase();
      }).join(),
    );

/// Returns the comparison key used by user-visible export path validation.
String userVisibleExportPathComparisonKey(String path) =>
    _exportPathComparisonKey(path);

String _normalizeExportPathSeparators(String path) =>
    path.replaceAll('\\', '/');

/// Rejects file/file and file/directory collisions before an export writes.
void validateUserVisibleExportPaths({
  required Iterable<String> files,
  Iterable<String> folders = const [],
}) {
  final reservedWindowsName = RegExp(
    r'^(CON|CONIN\$|CONOUT\$|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³])$',
    caseSensitive: false,
  );
  final invalidWindowsCharacter = RegExp(r'[<>:"|?*\x00-\x1F]');

  String safePath(String path) {
    final segments = _normalizeExportPathSeparators(path).split('/');
    if (segments.any(
      (segment) => segment.isEmpty || segment == '.' || segment == '..',
    )) {
      throw ArgumentError.value(path, 'path', 'Invalid export path');
    }
    if (segments.any((segment) => segment != segment.trimRight())) {
      throw ArgumentError.value(path, 'path', 'Invalid export path');
    }
    if (segments.any((segment) => segment.endsWith('.'))) {
      throw ArgumentError.value(path, 'path', 'Invalid export path');
    }
    if (segments.any(invalidWindowsCharacter.hasMatch)) {
      throw ArgumentError.value(path, 'path', 'Invalid export path');
    }
    if (segments.any(
      (segment) =>
          reservedWindowsName.hasMatch(segment.split(RegExp(r'[.:]')).first),
    )) {
      throw ArgumentError.value(path, 'path', 'Invalid export path');
    }
    return segments.join('/');
  }

  final filePaths = <String>{};
  final directoryPaths = <String>{};
  final directoryNamesByComparisonPath = <String, String>{};

  void addDirectoryAndAncestors(String path) {
    final segments = path.split('/');
    for (var i = 1; i <= segments.length; i++) {
      final directoryPath = segments.take(i).join('/');
      final comparison = _exportPathComparisonKey(directoryPath);
      final existingPath = directoryNamesByComparisonPath[comparison];
      if (existingPath != null && existingPath != directoryPath) {
        throw StateError('Duplicate export folder path: $directoryPath');
      }
      directoryNamesByComparisonPath[comparison] = directoryPath;
      directoryPaths.add(comparison);
    }
  }

  for (final folder in folders) {
    if (folder.isNotEmpty) addDirectoryAndAncestors(safePath(folder));
  }
  for (final file in files) {
    final path = safePath(file);
    if (!filePaths.add(_exportPathComparisonKey(path))) {
      throw StateError('Duplicate export file path: $path');
    }
    final segments = path.split('/');
    if (segments.length > 1) {
      addDirectoryAndAncestors(segments.take(segments.length - 1).join('/'));
    }
  }

  for (final filePath in filePaths) {
    if (directoryPaths.contains(filePath)) {
      throw StateError('Export file conflicts with a folder path: $filePath');
    }
  }
}

/// Selects filesystem destinations that do not replace existing files.
///
/// Existing destinations receive a numbered suffix before the extension,
/// while all paths in [files] are reserved up front to keep a batch export
/// from assigning two files the same destination.
Future<List<String>> resolveNonClobberingExportPaths({
  required Iterable<String> files,
  required String directory,
  Iterable<String> folders = const [],
  required Future<bool> Function(String path) pathExists,
  String Function(String basename, int suffix)? nameForSuffix,
  Set<String> audioPaths = const {},
  String Function(String basename, int suffix)? audioNameForSuffix,
}) async {
  final paths = files.map(_normalizeExportPathSeparators).toList();
  final folderPaths = folders.map(_normalizeExportPathSeparators).toList();
  validateUserVisibleExportPaths(files: paths, folders: folderPaths);

  final inputPaths = {
    for (final path in paths) _exportPathComparisonKey(path): path,
  };
  // A suffix only changes the leaf, so every possible ancestor conflict is
  // represented by the original file parents and explicit folder prefixes.
  final directories = <String>{};
  for (final path in [...folderPaths, ...paths.map(p.posix.dirname)]) {
    var parent = path;
    while (parent.isNotEmpty &&
        parent != '.' &&
        directories.add(_exportPathComparisonKey(parent))) {
      parent = p.posix.dirname(parent);
    }
  }
  final companions = <String, String>{};
  for (final audio in audioPaths) {
    final text = inputPaths[_exportPathComparisonKey('$audio.txt')];
    if (text == null) continue;
    if (!text.startsWith(audio) || text.length != audio.length + 4) {
      throw StateError('Ambiguous export companion: $text');
    }
    companions[audio] = text;
  }
  final paired = companions.values.toSet();
  final reserved = <String>{};
  final resolved = <String, String>{};

  bool conflicts(String key, String? original) =>
      directories.contains(key) ||
      reserved.contains(key) ||
      inputPaths[key] != original;

  for (final path in paths) {
    if (paired.contains(path)) continue;
    final audio = audioPaths.contains(path);
    final companion = companions[path];
    final suffixName =
        audio ? audioNameForSuffix ?? nameForSuffix : nameForSuffix;
    final textSuffix = companion?.substring(path.length) ?? '.txt';
    final parent = p.posix.dirname(path);
    final basename = p.posix.basename(path);
    final extension = p.posix.extension(basename);
    final stem = basename.substring(0, basename.length - extension.length);
    for (var suffix = 0;; suffix++) {
      final name = suffix == 0
          ? basename
          : suffixName?.call(basename, suffix) ?? '$stem ($suffix)$extension';
      final candidate = parent == '.' ? name : p.posix.join(parent, name);
      final key = _exportPathComparisonKey(candidate);
      final textKey = '$key.txt';
      if (conflicts(key, candidate == path ? path : null) ||
          (audio && conflicts(textKey, candidate == path ? companion : null))) {
        continue;
      }
      final target = p.joinAll([directory, ...candidate.split('/')]);
      if (await pathExists(target) ||
          (audio && await pathExists('$target$textSuffix'))) {
        continue;
      }
      reserved.add(key);
      if (audio) reserved.add(textKey);
      resolved[path] = target;
      if (companion != null) resolved[companion] = '$target$textSuffix';
      break;
    }
  }
  return [for (final path in paths) resolved[path]!];
}

/// Creates an export directory beneath [destination], rejecting existing
/// symlinks and any path that resolves outside the selected directory.
Future<void> createUserVisibleExportDirectory(
  String destination,
  String relativePath,
) async {
  if (relativePath.isEmpty) return;
  final normalizedPath = _normalizeExportPathSeparators(relativePath);
  validateUserVisibleExportPaths(files: const [], folders: [normalizedPath]);

  final root = Directory(destination);
  if (!await root.exists()) {
    throw FileSystemException('Export destination does not exist', destination);
  }
  final canonicalRoot = await root.resolveSymbolicLinks();
  var current = canonicalRoot;
  for (final segment in normalizedPath.split('/')) {
    current = p.join(current, segment);
    final type = await FileSystemEntity.type(current, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw FileSystemException(
        'Export path contains a symbolic link',
        current,
      );
    }
    if (type == FileSystemEntityType.notFound) {
      await Directory(current).create();
    } else if (type != FileSystemEntityType.directory) {
      throw FileSystemException(
        'Export path component is not a directory',
        current,
      );
    }

    final resolved = await Directory(current).resolveSymbolicLinks();
    if (!p.equals(resolved, canonicalRoot) &&
        !p.isWithin(canonicalRoot, resolved)) {
      throw FileSystemException(
        'Export path escapes the selected destination',
        current,
      );
    }
    current = resolved;
  }
}

/// Writes an export only when [path] does not already exist.
Future<void> writeUserVisibleExportFile(
  String path,
  Uint8List bytes, {
  Future<void> Function(File file, Uint8List bytes)? writeBytes,
}) async {
  final file = File(path);
  await file.create(exclusive: true);
  try {
    await (writeBytes ?? (file, bytes) => file.writeAsBytes(bytes))(
      file,
      bytes,
    );
  } catch (_) {
    try {
      await file.delete();
    } catch (_) {
      // Keep the original write error as the one reported to the caller.
    }
    rethrow;
  }
}

/// Builds a portable archive using the logical paths shown in Stroom.
/// Storage paths are intentionally not accepted by this helper.
Uint8List encodeUserVisibleExportArchive({
  required Map<String, Uint8List> files,
  Iterable<String> folders = const [],
}) {
  validateUserVisibleExportPaths(files: files.keys, folders: folders);
  final archive = Archive();
  final addedFolders = <String>{};

  String safePath(String path) {
    final segments = path.replaceAll('\\', '/').split('/');
    if (segments.any(
      (segment) => segment.isEmpty || segment == '.' || segment == '..',
    )) {
      throw ArgumentError.value(path, 'path', 'Invalid export path');
    }
    return segments.join('/');
  }

  for (final folder in folders) {
    if (folder.isEmpty) continue;
    final path = safePath(folder);
    for (var i = 1; i <= path.split('/').length; i++) {
      final parent = path.split('/').take(i).join('/');
      if (addedFolders.add(parent)) {
        archive.addFile(ArchiveFile('$parent/', 0, Uint8List(0)));
      }
    }
  }

  for (final entry in files.entries) {
    final path = safePath(entry.key);
    final segments = path.split('/');
    for (var i = 1; i < segments.length; i++) {
      final parent = segments.take(i).join('/');
      if (addedFolders.add(parent)) {
        archive.addFile(ArchiveFile('$parent/', 0, Uint8List(0)));
      }
    }
    archive.addFile(ArchiveFile(path, entry.value.length, entry.value));
  }

  return Uint8List.fromList(ZipEncoder().encode(archive));
}
