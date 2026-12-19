import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/tencent_studio_http.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';

void main() {
  late Dio client;
  late CancelToken token;
  late List<RequestOptions> seen;
  Stream<Uint8List>? stream;
  int status = 200;
  List<int> bytes = [1, 2, 3];
  setUp(() {
    stream = null;
    status = 200;
    bytes = [1, 2, 3];
    token = CancelToken();
    seen = [];
    client = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            seen.add(request);
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: status,
                data: stream == null
                    ? ResponseBody.fromBytes(bytes, status)
                    : ResponseBody(stream!, status),
              ),
            );
          },
        ),
      );
  });
  Future<Uint8List> send({
    String cookie = 'sid=mock',
    String model = 'hy3-g',
  }) => sendTencentStudioTurn(
    client,
    cookie: cookie,
    model: model,
    grantedModels: {'hy3-g'},
    messages: [
      {'role': 'user', 'content': 'hello'},
    ],
    token: token,
  );
  test('posts to fixed origin once without redirects', () async {
    expect(await send(), bytes);
    final req = seen.single;
    expect(
      req.uri.toString(),
      'https://aistudio.tencent.ai/api/chat/HunyuanDefault',
    );
    expect(req.method, 'POST');
    expect(req.followRedirects, isFalse);
    expect(req.headers['Cookie'], 'sid=mock');
    expect(req.headers['Origin'], req.uri.origin);
    expect(req.headers['Referer'], 'https://aistudio.tencent.ai/');
    expect(req.data['model'], 'HunyuanDefault');
  });
  for (final code in [302, 401, 403, 500]) {
    test('reject status $code without retry', () async {
      status = code;
      await expectLater(
        send(),
        code == 401
            ? throwsA(isA<LlmConnectorAuthenticationRequired>())
            : throwsStateError,
      );
      expect(seen, hasLength(1));
    });
  }
  test('cancel after partial data', () async {
    Stream<Uint8List> partial() async* {
      yield Uint8List(1);
      token.cancel();
    }

    stream = partial();
    await expectLater(send(), throwsA(isA<LlmConnectorRequestCancelled>()));
    expect(seen, hasLength(1));
  });
  test('sanitize transport errors', () async {
    Stream<Uint8List> failed() async* {
      yield Uint8List(1);
      throw StateError('sid=mock');
    }

    stream = failed();
    await expectLater(
      send(),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          isNot(contains('sid=mock')),
        ),
      ),
    );
  });
  test('refuse cancelled request', () async {
    token.cancel();
    await expectLater(send(), throwsA(isA<LlmConnectorRequestCancelled>()));
    expect(seen, isEmpty);
  });
  test('validate cookies and model before sending', () async {
    for (final value in ['', 'sid=x; sid=y', 'sid=a\nX: b']) {
      await expectLater(
        send(cookie: value),
        throwsA(isA<LlmConnectorAuthenticationRequired>()),
      );
    }
    await expectLater(send(model: 'hunyuan-default'), throwsStateError);
    expect(seen, isEmpty);
  });
  for (final size in [0, 8388609]) {
    test('reject response size $size', () async {
      bytes = Uint8List(size);
      await expectLater(send(), throwsStateError);
    });
  }
}
