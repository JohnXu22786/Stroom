import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/chatplayground_http.dart';
import 'package:stroom/services/llm_connector_authentication.dart';
import 'package:stroom/services/llm_connector_cancellation.dart';

class _Wire implements HttpClientAdapter {
  final bytes = <int>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'GET')
      return ResponseBody.fromString(
        '[{"botId":"bot","modelName":"m","group":"chat"}]',
        200,
        headers: {
          'content-type': ['application/json'],
        },
      );
    await for (final chunk in requestStream!) {
      bytes.addAll(chunk);
    }
    return ResponseBody.fromString(
      '回复',
      200,
      headers: {
        'content-type': ['text/plain;charset=UTF-8'],
      },
    );
  }
}

void main() {
  for (final mode in ['ok', 'rotate', 'cancel', '401']) {
    test('catalog request $mode', () async {
      final token = CancelToken();
      var calls = 0;
      var secret = 'mock';
      final client = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              calls++;
              expect(r.method, 'GET');
              expect(
                r.uri.toString(),
                'https://app.chatplayground.ai/api/models',
              );
              expect(r.followRedirects, isFalse);
              expect(r.headers['Authorization'], 'Bearer mock');
              if (mode == 'rotate') secret = 'new';
              if (mode == 'cancel') token.cancel();
              h.resolve(
                Response(
                  requestOptions: r,
                  statusCode: mode == '401' ? 401 : 200,
                  data: [
                    {
                      'botId': 'bot',
                      'modelName': 'm',
                      'group': 'chat',
                      'endpoint': 'azure',
                    },
                  ],
                ),
              );
            },
          ),
        );
      addTearDown(client.close);
      final result = listChatPlaygroundModels(
        client: client,
        token: token,
        credential: () async => secret,
      );
      if (mode == 'ok') {
        expect((await result).keys.single, 'bot');
      } else {
        await expectLater(
          result,
          throwsA(
            mode == 'cancel'
                ? isA<LlmConnectorRequestCancelled>()
                : isA<LlmConnectorAuthenticationRequired>(),
          ),
        );
      }
      expect(calls, 1);
    });
  }

  test('explicit text routes exclude ambiguous and unavailable bots', () {
    const bot = {
      'botId': 'a',
      'modelName': 'm',
      'group': 'chat',
      'endpoint': 'azure',
    };
    final rows = [
      bot,
      {...bot, 'botId': 'b', 'endpoint': 'lmsys'},
      {...bot, 'botId': 'c', 'premiumOnly': true},
      {...bot, 'botId': 'd', 'active': false},
      {...bot, 'botId': 'e', 'endpoint': 'perplexity'},
      {...bot, 'botId': 'f'}..remove('endpoint'),
      {...bot, 'botId': 'g'},
      {...bot, 'botId': 'g', 'active': false},
      {...bot, 'botId': 'g'},
    ];
    for (final raw in [
      rows,
      {'data': rows},
      {'models': rows},
    ]) {
      expect(chatPlaygroundCatalog(raw), {
        'a': (model: 'm', endpoint: ChatPlaygroundEndpoint.azure),
        'b': (model: 'm', endpoint: ChatPlaygroundEndpoint.lmsys),
      });
    }
  });
  test('send plain UTF-8 JSON without double encoding', () async {
    final wire = _Wire();
    final client = Dio()..httpClientAdapter = wire;
    addTearDown(client.close);
    final reply = await sendChatPlayground(
      client: client,
      token: CancelToken(),
      credential: () async => 'mock',
      endpoint: ChatPlaygroundEndpoint.azure,
      botId: 'bot',
      model: 'm',
      messages: [
        {'role': 'user', 'content': '你好'},
      ],
    );
    expect(reply, '回复');
    expect(
      jsonDecode(utf8.decode(wire.bytes))['messages'].single['content'],
      '你好',
    );
  });
  for (final mode in [
    'azure',
    'lmsys',
    'removed',
    'duplicate',
    'rotate',
    'cancel',
    '401',
    'redirect',
    'html',
    'mismatch',
    'disabled',
    'premium',
    'unknown',
    'malformed',
  ]) {
    test('ChatPlayground $mode', () async {
      final endpoint = mode == 'lmsys'
          ? ChatPlaygroundEndpoint.lmsys
          : ChatPlaygroundEndpoint.azure;
      final calls = <RequestOptions>[];
      final token = CancelToken();
      var secret = 'mock';
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (r, h) {
              calls.add(r);
              if (r.method == 'GET') {
                if (mode == 'cancel') token.cancel();
                if (mode == 'rotate') secret = 'next';
                final row = {
                  'botId': 'bot',
                  'group': 'chat',
                  'modelName': 'm',
                  if (mode != 'unknown')
                    'active': mode == 'malformed'
                        ? 'false'
                        : mode != 'disabled',
                  if (mode != 'unknown') 'premiumOnly': mode == 'premium',
                  if (mode != 'unknown')
                    'endpoint': mode == 'mismatch' ? 'other' : endpoint.name,
                };
                return h.resolve(
                  Response(
                    requestOptions: r,
                    statusCode: 200,
                    data: {
                      'models': [
                        if (mode != 'removed') row,
                        if (mode == 'duplicate') row,
                      ],
                    },
                  ),
                );
              }
              final code = switch (mode) {
                '401' => 401,
                'redirect' => 302,
                _ => 200,
              };
              h.resolve(
                Response<ResponseBody>(
                  requestOptions: r,
                  statusCode: code,
                  headers: Headers.fromMap({
                    'content-type': [
                      mode == 'html' ? 'text/html' : 'text/plain',
                    ],
                  }),
                  data: ResponseBody.fromString('reply', code),
                ),
              );
            },
          ),
        );
      addTearDown(dio.close);
      final result = sendChatPlayground(
        client: dio,
        token: token,
        credential: () async => secret,
        endpoint: endpoint,
        botId: 'bot',
        model: 'm',
        messages: [
          {'role': 'user', 'content': '你好'},
        ],
      );
      if (mode == endpoint.name || mode == 'unknown') {
        expect(await result, 'reply');
      } else {
        await expectLater(
          result,
          throwsA(switch (mode) {
            'rotate' || '401' => isA<LlmConnectorAuthenticationRequired>(),
            'cancel' => isA<LlmConnectorRequestCancelled>(),
            _ => isA<StateError>(),
          }),
        );
      }
      expect(calls.first.uri.path, '/api/models');
      for (final r in calls) {
        expect(r.uri.origin, 'https://app.chatplayground.ai');
        expect(r.followRedirects, isFalse);
        expect(r.headers['Authorization'], 'Bearer mock');
      }
      if (const {
        'removed',
        'duplicate',
        'rotate',
        'cancel',
        'mismatch',
        'disabled',
        'premium',
        'malformed',
      }.contains(mode)) {
        expect(calls, hasLength(1));
      } else {
        expect(calls, hasLength(2));
        expect(calls.last.uri.path, '/api/chat/${endpoint.name}');
        expect(calls.last.contentType, 'text/plain;charset=UTF-8');
        final body = jsonDecode(calls.last.data as String) as Map;
        expect(body['noSave'], true);
        expect(body['messages'].single['content'], '你好');
      }
    });
  }
}
