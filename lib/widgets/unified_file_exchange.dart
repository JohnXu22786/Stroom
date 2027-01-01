import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../catcatch/models/media_kind.dart';
import '../services/directory_mode.dart';
import '../utils/directory_store.dart';
import '../utils/directory_file_kind.dart';
import '../utils/file_picker_utils.dart';
import '../utils/folder_path_utils.dart';
import 'unified_import_entry.dart';
import 'unified_file_drop_target_stub.dart'
    if (dart.library.js_interop) 'unified_file_drop_target_web.dart'
    as web_drop;

export 'unified_import_entry.dart';

class UnifiedImportFailure {
  const UnifiedImportFailure(this.path, this.message);
  final String path;
  final String message;
}

class UnifiedExportResult {
  const UnifiedExportResult({
    this.cancelled = false,
    this.exportedFiles = 0,
    this.exportedFolders = 0,
    this.outputDirectory,
    this.error,
  });
  final bool cancelled;
  final int exportedFiles;
  final int exportedFolders;
  final String? outputDirectory;
  final Object? error;
  bool get succeeded => !cancelled && error == null;
}

class UnifiedImportResult {
  const UnifiedImportResult({
    this.cancelled = false,
    this.importedFiles = 0,
    this.importedFolders = 0,
    this.failures = const [],
  });

  final bool cancelled;
  final int importedFiles;
  final int importedFolders;
  final List<UnifiedImportFailure> failures;
  bool get succeeded => !cancelled && failures.isEmpty;
}

typedef UnifiedImportProgress = void Function(
  int completed,
  int total,
  String currentPath,
);

