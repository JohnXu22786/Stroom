import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:idb_shim/idb_shim.dart';
import 'package:path/path.dart' as p;
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../catcatch/models/media_kind.dart';
import 'atomic_file_platform_stub.dart'
    if (dart.library.ffi) 'atomic_file_platform_ffi.dart' as atomic_platform;
import 'directory_file_kind.dart';
import 'folder_path_utils.dart';
import 'directory_file_publish_stub.dart'
    if (dart.library.ffi) 'directory_file_publish_native.dart'
    as native_publish;
import 'web_file_store_blob_stub.dart'
    if (dart.library.js_interop) 'web_file_store_blob_web.dart' as blobs;

part 'directory_mutation.dart';

typedef DirectoryFileStat = ({int size, DateTime modified});
typedef DirectorySnapshot = ({
  Map<String, DirectoryFileStat> files,
  Set<String> folders,
});

class _DirectoryDigestSink implements Sink<crypto.Digest> {
  crypto.Digest? digest;
  @override
  void add(crypto.Digest value) => digest = value;
  @override
  void close() {}
}

/// Mutable traversal state for one bounded metadata snapshot pass.
class DirectorySnapshotScanCursor {
  DirectorySnapshotScanCursor._() : _pendingFolders = [''];

  final List<String> _pendingFolders;
  final Map<String, DirectoryFileStat> _files = {};
  final Set<String> _folders = {};
  String? _currentFolder;
  String? _webAfterKey;
  StreamIterator<FileSystemEntity>? _nativeChildren;

  Future<void> dispose() async {
    final children = _nativeChildren;
    _nativeChildren = null;
    await children?.cancel();
  }
}

class DirectorySnapshotPage {
  const DirectorySnapshotPage({required this.snapshot, required this.cursor});

  final DirectorySnapshot snapshot;
  final DirectorySnapshotScanCursor? cursor;
}

typedef DirectoryEntry = ({String path, bool isFolder});
typedef DirectoryStoreInvalidation = ({String root, String path});

const _folderOwnershipPrefix = '.stroom-tmp-unified-owner-';

// Fold both capital and lower-case forms such as ẞ and ß before comparison.
String directoryPathKey(String path) => path.toLowerCase().toUpperCase();

class DirectoryEntryUnavailable extends StateError {
  DirectoryEntryUnavailable(super.message);
}

class DirectoryFileTooLarge implements Exception {
  const DirectoryFileTooLarge(this.limit);
  final int limit;
}

class DirectoryConflict implements Exception {
  const DirectoryConflict(this.path);
  final String path;

  @override
  String toString() => 'Destination already exists: $path';
}

/// One library. Callers retain the actual path returned by each addition.
class DirectoryStore {
  static final _invalidations =
      StreamController<DirectoryStoreInvalidation>.broadcast(sync: true);
  static Stream<DirectoryStoreInvalidation> get invalidations =>
      _invalidations.stream;

  DirectoryStore.native(this.root, {required String documentsPath})
      : _directory = p.join(documentsPath, root),
        _database = null {
    _validateRoot();
    if (!p.isAbsolute(documentsPath)) throw ArgumentError.value(documentsPath);
  }

  /// Staging stays beside the live root so publication uses same-filesystem
  /// directory renames. The caller owns this reserved directory.
  DirectoryStore.nativeStaging(
    this.root, {
    required String documentsPath,
    required String stagingName,
  })  : _directory = p.join(documentsPath, stagingName),
        _database = null {
    _validateRoot();
    if (!p.isAbsolute(documentsPath) ||
        !stagingName.startsWith('.stroom-tmp-migration-') ||
        stagingName.contains('/') ||
        stagingName.contains('\\')) {
      throw ArgumentError.value(stagingName, 'stagingName');
    }
  }

  DirectoryStore.web(this.root, {String databaseName = 'stroom_directories'})
      : _directory = null,
        _database = databaseName {
    _validateRoot();
  }

  final String root;
  final String? _directory;
  final String? _database;

  static final _watchedDirectories = <String, int>{};

  // Windows exposes creation time instead of change time. Only reuse
  // probe results there while the same physical directory is watched.
  bool get canReuseNativeProbes =>
      !Platform.isWindows || _watchedDirectories.containsKey(_directory);

  void Function()? acquirePublicationGuard(String path) =>
      Platform.isWindows ? atomic_platform.guardWindowsFile(path) : null;

  Stream<FileSystemEvent> _trackWindowsWatch(
      String directory, Stream<FileSystemEvent> events) async* {
    _invalidations.add((root: root, path: ''));
    _watchedDirectories.update(directory, (count) => count + 1,
        ifAbsent: () => 1);
    try {
      yield* events.handleError((Object error, StackTrace stack) {
        _invalidations.add((root: root, path: ''));
        Error.throwWithStackTrace(error, stack);
      });
    } finally {
      final remaining = _watchedDirectories[directory]! - 1;
      if (remaining == 0) {
        _watchedDirectories.remove(directory);
        _invalidations.add((root: root, path: ''));
      } else {
        _watchedDirectories[directory] = remaining;
      }
    }
  }

  /// Watches changes below this library root on native filesystems. Web
  /// storage has no reliable external watcher and returns null.
  Stream<FileSystemEvent>? watch() {
    final directory = _directory;
    if (directory == null) return null;
    try {
      final events = Directory(directory).watch(recursive: true).map((event) {
        void invalidate(String? absolute) {
          final relative = absolute != null && p.isWithin(directory, absolute)
              ? p.split(p.relative(absolute, from: directory)).join('/')
              : '';
          _invalidations.add((root: root, path: relative));
        }

        invalidate(event.path);
        if (event is FileSystemMoveEvent) invalidate(event.destination);
        return event;
      });
      return Platform.isWindows
          ? _trackWindowsWatch(directory, events)
          : events;
    } on FileSystemException {
      return null;
    }
  }

  static bool isValidPath(String path) =>
      path.split('/').every(_Session._valid);

  void _validateRoot() {
    if (!const {
      'pictures',
      'videos',
      'texts',
      'tts_audio',
      'files',
      'attachments',
    }.contains(root)) {
      throw ArgumentError.value(root);
    }
  }

  /// When [matchingSize] is supplied, keep folders for traversal but omit
  /// unrelated files before the caller opens any candidates.
  Future<List<DirectoryEntry>> list([String folder = '', int? matchingSize]) =>
      _run((s) async {
        if (folder.isNotEmpty) await s.require(folder, folder: true);
        final entries = await s.children(folder);
        return [
          for (final e in entries.entries)
            if (e.value == _Kind.folder ||
                (e.value == _Kind.file &&
                    (matchingSize == null ||
                        await s.fileSize(e.key) == matchingSize)))
              (path: e.key, isFolder: e.value == _Kind.folder),
        ];
      });

  /// Keep all spellings for media probes without walking unrelated files
  /// again for every selected movie or standalone note.
  Future<List<String>> matchingFiles(String path) => _run((s) async {
        final parent = _parent(path);
        if (parent.isNotEmpty) await s.require(parent, folder: true);
        final index = await s.siblings(parent);
        return [
          for (final name
              in index.aliases[directoryPathKey(path)] ?? const <String>[])
            if (index.entries[name] == _Kind.file) name,
        ];
      });

