import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/directory_store.dart' show DirectoryEntryUnavailable;
import '../utils/web_file_store.dart';
import 'attachment_storage.dart';

List<dynamic> _decode(String source) => jsonDecode(source) as List;
String _encode(List<dynamic> data) => jsonEncode(data);
Uint8List? _thumbnail(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return null;
  return img.encodePng(img.copyResize(image, width: 160));
}

typedef AttachmentJson = Map<String, dynamic>;

typedef RecoveryKey = (String, String?, String);
typedef RecoveryEdit = ({AttachmentJson before, AttachmentJson? after});
typedef RecoveryEntry = ({AttachmentJson file, String? conversation});

/// Background scans publish verified files before updating live references.
/// Export uses the same resolver against a private copy of its snapshot.
class AttachmentRecovery {
  static const versionKey = 'attachmentRecoveryVersion';
  static const _version = '1';
  static const indexKey = 'attachmentRecoveryIndexV1';
  final _previous = <String, dynamic>{};
  final _current = <String, dynamic>{};

  @visibleForTesting
  static void Function(String)? onDigest;

  // Only startup has a deadline. Never race a write against startup:
  // a late preferences write could overwrite an edit made after launch.
  Stopwatch? _startup;
  final _bySize = <int, List<String>>{};
  static const _sizeHintsKey = 'pendingSizes';

  Duration? _checkBudget() {
    final clock = _startup;
    if (clock == null) return null;
    final remaining = const Duration(seconds: 3) - clock.elapsed;
    if (remaining <= Duration.zero) {
      throw TimeoutException('Attachment scan deferred');
    }
    return remaining;
  }

  Future<T> _scan<T>(Future<T> Function() read) {
    final remaining = _checkBudget();
    return remaining == null ? read() : read().timeout(remaining);
  }

  // Check the file identity even for references already seen on a previous
  // launch. Cache only actual measured values, never the expected digest.
  Future<({String hash, int size})?> _measure(String path,
      {bool publication = false}) async {
    if (key(path) == null) return null;
    String stamp;
    File? file;
    if (_web) {
      final revision = await _scan(() => WebFileStore.attachmentRevision(path));
      if (revision == null) return null;
      stamp = 'web:$revision';
    } else {
      file = await _scan<File>(() => _file(path));
      final stat = await _scan(file.stat);
      if (stat.type == FileSystemEntityType.notFound) {
        if (!await _scan(() => exists(path))) return null;
        throw const FileSystemException('Cannot stat attachment');
      }
      if (stat.type != FileSystemEntityType.file) return null;
      stamp = _stamp(stat);
    }
    final entry = _current[path] ?? _previous[path];
    if (!publication &&
        entry is List &&
        entry.length == 3 &&
        entry[0] == stamp &&
        entry[1] is String &&
        entry[2] is int) {
      _current[path] = entry;
      return (hash: entry[1] as String, size: entry[2] as int);
    }
    if (!publication) onDigest?.call(path);
    final String digest;
    final int length;
    if (file != null) {
      digest = await _scan(() => compute(_fileHash, file!.path));
      length = await _scan(file.length);
    } else {
      final bytes = await _scan(() => WebFileStore.read(path, readOnly: true));
      if (bytes == null) return null;
      digest = await _scan(() => compute(AttachmentStorage.computeHash, bytes));
      length = bytes.length;
    }
    _current[path] = [stamp, digest, length];
    return (hash: digest, size: length);
  }

  static final _oldName = RegExp(r'^[a-fA-F0-9]{32}_\d+\.[a-zA-Z0-9]+$');
  static final _digest = RegExp(r'^[a-fA-F0-9]{32}$');
  static bool get _web => kIsWeb || WebFileStore.isTestMode;
  final _owners = <String, int>{};
  final _copies = <String, String>{};
  bool _indexed = false;
  String? _enumeratedRoot;
  bool? _rootInitiallyPresent;
  final _embedded = <String, Uint8List>{};

  static String? key(Object? raw) {
    if (AttachmentStorage.directoryMode) {
      return raw is String && AttachmentStorage.relativePath(raw) != null
          ? raw
          : null;
    }
    if (raw is! String || raw.contains('\x00')) return null;
    final parts = raw.replaceAll('\\', '/').split('/');
    if (parts.length != 2 ||
        !{'attachments', 'temp_edited'}.contains(parts.first) ||
        parts.last.trim().isEmpty ||
        utf8.encode(parts.last).length > 255 ||
        RegExp(r'[\x00-\x1f]').hasMatch(parts.last) ||
        parts.last.contains(':') ||
        RegExp(r'^\.+ *$').hasMatch(parts.last)) {
      return null;
    }
    return parts.join('/');
  }

  static Future<Directory> _root() async {
    final root = Directory(
        p.join((await getApplicationDocumentsDirectory()).path, 'attachments'));
    if (await FileSystemEntity.isLink(root.path)) {
      throw const FileSystemException('Invalid attachment root');
    }
    return root;
  }

  static final _legacyEdit = RegExp(r'^temp_edited/edited_\d+_.+$');

  // Legacy composer edits were saved in the application cache. Only
  // consider this exact app-generated filename with a verified digest.
  static Future<File> _sourceFile(String path) async {
    if (!_legacyEdit.hasMatch(path)) return _file(path);
    final temp = await getTemporaryDirectory();
    final file = File(p.join(temp.path, p.posix.basename(path)));
    if (await FileSystemEntity.isLink(temp.path) ||
        await FileSystemEntity.isLink(file.path)) {
      throw const FileSystemException('Invalid legacy attachment link');
    }
    return file;
  }

  static Future<File> _file(String path) async {
    final file = File(p.join((await _root()).path, p.posix.basename(path)));
    if (await FileSystemEntity.isLink(file.path)) {
      throw const FileSystemException('Invalid attachment link');
    }
    return file;
  }

  static Future<Uint8List?> _read(String path) async {
    if (_web) return WebFileStore.read(path, readOnly: true);
    try {
      return await (await _file(path)).readAsBytes();
    } on PathNotFoundException {
      return null;
    }
  }

