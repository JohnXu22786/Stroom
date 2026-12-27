import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

web.HTMLIFrameElement? _frame;

Future<JSObject> _start() async {
  final frame = web.HTMLIFrameElement()
    ..src = 'assets/assets/vendor/science/render.html'
    ..tabIndex = -1
    ..style.position = 'fixed'
    ..style.visibility = 'hidden';
  final loaded = frame.onLoad.first;
  _frame = frame;
  web.document.body!.append(frame);
  try {
    await loaded;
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
  _frame?.remove();
  _frame = null;
}