  /// A case-distinct sibling, even a link excluded from list(), would
  /// prevent exact restoration if the other half of an audio operation fails.
  Future<void> checkRestorable(String path) => _run((s) async {
        await s.require(path, folder: false);
        final parent = FolderPathUtils.getParentFolderPath(path);
        final key = directoryPathKey(path);
        if ((await s.children(parent))
            .keys
            .any((name) => name != path && directoryPathKey(name) == key)) {
          throw DirectoryConflict(path);
        }
      });

  Future<String> createFolder(
    String path, {
    bool exact = false,
    String? webReceiptKey,
    Future<Uint8List> Function(String targetPath)? webReceipt,
    String? ownershipToken,
  }) =>
      _run((s) async {
        final target = await s.destination(path, folder: true, exact: exact);
        if (s.web != null) {
          if (webReceiptKey != null && webReceipt != null) {
            await s.web!.add(true, '$root/$target/');
            if (ownershipToken != null) {
              await s.web!.add(
                true,
                '$root/$target/$_folderOwnershipPrefix$ownershipToken/',
              );
            }
            await s.web!.put(await webReceipt(target), webReceiptKey);
          } else {
            await s.web!.put(true, '$root/$target/');
          }
        } else {
          if (ownershipToken == null) {
            await Directory(s.local(target)).create();
          } else {
            final staged = Directory(
              p.join(
                p.dirname(s.local(target)),
                '.stroom-tmp-folder-stage-$ownershipToken',
              ),
            );
            native_publish.createDirectoryWithoutReplacement(staged.path);
            final owner = Directory(
              p.join(staged.path, '$_folderOwnershipPrefix$ownershipToken'),
            );
            native_publish.createDirectoryWithoutReplacement(owner.path);
            native_publish.moveDirectoryWithoutReplacement(
              staged.path,
              s.local(target),
            );
          }
        }
        return target;
      }, write: true, changedPath: path);

  Future<void> clearFolderOwnership(String path, String ownershipToken) =>
      _run((s) async {
        if (s.web != null) {
          final marker = '$root/$path/$_folderOwnershipPrefix$ownershipToken/';
          if (await s.web!.count(marker) != 0) {
            await s.web!.delete(marker);
          }
          return;
        }
        final parent = FolderPathUtils.getParentFolderPath(path);
        if (parent.isNotEmpty) {
          try {
            await s.require(parent, folder: true);
          } on DirectoryEntryUnavailable {
            return;
          }
        }
        if (FileSystemEntity.typeSync(s.local(path), followLinks: false) !=
            FileSystemEntityType.directory) {
          return;
        }
        final owner = Directory(
          p.join(s.local(path), '$_folderOwnershipPrefix$ownershipToken'),
        );
        if (FileSystemEntity.typeSync(owner.path, followLinks: false) ==
            FileSystemEntityType.directory) {
          try {
            await owner.delete();
          } on FileSystemException {
            // Preserve any unrelated content added to the private marker dir.
          }
        }
      }, write: true, changedPath: path);

  Future<String?> folderOwnershipToken(String path) => _run((s) async {
        if (s.web != null) {
          final prefix = '$root/$path/';
          final candidates = <String>[];
          for (final key in await s.keys(prefix)) {
            if (key == prefix || !key.endsWith('/')) continue;
            final child = key.substring(prefix.length, key.length - 1);
            if (!child.contains('/') &&
                child.startsWith(_folderOwnershipPrefix)) {
              candidates.add(child.substring(_folderOwnershipPrefix.length));
            }
          }
          return candidates.length == 1 ? candidates.single : null;
        }
        try {
          await s.require(path, folder: true);
        } on DirectoryEntryUnavailable {
          return null;
        }
        final prefix = _folderOwnershipPrefix;
        final tokens = <String>[];
        await for (final entity in Directory(
          s.local(path),
        ).list(followLinks: false)) {
          final name = p.basename(entity.path);
          if (entity is Directory && name.startsWith(prefix)) {
            tokens.add(name.substring(prefix.length));
          }
        }
        return tokens.length == 1 ? tokens.single : null;
      });

  Future<void> recoverNativeFolderStage(String path, String token) => _run((
        s,
      ) async {
        if (s.web != null) return;
        final target = s.local(path);
        final staged =
            p.join(p.dirname(target), '.stroom-tmp-folder-stage-$token');
        final marker = p.join(staged, '$_folderOwnershipPrefix$token');
        final parent = FolderPathUtils.getParentFolderPath(path);
        if (parent.isNotEmpty) {
          try {
            await s.require(parent, folder: true);
          } on DirectoryEntryUnavailable {
            return;
          }
        }
        if (FileSystemEntity.typeSync(staged, followLinks: false) !=
            FileSystemEntityType.directory) {
          return;
        }
        final stagedEntries =
            await Directory(staged).list(followLinks: false).toList();
        if (FileSystemEntity.typeSync(marker, followLinks: false) ==
                FileSystemEntityType.directory &&
            stagedEntries.length == 1 &&
            stagedEntries.single.path == marker &&
            await Directory(marker).list(followLinks: false).isEmpty &&
            FileSystemEntity.typeSync(target, followLinks: false) ==
                FileSystemEntityType.notFound) {
          native_publish.moveDirectoryWithoutReplacement(staged, target);
          return;
        }
        if (FileSystemEntity.typeSync(staged, followLinks: false) !=
            FileSystemEntityType.directory) {
          return;
        }
        final entries =
            await Directory(staged).list(followLinks: false).toList();
        if (entries.isEmpty) {
          await Directory(staged).delete();
        } else if (entries.length == 1 &&
            entries.single.path == marker &&
            FileSystemEntity.typeSync(marker, followLinks: false) ==
                FileSystemEntityType.directory &&
            (await Directory(marker).list(followLinks: false).isEmpty)) {
          await Directory(marker).delete();
          await Directory(staged).delete();
        }
      }, write: true);

  /// End the IndexedDB transaction before awaiting browser media events.
  Future<Object?> _webFile(String path) async {
    if (_database == null) return null;
    return _run((s) async {
      await s.require(path, folder: false);
      return s.web!.getObject('$root/$path');
    });
  }

  Future<int> webVideoDuration(String path) async =>
      blobs.videoDurationMillis(await _webFile(path));

  Future<T?> withWebFileUrl<T>(
    String path,
    Future<T?> Function(String) use,
  ) async =>
      blobs.withFileUrl(await _webFile(path), use);

  Future<int> fileSize(String path) => _run((s) async {
        await s.require(path, folder: false);
        return s.fileSize(path);
      });

  Future<Uint8List> readPrefix(String path, int limit) => _run((s) async {
        await s.require(path, folder: false);
        if (s.web != null) {
          final value = await s.web!.getObject('$root/$path');
          final prefix = await blobs.readBlobPrefix(value, limit);
          if (prefix != null) return prefix;
          final bytes = value as Uint8List;
          return bytes.length <= limit
              ? bytes
              : Uint8List.sublistView(bytes, 0, limit);
        }
        final file = await File(s.local(path)).open();
        try {
          return await file.read(limit);
        } finally {
          await file.close();
        }
      });

