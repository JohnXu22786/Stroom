import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;

import '../catcatch/models/media_kind.dart';
import '../widgets/file_manager_utils.dart';
import '../utils/directory_store.dart';
import '../utils/directory_file_kind.dart';
import '../utils/file_record.dart';
import '../utils/folder_path_utils.dart';
import 'directory_mode.dart';

/// Produces disposable UI records directly from a library's current entries.
/// The root-relative filename doubles as the selection and playback key.
class DirectoryLibrary<T extends FileRecord> {
  static const _audioProbeCacheLimit = 512;
  static final LinkedHashMap<String, _AudioProbeCacheEntry> _audioProbeCache =
      LinkedHashMap<String, _AudioProbeCacheEntry>();
  static final LinkedHashMap<String, int> _audioProbeCacheCandidates =
      LinkedHashMap<String, int>();
  static int _audioProbeScanId = 0;
  static final Map<String, int> _activeAudioProbeCounts = {};
  static final Map<String, int> _audioProbeInvalidationEpochs = {};
  static Future<CatCatchMediaKind> Function(String path)?
      audioProbeOverrideForTesting;
  static void Function(String root)? beforeRecordsScanForTesting;
  // ignore: unused_field
  static final StreamSubscription<DirectoryStoreInvalidation>
      _audioCacheChanges = DirectoryStore.invalidations.listen((change) {
    _invalidateAudioProbeCacheForPath(
      change.root,
      change.path,
      recursive: true,
    );
  });

  DirectoryLibrary(this.root, this.fromMap);

  static void _ensureAudioCacheListener() {
    if (_audioCacheChanges.isPaused) _audioCacheChanges.resume();
  }

  static void _invalidateAudioProbeCacheForPath(
    String root,
    String path, {
    bool recursive = false,
  }) {
    final canonicalRoot = DirectoryMode.canonicalRoot(root);
    for (final scope in _activeAudioProbeCounts.keys) {
      final parts = scope.split('\u0000');
      if (parts.length != 2 || parts[0] != canonicalRoot) continue;
      final activePath = parts[1];
      if (path.isEmpty ||
          activePath == path ||
          (recursive && activePath.startsWith('$path/'))) {
        _audioProbeInvalidationEpochs[scope] =
            (_audioProbeInvalidationEpochs[scope] ?? 0) + 1;
      }
    }
    _audioProbeCache.removeWhere((key, _) {
      final parts = key.split('\u0000');
      if (parts.length != 4 || parts[0] != canonicalRoot) return false;
      final cachedPath = parts[2];
      return path.isEmpty ||
          cachedPath == path ||
          (recursive && cachedPath.startsWith('$path/'));
    });
    _audioProbeCacheCandidates.removeWhere((key, _) {
      final parts = key.split('\u0000');
      if (parts.length != 4 || parts[0] != canonicalRoot) return false;
      final cachedPath = parts[2];
      return path.isEmpty ||
          cachedPath == path ||
          (recursive && cachedPath.startsWith('$path/'));
    });
  }

  static int _beginAudioProbe(String scope) {
    _activeAudioProbeCounts.update(scope, (count) => count + 1,
        ifAbsent: () => 1);
    return _audioProbeInvalidationEpochs[scope] ?? 0;
  }

  static bool _audioProbeWasInvalidated(String scope, int epoch) =>
      (_audioProbeInvalidationEpochs[scope] ?? 0) != epoch;

  static void _endAudioProbe(String scope) {
    final count = _activeAudioProbeCounts[scope]!;
    if (count == 1) {
      _activeAudioProbeCounts.remove(scope);
      _audioProbeInvalidationEpochs.remove(scope);
    } else {
      _activeAudioProbeCounts[scope] = count - 1;
    }
  }

  final String root;
  final T Function(Map<String, dynamic>) fromMap;
  bool get _audio => root == 'tts_audio';
  DirectoryFileKind? get _kind => switch (root) {
        'pictures' => DirectoryFileKind.image,
        'videos' => DirectoryFileKind.video,
        'tts_audio' => DirectoryFileKind.audio,
        'texts' => DirectoryFileKind.text,
        _ => null,
      };
  Future<DirectoryStore> get store => DirectoryMode.store(root);

  // Keep companion and primary operations together within the app isolate.
  final _mutations = _SerialQueue();

  Future<R> _run<R>(Future<R> Function(DirectoryStore) operation) =>
      _mutations.run(() async => operation(await store));

  static String _child(String folder, String name) {
    if (FolderPathUtils.validateEntryName(name) != null) {
      throw ArgumentError.value(name);
    }
    return folder.isEmpty ? name : '$folder/$name';
  }