/// Shared import and export entry points for the unified `files` directory.
abstract final class UnifiedFileExchange {
  static Future<UnifiedImportResult> pickAndImport({
    required String destinationFolder,
    UnifiedImportProgress? onProgress,
    bool Function()? shouldContinue,
  }) async {
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles();
    } catch (error) {
      return UnifiedImportResult(
        failures: [UnifiedImportFailure('', error.toString())],
      );
    }
    if (picked.isEmpty) return const UnifiedImportResult(cancelled: true);
    final entries = <UnifiedImportEntry>[];
    final failures = <UnifiedImportFailure>[];
    for (var index = 0; index < picked.length; index++) {
      final file = picked[index];
      final path = file.name;
      try {
        final source = await _pickerSourceMetadata(file, index);
        entries.add(
          UnifiedImportEntry.fileFromSource(
            path,
            file.readAsBytes,
            familyGroup: source.familyGroup,
            isAudio: source.isAudio,
          ),
        );
      } catch (error) {
        failures.add(UnifiedImportFailure(path, error.toString()));
      }
    }
    final result = await importEntries(
      destinationFolder: destinationFolder,
      entries: entries,
      onProgress: onProgress,
      shouldContinue: shouldContinue,
    );
    return UnifiedImportResult(
      cancelled: result.cancelled,
      importedFiles: result.importedFiles,
      importedFolders: result.importedFolders,
      failures: [...failures, ...result.failures],
    );
  }

  static Future<({String familyGroup, bool? isAudio})> _pickerSourceMetadata(
    PlatformFile file,
    int index,
  ) async {
    if (!kIsWeb) {
      final sourcePath = file.path;
      if (sourcePath != null && sourcePath.isNotEmpty) {
        try {
          final absolutePath = p.normalize(p.absolute(sourcePath));
          if (p.basename(absolutePath) == file.name &&
              await FileSystemEntity.type(
                    absolutePath,
                    followLinks: false,
                  ) ==
                  FileSystemEntityType.file) {
            final resolvedPath =
                await File(absolutePath).resolveSymbolicLinks();
            final sourceDirectory =
                await Directory(p.dirname(resolvedPath)).resolveSymbolicLinks();
            return (
              familyGroup: 'native-picker:${p.normalize(sourceDirectory)}',
              isAudio: await _nativeAudioProbe(resolvedPath),
            );
          }
        } catch (_) {
          // Without a verified native parent, keep this picker item isolated.
        }
      }
    }
    return (familyGroup: 'picker-entry:$index', isAudio: null);
  }

  static Future<bool?> _nativeAudioProbe(String path) async {
    if (kIsWeb ||
        !const {'avi', 'flv', 'mov', 'mpeg', 'mpg'}.contains(
          DirectoryFileKindClassifier.extension(path),
        )) {
      return null;
    }
    try {
      return await catCatchMediaKindFromPath(path) == CatCatchMediaKind.audio;
    } catch (_) {
      return null;
    }
  }

  /// Saves one file through the platform save flow used by existing libraries.
  static Future<UnifiedExportResult> exportSingleFile({
    required String fileName,
    required Uint8List bytes,
    required String extension,
    String? dialogTitle,
    String? mimeType,
    String? initialDirectory,
  }) async {
    try {
      final uri = await saveFileWithType(
        fileName: fileName,
        bytes: bytes,
        extensions: [if (extension.isNotEmpty) extension],
        dialogTitle: dialogTitle,
        mimeType: mimeType ?? 'application/octet-stream',
        initialDirectory: initialDirectory,
      );
      return UnifiedExportResult(
        cancelled: uri == null,
        exportedFiles: uri == null ? 0 : 1,
      );
    } catch (error) {
      return UnifiedExportResult(error: error);
    }
  }

  /// Reads a browser selection while preserving its relative folder structure.
  /// Selecting a folder includes its empty descendants and companion text files;
  /// selecting an audio file includes its matching sidecar when present.
  static Future<
      ({
        Map<String, Uint8List> files,
        Set<String> folders,
        Set<String> audioPaths,
      })> collectSelectionForExport({
    required DirectoryStore store,
    required DirectorySnapshot snapshot,
    required Iterable<String> selectedPaths,
    Iterable<String> audioPaths = const [],
  }) async {
    final selected = selectedPaths
        .where(
          (path) =>
              snapshot.files.containsKey(path) ||
              snapshot.folders.contains(path),
        )
        .toSet();
    final audios = audioPaths.toSet();
    final companions = <String, String>{};
    for (final candidate in snapshot.files.keys) {
      if (!DirectoryFileKindClassifier.isAudioCompanion(candidate, audios)) {
        continue;
      }
      final audio = candidate.substring(0, candidate.length - 4);
      if (!selected.contains(audio)) continue;
      if (companions.containsKey(audio)) {
        throw StateError('Ambiguous export companion: $candidate');
      }
      companions[audio] = candidate;
    }
    selected.addAll(companions.values);
    final roots = selected.where((path) {
      for (var slash = path.indexOf('/');
          slash >= 0;
          slash = path.indexOf('/', slash + 1)) {
        final parent = path.substring(0, slash);
        if (selected.contains(parent) && snapshot.folders.contains(parent)) {
          return false;
        }
      }
      return true;
    }).toList();
    final parents = roots.map((path) {
      final parent = p.posix.dirname(path);
      return parent == '.' ? '' : parent;
    }).toList();
    final commonSegments = <String>[];
    if (parents.isNotEmpty) {
      final first =
          parents.first.isEmpty ? <String>[] : parents.first.split('/');
      for (var index = 0; index < first.length; index++) {
        final segment = first[index];
        if (parents.every((parent) {
          final segments = parent.isEmpty ? <String>[] : parent.split('/');
          return segments.length > index && segments[index] == segment;
        })) {
          commonSegments.add(segment);
        } else {
          break;
        }
      }
    }
    final commonParent = commonSegments.join('/');
    String relativePath(String path) => commonParent.isEmpty
        ? path
        : path.startsWith('$commonParent/')
            ? path.substring(commonParent.length + 1)
            : path;

    final files = <String, Uint8List>{};
    final folders = <String>{};
    final visited = <String>{};
    Future<void> collectFolder(String folder, String relativeRoot) async {
      if (!visited.add(folder)) return;
      folders.add(relativeRoot);
      for (final entry in await store.list(folder)) {
        final relative = p.posix.join(
          relativeRoot,
          p.posix.basename(entry.path),
        );
        if (entry.isFolder) {
          await collectFolder(entry.path, relative);
        } else {
          files[relative] = await store.read(entry.path);
        }
      }
    }

    for (final path in roots) {
      if (snapshot.files.containsKey(path)) {
        files[relativePath(path)] = await store.read(path);
      } else if (snapshot.folders.contains(path)) {
        await collectFolder(path, relativePath(path));
      }
    }
    return (
      files: files,
      folders: folders,
      audioPaths: {
        for (final path in files.keys)
          if (audios.contains(p.posix.join(commonParent, path))) path,
      },
    );
  }

  /// Exports a mixed file and folder selection. Web and mobile use one ZIP
  /// download/save flow; desktop writes a directory tree without clobbering.
  static Future<UnifiedExportResult> exportSelection({
    required Map<String, Uint8List> files,
    Iterable<String> folders = const [],
    required String archiveFileName,
    Set<String> audioPaths = const {},
    String? destinationDirectory,
    String? dialogTitle,
    String? initialDirectory,
  }) async {
    try {
      final normalizedFiles = <String, Uint8List>{};
      for (final entry in files.entries) {
        final path = entry.key.replaceAll('\\', '/');
        if (normalizedFiles.containsKey(path)) {
          throw StateError('Duplicate export path: $path');
        }
        normalizedFiles[path] = entry.value;
      }
      final folderPaths = folders
          .map((path) => path.replaceAll('\\', '/'))
          .where((path) => path.isNotEmpty)
          .toSet();
      for (final path in normalizedFiles.keys) {
        final parent = p.posix.dirname(path);
        if (parent == '.') continue;
        final segments = parent.split('/');
        for (var length = 1; length <= segments.length; length++) {
          folderPaths.add(segments.take(length).join('/'));
        }
      }
      final orderedFolderPaths = folderPaths.toList()..sort();
      validateUserVisibleExportPaths(
        files: normalizedFiles.keys,
        folders: orderedFolderPaths,
      );
      if (normalizedFiles.isEmpty && orderedFolderPaths.isEmpty) {
        return const UnifiedExportResult(cancelled: true);
      }
      final archive = kIsWeb ||
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS;
      if (archive) {
        final uri = await saveFileWithType(
          fileName: archiveFileName,
          bytes: encodeUserVisibleExportArchive(
            files: normalizedFiles,
            folders: orderedFolderPaths,
          ),
          extensions: const ['zip'],
          dialogTitle: dialogTitle,
          mimeType: 'application/zip',
          initialDirectory: initialDirectory,
        );
        return UnifiedExportResult(
          cancelled: uri == null,
          exportedFiles: uri == null ? 0 : normalizedFiles.length,
          exportedFolders: uri == null ? 0 : orderedFolderPaths.length,
        );
      }
      final destination = destinationDirectory ??
          await FilePicker.pickDirectory(
            dialogTitle: dialogTitle,
            initialDirectory: initialDirectory,
          ).then((uri) => uri?.toFilePath());
      if (destination == null) {
        return const UnifiedExportResult(cancelled: true);
      }
      final actualFolders = await _resolveExportFolders(
        destination,
        normalizedFiles.keys,
        folderPaths,
      );
      final actualRelativeBySource = <String, String>{};
      for (final source in normalizedFiles.keys) {
        final parent = p.posix.dirname(source);
        final actualParent = parent == '.' ? '' : actualFolders[parent]!;
        final actualRelative = actualParent.isEmpty
            ? p.posix.basename(source)
            : p.posix.join(actualParent, p.posix.basename(source));
        if (actualRelative.isEmpty) {
          throw StateError('Invalid export file path: $source');
        }
        actualRelativeBySource[source] = actualRelative;
      }
      final actualAudioPaths = {
        for (final entry in actualRelativeBySource.entries)
          if (DirectoryFileKindClassifier.matches(
            entry.key,
            DirectoryFileKind.audio,
            audioPaths: audioPaths,
          ))
            entry.value,
      };
      // Mapped subfolders are new. Only the root can contain an existing
      // differently spelled companion on a case-sensitive filesystem.
      final existing = <String>{};
      if (actualAudioPaths.any((path) => !path.contains('/'))) {
        await for (final entry
            in Directory(destination).list(followLinks: false)) {
          existing
              .add(userVisibleExportPathComparisonKey(p.basename(entry.path)));
        }
      }
      final paths = await resolveNonClobberingExportPaths(
        files: actualRelativeBySource.values,
        directory: destination,
        folders: actualFolders.values,
        audioPaths: actualAudioPaths,
        pathExists: (path) async =>
            (p.equals(p.dirname(path), destination) &&
                existing.contains(
                    userVisibleExportPathComparisonKey(p.basename(path)))) ||
            await FileSystemEntity.type(path, followLinks: false) !=
                FileSystemEntityType.notFound,
        nameForSuffix: _numberedName,
        audioNameForSuffix: (name, suffix) =>
            _numberedName(name, suffix, maxUtf8Bytes: 251),
      );
      final bySource = <String, String>{};
      var index = 0;
      for (final source in normalizedFiles.keys) {
        bySource[source] = paths[index++];
      }
      for (final folder in actualFolders.values) {
        await createUserVisibleExportDirectory(destination, folder);
      }
      for (final entry in normalizedFiles.entries) {
        final target = bySource[entry.key]!;
        await writeUserVisibleExportFile(target, entry.value);
      }
      return UnifiedExportResult(
        outputDirectory: destination,
        exportedFiles: normalizedFiles.length,
        exportedFolders: actualFolders.length,
      );
    } catch (error) {
      return UnifiedExportResult(error: error);
    }
  }

  /// Imports paths from a native OS drop. Directories are traversed without
  /// following symbolic links, and duplicate descendant selections are folded.
  static Future<UnifiedImportResult> importDroppedPaths({
    required String destinationFolder,
    required Iterable<String> paths,
    UnifiedImportProgress? onProgress,
    bool Function()? shouldContinue,
  }) async {
    if (kIsWeb) {
      return const UnifiedImportResult(
        failures: [
          UnifiedImportFailure('', 'Native paths are unavailable on web'),
        ],
      );
    }
    final collected = await collectNativeDropEntries(
      paths,
      shouldContinue: shouldContinue,
    );
    final result = await importEntries(
      destinationFolder: destinationFolder,
      entries: collected.entries,
      onProgress: onProgress,
      shouldContinue: shouldContinue,
    );
    return UnifiedImportResult(
      cancelled: result.cancelled,
      importedFiles: result.importedFiles,
      importedFolders: result.importedFolders,
      failures: [...collected.failures, ...result.failures],
    );
  }

  /// Reads native path metadata without buffering file contents. Import
  /// entries load one file at a time while writing.
  static Future<
      ({
        List<UnifiedImportEntry> entries,
        List<UnifiedImportFailure> failures
      })> collectNativeDropEntries(
    Iterable<String> paths, {
    bool Function()? shouldContinue,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Native paths are unavailable on web');
    }
    final roots = _minimalRoots(paths);
    final entries = <UnifiedImportEntry>[];
    final failures = <UnifiedImportFailure>[];
    final visitedFiles = <String>{};
    final rootFolderNames = <String>{};
    for (final rootPath in roots) {
      if (shouldContinue != null && !shouldContinue()) break;
      final FileSystemEntityType type;
      try {
        type = await FileSystemEntity.type(rootPath, followLinks: false);
      } catch (error) {
        failures.add(UnifiedImportFailure(rootPath, error.toString()));
        continue;
      }
      if (type == FileSystemEntityType.file) {
        final String resolvedPath;
        try {
          resolvedPath = await File(rootPath).resolveSymbolicLinks();
        } catch (error) {
          failures.add(UnifiedImportFailure(rootPath, error.toString()));
          continue;
        }
        if (shouldContinue != null && !shouldContinue()) break;
        entries.add(
          UnifiedImportEntry.fileFromSource(
            p.basename(rootPath),
            () => _readNativeDropFile(
              rootPath,
              shouldContinue,
              resolvedPath: resolvedPath,
            ),
            familyGroup: p.dirname(p.normalize(rootPath)),
            isAudio: await _nativeAudioProbe(resolvedPath),
          ),
        );
      } else if (type == FileSystemEntityType.directory) {
        final normalizedRoot = p.normalize(rootPath);
        if (p.equals(normalizedRoot, p.rootPrefix(rootPath))) {
          failures.add(
            UnifiedImportFailure(rootPath, 'Cannot import a filesystem root'),
          );
          continue;
        }
        final root = Directory(rootPath);
        final rootName = _uniqueRootName(
          p.basename(p.normalize(rootPath)),
          rootFolderNames,
        );
        try {
          final resolvedRoot = await root.resolveSymbolicLinks();
          final rootType = await FileSystemEntity.type(
            rootPath,
            followLinks: false,
          );
          final confirmedRoot = await root.resolveSymbolicLinks();
          if (rootType != FileSystemEntityType.directory ||
              !p.equals(resolvedRoot, confirmedRoot)) {
            failures.add(
              UnifiedImportFailure(
                rootPath,
                'Dropped directory changed during collection',
              ),
            );
            continue;
          }
          if (shouldContinue != null && !shouldContinue()) break;
          entries.add(UnifiedImportEntry.folder(rootName));
          await for (final entity in root.list(
            recursive: true,
            followLinks: false,
          )) {
            if (shouldContinue != null && !shouldContinue()) break;
            final childType = await FileSystemEntity.type(
              entity.path,
              followLinks: false,
            );
            if (shouldContinue != null && !shouldContinue()) break;
            final relative =
                p.relative(entity.path, from: rootPath).replaceAll('\\', '/');
            final logicalPath = p.posix.join(rootName, relative);
            if (childType == FileSystemEntityType.directory) {
              entries.add(UnifiedImportEntry.folder(logicalPath));
              continue;
            }
            if (childType != FileSystemEntityType.file) continue;
            final resolvedPath = await File(entity.path).resolveSymbolicLinks();
            if (!p.equals(resolvedRoot, resolvedPath) &&
                !p.isWithin(resolvedRoot, resolvedPath)) {
              failures.add(
                UnifiedImportFailure(
                  entity.path,
                  'Dropped file resolves outside its selected directory',
                ),
              );
              continue;
            }
            final canonical = p.normalize(entity.path);
            if (!visitedFiles.add(canonical)) continue;
            entries.add(
              UnifiedImportEntry.fileFromSource(
                logicalPath,
                () => _readNativeDropFile(
                  entity.path,
                  shouldContinue,
                  resolvedPath: resolvedPath,
                  resolvedRoot: resolvedRoot,
                ),
                familyGroup: 'native-directory:$rootName',
                isAudio: await _nativeAudioProbe(resolvedPath),
              ),
            );
          }
        } catch (error) {
          failures.add(UnifiedImportFailure(rootPath, error.toString()));
        }
      } else if (type != FileSystemEntityType.link) {
        failures.add(
          UnifiedImportFailure(rootPath, 'Dropped source is unavailable'),
        );
      }
    }
    return (entries: entries, failures: failures);
  }

  static Future<Uint8List> _readNativeDropFile(
    String path,
    bool Function()? shouldContinue, {
    required String resolvedPath,
    String? resolvedRoot,
  }) async {
    bool active() => shouldContinue == null || shouldContinue();
    if (!active()) throw StateError('Drop target is no longer active');
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FileSystemException(
        'Dropped source is no longer a regular file',
        path,
      );
    }
    final resolvedBeforeOpen = await File(path).resolveSymbolicLinks();
    if (!p.equals(resolvedPath, resolvedBeforeOpen) ||
        (resolvedRoot != null &&
            !p.isWithin(resolvedRoot, resolvedBeforeOpen))) {
      throw FileSystemException('Dropped source path changed', path);
    }
    final handle = await File(resolvedPath).open();
    try {
      if (!active()) throw StateError('Drop target is no longer active');
      if (await FileSystemEntity.type(resolvedPath, followLinks: false) !=
          FileSystemEntityType.file) {
        throw FileSystemException(
          'Dropped source is no longer a regular file',
          path,
        );
      }
      final openedPath = await File(resolvedPath).resolveSymbolicLinks();
      if (!p.equals(resolvedPath, openedPath) ||
          (resolvedRoot != null && !p.isWithin(resolvedRoot, openedPath))) {
        throw FileSystemException('Dropped source path changed', path);
      }
      final length = await handle.length();
      if (!active()) throw StateError('Drop target is no longer active');
      final bytes = await handle.read(length);
      if (!active()) throw StateError('Drop target is no longer active');
      if (await FileSystemEntity.type(resolvedPath, followLinks: false) !=
          FileSystemEntityType.file) {
        throw FileSystemException(
          'Dropped source is no longer a regular file',
          path,
        );
      }
      return Uint8List.fromList(bytes);
    } finally {
      await handle.close();
    }
  }

  /// Imports byte entries and lazy source entries used by pickers and drops.
  static Future<UnifiedImportResult> importEntries({
    required String destinationFolder,
    required Iterable<UnifiedImportEntry> entries,
    UnifiedImportProgress? onProgress,
    bool Function()? shouldContinue,
  }) async {
    if (shouldContinue != null && !shouldContinue()) {
      return const UnifiedImportResult(cancelled: true);
    }
    final store = await DirectoryMode.store('files');
    final normalizedDestination = _safePath(
      destinationFolder,
      allowEmpty: true,
    );
    if (normalizedDestination.isNotEmpty) {
      await store.list(normalizedDestination);
    }
    if (shouldContinue != null && !shouldContinue()) {
      return const UnifiedImportResult(cancelled: true);
    }

    final folders = <String>{};
    final files = <UnifiedImportEntry>[];
    final failures = <UnifiedImportFailure>[];
    for (final entry in entries) {
      try {
        final path = _safePath(
          entry.path,
          allowEmpty: false,
          allowLongFileName: !entry.isFolder,
        );
        if (entry.isFolder) {
          folders.add(path);
        } else if (entry.bytes != null || entry.readBytes != null) {
          files.add(
            entry.bytes != null
                ? UnifiedImportEntry.file(path, entry.bytes!,
                    familyGroup: entry.familyGroup, isAudio: entry.isAudio)
                : UnifiedImportEntry.fileFromSource(path, entry.readBytes!,
                    familyGroup: entry.familyGroup, isAudio: entry.isAudio),
          );
        } else {
          failures.add(
            UnifiedImportFailure(entry.path, 'File contents are unavailable'),
          );
        }
      } catch (error) {
        failures.add(UnifiedImportFailure(entry.path, error.toString()));
      }
    }

    final folderPaths = <String>{};
    for (final path in [...folders, ...files.map((file) => file.path)]) {
      final segments = path.split('/');
      final directorySegments = folders.contains(path)
          ? segments
          : segments.take(segments.length - 1);
      for (var length = 1; length <= directorySegments.length; length++) {
        folderPaths.add(directorySegments.take(length).join('/'));
      }
    }
    final sortedFolders = folderPaths.toList()
      ..sort((a, b) => a.split('/').length.compareTo(b.split('/').length));
    final actualFolders = <String, String>{'': normalizedDestination};
    var importedFolders = 0;
    var importedFiles = 0;
    final total = sortedFolders.length + files.length;
    var completed = 0;
    var cancelled = false;
    if (total > 0) {
      final firstPath =
          sortedFolders.isNotEmpty ? sortedFolders.first : files.first.path;
      onProgress?.call(completed, total, firstPath);
    }

    for (final path in sortedFolders) {
      if (shouldContinue != null && !shouldContinue()) {
        cancelled = true;
        break;
      }
      final parent = p.posix.dirname(path);
      final actualParent =
          parent == '.' ? normalizedDestination : actualFolders[parent];
      if (actualParent == null) {
        failures.add(
          UnifiedImportFailure(path, 'Parent folder could not be imported'),
        );
        completed++;
        onProgress?.call(completed, total, path);
        continue;
      }
      final name = p.posix.basename(path);
      try {
        final actual = await _createFolderWithoutReplacement(
          store,
          actualParent,
          name,
          shouldContinue: shouldContinue,
        );
        actualFolders[path] = actual;
        importedFolders++;
      } catch (error) {
        if (shouldContinue != null && !shouldContinue()) {
          cancelled = true;
        } else {
          failures.add(UnifiedImportFailure(path, error.toString()));
        }
      } finally {
        completed++;
        onProgress?.call(completed, total, path);
      }
      if (shouldContinue != null && !shouldContinue()) {
        cancelled = true;
        break;
      }
    }

    final planned = <String, Map<String, int>>{};
    final occupied = <String, Set<String>>{};
    for (final file in files) {
      final names = planned.putIfAbsent(p.posix.dirname(file.path), () => {});
      final key = userVisibleExportPathComparisonKey(
        p.posix.basename(file.path),
      );
      names.update(key, (count) => count + 1, ifAbsent: () => 1);
    }

    Future<Set<String>> occupancy(String parent) async {
      final cached = occupied[parent];
      if (cached != null) return cached;
      final listed = await store.list(parent);
      return occupied[parent] = {
        for (final entry in listed)
          userVisibleExportPathComparisonKey(p.posix.basename(entry.path)),
      };
    }

    final pairedFiles = <UnifiedImportEntry>{};
    final filesByPath = <(String?, String), List<UnifiedImportEntry>>{};
    final filesByComparisonPath =
        <(String?, String), List<UnifiedImportEntry>>{};
    for (final file in files) {
      filesByPath
          .putIfAbsent((file.familyGroup, file.path), () => []).add(file);
      filesByComparisonPath.putIfAbsent(
        (
          file.familyGroup,
          userVisibleExportPathComparisonKey(file.path),
        ),
        () => [],
      ).add(file);
    }
    final families = <(UnifiedImportEntry, UnifiedImportEntry)>[];
    final pairedCompanions = <UnifiedImportEntry>{};
    for (final audio in files) {
      if (audio.familyGroup == null) continue;
      if (!(audio.isAudio ??
          DirectoryFileKindClassifier.matches(
            audio.path,
            DirectoryFileKind.audio,
          ))) {
        continue;
      }
      final companionPath = '${audio.path}.txt';
      final audioCandidates = filesByPath[(audio.familyGroup, audio.path)];
      final audioComparisonCandidates = filesByComparisonPath[(
        audio.familyGroup,
        userVisibleExportPathComparisonKey(audio.path),
      )];
      final companionComparisonCandidates = filesByComparisonPath[(
        audio.familyGroup,
        userVisibleExportPathComparisonKey(companionPath),
      )];
      final companion = companionComparisonCandidates?.length == 1
          ? companionComparisonCandidates!.single
          : null;
      if (audioCandidates?.length == 1 &&
          audioComparisonCandidates?.length == 1 &&
          companionComparisonCandidates?.length == 1 &&
          companion != null &&
          companion.path.length == audio.path.length + 4 &&
          companion.path.startsWith(audio.path) &&
          companion.path.substring(audio.path.length).toLowerCase() == '.txt' &&
          companion != audio &&
          !pairedCompanions.contains(companion)) {
        families.add((audio, companion));
        pairedCompanions.add(companion);
        pairedFiles
          ..add(audio)
          ..add(companion);
      }
    }

    for (final family in families) {
      final audio = family.$1;
      final companion = family.$2;
      var familyProgressReported = false;
      void reportFamilyProgress() {
        if (familyProgressReported) return;
        familyProgressReported = true;
        completed += 2;
        onProgress?.call(completed - 1, total, audio.path);
        onProgress?.call(completed, total, companion.path);
      }

      if (cancelled || (shouldContinue != null && !shouldContinue())) {
        cancelled = true;
        break;
      }
      try {
        final audioBytes = audio.bytes ?? await audio.readBytes!();
        final companionBytes = companion.bytes ?? await companion.readBytes!();
        if (shouldContinue != null && !shouldContinue()) {
          cancelled = true;
          reportFamilyProgress();
          break;
        }
        final parent = p.posix.dirname(audio.path);
        if (parent != '.' && !actualFolders.containsKey(parent)) {
          throw StateError('Parent folder could not be imported');
        }
        final actualParent = actualFolders[parent] ?? normalizedDestination;
        final requestedAudio =
            p.posix.join(actualParent, p.posix.basename(audio.path));
        final actualAudio = await _writeAudioFamilyWithoutReplacement(
          store,
          requestedAudio,
          audioBytes,
          companionBytes,
          companionSuffix: companion.path.substring(audio.path.length),
          planned: planned[parent]!,
          occupied: await occupancy(actualParent),
          shouldContinue: shouldContinue,
        );
        importedFiles += 2;
        reportFamilyProgress();
        assert(actualAudio.isNotEmpty);
      } catch (error) {
        if (shouldContinue != null && !shouldContinue()) {
          cancelled = true;
          reportFamilyProgress();
        } else {
          failures
            ..add(UnifiedImportFailure(audio.path, error.toString()))
            ..add(UnifiedImportFailure(companion.path, error.toString()));
          reportFamilyProgress();
        }
      }
    }

    for (final entry in cancelled
        ? const <UnifiedImportEntry>[]
        : (files.where((file) => !pairedFiles.contains(file)).toList()
          ..sort((a, b) {
            final aAudio = a.isAudio ??
                DirectoryFileKindClassifier.matches(
                  a.path,
                  DirectoryFileKind.audio,
                );
            final bAudio = b.isAudio ??
                DirectoryFileKindClassifier.matches(
                  b.path,
                  DirectoryFileKind.audio,
                );
            return aAudio == bAudio ? 0 : (aAudio ? -1 : 1);
          }))) {
      if (shouldContinue != null && !shouldContinue()) {
        cancelled = true;
        break;
      }
      final path = _safePath(
        entry.path,
        allowEmpty: false,
        allowLongFileName: !entry.isFolder,
      );
      final parent = p.posix.dirname(path);
      if (parent != '.' && !actualFolders.containsKey(parent)) {
        failures.add(
          UnifiedImportFailure(path, 'Parent folder could not be imported'),
        );
        completed++;
        onProgress?.call(completed, total, path);
        continue;
      }
      final actualParent = actualFolders[parent] ?? normalizedDestination;
      final requestedPath = p.posix.join(actualParent, p.posix.basename(path));
      try {
        final bytes = entry.bytes ?? await entry.readBytes!();
        if (shouldContinue != null && !shouldContinue()) {
          cancelled = true;
          break;
        }
        if (entry.isAudio ??
            DirectoryFileKindClassifier.matches(
              entry.path,
              DirectoryFileKind.audio,
            )) {
          await _writeAudioFamilyWithoutReplacement(
            store,
            requestedPath,
            bytes,
            null,
            planned: planned[parent]!,
            occupied: await occupancy(actualParent),
            shouldContinue: shouldContinue,
          );
        } else {
          await _writeWithoutReplacement(
            store,
            requestedPath,
            bytes,
            shouldContinue: shouldContinue,
          );
        }
        importedFiles++;
      } catch (error) {
        if (shouldContinue != null && !shouldContinue()) {
          cancelled = true;
        } else {
          failures.add(UnifiedImportFailure(path, error.toString()));
        }
      } finally {
        completed++;
        onProgress?.call(completed, total, path);
      }
      if (cancelled) break;
    }
    return UnifiedImportResult(
      cancelled: cancelled,
      importedFiles: importedFiles,
      importedFolders: importedFolders,
      failures: failures,
    );
  }

  static Future<String> _createFolderWithoutReplacement(
    DirectoryStore store,
    String parent,
    String name, {
    bool Function()? shouldContinue,
  }) async {
    var suffix = 0;
    while (true) {
      final candidateName = _numberedName(name, suffix++);
      final candidate =
          parent.isEmpty ? candidateName : p.posix.join(parent, candidateName);
      try {
        return await DirectoryMode.change('files', candidate, candidate, () {
          if (shouldContinue != null && !shouldContinue()) {
            throw StateError('Import is no longer active');
          }
          return store.createFolder(candidate, exact: true);
        });
      } on DirectoryConflict {
        continue;
      }
    }
  }

  static Future<String> _writeWithoutReplacement(
    DirectoryStore store,
    String path,
    Uint8List bytes, {
    bool Function()? shouldContinue,
  }) async {
    final parent = p.posix.dirname(path);
    final name = p.posix.basename(path);
    var suffix = 0;
    while (true) {
      final base = _numberedName(name, suffix++);
      final candidate = parent == '.' ? base : p.posix.join(parent, base);
      try {
        await DirectoryMode.change('files', candidate, candidate, () {
          if (shouldContinue != null && !shouldContinue()) {
            throw StateError('Import is no longer active');
          }
          return store.writeStandalone(candidate, bytes, exact: true);
        });
        return candidate;
      } on DirectoryConflict {
        continue;
      }
    }
  }

  static Future<String> _writeAudioFamilyWithoutReplacement(
    DirectoryStore store,
    String audioPath,
    Uint8List audioBytes,
    Uint8List? companionBytes, {
    String companionSuffix = '.txt',
    required Map<String, int> planned,
    required Set<String> occupied,
    bool Function()? shouldContinue,
  }) async {
    final parent = p.posix.dirname(audioPath);
    final audioName = p.posix.basename(audioPath);
    final originalKey = userVisibleExportPathComparisonKey(audioName);
    bool taken(String key, String? ownKey) =>
        occupied.contains(key) || (planned[key] ?? 0) > (key == ownKey ? 1 : 0);
    for (var suffix = 0;; suffix++) {
      final candidateName = _numberedName(
        audioName,
        suffix,
        maxUtf8Bytes: companionBytes == null ? 255 : 251,
      );
      final key = userVisibleExportPathComparisonKey(candidateName);
      if (taken(key, originalKey) ||
          taken(
            '$key.txt',
            companionBytes == null ? null : '$originalKey.txt',
          )) {
        continue;
      }
      final candidateAudio =
          parent == '.' ? candidateName : p.posix.join(parent, candidateName);
      final candidateCompanion = '$candidateAudio$companionSuffix';
      try {
        final written = await DirectoryMode.change(
          'files',
          candidateAudio,
          candidateAudio,
          () async {
            if (shouldContinue != null && !shouldContinue()) {
              throw StateError('Import is no longer active');
            }
            final audioVersion = await store.writeCreatedWithVersion(
              candidateAudio,
              audioBytes,
              DateTime.now(),
              reserveCompanion: true,
            );
            try {
              if (shouldContinue != null && !shouldContinue()) {
                throw StateError('Import is no longer active');
              }
              if (companionBytes != null) {
                await store.writeCreatedWithVersion(
                  candidateCompanion,
                  companionBytes,
                  DateTime.now(),
                  expectedBytes: audioBytes,
                  expected: (source: candidateAudio, version: audioVersion),
                );
              }
            } catch (_) {
              try {
                await store.deleteFileIfVersion(candidateAudio, audioVersion,
                    expectedBytes: audioBytes);
              } on DirectoryEntryUnavailable {
                // A user replacement is preserved.
              }
              rethrow;
            }
            return candidateAudio;
          },
          companion: companionBytes == null
              ? null
              : (from: candidateCompanion, to: candidateCompanion),
        );
        occupied.add(key);
        if (companionBytes != null) occupied.add('$key.txt');
        return written;
      } on DirectoryConflict {
        // The cached listing is only a hint. Exact writes arbitrate races.
        occupied.add(key);
      }
    }
  }

  static String _numberedName(
    String name,
    int suffix, {
    int maxUtf8Bytes = 255,
  }) {
    if (suffix == 0 && utf8.encode(name).length <= maxUtf8Bytes) return name;
    final extension = p.posix.extension(name);
    final stem = extension.isEmpty
        ? name
        : name.substring(0, name.length - extension.length);
    final stemRunes = stem.runes.toList();
    final extensionRunes = extension.runes.toList();
    final number = suffix == 0 ? '' : ' ($suffix)';
    String candidate() =>
        '${String.fromCharCodes(stemRunes)}$number${String.fromCharCodes(extensionRunes)}';
    while (utf8.encode(candidate()).length > maxUtf8Bytes) {
      if (stemRunes.length > 1) {
        stemRunes.removeLast();
      } else if (extensionRunes.length > 1) {
        extensionRunes.removeLast();
      } else {
        break;
      }
    }
    return candidate();
  }

  static String _uniqueRootName(String requested, Set<String> reserved) {
    var suffix = 0;
    while (true) {
      final candidate = _numberedName(requested, suffix++);
      if (reserved.add(userVisibleExportPathComparisonKey(candidate))) {
        return candidate;
      }
    }
  }

  static Future<Map<String, String>> _resolveExportFolders(
    String destination,
    Iterable<String> files,
    Iterable<String> requestedFolders,
  ) async {
    final logicalFolders = <String>{};
    for (final folder in requestedFolders) {
      final segments = folder.split('/');
      for (var length = 1; length <= segments.length; length++) {
        logicalFolders.add(segments.take(length).join('/'));
      }
    }
    for (final file in files) {
      final segments = file.split('/');
      for (var length = 1; length < segments.length; length++) {
        logicalFolders.add(segments.take(length).join('/'));
      }
    }
    final children = <String, Set<String>>{};
    for (final path in [...logicalFolders, ...files]) {
      final parent = p.posix.dirname(path);
      children
          .putIfAbsent(parent, () => <String>{})
          .add(userVisibleExportPathComparisonKey(p.posix.basename(path)));
    }
    final sorted = logicalFolders.toList()
      ..sort((a, b) => a.split('/').length.compareTo(b.split('/').length));
    final actual = <String, String>{};
    for (final logical in sorted) {
      final parent = p.posix.dirname(logical);
      final actualParent = parent == '.' ? '' : actual[parent]!;
      final requestedName = p.posix.basename(logical);
      final siblings = children[parent]!;
      var suffix = 0;
      while (true) {
        final candidateName = _numberedName(requestedName, suffix++);
        final collidesWithPlannedSibling = candidateName != requestedName &&
            siblings.contains(
              userVisibleExportPathComparisonKey(candidateName),
            );
        final relative = actualParent.isEmpty
            ? candidateName
            : p.posix.join(actualParent, candidateName);
        final target = p.joinAll([destination, ...relative.split('/')]);
        final exists =
            await FileSystemEntity.type(target, followLinks: false) !=
                FileSystemEntityType.notFound;
        if (!collidesWithPlannedSibling && !exists) {
          siblings.add(userVisibleExportPathComparisonKey(candidateName));
          actual[logical] = relative;
          break;
        }
      }
    }
    return actual;
  }

  static String _safePath(
    String path, {
    required bool allowEmpty,
    bool allowLongFileName = false,
  }) {
    final normalized = path.replaceAll('\\', '/');
    if (normalized.isEmpty && allowEmpty) return '';
    final segments = normalized.split('/');
    if (segments.any(
      (segment) => segment.isEmpty || segment == '.' || segment == '..',
    )) {
      throw ArgumentError.value(path, 'path', 'Invalid import path');
    }
    if (!DirectoryStore.isValidPath(normalized)) {
      final fileName = segments.last;
      final parent = segments.take(segments.length - 1).join('/');
      final allowedLongFileName = allowLongFileName &&
          utf8.encode(fileName).length > 255 &&
          FolderPathUtils.validateEntryName(fileName) == null &&
          (parent.isEmpty || DirectoryStore.isValidPath(parent));
      if (!allowedLongFileName) {
        throw ArgumentError.value(path, 'path', 'Invalid import path');
      }
    }
    return segments.join('/');
  }

  static List<String> _minimalRoots(Iterable<String> paths) {
    final ordered = paths.map(p.normalize).toSet().toList()..sort();
    return ordered
        .where(
          (path) => !ordered.any(
            (parent) => parent != path && p.isWithin(parent, path),
          ),
        )
        .toList();
  }
}