  /// Scan-local, exact names only. A fresh scan is taken before publication.
  static Future<Set<String>> availablePaths(Iterable<Object?> paths) async {
    final folders = <String>{};
    for (final raw in paths) {
      final path = raw is String ? AttachmentStorage.relativePath(raw) : null;
      if (path == null) continue;
      final parent = p.posix.dirname(path);
      folders.add(parent == '.' ? '' : parent);
    }
    final available = <String>{};
    if (folders.isEmpty) return available;
    final store = await AttachmentStorage.directory;
    for (final folder in folders) {
      try {
        for (final entry in await store.list(folder)) {
          if (entry.isFolder) continue;
          final path = 'attachments/${entry.path}';
          if (AttachmentStorage.relativePath(path) != null) available.add(path);
        }
      } on DirectoryEntryUnavailable {
        // A deleted or unsafe parent makes all references beneath it missing.
      }
    }
    return available;
  }

  static Future<bool> intact(AttachmentJson a) async {
    final path = key(a['storagePath']);
    if (path == null || !await exists(path)) return false;
    if (AttachmentStorage.directoryMode) return true;
    final hash = a['hash']?.toString().toLowerCase() ?? '';
    final size = a['fileSize'];
    if (!_digest.hasMatch(hash) || size is! int) return true;
    return _verified(path, hash, size);
  }

  static Future<bool> exists(String path) async {
    if (key(path) == null) return false;
    if (AttachmentStorage.directoryMode) {
      return await AttachmentStorage.directoryFileSize(path) != null;
    }
    if (_web) return WebFileStore.exists(path);
    try {
      final handle = await (await _file(path)).open();
      await handle.close();
      return true;
    } on PathNotFoundException {
      return false;
    }
  }

  static Future<bool> matches(AttachmentJson a, Uint8List bytes) async {
    final hash = a['hash'];
    return hash is String &&
        _digest.hasMatch(hash) &&
        a['fileSize'] == bytes.length &&
        await compute(AttachmentStorage.computeHash, bytes) ==
            hash.toLowerCase();
  }

  static Future<String> saveVerified(AttachmentJson a, Uint8List bytes) async {
    if (!await matches(a, bytes)) {
      throw const FormatException('Attachment mismatch');
    }
    if (AttachmentStorage.directoryMode) {
      final name = a['fileName'] as String? ?? 'file.bin';
      return AttachmentStorage.saveFile(
          AttachmentStorage.imageOutputName(name, a['mimeType'] as String?),
          bytes);
    }
    return AttachmentRecovery()
        ._save(a['fileName'] as String? ?? 'file.bin', bytes);
  }

  // A stable destination lets a retry reuse files published before the
  // corresponding preference checkpoint. Never overwrite an occupied path.
  static String _destination(String name, String hash, String? slot) {
    final ext = p.posix.extension(name);
    final safeExt =
        RegExp(r'^\.[a-zA-Z0-9]{1,12}$').hasMatch(ext) ? ext : '.bin';
    final stamp = slot == null ? DateTime.now().millisecondsSinceEpoch : 0;
    final id = slot == null
        ? const Uuid().v4()
        : const Uuid()
            .v5(Namespace.url.value, 'stroom/attachment/v1/$slot/$hash');
    return 'attachments/${hash}_${stamp}_$id$safeExt';
  }

  static Future<bool> _verified(String path, String hash, int size) async {
    if (_web) {
      final bytes = await _read(path);
      return bytes != null &&
          bytes.length == size &&
          await compute(AttachmentStorage.computeHash, bytes) == hash;
    }
    final file = await _file(path);
    return await file.length() == size &&
        await compute(_fileHash, file.path) == hash;
  }

  static Future<void> _discardPending(File pending) async {
    try {
      await pending.delete();
    } on PathNotFoundException {
      // The write failed before the file was created.
    }
  }

  Future<String> _save(String name, Uint8List bytes, {String? slot}) async {
    final hash =
        await _scan(() => compute(AttachmentStorage.computeHash, bytes));
    final path = _destination(name, hash, slot);
    if (!await _scan(() => exists(path))) {
      if (_web) {
        await WebFileStore.write(path, bytes);
      } else {
        final file = await _scan(() => _file(path));
        await AttachmentStorage.ensureRoot(file.parent);
        final pending = File('${file.path}.pending.${const Uuid().v4()}');
        try {
          await pending.writeAsBytes(bytes, flush: true);
          await pending.rename(file.path);
        } catch (_) {
          await _discardPending(pending);
          rethrow;
        }
      }
    }
    final saved = await _measure(path, publication: true);
    if (saved?.hash != hash || saved?.size != bytes.length) {
      throw const FileSystemException('Attachment copy failed verification');
    }
    return path;
  }

  Future<String> _publish(AttachmentJson a, String source, String slot) async {
    final hash = (a['hash'] as String).toLowerCase();
    final name = p.posix.basename(key(a['storagePath']) ?? source);
    if (_web) {
      final bytes = await _scan(() => _read(source));
      if (bytes == null || !await _scan(() => matches(a, bytes))) {
        throw const FileSystemException('Attachment changed during migration');
      }
      return _save(name, bytes, slot: slot);
    }
    final path = _destination(name, hash, slot);
    if (!await _scan(() => exists(path))) {
      final target = await _scan(() => _file(path));
      if (_legacyEdit.hasMatch(source)) {
        await AttachmentStorage.ensureRoot(target.parent);
      }
      final pending = await (await _scan(() => _sourceFile(source)))
          .copy('${target.path}.pending.${const Uuid().v4()}');
      try {
        if (await _scan(() => compute(_fileHash, pending.path)) != hash) {
          throw const FileSystemException(
              'Attachment changed during migration');
        }
        await pending.rename(target.path);
      } catch (_) {
        await _discardPending(pending);
        rethrow;
      }
    }
    final saved = await _measure(path, publication: true);
    if (saved?.hash != hash || saved?.size != a['fileSize']) {
      throw const FileSystemException('Attachment copy failed verification');
    }
    return path;
  }

  static Future<String> _fileHash(String path) async =>
      (await md5.bind(File(path).openRead()).first).toString();

  // Recheck the completed part of an interrupted directory scan in one
  // isolate call. A truncated file may have been replaced between launches.
  static Map<String, int> _refreshSizes(List<String> paths) {
    final sizes = <String, int>{};
    for (final path in paths) {
      try {
        sizes['attachments/${p.basename(path)}'] = File(path).lengthSync();
      } on PathNotFoundException {
        // The entry disappeared after listing.
        continue;
      }
    }
    return sizes;
  }

  static final _namedDigest = RegExp(r'^([a-fA-F0-9]{32})(?:[_.-]|$)');

  final _listed = <String>{};
  final _listedCandidates = <String, List<String>>{};

