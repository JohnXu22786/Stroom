import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:path/path.dart' as p;
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/file_record.dart';

/// Only old-format fixtures have content-addressed filenames.
String legacyFixtureHash(Uint8List bytes) => md5.convert(bytes).toString();

/// Use a fresh real library per test. Web tests exercise IndexedDB.
void useTestDirectories({bool widgets = false}) {
  setUp(() {
    final enabled = DirectoryMode.enabled;
    final previous = DirectoryMode.open;
    final base =
        kIsWeb ? null : Directory.systemTemp.createTempSync('library-');
    final db = 'stroom_test_${DateTime.now().microsecondsSinceEpoch}';
    DirectoryMode.enabled = true;
    DirectoryMode.open = (root) => kIsWeb
        ? DirectoryStore.web(root, databaseName: db)
        : widgets
            ? _WidgetDirectory(root, base!.path)
            : _TestDirectory(root, base!.path);
    addTearDown(() async {
      DirectoryMode.open = previous;
      DirectoryMode.enabled = enabled;
      beforeFolderLoad = null;
      readTextBytes = null;
      beforeTextWrite = null;
      if (base != null) {
        await base.delete(recursive: true);
      } else {
        await idbFactoryBrowser.deleteDatabase(db);
      }
    });
  });
}

Future<void> Function()? beforeFolderLoad;
Future<void> Function(String, Uint8List)? beforeTextWrite;
Future<Uint8List?> Function(String)? readTextBytes;

class _TestDirectory extends DirectoryStore {
  _TestDirectory(String root, String base)
      : super.native(root, documentsPath: base);
  @override
  Future<String> write(
    String path,
    Uint8List bytes, {
    bool replace = false,
    bool exact = false,
  }) async {
    if (root == 'texts') await beforeTextWrite?.call(path, bytes);
    return super.write(path, bytes, replace: replace, exact: exact);
  }

  @override
  Future<List<DirectoryEntry>> list([
    String folder = '',
    int? matchingSize,
  ]) async {
    if (root == 'texts') await beforeFolderLoad?.call();
    return super.list(folder, matchingSize);
  }

  @override
  Future<Uint8List> read(String path, {int? maxBytes}) async {
    if (root == 'texts' && readTextBytes != null) {
      return await readTextBytes!(path) ??
          (throw DirectoryEntryUnavailable(path));
    }
    return super.read(path, maxBytes: maxBytes);
  }
}

Future<String> putBytes(
  DirectoryLibrary library,
  String path,
  Uint8List bytes, {
  void Function()? beforeCommit,
}) async {
  beforeCommit?.call();
  final store = await library.store;
  try {
    await store.write(path, bytes, exact: true);
  } on DirectoryConflict {
    await store.write(path, bytes, replace: true);
  }
  return (await store.nativePath(path)) ?? path;
}

Future<String> putText(
  DirectoryLibrary library,
  String path,
  String text, {
  void Function()? beforeCommit,
}) =>
    putBytes(library, path, utf8.encode(text), beforeCommit: beforeCommit);

/// Seed the visible name, moving any bytes staged by an import fixture.
Future<T> seedFile<T extends FileRecord>(
  DirectoryLibrary<T> library,
  T record, {
  void Function()? beforeCommit,
}) async {
  final store = await library.store;
  final path = library.pathFor(record.folder, record.name, record.format);
  if (record.folder.isNotEmpty) {
    var parent = '';
    for (final part in record.folder.split('/')) {
      parent = parent.isEmpty ? part : '$parent/$part';
      try {
        await store.createFolder(parent, exact: true);
      } on DirectoryConflict {}
    }
  }
  beforeCommit?.call();
  final entries = await store.scanFiles();
  final staged = record is Hashable
      ? '${(record as Hashable).hash}.${record.format}'
      : null;
  final source = entries.containsKey(record.id) ? record.id : staged;
  if (source != null && source != path && entries.containsKey(source)) {
    await store.move(source, path);
  } else if (!entries.containsKey(path)) {
    await store.write(path, Uint8List(record.size));
  }
  return (await library.records()).singleWhere((entry) => entry.id == path);
}

