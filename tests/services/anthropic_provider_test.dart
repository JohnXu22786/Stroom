import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/ai_stream_event.dart';
import 'package:stroom/providers/anthropic_chat_provider.dart';
import 'package:stroom/providers/chat_api_provider.dart';
import 'package:stroom/providers/locale_provider.dart';

class _ResponseAdapter implements HttpClientAdapter {
  final String body;
  final int statusCode;

  _ResponseAdapter(this.body, this.statusCode);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<dynamic>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      body,
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType]
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dioReturning(String body, {int statusCode = 200}) =>
    Dio()..httpClientAdapter = _ResponseAdapter(body, statusCode);

Matcher _throwsContaining(String expected) => throwsA(isA<Exception>().having(
      (error) => error.toString(),
      'message',
      contains(expected),
    ));

// ============================================================================
// AnthropicChatProvider 测试（官方 Messages API 格式）
// ============================================================================
//
// 覆盖行为：
// 1. 请求体：max_tokens 必填兜底、system 字段、extended thinking 时
//    强制省略 temperature（官方要求 temperature=1）
// 2. SSE 解析：text_delta / thinking_delta / tool_use 块累计 /
//    signature 累计 / stop_reason / error
// 3. 工具调用仅在 stop_reason == tool_use 时产出
// 4. thinking 签名事件、请求头