  static String _parent(String path) =>
      FolderPathUtils.getParentFolderPath(path);

  String pathFor(String folder, String name, String format) {
    final fileName = format.isEmpty ? name : '$name.$format';
    if (name.isEmpty || (_audio && fileName.toLowerCase().endsWith('.txt'))) {
      throw ArgumentError.value(name);
    }
    return _child(folder, fileName);
  }

  Future<Set<String>> folders() => _run((s) async {
        final result = <String>{};
        final pending = [''];
        while (pending.isNotEmpty) {
          final entries = await s.list(pending.removeLast());
          for (final entry in entries) {
            if (entry.isFolder) {
              result.add(entry.path);
              pending.add(entry.path);
            }
          }
        }
        return result;
      });

  /// Include orphaned companions when planning an audio batch. Never read
  /// their contents or keep a separate index.
  Future<Set<String>> companionPaths() => _run((s) async => {
        for (final path in (await s.scanFiles()).keys)
          if (path.toLowerCase().endsWith('.txt')) path
      });

  /// Returns audio-only files among the shared containers whose suffix alone
  /// is not enough to distinguish audio from video. Probes are limited to
  /// these five suffixes, and a missing or unrecognized native result keeps
  /// the extension-based video fallback.
  static Future<Set<String>> audioOnlySharedContainerPaths(
    DirectoryStore store,
    DirectorySnapshot snapshot,
  ) =>
      audioOnlySharedContainerPathsForPaths(store, snapshot.files.keys);

  static Future<Set<String>> audioOnlySharedContainerPathsForPaths(
    DirectoryStore store,
    Iterable<String> paths,
  ) async {
    if (kIsWeb) return {};
    _ensureAudioCacheListener();
    final scanId = ++_audioProbeScanId;
    const ambiguousExtensions = {'avi', 'flv', 'mov', 'mpeg', 'mpg'};
    final audioPaths = <String>{};
    for (final path in paths) {
      if (!ambiguousExtensions.contains(
        DirectoryFileKindClassifier.extension(path),
      )) {
        continue;
      }
      final scope = '${store.root}\u0000$path';
      final epoch = _beginAudioProbe(scope);
      try {
        final nativePath = await store.nativePath(path);
        if (nativePath == null) continue;
        final version = await store.nativeProbeVersion(nativePath);
        if (_audioProbeWasInvalidated(scope, epoch)) continue;
        final key = '${store.root}\u0000$nativePath\u0000$path\u0000$version';
        final cached = _audioProbeCache.remove(key);
        if (cached != null && store.canReuseNativeProbes) {
          if (_audioProbeWasInvalidated(scope, epoch)) continue;
          _audioProbeCacheCandidates.remove(key);
          _audioProbeCache[key] = cached.recordHit(scanId);
          if (cached.isAudio) audioPaths.add(path);
          continue;
        }
        final probe = audioProbeOverrideForTesting ?? catCatchMediaKindFromPath;
        final mediaKind = await probe(nativePath);
        final currentVersion = await store.nativeProbeVersion(nativePath);
        if (_audioProbeWasInvalidated(scope, epoch) ||
            currentVersion != version) {
          continue;
        }
        // Windows exposes creation time for FileStat.changed. In-place
        // edits can preserve all three fields while no watcher is active.
        // Inconclusive probes are retried and cannot affect candidate state.
        if (store.canReuseNativeProbes &&
            mediaKind != CatCatchMediaKind.other) {
          final candidateScanId = _audioProbeCacheCandidates[key];
          final repeatedCandidate =
              candidateScanId != null && candidateScanId < scanId;
          if (_audioProbeCache.length < _audioProbeCacheLimit) {
            _audioProbeCacheCandidates.remove(key);
            _audioProbeCache[key] = _AudioProbeCacheEntry(
              mediaKind == CatCatchMediaKind.audio,
              scanId,
            );
          } else if (repeatedCandidate) {
            // A candidate can replace only entries the current scan did not
            // use, so a large repeated listing cannot evict its hot prefix.
            final staleKeys = _audioProbeCache.entries
                .where((entry) => entry.value.lastUsedScanId != scanId);
            if (staleKeys.isNotEmpty) {
              _audioProbeCache.remove(staleKeys.first.key);
              _audioProbeCacheCandidates.remove(key);
              _audioProbeCache[key] = _AudioProbeCacheEntry(
                mediaKind == CatCatchMediaKind.audio,
                scanId,
              );
            } else {
              _audioProbeCacheCandidates[key] = scanId;
            }
          } else if (candidateScanId != scanId) {
            _audioProbeCacheCandidates[key] = scanId;
            if (_audioProbeCacheCandidates.length > _audioProbeCacheLimit) {
              // Preserve candidates seen in this scan until their next pass.
              final staleCandidate = _audioProbeCacheCandidates.entries
                  .where((entry) => entry.value != scanId)
                  .firstOrNull;
              if (staleCandidate != null) {
                _audioProbeCacheCandidates.remove(staleCandidate.key);
              } else {
                _audioProbeCacheCandidates.remove(key);
              }
            }
          }
        }
        if (mediaKind == CatCatchMediaKind.audio) {
          audioPaths.add(path);
        }
      } catch (_) {
        // Failed reads or probes are deliberately not cached.
        // A failed probe retains the established extension classification.
      } finally {
        _endAudioProbe(scope);
      }
    }
    return audioPaths;
  }