/// Widget tests run in FakeAsync. Synchronous disk calls let pumpAndSettle
/// observe directory scans without a second event loop. Integration tests
/// use the real asynchronous DirectoryStore instead.
class _WidgetDirectory extends DirectoryStore {
  _WidgetDirectory(String root, this.base)
      : super.native(root, documentsPath: base) {
    Directory(_path('')).createSync(recursive: true);
  }
  final String base;
  String _path(String name) {
    if (name.isNotEmpty && !DirectoryStore.isValidPath(name))
      throw ArgumentError.value(name);
    return '$base/$root/$name';
  }

  void _requireDirectoryPath(String path) {
    var current = '';
    if (path.isEmpty) {
      if (FileSystemEntity.typeSync(_path(''), followLinks: false) !=
          FileSystemEntityType.directory) {
        throw DirectoryEntryUnavailable('Missing or unsafe entry: $path');
      }
      return;
    }
    for (final name in path.split('/')) {
      current = current.isEmpty ? name : '$current/$name';
      if (FileSystemEntity.typeSync(_path(current), followLinks: false) !=
          FileSystemEntityType.directory) {
        throw DirectoryEntryUnavailable('Missing or unsafe entry: $current');
      }
    }
  }

  String _key(FileSystemEntity e) => e.path
      .substring(_path('').length)
      .replaceAll(Platform.pathSeparator, '/');
  File _file(String name) {
    final file = File(_path(name));
    if (!file.existsSync()) throw DirectoryEntryUnavailable(name);
    return file;
  }

  @override
  Future<List<DirectoryEntry>> list([
    String folder = '',
    int? matchingSize,
  ]) async {
    if (root == 'texts') await beforeFolderLoad?.call();
    return [
      for (final e in Directory(_path(folder)).listSync(followLinks: false))
        if (e is Directory ||
            matchingSize == null ||
            e.statSync().size == matchingSize)
          (path: _key(e), isFolder: e is Directory),
    ];
  }

  @override
  Future<DirectoryFileStat> stat(String name) async {
    final s = _file(name).statSync();
    return (size: s.size, modified: s.modified);
  }

  @override
  Future<String> fingerprint(String name) async =>
      sha256.convert(_file(name).readAsBytesSync()).toString();

  @override
  Future<Map<String, DirectoryFileStat>> scanFiles() async => {
        for (final e in Directory(
          _path(''),
        ).listSync(recursive: true, followLinks: false))
          if (e is File) _key(e): await stat(_key(e)),
      };

  @override
  Future<DirectorySnapshot> scanSnapshot() async {
    final files = <String, DirectoryFileStat>{};
    final folders = <String>{};
    final root = Directory(_path(''));
    if (!root.existsSync()) return (files: files, folders: folders);
    for (final entity in root.listSync(recursive: true, followLinks: false)) {
      final path = _key(entity);
      if (entity is Directory) {
        folders.add(path);
      } else if (entity is File) {
        final info = entity.statSync();
        files[path] = (size: info.size, modified: info.modified);
      }
    }
    return (files: files, folders: folders);
  }

  @override
  Future<Uint8List> readPrefix(String path, int limit) async {
    final file = _file(path).openSync();
    try {
      return file.readSync(limit);
    } finally {
      file.closeSync();
    }
  }

  @override
  Future<String> nativeProbeVersion(String nativePath) async {
    final stat = FileStat.statSync(nativePath);
    return '${stat.size}:${stat.modified.microsecondsSinceEpoch}:${stat.changed.microsecondsSinceEpoch}';
  }

  @override
  Future<String?> nativePath(String name) async => _file(name).path;
  @override
  Future<Uint8List> read(String name, {int? maxBytes}) async {
    if (root == 'texts' && readTextBytes != null)
      return await readTextBytes!(name) ??
          (throw DirectoryEntryUnavailable(name));
    final f = _file(name);
    if (maxBytes != null && f.lengthSync() > maxBytes)
      throw DirectoryFileTooLarge(maxBytes);
    return f.readAsBytesSync();
  }

