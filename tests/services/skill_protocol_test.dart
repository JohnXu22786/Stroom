import "package:stroom/pages/chat/chat_types.dart";
import "package:stroom/models/message_block.dart";

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/services/chat_protocol.dart';

void main() {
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
