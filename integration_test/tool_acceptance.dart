import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/mcp.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/chat_media_tool_service.dart';
import 'package:stroom/services/chat_task_flow_tool_service.dart';
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/text_storage_tool_service.dart';
import 'package:stroom/services/todo_tool_service.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'tool_acceptance_storage.dart' as storage_fixture;

void _check(bool condition, String message) {
  if (!condition) throw StateError('Tool acceptance failed: $message');
}

/// Exercises the public tool services against isolated, disposable fixtures.
/// Storage uses the platform's real manifest backend (SQLite on native and
/// IndexedDB on web); only flow/media providers are fakes, so this makes no
/// authenticated network requests.
Future<void> verifyTools() async {
  SharedPreferences.setMockInitialValues({});
  debugPrint('Tool acceptance: checking built-in discovery and enablement');
  final adapter = ChatAdapter();
  adapter.initializeBuiltinTools(const ProviderEntriesState());
  final discovered =
      adapter.getAllToolDefinitions().map((tool) => tool.name).toSet();
  for (final name in [
    'todowrite',
    'stroom_space_list',
    'stroom_space_search',
    'stroom_space_read',
    'stroom_space_write',
    ChatMediaToolService.mediaListToolName,
    ChatTaskFlowToolService.listToolName,
    ChatTaskFlowToolService.runToolName,
    ChatTaskFlowToolService.statusToolName,
    ChatTaskFlowToolService.controlToolName,
  ]) {
    _check(discovered.contains(name), '$name was not discovered');
  }
  _check(
    discovered.contains('web_search'),
    'enabled HTTP search was not discovered',
  );
  adapter.initializeBuiltinTools(
    ProviderEntriesState(
      entries: [ProviderEntry(type: 'mcp', name: 'MCP', enabled: false)],
    ),
  );
  final disabled =
      adapter.getAllToolDefinitions().map((tool) => tool.name).toSet();
  _check(
    !disabled.contains('web_search'),
    'disabled MCP search remained enabled',
  );
  _check(
    disabled.contains('stroom_space_write'),
    'local tools were disabled with MCP',
  );

  debugPrint('Tool acceptance: checking MCP and HTTP name collision routing');
  final mcpConfig = ProviderConfigItem(
    id: 'acceptance-config',
    providerName: 'Acceptance MCP',
    models: [
      ModelConfig(
        name: 'Acceptance MCP',
        modelId: 'unused',
        typeConfig: {'transport': 'sse', 'url': 'https://example.invalid/sse'},
      ),
    ],
  );
  final mcpState = ProviderEntriesState(
    entries: [
      ProviderEntry(
        id: 'acceptance-entry',
        type: 'mcp',
        name: 'MCP',
        configs: [mcpConfig],
      ),
    ],
  );
  adapter.initializeBuiltinTools(mcpState);
  await adapter.initializeMcpServers(mcpState);
  final manager = ChatService.mcpClientManager!;
  _check(
    adapter.getAllToolDefinitions().any(
          (tool) => tool.name == 'brave_web_search',
        ),
    'HTTP search definition disappeared after MCP discovery',
  );
  manager.routeToolsToClient('Acceptance MCP', const ['brave_web_search']);
  final publishedCollision = manager.getPublishedToolName(
    'Acceptance MCP',
    'brave_web_search',
  );
  _check(
    publishedCollision != 'brave_web_search',
    'MCP route shadowed HTTP tool',
  );
  _check(
    manager.getActualToolName(publishedCollision) == 'brave_web_search',
    'MCP alias did not resolve to the external tool name',
  );
  _check(
    manager.getToolClientName(publishedCollision) == 'Acceptance MCP',
    'the aliased MCP tool was not routed to its server',
  );
  manager.disposeAll();

  debugPrint('Tool acceptance: exercising real manifest storage');
  final marker = DateTime.now().microsecondsSinceEpoch.toString();
  final folder = 'tool-acceptance-$marker';
  if (!storage_fixture.supportsManifestFixture) {
    debugPrint(
      'Tool acceptance: real SQLite fixture skipped on this platform; '
      'this platform has no native SQLite backend.',
    );
  } else {
    await storage_fixture.beginManifestFixture(marker);
    try {
      final unsafe = await TextStorageToolService.handleTool(
        'stroom_space_write',
        {
          'name': 'Rejected $marker',
          'content': 'unsafe',
          'folder': '../outside',
        },
      );
      _check(unsafe.startsWith('错误:'), 'unsafe folder path was accepted');

      String? recordId;
      final created = jsonDecode(
        await TextStorageToolService.handleTool('stroom_space_write', {
          'name': 'Acceptance $marker',
          'content': 'Disposable searchable tool fixture $marker',
          'format': 'md',
          'folder': folder,
        }),
      ) as Map<String, dynamic>;
      _check(
        created['status'] == 'created',
        'text document was not created: $created',
      );
      recordId = created['id'] as String;

      final listed = jsonDecode(
        await TextStorageToolService.handleTool('stroom_space_list', {
          'folder': folder,
        }),
      ) as Map<String, dynamic>;
      _check(listed['count'] == 1, 'isolated document was not listed');

      final searched = jsonDecode(
        await TextStorageToolService.handleTool('stroom_space_search', {
          'query': 'searchable tool fixture',
          'folder': folder,
        }),
      ) as Map<String, dynamic>;
      _check(searched['count'] == 1, 'document body was not searchable');

      final read = jsonDecode(
        await TextStorageToolService.handleTool('stroom_space_read', {
          'record_id': recordId,
        }),
      ) as Map<String, dynamic>;
      _check(
        read['content'].toString().contains(marker),
        'created content did not round-trip',
      );

      final replaced = jsonDecode(
        await TextStorageToolService.handleTool('stroom_space_write', {
          'record_id': recordId,
          'expected_hash': read['hash'],
          'expected_metadata_hash': read['metadata_hash'],
          'name': 'Acceptance $marker',
          'content': 'Replaced fixture $marker',
        }),
      ) as Map<String, dynamic>;
      _check(
        replaced['status'] == 'updated',
        'explicit replacement failed: $replaced',
      );
      final replacementRead = jsonDecode(
        await TextStorageToolService.handleTool('stroom_space_read', {
          'record_id': recordId,
        }),
      ) as Map<String, dynamic>;
      _check(
        replacementRead['id'] == recordId &&
            replacementRead['content'] == 'Replaced fixture $marker',
        'replacement did not persist for the same record',
      );
    } finally {
      await storage_fixture.endManifestFixture(marker);
    }
  }

  debugPrint('Tool acceptance: checking conversation-scoped todos');
  final persistedTodos = <String, String>{};
  Future<String> writeTodo(String conversation, Map<String, dynamic> args) =>
      TodoToolService.handleConversationTodo(
        args,
        currentTodos: (jsonDecode(persistedTodos[conversation] ?? '[]') as List)
            .map(
              (item) =>
                  TodoItem.fromJson(Map<String, dynamic>.from(item as Map)),
            )
            .toList(),
        saveTodos: (todos) async {
          persistedTodos[conversation] = jsonEncode(
            todos.map((todo) => todo.toJson()).toList(),
          );
          return true;
        },
      );
  await writeTodo('one', {
    'todos': [
      {'content': 'persisted task', 'status': 'in_progress'},
    ],
  });
  await writeTodo('two', {
    'todos': [
      {'content': 'separate task'},
    ],
  });
  final conversationOneTodos = await writeTodo('one', {});
  final conversationTwoTodos = await writeTodo('two', {});
  _check(
    conversationOneTodos.contains('persisted task'),
    'todo read lost saved state',
  );
  _check(
    conversationOneTodos.contains('persisted task') &&
        !conversationOneTodos.contains('separate task') &&
        conversationTwoTodos.contains('separate task') &&
        !conversationTwoTodos.contains('persisted task'),
    'todo state crossed conversations or a conversation did not persist',
  );

  debugPrint('Tool acceptance: checking media and flow provider boundaries');
  final image = Attachment(
    fileName: 'fixture.png',
    mimeType: 'image/png',
    fileType: 'image',
    hash: 'image-hash',
    storagePath: 'fixture-image',
    fileSize: 1,
  );
  final audio = Attachment(
    fileName: 'fixture.wav',
    mimeType: 'audio/wav',
    fileType: 'audio',
    hash: 'audio-hash',
    storagePath: 'fixture-audio',
    fileSize: 1,
  );
  final media = <String>[];
  final ocr = await ChatMediaToolService.handleOcr(
    {},
    attachments: [image, audio],
    recognize: (attachment) async {
      media.add(attachment.fileType);
      return 'fake OCR';
    },
  );
  final asr = await ChatMediaToolService.handleAsr(
    {},
    attachments: [image, audio],
    transcribe: (attachment) async {
      media.add(attachment.fileType);
      return 'fake ASR';
    },
  );
  _check(
    ocr == 'fake OCR' && asr == 'fake ASR' && media.join(',') == 'image,audio',
    'OCR/ASR escaped the current conversation attachment types',
  );
  String? spoken;
  final tts = await ChatMediaToolService.handleTts(
    {'text': '  safe fixture  '},
    synthesize: (text, title) async {
      spoken = text;
      return 'fake TTS';
    },
  );
  _check(
    tts == 'fake TTS' && spoken == 'safe fixture',
    'TTS provider boundary failed',
  );

  final flow = TaskFlowDefinition(
    id: 'acceptance-$marker',
    name: 'Acceptance flow',
  );
  final persistedFlows = <String>[jsonEncode(flow.toMap())];
  Future<List<TaskFlowDefinition>> loadFlows() async => persistedFlows
      .map(
        (encoded) => TaskFlowDefinition.fromMap(
          Map<String, dynamic>.from(jsonDecode(encoded) as Map),
        ),
      )
      .toList();
  final listedFlows = jsonDecode(
    await ChatTaskFlowToolService.handleList({}, loadFlows: loadFlows),
  ) as List<dynamic>;
  _check(
    listedFlows.single['id'] == flow.id,
    'saved flow was not discoverable',
  );
  final launched = <String, String>{};
  final run = await ChatTaskFlowToolService.handleRun(
    {'flow_id': flow.id, 'input_text': 'fixture input'},
    findFlow: (id) async =>
        (await loadFlows()).where((item) => item.id == id).firstOrNull,
    copyAttachment: (_) async => null,
    launch: (flowId, input) async {
      _check(input.text == 'fixture input', 'flow input was changed');
      launched['execution-acceptance'] = flowId;
      return const ['execution-acceptance'];
    },
  );
  _check(run.contains('execution-acceptance'), 'saved flow did not launch');
  final execution = TaskFlowExecution(
    id: 'execution-acceptance',
    flowId: flow.id,
    flowName: flow.name,
  );
  final status = jsonDecode(
    await ChatTaskFlowToolService.handleStatus(
      {'execution_id': execution.id},
      executions: [execution],
    ),
  ) as List<dynamic>;
  _check(
    status.single['status'] == 'running',
    'execution status was not reported',
  );
  String? controlledAction;
  final control = await ChatTaskFlowToolService.handleControl(
    {'execution_id': execution.id, 'action': 'cancel'},
    exists: (id) => id == execution.id,
    control: (action, id) async {
      controlledAction = action;
    },
  );
  _check(
    controlledAction == 'cancel' && control.contains('cancel'),
    'execution control failed',
  );

  debugPrint('Tool acceptance: checking MCP manager survives package cycles');
  for (final name in [
    'Package Everything',
    'Package Reasoning',
    'Package Memory',
  ]) {
    final group = McpProviderGroup.custom(name);
    final config = ProviderConfigItem(
      providerName: name,
      groupId: group.id,
      models: [
        ModelConfig(
          name: name,
          modelId: 'stdio',
          typeConfig: McpServerConfig.stdio(
            name: name,
            command: 'node',
            args: const ['-e', 'process.exit(0)'],
            env: const {},
          ).toMap(),
        ),
      ],
    );
    final entry = ProviderEntry(type: 'mcp', name: 'MCP', configs: [config]);
    ProviderEntriesState packageState(bool enabled) => ProviderEntriesState(
          entries: [entry],
          mcpGroups: [group.copyWith(enabled: enabled)],
        );

    final disabled = packageState(false);
    adapter.initializeBuiltinTools(disabled);
    await adapter.initializeMcpServers(disabled);
    _check(
      identical(ChatService.mcpClientManager, manager) &&
          manager.clients.isEmpty,
      '$name left an MCP client after disable',
    );

    final enabled = packageState(true);
    adapter.initializeBuiltinTools(enabled);
    await adapter.initializeMcpServers(enabled);
    _check(
      identical(ChatService.mcpClientManager, manager) &&
          manager.clients.containsKey(name),
      '$name did not reuse the initialized MCP manager',
    );
  }
  await adapter.initializeMcpServers(const ProviderEntriesState());
  _check(
    identical(ChatService.mcpClientManager, manager) && manager.clients.isEmpty,
    'MCP package loop left clients registered',
  );
  adapter.dispose();
  debugPrint('Tool acceptance: all checks passed');
}
