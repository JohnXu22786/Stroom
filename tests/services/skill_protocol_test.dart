import "package:stroom/pages/chat/chat_types.dart";
import "package:stroom/models/message_block.dart";

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/services/chat_protocol.dart';
import 'package:stroom/services/context_manager.dart';
import 'package:stroom/services/skill_tool_service.dart';

String _flattenStrings(Object? value) {
  if (value is String) return value;
  if (value is Map) return value.values.map(_flattenStrings).join('\n');
  if (value is Iterable) return value.map(_flattenStrings).join('\n');
  return '';
}

void main() {
  test('manual skill snapshots keep their original request prefix', () async {
    const snapshot =
        '<skill_content id="skill&lt;&amp;" name="Name &amp; more">\n'
        'Translate &lt;this&gt; safely v1.\n</skill_content>';
    final firstTurn = ChatMessage(
      role: 'user',
      content: 'translate this',
      referencedSkillIds: const ['skill<&'],
      referencedSkillNames: const {'skill<&': 'Name & more'},
      referencedToolNames: const ['read_file'],
      manualSkillContentSnapshots: const {'skill<&': snapshot},
    );
    final firstHistory = [firstTurn];
    final laterHistory = [
      firstTurn,
      ChatMessage(role: 'assistant', content: 'previous answer'),
      ChatMessage(role: 'user', content: 'What about this one?'),
    ];

    for (final protocol in [
      OpenAIProtocol(),
      AnthropicProtocol(),
      ResponsesProtocol(),
    ]) {
      Future<List<Map<String, dynamic>>> build(
        List<ChatMessage> history,
      ) async {
        final requestHistory = appendSkillSnapshotsToRequestHistory(
          history,
          allowedSkillIds: const {'skill<&'},
          availableToolNames: const {'read_file'},
        );
        return (await protocol.buildRequest(history: requestHistory)).messages;
      }

      final firstRequest = await build(firstHistory);
      final laterRequest = await build(laterHistory);
      expect(
        jsonEncode(laterRequest.take(firstRequest.length).toList()),
        jsonEncode(firstRequest),
      );
      expect(
        jsonEncode(firstRequest),
        contains('Translate &lt;this&gt; safely v1.'),
      );
      expect(jsonEncode(firstRequest), contains('read_file'));
      expect(jsonEncode(laterRequest.last), isNot(contains(snapshot)));
      expect(firstTurn.content, 'translate this');

      final repeatedPreparation = await build(firstHistory);
      expect(jsonEncode(repeatedPreparation), jsonEncode(firstRequest));

      final revoked = appendSkillSnapshotsToRequestHistory(
        laterHistory,
        allowedSkillIds: const {},
        availableToolNames: const {},
      );
      final revokedRequest = await protocol.buildRequest(history: revoked);
      expect(jsonEncode(revokedRequest.messages), isNot(contains(snapshot)));
      expect(jsonEncode(revokedRequest.messages), isNot(contains('read_file')));
    }
  });

  test('autonomous load_skill output replays from its private tool snapshot',
      () async {
    const snapshot =
        '<skill_content id="meeting" name="Meeting">\nTake notes privately.\n</skill_content>';
    final toolTurn = ChatMessage(
      role: 'assistant',
      content: 'I reviewed the meeting.',
      toolCalls: const [
        ToolCallData(
          id: 'load-1',
          name: 'load_skill',
          arguments: {'id': 'meeting'},
          status: ToolCallStatus.completed,
          result: 'Skill tool result omitted from chat history.',
          loadedSkillId: 'meeting',
          loadedSkillName: 'Meeting',
          skillContentSnapshot: snapshot,
        ),
      ],
    );
    final persisted = ChatMessage.fromMap(
      toolTurn.toMap(includeSkillContentSnapshots: true),
    );
    final history = appendSkillSnapshotsToRequestHistory(
      [persisted, ChatMessage(role: 'user', content: 'Continue.')],
      allowedSkillIds: const {'meeting'},
      availableToolNames: const {'load_skill'},
    );

    for (final protocol in [
      OpenAIProtocol(),
      AnthropicProtocol(),
      ResponsesProtocol(),
    ]) {
      final request = await protocol.buildRequest(history: history);
      expect(_flattenStrings(request.messages), contains(snapshot));
    }
    expect(persisted.toolCalls!.single.result, contains('omitted'));

    final unavailable = appendSkillSnapshotsToRequestHistory(
      [persisted, ChatMessage(role: 'user', content: 'Continue.')],
      allowedSkillIds: const {},
      availableToolNames: const {},
    );
    for (final protocol in [
      OpenAIProtocol(),
      AnthropicProtocol(),
      ResponsesProtocol(),
    ]) {
      final request = await protocol.buildRequest(history: unavailable);
      expect(_flattenStrings(request.messages), isNot(contains(snapshot)));
    }

    final redacted = SkillToolService.redactRequestBody(
      {
        'messages': [
          {'content': snapshot},
        ],
      },
      [snapshot, 'Take notes privately.'],
    );
    expect(jsonEncode(redacted), isNot(contains('Take notes privately.')));
    expect(jsonEncode(redacted), contains('[skill content redacted]'));
  });

  test('compaction and output limits preserve an automatic skill snapshot', () {
    const snapshot =
        '<skill_content id="meeting" name="Meeting">\nTake notes privately.\n</skill_content>';
    final compactedToolCall = ToolCallData(
      id: 'load-1',
      name: 'load_skill',
      arguments: const {'id': 'meeting'},
      status: ToolCallStatus.completed,
      result: SkillToolService.historySafeResult('Take notes privately.'),
      loadedSkillId: 'meeting',
      loadedSkillName: 'Meeting',
      skillContentSnapshot: snapshot,
      compactedAt: DateTime(2026),
    );
    final toolCall = ToolCallData(
      id: compactedToolCall.id,
      name: compactedToolCall.name,
      arguments: compactedToolCall.arguments,
      status: compactedToolCall.status,
      result: compactedToolCall.result,
      loadedSkillId: compactedToolCall.loadedSkillId,
      loadedSkillName: compactedToolCall.loadedSkillName,
      skillContentSnapshot: snapshot,
    );

    expect(rebuildToolResultText(compactedToolCall, maxChars: 8), snapshot);
    final regularTool = ToolCallData(
      id: compactedToolCall.id,
      name: 'web_search',
      arguments: compactedToolCall.arguments,
      status: compactedToolCall.status,
      result: compactedToolCall.result,
      compactedAt: compactedToolCall.compactedAt,
    );
    expect(rebuildToolResultText(regularTool), kCompactedToolResultPlaceholder);
    expect(
      ContextManager.estimateHistoryTokens([
        ChatMessage(
          role: 'assistant',
          content: '',
          toolCalls: [compactedToolCall],
        ),
      ]),
      ContextManager.estimateHistoryTokens([
        ChatMessage(role: 'assistant', content: '', toolCalls: [toolCall]),
      ]),
    );
  });

  test('manual receipts precede text without shifting automatic calls', () {
    const calls = [
      ToolCallData(
        id: 'manual',
        name: 'load_skill',
        arguments: {},
        loadedSkillId: 'skill1',
        loadedSkillName: 'Manual',
        presentationOnly: true,
        status: ToolCallStatus.completed,
      ),
      ToolCallData(
        id: 'auto',
        name: 'load_skill',
        arguments: {},
        loadedSkillId: 'skill2',
        loadedSkillName: 'Auto',
        status: ToolCallStatus.completed,
      ),
      ToolCallData(
        id: 'search',
        name: 'search',
        arguments: {},
        status: ToolCallStatus.completed,
      ),
    ];
    const starts = [0, 1, 2];
    const chunks = ['intro', 'middle', 'end'];
    expect(calls.requestRoundStarts(starts), [0, 1]);
    final live = buildAgentChainSegments(
      reasoningSections: [],
      textChunks: chunks,
      toolCalls: calls,
      toolCallRoundStarts: starts,
    );
    final saved = legacyToBlocks(
      reasoningSections: [],
      textChunks: chunks,
      toolCalls: calls,
      toolCallRoundStarts: starts,
    );
    final replay = blocksToSegments(
      saved.map((b) => MessageBlock.fromMap(b.toMap())).toList(),
    );
    for (final segments in [live, replay]) {
      expect(
        segments.map(
          (s) => s is ToolCallSegment
              ? s.data.loadedSkillName ?? s.data.name
              : (s as TextSegment).text,
        ),
        ['Manual', 'intro', 'Auto', 'middle', 'search', 'end'],
      );
    }
  });
  for (final protocol in [
    OpenAIProtocol(),
    AnthropicProtocol(),
    ResponsesProtocol(),
  ]) {
    test(
      '${protocol.runtimeType} omits local skill receipts in history',
      () async {
        final result = await protocol.buildRequest(
          history: [
            ChatMessage(role: 'user', content: 'question'),
            ChatMessage(
              role: 'assistant',
              content: 'visible answer',
              toolCalls: const [
                ToolCallData(
                  id: 'secret_receipt',
                  name: 'load_skill',
                  arguments: {'id': 'secret_id'},
                  status: ToolCallStatus.completed,
                  presentationOnly: true,
                  loadedSkillId: 'secret_id',
                ),
              ],
            ),
            ChatMessage(role: 'user', content: 'next'),
          ],
        );
        final encoded = jsonEncode(result.messages);
        expect(encoded, contains('visible answer'));
        expect(encoded, isNot(contains('secret_')));
        expect(encoded, isNot(contains('load_skill')));
      },
    );
  }
}