  void _rememberName(String path) {
    _listed.add(path);
    final hash = _namedDigest.firstMatch(p.posix.basename(path))?[1];
    if (hash != null) (_relatedPaths[hash.toLowerCase()] ??= {}).add(path);
  }

  Future<void> _index([int? size]) async {
    if (_web && !_indexed) {
      for (final prefix in ['attachments/', 'temp_edited/']) {
        for (final path
            in await _scan(() => WebFileStore.keysWithPrefix(prefix))) {
          if (key(path) == null) continue;
          _rememberName(path);
          final length = await _scan(() => WebFileStore.attachmentLength(path));
          if (length != null) (_bySize[length] ??= []).add(path);
        }
      }
    } else if (!_indexed) {
      final root = await _scan(_root);
      if (!await _scan(root.exists)) {
        _indexed = true;
        return;
      }
      final saved = _previous[_sizeHintsKey];
      final pending =
          saved is Map<String, dynamic> ? saved : <String, dynamic>{};
      _previous[_sizeHintsKey] = pending;
      final sizes = <String, int>{};
      final recheck = <String>[];
      for (final entity
          in await _scan(() => root.list(followLinks: false).toList())) {
        if (entity is! File) continue;
        final path = 'attachments/${p.basename(entity.path)}';
        _rememberName(path);
        if (pending[path] is int) {
          recheck.add(entity.path);
        } else {
          try {
            final length = await _scan(entity.length);
            pending[path] = length;
            sizes[path] = length;
          } on PathNotFoundException {
            continue;
          }
        }
      }
      if (recheck.isNotEmpty) {
        sizes.addAll(await _scan(() => compute(_refreshSizes, recheck)));
      }
      _enumeratedRoot = root.path;
      // Only a file of the missing original's size can match. Avoid
      // hashing large unrelated documents even if other chats use them.
      for (final entry in sizes.entries) {
        (_bySize[entry.value] ??= []).add(entry.key);
      }
    }
    _indexed = true;
    final sizes = size == null ? _bySize.keys.toList() : [size];
    for (final length in sizes) {
      for (final path in _bySize.remove(length) ?? const <String>[]) {
        final info = await _measure(path);
        if (info != null) _copies[info.hash] = path;
      }
    }
    _previous.remove(_sizeHintsKey);
  }

  Future<Uint8List?> findCopy(AttachmentJson a) async {
    final hash = a['hash'];
    if (hash is! String || !_digest.hasMatch(hash)) return null;
    if (AttachmentStorage.directoryMode) {
      // Explicit recovery only. Verify the selected bytes without maintaining
      // a digest index or inferring content from a filename.
      final size = a['fileSize'];
      if (size is! int || size < 0) return null;
      final store = await AttachmentStorage.directory;
      final folders = [''];
      while (folders.isNotEmpty && _valid) {
        for (final entry in await store.list(folders.removeLast(), size)) {
          if (entry.isFolder) {
            folders.add(entry.path);
            continue;
          }
          final path = 'attachments/${entry.path}';
          final bytes = await AttachmentStorage.readFile(path, maxBytes: size);
          if (bytes != null && await matches(a, bytes)) return bytes;
        }
      }
      return null;
    }
    await _index(a['fileSize'] as int?);
    final path = _copies[hash.toLowerCase()];
    if (path == null) return null;
    final bytes = await _read(path);
    return bytes != null && await matches(a, bytes) ? bytes : null;
  }

  static String? _managedKey(Object? raw) {
    final direct = key(raw);
    if (direct != null || raw is! String) return direct;
    // Never follow an old device's absolute path outside app storage.
    final parts = raw.replaceAll('\\', '/').split('/');
    if (parts.length < 2 ||
        parts.contains('..') ||
        !{'attachments', 'temp_edited'}.contains(parts[parts.length - 2]))
      return null;
    return key('attachments/${parts.last}');
  }

  // Any restore invalidates outstanding evidence, including scans that
  // started before the restore and finish after it.
  static bool _startupChecksPassed = false;
  static void setStartupChecksPassed(bool passed) {
    _startupChecksPassed = passed;
    _generation++;
  }

  static int _generation = 0;
  static int _restores = 0;
  static final _commits = <Future<void>>{};
  bool get current => _valid;

  static Future<T> duringRestore<T>(Future<T> Function() restore) async {
    _generation++;
    _restores++;
    try {
      await Future.wait(_commits);
      return await restore();
    } finally {
      _restores--;
      _generation++;
    }
  }

  final _started = _generation;
  bool get _valid => _restores == 0 && _started == _generation;

  // File.exists/stat collapse permission failures and absent paths. Only
  // ENOENT from opening the actual managed file is evidence of absence.
  Future<bool> _absent(String path) async {
    final file = await _scan(() => _file(path));
    try {
      await _scan(() async {
        final handle = await file.open();
        await handle.close();
      });
      return false;
    } on PathNotFoundException catch (error) {
      return error.osError?.errorCode == 2;
    }
  }

  // A second enumeration validates the size index before dropping any
  // reference. Check all missing sizes together, never hash other sizes.
  static Map<String, String>? _inventory(String root) {
    final result = <String, String>{};
    if (FileSystemEntity.isLinkSync(root)) return null;
    for (final entity in Directory(root).listSync(followLinks: false)) {
      final name = p.basename(entity.path);
      if (entity is Directory && name == 'temp_compressed') {
        for (final file
            in entity.listSync(recursive: true, followLinks: false)) {
          if (file is Link) return null;
          if (file is File) {
            result['preview/${p.basenameWithoutExtension(file.path)}'] = '';
          }
        }
        continue;
      }
      if (entity is! File || key('attachments/$name') == null) {
        return null;
      }
      final stat = entity.statSync();
      if (stat.type != FileSystemEntityType.file) return null;
      result['attachments/$name'] = _stamp(stat);
    }
    return result;
  }

  static String _stamp(FileStat stat) =>
      '${stat.size}:${stat.modified.microsecondsSinceEpoch}:${stat.changed.microsecondsSinceEpoch}';

  final _possibleLosses = <AttachmentJson, String>{};

