import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;

import 'science_cache_native.dart'
    if (dart.library.js_interop) 'science_cache_web.dart';

/// Disposable local results. Bump [revision] when output settings, libraries
/// or filters change. This directory is separate from user data and backups.
class ScienceCache {
  ScienceCache({
    ScienceStore? store,
    String? revision,
    this.maxBytes = 100 * 1024 * 1024,
  })  : revision = revision ??
            (!kIsWeb && Platform.isLinux
                ? 'science-linux-aot-v1-1600'
                : 'science-v1-1600'),
        _store = store ?? ScienceStore();

  static ScienceCache? application() =>
      ScienceStore.enabled ? ScienceCache() : null;

  final ScienceStore _store;
  final int maxBytes;
  final String revision;
  Future<void> _tail = Future.value();
  bool _stalled = false;

  static String _digest(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  String key(String conversation, String language, String source, bool dark) {
    final input = jsonEncode([revision, language, source, dark]);
    return '${_digest(conversation)}-${_digest(input)}';
  }

  // Preserve write/delete order. Unavailable storage must not disable drawing.
  Future<T?> _run<T>(Future<T> Function() action) {
    if (_stalled) return Future<T?>.value();
    final result = _tail
        .then((_) => action())
        .then<T?>((value) => value, onError: (Object _) => null);
    _tail = result.then<void>((_) {});
    return result.timeout(const Duration(seconds: 2), onTimeout: () {
      // Do not retain more SVG/PNG payloads behind a stuck store.
      if (!_stalled) {
        _stalled = true;
        unawaited(_tail.then<void>((_) {
          _stalled = false;
        }));
      }
      return null;
    });
  }

  Future<Object?> read(String key) => _run<Object?>(() async {
        final bytes = await _store.read(key);
        if (bytes == null) return null;
        final text = utf8.decode(bytes);
        if (text.length < 64 ||
            _digest(text.substring(64)) != text.substring(0, 64)) {
          throw const FormatException();
        }
        return jsonDecode(text.substring(64));
      });

  Future<void> put(String key, String svg, Uint8List? png) =>
      _run<void>(() async {
        final text =
            jsonEncode({'svg': svg, if (png != null) 'png': base64Encode(png)});
        final bytes = utf8.encode('${_digest(text)}$text');
        if (bytes.length <= maxBytes && bytes.length <= maxEntryBytes) {
          await _store.write(key, bytes, maxBytes);
        }
      });

  Future<void> evict(String key) =>
      _run<void>(() => _store.remove((entry) => entry == key));

  Future<void> forget(Set<String>? conversations) {
    final ids = conversations?.map(_digest).toSet();
    bool matches(String entry) =>
        ids == null || ids.contains(entry.split('-').first);
    // Unlike optional reads, deletion must wait for any preceding writes.
    // Retry once without allowing an unavailable cache to block the primary
    // conversation operation or logging any message content or identifiers.
    _tail = _tail.then((_) async {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          await _store.remove(matches);
          return;
        } catch (_) {
          if (attempt == 1) debugPrint('Science cache cleanup failed');
        }
      }
    });
    // Keep the deletion ordered even if a stalled backend prevents the
    // conversation operation from waiting for confirmation.
    return _tail.timeout(const Duration(seconds: 15), onTimeout: () {
      debugPrint('Science cache cleanup pending on unavailable storage');
    });
  }
}

const maxEntryBytes = 10 * 1024 * 1024;
typedef CacheEntry = ({String key, int touched, int size});

/// Reserve room before writing. Bound metadata work even for tiny diagrams.
Iterable<String> evictions(List<CacheEntry> entries, int available) sync* {
  entries.sort((a, b) => b.touched.compareTo(a.touched));
  for (final (index, entry) in entries.indexed) {
    available -= entry.size;
    if (available < 0 || index >= 2047) yield entry.key;
  }
}