  Future<List<T>> records() => _run((s) async {
        beforeRecordsScanForTesting?.call(root);
        final files = await s.scanFiles();
        final kind = DirectoryMode.unified ? _kind : null;
        if (kind != null && kind != DirectoryFileKind.image) {
          final audioPaths = await _audioPathsFor(s, files.keys);
          return [
            for (final file in files.entries)
              if (_matchesKind(file.key, kind, audioPaths) &&
                  (kind != DirectoryFileKind.text ||
                      !DirectoryFileKindClassifier.isAudioCompanion(
                          file.key, audioPaths)))
                await _record(s, file.key, stat: file.value),
          ];
        }
        if (kind == null) {
          return [
            for (final file in files.entries)
              if (!_audio || !file.key.toLowerCase().endsWith('.txt'))
                await _record(s, file.key, stat: file.value),
          ];
        }
        return [
          for (final file in files.entries)
            if (DirectoryFileKindClassifier.matches(file.key, kind))
              await _record(s, file.key, stat: file.value),
        ];
      });

  static Future<Set<String>> _audioPathsFor(
    DirectoryStore store,
    Iterable<String> paths,
  ) async {
    final audioPaths = paths
        .where((path) =>
            DirectoryFileKindClassifier.matches(path, DirectoryFileKind.audio))
        .toSet();
    audioPaths.addAll(
      await audioOnlySharedContainerPathsForPaths(store, paths),
    );
    return audioPaths;
  }

  static bool _matchesKind(
    String path,
    DirectoryFileKind kind,
    Set<String> audioPaths,
  ) =>
      DirectoryFileKindClassifier.matches(
        path,
        kind,
        audioPaths: audioPaths,
      );

  Future<T> _record(DirectoryStore s, String path,
      {Uint8List? sourceText, DirectoryFileStat? stat}) async {
    stat ??= await s.stat(path);
    final ext = p.posix.extension(path);
    final timestamp = stat.modified.toIso8601String();
    return fromMap({
      'id': path,
      'name': p.posix.basenameWithoutExtension(path),
      'format': ext.isEmpty ? '' : ext.substring(1).toLowerCase(),
      'folder': _parent(path),
      'size': stat.size,
      if (_audio && ext.toLowerCase() == '.wav' && stat.size >= 44)
        'duration': await _wavSeconds(s, path, stat.size),
      'createdAt': timestamp,
      'modifiedAt': timestamp,
      if (sourceText != null)
        'sourceText': utf8.decode(sourceText, allowMalformed: true),
    });
  }

  // Derive duration from the file, including after an external move. Only
  // probe a bounded header. Unknown codecs and incomplete headers stay unset.
  static Future<int> _wavSeconds(
      DirectoryStore store, String path, int size) async {
    try {
      final header = ByteData.sublistView(await store.readPrefix(path, 4096));
      if (header.lengthInBytes < 44 ||
          header.getUint32(0) != 0x52494646 || // RIFF
          header.getUint32(8) != 0x57415645) return 0; // WAVE
      var rate = 0;
      for (var offset = 12; offset + 8 <= header.lengthInBytes;) {
        final tag = header.getUint32(offset);
        final length = header.getUint32(offset + 4, Endian.little);
        offset += 8;
        if (offset + length > size) return 0;
        if (tag == 0x666d7420 &&
            length >= 16 &&
            offset + 16 <= header.lengthInBytes) {
          final encoding = header.getUint16(offset, Endian.little);
          if (encoding != 1 && encoding != 3) return 0;
          rate = header.getUint32(offset + 8, Endian.little);
        } else if (tag == 0x64617461 && rate > 0) {
          return length ~/ rate;
        }
        offset += length + length % 2;
      }
    } catch (_) {
      // A missing or unreadable preview must not hide other recordings.
    }
    return 0;
  }