  Future<Set<AttachmentJson>> _confirmedLosses() async {
    if (_possibleLosses.isEmpty || !_valid || !_startupChecksPassed) return {};
    final losses = Map.of(_possibleLosses);
    _possibleLosses.clear();
    final absent = <String>{};
    final paths = losses.values.toSet().toList();
    for (var i = 0; i < paths.length; i += 16) {
      await Future.wait(paths.skip(i).take(16).map((path) async {
        if (await _absent(path)) absent.add(path);
      }));
    }
    final root = await _scan(_root);
    if (_enumeratedRoot != root.path ||
        AttachmentStorage.createdThisSession(root.path) ||
        !await _scan(root.exists)) return {};
    final snapshot = await _scan(() => compute(_inventory, root.path));
    if (snapshot == null || !_valid) return {};
    final unsafeSizes = <int>{};
    final available = <String>{};
    for (final entry in snapshot.entries) {
      if (entry.key.startsWith('preview/')) {
        available.add(entry.key.substring(8).toLowerCase());
        continue;
      }
      final named = _namedDigest.firstMatch(p.posix.basename(entry.key))?[1];
      if (named != null) available.add(named.toLowerCase());
      final measured = _current[entry.key];
      if (measured is! List || measured.first != entry.value) {
        unsafeSizes.add(int.parse(entry.value.split(':').first));
      } else {
        available.add(measured[1] as String);
      }
    }
    final confirmed = {
      for (final a in losses.keys)
        if (absent.contains(losses[a]) &&
            !snapshot.containsKey(losses[a]) &&
            !unsafeSizes.contains(a['fileSize']) &&
            !available.contains((a['hash'] as String).toLowerCase()))
          a,
    };
    final retained = <String, bool>{};
    confirmed.removeWhere((a) {
      final hash = (a['hash'] as String).toLowerCase();
      return retained[hash] ??=
          _relatedPaths[hash]?.any(snapshot.containsKey) ?? false;
    });
    for (final a in confirmed) {
      _losses[a] = losses[a]!;
    }
    return confirmed;
  }

  final _losses = <AttachmentJson, String>{};

  Future<void> revalidate(
      [Iterable<AttachmentJson?> repairs = const []]) async {
    if (!_valid) throw StateError('Restore started');
    _startup?.reset();
    final files = repairs.whereType<AttachmentJson>();
    final available = AttachmentStorage.directoryMode && files.isNotEmpty
        ? await availablePaths(files.map((file) => file['storagePath']))
        : null;
    for (final repair in files) {
      if (available != null) {
        if (available.contains(repair['storagePath']) ==
            (repair['missingOriginal'] == true)) {
          throw StateError('Attachment availability changed. Please retry.');
        }
        continue;
      }
      if (repair['missingOriginal'] == true) continue;
      final path = key(repair['storagePath']);
      final hash = repair['hash']?.toString().toLowerCase() ?? '';
      if (path == null || !_digest.hasMatch(hash)) continue;
      final info = await _measure(path);
      if (info == null ||
          info.hash != hash ||
          info.size != repair['fileSize']) {
        throw StateError('Attachment changed before publication');
      }
    }
    if (_losses.isEmpty) return;
    for (final edit in _editStamps.entries) {
      final file = await _scan(() => _sourceFile(edit.key));
      if (await _editStamp(file) != edit.value) {
        throw StateError('Legacy edit changed. Please retry.');
      }
    }
    _possibleLosses.addAll(_losses);
    if ((await _confirmedLosses()).length != _losses.length) {
      throw StateError('Attachment availability changed. Please retry.');
    }
  }

  // A draft or a legacy edit in a later batch may hold a missing
  // message's only intact copy. Index metadata before making decisions.
  final _alternatives = <String, List<AttachmentJson>>{};
  final _unverified = <(String?, String?)>{};
  final _payloads = <int, Set<String>>{};
  final _allSources = <(String?, String?)>{};
  final _pendingEdits = <String>{};
  final _editsBySize = <int, List<String>>{};
  final _editStamps = <String, String?>{};

  Future<String?> _editStamp(File file) async {
    final stat = await _scan(file.stat);
    if (stat.type == FileSystemEntityType.file) return _stamp(stat);
    if (stat.type == FileSystemEntityType.notFound) {
      try {
        await _scan(() async {
          final handle = await file.open();
          await handle.close();
        });
      } on PathNotFoundException catch (error) {
        if (error.osError?.errorCode == 2) return null;
        rethrow;
      }
    }
    throw const FileSystemException('Legacy edit unavailable');
  }

  // Legacy drafts may omit their digest. Derive one from the candidate
  // bytes once. The target still has to supply its own matching digest.
  Future<void> _indexUnverified(int? size) async {
    // Draft compression changes the digest. Consider the actual payload,
    // even when the draft declares a different original. Deduplicate by
    // encoded value and skip unrelated sizes.
    final lengths =
        size == null ? _payloads.keys.toList() : [(size + 2) ~/ 3 * 4];
    for (final length in lengths) {
      for (final payload in _payloads.remove(length) ?? const <String>{}) {
        _unverified.add((null, payload));
      }
    }
    while (_pendingEdits.isNotEmpty) {
      final path = _pendingEdits.first;
      final file = await _scan(() => _sourceFile(path));
      final stamp = await _editStamp(file);
      _editStamps[path] = stamp;
      if (stamp != null) {
        (_editsBySize[int.parse(stamp.split(':').first)] ??= []).add(path);
      }
      _pendingEdits.remove(path);
    }
    for (final length in size == null ? _editsBySize.keys.toList() : [size]) {
      for (final edit in _editsBySize.remove(length) ?? const <String>[]) {
        _unverified.add((edit, null));
      }
    }
    while (_unverified.isNotEmpty) {
      final source = _unverified.first;
      final (edit, encoded) = source;
      if (edit != null) {
        final file = await _scan(() => _sourceFile(edit));
        final hash = await _scan(() => compute(_fileHash, file.path));
        (_alternatives[hash] ??= []).add({'storagePath': edit});
      }
      if (encoded != null && encoded.length <= 1500 * 1024 ~/ 3 * 4) {
        try {
          final bytes = base64Decode(encoded);
          final hash =
              await _scan(() => compute(AttachmentStorage.computeHash, bytes));
          (_alternatives[hash] ??= []).add({'base64Data': encoded});
        } on FormatException {
          // An invalid string cannot supply original bytes.
        }
      }
      _unverified.remove(source);
    }
  }

