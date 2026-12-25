import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

// Flutter compute runs inline on Web. Use the browser's asynchronous encoder.
Future<Uint8List> encodeQuickEdit(
  ByteData rgba,
  int width,
  int height, {
  required bool jpeg,
}) async {
  final canvas = web.HTMLCanvasElement()
    ..width = width
    ..height = height;
  final context = canvas.getContext('2d') as web.CanvasRenderingContext2D;
  final pixels = Uint8ClampedList.sublistView(rgba);
  context.putImageData(web.ImageData(pixels.toJS, width, height.toJS), 0, 0);
  final type = jpeg ? 'image/jpeg' : 'image/png';
  final result = Completer<web.Blob?>();
  canvas.toBlob(
    ((web.Blob? blob) => result.complete(blob)).toJS,
    type,
    0.9.toJS,
  );
  final blob = await result.future;
  if (blob == null || blob.type != type) {
    throw StateError('Failed to encode $type');
  }
  return (await blob.arrayBuffer().toDart).toDart.asUint8List();
}