  /// A picker may outlive the entry shown in its list. Never hand bytes
  /// from a different file to a task, even when its name was reused.
  // Reads must not hold the publication queue. Two picker selections can
  // overlap, and an outstanding read must not block cancel, move or delete.
  Future<Uint8List?> readSelected(T record) async {
    try {
      final s = await store;
      if (await s.version(record.id) != record.fileVersion) return null;
      final bytes = await s.read(record.id);
      return await s.version(record.id) == record.fileVersion ? bytes : null;
    } on DirectoryEntryUnavailable {
      return null;
    }
  }

  /// Builds a current record from one path without scanning the library.
  Future<T?> recordAt(String path) async {
    try {
      final s = await store;
      final stat = await s.stat(path);
      if (DirectoryMode.unified &&
          _kind == DirectoryFileKind.text &&
          path.toLowerCase().endsWith('.txt')) {
        final audioPath = path.substring(0, path.length - 4);
        final audioPaths = await _audioPathsFor(s, [audioPath]);
        if (await _isAudioCompanion(path, audioPaths, directoryStore: s)) {
          return null;
        }
      }
      return await _record(s, path, stat: stat);
    } on DirectoryEntryUnavailable {
      return null;
    }
  }

  Future<Uint8List?> read(String path) async {
    try {
      return await (await store).read(path);
    } on DirectoryEntryUnavailable {
      return null;
    }
  }

  Future<String?> resolve(String path) async {
    try {
      return await (await store).nativePath(path) ?? '$root/$path';
    } on DirectoryEntryUnavailable {
      return null;
    }
  }

  Future<void> createFolder(String path) => _run((s) async {
        await s.createFolder(path, exact: true);
      });

  Future<void> ensureFolder(String path) => _run((s) async {
        var parent = '';
        if (path.isEmpty) return;
        for (final part in path.split('/')) {
          final target = _child(parent, part);
          if (!(await s.list(parent))
              .any((e) => e.path == target && e.isFolder)) {
            await s.createFolder(target, exact: true);
          }
          parent = target;
        }
      });

  Future<T> save(String folder, String name, String format, Uint8List bytes,
          {Uint8List? sourceText, bool exact = false}) =>
      _run((s) async {
        final requestedPath = pathFor(folder, name, format);
        late final String path;
        String? version;
        if (!_audio) {
          path = DirectoryMode.unified && _kind == DirectoryFileKind.text
              ? await s.writeStandalone(requestedPath, bytes, exact: exact)
              : await s.write(requestedPath, bytes, exact: exact);
        } else if (exact) {
          path = requestedPath;
          version = await s.writeCreatedWithVersion(
            path,
            bytes,
            DateTime.now(),
            reserveCompanion: true,
          );
        } else {
          final created = await s.writeAvailableWithVersion(
            requestedPath,
            bytes,
            DateTime.now(),
            reserveCompanion: true,
          );
          path = created.path;
          version = created.version;
        }
        try {
          final result =
              await _record(s, path, sourceText: _audio ? sourceText : null);
          if (_audio) {
            if (sourceText != null) {
              await s.writeCreatedWithVersion(
                '$path.txt',
                sourceText,
                DateTime.now(),
                expectedBytes: bytes,
                expected: (source: path, version: version!),
              );
            } else {
              await _checkCompanionDestination(s, path);
            }
          }
          return result;
        } catch (_) {
          if (version == null) {
            await s.delete(path, fileOnly: true);
          } else {
            try {
              await s.deleteFileIfVersion(path, version, expectedBytes: bytes);
            } on DirectoryEntryUnavailable {
              // A user replacement is preserved.
            }
          }
          rethrow;
        }
      });

  // Task titles may be generated from arbitrary user text. Reserve space
  // for the extension, collision number and an optional audio companion.
  String outputName(String title, String format) {
    var stem =
        sanitizeFileName(title.replaceAll(RegExp(r'[\x00-\x1f]'), '_').trim());
    while (stem.isNotEmpty && utf8.encode('$stem.$format.txt').length > 255) {
      stem = String.fromCharCodes(stem.runes.toList()..removeLast());
    }
    stem = utf8.decode(utf8.encode(stem));
    return stem.isEmpty || !DirectoryStore.isValidPath('$stem.$format')
        ? 'Output'
        : stem;
  }

  // The source text can be edited independently during synthesis. An
  // absent companion is also part of the selected state.
  Future<String> replacementVersion(T record) => _run((s) async {
        if (await s.version(record.id) != record.fileVersion) {
          throw DirectoryEntryUnavailable(record.id);
        }
        final sourcePath = await _companionPath(s, record.id);
        final source = sourcePath == null ? '' : await s.version(sourcePath);
        return '${record.fileVersion}|$source';
      });