  final _relatedSizes = <String, Set<int>>{};
  final _relatedPaths = <String, Set<String>>{};
  void _rememberSource(AttachmentJson a) {
    final payload = a['base64Data'];
    if (payload is String && payload.length <= 1500 * 1024 ~/ 3 * 4) {
      _allSources.add((null, payload));
      (_payloads[payload.length] ??= {}).add(payload);
    }
    final edit = key(a['storagePath']);
    if (!_web && edit != null && _legacyEdit.hasMatch(edit)) {
      _pendingEdits.add(edit);
      _allSources.add((edit, null));
    }
    final hash = a['hash'];
    if (hash is! String || !_digest.hasMatch(hash)) return;
    final digest = hash.toLowerCase();
    final size = a['fileSize'];
    final path = _managedKey(a['storagePath']);
    if (size is int && size > 0) (_relatedSizes[digest] ??= {}).add(size);
    if (path != null) {
      final candidates = _relatedPaths[digest] ??= {};
      if (_web) candidates.add(path);
      candidates.add('attachments/${p.posix.basename(path)}');
    }
    if (a['base64Data'] is String ||
        (!_web && _legacyEdit.hasMatch(key(a['storagePath']) ?? ''))) {
      (_alternatives[hash.toLowerCase()] ??= []).add(Map.of(a));
    }
  }

  // A size mismatch makes a negative size-filtered search inconclusive.
  bool _ambiguous(String hash) =>
      _alternatives.containsKey(hash) || (_relatedSizes[hash]?.length ?? 0) > 1;

  Future<({String path, String hash})?> _resolve(AttachmentJson a) async {
    final raw = a['storagePath'];
    final managed = _managedKey(raw);
    final legacy = !_web && managed != null && _legacyEdit.hasMatch(managed);
    final path = legacy ? 'attachments/${p.posix.basename(managed)}' : managed;
    final hash = a['hash']?.toString().toLowerCase() ?? '';
    final size = a['fileSize'];
    final knownHash = _digest.hasMatch(hash);
    if (!knownHash && a['missingOriginal'] == true) return null;
    if (!_web && (path != null || knownHash)) {
      // Publishing a recovered edit can itself create the directory. Its
      // new contents say nothing about files missing before that repair.
      _rootInitiallyPresent ??=
          await _scan(() async => (await _root()).exists());
    }
    final info = path == null ? null : await _measure(path);
    if (info != null &&
        (size is! int || size <= 0 || info.size == size) &&
        (!knownHash || info.hash == hash) &&
        (raw == path || knownHash)) {
      if (knownHash && (size is! int || size <= 0)) {
        a['fileSize'] = info.size;
      }
      return (path: path!, hash: info.hash);
    }
    if (!knownHash) return null;
    final knownSize = size is int && size > 0;
    await _indexUnverified(knownSize ? size : null);
    for (final source in _alternatives[hash] ?? const <AttachmentJson>[]) {
      final edit = key(source['storagePath']);
      if (!_web && edit != null && _legacyEdit.hasMatch(edit)) {
        final file = await _scan(() => _sourceFile(edit));
        final stat = await _scan(file.stat);
        if (stat.type == FileSystemEntityType.file &&
            (!knownSize || stat.size == size) &&
            await _scan(() => compute(_fileHash, file.path)) == hash) {
          a['fileSize'] = stat.size;
          return (path: edit, hash: hash);
        }
      }
      // The composer stores up to 1500 KiB per draft. An older record may
      // lack a size, so compare the actual decoded bytes with the digest.
      final encoded = source['base64Data'];
      if (encoded is String && encoded.length <= 1500 * 1024 ~/ 3 * 4) {
        try {
          final bytes = base64Decode(encoded);
          if ((!knownSize || bytes.length == size) &&
              await _scan(
                      () => compute(AttachmentStorage.computeHash, bytes)) ==
                  hash) {
            final name = _destination(
                a['fileName'] is String ? a['fileName'] as String : 'file.bin',
                hash,
                'embedded/${a['id']}');
            _embedded[name] = bytes;
            a['fileSize'] = bytes.length;
            return (path: name, hash: hash);
          }
        } on FormatException {
          // Keep the payload and continue looking for a verified copy.
        }
      }
    }
    final absent = knownSize &&
        _startupChecksPassed &&
        !_web &&
        _rootInitiallyPresent == true &&
        !_ambiguous(hash) &&
        path != null &&
        path == raw &&
        info == null &&
        a['base64Data'] == null &&
        a['thumbnailPath'] == null &&
        await _absent(path);
    // A digest-bearing name or another reference is a candidate even
    // when its actual size disagrees with old metadata. In that case
    // retain the reference instead of publishing or detaching it.
    final hints = _relatedSizes[hash] ?? const <int>{};
    if (hints.isEmpty) await _index(-1);
    for (final hint in hints) {
      await _index(hint);
    }
    final candidates = <String>{
      if (_copies[hash] != null) _copies[hash]!,
      ...(_listedCandidates[hash] ??= (_relatedPaths[hash] ?? const <String>{})
          .where(_listed.contains)
          .toList()),
    };
    for (final candidate in candidates) {
      if (candidate == path) continue;
      final measured = await _measure(candidate);
      if (measured != null && measured.hash == hash) {
        if (knownSize && size != measured.size) return null;
        a['fileSize'] = measured.size;
        return (path: candidate, hash: hash);
      }
    }
    if (absent) _possibleLosses[a] = path;
    return null;
  }

