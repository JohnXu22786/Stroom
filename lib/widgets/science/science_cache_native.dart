import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../../utils/web_file_store.dart';
import 'science_cache.dart' show CacheEntry, evictions, maxEntryBytes;

class ScienceStore {
  ScienceStore([this._directory]);
  String? _directory;

  Future<Directory> _root() async {
    // Backup and restore tests use the in-memory web store on desktop.
    // Do not touch the actual app cache when storage is virtualized.
    if (_directory == null && WebFileStore.isTestMode) {
      throw UnsupportedError('In-memory storage');
    }
    final directory = _directory ??= path.join(
        (await getApplicationCacheDirectory()).path, 'science-results');
    return Directory(directory);
  }

  Future<Uint8List?> read(String key) async {
    final file = File(path.join((await _root()).path, key));
    if (!await file.exists() || await file.length() > maxEntryBytes) {
      return null;
    }
    final bytes = await file.readAsBytes();
    await file.setLastModified(DateTime.now());
    return bytes;
  }

  Future<void> write(String key, Uint8List bytes, int maxBytes) async {
    final root = await _root();
    await root.create(recursive: true);
    final entries = <CacheEntry>[];
    await for (final file in root.list(followLinks: false)) {
      if (file is! File) continue;
      final name = path.basename(file.path);
      if (name == key) continue;
      final stat = await file.stat();
      entries.add((
        key: name,
        touched: stat.modified.microsecondsSinceEpoch,
        size: stat.size
      ));
    }
    for (final name in evictions(entries, maxBytes - bytes.length)) {
      await File(path.join(root.path, name)).delete();
    }
    final target = path.join(root.path, key);
    final pending = File('$target.$pid.pending');
    try {
      await pending.writeAsBytes(bytes);
      await pending.rename(target);
    } finally {
      if (await pending.exists()) await pending.delete();
    }
  }

  Future<void> remove(bool Function(String key) matches) async {
    final root = await _root();
    if (!await root.exists()) return;
    await for (final file in root.list(followLinks: false)) {
      if (file is File && matches(path.basename(file.path))) {
        await file.delete();
      }
    }
  }
}
