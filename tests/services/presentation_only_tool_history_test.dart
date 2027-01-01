import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/services/anthropic_protocol.dart';
import 'package:stroom/services/openai_protocol.dart';
import 'package:stroom/services/responses_protocol.dart';

void main() {
  ToolCallData callFromBeta(Map<String, dynamic> map) =>
      ToolCallData.fromMap(map);

  final oldReceipt = callFromBeta({
    'id': 'skill-receipt-1',
    'name': 'load_skill',
    'arguments': {'id': 'skill-x'},
    'status': 'completed',
    'result': 'manual skill receipt',
    'presentationOnly': true,
  });
  final realCall = callFromBeta({
    'id': 'real-call-1',
    'name': 'lookup',
    'arguments': {'query': 'weather'},
    'status': 'completed',
    'result': 'sunny',
  });
  final secondRealCall = callFromBeta({
    'id': 'real-call-2',
    'name': 'lookup',
    'arguments': {'query': 'weather'},
    'status': 'completed',
    'result': 'sunny',
  });
  final interleavedReceipt = callFromBeta({
    'id': 'skill-receipt-2',
    'name': 'load_skill',
    'arguments': {'id': 'skill-y'},
    'status': 'completed',
    'result': 'another manual skill receipt',
    'presentationOnly': true,
  });

  for (final protocol in [
    OpenAIProtocol(),
    AnthropicProtocol(),
    ResponsesProtocol(),
  ]) {
    test(
      '${protocol.name} omits beta receipts but keeps real tool history',
      () async {
        final request = await protocol.buildRequest(
          history: [
            ChatMessage(
              role: 'assistant',
              content: '',
              toolCalls: [oldReceipt, realCall],
              toolCallRoundStarts: [0],
            ),
          ],
        );
        expect(request.messages.toString(), isNot(contains('skill-receipt-1')));
        expect(request.messages.toString(), isNot(contains('load_skill')));
        expect(request.messages.toString(), contains('real-call-1'));
        expect(request.messages.toString(), contains('lookup'));
      },
    );
  }

  test(
    'Responses shifts round boundaries after omitting beta receipts',
    () async {
      final request = await const ResponsesProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'assistant',
            content: '',
            toolCalls: [oldReceipt, realCall, secondRealCall],
            toolCallRoundStarts: [1, 2],
          ),
        ],
      );

      expect(request.messages, [
        {
          'type': 'function_call',
          'call_id': 'real-call-1',
          'name': 'lookup',
          'arguments': '{"query":"weather"}',
        },
        {
          'type': 'function_call_output',
          'call_id': 'real-call-1',
          'output': 'sunny',
        },
        {
          'type': 'function_call',
          'call_id': 'real-call-2',
          'name': 'lookup',
          'arguments': '{"query":"weather"}',
        },
        {
          'type': 'function_call_output',
          'call_id': 'real-call-2',
          'output': 'sunny',
        },
      ]);
    },
  );

  test('Responses does not assign a section to a receipt-only round', () async {
    final request = await const ResponsesProtocol().buildRequest(
      history: [
        ChatMessage(
          role: 'assistant',
          content: '',
          toolCalls: [oldReceipt, realCall, secondRealCall],
          toolCallRoundStarts: [0, 1, 2],
          reasoningSections: ['real call round one', 'real call round two'],
        ),
      ],
    );

    expect(request.messages, [
      {
        'type': 'reasoning',
        'summary': [
          {'type': 'summary_text', 'text': 'real call round one'},
        ],
      },
      {
        'type': 'function_call',
        'call_id': 'real-call-1',
        'name': 'lookup',
        'arguments': '{"query":"weather"}',
      },
      {
        'type': 'function_call_output',
        'call_id': 'real-call-1',
        'output': 'sunny',
      },
      {
        'type': 'reasoning',
        'summary': [
          {'type': 'summary_text', 'text': 'real call round two'},
        ],
      },
      {
        'type': 'function_call',
        'call_id': 'real-call-2',
        'name': 'lookup',
        'arguments': '{"query":"weather"}',
      },
      {
        'type': 'function_call_output',
        'call_id': 'real-call-2',
        'output': 'sunny',
      },
    ]);
  });

  test(
    'Responses preserves round boundaries around interleaved receipts',
    () async {
      final request = await const ResponsesProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'assistant',
            content: '',
            toolCalls: [realCall, interleavedReceipt, secondRealCall],
            toolCallRoundStarts: [0, 2],
            reasoningSections: ['first round', 'second round'],
          ),
        ],
      );

      expect(request.messages, [
        {
          'type': 'reasoning',
          'summary': [
            {'type': 'summary_text', 'text': 'first round'},
          ],
        },
        {
          'type': 'function_call',
          'call_id': 'real-call-1',
          'name': 'lookup',
          'arguments': '{"query":"weather"}',
        },
        {
          'type': 'function_call_output',
          'call_id': 'real-call-1',
          'output': 'sunny',
        },
        {
          'type': 'reasoning',
          'summary': [
            {'type': 'summary_text', 'text': 'second round'},
          ],
        },
        {
          'type': 'function_call',
          'call_id': 'real-call-2',
          'name': 'lookup',
          'arguments': '{"query":"weather"}',
        },
        {
          'type': 'function_call_output',
          'call_id': 'real-call-2',
          'output': 'sunny',
        },
      ]);
    },
  );
}