  /// Replaces one TTS recording and its optional source text in place.
  ///
  /// The captured versions describe the complete pair. Each write is
  /// conditional, and a later failure restores only versions this operation
  /// published, so a concurrent external replacement is left alone.
  Future<
      ({
        String version,
        Future<void> Function() rollback,
      })> replaceAudioOutput(
    String path,
    String expectedVersion,
    Uint8List bytes,
    Uint8List sourceText,
  ) =>
      _run((s) async {
        if (!_audio) throw StateError('Audio replacement requires tts_audio');
        final previousAudioVersion = await s.version(path);
        final previousSourcePath = await _companionPath(s, path);
        final hasSource = previousSourcePath != null;
        final previousSourceVersion =
            hasSource ? await s.version(previousSourcePath) : '';
        if ('$previousAudioVersion|$previousSourceVersion' != expectedVersion) {
          throw DirectoryEntryUnavailable(path);
        }

        final previousAudio = await s.read(path);
        final previousSource =
            hasSource ? await s.read(previousSourcePath) : null;
        String? writtenAudioVersion;
        String? writtenSourceVersion;

        Future<void> rollback() async {
          final sourceVersion = writtenSourceVersion;
          if (sourceVersion != null) {
            if (hasSource && previousSource != null) {
              try {
                await s.edit(
                  previousSourcePath!,
                  previousSource,
                  source: previousSourcePath,
                  before: sourceVersion,
                  prepare: (_) async {},
                  expectedBytes: sourceText,
                );
              } on DirectoryEntryUnavailable {
                // Preserve a user replacement made after publication.
              }
            } else {
              try {
                await s.deleteFileIfVersion(
                  previousSourcePath!,
                  sourceVersion,
                  expectedBytes: sourceText,
                );
              } on DirectoryEntryUnavailable {
                // Preserve a user replacement made after publication.
              }
            }
          }
          final audioVersion = writtenAudioVersion;
          if (audioVersion != null) {
            try {
              await s.edit(
                path,
                previousAudio,
                source: path,
                before: audioVersion,
                prepare: (_) async {},
                expectedBytes: bytes,
              );
            } on DirectoryEntryUnavailable {
              // Preserve a user replacement made after publication.
            }
          }
        }

        try {
          await s.edit(
            path,
            bytes,
            source: path,
            before: previousAudioVersion,
            prepare: (version) async => writtenAudioVersion = version,
            expectedBytes: previousAudio,
          );
          if (hasSource) {
            await s.edit(
              previousSourcePath!,
              sourceText,
              source: previousSourcePath,
              before: previousSourceVersion,
              prepare: (version) async => writtenSourceVersion = version,
              expectedBytes: previousSource!,
              guardPath: path,
              guardVersion: writtenAudioVersion!,
              guardBytes: bytes,
            );
          } else {
            try {
              writtenSourceVersion = await s.writeCreatedWithVersion(
                '$path.txt',
                sourceText,
                DateTime.now(),
                expectedBytes: bytes,
                expected: (source: path, version: writtenAudioVersion!),
              );
            } on DirectoryConflict {
              throw DirectoryEntryUnavailable('$path.txt');
            }
          }
          await _record(s, path, sourceText: sourceText);
          return (
            version: await s.version(path),
            rollback: rollback,
          );
        } catch (_) {
          await rollback();
          rethrow;
        }
      });

  Future<({T record, String path, String? sourceVersion})> saveOutput(
      String Function() folder, String title, String format, Uint8List bytes,
      {Uint8List? sourceText, Future<void> Function()? afterWrite}) async {
    final record = await DirectoryMode.output(() => save(
        folder(), outputName(title, format), format, bytes,
        sourceText: sourceText));
    String? sourceVersion;
    try {
      if (_audio && sourceText != null)
        sourceVersion = await (await store).version('${record.id}.txt');
      await afterWrite?.call();
      final path = await resolve(record.id);
      if (path == null) throw DirectoryEntryUnavailable(record.id);
      return (record: record, path: path, sourceVersion: sourceVersion);
    } catch (_) {
      await discard(record, sourceVersion: sourceVersion);
      rethrow;
    }
  }

  // Never clean up a different file occupying a cancelled output's old path.
  Future<void> discard(T record, {String? sourceVersion}) async {
    try {
      await delete(record.id, expected: record, sourceVersion: sourceVersion);
    } on DirectoryEntryUnavailable {
      return;
    }
  }

