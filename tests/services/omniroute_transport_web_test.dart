@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/omniroute_transport.dart'
    if (dart.library.js_interop) 'package:stroom/services/omniroute_transport_web.dart';
import 'package:web/web.dart' as web;

void main() {
  test('OmniRoute uses credential-free, redirect-blocking Fetch for SSE',
      () async {
    final original = globalContext['fetch'];
    addTearDown(() => globalContext['fetch'] = original);
    late web.RequestInit captured;
    globalContext['fetch'] = ((JSString url, web.RequestInit init) {
      captured = init;
      return Future.value(web.Response('data: hello\n\n'.toJS)).toJS;
    }).toJS;
    final dio = omniRouteTransport(Dio());
    final result = await dio.post<ResponseBody>(
      'https://gateway.example/v1/chat/completions',
      data: {'stream': true},
      options: Options(responseType: ResponseType.stream, headers: {
        'Authorization': 'Bearer test-key',
      }),
    );
    expect(captured.credentials, 'omit');
    expect(captured.redirect, 'error');
    expect(
        web.Headers(captured.headers).get('authorization'), 'Bearer test-key');
    expect(
        await utf8.decoder.bind(result.data!.stream).join(), 'data: hello\n\n');
  });
}
