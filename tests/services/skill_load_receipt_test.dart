import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/ai_stream_event.dart';
import 'package:stroom/models/chat_event.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/providers/chat_api_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/skill_library.dart';
import 'package:stroom/services/skill_tool_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'only the invocation that loads a skill gets a success receipt',
    () async {
      SharedPreferences.setMockInitialValues({});
      final skill = await SkillLibrary.instance.create(
        name: 'Receipt skill',
        body: 'Private skill instructions',
      );
      final provider = _SkillReceiptProvider([
        {
          'id': 'call_success',
          'type': 'function',
          'function': {
            'name': kLoadSkillToolName,
            'arguments': '{"id":"${skill.id}"}',
          },
        },
        {
          'id': 'call_duplicate',
          'type': 'function',
          'function': {
            'name': kLoadSkillToolName,
            'arguments': '{"id":"${skill.id}"}',
          },
        },
        {
          'id': 'call_denied',
          'type': 'function',
          'function': {
            'name': kLoadSkillToolName,
            'arguments': '{"id":"not-authorized"}',
          },
        },
        {
          'id': 'call_missing_id',
          'type': 'function',
          'function': {'name': kLoadSkillToolName, 'arguments': '{}'},
        },
      ]);
      final service = ChatService(
        provider: provider,
        modelConfig: _modelConfig(),
      )..setSkillAccess(allowedIds: {skill.id}, loadToolEnabled: true);
      addTearDown(service.dispose);

      final events = <ChatEvent>[];
      await service
          .sendStreamWithTools(
            'Load a skill',
            history: [ChatMessage(role: 'user', content: 'Load a skill')],
            tools: const [SkillToolService.definition],
          )
          .listen(events.add, onError: (error) => fail('$error'))
          .asFuture();

      final completions = {
        for (final event in events.whereType<ToolCallCompleteEvent>())
          event.toolCallId: event,
      };
      final successful = completions['call_success']!;
      expect(successful.loadedSkillId, skill.id);
      expect(successful.loadedSkillName, skill.name);
      expect(successful.isError, isFalse);

      for (final id in ['call_duplicate', 'call_denied', 'call_missing_id']) {
        final failed = completions[id]!;
        expect(failed.loadedSkillId, isNull, reason: id);
        expect(failed.loadedSkillName, isNull, reason: id);
        expect(failed.isError, isTrue, reason: id);
      }
    },
  );
}

class _SkillReceiptProvider extends BaseChatProvider {
  _SkillReceiptProvider(this._toolCalls);

  final List<Map<String, dynamic>> _toolCalls;
  int _callCount = 0;

  @override
  String get name => 'SkillReceiptProvider';

  @override
  List<String> get supportedModelIds => const [];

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
    if (_callCount++ == 0) {
      yield AIStreamEvent('', toolCalls: _toolCalls);
    } else {
      yield AIStreamEvent('Done');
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
  }) async =>
      'Done';

  @override
  Map<String, dynamic> get defaultParams => const {
        'model': 'receipt-test-model',
        'max_tokens': 256,
        'temperature': 0.7,
      };
}

ModelConfig _modelConfig() => ModelConfig(
      name: 'Receipt test model',
      modelId: 'receipt-test-model',
      typeConfig: const {'context': 4096, 'maxTokens': 256, 'temperature': 0.7},
    );