  Future<Uint8List> read(String path, {int? maxBytes}) => _run((s) async {
        await s.require(path, folder: false);
        if (s.web != null) {
          final value = await s.web!.getObject('$root/$path');
          final size =
              blobs.blobByteLength(value) ?? (value as Uint8List).length;
          if (maxBytes != null && size > maxBytes) {
            throw DirectoryFileTooLarge(maxBytes);
          }
          return await blobs.readBlob(value) ?? value as Uint8List;
        }
        final file = File(s.local(path));
        if (maxBytes == null) return file.readAsBytes();
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in file.openRead(0, maxBytes + 1)) {
          if (bytes.length + chunk.length > maxBytes) {
            throw DirectoryFileTooLarge(maxBytes);
          }
          bytes.add(chunk);
        }
        return bytes.takeBytes();
      });

  Future<String> version(String path) async {
    final value = await stat(path);
    return '${value.size}:${value.modified.microsecondsSinceEpoch}';
  }

  /// Hashes a file in bounded chunks for conditional edits of large files.
  Future<String> fingerprint(String path) => _run((s) async {
        await s.require(path, folder: false);
        if (s.web != null) {
          final key = '$root/$path';
          final value = await s.web!.getObject(key);
          final digest = await blobs.sha256OfBlob(value);
          if (digest != null) return digest;
          return crypto.sha256.convert(value as Uint8List).toString();
        }
        final sink = _DirectoryDigestSink();
        final input = crypto.sha256.startChunkedConversion(sink);
        await File(s.local(path)).openRead().forEach(input.add);
        input.close();
        return sink.digest!.toString();
      });

  Future<DirectoryFileStat> stat(String path) => _run((s) async {
        await s.require(path, folder: false);
        return s.stat(path);
      });

  /// Use the exact entries returned by each scan. Calling stat(path) separately
  /// for every child would repeatedly enumerate siblings to check spelling.
  /// Accesses an application-owned key in the same IndexedDB database used
  /// for this directory root. Reserved recovery keys stay outside user paths.
  Future<Uint8List?> readWebRecoveryKey(String key) => _run((s) async {
        if (s.web == null) {
          throw StateError('Recovery keys are only supported on web');
        }
        final value = await s.web!.getObject(key);
        return value is Uint8List ? Uint8List.fromList(value) : null;
      });

  Future<void> deleteWebRecoveryKey(String key) => _run((s) async {
        if (s.web == null) {
          throw StateError('Recovery keys are only supported on web');
        }
        await s.web!.delete(key);
      }, write: true);

  /// Visits at most [maxEntries] entries and returns continuation state so
  /// large trees are enumerated over multiple bounded passes.
  Future<DirectorySnapshotPage> scanSnapshotPage({
    DirectorySnapshotScanCursor? cursor,
    int maxEntries = 256,
  }) async {
    if (maxEntries <= 0) throw ArgumentError.value(maxEntries, 'maxEntries');
    final scan = cursor ?? DirectorySnapshotScanCursor._();
    try {
      return await _run((s) async {
        var visited = 0;
        while (visited < maxEntries) {
          var folder = scan._currentFolder;
          if (folder == null) {
            if (scan._pendingFolders.isEmpty) {
              return DirectorySnapshotPage(
                snapshot: (files: scan._files, folders: scan._folders),
                cursor: null,
              );
            }
            folder = scan._pendingFolders.removeLast();
            if (folder.isNotEmpty) {
              try {
                await s.require(folder, folder: true);
              } on DirectoryEntryUnavailable {
                scan._folders.remove(folder);
                scan._files.removeWhere(
                  (path, _) => path.startsWith('$folder/'),
                );
                scan._folders.removeWhere(
                  (path) => path.startsWith('$folder/'),
                );
                continue;
              }
            }
            scan._currentFolder = folder;
            scan._webAfterKey = null;
          }

          final children = await s.snapshotChildrenPage(
            folder,
            afterKey: scan._webAfterKey,
            nativeIterator: scan._nativeChildren,
            limit: maxEntries - visited,
          );
          scan._nativeChildren = children.nativeIterator;
          scan._webAfterKey = children.nextKey;
          for (final entry in children.entries) {
            if (entry.kind == _Kind.folder) {
              if (scan._folders.add(entry.path)) {
                scan._pendingFolders.add(entry.path);
              }
            } else if (entry.kind == _Kind.file) {
              try {
                scan._files[entry.path] = await s.stat(entry.path);
              } on DirectoryEntryUnavailable {
                scan._files.remove(entry.path);
              }
            }
          }
          visited += children.visited;
          if (children.done) {
            scan._currentFolder = null;
            scan._webAfterKey = null;
            scan._nativeChildren = null;
          } else if (children.visited == 0) {
            break;
          }
        }
        return DirectorySnapshotPage(
          snapshot: (files: scan._files, folders: scan._folders),
          cursor: scan,
        );
      });
    } catch (_) {
      await scan.dispose();
      rethrow;
    }
  }

  Future<DirectorySnapshot> scanSnapshot() async {
    DirectorySnapshotScanCursor? cursor;
    while (true) {
      final page = await scanSnapshotPage(cursor: cursor);
      if (page.cursor == null) return page.snapshot;
      cursor = page.cursor;
    }
  }

  Future<Map<String, DirectoryFileStat>> scanFiles() async =>
      (await scanSnapshot()).files;

  // A native replacement may retain size and mtime. Include metadata
  // change time even while the file page has no active watcher.
  Future<String> nativeProbeVersion(String nativePath) async {
    final stat = await FileStat.stat(nativePath);
    if (stat.type != FileSystemEntityType.file) {
      throw DirectoryEntryUnavailable(nativePath);
    }
    return '${stat.size}:${stat.modified.microsecondsSinceEpoch}:${stat.changed.microsecondsSinceEpoch}';
  }

  Future<String?> nativePath(String path) => _run((s) async {
        await s.require(path, folder: false);
        return s.web == null ? s.local(path) : null;
      });

  Future<String> write(
    String path,
    Uint8List bytes, {
    bool replace = false,
    bool exact = false,
  }) =>
      _write(path, bytes, replace: replace, exact: exact);

  /// Independent text must not take the source slot of an existing audio
  /// file. Decide inside the same lock/transaction as name allocation.
  Future<String> writeStandalone(String path, Uint8List bytes,
      {bool exact = false}) {
    if (!path.toLowerCase().endsWith('.txt') ||
        p.posix.extension(path.substring(0, path.length - 4)).isEmpty) {
      return write(path, bytes, exact: exact);
    }
    return _write(path, bytes,
        replace: false,
        exact: exact,
        standalone: true,
        publishWithoutReplacement: true);
  }

  /// Creates an exact new file with a durable modification token.
  Future<String> writeCreatedWithVersion(
    String path,
    Uint8List bytes,
    DateTime modified, {
    bool reserveCompanion = false,
    Uint8List? expectedBytes,
    String? expectedFingerprint,
    ({String source, String version})? expected,
    Future<void> Function(String stagedPath, String targetPath)? beforeStage,
    String? webReceiptKey,
    Future<Uint8List> Function(String targetPath)? webReceipt,

    /// Simulates a concurrent creator after validation in race-safety tests.
    Future<void> Function()? afterDestinationCheck,
  }) async {
    // Web File timestamps have millisecond precision. Native timestamps
    // come from the staged file, never a potentially replaced destination.
    var version = '${bytes.length}:${modified.millisecondsSinceEpoch * 1000}';
    await _write(
      path,
      bytes,
      replace: false,
      exact: true,
      modified: modified,
      reserveCompanion: reserveCompanion,
      expected: expected,
      expectedBytes: expectedBytes,
      expectedFingerprint: expectedFingerprint,
      prepare: (stored) async {
        if (beforeStage != null &&
            stored != '${bytes.length}:${modified.microsecondsSinceEpoch}') {
          throw StateError('Staged ownership timestamp changed: $path');
        }
        version = stored;
      },
      publishWithoutReplacement: true,
      afterDestinationCheck: afterDestinationCheck,
      beforeStage: beforeStage,
      webReceiptKey: webReceiptKey,
      webReceipt: webReceipt,
    );
    return version;
  }

  /// Creates a new file at the first available path and returns its durable
  /// version token for safe rollback if a later part of the write fails.
  Future<({String path, String version})> writeAvailableWithVersion(
    String path,
    Uint8List bytes,
    DateTime modified, {
    bool reserveCompanion = false,
  }) async {
    var version = '${bytes.length}:${modified.millisecondsSinceEpoch * 1000}';
    final actualPath = await _write(
      path,
      bytes,
      replace: false,
      exact: false,
      prepare: (stored) async {
        version = stored;
      },
      modified: modified,
      reserveCompanion: reserveCompanion,
      publishWithoutReplacement: true,
    );
    return (
      path: actualPath,
      version: version,
    );
  }

  Future<String> restore(String path, Uint8List bytes, DateTime modified) =>
      _write(path, bytes, replace: false, exact: true, modified: modified);

  /// Stage the replacement and persist references to its actual timestamp
  /// before committing the new bytes.
  Future<String> edit(
    String path,
    Uint8List bytes, {
    required String source,
    required String before,
    required Future<void> Function(String) prepare,
    Uint8List? expectedBytes,
    String? expectedFingerprint,
    String? guardPath,
    String? guardVersion,
    Uint8List? guardBytes,
    String? guardFingerprint,
    Future<void> Function()? afterPrimaryGuardCheck,
  }) async {
    // An unrelated async write would let IndexedDB auto-commit the
    // directory transaction. Prepare first and verify the source in it.
    if (_database != null) {
      final modified = DateTime.fromMillisecondsSinceEpoch(
        DateTime.now().millisecondsSinceEpoch,
      );
      await prepare('${bytes.length}:${modified.microsecondsSinceEpoch}');
      return _write(
        path,
        bytes,
        replace: path == source,
        exact: true,
        modified: modified,
        expected: (source: source, version: before),
        expectedBytes: expectedBytes,
        expectedFingerprint: expectedFingerprint,
        guardPath: guardPath,
        guardVersion: guardVersion,
        guardBytes: guardBytes,
        guardFingerprint: guardFingerprint,
        afterPrimaryGuardCheck: afterPrimaryGuardCheck,
      );
    }
    return _write(
      path,
      bytes,
      replace: path == source,
      exact: true,
      prepare: prepare,
      expected: (source: source, version: before),
      expectedBytes: expectedBytes,
      expectedFingerprint: expectedFingerprint,
      guardPath: guardPath,
      guardVersion: guardVersion,
      guardBytes: guardBytes,
      guardFingerprint: guardFingerprint,
      afterPrimaryGuardCheck: afterPrimaryGuardCheck,
    );
  }

  Future<bool> _matchesContent(
      _Session session, String path, Uint8List expected) async {
    final web = session.web;
    if (web == null) return _matchesFile(File(session.local(path)), expected);
    final key = '$root/$path';
    final value = await web.getObject(key);
    if (value is Uint8List) {
      return value.length == expected.length &&
          _matchesChunk(value, expected, 0);
    }
    if (blobs.blobByteLength(value) != expected.length) return false;
    // Blob reads complete outside the IDB event. Keep a request pending
    // until the comparison finishes, then resume in the same transaction
    // so another tab cannot replace the primary between check and write.
    bool? matches;
    unawaited(blobs
        .readBlob(value)
        .timeout(const Duration(seconds: 30))
        .then<void>((bytes) {
      matches = bytes != null &&
          bytes.length == expected.length &&
          _matchesChunk(bytes, expected, 0);
    }, onError: (Object _) {
      matches = false;
    }));
    do {
      await web.count(key);
    } while (matches == null);
    return matches!;
  }

  Future<bool> _matchesFingerprint(
      _Session session, String path, String expected) async {
    final web = session.web;
    if (web == null) {
      final sink = _DirectoryDigestSink();
      final input = crypto.sha256.startChunkedConversion(sink);
      await File(session.local(path)).openRead().forEach(input.add);
      input.close();
      return sink.digest!.toString() == expected;
    }
    final key = '$root/$path';
    final value = await web.getObject(key);
    String? actual;
    unawaited(blobs.sha256OfBlob(value).then<void>((digest) {
      actual = digest ?? crypto.sha256.convert(value as Uint8List).toString();
    }, onError: (Object _) {
      actual = '';
    }));
    do {
      await web.count(key);
    } while (actual == null);
    return actual == expected;
  }

  static bool _matchesChunk(List<int> chunk, Uint8List expected, int offset) {
    if (offset + chunk.length > expected.length) return false;
    for (var i = 0; i < chunk.length; i++) {
      if (chunk[i] != expected[offset + i]) return false;
    }
    return true;
  }

  static Future<bool> _matchesFile(File file, Uint8List expected) async {
    var offset = 0;
    await for (final chunk in file.openRead(0, expected.length + 1)) {
      if (!_matchesChunk(chunk, expected, offset)) return false;
      offset += chunk.length;
    }
    return offset == expected.length;
  }

  Future<String> _write(
    String path,
    Uint8List bytes, {
    required bool replace,
    required bool exact,
    DateTime? modified,
    Uint8List? expectedBytes,
    String? expectedFingerprint,
    String? guardPath,
    String? guardVersion,
    Uint8List? guardBytes,
    String? guardFingerprint,
    bool reserveCompanion = false,
    bool standalone = false,
    ({String source, String version})? expected,
    Future<void> Function(String)? prepare,
    bool publishWithoutReplacement = false,
    Future<void> Function()? afterDestinationCheck,
    Future<void> Function()? afterPrimaryGuardCheck,
    Future<void> Function(String stagedPath, String targetPath)? beforeStage,
    String? webReceiptKey,
    Future<Uint8List> Function(String targetPath)? webReceipt,
  }) =>
      _run((s) async {
        Future<int?> verifyFile(
          String source,
          String version,
          Uint8List? content,
          String? fingerprint,
        ) async {
          await s.require(source, folder: false);
          final stat = await s.stat(source);
          final identity =
              '${stat.size}:${stat.modified.microsecondsSinceEpoch}';
          final nativeChanged = s.web == null
              ? (await FileStat.stat(s.local(source)))
                  .changed
                  .microsecondsSinceEpoch
              : null;
          if (identity != version ||
              (content != null && !await _matchesContent(s, source, content)) ||
              (fingerprint != null &&
                  !await _matchesFingerprint(s, source, fingerprint))) {
            throw DirectoryEntryUnavailable(source);
          }
          // Recheck path metadata after streaming. Native change time detects
          // an atomic replacement that preserves both size and modification
          // time without needing a second full content pass.
          await s.require(source, folder: false);
          final current = await s.stat(source);
          final currentChanged = s.web == null
              ? (await FileStat.stat(s.local(source)))
                  .changed
                  .microsecondsSinceEpoch
              : null;
          if ('${current.size}:${current.modified.microsecondsSinceEpoch}' !=
                  identity ||
              (nativeChanged != null && currentChanged != nativeChanged)) {
            throw DirectoryEntryUnavailable(source);
          }
          return nativeChanged;
        }

        Future<void> verifyCompanion() async {
          await verifyFile(
            expected!.source,
            expected.version,
            expectedBytes,
            expectedFingerprint,
          );
        }

        Future<void> verify() async {
          int? primaryChanged;
          // Check the potentially large primary before the companion.
          if (guardPath != null) {
            final version = guardVersion;
            if (version == null) throw StateError('Missing guard version');
            primaryChanged = await verifyFile(
              guardPath,
              version,
              guardBytes,
              guardFingerprint,
            );
            await afterPrimaryGuardCheck?.call();
          }
          if (expected != null) await verifyCompanion();
          if (guardPath != null && primaryChanged != null) {
            final latest = await FileStat.stat(s.local(guardPath));
            if (latest.type != FileSystemEntityType.file ||
                latest.changed.microsecondsSinceEpoch != primaryChanged ||
                '${latest.size}:${latest.modified.microsecondsSinceEpoch}' !=
                    guardVersion) {
              throw DirectoryEntryUnavailable(guardPath);
            }
          }
        }

        var target = path;
        if (replace) {
          await s.require(path, folder: false);
        } else {
          target = await s.destination(
            path,
            folder: false,
            exact: exact,
            reserveCompanion: reserveCompanion,
            standalone: standalone,
            companionWrite:
                expectedBytes != null || expectedFingerprint != null,
          );
        }
        if (s.web != null) {
          // IndexedDB clones a view's entire backing buffer.
          final payload = bytes.length == bytes.buffer.lengthInBytes
              ? bytes
              : Uint8List.fromList(bytes);
          // Keep large attachments as Blobs so a bounded read can check
          // the size without first materializing the entire file.
          final file = blobs.createLibraryFile(payload, modified: modified);
          if (expected != null || guardPath != null) await verify();
          if (publishWithoutReplacement) {
            if (webReceiptKey != null && webReceipt != null) {
              await s.addWithReceipt(
                file,
                '$root/$target',
                webReceiptKey,
                await webReceipt(target),
              );
            } else {
              await s.web!.add(file, '$root/$target');
            }
          } else {
            await s.web!.put(file, '$root/$target');
          }
        } else {
          // New companions verify the primary as their expected source.
          final primary = guardPath ??
              (publishWithoutReplacement ? expected?.source : null);
          await s.stage(
            target,
            (temp) async {
              await File(temp).writeAsBytes(bytes, flush: true);
              if (modified != null) await File(temp).setLastModified(modified);
              if (prepare != null) {
                final time = (await File(
                  temp,
                ).lastModified())
                    .microsecondsSinceEpoch;
                await prepare('${bytes.length}:$time');
                await verify();
              }
            },
            replace: replace,
            reserveCompanion: reserveCompanion,
            standalone: standalone,
            companionWrite:
                expectedBytes != null || expectedFingerprint != null,
            afterDestinationCheck: afterDestinationCheck,
            acquireGuard: primary == null
                ? null
                : () => acquirePublicationGuard(s.local(primary)),
            verify: verify,
            beforeStage: beforeStage,
          );
        }
        return target;
      }, write: true, changedPath: path);

  /// Stream large native downloads directly into the destination's staging
  /// area, without allocating a second copy in memory.
  Future<String> importNativeFile(
    String source,
    String path,
    bool Function() cancelled, {
    bool reserveCompanion = false,
    void Function(Future<void> Function())? onRollback,
  }) =>
      _run((s) async {
        if (s.web != null) throw UnsupportedError('Native file import');
        final target = await s.destination(path,
            folder: false, reserveCompanion: reserveCompanion);
        await s.stage(target, (temp) async {
          // Capture the exact streamed bytes before publication. A later
          // read of the live path could already see another writer's file.
          final sink = _DirectoryDigestSink();
          final hash = onRollback == null
              ? null
              : crypto.sha256.startChunkedConversion(sink);
          final staged = File(temp);
          await File(source)
              .openRead()
              .takeWhile((_) => !cancelled())
              .map((chunk) {
            hash?.add(chunk);
            return chunk;
          }).pipe(staged.openWrite());
          if (cancelled()) throw StateError('Import cancelled');
          if (onRollback != null) {
            hash!.close();
            final info = await staged.stat();
            final version =
                '${info.size}:${info.modified.microsecondsSinceEpoch}';
            final digest = sink.digest!;
            onRollback(() => _delete(target,
                fileOnly: true,
                expectedVersion: version,
                expectedDigest: digest));
          }
        }, reserveCompanion: reserveCompanion);
        return target;
      }, write: true, changedPath: path);

  Future<String> copy(
    String source,
    String destination, {
    bool? folder,
    bool exact = false,
  }) =>
      _transfer(
        source,
        destination,
        move: false,
        expectedFolder: folder,
        exact: exact,
      );

  Future<String> move(String source, String destination, {bool? folder}) =>
      _transfer(source, destination, move: true, expectedFolder: folder);

  Future<String> _transfer(
    String source,
    String path, {
    required bool move,
    bool? expectedFolder,
    bool exact = false,
  }) =>
      _run((s) async {
        final folder = await s.require(source, folder: expectedFolder);
        if (folder &&
            directoryPathKey(path).startsWith('${directoryPathKey(source)}/')) {
          throw ArgumentError.value(path);
        }
        final target = await s.destination(
          path,
          folder: folder,
          exact: move || exact,
        );
        if (s.web != null) {
          await s.changeKeys(source, target, remove: move);
        } else if (move) {
          native_publish.moveDirectoryWithoutReplacement(
            s.local(source),
            s.local(target),
          );
        } else {
          final approved = folder
              ? await s.capture(source, true, strict: false)
              : {source: await s.stat(source)};
          late String staged;
          await s.stage(target, (temp) {
            staged = temp;
            return s.copyTree(source, temp, folder);
          }, verify: () => s.verifyCopies({source: staged}, approved));
        }
        return target;
      }, write: true, changedPath: path, movedFrom: move ? source : null);

  Future<void> delete(
    String path, {
    bool fileOnly = false,
    bool folderOnly = false,
  }) =>
      _delete(path, fileOnly: fileOnly, folderOnly: folderOnly);

  Future<void> deleteFileIfVersion(String path, String version,
      {Uint8List? expectedBytes}) async {
    await _delete(path,
        fileOnly: true, expectedVersion: version, expectedBytes: expectedBytes);
  }

  Future<void> _delete(
    String path, {
    bool fileOnly = false,
    bool folderOnly = false,
    String? expectedVersion,
    crypto.Digest? expectedDigest,
    Uint8List? expectedBytes,
  }) =>
      _run((s) async {
        final folder = await s.require(
          path,
          folder: fileOnly
              ? false
              : folderOnly
                  ? true
                  : null,
        );
        if (expectedVersion != null) {
          final value = await s.stat(path);
          if ('${value.size}:${value.modified.microsecondsSinceEpoch}' !=
                  expectedVersion ||
              (expectedBytes != null &&
                  !await _matchesContent(s, path, expectedBytes))) {
            return;
          }
        }
        if (s.web != null) {
          await s.changeKeys(path, null, remove: true);
        } else if (expectedVersion != null) {
          await _deleteNativeIfVersion(
              s.local(path), expectedVersion, expectedBytes, expectedDigest);
        } else if (folder) {
          await Directory(s.local(path)).delete(recursive: true);
        } else {
          await File(s.local(path)).delete();
        }
      }, write: true, changedPath: path);

  // Recheck the actual displaced entry, since another writer can swap the
  // live path after the optimistic version and content checks.
  Future<void> _deleteNativeIfVersion(String path, String version,
      Uint8List? bytes, crypto.Digest? digest) async {
    final temp =
        await Directory(p.dirname(path)).createTemp(_Session._temporary);
    final staged = File(p.join(temp.path, 'candidate'));
    var displaced = false;
    try {
      native_publish.moveDirectoryWithoutReplacement(path, staged.path);
      displaced = true;
      if (FileSystemEntity.typeSync(staged.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return;
      }
      final info = await staged.stat();
      if (info.type != FileSystemEntityType.file ||
          '${info.size}:${info.modified.microsecondsSinceEpoch}' != version ||
          (bytes != null && !await _matchesFile(staged, bytes)) ||
          (digest != null &&
              await crypto.sha256.bind(staged.openRead()).single != digest)) {
        return;
      }
      // openRead() can keep reading the original inode after another writer
      // replaces the quarantined pathname. Recheck the pathname's change time
      // after hashing so a same-size, same-mtime replacement is restored.
      final latest = await staged.stat();
      if (latest.type != FileSystemEntityType.file ||
          latest.changed.microsecondsSinceEpoch !=
              info.changed.microsecondsSinceEpoch ||
          '${latest.size}:${latest.modified.microsecondsSinceEpoch}' !=
              version ||
          p.dirname(staged.path) != temp.path ||
          FileSystemEntity.typeSync(temp.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(staged.path, followLinks: false) !=
              FileSystemEntityType.file) {
        return;
      }
      // Keep the final identity/type check adjacent to the synchronous unlink.
      staged.deleteSync();
      displaced = false;
    } finally {
      if (displaced) {
        try {
          native_publish.moveDirectoryWithoutReplacement(staged.path, path);
        } catch (_) {
          throw FileSystemException('Recovery required', temp.path);
        }
      }
      try {
        await temp.delete();
      } on FileSystemException {
        // Only an empty staging directory is eligible for cleanup.
      }
    }
  }

  // Include name selection in the critical section, even across instances.
  static Future<void>? _pending;

  Future<T> _run<T>(
    Future<T> Function(_Session) action, {
    bool write = false,
    String changedPath = '',
    String? movedFrom,
  }) async {
    if (!write) return _runUntracked(action, write: false);
    void invalidate(String path) =>
        _invalidations.add((root: root, path: path));
    invalidate(changedPath);
    if (movedFrom != null) invalidate(movedFrom);
    try {
      final result = await _runUntracked(action, write: true);
      // Name allocation may have selected a numbered destination.
      if (result is String && result != changedPath) invalidate(result);
      return result;
    } finally {
      invalidate(changedPath);
      if (movedFrom != null) invalidate(movedFrom);
    }
  }

  Future<T> _runUntracked<T>(
    Future<T> Function(_Session) action, {
    required bool write,
  }) {
    if (_database != null) return _transaction(action, write);
    final result = (_pending ?? Future<void>.value()).then((_) async {
      final dir = _directory!;
      final type = await FileSystemEntity.type(dir, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        if (write) {
          await Directory(dir).create();
        }
      } else if (type != FileSystemEntityType.directory) {
        throw StateError('Invalid storage root: $root');
      }
      return action(_Session(dir, null,
          preflight: write ? null : DirectoryPreflight._current));
    });
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _pending = tail;
    tail.then((_) {
      if (identical(_pending, tail)) _pending = null;
    });
    return result;
  }

  Future<T> _transaction<T>(
    Future<T> Function(_Session) action,
    bool write,
  ) async {
    final db = await idbFactoryWeb.open(
      _database!,
      version: 1,
      onUpgradeNeeded: (event) {
        event.transaction.database.createObjectStore('entries');
      },
    );
    try {
      final tx = db.transaction(
        'entries',
        write ? idbModeReadWrite : idbModeReadOnly,
      );
      final completed = tx.completed;
      // A failed request can also reject the transaction before we await it.
      completed.ignore();
      try {
        final result = await action(_Session(root, tx.objectStore('entries'),
            database: _database,
            preflight: write ? null : DirectoryPreflight._current));
        await completed;
        return result;
      } catch (_) {
        try {
          tx.abort();
        } catch (_) {
          // The transaction already finished.
        }
        rethrow;
      }
    } finally {
      db.close();
    }
  }
}

enum _Kind { file, folder, unsafe }

typedef _SnapshotEntry = ({String path, _Kind kind});
typedef _SnapshotChildrenPage = ({
  List<_SnapshotEntry> entries,
  String? nextKey,
  StreamIterator<FileSystemEntity>? nativeIterator,
  int visited,
  bool done,
});

/// Reuse sibling names only during one batch's read-only preflight. Never
/// share a session, transaction, file stat or digest between operations.
class DirectoryPreflight {
  static final _key = Object();
  static DirectoryPreflight? get _current =>
      Zone.current[_key] as DirectoryPreflight?;
  final _parents = <(String?, String, String), _SiblingIndex>{};

  Future<T> read<T>(Future<T> Function() action) =>
      runZoned(action, zoneValues: {_key: this});
}

class _SiblingIndex {
  _SiblingIndex(this.entries);
  final Map<String, _Kind> entries;
  late final aliases = _aliases();
  Map<String, List<String>> _aliases() {
    final result = <String, List<String>>{};
    for (final path in entries.keys) {
      (result[directoryPathKey(path)] ??= []).add(path);
    }
    return result;
  }

  late final normalized = {
    for (final path in entries.keys) directoryPathKey(unorm.nfc(path))
  };
  late final notes = _notes();
  Map<String, List<String>> _notes() {
    final result = <String, List<String>>{};
    for (final entry in entries.entries) {
      if (entry.value == _Kind.file &&
          entry.key.toLowerCase().endsWith('.txt')) {
        (result[entry.key.substring(0, entry.key.length - 4)] ??= [])
            .add(entry.key);
      }
    }
    return result;
  }

  Set<String>? _audioPaths;
  Set<String>? _reserved;
  Set<String> audioNotes(Set<String> paths) {
    if (!identical(paths, _audioPaths)) {
      _audioPaths = paths;
      _reserved = {
        for (final entry in entries.entries)
          if (entry.value == _Kind.file && _audio(entry.key, paths))
            directoryPathKey('${entry.key}.txt'),
      };
    }
    return _reserved!;
  }
}

class _Session {
  _Session(this.root, this.web, {this.preflight, this.database});
  final DirectoryPreflight? preflight;
  final String? database;

  Future<_SiblingIndex> siblings(String parent) async {
    final key = (database, root, parent);
    final cached = preflight?._parents[key];
    if (cached != null) return cached;
    final index = _SiblingIndex(await _children(parent));
    preflight?._parents[key] = index;
    return index;
  }

  final String root;
  final ObjectStore? web;
  static const _temporary = '.stroom-tmp-';

  Future<DirectoryFileStat> stat(String path) async {
    if (web != null) {
      final value = await web!.getObject('$root/$path');
      if (value == null) throw DirectoryEntryUnavailable(path);
      return (
        size: blobs.blobByteLength(value)!,
        modified: blobs.libraryFileModified(value),
      );
    }
    final FileStat info;
    try {
      info = await File(local(path)).stat();
    } on PathNotFoundException {
      throw DirectoryEntryUnavailable(path);
    }
    if (info.type != FileSystemEntityType.file) {
      throw DirectoryEntryUnavailable(path);
    }
    return (size: info.size, modified: info.modified);
  }

  String local(String path) => p.joinAll([root, ...path.split('/')]);

  static bool _valid(String name) =>
      !name.toLowerCase().startsWith(_temporary) &&
      FolderPathUtils.validateEntryName(name) == null &&
      utf8.encode(name).length <= 255 &&
      utf8.decode(utf8.encode(name)) == name;

  static void _validate(String path) {
    if (!DirectoryStore.isValidPath(path)) throw ArgumentError.value(path);
  }

  Future<List<String>> keys(String prefix) async {
    // '/' is immediately followed by '0' in IndexedDB string key order.
    final range = KeyRange.bound(
      prefix,
      '${prefix.substring(0, prefix.length - 1)}0',
      false,
      true,
    );
    return (await web!.getAllKeys(range)).cast<String>();
  }

  // The path was just established as an exact regular file by require()
  // or children(). Avoid enumerating all siblings again for each size.
  Future<int> fileSize(String path) async {
    if (web == null) return File(local(path)).length();
    final value = await web!.getObject('$root/$path');
    return blobs.blobByteLength(value) ?? (value as Uint8List).length;
  }

  Future<Map<String, _Kind>> children(String folder,
      {bool strict = false}) async {
    if (strict || preflight == null) return _children(folder, strict: strict);
    return (await siblings(folder)).entries;
  }

  Future<Map<String, _Kind>> _children(
    String folder, {
    bool strict = false,
  }) async {
    final prefix = folder.isEmpty ? '' : '$folder/';
    final result = <String, _Kind>{};
    if (web != null) {
      final start = '$root/$prefix';
      for (final key in await keys(start)) {
        if (key == start) continue; // The folder's own marker.
        final directory = key.endsWith('/');
        final path = key.substring(
          root.length + 1,
          key.length - (directory ? 1 : 0),
        );
        final name = path.substring(prefix.length);
        if (!name.contains('/') &&
            directory &&
            name.startsWith(_folderOwnershipPrefix)) {
          continue;
        }
        if (!name.contains('/')) {
          result[path] = strict && !_valid(name)
              ? _Kind.unsafe
              : directory
                  ? _Kind.folder
                  : _Kind.file;
        }
      }
    } else {
      final directoryPath = local(folder);
      final type = await FileSystemEntity.type(
        directoryPath,
        followLinks: false,
      );
      if (type == FileSystemEntityType.notFound && folder.isEmpty) {
        return result;
      }
      if (type != FileSystemEntityType.directory) {
        throw DirectoryEntryUnavailable(folder);
      }
      await for (final entity in Directory(
        directoryPath,
      ).list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (!strict && entity is Directory && name.startsWith(_temporary)) {
          continue;
        }
        result['$prefix$name'] =
            _valid(name) ? await _nativeKind(entity.path) : _Kind.unsafe;
      }
    }
    return result;
  }

  Future<_SnapshotChildrenPage> snapshotChildrenPage(
    String folder, {
    required String? afterKey,
    required StreamIterator<FileSystemEntity>? nativeIterator,
    required int limit,
  }) async {
    final prefix = folder.isEmpty ? '' : '$folder/';
    if (web == null) {
      if (folder.isEmpty &&
          await FileSystemEntity.type(local(folder), followLinks: false) ==
              FileSystemEntityType.notFound) {
        return (
          entries: const <_SnapshotEntry>[],
          nextKey: null,
          nativeIterator: null,
          visited: 0,
          done: true,
        );
      }
      final iterator = nativeIterator ??
          StreamIterator(Directory(local(folder)).list(followLinks: false));
      final entries = <_SnapshotEntry>[];
      while (entries.length < limit && await iterator.moveNext()) {
        final entity = iterator.current;
        final name = p.basename(entity.path);
        final path = '$prefix$name';
        final kind = entity is Directory
            ? (name.startsWith(_temporary) || !_valid(name)
                ? _Kind.unsafe
                : _Kind.folder)
            : entity is File
                ? (_valid(name) ? _Kind.file : _Kind.unsafe)
                : _Kind.unsafe;
        entries.add((path: path, kind: kind));
      }
      final done = entries.length < limit;
      if (done) await iterator.cancel();
      return (
        entries: entries,
        nextKey: null,
        nativeIterator: done ? null : iterator,
        visited: entries.length,
        done: done,
      );
    }

    final start = '$root/$prefix';
    final upper = '${start.substring(0, start.length - 1)}0';
    final lower = afterKey ?? start;
    final range = KeyRange.bound(lower, upper, afterKey != null, true);
    final entries = <String, _Kind>{};
    var nextKey = afterKey;
    var visited = 0;
    await for (final keyCursor in web!.openKeyCursor(
      range: range,
      autoAdvance: true,
    )) {
      nextKey = keyCursor.key as String;
      visited++;
      if (nextKey == start) continue;
      final relative = nextKey.substring(root.length + 1);
      if (!relative.startsWith(prefix)) continue;
      final child = relative.substring(prefix.length);
      final separator = child.indexOf('/');
      final directName = separator < 0 ? child : child.substring(0, separator);
      if (directName.isEmpty || !_valid(directName)) continue;
      final path = '$prefix$directName';
      final isFolder = separator >= 0 || nextKey.endsWith('/');
      if (isFolder &&
          (directName.startsWith(_folderOwnershipPrefix) ||
              directName.startsWith(_temporary))) {
        continue;
      }
      entries[path] = isFolder ? _Kind.folder : _Kind.file;
      if (visited >= limit) break;
    }
    return (
      entries: [
        for (final entry in entries.entries)
          (path: entry.key, kind: entry.value),
      ],
      nextKey: nextKey,
      nativeIterator: null,
      visited: visited,
      done: visited < limit,
    );
  }

  Future<_Kind> _nativeKind(String path) async =>
      switch (await FileSystemEntity.type(path, followLinks: false)) {
        FileSystemEntityType.directory => _Kind.folder,
        FileSystemEntityType.file => _Kind.file,
        _ => _Kind.unsafe,
      };

  Future<_Kind> _lookup(String parent, String name, String path) async {
    if (web != null) {
      if (await web!.count('$root/$path/') != 0) return _Kind.folder;
      if (await web!.count('$root/$path') != 0) return _Kind.file;
      return _Kind.unsafe;
    }
    final kind = await _nativeKind(local(path));
    // On case-insensitive volumes verify the spelling without stat-ing siblings.
    if (kind != _Kind.unsafe) {
      if (preflight != null) {
        return (await siblings(parent)).entries[path] == kind
            ? kind
            : _Kind.unsafe;
      }
      final found = await Directory(local(parent))
          .list(followLinks: false)
          .any((entity) => p.basename(entity.path) == name);
      if (!found) return _Kind.unsafe;
    }
    return kind;
  }

  Future<bool> require(String path, {bool? folder}) async {
    _validate(path);
    var parent = '';
    for (final name in path.split('/')) {
      final current = parent.isEmpty ? name : '$parent/$name';
      final kind = await _lookup(parent, name, current);
      if (kind == _Kind.unsafe || (kind != _Kind.folder && current != path)) {
        throw DirectoryEntryUnavailable('Missing or unsafe entry: $current');
      }
      if (current == path) {
        final isFolder = kind == _Kind.folder;
        if (folder != null && folder != isFolder) {
          throw DirectoryEntryUnavailable('Unexpected entry type: $path');
        }
        return isFolder;
      }
      parent = current;
    }
    throw ArgumentError.value(path);
  }

  Future<String> destination(
    String path, {
    required bool folder,
    bool exact = false,
    bool reserveCompanion = false,
    bool standalone = false,
    bool companionWrite = false,
    _SiblingIndex? index,
    Set<String> reservedNotes = const {},
    Set<String> reserved = const {},
    Set<String> protectedKeys = const {},
  }) async {
    _validate(path);
    final parent = FolderPathUtils.getParentFolderPath(path);
    if (parent.isNotEmpty) await require(parent, folder: true);
    // Name selection needs no stat calls on siblings.
    final prefix = parent.isEmpty ? '' : '$parent/';
    String nameKey(String value) =>
        directoryPathKey(standalone || reserveCompanion || companionWrite
            ? unorm.nfc(value)
            : value);
    final occupied = index != null
        ? (reserveCompanion ? index.normalized : const <String>{})
        : web != null
            ? (await children(parent)).keys.map(nameKey).toSet()
            : await Directory(local(parent))
                .list(followLinks: false)
                .map(
                  (entity) => nameKey('$prefix${p.basename(entity.path)}'),
                )
                .toSet();
    if (standalone && path.toLowerCase().endsWith('.txt')) {
      final primary = path.substring(0, path.length - 4);
      final key = nameKey(primary);
      if (occupied.contains(key)) {
        var audio = DirectoryFileKindClassifier.matches(
            primary, DirectoryFileKind.audio);
        if (!audio &&
            web == null &&
            const {'avi', 'flv', 'mov', 'mpeg', 'mpg'}
                .contains(DirectoryFileKindClassifier.extension(primary))) {
          await for (final entity
              in Directory(local(parent)).list(followLinks: false)) {
            if (entity is! File ||
                nameKey('$prefix${p.basename(entity.path)}') != key) {
              continue;
            }
            if (await catCatchMediaKindFromPath(entity.path) ==
                CatCatchMediaKind.audio) {
              audio = true;
              break;
            }
          }
        }
        if (audio) occupied.add(nameKey(path));
      }
    }
    bool unavailable(String key) =>
        (index != null && !reserveCompanion
            ? index.aliases.containsKey(key)
            : occupied.contains(key)) ||
        reservedNotes.contains(key) ||
        reserved.contains(key) ||
        protectedKeys.contains(key);
    var ext = folder ? '' : p.posix.extension(path);
    final name = p.posix.basename(path);
    final stem = name.substring(0, name.length - ext.length).runes.toList();
    // Keep room for the optional .txt companion when numbering audio.
    final audioPrimary = reserveCompanion ||
        p.basename(root) == 'tts_audio' &&
            !folder &&
            !path.toLowerCase().endsWith('.txt');
    final limit = audioPrimary ? 251 : 255;
    var candidate = path;
    var n = 2;
    // An orphan source text belongs to the previous audio, even when
    // the primary was removed outside the app. Never reuse it implicitly.
    while (unavailable(nameKey(candidate)) ||
        (audioPrimary &&
            (!exact || reserveCompanion) &&
            unavailable(nameKey('$candidate.txt'))) ||
        (web == null &&
            await FileSystemEntity.type(local(candidate), followLinks: false) !=
                FileSystemEntityType.notFound)) {
      if (exact) throw DirectoryConflict(path);
      final number = ' (${n++})';
      // Keep at least one stem character, shortening an oversized extension
      // only when trimming the stem cannot make room for the number.
      while (utf8.encode(String.fromCharCodes(stem) + number + ext).length >
          limit) {
        if (stem.length > 1) {
          stem.removeLast();
        } else {
          final runes = ext.runes.toList()..removeLast();
          ext = String.fromCharCodes(runes).trimRight();
          if (ext == '.') ext = '';
        }
      }
      candidate = '$prefix${String.fromCharCodes(stem)}$number$ext';
      if (audioPrimary && candidate.toLowerCase().endsWith('.txt')) {
        throw DirectoryConflict(path);
      }
      _validate(candidate);
    }
    return candidate;
  }

  Future<void> stage(
    String path,
    Future<void> Function(String) build, {
    bool replace = false,
    bool reserveCompanion = false,
    bool standalone = false,
    bool companionWrite = false,
    Future<void> Function()? afterDestinationCheck,
    void Function()? Function()? acquireGuard,
    Future<void> Function()? verify,
    Future<void> Function(String stagedPath, String targetPath)? beforeStage,
  }) async {
    final target = local(path);
    final temp = await Directory(p.dirname(target)).createTemp(_temporary);
    var committed = false;
    var retainForRecovery = false;
    try {
      final payload = p.join(temp.path, 'payload');
      await beforeStage?.call(payload, target);
      retainForRecovery = beforeStage != null;
      await build(payload);
      final entity = await Directory(payload).exists()
          ? Directory(payload)
          : File(payload);
      // A long stream or reference write can outlive the original check.
      if (!replace) {
        await destination(
          path,
          folder: entity is Directory,
          exact: true,
          reserveCompanion: reserveCompanion,
          standalone: standalone,
          companionWrite: companionWrite,
        );
      }
      await afterDestinationCheck?.call();
      // Windows creation time can survive a same-size rewrite with restored
      // mtime. Keep the primary protected through the companion check and move.
      final release = acquireGuard?.call();
      try {
        if (verify != null) await verify();
        if (replace) {
          await entity.rename(target);
        } else if (entity is File && beforeStage != null) {
          // Only journaled migration needs both names to identify the
          // same file during crash recovery. Ordinary storage may lack links.
          native_publish.publishFileWithoutReplacement(entity.path, target);
        } else {
          native_publish.moveDirectoryWithoutReplacement(entity.path, target);
        }
        committed = true;
      } finally {
        try {
          release?.call();
        } on FileSystemException {
          if (!committed) rethrow;
        }
      }
    } finally {
      if (!retainForRecovery) {
        try {
          await temp.delete(recursive: true);
        } on FileSystemException {
          // A cleanup error must not roll back committed references.
          if (!committed) rethrow;
        }
      }
    }
  }

  Future<void> copyTree(String source, String target, bool folder) async {
    if (!folder) {
      await File(local(source)).copy(target);
      return;
    }
    await Directory(target).create();
    for (final child in (await children(source)).entries) {
      if (child.value == _Kind.unsafe) {
        throw StateError('Unsafe entry: ${child.key}');
      }
      await copyTree(
        child.key,
        p.join(target, p.posix.basename(child.key)),
        child.value == _Kind.folder,
      );
    }
  }

  Future<void> changeKeys(
    String source,
    String? target, {
    required bool remove,
  }) async {
    final key = '$root/$source';
    final subtree = await keys('$key/');
    for (final old in subtree.isEmpty ? [key] : subtree) {
      if (target != null) {
        final value = await web!.getObject(old);
        await web!.add(value!, '$root/$target${old.substring(key.length)}');
      }
      if (remove) await web!.delete(old);
    }
  }

  Future<void> addWithReceipt(
    Object value,
    String key,
    String receiptKey,
    Uint8List receipt,
  ) async {
    if (web == null) throw StateError('Receipts are only supported on web');
    await web!.add(value, key);
    await web!.put(receipt, receiptKey);
  }
}