  Future<T> importNativeFile(String source, String folder, String title,
          String format, bool Function() cancelled) =>
      _run((s) async {
        late Future<void> Function() rollback;
        final target = await s.importNativeFile(source,
            pathFor(folder, outputName(title, format), format), cancelled,
            reserveCompanion: _audio,
            onRollback: (cleanup) => rollback = cleanup);
        try {
          if (_audio) await _checkCompanionDestination(s, target);
          return await _record(s, target);
        } catch (_) {
          await rollback();
          rethrow;
        }
      });

  Future<String> sourceVersion(String path, {String? companionPath}) =>
      _run((s) async {
        if (companionPath != null) {
          _validateCompanionPath(path, companionPath);
          if (await _companionPath(s, path) != companionPath) {
            throw DirectoryEntryUnavailable(companionPath);
          }
          return await s.version(companionPath);
        }
        final resolved = await _companionPath(s, path);
        return resolved == null ? '' : await s.version(resolved);
      });

  /// Resolves only a sidecar whose primary path matches exactly. The suffix
  /// is case-insensitive because native filesystems can preserve `.TXT`.
  Future<String?> sourcePath(String path, {String? companionPath}) =>
      _run((s) async {
        if (companionPath != null) {
          _validateCompanionPath(path, companionPath);
          if (await _companionPath(s, path) != companionPath) {
            throw DirectoryEntryUnavailable(companionPath);
          }
          return companionPath;
        }
        return _companionPath(s, path);
      });

  Future<void> saveSourceText(String path, String text,
          {String? expectedVersion,
          String? expectedSource,
          String? companionPath,
          void Function(String)? onSaved}) =>
      _run((s) async {
        await s.nativePath(path);
        final sourcePath =
            companionPath ?? await _companionPath(s, path) ?? '$path.txt';
        if (companionPath != null) {
          _validateCompanionPath(path, companionPath);
          if (await _companionPath(s, path) != companionPath) {
            throw DirectoryEntryUnavailable(companionPath);
          }
        }
        final primaryVersion = await s.version(path);
        if (expectedVersion != null && primaryVersion != expectedVersion)
          throw DirectoryEntryUnavailable(path);
        final primaryFingerprint = await s.fingerprint(path);
        final exists = await _statExists(s, sourcePath);
        final oldBytes = exists ? await s.read(sourcePath) : null;
        final oldVersion = exists ? await s.version(sourcePath) : '';
        if (expectedSource != null && oldVersion != expectedSource)
          throw DirectoryEntryUnavailable(sourcePath);
        final bytes = Uint8List.fromList(utf8.encode(text));
        if (exists) {
          await s.edit(
            sourcePath,
            bytes,
            source: sourcePath,
            before: oldVersion,
            expectedBytes: oldBytes,
            guardPath: path,
            guardVersion: primaryVersion,
            guardFingerprint: primaryFingerprint,
            prepare: (_) async {},
          );
        } else {
          try {
            await s.writeCreatedWithVersion(
              sourcePath,
              bytes,
              DateTime.now(),
              expectedFingerprint: primaryFingerprint,
              expected: (source: path, version: primaryVersion),
            );
          } on DirectoryConflict {
            throw DirectoryEntryUnavailable(sourcePath);
          }
        }
        if (onSaved != null) onSaved(await s.version(sourcePath));
      });

  Future<bool> _statExists(DirectoryStore s, String path) async {
    try {
      await s.stat(path);
      return true;
    } on DirectoryEntryUnavailable {
      return false;
    }
  }

  void _validateCompanionPath(String path, String companionPath) {
    if (companionPath.length != path.length + 4 ||
        !companionPath.startsWith(path) ||
        companionPath.substring(path.length).toLowerCase() != '.txt') {
      throw DirectoryEntryUnavailable(companionPath);
    }
  }

  Future<T> replace(
      String source, String folder, String name, String format, Uint8List bytes,
      {String? expectedVersion}) async {
    final original = p.posix.extension(source).replaceFirst('.', '');
    final target = pathFor(folder, name,
        format.toLowerCase() == original.toLowerCase() ? original : format);
    final edit = root == 'texts' ? DirectoryMode.prepareTextEdit : null;
    Future<T> commit() => _run((s) async {
          final old = edit != null || expectedVersion != null
              ? await s.version(source)
              : null;
          if (expectedVersion != null && old != expectedVersion)
            throw DirectoryEntryUnavailable(source);
          if (edit != null && old != null) {
            await s.edit(target, bytes,
                source: source,
                before: old,
                prepare: (next) => edit(target, old, next));
          } else {
            await s.write(target, bytes,
                replace: target == source, exact: true);
          }
          if (target != source) {
            try {
              final replacement = await _record(s, target);
              await s.delete(source, fileOnly: true);
              return replacement;
            } catch (_) {
              await s.delete(target, fileOnly: true);
              rethrow;
            }
          }
          // The in-place write is already committed. A fresh scan will restore
          // the precise timestamp if metadata is temporarily unavailable.
          DirectoryFileStat stat;
          try {
            stat = await s.stat(source);
          } catch (_) {
            stat = (size: bytes.length, modified: DateTime.now());
          }
          return _record(s, source, stat: stat);
        });
    return source == target && edit == null
        ? commit()
        : DirectoryMode.change(root, source, target, commit);
  }