  Future<void> _repair(
      AttachmentJson a, String? conversation, int index) async {
    final raw = a['storagePath'];
    final path = _managedKey(raw);
    final shared = path != null && _owners[p.posix.basename(path)] != index;
    final slot = jsonEncode([conversation, a['id'], index, path]);
    final resolved = await _resolve(a);
    if (resolved == null) {
      if (_web) a['storagePath'] = path ?? '';
      a['missingOriginal'] = true;
    } else {
      final candidate = resolved.path;
      final payload = _embedded.remove(candidate);
      if (payload != null) {
        a['storagePath'] = await _save(candidate, payload, slot: slot);
      } else if (a['hash'] is String &&
          _digest.hasMatch(a['hash'] as String) &&
          a['fileSize'] is int &&
          (a['fileSize'] as int) >= 0 &&
          (candidate != raw ||
              candidate.contains('.pending.') ||
              shared ||
              candidate.startsWith('temp_edited/') ||
              _oldName.hasMatch(p.posix.basename(candidate)))) {
        a['storagePath'] = await _publish(a, candidate, slot);
      }
      a.remove('missingOriginal');
    }
    final thumb = _managedKey(a['thumbnailPath']);
    if (thumb != null) a['thumbnailPath'] = thumb;
    if (a['thumbnailPath'] != null &&
        (thumb == null || !await _scan(() => exists(thumb)))) {
      a.remove('thumbnailPath');
      if (a['fileType'] == 'image' && a['missingOriginal'] != true) {
        final bytes = await _scan(() => _read(a['storagePath'] as String));
        if (bytes != null) {
          final preview = await _scan(() => compute(_thumbnail, bytes));
          if (preview != null) {
            a['thumbnailPath'] =
                await _save('preview.png', preview, slot: 'thumb/$slot');
          }
        }
      }
    }
    if (a['missingOriginal'] == true &&
        a['thumbnailPath'] == null &&
        a['fileType'] == 'image' &&
        conversation != null) {
      final hash = a['hash'];
      if (hash is String && _digest.hasMatch(hash)) {
        if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(conversation)) return;
        for (final ext in ['png', 'jpg']) {
          final relative = 'temp_compressed/$conversation/$hash.$ext';
          Uint8List? cache;
          if (_web) {
            cache = await _scan(() => WebFileStore.read(relative));
          } else {
            final root = await _scan(_root);
            final file = File(p.joinAll([root.path, ...relative.split('/')]));
            if (await _scan(file.exists) &&
                p.isWithin(await _scan(root.resolveSymbolicLinks),
                    await _scan(file.resolveSymbolicLinks))) {
              cache = await _scan(file.readAsBytes);
            }
          }
          if (cache == null) continue;
          _possibleLosses.remove(a);
          final preview = await _scan(() => compute(_thumbnail, cache!));
          if (preview == null) continue;
          a['thumbnailPath'] =
              await _save('preview.png', preview, slot: 'thumb/$slot');
          break;
        }
      }
    }
  }

  static Iterable<AttachmentJson> attachments(AttachmentJson c) sync* {
    final messages = c['messages'];
    if (messages is List) {
      for (final m in messages.whereType<AttachmentJson>()) {
        final list = m['attachments'];
        if (list is List) yield* list.whereType<AttachmentJson>();
      }
    }
    final drafts = c['draftAttachments'];
    if (drafts is List) yield* drafts.whereType<AttachmentJson>();
  }

  static Set<String> _referencedHashes(String source) =>
      RegExp(r'[a-fA-F0-9]{32}')
          .allMatches(source)
          .map((m) => m[0]!.toLowerCase())
          .toSet();

  // Only discard derived caches whose digest is absent from the entire
  // snapshot. Retain any possible preview of a missing original.
  Future<void> _cleanCaches(String source) async {
    final referenced = await _scan(() => compute(_referencedHashes, source));
    final cache =
        RegExp(r'^temp_compressed/[a-zA-Z0-9_-]+/([a-f0-9]{32})\.(?:png|jpg)$');
    bool stale(String path) {
      final hash = cache.firstMatch(path)?.group(1);
      return hash != null && !referenced.contains(hash);
    }

    if (_web) {
      for (final path in await _scan(
          () => WebFileStore.keysWithPrefix('temp_compressed/'))) {
        if (stale(path)) {
          _checkBudget();
          await WebFileStore.delete(path);
        }
      }
      return;
    }
    final root = await _scan(_root);
    final dir = Directory(p.join(root.path, 'temp_compressed'));
    if (!await _scan(dir.exists) ||
        await _scan(() => FileSystemEntity.isLink(dir.path))) {
      return;
    }
    for (final file in await _scan(
        () => dir.list(recursive: true, followLinks: false).toList())) {
      if (file is File &&
          stale(p
              .relative(file.path, from: root.path)
              .split(p.separator)
              .join('/'))) {
        _checkBudget();
        await file.delete();
      }
    }
  }

  static String _encodeIndex(Map<String, dynamic> index) => jsonEncode(index);

  static void _detach(List<dynamic> data, Set<AttachmentJson> lost) {
    if (lost.isEmpty) return;
    for (final c in data.whereType<AttachmentJson>()) {
      final drafts = c['draftAttachments'];
      if (drafts is List) drafts.removeWhere(lost.contains);
      final messages = c['messages'];
      if (messages is! List) continue;
      for (final message in messages.whereType<AttachmentJson>()) {
        final list = message['attachments'];
        if (list is! List) continue;
        final ids = list
            .whereType<AttachmentJson>()
            .where(lost.contains)
            .map((a) => a['id'])
            .whereType<String>()
            .toSet();
        list.removeWhere(lost.contains);
        final parts = message['orderedParts'];
        if (parts is List && ids.isNotEmpty) {
          ids.removeAll(list.whereType<AttachmentJson>().map((a) => a['id']));
          parts.removeWhere((part) =>
              part is Map &&
              part['type'] == 'attachment' &&
              ids.contains(part['attachmentId']));
        }
      }
    }
  }

  // Patch the persisted JSON, not a round trip through the chat model.
  // Unrecognized fields and records must survive incidental maintenance.
  Future<(String, Set<RecoveryKey>)> patchSnapshot(
      String source, Map<RecoveryKey, RecoveryEdit> edits) {
    final searched = <String, Set<String>>{};
    for (final edit in edits.values) {
      if (edit.after != null) continue;
      final hash = (edit.before['hash'] as String).toLowerCase();
      searched[hash] = _relatedPaths[hash] ?? const {};
    }
    return compute(_patchSnapshot, (source, edits, searched, _allSources));
  }

  static (String, Set<RecoveryKey>) _patchSnapshot(
      (
        String,
        Map<RecoveryKey, RecoveryEdit>,
        Map<String, Set<String>>,
        Set<(String?, String?)>
      ) input) {
    final data = _decode(input.$1);
    final edits = input.$2;
    // A concurrent draft save or a record skipped by model decoding can
    // introduce a new source after the live index was built. Defer that
    // loss to a fresh search rather than detaching a recoverable file.
    final latest = AttachmentRecovery();
    if (edits.values.any((edit) => edit.after == null)) {
      for (final c in data.whereType<AttachmentJson>()) {
        attachments(c).forEach(latest._rememberSource);
      }
    }
    final newSources = !input.$4.containsAll(latest._allSources);
    final matched = <RecoveryKey>{};
    final changedSources = <String, bool>{};
    final lost = <AttachmentJson>{};
    void patch(String chat, String? message, Object? list) {
      if (list is! List) return;
      for (final a in list.whereType<AttachmentJson>()) {
        final id = a['id'];
        if (id is! String) continue;
        final key = (chat, message, id);
        final edit = edits[key];
        if (edit == null) continue;
        if ((a['storagePath'] ?? '') != edit.before['storagePath'] ||
            (a['fileSize'] ?? 0) != edit.before['fileSize'] ||
            (a['hash'] ?? '') != edit.before['hash'] ||
            a['base64Data'] != edit.before['base64Data'] ||
            a['thumbnailPath'] != edit.before['thumbnailPath'] ||
            (a['missingOriginal'] == true) !=
                (edit.before['missingOriginal'] == true)) {
          continue;
        }
        if (edit.after == null) {
          final hash = (a['hash'] as String).toLowerCase();
          final paths = latest._relatedPaths[hash] ?? const <String>{};
          if (changedSources[hash] ??= newSources ||
              latest._ambiguous(hash) ||
              !input.$3[hash]!.containsAll(paths)) {
            continue;
          }
        }
        if (!matched.add(key)) throw StateError('Ambiguous attachment');
        final after = edit.after;
        if (after == null) {
          lost.add(a);
        } else {
          for (final field in [
            'fileSize',
            'storagePath',
            'missingOriginal',
            'thumbnailPath'
          ]) {
            if (after.containsKey(field)) {
              a[field] = after[field];
            } else {
              a.remove(field);
            }
          }
        }
      }
    }

    for (final c in data.whereType<AttachmentJson>()) {
      final id = c['id'];
      if (id is! String) continue;
      patch(id, null, c['draftAttachments']);
      final messages = c['messages'];
      if (messages is! List) continue;
      for (final m in messages.whereType<AttachmentJson>()) {
        if (m['id'] is String) patch(id, m['id'] as String, m['attachments']);
      }
    }
    _detach(data, lost);
    return (_encode(data), matched);
  }

  static Future<void> _applyChanges(
    Future<void> Function(Map<AttachmentJson, AttachmentJson?> changes) apply,
    Map<AttachmentJson, AttachmentJson?> changes,
  ) async {
    final write = apply(changes);
    // A restore needs the ordering barrier, not the scan's error.
    final settled = write.catchError((Object _) {});
    _commits.add(settled);
    try {
      await write;
    } finally {
      _commits.remove(settled);
    }
  }

  static Future<void> run({
    AttachmentRecovery? session,
    List<RecoveryEntry>? live,
    Future<void> Function(Map<AttachmentJson, AttachmentJson?> changes)? apply,
  }) async {
    final recovery = session ?? AttachmentRecovery();
    if (AttachmentStorage.directoryMode) {
      // The live provider owns publication. Never detach a reference, guess
      // a replacement or write the old startup index for a missing path.
      if (live == null || apply == null) return;
      final changes = <AttachmentJson, AttachmentJson?>{};
      final available =
          await availablePaths(live.map((entry) => entry.file['storagePath']));
      for (final entry in live) {
        if (!recovery.current) return;
        final file = entry.file;
        final missing = !available.contains(file['storagePath']);
        if (missing == (file['missingOriginal'] == true)) continue;
        final updated = Map<String, dynamic>.of(file);
        if (missing) {
          updated['missingOriginal'] = true;
        } else {
          updated.remove('missingOriginal');
        }
        changes[file] = updated;
      }
      if (!recovery.current || changes.isEmpty) return;
      await _applyChanges(apply, changes);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final migrated = prefs.getString(versionKey) == _version;
    var source = live == null ? prefs.getString('conversations') : null;
    if (live == null && source == null) return;
    final data = source == null ? [] : await compute(_decode, source);
    final previous = prefs.getString(indexKey);
    if (previous != null) {
      try {
        final cached = await compute(jsonDecode, previous);
        if (cached is Map<String, dynamic>) recovery._previous.addAll(cached);
      } on FormatException {
        // An interrupted index write is recoverable from the files.
      }
    }
    final changes = <AttachmentJson, AttachmentJson?>{};

    Future<void> commit() async {
      if (!recovery._valid) throw StateError('Restore started');
      if (changes.isEmpty) return;
      final lost = await recovery._confirmedLosses();
      if (!recovery._valid) throw StateError('Restore started');
      changes.updateAll((_, value) => lost.contains(value) ? null : value);
      if (apply != null) {
        await _applyChanges(apply, changes);
      } else {
        for (final entry in changes.entries) {
          if (entry.value != null) {
            entry.key
              ..clear()
              ..addAll(entry.value!);
          }
        }
        _detach(data, changes.keys.where((a) => changes[a] == null).toSet());
        final next = await compute(_encode, data);
        if (!recovery._valid ||
            prefs.getString('conversations') != source ||
            !await prefs.setString('conversations', next)) {
          throw StateError('Conversation snapshot changed');
        }
        source = next;
      }
      recovery._losses.clear();
      changes.clear();
    }

    final entries = live ??
        [
          for (final c in data.whereType<AttachmentJson>())
            for (final a in attachments(c))
              (
                file: a,
                conversation: c['id'] is String ? c['id'] as String : null
              ),
        ];
    // Ownership follows the snapshot even when a retry starts midway.
    for (var i = 0; i < entries.length; i++) {
      if (i % 256 == 255) await Future<void>.delayed(Duration.zero);
      recovery._rememberSource(entries[i].file);
      final path = _managedKey(entries[i].file['storagePath']);
      if (path != null) recovery._owners[p.posix.basename(path)] ??= i;
    }
    recovery._startup = Stopwatch()..start();
    // A persistently slow lookup must not starve every subsequent repair.
    // This hint changes only traversal order, never the stable copy slot.
    const cursor = 'nextAttachment';
    final start = recovery._previous.remove(cursor);
    var index =
        start is int && start >= 0 && start < entries.length ? start : 0;
    final first = index;
    Future<void> checkpoint() async {
      final partial = await compute(_encodeIndex,
          {...recovery._previous, ...recovery._current, cursor: index});
      if (recovery._valid && partial != prefs.getString(indexKey)) {
        await prefs.setString(indexKey, partial);
      }
    }

    try {
      for (var count = 0; count < entries.length; count++) {
        final entry = entries[index];
        final a = entry.file;

        // An interrupted lookup must not persist a normalized path or
        // missing marker from an incomplete repair.
        final repaired = Map<String, dynamic>.of(a);
        if (!recovery._valid) return;
        try {
          await recovery._repair(repaired, entry.conversation, index);
          if (!mapEquals(a, repaired) ||
              recovery._possibleLosses.containsKey(repaired)) {
            changes[a] = repaired;
          }
        } on FileSystemException {
          // An inaccessible entry is not evidence of loss. Retry next launch.
          recovery._possibleLosses.remove(repaired);
        }
        index = (index + 1) % entries.length;
        if ((count + 1) % 100 == 0 && count + 1 < entries.length) {
          recovery._startup!.reset();
          await commit();
          await checkpoint();
          await Future<void>.delayed(const Duration(milliseconds: 16));
          recovery._startup!.reset();
        }
      }
      recovery._startup!.reset();
      await commit();
      if (live == null &&
          !migrated &&
          !_web &&
          recovery._owners.isNotEmpty &&
          await recovery._scan(() async => (await _root()).exists())) {
        final root = await recovery._scan(_root);
        final cutoff = DateTime.now().subtract(const Duration(days: 1));
        for (final file in await recovery
            ._scan(() => root.list(followLinks: false).toList())) {
          final name = p.basename(file.path);
          if (file is File &&
              RegExp(r'^[a-f0-9]{32}_\d+_[0-9a-f-]{36}\.[a-zA-Z0-9]+\.pending\.[0-9a-f-]{36}$')
                  .hasMatch(name) &&
              !source!.contains(name) &&
              (await recovery._scan(file.lastModified)).isBefore(cutoff)) {
            await file.delete();
          }
        }
      }
      if (live == null && prefs.getString('conversations') != source) {
        throw StateError('Conversation snapshot changed');
      }
      if (!migrated) {
        if (source != null && recovery._owners.isNotEmpty) {
          await recovery._cleanCaches(source!);
        }
        await prefs.setString(versionKey, _version);
      }
    } on TimeoutException {
      // A timed-out revalidation must not be retried as a normal write.
      changes.removeWhere((_, value) => value == null);
      recovery._possibleLosses.clear();
      recovery._losses.clear();
      await commit();
      // Reuse verified stamps on retry, including an interrupted first run.
      // Leave the migration marker and cleanup until a complete pass.
      if (index == first && entries.isNotEmpty) {
        index = (index + 1) % entries.length;
      }
      await checkpoint();
      return;
    }
    final encoded = await compute(_encodeIndex, recovery._current);
    if (recovery._valid && prefs.getString(indexKey) != encoded) {
      await prefs.setString(indexKey, encoded);
    }
  }
}

