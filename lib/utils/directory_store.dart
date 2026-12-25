import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:idb_shim/idb_shim.dart';
import 'package:path/path.dart' as p;

import 'folder_path_utils.dart';
import 'web_file_store_blob_stub.dart'
    if (dart.library.js_interop) 'web_file_store_blob_web.dart' as blobs;

typedef DirectoryEntry = ({String path, bool isFolder});

// Fold both capital and lower-case forms such as ẞ and ß before comparison.
String _caseKey(String path) => path.toLowerCase().toUpperCase();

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
  DirectoryStore.native(this.root, {required String documentsPath})
      : _directory = p.join(documentsPath, root),
        _database = null {
    _validateRoot();
    if (!p.isAbsolute(documentsPath)) throw ArgumentError.value(documentsPath);
  }

  DirectoryStore.web(this.root, {String databaseName = 'stroom_directories'})
      : _directory = null,
        _database = databaseName {
    _validateRoot();
  }

  final String root;
  final String? _directory;
  final String? _database;

  static bool isValidPath(String path) =>
      path.split('/').every(_Session._valid);

  void _validateRoot() {
    if (!const {'pictures', 'videos', 'texts', 'tts_audio', 'attachments'}
        .contains(root)) {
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

  Future<String> createFolder(String path) => _run((s) async {
        final target = await s.destination(path, folder: true);
        if (s.web != null) {
          await s.web!.put(true, '$root/$target/');
        } else {
          await Directory(s.local(target)).create();
        }
        return target;
      }, write: true);

  Future<int> fileSize(String path) => _run((s) async {
        await s.require(path, folder: false);
        return s.fileSize(path);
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

  Future<String?> nativePath(String path) => _run((s) async {
        await s.require(path, folder: false);
        return s.web == null ? s.local(path) : null;
      });

  Future<String> write(String path, Uint8List bytes,
          {bool replace = false, bool exact = false}) =>
      _run((s) async {
        var target = path;
        if (replace) {
          await s.require(path, folder: false);
        } else {
          target = await s.destination(path, folder: false, exact: exact);
        }
        if (s.web != null) {
          // IndexedDB clones a view's entire backing buffer.
          final payload = bytes.length == bytes.buffer.lengthInBytes
              ? bytes
              : Uint8List.fromList(bytes);
          // Keep large attachments as Blobs so a bounded read can check
          // the size without first materializing the entire file.
          await s.web!.put(
              root == 'attachments' ? blobs.createBlob(payload) : payload,
              '$root/$target');
        } else {
          await s.stage(target, (temp) async {
            await File(temp).writeAsBytes(bytes, flush: true);
          });
        }
        return target;
      }, write: true);

  Future<String> copy(String source, String destination) =>
      _transfer(source, destination, move: false);

  Future<String> move(String source, String destination) =>
      _transfer(source, destination, move: true);

  Future<String> _transfer(String source, String path, {required bool move}) =>
      _run((s) async {
        final folder = await s.require(source);
        if (folder && _caseKey(path).startsWith('${_caseKey(source)}/')) {
          throw ArgumentError.value(path);
        }
        final target = await s.destination(path, folder: folder, exact: move);
        if (s.web != null) {
          await s.changeKeys(source, target, remove: move);
        } else if (move) {
          final entity =
              folder ? Directory(s.local(source)) : File(s.local(source));
          await entity.rename(s.local(target));
        } else {
          await s.stage(target, (temp) => s.copyTree(source, temp, folder));
        }
        return target;
      }, write: true);

  Future<void> delete(String path, {bool fileOnly = false}) => _run((s) async {
        final folder = await s.require(path, folder: fileOnly ? false : null);
        if (s.web != null) {
          await s.changeKeys(path, null, remove: true);
        } else if (folder) {
          await Directory(s.local(path)).delete(recursive: true);
        } else {
          await File(s.local(path)).delete();
        }
      }, write: true);

  // Include name selection in the critical section, even across instances.
  static Future<void> _pending = Future.value();

  Future<T> _run<T>(Future<T> Function(_Session) action, {bool write = false}) {
    if (_database != null) return _transaction(action, write);
    final result = _pending.then((_) async {
      final dir = _directory!;
      final type = await FileSystemEntity.type(dir, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        await Directory(dir).create();
      } else if (type != FileSystemEntityType.directory) {
        throw StateError('Invalid storage root: $root');
      }
      return action(_Session(dir, null));
    });
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<T> _transaction<T>(
      Future<T> Function(_Session) action, bool write) async {
    final db = await idbFactoryWeb.open(_database!, version: 1,
        onUpgradeNeeded: (event) {
      event.transaction.database.createObjectStore('entries');
    });
    try {
      final tx =
          db.transaction('entries', write ? idbModeReadWrite : idbModeReadOnly);
      final completed = tx.completed;
      // A failed request can also reject the transaction before we await it.
      completed.ignore();
      try {
        final result = await action(_Session(root, tx.objectStore('entries')));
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

class _Session {
  _Session(this.root, this.web);
  final String root;
  final ObjectStore? web;
  static const _temporary = '.stroom-tmp-';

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
        prefix, '${prefix.substring(0, prefix.length - 1)}0', false, true);
    return (await web!.getAllKeys(range)).cast<String>();
  }

  // The path was just established as an exact regular file by require()
  // or children(). Avoid enumerating all siblings again for each size.
  Future<int> fileSize(String path) async {
    if (web == null) return File(local(path)).length();
    final value = await web!.getObject('$root/$path');
    return blobs.blobByteLength(value) ?? (value as Uint8List).length;
  }

  Future<Map<String, _Kind>> children(String folder) async {
    final prefix = folder.isEmpty ? '' : '$folder/';
    final result = <String, _Kind>{};
    if (web != null) {
      final start = '$root/$prefix';
      for (final key in await keys(start)) {
        if (key == start) continue; // The folder's own marker.
        final directory = key.endsWith('/');
        final path =
            key.substring(root.length + 1, key.length - (directory ? 1 : 0));
        if (!path.substring(prefix.length).contains('/')) {
          result[path] = directory ? _Kind.folder : _Kind.file;
        }
      }
    } else {
      await for (final entity
          in Directory(local(folder)).list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (entity is Directory && name.startsWith(_temporary)) continue;
        result['$prefix$name'] =
            _valid(name) ? await _nativeKind(entity.path) : _Kind.unsafe;
      }
    }
    return result;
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

  Future<String> destination(String path,
      {required bool folder, bool exact = false}) async {
    _validate(path);
    final parent = FolderPathUtils.getParentFolderPath(path);
    if (parent.isNotEmpty) await require(parent, folder: true);
    // Name selection needs no stat calls on siblings.
    final prefix = parent.isEmpty ? '' : '$parent/';
    final occupied = web != null
        ? (await children(parent)).keys.map(_caseKey).toSet()
        : await Directory(local(parent))
            .list(followLinks: false)
            .map((entity) => _caseKey('$prefix${p.basename(entity.path)}'))
            .toSet();
    var ext = folder ? '' : p.posix.extension(path);
    final name = p.posix.basename(path);
    final stem = name.substring(0, name.length - ext.length).runes.toList();
    var candidate = path;
    var n = 2;
    while (occupied.contains(_caseKey(candidate)) ||
        (web == null &&
            await FileSystemEntity.type(local(candidate), followLinks: false) !=
                FileSystemEntityType.notFound)) {
      if (exact) throw DirectoryConflict(path);
      final number = ' (${n++})';
      // Keep at least one stem character, shortening an oversized extension
      // only when trimming the stem cannot make room for the number.
      while (
          utf8.encode(String.fromCharCodes(stem) + number + ext).length > 255) {
        if (stem.length > 1) {
          stem.removeLast();
        } else {
          final runes = ext.runes.toList()..removeLast();
          ext = String.fromCharCodes(runes).trimRight();
          if (ext == '.') ext = '';
        }
      }
      candidate = '$prefix${String.fromCharCodes(stem)}$number$ext';
      _validate(candidate);
    }
    return candidate;
  }

  Future<void> stage(String path, Future<void> Function(String) build) async {
    final target = local(path);
    final temp = await Directory(p.dirname(target)).createTemp(_temporary);
    try {
      final payload = p.join(temp.path, 'payload');
      await build(payload);
      final entity = await Directory(payload).exists()
          ? Directory(payload)
          : File(payload);
      await entity.rename(target);
    } finally {
      await temp.delete(recursive: true);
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
      await copyTree(child.key, p.join(target, p.posix.basename(child.key)),
          child.value == _Kind.folder);
    }
  }

  Future<void> changeKeys(String source, String? target,
      {required bool remove}) async {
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
}
