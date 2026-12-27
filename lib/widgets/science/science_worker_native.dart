import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

const _assets = 'assets/vendor/science/';
const _scripts = {
  'smiles.min.js': '${_assets}smiles.min.js',
  'engine.js': '${_assets}engine.js',
  'glyphs.js': '${_assets}glyphs.js',
  '../mermaid.min.js': 'assets/vendor/mermaid.min.js',
};

HeadlessInAppWebView? _view;
InAppWebViewController? _controller;
int _generation = 0;

// WKWebView and Android disagree about sibling files under file://. Load only
// the small bootstrap into an opaque document (WebView2 limits HTML to 2 MB).
// Each requested library comes from Flutter's bundle, never a URL or message.
Future<String> scienceDocument() async {
  final random = Random.secure();
  final nonce = base64Encode(List.generate(18, (_) => random.nextInt(256)));
  final html = await rootBundle.loadString('${_assets}render.html');
  final js = await rootBundle.loadString('${_assets}render.js');
  const loader = '<script src="render.js"></script>';
  if (!html.contains(loader) ||
      !html.contains("script-src 'self'") ||
      js.toLowerCase().contains('</script')) {
    throw const FormatException();
  }
  return html
      .replaceFirst("script-src 'self'", "script-src 'nonce-$nonce'")
      .replaceFirst(loader, '''
<script nonce="$nonce">
$js
// Replace the browser's relative URL loader. Nothing from the diagram source
// is ever inserted in a script element or the document bootstrap.
window.load = function(path) {
  if (!libraries.has(path)) {
    libraries.set(path, (async () => {
      const data = await window.flutter_inappwebview.callHandler("scienceAsset", path);
      if (typeof data !== "string") throw Error("Missing library");
      const script = document.createElement("script");
      script.nonce = "$nonce";
      script.textContent = data;
      document.head.appendChild(script);
      script.remove();
    })().catch(error => {
      libraries.delete(path);
      throw error;
    }));
  }
  return libraries.get(path);
};
</script>''');
}

Future<String?> scienceAsset(List<dynamic> arguments) async {
  if (arguments.length != 1) return null;
  final asset = _scripts[arguments.single];
  return asset == null ? null : rootBundle.loadString(asset, cache: false);
}

Future<InAppWebViewController> _start() async {
  if (defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.fuchsia) {
    throw UnsupportedError('Headless WebView unavailable');
  }
  final generation = _generation;
  final html = await scienceDocument();
  if (generation != _generation) throw StateError('Expired renderer');
  final ready = Completer<InAppWebViewController>();
  final view = HeadlessInAppWebView(
    initialData: InAppWebViewInitialData(
      data: html,
      baseUrl: WebUri('about:blank'),
    ),
    initialSettings: InAppWebViewSettings(
      blockNetworkLoads: true,
      allowContentAccess: false,
      allowFileAccess: false,
      allowUniversalAccessFromFileURLs: false,
      allowFileAccessFromFileURLs: false,
      javaScriptCanOpenWindowsAutomatically: false,
      useShouldOverrideUrlLoading: true,
      geolocationEnabled: false,
      thirdPartyCookiesEnabled: false,
    ),
    shouldOverrideUrlLoading: (_, action) async =>
        !ready.isCompleted && action.request.url.toString() == 'about:blank'
            ? NavigationActionPolicy.ALLOW
            : NavigationActionPolicy.CANCEL,
    onReceivedError: (_, request, error) {
      if (request.isForMainFrame == true && !ready.isCompleted) {
        ready.completeError(StateError('Science asset unavailable'));
      }
    },
    onLoadStop: (controller, url) {
      if (ready.isCompleted || generation != _generation) return;
      controller.addJavaScriptHandler(
        handlerName: 'scienceAsset',
        callback: scienceAsset,
      );
      ready.complete(controller);
    },
  );
  _view = view;
  try {
    final (controller, _) = await (ready.future, view.run()).wait;
    if (_view != view) throw StateError('Expired renderer');
    return _controller = controller;
  } catch (_) {
    if (_view == view) reset();
    rethrow;
  }
}

Future<Object?> render(String language, String source, bool dark) async {
  final controller = _controller ?? await _start();
  final response = await controller.callAsyncJavaScript(
    functionBody:
        'return await window.renderScience({language, source, dark});',
    arguments: {'language': language, 'source': source, 'dark': dark},
  );
  if (response == null || response.error != null) throw const FormatException();
  return response.value;
}

void reset() {
  _generation++;
  final view = _view;
  _controller = null;
  _view = null;
  if (view != null) unawaited(view.dispose().catchError((Object _) {}));
}