/// Drop target that forwards bytes and relative paths to one import callback.
/// Desktop targets expose dropped paths for safe native traversal. The web
/// implementation forwards dropped files and directory entries from the
/// browser's file-system entry API.
class UnifiedFileDropTarget extends StatefulWidget {
  const UnifiedFileDropTarget({
    super.key,
    required this.child,
    required this.onDrop,
    this.enabled = true,
    this.onUnsupportedPlatform,
    this.captureDropHandler,
    this.onDropWithCancellation,
    this.captureDropHandlerWithCancellation,
    this.onDropError,
  });

  static bool get supportsSystemDrop =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.windows;

  /// Chooses a distinct visible name for each dropped directory root.
  static String uniqueDropRootName(String requested, Set<String> reserved) =>
      UnifiedFileExchange._uniqueRootName(requested, reserved);

  final Widget child;
  final Future<void> Function(List<UnifiedImportEntry> entries) onDrop;
  final bool enabled;
  final VoidCallback? onUnsupportedPlatform;
  final Future<void> Function(List<UnifiedImportEntry> entries) Function()?
      captureDropHandler;
  final Future<void> Function(
    List<UnifiedImportEntry> entries,
    bool Function() shouldContinue,
    List<String> collectionFailures,
  )? onDropWithCancellation;
  final Future<void> Function(
    List<UnifiedImportEntry> entries,
    bool Function() shouldContinue,
    List<String> collectionFailures,
  )
      Function()? captureDropHandlerWithCancellation;
  final ValueChanged<Object>? onDropError;

