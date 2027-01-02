// These provider helpers and overrides are intentionally exposed for tests.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/anthropic_chat_provider.dart';
import 'package:stroom/providers/chat_api_provider.dart';

class _CaptureAdapter implements HttpClientAdapter {
  Map<String, dynamic>? body;
  final int statusCode;
  final String response;

  _CaptureAdapter(this.response, {this.statusCode = 200});

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<dynamic>? cancelFuture) async {
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      body = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    }
    return ResponseBody.fromString(response, statusCode, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const messages = [
    {'role': 'user', 'content': 'hello'},
  ];

  group('OpenAI compatible protocol effort', () {
    test('omits unselected effort and keeps explicit Responses siblings', () {
      final provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.test/v1/responses',
        apiKey: 'key',
        endpointType: 'responses',
      );

      final body = provider.buildBody(
        messages,
        reasoning: true,
        extraParams: {
          'reasoning': {'summary': 'concise'},
        },
      );

      expect(body['reasoning'], {'summary': 'concise'});
      expect(body['reasoning'], isNot(contains('effort')));
    });

    test('sends selected effort in Responses and preserves nested siblings',
        () {
      final provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.test/v1/responses',
        apiKey: 'key',
        endpointType: 'responses',
      );

      final body = provider.buildBody(
        messages,
        reasoning: true,
        reasoningEffort: 'xhigh',
        extraParams: {
          'reasoning': {'summary': 'concise'},
        },
      );

      expect(body['reasoning'], {'effort': 'xhigh', 'summary': 'concise'});
    });

    test('selected effort requests an automatic summary by default', () {
      final provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.test/v1/responses',
        apiKey: 'key',
        endpointType: 'responses',
      );

      final body = provider.buildBody(
        messages,
        reasoning: true,
        reasoningEffort: 'high',
      );

      expect(body['reasoning'], {'effort': 'high', 'summary': 'auto'});
    });

    test('keeps an explicitly disabled summary sibling', () {
      final provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.test/v1/responses',
        apiKey: 'key',
        endpointType: 'responses',
      );

      final body = provider.buildBody(
        messages,
        reasoning: true,
        reasoningEffort: 'high',
        extraParams: {
          'reasoning': {'summary': null},
        },
      );

      expect(body['reasoning'], {'effort': 'high', 'summary': null});
    });

    test('preserves a non-map custom Responses reasoning value', () {
      final provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.test/v1/responses',
        apiKey: 'key',
        endpointType: 'responses',
      );

      final body = provider.buildBody(
        messages,
        reasoning: true,
        reasoningEffort: 'high',
        extraParams: {'reasoning': 'vendor-specific'},
      );

      expect(body['reasoning'], 'vendor-specific');
    });

    test('sends selected effort at Chat Completions top level', () {
      final provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.test/v1/chat/completions',
        apiKey: 'key',
      );

      expect(
        provider.buildBody(messages,
            reasoning: true, reasoningEffort: 'high')['reasoning_effort'],
        'high',
      );
      expect(provider.buildBody(messages, reasoning: true),
          isNot(contains('reasoning_effort')));
    });

    test('non-streaming HTTP request encodes the selected protocol field',
        () async {
      final adapter = _CaptureAdapter(
          '{"output":[{"type":"message","content":[{"type":"output_text","text":"ok"}]}]}');
      final provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.test/v1/responses',
        apiKey: 'key',
        endpointType: 'responses',
        dio: Dio()..httpClientAdapter = adapter,
      );

      await provider.chat(messages, reasoning: true, reasoningEffort: 'low');
      expect(adapter.body?['reasoning'], {'effort': 'low', 'summary': 'auto'});
    });

    test('streaming HTTP request encodes effort and tools together', () async {
      String? sentBody;
      final provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.test/v1/chat/completions',
        apiKey: 'key',
        sseStreamOverride: (url, headers, body,
            {cancelToken, locale, onResponseHeaders}) {
          sentBody = body;
          return Stream.value(
              'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n');
        },
      );
      await provider.chatStream(messages,
          reasoning: true,
          reasoningEffort: 'high',
          tools: [
            {
              'type': 'function',
              'function': {'name': 'lookup'}
            },
          ]).toList();
      final body = jsonDecode(sentBody!) as Map<String, dynamic>;
      expect(body['reasoning_effort'], 'high');
      expect(body['tools'], hasLength(1));
    });

    test('HTTP error request still carries selected effort', () async {
      final adapter = _CaptureAdapter(
        '{"error":{"message":"bad request"}}',
        statusCode: 400,
      );
      final provider = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.test/v1/chat/completions',
        apiKey: 'key',
        dio: Dio()..httpClientAdapter = adapter,
      );
      await expectLater(
        provider.chat(messages, reasoning: true, reasoningEffort: 'medium'),
        throwsA(isA<Exception>()),
      );
      expect(adapter.body?['reasoning_effort'], 'medium');
    });
  });

  group('Anthropic protocol effort', () {
    final provider = AnthropicChatProvider(
      baseUrl: 'https://api.anthropic.com/v1/messages',
      apiKey: 'key',
    );

    test('uses required max_tokens fallback and output_config effort', () {
      final body = provider.buildBody(
        messages,
        reasoning: true,
        reasoningEffort: 'high',
      );
      expect(body['max_tokens'], 65536);
      expect(body['output_config'], {'effort': 'high'});
    });

    test('preserves output_config siblings and explicit custom override', () {
      final body = provider.buildBody(
        messages,
        reasoning: true,
        reasoningEffort: 'high',
        extraParams: {
          'output_config': {
            'format': {'type': 'json'},
            'effort': 'low'
          },
        },
      );
      expect(body['output_config'], {
        'effort': 'low',
        'format': {'type': 'json'},
      });
    });

    test('non-streaming HTTP request encodes Anthropic effort', () async {
      final adapter =
          _CaptureAdapter('{"content":[{"type":"text","text":"ok"}]}');
      final httpProvider = AnthropicChatProvider(
        baseUrl: 'https://api.anthropic.com/v1/messages',
        apiKey: 'key',
        dio: Dio()..httpClientAdapter = adapter,
      );
      await httpProvider.chat(messages,
          reasoning: true, reasoningEffort: 'max');
      expect(adapter.body?['output_config'], {'effort': 'max'});
      expect(adapter.body?['max_tokens'], 65536);
    });
  });
}
