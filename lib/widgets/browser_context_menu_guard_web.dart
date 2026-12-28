import 'dart:js_interop';

import 'package:web/web.dart' as web;

final Map<Object, bool Function(double x, double y)> _areas = {};
final JSFunction _listener = ((web.Event event) {
  if (!event.isA<web.MouseEvent>()) return;
  final mouse = event as web.MouseEvent;
  if (_areas.values.any(
    (contains) => contains(mouse.clientX.toDouble(), mouse.clientY.toDouble()),
  )) {
    event.preventDefault();
  }
}).toJS;
bool _listening = false;

void register(Object token, bool Function(double x, double y) contains) {
  _areas[token] = contains;
  if (!_listening) {
    web.document.addEventListener('contextmenu', _listener, true.toJS);
    _listening = true;
  }
}

void unregister(Object token) {
  _areas.remove(token);
  if (_areas.isEmpty && _listening) {
    web.document.removeEventListener('contextmenu', _listener, true.toJS);
    _listening = false;
  }
}
