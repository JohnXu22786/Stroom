import 'dart:async';
import 'package:flutter/material.dart';

class Before815 {
  static const bundledMermaidJsAsset = "injected asset";
  static late Future<String> Function() testLoad;
  /// Load-once cache of the bundled mermaid.js source, shared by every
  /// [MermaidRenderWidget] instance and the preview dialog.
  static String? _cachedInlineMermaidJs;
  static bool _bundledJsResolved = false;

  /// Loads the bundled mermaid.js source (cached after the first load).
  /// Returns null if the asset cannot be loaded — the caller then lets the
  /// template fall back to its CDN loader.
  static Future<String?> loadBundledMermaidJs() async {
    if (_bundledJsResolved) return _cachedInlineMermaidJs;
    _bundledJsResolved = true;
    try {
      _cachedInlineMermaidJs =
          await testLoad();
    } catch (e) {
      debugPrint('[MermaidRenderWidget] Failed to load bundled mermaid.js '
          '($bundledMermaidJsAsset), falling back to CDN: $e');
      _cachedInlineMermaidJs = null;
    }
    return _cachedInlineMermaidJs;
  }

}

class After815 {
  static const bundledMermaidJsAsset = "injected asset";
  static late Future<String> Function() testLoad;
  /// Load-once cache of the bundled mermaid.js source, shared by every
  /// [MermaidRenderWidget] instance and the preview dialog.
  static Future<String?>? _bundledMermaidJsLoad;

  /// Loads the bundled mermaid.js source once, sharing an in-flight load.
  /// Returns null if the asset cannot be loaded — the caller then lets the
  /// template fall back to its CDN loader.
  static Future<String?> loadBundledMermaidJs() {
    return _bundledMermaidJsLoad ??= _loadBundledMermaidJs();
  }

  static Future<String?> _loadBundledMermaidJs() async {
    try {
      return await testLoad();
    } catch (e) {
      debugPrint(
        '[MermaidRenderWidget] Failed to load bundled mermaid.js '
        '($bundledMermaidJsAsset), falling back to CDN: $e',
      );
      return null;
    }
  }

}

class Before966 {
  static const bundledMermaidJsAsset = "injected asset";
  static late Future<String> Function() testLoad;
  /// Load-once cache of the bundled mermaid.js source, shared by every
  /// [MermaidRenderWidget] instance and the preview dialog.
  static Future<String?>? _bundledMermaidJsLoad;

  /// Loads the bundled mermaid.js source once, sharing an in-flight load.
  /// Returns null if the asset cannot be loaded — the caller then lets the
  /// template fall back to its CDN loader.
  static Future<String?> loadBundledMermaidJs() {
    return _bundledMermaidJsLoad ??= _loadBundledMermaidJs();
  }

  static Future<String?> _loadBundledMermaidJs() async {
    try {
      return await testLoad();
    } catch (e) {
      debugPrint(
        '[MermaidRenderWidget] Failed to load bundled mermaid.js '
        '($bundledMermaidJsAsset), falling back to CDN: $e',
      );
      return null;
    }
  }

}

class After966 {
  static const bundledMermaidJsAsset = "injected asset";
  static late Future<String> Function() testLoad;
  /// Load-once cache of the bundled mermaid.js source, shared by every
  /// [MermaidRenderWidget] instance and the preview dialog.
  static Future<String?>? _bundledMermaidJsLoad;

  /// Loads the bundled mermaid.js source once, sharing an in-flight load.
  /// Returns null if the asset cannot be loaded — the caller then lets the
  /// template fall back to its CDN loader.
  static Future<String?> loadBundledMermaidJs() {
    final cachedLoad = _bundledMermaidJsLoad;
    if (cachedLoad != null) {
      return cachedLoad;
    }

    late final Future<String?> load;
    load = _loadBundledMermaidJs().then((source) {
      if (source == null && identical(_bundledMermaidJsLoad, load)) {
        _bundledMermaidJsLoad = null;
      }
      return source;
    });
    _bundledMermaidJsLoad = load;
    return load;
  }

  static Future<String?> _loadBundledMermaidJs() async {
    try {
      return await testLoad();
    } catch (e) {
      debugPrint(
        '[MermaidRenderWidget] Failed to load bundled mermaid.js '
        '($bundledMermaidJsAsset), falling back to CDN: $e',
      );
      return null;
    }
  }

}


Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized();
 final a = Completer<String>();
 Before815.testLoad = () => a.future;
 final firstA = Before815.loadBundledMermaidJs();
 final secondA = await Before815.loadBundledMermaidJs();
 a.complete('bundle'); final resolvedA = await firstA;
 final b = Completer<String>();
 After815.testLoad = () => b.future;
 final firstB = After815.loadBundledMermaidJs();
 final secondB = After815.loadBundledMermaidJs();
 b.complete('bundle'); final resultB = await Future.wait([firstB,secondB]);
 int callsBefore = 0; Before966.testLoad = () async { if (++callsBefore == 1) throw Exception('injected transient failure'); return 'bundle'; };
 final failBefore = await Before966.loadBundledMermaidJs(); final retryBefore = await Before966.loadBundledMermaidJs();
 int callsAfter = 0; After966.testLoad = () async { if (++callsAfter == 1) throw Exception('injected transient failure'); return 'bundle'; };
 final failAfter = await After966.loadBundledMermaidJs(); final retryAfter = await After966.loadBundledMermaidJs();
 print('CONTROL_815 before_second=$secondA before_first=$resolvedA after=$resultB');
 print('CONTROL_966 before=[$failBefore,$retryBefore] calls=$callsBefore after=[$failAfter,$retryAfter] calls=$callsAfter');
 if (secondA != null || resolvedA != 'bundle' || resultB.any((v) => v != 'bundle') || failBefore != null || retryBefore != null || callsBefore != 1 || failAfter != null || retryAfter != 'bundle' || callsAfter != 2) { throw StateError('control experiment did not match'); }
 print('CONTROLS_PASS');
 runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('CONTROLS_PASS')))));
}
