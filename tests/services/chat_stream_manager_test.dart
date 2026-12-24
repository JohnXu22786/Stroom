import 'dart:async';
import 'dart:io';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/services/conversation_record_adapter.dart';
import 'package:stroom/services/conversation_repository_memory.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/ai_stream_event.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/models/message_block.dart';
import 'package:stroom/providers/chat_api_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/locale_provider.dart';
import 'package:stroom/services/chat_retry_policy.dart'
    show TransportRetryPolicy;
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/chat_stream_manager.dart';
import 'package:stroom/providers/chat_manager_provider.dart';
part 'chat_stream_manager_test_p1.dart';
part 'chat_stream_manager_test_p2.dart';
part 'chat_stream_manager_test_p3.dart';
part 'chat_stream_manager_test_p4.dart';

class _EnglishLocaleController extends LocaleSelectionController {
  @override
  Locale? build() => const Locale('en', 'US');
}

// ============================================================================
// Mock provider that yields controlled events for testing
// ============================================================================
class _MockProvider extends BaseChatProvider {
  final List<List<AIStreamEvent>> _rounds;
  int _callCount = 0;
  bool throwOnSubscribe = false;

  /// When non-null, the provider waits for this completer before yielding.
  final Completer<void>? waitForYield;
  final Completer<void>? firstCallStarted;
  final Completer<void>? secondCallStarted;
  final Completer<void>? secondCallGate;
  final eventGates = <Completer<void>>[];
  bool throwAfterYield = false;
  Object? errorAfterYield;
  final Map<int, Object> errorsAfterCall = {};
  final List<List<Map<String, dynamic>>> capturedMessages = [];

  _MockProvider(
    this._rounds, {
    this.waitForYield,
    this.firstCallStarted,
    this.secondCallStarted,
    this.secondCallGate,
  });

  int get callCount => _callCount;

  @override
  String get name => 'MockProvider';

  @override
  List<String> get supportedModelIds => ['test-model'];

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
    if (throwOnSubscribe) {
      throw Exception('Simulated provider error');
    }
    _callCount++;
    if (_callCount == 1 && firstCallStarted != null) {
      firstCallStarted!.complete();
    }
    if (_callCount == 2) {
      if (secondCallStarted != null) secondCallStarted!.complete();
      if (secondCallGate != null) await secondCallGate!.future;
    }
    capturedMessages.add(messages);
    if (_callCount <= _rounds.length) {
      if (waitForYield != null) await waitForYield!.future;
      for (final event in _rounds[_callCount - 1]) {
        yield event;
        if (eventGates.isNotEmpty) await eventGates.removeAt(0).future;
      }
      if (errorsAfterCall[_callCount] != null) {
        throw errorsAfterCall[_callCount]!;
      }
      if (errorAfterYield != null) throw errorAfterYield!;
      if (throwAfterYield) throw Exception('Simulated provider interruption');
    } else {
      if (waitForYield != null) await waitForYield!.future;
      yield AIStreamEvent('Final response');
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
        'model': 'test-model',
        'max_tokens': 4096,
        'temperature': 0.7,
      };
}

// ============================================================================
// Mock provider that simulates tool call streaming (single chain)
// ============================================================================
class _MockToolCallsProvider extends BaseChatProvider {
  int _callCount = 0;

  @override
  String get name => 'MockToolProvider';

  @override
  List<String> get supportedModelIds => ['test-model'];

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
    if (_callCount == 1) {
      yield AIStreamEvent('', toolCalls: [
        {
          'id': 'call_1',
          'type': 'function',
          'function': {
            'name': 'get_weather',
            'arguments': '{"city":"Hangzhou"}',
          },
        },
      ]);
    } else {
      yield AIStreamEvent('The weather is sunny.');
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
        'model': 'test-model',
        'max_tokens': 4096,
        'temperature': 0.7,
      };
}

// ============================================================================
// Helper: create a minimal ModelConfig
// ============================================================================
ModelConfig _createModelConfig() {
  return ModelConfig(
    name: 'Test Model',
    modelId: 'test-model',
    typeConfig: {
      'context': 4096,
      'maxTokens': 2048,
    },
  );
}

// ============================================================================
// Helper: create a ChatService with a controlled mock provider
// ============================================================================
ChatService _makeChatService(BaseChatProvider provider) {
  return ChatService(
    provider: provider,
    modelConfig: _createModelConfig(),
  );
}

// ============================================================================
// Helper: create a minimal user message for history
// ============================================================================
ChatMessage _userMsg(String content, [String? id]) {
  return ChatMessage(
    role: 'user',
    content: content,
    id: id ?? 'u_$content',
  );
}

// ============================================================================
// Tests
// ============================================================================
void main() {
  chatStreamManagerGroup1();
  chatStreamManagerGroup2();
  chatStreamManagerGroup3();
  chatStreamManagerGroup4();
}