  Future<String?> _companionPath(DirectoryStore s, String path) async {
    if (!_audio) return null;
    final matches = (await s.list(_parent(path)))
        .where((entry) =>
            !entry.isFolder &&
            entry.path.length == path.length + 4 &&
            entry.path.startsWith(path) &&
            entry.path.substring(path.length).toLowerCase() == '.txt')
        .map((entry) => entry.path)
        .toList();
    if (matches.length > 1) throw DirectoryEntryUnavailable('$path.txt');
    return matches.isEmpty ? null : matches.single;
  }

  Future<bool> _hasCompanion(DirectoryStore s, String path) async =>
      await _companionPath(s, path) != null;

  Future<void> _checkCompanionDestination(DirectoryStore s, String path) async {
    final key = directoryPathKey('$path.txt');
    if ((await s.list(_parent(path)))
        .any((e) => directoryPathKey(e.path) == key)) {
      throw DirectoryConflict('$path.txt');
    }
  }

  Future<void> renameFile(String source, String name, {String? format}) async {
    final ext = p.posix.extension(source);
    final original = ext.replaceFirst('.', '');
    final suffix = format == null ||
            format.isEmpty ||
            format.toLowerCase() == original.toLowerCase()
        ? original
        : format;
    return _transfer(source, pathFor(_parent(source), name, suffix));
  }

  Future<void> moveFile(String source, String folder) =>
      _transfer(source, _child(folder, p.posix.basename(source)));

  Future<void> copyFile(String source, String folder, [String? name]) async =>
      _transfer(
          source,
          pathFor(folder, name ?? p.posix.basenameWithoutExtension(source),
              p.posix.extension(source).replaceFirst('.', '')),
          copy: true);

  Future<void> renameFolder(String source, String name) =>
      _transfer(source, _child(_parent(source), name), folder: true);

  Future<void> moveFolder(String source, String parent, {bool copy = false}) =>
      _transfer(source, _child(parent, p.posix.basename(source)),
          folder: true, copy: copy);

  Future<void> _transfer(String source, String target,
      {bool folder = false, bool copy = false}) async {
    if (!copy && source == target) return;
    Future<void> transfer() => _run((s) async {
          final companionPath =
              !folder ? await _companionPath(s, source) : null;
          final companion = companionPath != null;
          if (_audio && !folder && !copy) {
            await s.checkRestorable(source);
            if (companion) await s.checkRestorable(companionPath);
            if (companion && !DirectoryStore.isValidPath('$target.txt')) {
              throw ArgumentError.value(target);
            }
            await _checkCompanionDestination(s, target);
          }
          final actual = copy
              ? await s.copy(source, target, folder: folder)
              : await s.move(source, target, folder: folder);
          try {
            if (companion) {
              final targetCompanion =
                  '$actual${companionPath.substring(source.length)}';
              if (copy) {
                await s.copy(companionPath, targetCompanion,
                    folder: false, exact: true);
              } else {
                await s.move(companionPath, targetCompanion, folder: false);
              }
            } else if (_audio && !folder) {
              await _checkCompanionDestination(s, actual);
            }
          } catch (_) {
            if (copy) {
              await s.delete(actual, fileOnly: true);
            } else {
              await s.move(actual, source, folder: false);
            }
            rethrow;
          }
        });
    if (copy) return transfer();
    return DirectoryMode.change(root, source, target, transfer);
  }

