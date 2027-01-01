import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/ai_stream_event.dart';
import 'package:stroom/models/chat_event.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/providers/chat_api_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/skill_library.dart';
import 'package:stroom/services/skill_tool_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'sendStreamWithTools keeps the original skill prefix in actual requests',
    () async {
      SharedPreferences.setMockInitialValues({});
      final skill = await SkillLibrary.instance.create(
        name: 'Snapshot skill',
        description: 'Snapshot skill skill fixture.',
        body: 'Original private instructions.',
      );
      final snapshot = formatSkillContent(skill.id, skill.name, skill.body);
      final selectedTurn = ChatMessage(
        role: 'user',
        content: 'Use this skill now.',
        referencedSkillIds: [skill.id],
        referencedSkillNames: {skill.id: skill.name},
        referencedToolNames: const ['read_file'],
        manualSkillContentSnapshots: {skill.id: snapshot},
      );
      final provider = _SkillReceiptProvider(const []);
      final service = ChatService(
        provider: provider,
        modelConfig: _modelConfig(),
      )..setSkillAccess(allowedIds: {skill.id}, loadToolEnabled: true);
      addTearDown(service.dispose);
      const tools = [
        SkillToolService.definition,
        ToolDefinition(
          name: 'read_file',
          description: 'Read a file',
          parameters: {'type': 'object'},
        ),
      ];
      final redactedBodies = <Map<String, dynamic>>[];

      await service
          .sendStreamWithTools(
            selectedTurn.content,
            history: [selectedTurn],
            tools: tools,
            onRequestBody: redactedBodies.add,
          )
          .drain<void>();

      await SkillLibrary.instance.update(
        skill.id,
        name: skill.name,
        description: 'Changed skill instructions.',
        body: 'Changed private instructions.',
      );
      final laterHistory = [
        selectedTurn,
        ChatMessage(role: 'assistant', content: 'Earlier answer.'),
        ChatMessage(role: 'user', content: 'Continue with a new question.'),
      ];
      await service
          .sendStreamWithTools(
            'Continue with a new question.',
            history: laterHistory,
            tools: tools,
            onRequestBody: redactedBodies.add,
          )
          .drain<void>();

      expect(provider.requests, hasLength(2));
      final firstMessages = provider.requests.first;
      final laterMessages = provider.requests.last;
      expect(
        jsonEncode(laterMessages.take(firstMessages.length).toList()),
        jsonEncode(firstMessages),
      );
      expect(firstMessages.first['content'], contains(snapshot));
      expect(jsonEncode(firstMessages), contains('read_file'));
      expect(laterMessages.last['content'], isNot(contains(snapshot)));
      expect(redactedBodies, hasLength(2));
      for (final body in redactedBodies) {
        final encoded = jsonEncode(body);
        expect(encoded, isNot(contains('Original private instructions.')));
        expect(encoded, isNot(contains('Changed private instructions.')));
        expect(encoded, contains('[skill content redacted]'));
        expect(encoded, contains('read_file'));
      }
    },
  );

  test(
    'only the invocation that loads a skill gets a success receipt',
    () async {
      SharedPreferences.setMockInitialValues({});
      final skill = await SkillLibrary.instance.create(
        name: 'Receipt skill',
        description: 'Receipt skill skill fixture.',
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
  final List<List<Map<String, dynamic>>> requests = [];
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
    requests.add(
      messages.map((message) => Map<String, dynamic>.from(message)).toList(),
    );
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