/// Read-only view of exactly the conversation snapshot the user reviewed.
/// Never run the startup repair routine or persist this projection.
class AttachmentExportCheck {
  AttachmentExportCheck._(this._original, this._snapshot, this.issueCount,
      this.excluded, this.files, this._scan);
  final AttachmentRecovery _scan;
  final String? _original;
  final String? _snapshot;
  final int issueCount;
  final Set<String> excluded;

  final Map<String, ({String source, String hash})> files;

  bool requiresMemory(String name) =>
      _scan._embedded.containsKey(name) ||
      AttachmentRecovery._legacyEdit.hasMatch(files[name]!.source);

  Future<Uint8List> readVerified(String name) async {
    final expected = files[name]!;
    final bytes = _scan._embedded[name] ??
        (!AttachmentRecovery._web &&
                AttachmentRecovery._legacyEdit.hasMatch(expected.source)
            ? await (await AttachmentRecovery._sourceFile(expected.source))
                .readAsBytes()
            : await AttachmentRecovery._read(expected.source));
    if (bytes == null ||
        AttachmentStorage.computeHash(bytes) != expected.hash) {
      throw StateError('Attachment changed during backup. Please retry.');
    }
    return bytes;
  }

  Future<void> applyTo(Map<String, dynamic> chat) async {
    await _scan.revalidate();
    if (chat['conversations'] != _original) {
      throw StateError('Conversations changed during backup. Please retry.');
    }
    if (_snapshot != null) chat['conversations'] = _snapshot;
  }

