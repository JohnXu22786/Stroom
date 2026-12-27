import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'science_worker_native.dart'
    if (dart.library.js_interop) 'science_worker_web.dart' as worker;

typedef ScienceRequest = ({String language, String source, bool dark});
typedef ScienceResult = ({String svg, Uint8List? png});

/// Serializes access to a single offline renderer and shares completed results
/// across chat bubbles. Transient failures remain retryable.
class ScienceRenderer {
  static final shared = ScienceRenderer(
    (job) => worker.render(job.language, job.source, job.dark),
    reset: worker.reset,
  );

  static const languages = {
    'mermaid',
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
  });

  final Future<Object?> Function(ScienceRequest) _render;
  final int capacity;
  final int maxPending;
  final Duration timeout;
  final void Function()? reset;

  final _cache = <ScienceRequest, ScienceResult>{};
  final _pending = <ScienceRequest, Future<ScienceResult>>{};
  Future<void> _tail = Future.value();
  int _bytes = 0;

  // A platform image codec can still reject a structurally valid response.
  void evict(ScienceRequest job) {
    final old = _cache.remove(job);
    if (old != null) _bytes -= _size(old);
  }

  static const maxSourceLength = 8192;

  // Match the offline worker's resource limits before queueing a job.
  static int sourceLimit(String language) => switch (language) {
        'smiles' => 256,
        'mermaid' => 4096,
        _ => maxSourceLength,
      };

  static bool accepts(ScienceRequest job) {
    if (!languages.contains(job.language) ||
        job.source.length > maxSourceLength) return false;
    final text = job.source.trim();
    if (text.isEmpty || text.length > sourceLimit(job.language)) return false;
    return switch (job.language) {
      'mermaid' => RegExp(r'[;\n]').allMatches(text).length < 99,
      'smiles' => RegExp(r'\d').allMatches(text).length <= 32,
      _ => true,
    };
  }

  Future<ScienceResult> render(ScienceRequest job) async {
    if (!accepts(job)) {
      throw const FormatException();
    }
    final cached = _cache.remove(job);
    if (cached != null) return _cache[job] = cached;
    final pending = _pending[job];
    if (pending != null) return pending;
    if (_pending.length >= maxPending) throw StateError('Render queue full');

    final result = _tail.then((_) async {
      try {
        final response = await _render(job).timeout(timeout);
        final image = _decode(response);
        _cache[job] = image;
        _bytes += _size(image);
        while (_cache.length > capacity || _bytes > 16 * 1024 * 1024) {
          evict(_cache.keys.first);
        }
        return image;
      } on TimeoutException {
        reset?.call();
        rethrow;
      } finally {
        _pending.remove(job);
      }
    });
    _pending[job] = result;
    _tail = result.then<void>((_) {}, onError: (Object _) {});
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
