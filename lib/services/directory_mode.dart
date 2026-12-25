import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'storage_service.dart';

import '../utils/directory_store.dart';

typedef DirectoryChange = ({String root, String from, String? to});

/// Startup enables this only after the entire installation has been converted.
abstract final class DirectoryMode {
  static bool enabled = false;

  /// Override for isolated roots in tests.
  static DirectoryStore Function(String root)? open;

  /// A null destination signals deletion. Folder paths cover their descendants.
  static Future<void> Function(String root, String from, String? to)? onChange;

  /// Prepare durable task rows before a destructive operation. The callback
  /// registers its compensating write before touching the first notifier.
  static Future<void> Function(String root, String from, String? to)?
      prepareChange;
  static Future<void> Function(String path, String before, String after)?
      prepareTextEdit;
  static Future<void> Function()? rollback;

  // Task output writers resolve their destination inside this same queue.
  static Future<void> _pending = Future.value();
  static Future<void> get settled => _pending;
  static final _publication = Object();
  // A task publishes its path before allowing a move to inspect task history.
  // Nested writes join the same publication only while its owner is active.
  static Future<T> publish<T>(Future<T> Function() action) {
    if (!enabled) return action();
    return output(() async {
      var active = true;
      try {
        return await runZoned(action, zoneValues: {_publication: () => active});
      } finally {
        active = false;
      }
    });
  }

  static Future<T> output<T>(Future<T> Function() write) {
    if ((Zone.current[_publication] as bool Function()?)?.call() == true)
      return write();
    return _enqueue(write);
  }

  static Future<T> _enqueue<T>(Future<T> Function() write) {
    final result = _pending.then((_) => write());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static final _changes =
      StreamController<DirectoryChange>.broadcast(sync: true);
  static Stream<DirectoryChange> get changes => _changes.stream;
  static Completer<DirectoryChange?>? _active;
  static Future<DirectoryChange?>? get activeChange => _active?.future;

  static Future<T> change<T>(
          String root, String from, String? to, Future<T> Function() commit) =>
      _enqueue(() async {
        final T result;
        _active = Completer<DirectoryChange?>();
        DirectoryChange? committed;
        try {
          if (from != to) await prepareChange?.call(root, from, to);
          result = await commit();
          if (from != to) committed = (root: root, from: from, to: to);
        } catch (_) {
          await rollback?.call();
          rethrow;
        } finally {
          rollback = null;
          _active!.complete(committed);
          _active = null;
        }
        if (committed == null) return result;
        _changes.add(committed);
        await onChange?.call(root, from, to);
        return result;
      });

  /// Parse only the actual library root. Never guess from a basename or
  /// a matching directory segment in an unrelated absolute path.
  static Future<({String root, String relative})?> locate(String value) async {
    final documents = kIsWeb ? null : await AppStorage.directory;
    for (final root in const [
      'texts',
      'tts_audio',
      'videos',
      'pictures',
      'attachments'
    ]) {
      final prefix = documents == null
          ? '$root/'
          : '${p.join(documents, root)}${p.separator}';
      if (value.startsWith(prefix)) {
        final relative =
            value.substring(prefix.length).replaceAll(p.separator, '/');
        if (!DirectoryStore.isValidPath(relative))
          throw DirectoryEntryUnavailable(value);
        return (root: root, relative: relative);
      }
    }
    return null;
  }

  static Future<String?> version(String path) async {
    final entry = await locate(path);
    if (entry == null) return null;
    return (await store(entry.root)).version(entry.relative);
  }

  static Future<DirectoryStore> store(String root) async {
    if (open != null) return open!(root);
    if (kIsWeb) return DirectoryStore.web(root);
    final documents = await getApplicationDocumentsDirectory();
    return DirectoryStore.native(root, documentsPath: documents.path);
  }
}
