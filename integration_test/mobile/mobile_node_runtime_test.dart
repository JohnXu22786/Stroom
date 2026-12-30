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
      _stage('import');
      await _verifyImportedPackage(runtime);
      debugPrint(
        'MOBILE_NODE_RUNTIME_METRICS platform=$defaultTargetPlatform '
        'first_start_to_probe_ms=$firstStartMs warm_echo_p95_ms=$warmP95Ms '
        'resident_before_bytes=$residentBefore resident_after_bytes=$residentAfter '
        'resident_delta_bytes=$residentDelta',
      );
    } finally {
      _stage('shutdown');
      await runtime.shutdown();
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}

void _stage(String stage) =>
    debugPrintSynchronously('MOBILE_NODE_STAGE $stage');

Future<void> _verifyImportedPackage(MobileNodeRuntime runtime) async {
  final server = McpImportService.parse(
    '{"mcpServers":{"everything":{"command":"npx","args":["-y","@modelcontextprotocol/server-everything@2025.12.18"]}}}',
  ).single;
  final group = McpProviderGroup.custom('Imported').copyWith(enabled: false);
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
  final adapter = ChatAdapter();
  adapter.initializeBuiltinTools(state(false));
  await adapter.initializeMcpServers(state(false));
  final manager = ChatService.mcpClientManager!;
  expect(manager.clients, isEmpty);
  final spec = mobilePackageSpec(server.command, server.args!)!;
  _stage('install');
  final installed = await manageMobilePackage('install', spec);
  expect(installed.version, '2025.12.18');
  expect(installed.bytes, greaterThan(0));
  try {
    expect(manager.clients, isEmpty);
    _stage('enable');
    await adapter.initializeMcpServers(state(true));
    final client = manager.getClient(server.name)!;
    _stage('discovery');
    final tools = await client.listTools();
    expect(tools.map((tool) => tool.name), contains('echo'));
    manager.routeToolsToClient(server.name, tools.map((tool) => tool.name));
    final published = manager.getPublishedToolName(server.name, 'echo');
    expect(manager.getToolClientName(published), server.name);
    _stage('echo');
    final result = await client
        .callTool(manager.getActualToolName(published), {'message': '学习 🙂'});
    expect(result, contains('学习 🙂'));
  } finally {
    await adapter.initializeMcpServers(state(false));
    await runtime.stop();
    _stage('remove');
    expect((await manageMobilePackage('remove', spec)).version, isNull);
  }
}
