import 'dart:typed_data';

import 'package:idb_shim/idb_browser.dart' show idbFactoryBrowser;
import 'package:idb_shim/idb_shim.dart';

import 'science_cache.dart' show CacheEntry, evictions, maxEntryBytes;

class ScienceStore {
  ScienceStore([this._name]);
  static const enabled = true;
  final String? _name;
  Database? _db;

  Future<T> _transaction<T>(
      Future<T> Function(ObjectStore, ObjectStore) run) async {
    final db = _db ??= await idbFactoryBrowser
        .open(_name ?? 'stroom_science_results', version: 1,
            onUpgradeNeeded: (event) {
      event.transaction.database
        ..createObjectStore('images')
        ..createObjectStore('index');
    }).timeout(const Duration(seconds: 1));
    final tx = db.transactionList(['images', 'index'], idbModeReadWrite);
    final work = run(tx.objectStore('images'), tx.objectStore('index'));
    await Future.wait<Object?>([work, tx.completed]);
    return work;
  }

  List<Object> _entry(String key, int size) =>
      [key, DateTime.now().microsecondsSinceEpoch, size];

  Future<Uint8List?> read(String key) =>
      _transaction<Uint8List?>((images, index) async {
        final raw = await images.getObject(key);
        final data = raw is ByteBuffer ? raw.asUint8List() : raw;
        if (data is! Uint8List || data.length > maxEntryBytes) return null;
        await index.put(_entry(key, data.length), key);
        return data;
      });

  Future<void> write(String key, Uint8List bytes, int maxBytes) =>
      _transaction((images, index) async {
        final entries = <CacheEntry>[];
        for (final item in await index.getAll()) {
          if (item case [final String name, final int stamp, final int size]) {
            if (name != key) {
              entries.add((key: name, touched: stamp, size: size));
            }
          }
        }
        await Future.wait([
          for (final name in evictions(entries, maxBytes - bytes.length)) ...[
            images.delete(name),
            index.delete(name),
          ],
          images.put(bytes, key),
          index.put(_entry(key, bytes.length), key),
        ]);
      });

  Future<void> remove(bool Function(String key) matches) =>
      _transaction((images, index) async {
        final keys = await images.getAllKeys();
        await Future.wait([
          for (final key in keys.whereType<String>().where(matches)) ...[
            images.delete(key),
            index.delete(key),
          ],
        ]);
      });
}
