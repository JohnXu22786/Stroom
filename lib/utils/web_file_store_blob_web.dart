import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:idb_shim/idb_shim.dart' show IdbNativeValue;
import 'package:web/web.dart' as web;

web.Blob? _blobFromStoredValue(Object? value) {
  if (value is! IdbNativeValue) return null;
  final jsValue = value.jsObject as JSAny?;
  if (!jsValue.isA<web.Blob>()) return null;
  return value.jsObject as web.Blob;
}

class _BlobDigestSink implements Sink<crypto.Digest> {
  crypto.Digest? digest;
  @override
  void add(crypto.Digest value) => digest = value;
  @override
  void close() {}
}

bool isBlob(Object? value) => _blobFromStoredValue(value) != null;

int? blobByteLength(Object? value) => _blobFromStoredValue(value)?.size.toInt();

Future<String?> sha256OfBlob(Object? value) async {
  final blob = _blobFromStoredValue(value);
  if (blob == null) return null;
  final sink = _BlobDigestSink();
  final input = crypto.sha256.startChunkedConversion(sink);
  final reader = blob.stream().getReader() as web.ReadableStreamDefaultReader;
  var complete = false;
  try {
    while (true) {
      // Bound inactivity per chunk, not just the total digest duration.
      final result = await reader.read().toDart.timeout(
            const Duration(seconds: 30),
          );
      if (result.done) {
        complete = true;
        break;
      }
      final chunk = result.value;
      if (chunk == null || !chunk.isA<JSUint8Array>()) {
        throw StateError('Blob stream returned a non-byte chunk');
      }
      input.add((chunk as JSUint8Array).toDart);
    }
    input.close();
    return sink.digest!.toString();
  } finally {
    if (!complete) {
      try {
        await reader.cancel().toDart.timeout(const Duration(seconds: 30));
      } catch (_) {
        // Preserve the read/timeout error while stopping the underlying stream.
      }
    }
    reader.releaseLock();
  }
}

// A File is a Blob with a modification time. The IndexedDB key remains
// authoritative after a move, so do not use File.name for lookup.
Object createLibraryFile(Uint8List bytes, {DateTime? modified}) =>
    IdbNativeValue(
      web.File(
        [bytes.toJS].toJS,
        '',
        modified == null
            ? web.FilePropertyBag()
            : web.FilePropertyBag(
                lastModified: modified.millisecondsSinceEpoch,
              ),
      ),
    );

DateTime libraryFileModified(Object? value) {
  final file = (value as IdbNativeValue).jsObject as web.File;
  return DateTime.fromMillisecondsSinceEpoch(file.lastModified.toInt());
}

Object createBlob(Uint8List bytes) =>
    IdbNativeValue(web.Blob([bytes.toJS].toJS));

Future<Uint8List?> readBlob(Object? value) async {
  final blob = _blobFromStoredValue(value);
  if (blob == null) return null;
  final buffer = await blob.arrayBuffer().toDart;
  return Uint8List.view(buffer.toDart);
}

Future<Uint8List?> readBlobPrefix(Object? value, int maxBytes) async {
  final blob = _blobFromStoredValue(value);
  if (blob == null) return null;
  final buffer = await blob.slice(0, maxBytes).arrayBuffer().toDart;
  return Uint8List.view(buffer.toDart);
}

Future<Uint8List?> readBlobCancellable(
  Object? value,
  Future<void> cancellation,
) async {
  final blob = _blobFromStoredValue(value);
  if (blob == null) return null;

  final reader = blob.stream().getReader() as web.ReadableStreamDefaultReader;
  final cancelled = Completer<void>();
  final chunks = BytesBuilder(copy: false);
  final subscription = cancellation.asStream().listen((_) {
    try {
      unawaited(
        reader.cancel().toDart.then<void>((_) {}, onError: (Object _) {}),
      );
    } catch (_) {
      // The stream may already have closed when cancellation arrives.
    }
    if (!cancelled.isCompleted) cancelled.complete();
  });

  try {
    while (true) {
      final next = await Future.any<Object?>([
        reader.read().toDart,
        cancelled.future.then<Object?>((_) => null),
      ]);
      if (next == null) break;

      final result = next as web.ReadableStreamReadResult;
      if (result.done) break;
      final value = result.value;
      if (value == null || !value.isA<JSUint8Array>()) {
        throw StateError('Blob stream returned a non-byte chunk');
      }
      chunks.add((value as JSUint8Array).toDart);
    }
    return chunks.takeBytes();
  } finally {
    await subscription.cancel();
    reader.releaseLock();
  }
}

