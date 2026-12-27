import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

const _assets = 'assets/vendor/science/';
const _scripts = {
  'smiles.min.js': '${_assets}smiles.min.js',
  'engine.js': '${_assets}engine.js',
  'glyphs.js': '${_assets}glyphs.js',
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
      .replaceFirst(" blob:; connect-src 'self';", ";")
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

// WebView2's default cache is next to stroom.exe. That directory is
// read-only for ordinary users after installation under Program Files.
WebViewEnvironment? _environment;
Future<WebViewEnvironment> _windowsEnvironment() async {
  if (_environment != null) return _environment!;
  final directory = await getApplicationSupportDirectory();
  return _environment ??= await WebViewEnvironment.create(
      settings: WebViewEnvironmentSettings(
          userDataFolder: path.join(directory.path, 'Science.WebView2')));
}

Future<InAppWebViewController> _start() async {
  final generation = _generation;
  final html = await scienceDocument();
  final environment = Platform.isWindows ? await _windowsEnvironment() : null;
  if (generation != _generation) throw StateError('Expired renderer');
  final ready = Completer<InAppWebViewController>();
  final view = HeadlessInAppWebView(
    webViewEnvironment: environment,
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
    // A platform startup error may arrive before any navigation callback.
    await Future.wait<void>([ready.future.then<void>((_) {}), view.run()],
        eagerError: true);
    final controller = await ready.future;
    if (_view != view) throw StateError('Expired renderer');
    return _controller = controller;
  } catch (_) {
    if (_view == view) reset();
    rethrow;
  }
}

// Keep one headless child per serialized queue. Release its JS heap and
// TeX snapshot after the same idle interval as the browser worker.
Process? _linux;
Timer? _linuxIdle;
StreamIterator<String>? _responses;
Future<Object?> _renderLinux(Map<String, Object> job) async {
  final generation = _generation;
  _linuxIdle?.cancel();
  try {
    if (_linux == null) {
      final bundle = path.dirname(Platform.resolvedExecutable);
      final executable = path.join(bundle, 'lib', 'stroom_science');
      if (!File(executable).existsSync()) {
        throw StateError('Missing Linux science renderer');
      }
      final child = await Process.start(executable, const []);
      if (generation != _generation) {
        child.kill();
        throw StateError('Expired renderer');
      }
      _linux = child;
      unawaited(child.stderr.drain<void>());
      // The process may exit while the renderer is idle or being reset.
      unawaited(child.stdin.done.catchError((Object _) {}));
      _responses = StreamIterator(
          child.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    }
    final responses = _responses!;
    _linux!.stdin.writeln(jsonEncode(job));
    await _linux!.stdin.flush();
    if (!await responses.moveNext()) throw StateError('Renderer stopped');
    if (generation != _generation) throw StateError('Expired renderer');
    final result = jsonDecode(responses.current);
    if (result == null) throw const FormatException();
    _linuxIdle = Timer(const Duration(seconds: 15), reset);
    return result;
  } catch (_) {
    if (generation == _generation) reset();
    rethrow;
  }
}

Future<Object?> render(String language, String source, bool dark) async {
  return _dispatch({'language': language, 'source': source, 'dark': dark});
}

Future<void> prepare(String kind) async {
  if (await _dispatch({'warm': kind}) != true) {
    throw StateError('Science engine unavailable');
  }
}

Future<Object?> _dispatch(Map<String, Object> job) async {
  if (Platform.isLinux) return _renderLinux(job);
  final controller = _controller ?? await _start();
  final response = await controller.callAsyncJavaScript(
    functionBody: job.containsKey('warm')
        ? 'return await window.renderScience({warm});'
        : 'return await window.renderScience({language, source, dark});',
    arguments: job,
  );
  if (response == null || response.error != null) {
    // Only propagate known failures. Script errors may contain message text.
    final error = response?.error.toString() ?? '';
    for (final reason in [
      'Renderer reset',
      'Missing library',
      'TeX startup timeout',
      'TeX timeout',
      'TeX worker failed',
      'TeX compilation failed',
      'SecurityError',
      'EncodingError',
      'ReferenceError',
      'TypeError',
    ]) {
      if (error.contains(reason)) throw FormatException(reason);
    }
    throw const FormatException('No science result');
  }
  return response.value;
}

void reset() {
  _generation++;
  _linuxIdle?.cancel();
  _linuxIdle = null;
  _linux?.kill(ProcessSignal.sigkill);
  _linux = null;
  unawaited(_responses?.cancel());
  _responses = null;
  final view = _view;
  _controller = null;
  _view = null;
  if (view != null) unawaited(view.dispose().catchError((Object _) {}));
}
