import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:stroom/models/mcp.dart';
import 'package:stroom/services/mcp_client.dart';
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
      reason: 'This integration test requires the opt-in mobile runtime build.',
    );
    expect(identical(runtime, MobileNodeRuntime.shared), isTrue);
    final started = DateTime.now();
    try {
      await runtime.start();
      final health = await runtime.health();
      expect(health['version'], 'v26.15.1');
      final unicode = 'Stroom 学习 🙂';
      expect((await runtime.echo(unicode))['value'], unicode);
      final firstStartMs = DateTime.now().difference(started).inMilliseconds;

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
      final tools = await mcp.listTools();
      expect(tools.map((tool) => tool.name), ['echo']);
      expect(await mcp.callTool('echo', {'value': unicode}), unicode);
      expect(
          await mcp.callTool('echo', {'value': 'CRASH'}), startsWith('Error:'));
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
      await runtime.stop();
      await runtime.start();
      expect((await runtime.health())['version'], 'v26.15.1');
      debugPrint(
        'MOBILE_NODE_RUNTIME_METRICS platform=$defaultTargetPlatform '
        'first_start_to_probe_ms=$firstStartMs',
      );
    } finally {
      await runtime.shutdown();
    }
  });
}