  String? get conversations => _snapshot;

  static Future<AttachmentExportCheck> inspect(String? source) async {
    final scan = AttachmentRecovery();
    if (source == null) {
      return AttachmentExportCheck._(null, null, 0, const {}, const {}, scan);
    }
    final data = source.length < 65536
        ? _decode(source)
        : await compute(_decode, source);
    final excluded = <String>{};
    final files = <String, ({String source, String hash})>{};
    String register(String path, String hash) {
      final name = 'attachments/${p.posix.basename(path)}';
      if (files.containsKey(name) && files[name]!.hash != hash) {
        throw StateError('Conflicting attachment names in backup.');
      }
      files[name] = (source: path, hash: hash);
      return name;
    }

    for (final c in data.whereType<AttachmentJson>()) {
      AttachmentRecovery.attachments(c).forEach(scan._rememberSource);
    }
    final warnings = <AttachmentJson>{};
    var changed = false;
    for (final c in data.whereType<AttachmentJson>()) {
      for (final a in AttachmentRecovery.attachments(c)) {
        final before = Map<String, dynamic>.of(a);
        final path = AttachmentRecovery.key(a['storagePath']);
        final resolved = await scan._resolve(a);
        var warn = false;
        if (resolved == null) {
          warn = true;
          // External paths cannot be restored as archive destinations.
          a['storagePath'] = path ?? '';
          a['missingOriginal'] = true;
          if (path != null) {
            excluded.add('attachments/${p.posix.basename(path)}');
          }
        } else {
          a.remove('missingOriginal');
          a['storagePath'] = register(resolved.path, resolved.hash);
        }
        if (a['thumbnailPath'] != null) {
          final thumb = AttachmentRecovery.key(a['thumbnailPath']);
          final preview = thumb == null ? null : await scan._measure(thumb);
          if (preview == null) {
            a.remove('thumbnailPath');
            warn = true;
          } else {
            a['thumbnailPath'] = register(thumb!, preview.hash);
          }
        }
        if (warn) warnings.add(a);
        if (!mapEquals(before, a)) changed = true;
      }
    }
    final lost = await scan._confirmedLosses();
    if (!scan._valid) throw StateError('Restore started');
    AttachmentRecovery._detach(data, lost);
    warnings.removeAll(lost);
    changed |= lost.isNotEmpty;
    return AttachmentExportCheck._(
        source,
        changed
            ? (source.length < 65536
                ? _encode(data)
                : await compute(_encode, data))
            : source,
        warnings.length,
        Set.unmodifiable(excluded),
        Map.unmodifiable(files),
        scan);
  }
}