  @override
  Future<String> createFolder(
    String name, {
    bool exact = false,
    String? webReceiptKey,
    Future<Uint8List> Function(String targetPath)? webReceipt,
    String? ownershipToken,
  }) async {
    final dir = Directory(_path(name));
    if (dir.existsSync()) throw DirectoryConflict(name);
    dir.createSync();
    return name;
  }

  @override
  Future<String> writeStandalone(String path, Uint8List bytes,
          {bool exact = false}) =>
      write(path, bytes, exact: exact);

  String _version(String path) {
    final info = _file(path).statSync();
    return '${info.size}:${info.modified.microsecondsSinceEpoch}';
  }

  @override
  Future<void> deleteFileIfVersion(String path, String version,
      {Uint8List? expectedBytes}) async {
    if (_version(path) != version) throw DirectoryEntryUnavailable(path);
    _file(path).deleteSync();
  }

  @override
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
    Future<void> Function()? afterDestinationCheck,
  }) async {
    if (beforeStage != null || webReceiptKey != null || webReceipt != null) {
      throw UnsupportedError('Use real directories for staging and receipts');
    }
    await afterDestinationCheck?.call();
    if (expected != null && _version(expected.source) != expected.version) {
      throw DirectoryEntryUnavailable(expected.source);
    }
    if (expected != null &&
        expectedBytes != null &&
        !_sameBytes(_file(expected.source).readAsBytesSync(), expectedBytes)) {
      throw DirectoryEntryUnavailable(expected.source);
    }
    if (expected != null &&
        expectedFingerprint != null &&
        sha256.convert(_file(expected.source).readAsBytesSync()).toString() !=
            expectedFingerprint) {
      throw DirectoryEntryUnavailable(expected.source);
    }
    await write(path, bytes, exact: true, reserveCompanion: reserveCompanion);
    _file(path).setLastModifiedSync(modified);
    return _version(path);
  }

  @override
  Future<({String path, String version})> writeAvailableWithVersion(
    String path,
    Uint8List bytes,
    DateTime modified, {
    bool reserveCompanion = false,
  }) async {
    final target = await write(path, bytes, reserveCompanion: reserveCompanion);
    _file(target).setLastModifiedSync(modified);
    return (path: target, version: _version(target));
  }

  @override
  Future<String> write(
    String name,
    Uint8List bytes, {
    bool replace = false,
    bool exact = false,
    bool reserveCompanion = false,
  }) async {
    final original = name;
    var number = 2;
    while (!replace &&
        (FileSystemEntity.typeSync(_path(name), followLinks: false) !=
                FileSystemEntityType.notFound ||
            (reserveCompanion &&
                FileSystemEntity.typeSync(_path('$name.txt'),
                        followLinks: false) !=
                    FileSystemEntityType.notFound))) {
      if (exact) throw DirectoryConflict(name);
      final dot = original.lastIndexOf('.');
      final end = dot > original.lastIndexOf('/') ? dot : original.length;
      name =
          '${original.substring(0, end)} (${number++})${original.substring(end)}';
    }
    if (root == 'texts') await beforeTextWrite?.call(name, bytes);
    final f = File(_path(name));
    f.writeAsBytesSync(bytes);
    return name;
  }

  @override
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
    void verify(
        String name, String version, Uint8List? content, String? fingerprint) {
      final current = _file(name).readAsBytesSync();
      if (_version(name) != version ||
          (content != null && !_sameBytes(current, content)) ||
          (fingerprint != null &&
              sha256.convert(current).toString() != fingerprint)) {
        throw DirectoryEntryUnavailable(name);
      }
    }

    verify(source, before, expectedBytes, expectedFingerprint);
    if (guardPath != null) {
      if (guardVersion == null) throw StateError('Missing guard version');
      verify(guardPath, guardVersion, guardBytes, guardFingerprint);
    }
    final modified = DateTime.now();
    await prepare('${bytes.length}:${modified.microsecondsSinceEpoch}');
    if (guardPath != null) {
      verify(guardPath, guardVersion!, guardBytes, guardFingerprint);
      await afterPrimaryGuardCheck?.call();
    }
    verify(source, before, expectedBytes, expectedFingerprint);
    _file(path).writeAsBytesSync(bytes);
    _file(path).setLastModifiedSync(modified);
    return _version(path);
  }

  bool _sameBytes(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  @override
  Future<String> copy(
    String source,
    String destination, {
    bool? folder,
    bool exact = false,
  }) async {
    if (folder == true) {
      if (destination.isEmpty || !DirectoryStore.isValidPath(destination)) {
        throw ArgumentError.value(destination);
      }
      if (source.isEmpty || !DirectoryStore.isValidPath(source)) {
        throw ArgumentError.value(source);
      }
      _requireDirectoryPath(source);
      final sourceKey = directoryPathKey(p.posix.normalize(source));
      final destinationKey = directoryPathKey(p.posix.normalize(destination));
      if (destinationKey.startsWith('$sourceKey/')) {
        throw ArgumentError.value(destination);
      }
      final parent = p.posix.dirname(destination);
      final parentPath = parent == '.' ? '' : parent;
      _requireDirectoryPath(parentPath);
      var targetPath = destination;
      bool occupied(String path) {
        final name = p.posix.basename(path);
        return FileSystemEntity.typeSync(_path(path), followLinks: false) !=
                FileSystemEntityType.notFound ||
            Directory(_path(parentPath)).listSync(followLinks: false).any(
                (entry) =>
                    directoryPathKey(p.basename(entry.path)) ==
                    directoryPathKey(name));
      }

      if (occupied(targetPath)) {
        if (exact) throw DirectoryConflict(destination);
        final name = p.posix.basename(destination);
        var number = 2;
        do {
          final suffix = ' ($number)';
          final runes = name.runes.toList();
          while (utf8.encode('${String.fromCharCodes(runes)}$suffix').length >
                  255 &&
              runes.length > 1) {
            runes.removeLast();
          }
          final candidate = '${String.fromCharCodes(runes)}$suffix';
          number++;
          targetPath =
              parentPath.isEmpty ? candidate : '$parentPath/$candidate';
        } while (occupied(targetPath));
      }
      final sourceDirectory = Directory(_path(source));
      void validateDirectory(Directory directory) {
        for (final entry in directory.listSync(followLinks: false)) {
          final name = p.basename(entry.path);
          if (!DirectoryStore.isValidPath(name)) {
            throw DirectoryEntryUnavailable('Unsafe directory entry: $name');
          }
          if (entry is Directory) {
            validateDirectory(entry);
          } else if (entry is! File) {
            throw DirectoryEntryUnavailable('Unsafe directory entry: $name');
          }
        }
      }

      validateDirectory(sourceDirectory);
      final target = Directory(_path(targetPath));
      void copyDirectory(Directory from, Directory to) {
        to.createSync(recursive: true);
        for (final entry in from.listSync(followLinks: false)) {
          final name = p.basename(entry.path);
          if (entry is Directory) {
            copyDirectory(entry, Directory('${to.path}/$name'));
          } else if (entry is File) {
            entry.copySync('${to.path}/$name');
          } else {
            throw DirectoryEntryUnavailable('Unsafe directory entry: $name');
          }
        }
      }

      try {
        copyDirectory(sourceDirectory, target);
      } catch (_) {
        if (target.existsSync()) target.deleteSync(recursive: true);
        rethrow;
      }
      return targetPath;
    }
    return write(destination, await read(source), exact: exact);
  }

  @override
  Future<String> move(String name, String destination, {bool? folder}) async {
    if (folder == true) {
      Directory(_path(name)).renameSync(_path(destination));
    } else {
      _file(name).renameSync(_path(destination));
    }
    return destination;
  }

  @override
  Future<void> delete(
    String name, {
    bool fileOnly = false,
    bool folderOnly = false,
  }) async {
    if (folderOnly) {
      Directory(_path(name)).deleteSync(recursive: true);
    } else {
      _file(name).deleteSync();
    }
  }
}
