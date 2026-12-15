import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/web_file_store.dart';
import 'attachment_storage.dart';
import 'startup_preferences.dart';

List<dynamic> _decode(String source) => jsonDecode(source) as List;
String _encode(List<dynamic> data) => jsonEncode(data);
Uint8List? _thumbnail(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return null;
  return img.encodePng(img.copyResize(image, width: 160));
}

typedef AttachmentJson = Map<String, dynamic>;

/// Runs before conversations are loaded. A committed batch is its own
/// checkpoint: reprocessing its unique, verified paths is idempotent.
class AttachmentRecovery {
  static const versionKey = 'attachmentRecoveryVersion';
  static const _version = '1';
  static const indexKey = 'attachmentRecoveryIndexV1';
  final _previous = <String, dynamic>{};
  final _current = <String, dynamic>{};

  @visibleForTesting
  static void Function(String)? onDigest;

  // Check the file identity even for references already seen on a previous
  // launch. Cache only actual measured values, never the expected digest.
  Future<({String hash, int size})?> _measure(String path) async {
    if (key(path) == null) return null;
    String stamp;
    File? file;
    if (_web) {
      final revision = await WebFileStore.attachmentRevision(path);
      if (revision == null) return null;
      stamp = 'web:$revision';
    } else {
      file = await _file(path);
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.notFound) {
        if (!await exists(path)) return null;
        throw const FileSystemException('Cannot stat attachment');
      }
      if (stat.type != FileSystemEntityType.file) return null;
      stamp =
          '${stat.size}:${stat.modified.microsecondsSinceEpoch}:${stat.changed.microsecondsSinceEpoch}';
    }
    final entry = _current[path] ?? _previous[path];
    if (entry is List &&
        entry.length == 3 &&
        entry[0] == stamp &&
        entry[1] is String &&
        entry[2] is int) {
      _current[path] = entry;
      return (hash: entry[1] as String, size: entry[2] as int);
    }
    onDigest?.call(path);
    final String digest;
    final int length;
    if (file != null) {
      digest = await compute(_fileHash, file.path);
      length = await file.length();
    } else {
      final bytes = await WebFileStore.read(path, readOnly: true);
      if (bytes == null) return null;
      digest = await compute(AttachmentStorage.computeHash, bytes);
      length = bytes.length;
    }
    _current[path] = [stamp, digest, length];
    return (hash: digest, size: length);
  }

  static final _oldName = RegExp(r'^[a-fA-F0-9]{32}_\d+\.[a-zA-Z0-9]+$');
  static final _digest = RegExp(r'^[a-fA-F0-9]{32}$');
  static bool get _web => kIsWeb || WebFileStore.isTestMode;
  final _claimed = <String>{};
  final _copies = <String, String>{};
  bool _indexed = false;

  static String? key(Object? raw) {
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

  static Future<bool> intact(AttachmentJson a) async {
    final path = key(a['storagePath']);
    if (path == null || !await exists(path)) return false;
    final hash = a['hash']?.toString().toLowerCase() ?? '';
    final size = a['fileSize'];
    if (!_digest.hasMatch(hash) || size is! int) return true;
    return _verified(path, hash, size);
  }

  static Future<bool> exists(String path) async {
    if (key(path) == null) return false;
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
    return _save(a['fileName'] as String? ?? 'file.bin', bytes);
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

  static Future<String> _save(String name, Uint8List bytes,
      {String? slot}) async {
    final hash = await compute(AttachmentStorage.computeHash, bytes);
    final path = _destination(name, hash, slot);
    if (!await exists(path)) {
      if (_web) {
        await WebFileStore.write(path, bytes);
      } else {
        final file = await _file(path);
        await file.parent.create(recursive: true);
        final pending = File('${file.path}.pending.${const Uuid().v4()}');
        try {
          await pending.writeAsBytes(bytes, flush: true);
          await pending.rename(file.path);
        } finally {
          if (await pending.exists()) await pending.delete();
        }
      }
    }
    if (!await _verified(path, hash, bytes.length)) {
      throw const FileSystemException('Attachment copy failed verification');
    }
    return path;
  }

  Future<String> _publish(AttachmentJson a, String source, String slot) async {
    final hash = (a['hash'] as String).toLowerCase();
    final name = p.posix.basename(key(a['storagePath']) ?? source);
    if (_web) return _save(name, (await _read(source))!, slot: slot);
    final path = _destination(name, hash, slot);
    if (!await exists(path)) {
      final target = await _file(path);
      final pending = await (await _file(source))
          .copy('${target.path}.pending.${const Uuid().v4()}');
      try {
        if (await compute(_fileHash, pending.path) != hash) {
          throw const FileSystemException(
              'Attachment changed during migration');
        }
        await pending.rename(target.path);
      } finally {
        if (await pending.exists()) await pending.delete();
      }
    }
    if (!await _verified(path, hash, a['fileSize'] as int)) {
      throw const FileSystemException('Attachment copy failed verification');
    }
    return path;
  }

  static Future<String> _fileHash(String path) async =>
      (await md5.bind(File(path).openRead()).first).toString();

  Future<void> _index() async {
    if (_indexed) return;
    if (_web) {
      for (final prefix in ['attachments/', 'temp_edited/']) {
        for (final path in await WebFileStore.keysWithPrefix(prefix)) {
          if (key(path) == null || path.contains('.pending.')) continue;
          final info = await _measure(path);
          if (info != null) _copies[info.hash] = path;
        }
      }
    } else {
      final root = await _root();
      if (!await root.exists()) {
        _indexed = true;
        return;
      }
      await for (final entity in root.list(followLinks: false)) {
        if (entity is! File || entity.path.contains('.pending.')) continue;
        final path = 'attachments/${p.basename(entity.path)}';
        final info = await _measure(path);
        if (info != null) _copies[info.hash] = path;
      }
    }
    _indexed = true;
  }

  Future<Uint8List?> findCopy(AttachmentJson a) async {
    final hash = a['hash'];
    if (hash is! String || !_digest.hasMatch(hash)) return null;
    await _index();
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

  Future<void> _repair(
      AttachmentJson a, String? conversation, int index) async {
    final raw = a['storagePath'];
    final path = _managedKey(raw);
    a['storagePath'] = path ?? '';
    final shared = path != null && !_claimed.add(p.posix.basename(path));
    final slot = jsonEncode([conversation, a['id'], index, path]);
    final hash = a['hash']?.toString().toLowerCase() ?? '';
    final size = a['fileSize'];
    final info = path == null ? null : await _measure(path);
    if (_digest.hasMatch(hash) && size is int) {
      String? candidate;
      if (info != null && info.hash == hash && info.size == size) {
        candidate = path;
      } else {
        await _index();
        final copy = _copies[hash];
        if (copy != null && (await _measure(copy))?.size == size)
          candidate = copy;
      }
      if (candidate == null) {
        a['missingOriginal'] = true;
      } else {
        if (candidate != path ||
            path != raw ||
            shared ||
            candidate.startsWith('temp_edited/') ||
            _oldName.hasMatch(p.posix.basename(candidate))) {
          a['storagePath'] = await _publish(a, candidate, slot);
        }
        a.remove('missingOriginal');
      }
    } else if (info == null) {
      a['missingOriginal'] = true;
    }
    final thumb = _managedKey(a['thumbnailPath']);
    if (thumb != null) a['thumbnailPath'] = thumb;
    if (a['thumbnailPath'] != null && (thumb == null || !await exists(thumb))) {
      a.remove('thumbnailPath');
      if (a['fileType'] == 'image' && a['missingOriginal'] != true) {
        final bytes = await _read(a['storagePath'] as String);
        if (bytes != null) {
          final preview = await compute(_thumbnail, bytes);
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
            cache = await WebFileStore.read(relative);
          } else {
            final root = await _root();
            final file = File(p.joinAll([root.path, ...relative.split('/')]));
            if (await file.exists() &&
                p.isWithin(await root.resolveSymbolicLinks(),
                    await file.resolveSymbolicLinks())) {
              cache = await file.readAsBytes();
            }
          }
          if (cache == null) continue;
          final preview = await compute(_thumbnail, cache);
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
  static Future<void> _cleanCaches(String source) async {
    final referenced = await compute(_referencedHashes, source);
    final cache =
        RegExp(r'^temp_compressed/[a-zA-Z0-9_-]+/([a-f0-9]{32})\.(?:png|jpg)$');
    bool stale(String path) {
      final hash = cache.firstMatch(path)?.group(1);
      return hash != null && !referenced.contains(hash);
    }

    if (_web) {
      for (final path
          in await WebFileStore.keysWithPrefix('temp_compressed/')) {
        if (stale(path)) await WebFileStore.delete(path);
      }
      return;
    }
    final root = await _root();
    final dir = Directory(p.join(root.path, 'temp_compressed'));
    if (!await dir.exists() || await FileSystemEntity.isLink(dir.path)) return;
    await for (final file in dir.list(recursive: true, followLinks: false)) {
      if (file is File &&
          stale(p
              .relative(file.path, from: root.path)
              .split(p.separator)
              .join('/'))) {
        await file.delete();
      }
    }
  }

  static Future<void> run() async {
    final prefs = await StartupMigrationPreferences.load();
    final migrated = await prefs.getString(versionKey) == _version;
    var source = await prefs.getString('conversations');
    if (source == null) return;
    final data = source.length < 65536
        ? _decode(source)
        : await compute(_decode, source);
    final recovery = AttachmentRecovery();
    final previous = migrated ? await prefs.getString(indexKey) : null;
    if (previous != null) {
      try {
        final cached = jsonDecode(previous);
        if (cached is Map<String, dynamic>) recovery._previous.addAll(cached);
      } on FormatException {
        // An interrupted index write is recoverable from the files.
      }
    }
    var changed = 0;
    var index = 0;
    Future<void> commit() async {
      if (changed == 0) return;
      final next = await compute(_encode, data);
      if (await prefs.getString('conversations') != source ||
          !await prefs.setString('conversations', next)) {
        throw StateError('Conversation snapshot changed');
      }
      source = next;
      changed = 0;
    }

    for (final c in data.whereType<AttachmentJson>()) {
      for (final a in attachments(c)) {
        final before = Map<String, dynamic>.of(a);
        await recovery._repair(
            a, c['id'] is String ? c['id'] as String : null, index++);
        if (!mapEquals(before, a) && ++changed >= 100) await commit();
      }
    }
    await commit();
    if (!migrated &&
        !_web &&
        recovery._claimed.isNotEmpty &&
        await (await _root()).exists()) {
      final root = await _root();
      final cutoff = DateTime.now().subtract(const Duration(days: 1));
      await for (final file in root.list(followLinks: false)) {
        final name = p.basename(file.path);
        if (file is File &&
            RegExp(r'^[a-f0-9]{32}_\d+_[0-9a-f-]{36}\.[a-zA-Z0-9]+\.pending\.[0-9a-f-]{36}$')
                .hasMatch(name) &&
            !source!.contains(name) &&
            (await file.lastModified()).isBefore(cutoff)) {
          await file.delete();
        }
      }
    }
    if (await prefs.getString('conversations') != source) {
      throw StateError('Conversation snapshot changed');
    }
    if (!migrated) {
      if (recovery._claimed.isNotEmpty) await _cleanCaches(source!);
      await prefs.setString(versionKey, _version);
    }
    final encoded = jsonEncode(recovery._current);
    if (previous != encoded) await prefs.setString(indexKey, encoded);
  }
}

/// Read-only view of exactly the conversation snapshot the user reviewed.
/// Never run the startup repair routine or persist this projection.
class AttachmentExportCheck {
  AttachmentExportCheck._(this._original, this._snapshot, this.issueCount,
      this.excluded, this.files);
  final String? _original;
  final String? _snapshot;
  final int issueCount;
  final Set<String> excluded;

  final Map<String, ({String source, String hash})> files;

  Future<Uint8List> readVerified(String name) async {
    final expected = files[name]!;
    final bytes = await AttachmentRecovery._read(expected.source);
    if (bytes == null ||
        AttachmentStorage.computeHash(bytes) != expected.hash) {
      throw StateError('Attachment changed during backup. Please retry.');
    }
    return bytes;
  }

  void applyTo(Map<String, dynamic> chat) {
    if (chat['conversations'] != _original) {
      throw StateError('Conversations changed during backup. Please retry.');
    }
    if (_snapshot != null) chat['conversations'] = _snapshot;
  }

  String? get conversations => _snapshot;

  static Future<AttachmentExportCheck> inspect(String? source) async {
    if (source == null)
      return AttachmentExportCheck._(null, null, 0, const {}, const {});
    final data = source.length < 65536
        ? _decode(source)
        : await compute(_decode, source);
    final scan = AttachmentRecovery();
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

    var count = 0;
    var changed = false;
    for (final c in data.whereType<AttachmentJson>()) {
      for (final a in AttachmentRecovery.attachments(c)) {
        final before = Map<String, dynamic>.of(a);
        final path = AttachmentRecovery.key(a['storagePath']);
        final info = path == null ? null : await scan._measure(path);
        final size = a['fileSize'];
        final hash = a['hash']?.toString().toLowerCase() ?? '';
        final invalid = info == null ||
            (size is int && size > 0 && info.size != size) ||
            (AttachmentRecovery._digest.hasMatch(hash) && info.hash != hash);
        var warn = false;
        if (invalid || a['missingOriginal'] == true) {
          warn = a['missingOriginal'] != true;
          a['missingOriginal'] = true;
          a['storagePath'] = path ?? '';
          if (path != null && info != null && invalid) {
            excluded.add('attachments/${p.posix.basename(path)}');
          }
        } else {
          a['storagePath'] = register(path!, info.hash);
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
        if (warn) count++;
        if (!mapEquals(before, a)) changed = true;
      }
    }
    return AttachmentExportCheck._(
        source,
        changed
            ? (source.length < 65536
                ? _encode(data)
                : await compute(_encode, data))
            : source,
        count,
        Set.unmodifiable(excluded),
        Map.unmodifiable(files));
  }
}
