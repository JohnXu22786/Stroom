import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<Uint8List> readVideoSourceBytes(String source) async {
  final response = await web.window.fetch(source.toJS).toDart;
  return Uint8List.view((await response.arrayBuffer().toDart).toDart);
}
