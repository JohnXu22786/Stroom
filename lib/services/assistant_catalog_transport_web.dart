import 'dart:async';
import 'dart:js_interop';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import 'assistant_catalog_transport_types.dart';

http.Client createAssistantCatalogClient({
  required AssistantCatalogAddressLookup lookup,
  required bool Function(String address) isBlockedAddress,
}) =>
    _WebAssistantCatalogClient();

Future<List<String>> lookupAssistantCatalogAddresses(String host) =>
    Future.error(
      const FormatException(
        'Browser assistant downloads use the browser network stack.',
      ),
    );

@JS('fetch')
external JSPromise<web.Response> _fetch(
  web.RequestInfo input, [
  web.RequestInit init,
]);

class _WebAssistantCatalogClient extends http.BaseClient {
  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) {
      throw http.ClientException('HTTP client is closed.', request.url);
    }
    if (request.method != 'GET') {
      throw http.ClientException(
        'Assistant catalog requests must use GET.',
        request.url,
      );
    }

    final abortController = web.AbortController();
    if (request case http.Abortable(:final abortTrigger?)) {
      unawaited(abortTrigger.whenComplete(() => abortController.abort()));
    }
    final response = await _fetch(
      request.url.toString().toJS,
      web.RequestInit(
        method: 'GET',
        mode: 'cors',
        credentials: 'omit',
        redirect: 'error',
        signal: abortController.signal,
        headers: const {
          'Accept':
              'application/json, application/yaml, text/markdown, text/plain',
        }.jsify()! as web.HeadersInit,
      ),
    ).toDart;
    if (response.redirected || Uri.parse(response.url) != request.url) {
      throw http.ClientException(
        'Assistant catalog redirects are not allowed.',
        request.url,
      );
    }

    final contentLength = int.tryParse(
      response.headers.get('content-length') ?? '',
    );
    return http.StreamedResponse(
      _responseBody(response),
      response.status,
      request: request,
      contentLength: contentLength,
      reasonPhrase: response.statusText,
    );
  }

  @override
  void close() => _closed = true;
}

Stream<List<int>> _responseBody(web.Response response) async* {
  final body = response.body;
  if (body == null) return;

  final reader = body.getReader() as web.ReadableStreamDefaultReader;
  var completed = false;
  try {
    while (true) {
      final chunk = await reader.read().toDart;
      if (chunk.done) {
        completed = true;
        return;
      }
      yield (chunk.value! as JSUint8Array).toDart;
    }
  } finally {
    if (!completed) await reader.cancel().toDart;
    reader.releaseLock();
  }
}
