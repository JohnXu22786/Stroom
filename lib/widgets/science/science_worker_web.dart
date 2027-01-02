import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

web.HTMLIFrameElement? _frame;

Future<JSObject> _start() async {
  final cached =
      web.document.getElementById('stroom-science') as web.HTMLIFrameElement?;
  final frame = cached ??
      (web.HTMLIFrameElement()
        ..id = 'stroom-science'
        ..name = 'stroom-science'
        ..src = 'assets/assets/vendor/science/render.html'
        ..tabIndex = -1
        ..style.position = 'fixed'
        ..style.visibility = 'hidden');
  _frame = frame;
  try {
    if (cached == null) {
      final loaded = frame.onLoad.first;
      web.document.body!.append(frame);
      await loaded;
    } else {
      final document = frame.contentDocument;
      // A network-error page or cross-origin redirect already fired load.
      if (document == null) throw StateError('Inaccessible science frame');
      if (document.readyState != 'complete' || document.URL == 'about:blank') {
        await frame.onLoad.first;
      }
    }
    if (frame != _frame) throw StateError('Expired renderer');
    final window = frame.contentWindow;
    if (window == null ||
        !window
            .getProperty<JSAny?>('renderScience'.toJS)
            .typeofEquals('function')) {
      throw StateError('Science renderer unavailable');
    }
    return window;
  } catch (_) {
    if (frame == _frame) reset();
    rethrow;
  }
}

Future<void> prepare(String kind) async {
  final window = _frame?.contentWindow ?? await _start();
  await window
      .callMethod<JSPromise<JSAny?>>(
          'renderScience'.toJS, {'warm': kind}.jsify())
      .toDart;
}

Future<Object?> render(String language, String source, bool dark) async {
  final window = _frame?.contentWindow ?? await _start();
  final promise = window.callMethod<JSPromise<JSObject>>(
    'renderScience'.toJS,
    {'language': language, 'source': source, 'dark': dark}.jsify(),
  );
  // Read fields explicitly. The object comes from another JS realm and
  // doesn't necessarily share the main page's Object prototype.
  final result = await promise.toDart;
  if (result['unsupported']?.dartify() == true) return {'unsupported': true};
  return {'svg': result['svg']?.dartify(), 'png': result['png']?.dartify()};
}

void reset() {
  final frame = _frame;
  _frame = null;
  if (frame == null) return;
  if (frame.id == 'stroom-science' && frame.contentDocument != null) {
    final window = frame.contentWindow;
    if (window != null &&
        window
            .getProperty<JSAny?>('resetScience'.toJS)
            .typeofEquals('function')) {
      window.callMethod<JSAny?>('resetScience'.toJS);
      return;
    }
  }
  frame.remove();
}