  @override
  State<UnifiedFileDropTarget> createState() => _UnifiedFileDropTargetState();
}

class _UnifiedFileDropTargetState extends State<UnifiedFileDropTarget> {
  bool _reportedUnsupported = false;
  int _dropEpoch = 0;

  @override
  void didUpdateWidget(covariant UnifiedFileDropTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) _dropEpoch++;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    if (kIsWeb) {
      return web_drop.buildUnifiedWebDropTarget(
        child: widget.child,
        onDrop: widget.onDrop,
        captureDropHandler: widget.captureDropHandler,
        onDropWithCancellation: widget.onDropWithCancellation,
        captureDropHandlerWithCancellation:
            widget.captureDropHandlerWithCancellation,
        onDropError: widget.onDropError,
        enabled: widget.enabled,
        uniqueRootName: UnifiedFileDropTarget.uniqueDropRootName,
      );
    }
    if (UnifiedFileDropTarget.supportsSystemDrop) {
      return DropTarget(
        child: widget.child,
        onDragDone: (details) => _handleDrop(details.files),
      );
    }
    if (!_reportedUnsupported) {
      _reportedUnsupported = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (widget.enabled) {
          widget.onUnsupportedPlatform?.call();
        } else {
          _reportedUnsupported = false;
        }
      });
    }
    return widget.child;
  }

  Future<void> _handleDrop(List<DropItem> dropped) async {
    final dropEpoch = _dropEpoch;
    bool isActive() => mounted && widget.enabled && _dropEpoch == dropEpoch;
    final bookmarks = <Uint8List>[];
    final deniedPaths = <String>{};
    final accessFailures = <String>[];
    try {
      final cancellationHandler =
          widget.captureDropHandlerWithCancellation?.call() ??
              widget.onDropWithCancellation;
      final handler = cancellationHandler == null
          ? widget.captureDropHandler?.call() ?? widget.onDrop
          : null;
      for (final item in dropped) {
        if (!isActive()) return;
        final bookmark = item.extraAppleBookmark;
        if (bookmark != null) {
          try {
            final accessed = await DesktopDrop.instance
                .startAccessingSecurityScopedResource(bookmark: bookmark);
            if (!accessed) {
              deniedPaths.add(item.path);
              accessFailures.add('${item.path}: Unable to access dropped item');
              continue;
            }
            bookmarks.add(bookmark);
          } catch (error) {
            deniedPaths.add(item.path);
            accessFailures.add('${item.path}: $error');
          }
          if (!isActive()) return;
        }
      }
      final collected = await UnifiedFileExchange.collectNativeDropEntries(
        dropped
            .where((item) => !deniedPaths.contains(item.path))
            .map((item) => item.path),
        shouldContinue: isActive,
      );
      final entries = collected.entries;
      if (!isActive()) return;
      final collectionFailures = [
        ...accessFailures,
        ...collected.failures.map(
          (failure) => failure.path.isEmpty
              ? failure.message
              : '${failure.path}: ${failure.message}',
        ),
      ];
      if (cancellationHandler != null) {
        await cancellationHandler(entries, isActive, collectionFailures);
      } else {
        if (collectionFailures.isNotEmpty) {
          _reportError(
            StateError(collectionFailures.join('\n')),
            shouldContinue: isActive,
          );
        }
        if (isActive()) await handler!(entries);
      }
    } catch (error) {
      _reportError(error, shouldContinue: isActive);
    } finally {
      for (final bookmark in bookmarks.reversed) {
        try {
          await DesktopDrop.instance.stopAccessingSecurityScopedResource(
            bookmark: bookmark,
          );
        } catch (error) {
          _reportError(error, shouldContinue: isActive);
        }
      }
    }
  }

  void _reportError(Object error, {bool Function()? shouldContinue}) {
    if (shouldContinue != null
        ? !shouldContinue()
        : !mounted || !widget.enabled) {
      return;
    }
    final callback = widget.onDropError;
    if (callback != null) {
      callback(error);
    } else {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          library: 'stroom unified file drop',
        ),
      );
    }
  }
}
