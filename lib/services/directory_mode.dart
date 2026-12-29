import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:path/path.dart' as p;

import 'storage_service.dart';

import '../utils/directory_file_kind.dart';
import '../utils/directory_store.dart';

/// Equal paths signal content edits; root `*` signals an unknown publication.
typedef DirectoryChange = ({String root, String from, String? to});

/// Startup enables this only after the entire installation has been converted.
abstract final class DirectoryMode {
  static bool enabled = false;

  /// Routes typed libraries through the shared root when explicitly activated.
  static bool unified = false;

  /// Override for isolated roots in tests.
  static DirectoryStore Function(String root)? open;

  /// A null destination signals deletion. Folder paths cover descendants.
  static Future<void> Function(String root, String from, String? to)? onChange;

  /// Prepare durable task rows before a destructive operation. The callback
  /// registers its compensating write before touching the first notifier.
  static Future<void> Function(String root, String from, String? to)?
      prepareChange;
  static Future<void> Function(String path, String before, String after)?
      prepareTextEdit;
  static Future<void> Function()? rollback;

  // Task output writers resolve their destination inside this same queue.
  static Future<void>? _pending;
  static Future<void> get settled => _pending ?? Future.value();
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
    return _enqueue(() async {
      final result = await write();
      // Task output can affect several roots and its path may be unknown here.
      if (enabled) _changes.add((root: '*', from: '', to: null));
      return result;
    });
  }

  /// Serializes a read behind queued writes without publishing a change event.
  static Future<T> read<T>(Future<T> Function() action) {
    if ((Zone.current[_publication] as bool Function()?)?.call() == true) {
      return action();
    }
    return _enqueue(action);
  }

  static Future<T> _enqueue<T>(Future<T> Function() write) {
    final result = settled.then((_) => write());
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    _pending = tail;
    tail.then((_) {
      if (identical(_pending, tail)) _pending = null;
    });
    return result;
  }

  static final _changes = StreamController<DirectoryChange>.broadcast(
    sync: true,
  );
  static Stream<DirectoryChange> get changes => _changes.stream;
  static Completer<DirectoryChange?>? _active;
  static Future<DirectoryChange?>? get activeChange => _active?.future;

  static Future<T> change<T>(
    String root,
    String from,
    String? to,
    Future<T> Function() commit, {
    ({String from, String? to})? companion,
    bool replace = false,
  }) =>
      _enqueue(() async {
        root = canonicalRoot(root);
        final primary = (root: root, from: from, to: to);
        final events = <DirectoryChange>[
          // Clear references to the displaced file before moving any source
          // references to that same path.
          if (replace) (root: root, from: to!, to: null),
          primary,
          if (companion != null)
            (root: root, from: companion.from, to: companion.to),
        ];
        final T result;
        _active = Completer<DirectoryChange?>();
        DirectoryChange? committed;
        try {
          for (final event in events) {
            if (event.from == event.to) continue;
            // prepareChange installs its own rollback, even if it then throws.
            final previousUndo = rollback;
            rollback = null;
            try {
              await prepareChange?.call(root, event.from, event.to);
            } finally {
              if (previousUndo != null) {
                final undo = rollback;
                rollback = () async {
                  try {
                    await undo?.call();
                  } finally {
                    await previousUndo();
                  }
                };
              }
            }
          }
          result = await commit();
          committed = primary;
        } catch (_) {
          await rollback?.call();
          rethrow;
        } finally {
          rollback = null;
          _active!.complete(committed);
          _active = null;
        }
        for (final event in events) {
          _changes.add(event);
        }
        for (final event in events) {
          await onChange?.call(root, event.from, event.to);
        }
        return result;
      });

  /// Parse only the actual library root. Never guess from a basename or
  /// a matching directory segment in an unrelated absolute path.
  static String canonicalRoot(String root) {
    if (unified &&
        const {'texts', 'tts_audio', 'videos', 'pictures'}.contains(root)) {
      return 'files';
    }
    return root;
  }

  static Future<({String root, String relative})?> locate(String value) async {
    final documents = kIsWeb ? null : await AppStorage.directory;
    for (final root in const [
      'files',
      'texts',
      'tts_audio',
      'videos',
      'pictures',
      'attachments',
    ]) {
      final prefix = documents == null
          ? '$root/'
          : '${p.join(documents, root)}${p.separator}';
      if (value.startsWith(prefix)) {
        final relative =
            value.substring(prefix.length).replaceAll(p.separator, '/');
        if (!DirectoryStore.isValidPath(relative))
          throw DirectoryEntryUnavailable(value);
        final logicalRoot =
            unified && root == 'files' ? _typedRootFor(relative) ?? root : root;
        return (root: logicalRoot, relative: relative);
      }
    }
    return null;
  }

  static String? _typedRootFor(String relative) {
    // Preserve file_opener's native content probe for containers that may hold
    // either audio or video data.
    if (const {
      'avi',
      'flv',
      'mov',
      'mpeg',
      'mpg',
    }.contains(DirectoryFileKindClassifier.extension(relative))) {
      return null;
    }
    if (DirectoryFileKindClassifier.matches(relative, DirectoryFileKind.text))
      return 'texts';
    if (DirectoryFileKindClassifier.matches(relative, DirectoryFileKind.audio))
      return 'tts_audio';
    if (DirectoryFileKindClassifier.matches(relative, DirectoryFileKind.video))
      return 'videos';
    if (DirectoryFileKindClassifier.matches(relative, DirectoryFileKind.image))
      return 'pictures';
    return null;
  }

  static Future<String?> version(String path) async {
    final entry = await locate(path);
    if (entry == null) return null;
    return (await store(entry.root)).version(entry.relative);
  }

  static Future<DirectoryStore> store(String root) async {
    return rawStore(canonicalRoot(root));
  }

  /// Opens a physical root without applying unified routing. Migration code
  /// uses this to access legacy library roots during cutover.
  static Future<DirectoryStore> rawStore(String root) async {
    if (open != null) return open!(root);
    if (kIsWeb) return DirectoryStore.web(root);
    return DirectoryStore.native(
      root,
      documentsPath: await AppStorage.directory,
    );
  }
}
