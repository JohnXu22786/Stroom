import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/kimi_web_chat.dart';

void main() {
  final body = {
    'model': 'k3',
    'reasoning_effort': 'low',
    'messages': [
      {'role': 'system', 'content': 'brief'},
      {'role': 'user', 'content': '你好'},
      {'role': 'assistant', 'content': 'hi'},
      {
        'role': 'user',
        'content': [
          {'type': 'text', 'text': 'why'},
        ],
      },
    ],
  };
  late Dio client;
  late CancelToken token;
  late List<RequestOptions> calls;
  var mime = 'application/connect+json';
  setUp(() {
    calls = [];
    token = CancelToken();
    client = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            calls.add(request);
            final text = utf8.encode(
              '{"op":"set","mask":"block.text","block":{"text":{"content":"yes"}}}',
            );
            final headers = {
              'content-type': [mime],
            };
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                headers: Headers.fromMap(headers),
                data: ResponseBody.fromBytes(
                  [0, 0, 0, 0, text.length, ...text, 2, 0, 0, 0, 2, 123, 125],
                  200,
                  headers: headers,
                ),
              ),
            );
          },
        ),
      );
  });
  for (final model in ['k3', 'k2d6']) {
    test('Kimi sends framed UTF8 history for $model', () async {
      final answer = await KimiWebChat.send(
        authorizedClient: client,
        body: {...body, 'model': model},
        cancelToken: token,
      ).single;
      expect(answer.text, 'yes');
      final request = calls.single;
      expect(
        request.uri.toString(),
        'https://www.kimi.ai/apiv2/kimi.gateway.chat.v1.ChatService/Chat',
      );
      expect(request.followRedirects, isFalse);
      expect(request.cancelToken, same(token));
      expect(request.contentType, mime);
      final data = request.data as Uint8List;
      expect(data.first, 0);
      expect(ByteData.sublistView(data).getUint32(1), data.length - 5);
      final decoded = jsonDecode(utf8.decode(data.sublist(5)));
      expect(decoded['options']['system_prompt'], 'brief');
      expect(decoded['options']['reasoning_effort'], 'REASONING_EFFORT_LOW');
      expect(
        decoded['message']['blocks'][0]['text']['content'],
        '你好\n\nAssistant: hi\n\nUser: why',
      );
    });
  }
  test('Kimi rejects unsupported inputs before transport', () async {
    for (final change in [
      {
        'tools': [{}],
      },
      {'model': 'unknown'},
      {'reasoning_effort': 'high'},
      {
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'image'},
            ],
          },
        ],
      },
    ]) {
      await expectLater(
        KimiWebChat.send(
          authorizedClient: client,
          body: {...body, ...change},
          cancelToken: token,
        ).toList(),
        throwsFormatException,
      );
    }
    expect(calls, isEmpty);
  });
  test('Kimi rejects cancelled requests locally', () async {
    token.cancel();
    await expectLater(
      KimiWebChat.send(
        authorizedClient: client,
        body: body,
        cancelToken: token,
      ).toList(),
      throwsA(isA<DioException>()),
    );
    expect(calls, isEmpty);
  });
  test('Kimi refuses HTML login responses', () async {
    mime = 'text/html';
    await expectLater(
      KimiWebChat.send(
        authorizedClient: client,
        body: body,
        cancelToken: token,
      ).toList(),
      throwsStateError,
    );
  });
}
