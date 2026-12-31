import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/mcp.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/task_flow/models/block_type_definition.dart';
import 'package:stroom/task_flow/models/io_type.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/services/task_flow_mcp.dart';
import 'package:stroom/task_flow/services/task_flow_validator.dart';

void main() {
  group('flow MCP arguments', () {
    test('maps input through JSON values without evaluating text', () {
      expect(
        parseFlowMcpArguments('{"query":"\$flow_input","n":2}', '2+2'),
        {'query': '2+2', 'n': 2},
      );
    });

    test('rejects malformed JSON and non-object arguments', () {
      expect(() => parseFlowMcpArguments('{oops', 'x'), throwsFormatException);
      expect(() => parseFlowMcpArguments('[1,2]', 'x'), throwsFormatException);
    });
  });

  group('FlowMcpToolService', () {
    test('preflight rejects malformed MCP parameters and disabled configs',
        () async {
      final flow = TaskFlowDefinition(
        inputType: IOType.text,
        blocks: [
          TaskFlowBlock(
            typeKey: BlockType.mcp,
            params: {
              'configId': 'mcp-1',
              'toolName': 'lookup',
              'argumentsJson': '{bad json',
              'timeoutSeconds': 30,
            },
          ),
        ],
      );
      await expectLater(
        validateTaskFlow(flow, [const FlowRunInput(text: 'notes')],
            providers: _providers(), assistants: const []),
        throwsA(isA<TaskFlowValidationException>()),
      );
      final fractionalTimeoutFlow = flow.copyWith(
        blocks: [
          flow.blocks.single.copyWithParams({
            'argumentsJson': '{}',
            'timeoutSeconds': 1.5,
          }),
        ],
      );
      await expectLater(
        validateTaskFlow(
            fractionalTimeoutFlow, [const FlowRunInput(text: 'notes')],
            providers: _providers(), assistants: const []),
        throwsA(isA<TaskFlowValidationException>()),
      );
      final validFlow = flow.copyWith(
        blocks: [
          flow.blocks.single.copyWithParams({'argumentsJson': '{}'})
        ],
      );
      await expectLater(
        validateTaskFlow(validFlow, [const FlowRunInput(text: 'notes')],
            providers: _providers(
              groups: const [
                McpProviderGroup(id: 'study', name: 'Study', enabled: false)
              ],
            ),
            assistants: const []),
        throwsA(isA<TaskFlowValidationException>()),
      );
    });

    test('keeps the MCP config and tool selection when a flow is restored', () {
      final flow = TaskFlowDefinition(
        inputType: IOType.text,
        blocks: [
          TaskFlowBlock(
            typeKey: BlockType.mcp,
            params: {
              'configId': 'mcp-1',
              'toolName': 'lookup',
              'argumentsJson': '{"query":"\$flow_input"}',
              'timeoutSeconds': 20,
            },
          ),
        ],
      );
      final restored = TaskFlowDefinition.fromMap(flow.toMap());
      expect(restored.blocks.single.typeKey, BlockType.mcp);
      expect(restored.blocks.single.params['configId'], 'mcp-1');
      expect(restored.blocks.single.params['toolName'], 'lookup');
    });

    test('runs a discovered tool using a fresh enabled configuration',
        () async {
      final fake = _FakeFlowMcpClient();
      final service = FlowMcpToolService(clientFactory: (_) => fake);
      var cancelInstalled = false;
      final output = await service.call(
        providers: _providers(),
        configId: 'mcp-1',
        toolName: 'lookup',
        input: 'class notes',
        argumentsJson: '{"query":"\$flow_input"}',
        timeout: const Duration(seconds: 1),
        onCancelChanged: (cancel) => cancelInstalled = cancel != null,
      );
      expect(output, 'result text');
      expect(fake.arguments, {'query': 'class notes'});
      expect(fake.disposed, isTrue);
      expect(cancelInstalled, isFalse);
    });

    test('rejects disabled groups before creating an MCP client', () async {
      var created = false;
      final service = FlowMcpToolService(clientFactory: (_) {
        created = true;
        return _FakeFlowMcpClient();
      });
      final providers = _providers(
        groups: const [
          McpProviderGroup(id: 'study', name: 'Study', enabled: false)
        ],
      );
      await expectLater(
        service.call(
          providers: providers,
          configId: 'mcp-1',
          toolName: 'lookup',
          input: 'x',
          argumentsJson: '{}',
          timeout: const Duration(seconds: 1),
          onCancelChanged: (_) {},
        ),
        throwsStateError,
      );
      expect(created, isFalse);
    });

    test('disposes its owned client when the flow cancels an active call',
        () async {
      final fake = _FakeFlowMcpClient();
      fake.waitForCall = true;
      fake.waitForCancel = true;
      final service = FlowMcpToolService(clientFactory: (_) => fake);
      void Function()? cancel;
      final running = service.call(
        providers: _providers(),
        configId: 'mcp-1',
        toolName: 'lookup',
        input: 'x',
        argumentsJson: '{}',
        timeout: const Duration(seconds: 2),
        onCancelChanged: (next) => cancel = next,
      );
      final cancelledResult = expectLater(
        running,
        throwsA(isA<FlowMcpCancelledException>()),
      );
      await Future<void>.delayed(Duration.zero);
      cancel!();
      await Future<void>.delayed(Duration.zero);
      expect(fake.disposed, isFalse);
      fake.finishCancel();
      await Future<void>.delayed(Duration.zero);
      expect(fake.disposed, isTrue);
      expect(fake.cancelledRequestId, 'flow-request-1');
      await cancelledResult;
    });

    test('rejects a tool that is absent from the current discovery result',
        () async {
      final fake = _FakeFlowMcpClient();
      final service = FlowMcpToolService(clientFactory: (_) => fake);
      await expectLater(
        service.call(
          providers: _providers(),
          configId: 'mcp-1',
          toolName: 'removed_tool',
          input: 'x',
          argumentsJson: '{}',
          timeout: const Duration(seconds: 1),
          onCancelChanged: (_) {},
        ),
        throwsStateError,
      );
      expect(fake.disposed, isTrue);
    });

    test('times out and disposes the client for a stalled tool call', () async {
      final fake = _FakeFlowMcpClient()..waitForCall = true;
      final service = FlowMcpToolService(clientFactory: (_) => fake);
      await expectLater(
        service.call(
          providers: _providers(),
          configId: 'mcp-1',
          toolName: 'lookup',
          input: 'x',
          argumentsJson: '{}',
          timeout: const Duration(milliseconds: 1),
          onCancelChanged: (_) {},
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(fake.disposed, isTrue);
    });
  });
}

ProviderEntriesState _providers({List<McpProviderGroup>? groups}) {
  final config = ProviderConfigItem(
    id: 'mcp-1',
    providerName: 'Study server',
    groupId: 'study',
    models: [
      ModelConfig(
        name: 'MCP',
        modelId: 'mcp',
        typeConfig: {'transport': 'sse', 'url': 'https://example.invalid/sse'},
      ),
    ],
  );
  return ProviderEntriesState(
    entries: [
      ProviderEntry(type: 'mcp', name: 'MCP', configs: [config])
    ],
    mcpGroups: groups ?? const [McpProviderGroup(id: 'study', name: 'Study')],
  );
}

class _FakeFlowMcpClient implements FlowMcpClient {
  bool disposed = false;
  bool waitForCall = false;
  bool waitForCancel = false;
  Map<String, dynamic>? arguments;
  String? cancelledRequestId;
  final _callResult = Completer<String>();
  final _cancelResult = Completer<void>();

  void finishCall() {
    if (!_callResult.isCompleted) _callResult.complete('result text');
  }

  void finishCancel() {
    if (!_cancelResult.isCompleted) _cancelResult.complete();
  }

  @override
  Future<bool> connect() async => true;

  @override
  Future<List<McpTool>> discoverTools() async => const [
        McpTool(name: 'lookup', inputSchema: {'type': 'object'}),
      ];

  @override
  Future<String> callTool(
    String name,
    Map<String, dynamic> nextArguments, {
    void Function(String requestId)? onRequestStarted,
  }) {
    arguments = nextArguments;
    onRequestStarted?.call('flow-request-1');
    if (!waitForCall) return Future.value('result text');
    return _callResult.future;
  }

  @override
  Future<void> cancelRequest(String requestId) async {
    cancelledRequestId = requestId;
    if (waitForCancel) await _cancelResult.future;
  }

  @override
  void dispose() {
    disposed = true;
    if (waitForCall && !_callResult.isCompleted) {
      _callResult.complete('Error: disposed');
    }
  }
}