void main() {
  test('chat setup, malformed response, and HTTP errors follow the locale',
      () async {
    var locale = const Locale('en', 'US');

    await expectLater(
      AnthropicChatProvider(
        baseUrl: 'https://api.anthropic.com/v1/messages',
        apiKey: '',
        localeOverride: () => locale,
      ).chat([]),
      _throwsContaining('API key is not configured'),
    );

    await expectLater(
      AnthropicChatProvider(
        baseUrl: 'https://api.anthropic.com/v1/messages',
        apiKey: 'test',
        dio: _dioReturning('{"content":[]}'),
        localeOverride: () => locale,
      ).chat([]),
      _throwsContaining(
          'Request failed: Exception: API response has no content blocks'),
    );

    final provider = AnthropicChatProvider(
      baseUrl: 'https://api.anthropic.com/v1/messages',
      apiKey: 'test',
      dio: _dioReturning(
        '{"error":{"message":"raw provider detail"}}',
        statusCode: 400,
      ),
      localeOverride: () => locale,
    );
    await expectLater(
      provider.chat([]),
      _throwsContaining('API request failed (HTTP 400): raw provider detail'),
    );
    expect(provider.lastResponseStatusCode, 400);
    expect(provider.lastResponseData, {
      'error': {'message': 'raw provider detail'}
    });

    locale = const Locale('zh', 'CN');
    await expectLater(
      AnthropicChatProvider(
        baseUrl: 'https://api.anthropic.com/v1/messages',
        apiKey: '',
        localeOverride: () => locale,
      ).chat([]),
      _throwsContaining('API 密钥未配置'),
    );
    await expectLater(
      AnthropicChatProvider(
        baseUrl: 'https://api.anthropic.com/v1/messages',
        apiKey: 'test',
        dio: _dioReturning('{"content":[]}'),
        localeOverride: () => locale,
      ).chat([]),
      _throwsContaining('请求失败：Exception: API 返回的 content 列表为空'),
    );
  });

  test('Anthropic stream errors localize framing and preserve server detail',
      () {
    final data = {
      'type': 'error',
      'error': {'message': 'raw server message'},
    };
    var locale = const Locale('en', 'US');

    expect(
      () => processAnthropicStreamData(
        data,
        AnthropicStreamAccumulator(),
        localizations: () => appLocalizationsForLocale(locale),
      ),
      throwsA(isA<Exception>().having(
        (error) => error.toString(),
        'message',
        contains('Anthropic API error: raw server message'),
      )),
    );
    expect(
      () => processAnthropicStreamData(
        {'type': 'error'},
        AnthropicStreamAccumulator(),
        localizations: () => appLocalizationsForLocale(locale),
      ),
      throwsA(isA<Exception>().having(
        (error) => error.toString(),
        'message',
        contains('Anthropic API error: Unknown error'),
      )),
    );

    locale = const Locale('zh', 'CN');
    expect(
      () => processAnthropicStreamData(
        data,
        AnthropicStreamAccumulator(),
        localizations: () => appLocalizationsForLocale(locale),
      ),
      throwsA(isA<Exception>().having(
        (error) => error.toString(),
        'message',
        contains('Anthropic API 错误：raw server message'),
      )),
    );
  });

  group('buildBody', () {
    final provider = AnthropicChatProvider(
      baseUrl: 'https://api.anthropic.com/v1/messages',
      apiKey: 'test-key',
    );

    test('chatStream 也把 system 传给请求体（流式是唯一使用路径）', () {
      // chatStream 内部调用 _buildBody(stream: true, system: system)；
      // 通过 buildBody 验证等效路径（system 在流式下同样进入 body）
      final body = provider.buildBody([
        {'role': 'user', 'content': 'hi'},
      ], model: 'claude-3-5-sonnet', system: '你是助手', stream: true);
      expect(body['system'], '你是助手');
      expect(body['stream'], isTrue);
    });

    test('max_tokens 必填：未传时兜底 65536', () {
      final body = provider.buildBody([
        {'role': 'user', 'content': 'hi'},
      ], model: 'claude-3-5-sonnet');
      expect(body['max_tokens'], 65536);
      expect(body['model'], 'claude-3-5-sonnet');
      expect(body['messages'], hasLength(1));
      expect(body['stream'], isFalse);
    });

    test('传入 max_tokens 时使用传入值', () {
      final body = provider.buildBody(
        [
          {'role': 'user', 'content': 'hi'},
        ],
        model: 'claude-3-5-sonnet',
        maxTokens: 8192,
      );
      expect(body['max_tokens'], 8192);
    });

    test('system 作为顶层字段', () {
      final body = provider.buildBody(
        [
          {'role': 'user', 'content': 'hi'},
        ],
        system: '你是助手',
        model: 'claude-3-5-sonnet',
      );
      expect(body['system'], '你是助手');
      // system 不能出现在 messages 中
      expect(body['messages'], hasLength(1));
    });

    test('extended thinking 开启时省略 temperature（官方要求为 1）', () {
      final body = provider.buildBody(
        [
          {'role': 'user', 'content': 'hi'},
        ],
        model: 'claude-3-5-sonnet',
        temperature: 0.7,
        extraParams: {
          'thinking': {'type': 'enabled', 'budget_tokens': 1024},
          'temperature': 0.7,
        },
      );
      expect(body['temperature'], isNull);
      expect((body['thinking'] as Map)['type'], 'enabled');
    });

    test('extended thinking 开启时省略不兼容的 top_p', () {
      final body = provider.buildBody(
        [
          {'role': 'user', 'content': 'hi'},
        ],
        model: 'claude-3-7-sonnet',
        extraParams: {
          'thinking': {'type': 'enabled', 'budget_tokens': 1024},
          'top_p': 0.8,
        },
      );
      expect(body['thinking'], isNotNull);
      expect(body, isNot(contains('top_p')));

      final topPOnlyBody = provider.buildBody(
        const [],
        model: 'claude-3-7-sonnet',
        extraParams: {'top_p': 0.8},
      );
      expect(topPOnlyBody['top_p'], 0.8);
    });

    test('extended thinking 开启时省略自定义 top_k', () {
      final body = provider.buildBody(
        const [],
        model: 'claude-3-7-sonnet',
        extraParams: {
          'thinking': {'type': 'enabled', 'budget_tokens': 1024},
          'top_k': 40,
        },
      );
      expect(body, isNot(contains('top_k')));

      final topKOnlyBody = provider.buildBody(
        const [],
        model: 'claude-3-7-sonnet',
        extraParams: {'top_k': 40},
      );
      expect(topKOnlyBody['top_k'], 40);

      final openAiBody = OpenAICompatibleChatProvider(
        baseUrl: 'https://api.example.com/v1/chat/completions',
        apiKey: 'test-key',
      ).buildBody(const [], extraParams: {'top_k': 40});
      expect(openAiBody['top_k'], 40);
    });

    test('无 extended thinking 时 temperature 透传', () {
      final body = provider.buildBody(
        [
          {'role': 'user', 'content': 'hi'},
        ],
        model: 'claude-3-5-sonnet',
        extraParams: {'temperature': 0.7},
      );
      expect(body['temperature'], 0.7);
    });

    test('temperature 与 top_p 同时配置时省略 top_p', () {
      final body = provider.buildBody(
        [
          {'role': 'user', 'content': 'hi'},
        ],
        model: 'claude-3-5-sonnet',
        temperature: 0.7,
        extraParams: {'top_p': 0.8},
      );

      expect(body['temperature'], 0.7);
      expect(body, isNot(contains('top_p')));

      final topPOnlyBody = provider.buildBody(
        const [],
        model: 'claude-3-5-sonnet',
        extraParams: {'top_p': 0.8},
      );
      expect(topPOnlyBody['top_p'], 0.8);

      final extraParamsTemperatureBody = provider.buildBody(
        const [],
        model: 'claude-3-5-sonnet',
        extraParams: {'temperature': 0.6, 'top_p': 0.8},
      );
      expect(extraParamsTemperatureBody['temperature'], 0.6);
      expect(extraParamsTemperatureBody, isNot(contains('top_p')));
    });

    test('tools 使用 Anthropic 形状（name/input_schema）', () {
      final body = provider.buildBody(
        [
          {'role': 'user', 'content': 'hi'},
        ],
        model: 'claude-3-5-sonnet',
        tools: [
          {
            'name': 'get_weather',
            'description': '获取天气',
            'input_schema': {'type': 'object'},
          },
        ],
      );
      expect(body['tools'], hasLength(1));
      expect((body['tools'] as List).first['name'], 'get_weather');
    });
  });

  group('请求头', () {
    test('使用 x-api-key 与 anthropic-version（非 Bearer）', () {
      final provider = AnthropicChatProvider(
        baseUrl: 'https://api.anthropic.com/v1/messages',
        apiKey: 'sk-test',
      );
      final headers = provider.defaultHeaders;
      expect(headers['x-api-key'], 'sk-test');
      expect(headers['anthropic-version'], '2023-06-01');
      expect(headers.containsKey('Authorization'), isFalse);
    });
  });

  group('SSE 文本/推理事件（processAnthropicStreamData）', () {
    test('text_delta 产出文本事件', () {
      final events = processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'text_delta', 'text': '你好'},
      }, AnthropicStreamAccumulator());
      expect(events, hasLength(1));
      expect(events[0].text, '你好');
      expect(events[0].isReasoning, isFalse);
    });

    test('thinking_delta 产出推理事件', () {
      final events = processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'thinking_delta', 'thinking': '思考中'},
      }, AnthropicStreamAccumulator());
      expect(events, hasLength(1));
      expect(events[0].text, '思考中');
      expect(events[0].isReasoning, isTrue);
    });

    test('thinking 块开始时的文本产出推理事件并保留后续增量顺序', () {
      final acc = AnthropicStreamAccumulator();
      final initialEvents = processAnthropicStreamData({
        'type': 'content_block_start',
        'index': 0,
        'content_block': {'type': 'thinking', 'thinking': '起始思考'},
      }, acc);
      final deltaEvents = processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'thinking_delta', 'thinking': '后续思考'},
      }, acc);

      expect(initialEvents, hasLength(1));
      expect(initialEvents.single.text, '起始思考');
      expect(initialEvents.single.isReasoning, isTrue);
      expect(deltaEvents.single.text, '后续思考');
      expect(deltaEvents.single.isReasoning, isTrue);
      expect(acc.thinkingSignatures, ['']);
    });

    test('空或 redacted thinking 块不产出事件且签名槽保持对齐', () {
      final acc = AnthropicStreamAccumulator();
      final emptyEvents = processAnthropicStreamData({
        'type': 'content_block_start',
        'index': 0,
        'content_block': {'type': 'thinking', 'thinking': ''},
      }, acc);
      final redactedEvents = processAnthropicStreamData({
        'type': 'content_block_start',
        'index': 1,
        'content_block': {'type': 'redacted_thinking', 'data': 'opaque'},
      }, acc);
      processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'signature_delta', 'signature': 'sig-0'},
      }, acc);
      processAnthropicStreamData({
        'type': 'content_block_start',
        'index': 2,
        'content_block': {'type': 'thinking', 'thinking': 'text'},
      }, acc);
      processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 2,
        'delta': {'type': 'signature_delta', 'signature': 'sig-2'},
      }, acc);

      expect(emptyEvents, isEmpty);
      expect(redactedEvents, isEmpty);
      expect(acc.thinkingSignatures, ['sig-0', 'sig-2']);
    });

    test('空 delta / 其他事件不产出', () {
      expect(
        processAnthropicStreamData(
            {'type': 'message_start'}, AnthropicStreamAccumulator()),
        isEmpty,
      );
      expect(
        processAnthropicStreamData({
          'type': 'content_block_delta',
          'delta': {'type': 'text_delta', 'text': ''},
        }, AnthropicStreamAccumulator()),
        isEmpty,
      );
    });
  });

  group('processAnthropicStreamData（跨事件累计）', () {
    test('tool_use 块：start + input_json_delta 拼接 + stop_reason', () {
      final acc = AnthropicStreamAccumulator();
      final events = <AIStreamEvent>[];

      events.addAll(processAnthropicStreamData({
        'type': 'content_block_start',
        'index': 0,
        'content_block': {
          'type': 'tool_use',
          'id': 'toolu_01',
          'name': 'get_weather',
        },
      }, acc));
      expect(events, isEmpty);
      expect(acc.toolCalls, hasLength(1));

      events.addAll(processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'input_json_delta', 'partial_json': '{"city":'},
      }, acc));
      events.addAll(processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'input_json_delta', 'partial_json': '"HZ"}'},
      }, acc));
      expect((acc.toolCalls[0]!['input'] as String), '{"city":"HZ"}');

      processAnthropicStreamData({
        'type': 'message_delta',
        'delta': {'stop_reason': 'tool_use'},
      }, acc);
      expect(acc.stopReason, 'tool_use');
    });

    test('thinking 签名：多个 signature_delta 拼接', () {
      final acc = AnthropicStreamAccumulator();
      processAnthropicStreamData({
        'type': 'content_block_start',
        'index': 0,
        'content_block': {'type': 'thinking'},
      }, acc);
      processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'signature_delta', 'signature': 'sig-'},
      }, acc);
      processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'signature_delta', 'signature': 'part2'},
      }, acc);
      expect(acc.thinkingSignatures, ['sig-part2']);
    });

    test('error 事件抛出异常', () {
      final acc = AnthropicStreamAccumulator();
      expect(
        () => processAnthropicStreamData({
          'type': 'error',
          'error': {'type': 'invalid_request_error', 'message': 'bad'},
        }, acc),
        throwsA(isA<Exception>()
            .having((e) => e.toString(), 'msg', contains('bad'))),
      );
    });

    test('text_delta 与 thinking_delta 产出事件', () {
      final acc = AnthropicStreamAccumulator();
      final events = processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'text_delta', 'text': '回答'},
      }, acc);
      expect(events.single.text, '回答');
    });
  });

  group('buildToolCallEvent（流末尾产出逻辑）', () {
    test('stop_reason=tool_use 且有累计时产出工具调用事件', () {
      final acc = AnthropicStreamAccumulator();
      processAnthropicStreamData({
        'type': 'content_block_start',
        'index': 0,
        'content_block': {
          'type': 'tool_use',
          'id': 'toolu_01',
          'name': 'get_weather',
        },
      }, acc);
      processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'input_json_delta', 'partial_json': '{"city":"HZ"}'},
      }, acc);
      processAnthropicStreamData({
        'type': 'message_delta',
        'delta': {'stop_reason': 'tool_use'},
      }, acc);

      final event = buildToolCallEvent(acc);
      expect(event, isNotNull);
      expect(event!.isToolCallEvent, isTrue);
      final tc = event.toolCalls!.single;
      expect(tc['id'], 'toolu_01');
      expect(tc['name'], 'get_weather');
      expect(tc['input'], {'city': 'HZ'});
    });

    test('stop_reason 非 tool_use 时不产出（防中断残片）', () {
      final acc = AnthropicStreamAccumulator();
      processAnthropicStreamData({
        'type': 'content_block_start',
        'index': 0,
        'content_block': {
          'type': 'tool_use',
          'id': 'toolu_x',
          'name': 't',
        },
      }, acc);
      processAnthropicStreamData({
        'type': 'message_delta',
        'delta': {'stop_reason': 'end_turn'},
      }, acc);
      expect(buildToolCallEvent(acc), isNull);
    });

    test('无累计工具块时不产出', () {
      final acc = AnthropicStreamAccumulator();
      processAnthropicStreamData({
        'type': 'message_delta',
        'delta': {'stop_reason': 'tool_use'},
      }, acc);
      expect(buildToolCallEvent(acc), isNull);
    });

    test('thinking 签名事件由累计器透出', () {
      final acc = AnthropicStreamAccumulator();
      processAnthropicStreamData({
        'type': 'content_block_start',
        'index': 0,
        'content_block': {'type': 'thinking'},
      }, acc);
      processAnthropicStreamData({
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'signature_delta', 'signature': 'sig-abc'},
      }, acc);
      expect(acc.thinkingSignatures, ['sig-abc']);
    });
  });
}
