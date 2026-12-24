// Merged from: chat_service_mcp_test.dart,
// chat_service_tool_chain_format_test.dart
//
// No naming conflicts between sources for this file.

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/ai_stream_event.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_event.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/providers/chat_api_provider.dart';
import 'package:stroom/providers/locale_provider.dart'
    show appLocalizationsForLocale;
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/todo_tool_service.dart';
part 'chat_service_tools_test_p1.dart';
part 'chat_service_tools_test_p2.dart';
part 'chat_service_tools_test_p3.dart';

// ====================================================================
// Helper: A mock provider that simulates DeepSeek/OpenRouter responses
// with tool calls in the correct format.
// (Originally from chat_service_tool_chain_format_test.dart)
// ====================================================================
class _MockToolCallProvider extends BaseChatProvider {
  final List<List<Map<String, dynamic>>> _toolCallStreams;
  int _callCount = 0;

  /// Stores the messages received in the last chatStream call for inspection.
  List<Map<String, dynamic>>? lastStreamMessages;

  _MockToolCallProvider(this._toolCallStreams);

  int get callCount => _callCount;

  @override
  String get name => 'MockToolProvider';

  @override
  List<String> get supportedModelIds => [];

  @override
  Stream<AIStreamEvent> chatStream(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = 'medium',
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? extraParams,
    CancelToken? cancelToken,
    String? system,
  }) async* {
    _callCount++;
    lastStreamMessages = messages;

    if (_callCount <= _toolCallStreams.length) {
      // Yield the tool call events for this round
      final toolCalls = _toolCallStreams[_callCount - 1];
      yield AIStreamEvent('', toolCalls: toolCalls);
    } else {
      // Final round: yield text
      yield AIStreamEvent('The weather in Hangzhou is 24°C and sunny.');
    }
  }

  @override
  Future<String> chat(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = 'medium',
    CancelToken? cancelToken,
    Map<String, dynamic>? extraParams,
    String? system,
  }) async {
    return 'Mock response';
  }

  @override
  Map<String, dynamic> get defaultParams => {
        'model': 'deepseek-v4-pro',
        'max_tokens': 4096,
        'temperature': 0.7,
      };
}

// ====================================================================
// Helper: Mock model config
// (Originally from chat_service_tool_chain_format_test.dart)
// ====================================================================
ModelConfig _createMockModelConfig() {
  return ModelConfig(
    name: 'DeepSeek V4 Pro',
    modelId: 'deepseek-v4-pro',
    typeConfig: {
      'context': 65536,
      'maxTokens': 4096,
      'temperature': 0.7,
    },
  );
}

void main() {
  // 初始化测试绑定：让 flutter_test 的 mock HttpClient 接管所有 HTTP
  // 请求（立即返回 400），懒连接测试里的按需连接才会快速失败而非
  // 依赖真实网络/超时。
  TestWidgetsFlutterBinding.ensureInitialized();
  test('MCP missing-tool guidance keeps a localized error prefix', () {
    final english = appLocalizationsForLocale(const Locale('en', 'US'));
    final chinese = appLocalizationsForLocale(const Locale('zh', 'CN'));

    expect(english.toolResultMcpMissingTool('Server', 'search'),
        startsWith('Error:'));
    expect(
        english.toolResultMcpAliasedConflict('search'), startsWith('Error:'));
    expect(
        chinese.toolResultMcpMissingTool('服务器', 'search'), startsWith('错误：'));
    expect(chinese.toolResultMcpAliasedConflict('search'), startsWith('错误：'));
  });
  test('parallel Todo tool calls keep each conversation isolated', () async {
    final adapter = ChatAdapter();
    addTearDown(adapter.dispose);
    // ignore: invalid_use_of_visible_for_testing_member
    addTearDown(TodoToolService.reset);
    adapter.initializeBuiltinTools(const ProviderEntriesState());

    Future<String?> run(String id, {String? task}) async {
      final provider = _MockToolCallProvider([
        [
          {
            'id': 'call_$id',
            'type': 'function',
            'function': {
              'name': 'todowrite',
              'arguments': jsonEncode({
                if (task != null)
                  'todos': [
                    {'content': task, 'status': 'pending', 'priority': 'high'},
                  ],
              }),
            },
          },
        ],
      ]);
      final service = ChatService(
        provider: provider,
        modelConfig: _createMockModelConfig(),
        conversationId: id,
      );
      addTearDown(service.dispose);
      final events = await service
          .sendStreamWithTools(
            'Run tool',
            history: [ChatMessage(role: 'user', content: 'Run tool')],
            tools: TodoToolService.toolDefinitions,
          )
          .toList();
      return events.whereType<ToolCallCompleteEvent>().single.result;
    }

    await Future.wait(
        [run('a', task: 'Buy milk'), run('b', task: 'Book train')]);
    final reads = await Future.wait([run('a'), run('b')]);
    expect(reads[0], contains('Buy milk'));
    expect(reads[0], isNot(contains('Book train')));
    expect(reads[1], contains('Book train'));
    expect(reads[1], isNot(contains('Buy milk')));
  });

  chatServiceToolsGroup1();
  chatServiceToolsGroup2();
  chatServiceToolsGroup3();
}
