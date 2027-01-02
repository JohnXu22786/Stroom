import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:web/web.dart' as web;

// XHR follows redirects even when Dio's followRedirects is false.
// Web cannot set Cookie headers or read other origins' sessions. Cross-origin
// requests require server CORS approval. Keep credentials out of ambient
// browser storage and send only the explicit, origin-bound gateway key. Keep
// Fetch isolated to the gateway, including same-origin deployments.
Dio omniRouteTransport(Dio dio) =>
    dio.clone(httpClientAdapter: _GatewayAdapter());

class _GatewayAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (!web.window.isSecureContext) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'OmniRoute requires a secure browser context.',
      );
    }
    final abort = web.AbortController();
    void cancel() => abort.abort();
    cancelFuture?.then((_) => cancel());
    final headers = web.Headers();
    for (final entry in options.headers.entries) {
      if (const {'accept', 'authorization', 'content-type'}
          .contains(entry.key.toLowerCase())) {
        headers.set(entry.key, entry.value.toString());
      }
    }
    final bytes = BytesBuilder(copy: false);
    if (requestStream != null) await requestStream.forEach(bytes.add);
    final timeout = options.receiveTimeout;
    final pending = web.window
        .fetch(
            options.uri.toString().toJS,
            web.RequestInit(
              method: options.method,
              headers: headers,
              body: bytes.isEmpty ? null : bytes.takeBytes().toJS,
              mode: 'cors',
              credentials: 'omit',
              redirect: 'error',
              referrerPolicy: 'no-referrer',
              cache: 'no-store',
              signal: abort.signal,
            ))
        .toDart;
    final response = timeout == null || timeout == Duration.zero
        ? await pending
        : await pending.timeout(timeout, onTimeout: () {
            cancel();
            throw DioException.receiveTimeout(
              timeout: timeout,
              requestOptions: options,
            );
          });
    final resultHeaders = <String, List<String>>{};
    for (final key in const ['content-type', 'retry-after', 'x-request-id']) {
      final value = response.headers.get(key);
      if (value != null) resultHeaders[key] = [value];
    }
    return ResponseBody(
      _read(response),
      response.status,
      headers: resultHeaders,
      onClose: cancel,
    );
  }

  Stream<Uint8List> _read(web.Response response) async* {
    final body = response.body;
    if (body == null) return;
    final reader = body.getReader() as web.ReadableStreamDefaultReader;
    try {
      while (true) {
        final chunk = await reader.read().toDart;
        if (chunk.done) return;
        yield (chunk.value! as JSUint8Array).toDart;
      }
    } finally {
      await reader.cancel().toDart;
      reader.releaseLock();
    }
  }

  @override
  void close({bool force = false}) {}
}