  Future<void> delete(String path,
      {bool folder = false,
      T? expected,
      String? version,
      String? sourceVersion,
      Set<String>? audioPaths}) async {
    var effectiveAudioPaths = audioPaths;
    if (DirectoryMode.unified &&
        !folder &&
        _kind != null &&
        effectiveAudioPaths == null) {
      final s = await store;
      effectiveAudioPaths = await _audioPathsFor(
        s,
        (await s.scanSnapshot()).files.keys,
      );
    }
    final resolvedAudioPaths = effectiveAudioPaths ?? const <String>{};
    if (DirectoryMode.unified && !folder && _kind != null) {
      if (!_matchesKind(path, _kind!, resolvedAudioPaths) ||
          (_kind == DirectoryFileKind.text &&
              await _isAudioCompanion(path, resolvedAudioPaths))) {
        throw DirectoryEntryUnavailable(path);
      }
    }
    if (DirectoryMode.unified && folder && _kind != null) {
      await _deleteProjectedFolder(path, _kind!, effectiveAudioPaths);
      return;
    }
    Future<void> remove() => _run((s) async {
          if (version != null &&
              await s.version(path) != version.split('|').first)
            throw DirectoryEntryUnavailable(path);
          if (expected != null) {
            final stat = await s.stat(path);
            if (stat.modified != expected.modifiedAt ||
                stat.size != expected.size)
              throw DirectoryEntryUnavailable(path);
          }
          // Remove the small companion first. If the primary cannot be removed,
          // restore its source without overwriting an intervening external write.
          Uint8List? text;
          late DateTime modified;
          final companionPath = !folder ? await _companionPath(s, path) : null;
          final companion = companionPath != null;
          if (_audio && (version != null || expected != null)) {
            final wanted = version == null
                ? sourceVersion
                : version.split('|').elementAtOrNull(1);
            final actual = companion ? await s.version(companionPath) : null;
            if ((wanted ?? '') != (actual ?? ''))
              throw DirectoryEntryUnavailable(path);
          }
          if (companion) {
            await s.nativePath(path);
            await s.checkRestorable(companionPath);
            modified = (await s.stat(companionPath)).modified;
            text = await s.read(companionPath);
            await s.delete(companionPath, fileOnly: true);
          }
          try {
            await s.delete(path, fileOnly: !folder, folderOnly: folder);
          } catch (_) {
            if (text != null) await s.restore(companionPath!, text, modified);
            rethrow;
          }
        });
    // A cancelled output was never published to a task.
    if (expected != null) return DirectoryMode.output(remove);
    return DirectoryMode.change(root, path, null, remove);
  }

  Future<bool> _isAudioCompanion(
    String path,
    Set<String> audioPaths, {
    DirectoryStore? directoryStore,
  }) async {
    if (!path.toLowerCase().endsWith('.txt')) return false;
    final audioPath = path.substring(0, path.length - 4);
    if (!DirectoryFileKindClassifier.matches(
      audioPath,
      DirectoryFileKind.audio,
      audioPaths: audioPaths,
    )) {
      return false;
    }
    try {
      await (directoryStore ?? await store).stat(audioPath);
      return true;
    } on DirectoryEntryUnavailable {
      return false;
    }
  }

  /// Removes only this typed projection from a shared folder tree. Other file
  /// kinds keep their files and any directories that still contain them.
  Future<void> _deleteProjectedFolder(
    String path,
    DirectoryFileKind kind,
    Set<String>? suppliedAudioPaths,
  ) async {
    final s = await store;
    final folders = <String>[];
    final pending = <String>[path];
    final snapshot = await s.scanSnapshot();
    final files = snapshot.files;
    final audioPaths = suppliedAudioPaths ??
        (kind != DirectoryFileKind.image
            ? await _audioPathsFor(s, files.keys)
            : <String>{});
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      folders.add(current);
      for (final entry in await s.list(current)) {
        if (entry.isFolder) pending.add(entry.path);
      }
    }
    final prefix = '$path/';
    for (final file in files.keys.where((file) => file.startsWith(prefix))) {
      if (!_matchesKind(file, kind, audioPaths) ||
          (kind == DirectoryFileKind.text &&
              DirectoryFileKindClassifier.isAudioCompanion(file, audioPaths))) {
        continue;
      }
      await delete(file, audioPaths: audioPaths);
    }
    folders.sort((a, b) => b.length.compareTo(a.length));
    for (final candidate in folders) {
      if ((await s.list(candidate)).isEmpty) {
        await DirectoryMode.change(root, candidate, null, () async {
          await _run((store) async {
            await store.delete(candidate, folderOnly: true);
          });
        });
      }
    }
  }

  Future<void> deleteFiles(List<String> paths) async {
    for (final path in paths.toSet()) {
      await delete(path);
    }
  }
}

class _AudioProbeCacheEntry {
  const _AudioProbeCacheEntry(this.isAudio, this.lastUsedScanId);

  final bool isAudio;
  final int lastUsedScanId;

  _AudioProbeCacheEntry recordHit(int scanId) =>
      _AudioProbeCacheEntry(isAudio, scanId);
}

class _SerialQueue {
  Future<void>? _pending;
  Future<R> run<R>(Future<R> Function() operation) async {
    final previous = _pending;
    final done = Completer<void>();
    _pending = done.future;
    try {
      if (previous != null) await previous;
      return await operation();
    } finally {
      if (identical(_pending, done.future)) _pending = null;
      done.complete();
    }
  }
}