/// Converts a legacy IndexedDB byte value to a Blob without dartifying its
/// payload into a Uint8List first.
Future<({Object? value, bool converted})> migrateStoredValueToBlob(
  Object objectStore,
  String key,
) async {
  final dynamic nativeStore;
  try {
    // idb_shim's native browser store exposes its raw IndexedDB object store;
    // only its non-IndexedDB fallback needs the Dart conversion path below.
    nativeStore = (objectStore as dynamic).idbObjectStore;
  } catch (_) {
    return _migrateThroughShim(objectStore, key);
  }
  if (!(nativeStore as JSAny?).isA<web.IDBObjectStore>()) {
    return _migrateThroughShim(objectStore, key);
  }

  final store = nativeStore as web.IDBObjectStore;
  final request = store.get(key.toJS);
  final completer = Completer<JSAny?>();
  request.onsuccess = ((web.Event _) {
    completer.complete(request.result);
  }).toJS;
  request.onerror = ((web.Event _) {
    completer.completeError(
      request.error ?? StateError('Cannot read legacy attachment: $key'),
    );
  }).toJS;
  final value = await completer.future;
  if (value == null) return (value: null, converted: false);
  if (value.isA<web.Blob>()) {
    return (value: IdbNativeValue(value), converted: false);
  }
  if (!value.isA<JSUint8Array>() && !value.isA<JSArrayBuffer>()) {
    throw StateError('Cannot migrate attachment storage value: $key');
  }

  final blob = web.Blob([value].toJS);
  store.put(blob, key.toJS);
  return (value: IdbNativeValue(blob), converted: true);
}

Future<({Object? value, bool converted})> _migrateThroughShim(
  Object objectStore,
  String key,
) async {
  final dynamic store = objectStore;
  final value = await store.getObject(key) as Object?;
  if (value == null || isBlob(value)) {
    return (value: value, converted: false);
  }

  final bytes = switch (value) {
    Uint8List bytes => bytes,
    List<int> bytes => Uint8List.fromList(bytes),
    _ => null,
  };
  if (bytes == null) {
    throw StateError('Cannot migrate attachment storage value: $key');
  }
  final blob = createBlob(bytes);
  await store.put(blob, key);
  return (value: blob, converted: true);
}

/// Probe the stored Blob directly so metadata never requires a second
/// full video buffer. Release the browser resource even on decode errors.
Future<int> videoDurationMillis(Object? value) async {
  final blob = _blobFromStoredValue(value);
  if (blob == null) return 0;
  final element = web.HTMLVideoElement()..preload = 'metadata';
  final url = web.URL.createObjectURL(blob);
  final ready = Completer<int>();
  void finish(int value) {
    if (!ready.isCompleted) ready.complete(value);
  }

  try {
    element.onloadedmetadata = ((web.Event _) {
      final seconds = element.duration;
      finish(seconds.isFinite && seconds > 0 ? (seconds * 1000).round() : 0);
    }).toJS;
    element.onerror = ((web.Event _) => finish(0)).toJS;
    element.src = url;
    return await ready.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => 0,
    );
  } finally {
    element.onloadedmetadata = null;
    element.onerror = null;
    element.removeAttribute('src');
    element.load();
    web.URL.revokeObjectURL(url);
  }
}

Future<T?> withFileUrl<T>(
    Object? value, Future<T?> Function(String) use) async {
  final blob = _blobFromStoredValue(value);
  if (blob == null) return null;
  final url = web.URL.createObjectURL(blob);
  try {
    return await use(url);
  } finally {
    web.URL.revokeObjectURL(url);
  }
}
