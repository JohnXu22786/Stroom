import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'science_cache.dart';
import 'science_worker_native.dart'
    if (dart.library.js_interop) 'science_worker_web.dart' as worker;

typedef ScienceRequest = ({String language, String source, bool dark});
typedef ScienceResult = ({String svg, Uint8List? png});

typedef _Key = ({ScienceRequest job, String? conversation, bool temporary});

/// Serializes access to a single offline renderer and shares completed results
/// across chat bubbles. Transient failures remain retryable.
class ScienceRenderer {
  @visibleForTesting
  static ScienceRenderer? testRenderer;
  static ScienceRenderer get shared => testRenderer ?? _shared;
  static final _shared = ScienceRenderer(
    (job) => worker.render(job.language, job.source, job.dark),
    reset: worker.reset,
    warmup: worker.prepare,
    disk: ScienceCache.application(),
  );

  static const languages = {
    'smiles',
    'tikz',
    'latex',
    'pgfplots',
    'chemfig',
    'mhchem',
  };

  ScienceRenderer(
    this._render, {
    this.capacity = 32,
    this.maxPending = 16,
    this.timeout = const Duration(seconds: 20),
    this.reset,
    this.disk,
    this.warmup,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  final Future<Object?> Function(ScienceRequest) _render;
  final ScienceCache? disk;
  final Future<void> Function(String)? warmup;
  final int capacity;
  final int maxPending;
  final Duration timeout;
  final void Function()? reset;

  final _cache = <_Key, ScienceResult>{};
  final _pending = <_Key, Future<ScienceResult>>{};
  final _preparing = <String, Future<void>>{};
  final _lastAttempt = <String, DateTime>{};
  Future<void> _tail = Future.value();
  int _bytes = 0;
  int _queued = 0;

  String? _diskKey(_Key key) {
    final id = key.conversation;
    final job = key.job;
    return id == null || key.temporary
        ? null
        : disk?.key(id, job.language, job.source, job.dark);
  }

  /// A fence opening is a hint, never a request to compile partial input.
  /// Limit speculation to one task per engine on the same queue as rendering.
  Future<void> prepare(String language) async {
    if (warmup == null ||
        !languages.contains(language) ||
        _queued >= maxPending) {
      return;
    }
    final engine = language == 'smiles' ? 'smiles' : 'tex';
    final pending = _preparing[engine];
    if (pending != null) return pending;
    final last = _lastAttempt[engine];
    if (last != null && _now().difference(last) < const Duration(seconds: 10)) {
      return;
    }
    final task = _tail.then((_) async {
      try {
        await warmup!(engine).timeout(timeout);
      } on TimeoutException {
        reset?.call();
      } catch (_) {
        // Missing dependencies and transient failures must not break replies.
      } finally {
        _lastAttempt[engine] = _now();
        _preparing.remove(engine);
      }
    });
    _preparing[engine] = task;
    _tail = task;
    await task;
  }

  /// Invalidate memory synchronously so in-flight work cannot write back
  /// after a chat has been deleted or switched to temporary mode.
  Future<void> forget([Set<String>? conversations]) async {
    // Keep abandoned tasks in the capacity count until they finish, but
    // prevent future lookups and cache writes for these conversations.
    _pending.removeWhere((key, _) =>
        conversations == null || conversations.contains(key.conversation));
    _cache.removeWhere((key, image) {
      if (conversations != null && !conversations.contains(key.conversation)) {
        return false;
      }
      _bytes -= _size(image);
      return true;
    });
    await disk?.forget(conversations);
  }

  // A platform image codec can still reject a structurally valid response.
  void evict(ScienceRequest job,
      {String? conversation, bool temporary = false}) {
    final key = (job: job, conversation: conversation, temporary: temporary);
    final old = _cache.remove(key);
    if (old != null) _bytes -= _size(old);
    final id = _diskKey(key);
    if (id != null) unawaited(disk!.evict(id));
  }

  static const maxSourceLength = 8192;

  // Match the offline worker's resource limits before queueing a job.
  static int sourceLimit(String language) => switch (language) {
        'smiles' => 256,
        _ => maxSourceLength,
      };

  static bool accepts(ScienceRequest job) {
    if (!languages.contains(job.language) ||
        job.source.length > maxSourceLength) return false;
    final text = job.source.trim();
    if (text.isEmpty || text.length > sourceLimit(job.language)) return false;
    return switch (job.language) {
      'smiles' => RegExp(r'\d').allMatches(text).length <= 32,
      _ => true,
    };
  }

  Future<ScienceResult> render(ScienceRequest job,
      {String? conversation, bool temporary = false}) async {
    if (!accepts(job)) throw const FormatException();
    final key = (job: job, conversation: conversation, temporary: temporary);
    final cached = _cache.remove(key);
    if (cached != null) return _cache[key] = cached;
    final pending = _pending[key];
    if (pending != null) return pending;
    if (_queued >= maxPending) throw StateError('Render queue full');

    _queued++;
    late final Future<ScienceResult> result;
    bool current() => identical(_pending[key], result);
    // Look up persistent results independently of the engine queue. A hit must not
    // wait for a speculative warm-up or another diagram's compiler.
    result = Future<ScienceResult>.sync(() async {
      try {
        final id = _diskKey(key);
        ScienceResult? image;
        if (id != null) {
          final saved = await disk!.read(id);
          if (saved != null) {
            try {
              image = _decode(saved);
            } catch (_) {
              await disk!.evict(id);
            }
          }
        }
        if (image == null) {
          final draw = _tail.then((_) async {
            try {
              return _decode(await _render(job).timeout(timeout));
            } on TimeoutException {
              reset?.call();
              rethrow;
            }
          });
          _tail = draw.then<void>((_) {}, onError: (Object _) {});
          image = await draw;
          if (id != null && current()) {
            await disk!.put(id, image.svg, image.png);
          }
        }
        if (!temporary && current()) {
          _cache[key] = image;
          _bytes += _size(image);
          while (_cache.length > capacity || _bytes > 16 * 1024 * 1024) {
            _bytes -= _size(_cache.remove(_cache.keys.first)!);
          }
        }
        return image;
      } finally {
        _queued--;
        if (current()) _pending.remove(key);
      }
    });
    _pending[key] = result;
    return result;
  }

  int _size(ScienceResult image) =>
      2 * image.svg.length + (image.png?.length ?? 0);

  // Native SVG decoders need only static vectors and local fragment references.
  static final _unsafe = RegExp(
    r'''<!|<\?|<(?:\w+:)?(?:script|foreignObject|image|iframe|object|embed)\b|\son\w+\s*=|href\s*=\s*["'](?!#)|url\(\s*["']?(?!#|["']#)|@import''',
    caseSensitive: false,
  );

  // flutter_svg can silently omit markers, masks or positioned text.
  // The offline renderer exports a matching raster for these features.
  static final _rasterFeatures = RegExp(
    r'<(?:marker|mask|text|tspan|filter)\b',
  );

  static bool preferRaster(ScienceResult image) =>
      image.png != null && _rasterFeatures.hasMatch(image.svg);

  ScienceResult _decode(Object? value) {
    if (value is! Map) throw const FormatException();
    if (value['unsupported'] == true)
      throw UnsupportedError('Unsupported diagram');
    final svg = value['svg'];
    final png = value['png'];
    if (svg is! String ||
        svg.length > 2 * 1024 * 1024 ||
        !svg.trimLeft().startsWith('<svg') ||
        _unsafe.hasMatch(svg)) {
      throw const FormatException();
    }
    if (png is String && png.isNotEmpty) {
      if (png.length > 6 * 1024 * 1024) throw const FormatException();
      const prefix = 'data:image/png;base64,';
      final bytes = base64Decode(
        png.startsWith(prefix) ? png.substring(prefix.length) : png,
      );
      final header = ByteData.sublistView(bytes);
      if (bytes.length < 24 ||
          header.getUint32(0) != 0x89504e47 ||
          header.getUint32(4) != 0x0d0a1a0a ||
          header.getUint32(8) != 13 ||
          header.getUint32(12) != 0x49484452 ||
          header.getUint32(16) == 0 ||
          header.getUint32(20) == 0 ||
          header.getUint32(16) > 4096 ||
          header.getUint32(20) > 4096 ||
          header.getUint32(16) * header.getUint32(20) > 8388608) {
        throw const FormatException();
      }
      return (svg: svg, png: bytes);
    }
    return (svg: svg, png: null);
  }
}
