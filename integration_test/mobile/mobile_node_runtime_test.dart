import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:stroom/models/mcp.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_adapter.dart';
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/mcp_client.dart';
import 'package:stroom/services/mcp_import_service.dart';
import 'package:stroom/services/mobile_mcp_packages.dart';
import 'package:stroom/services/mobile_node_runtime.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('starts, probes, stops, and restarts embedded Node Mobile', (
    tester,
  ) async {
    final runtime = MobileNodeRuntime();
    expect(
      runtime.isSupported,
      isTrue,
      reason: 'This integration test requires the mobile runtime build.',
    );
    expect(identical(runtime, MobileNodeRuntime.shared), isTrue);
    expect(runtime.isRunning, isFalse,
        reason: 'Creating the runtime must not launch Node before demand.');
    expect(await manageMobilePackage('status', 'missing'),
        (version: null, bytes: 0));
    expect(runtime.isRunning, isFalse,
        reason: 'Checking installed packages must not launch Node.');
    final residentBefore = await runtime.residentMemoryBytes();
    expect(residentBefore, greaterThan(0));
    final started = DateTime.now();
    try {
      _stage('startup');
      await runtime.start();
      final health = await runtime.health();
      expect(health['version'], 'v26.15.1');
      final unicode = 'Stroom 学习 🙂';
      expect((await runtime.echo(unicode))['value'], unicode);
      final firstStartMs = DateTime.now().difference(started).inMilliseconds;
      final warmLatencies = <int>[];
      for (var iteration = 0; iteration < 10; iteration++) {
        final warmStarted = DateTime.now();
        expect((await runtime.echo(unicode))['value'], unicode);
        warmLatencies
            .add(DateTime.now().difference(warmStarted).inMilliseconds);
      }
      warmLatencies.sort();
      final warmP95Ms = warmLatencies[(warmLatencies.length * 0.95).ceil() - 1];
      final residentAfter = await runtime.residentMemoryBytes();
      final residentDelta = residentAfter - residentBefore;
      expect(firstStartMs, lessThan(90000),
          reason: 'Cold runtime startup must stay within the CI probe budget.');
      expect(warmP95Ms, lessThan(2000),
          reason:
              'Warm local echo calls must stay within the CI probe budget.');
      expect(residentAfter, greaterThan(0));
      expect(residentDelta, lessThan(1024 * 1024 * 1024),
          reason:
              'Node startup must stay within the 1 GiB resident-memory budget.');

      final packageRoot = await runtime.packageRoot;
      final fixture = File('${packageRoot.path}/mobile-mcp-fixture.cjs');
      await fixture.writeAsString('''
'use strict';
let inputBuffer = '';
process.stdin.on('data', chunk => {
  inputBuffer += chunk.toString('utf8');
  let newline;
  while ((newline = inputBuffer.indexOf('\\n')) >= 0) {
  const request = JSON.parse(inputBuffer.slice(0, newline));
  inputBuffer = inputBuffer.slice(newline + 1);
  if (request.id == null) continue;
  if (request.method === 'initialize') {
    process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: request.id, result: { protocolVersion: '2024-11-05', capabilities: {}, serverInfo: { name: 'fixture', version: '1' } } }) + '\\n');
  } else if (request.method === 'tools/list') {
    process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: request.id, result: { tools: [{ name: 'echo', description: 'Echo text', inputSchema: { type: 'object', properties: { value: { type: 'string' } }, required: ['value'] } }] } }) + '\\n');
  } else if (request.method === 'tools/call') {
    if (request.params.arguments.value === 'CRASH') process.exit(23);
    process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: request.id, result: { content: [{ type: 'text', text: request.params.arguments.value }] } }) + '\\n');
  }
  }
});
''');
      final mcp = McpClient(
        config: McpServerConfig.stdio(
          name: 'Node mobile fixture',
          command: 'node',
          args: [fixture.path],
          env: const {},
        ),
      );
      _stage('fixture-discovery');
      final tools = await mcp.listTools();
      expect(tools.map((tool) => tool.name), ['echo']);
      expect(await mcp.callTool('echo', {'value': unicode}), unicode);
      expect(
          await mcp.callTool('echo', {'value': 'CRASH'}), contains('code 23'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(await mcp.listTools(), hasLength(1));
      mcp.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final restarted = McpClient(
        config: McpServerConfig.stdio(
          name: 'Node mobile fixture',
          command: 'node',
          args: [fixture.path],
          env: const {},
        ),
      );
      expect(await restarted.listTools(), hasLength(1));
      expect(await restarted.callTool('echo', {'value': unicode}), unicode);
      restarted.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      _stage('restart');
      await runtime.stop();
      await runtime.start();
      expect((await runtime.health())['version'], 'v26.15.1');
      final scriptMetrics = await _verifyGeneratedScriptLifecycles(runtime);
      _stage('import');
      await _verifyImportedPackage(runtime);
      debugPrint(
        'MOBILE_NODE_RUNTIME_METRICS platform=$defaultTargetPlatform '
        'first_start_to_probe_ms=$firstStartMs warm_echo_p95_ms=$warmP95Ms '
        'resident_before_bytes=$residentBefore resident_after_bytes=$residentAfter '
        'resident_delta_bytes=$residentDelta '
        'script_cycles=${scriptMetrics.cycles} '
        'script_start_p95_ms=${scriptMetrics.startP95Ms} '
        'script_call_p95_ms=${scriptMetrics.callP95Ms} '
        'script_resident_after_bytes=${scriptMetrics.residentAfterBytes} '
        'script_resident_delta_bytes=${scriptMetrics.residentDeltaBytes}',
      );
    } finally {
      _stage('shutdown');
      await runtime.shutdown();
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}

Future<
    ({
      int cycles,
      int startP95Ms,
      int callP95Ms,
      int residentAfterBytes,
      int residentDeltaBytes
    })> _verifyGeneratedScriptLifecycles(
  MobileNodeRuntime runtime,
) async {
  final packageRoot = await runtime.packageRoot;
  final residentBefore = await runtime.residentMemoryBytes();
  final scriptRoot = Directory('${packageRoot.path}/.stroom-scripts');
  await scriptRoot.create(recursive: true);
  final scriptDirectory = await scriptRoot.createTemp('runtime-checks-');
  final startLatencies = <int>[];
  final callLatencies = <int>[];
  const scripts = {
    'runtime-check.mjs': '''
const serverInfo = { name: 'generated-script-check', version: '1' };
let input = '';
process.stdin.on('data', chunk => {
  input += chunk.toString('utf8');
  let newline;
  while ((newline = input.indexOf('\\n')) >= 0) {
    const request = JSON.parse(input.slice(0, newline));
    input = input.slice(newline + 1);
    if (request.id == null) continue;
    let result;
    if (request.method === 'initialize') result = { protocolVersion: '2024-11-05', capabilities: {}, serverInfo };
    else if (request.method === 'tools/list') result = { tools: [{ name: 'echo', description: 'Echo text', inputSchema: { type: 'object', properties: { value: { type: 'string' } }, required: ['value'] } }] };
    else if (request.method === 'tools/call') result = { content: [{ type: 'text', text: request.params.arguments.value }] };
    else continue;
    process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: request.id, result }) + '\\n');
  }
});
''',
    'runtime-check.ts': '''
type Request = { id?: string | number; method: string; params?: { arguments?: { value?: string } } };
const serverInfo: { name: string; version: string } = { name: 'generated-script-check', version: '1' };
let input = '';
process.stdin.on('data', (chunk: Buffer) => {
  input += chunk.toString('utf8');
  let newline: number;
  while ((newline = input.indexOf('\\n')) >= 0) {
    const request: Request = JSON.parse(input.slice(0, newline));
    input = input.slice(newline + 1);
    if (request.id == null) continue;
    let result: unknown;
    if (request.method === 'initialize') result = { protocolVersion: '2024-11-05', capabilities: {}, serverInfo };
    else if (request.method === 'tools/list') result = { tools: [{ name: 'echo', description: 'Echo text', inputSchema: { type: 'object', properties: { value: { type: 'string' } }, required: ['value'] } }] };
    else if (request.method === 'tools/call') result = { content: [{ type: 'text', text: request.params?.arguments?.value }] };
    else continue;
    process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: request.id, result }) + '\\n');
  }
});
''',
  };
  try {
    for (final entry in scripts.entries) {
      final script = File('${scriptDirectory.path}/${entry.key}');
      await script.writeAsString(entry.value);
      for (var cycle = 0; cycle < 5; cycle++) {
        final started = DateTime.now();
        final client = McpClient(
          config: McpServerConfig.stdio(
            name: 'Generated ${entry.key} cycle $cycle',
            command: 'node',
            args: [script.path],
            env: const {},
          ),
        );
        try {
          final tools = await client.listTools();
          expect(tools.map((tool) => tool.name), ['echo']);
          startLatencies.add(DateTime.now().difference(started).inMilliseconds);
          final callStarted = DateTime.now();
          final value = '${entry.key} cycle $cycle 学习 🙂';
          expect(await client.callTool('echo', {'value': value}), value);
          callLatencies
              .add(DateTime.now().difference(callStarted).inMilliseconds);
        } finally {
          client.dispose();
          await runtime.stop();
        }
        expect(runtime.isRunning, isFalse);
        if (entry.key != scripts.keys.last || cycle != 4) {
          await runtime.start();
        }
      }
    }
  } finally {
    if (await scriptDirectory.exists()) {
      await scriptDirectory.delete(recursive: true);
    }
  }
  startLatencies.sort();
  callLatencies.sort();
  final residentAfter = await runtime.residentMemoryBytes();
  final residentDelta = residentAfter - residentBefore;
  expect(startLatencies, hasLength(10));
  expect(callLatencies, hasLength(10));
  expect(residentAfter, greaterThan(0));
  return (
    cycles: 10,
    startP95Ms: startLatencies[(startLatencies.length * 0.95).ceil() - 1],
    callP95Ms: callLatencies[(callLatencies.length * 0.95).ceil() - 1],
    residentAfterBytes: residentAfter,
    residentDeltaBytes: residentDelta,
  );
}

void _stage(String stage) =>
    debugPrintSynchronously('MOBILE_NODE_STAGE $stage');

Future<void> _verifyImportedPackage(MobileNodeRuntime runtime) async {
  final adapter = ChatAdapter();
  adapter.initializeBuiltinTools(const ProviderEntriesState());
  final manager = ChatService.mcpClientManager!;
  const packages = [
    (
      name: 'MCP Everything',
      spec: '@modelcontextprotocol/server-everything@2025.12.18',
      tools: ['echo'],
      env: <String, String>{},
      tool: 'echo',
      arguments: <String, dynamic>{'message': '学习 🙂'},
      expected: '学习 🙂',
    ),
    (
      name: 'MCP Sequential Thinking',
      spec: '@modelcontextprotocol/server-sequential-thinking@2025.12.18',
      tools: ['sequentialthinking'],
      env: <String, String>{'DISABLE_THOUGHT_LOGGING': 'true'},
      tool: 'sequentialthinking',
      arguments: <String, dynamic>{
        'thought': 'Check the pinned MCP server response.',
        'nextThoughtNeeded': false,
        'thoughtNumber': 1,
        'totalThoughts': 1,
      },
      expected: 'thoughtHistoryLength',
    ),
    (
      name: 'MCP Memory',
      spec: '@modelcontextprotocol/server-memory@2025.9.25',
      tools: ['create_entities', 'search_nodes'],
      env: <String, String>{},
      tool: 'create_entities',
      arguments: <String, dynamic>{
        'entities': [
          {
            'name': 'StroomCompatibilityFixture',
            'entityType': 'test fixture',
            'observations': ['searchable compatibility marker'],
          }
        ],
      },
      expected: 'StroomCompatibilityFixture',
    ),
  ];

  for (final package in packages) {
    final parsed = McpImportService.parse(
      '{"mcpServers":{"${package.name}":{"command":"npx","args":["-y","${package.spec}"]}}}',
    ).single;
    final memoryFile =
        File('${(await runtime.packageRoot).path}/mcp-compat-memory.jsonl');
    final server = McpServerConfig.stdio(
      name: parsed.name,
      command: parsed.command!,
      args: parsed.args,
      env: package.name == 'MCP Memory'
          ? {'MEMORY_FILE_PATH': memoryFile.path}
          : package.env,
    );
    final group =
        McpProviderGroup.custom(package.name).copyWith(enabled: false);
    final entry = ProviderEntry(
      type: 'mcp',
      name: 'MCP',
      enabled: true,
      configs: [
        ProviderConfigItem(
          providerName: server.name,
          groupId: group.id,
          models: [
            ModelConfig(
                name: server.name, modelId: 'stdio', typeConfig: server.toMap())
          ],
        ),
      ],
    );
    ProviderEntriesState state(bool enabled) => ProviderEntriesState(
          entries: [entry],
          mcpGroups: [group.copyWith(enabled: enabled)],
        );

    adapter.initializeBuiltinTools(state(false));
    await adapter.initializeMcpServers(state(false));
    expect(manager.clients, isEmpty);
    final spec = mobilePackageSpec(server.command, server.args!)!;
    try {
      _stage('install-${package.name}');
      final installed = await manageMobilePackage('install', spec);
      expect(installed.version, spec.split('@').last);
      expect(installed.bytes, greaterThan(0));
      expect(manager.clients, isEmpty);
      _stage('enable-${package.name}');
      await adapter.initializeMcpServers(state(true));
      final client = manager.getClient(server.name)!;
      _stage('discovery-${package.name}');
      final tools = await client.listTools();
      expect(
        tools.map((tool) => tool.name).toSet(),
        containsAll(package.tools),
      );
      manager.routeToolsToClient(server.name, tools.map((tool) => tool.name));
      final published = manager.getPublishedToolName(server.name, package.tool);
      expect(manager.getToolClientName(published), server.name);
      _stage('call-${package.name}');
      final result = await client.callTool(
        manager.getActualToolName(published),
        package.arguments,
      );
      expect(result, isNot(startsWith('Error: ')));
      expect(result, contains(package.expected));

      if (package.tool == 'sequentialthinking') {
        final thought = jsonDecode(result) as Map<String, dynamic>;
        expect(thought['thoughtHistoryLength'], 1);
        expect(thought['nextThoughtNeeded'], isFalse);
      } else if (package.tool == 'create_entities') {
        final searched = await client.callTool('search_nodes', {
          'query': 'searchable compatibility marker',
        });
        final graph = jsonDecode(searched) as Map<String, dynamic>;
        expect(graph['entities'].single['name'], 'StroomCompatibilityFixture');
      }
    } finally {
      await adapter.initializeMcpServers(state(false));
      await runtime.stop();
      _stage('remove-${package.name}');
      expect((await manageMobilePackage('remove', spec)).version, isNull);
      if (await memoryFile.exists()) await memoryFile.delete();
    }
  }
}
