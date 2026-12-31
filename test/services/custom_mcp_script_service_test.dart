import 'dart:io';
import 'package:path/path.dart' as path;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/models/mcp.dart';
import 'package:stroom/services/mcp_client.dart';
import 'package:stroom/services/mobile_mcp_packages.dart';
import 'package:stroom/services/custom_mcp_script_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('writes and reads a script under a generated app-private package ID',
      () async {
    final root = await Directory.systemTemp.createTemp('mcp-script-test-');
    addTearDown(() => root.delete(recursive: true));
    final scriptRoot =
        Directory(path.join(root.path, 'mcp-packages', '.stroom-scripts'));
    final service =
        CustomMcpScriptService(rootProvider: () async => scriptRoot);

    final saved = await service.save(
      id: null,
      name: 'Example server',
      language: CustomMcpScriptLanguage.javascript,
      source: 'export const server = true;',
    );
    expect(saved.id, matches(RegExp(r'^[a-f0-9-]{36}$')));
    final updated = await service.save(
      id: saved.id,
      name: 'Example server',
      language: CustomMcpScriptLanguage.typescript,
      source: 'export const server: boolean = true;',
    );
    final loaded = await service.load(saved.id);

    expect(loaded.name, 'Example server');
    expect(loaded.language, CustomMcpScriptLanguage.typescript);
    expect(loaded.source, 'export const server: boolean = true;');
    expect(loaded.file.path, startsWith(root.path));
    expect(loaded.file.path, contains('.stroom-scripts'));
    expect(
        await File(path.join(path.dirname(updated.file.path), 'server.mjs'))
            .exists(),
        isFalse);
    expect(mobilePackageSpec('npx', ['-y', '.stroom-scripts']), isNull);
  });

  test('saved JavaScript server initializes and serves a callable MCP tool',
      () async {
    final root = await Directory.systemTemp.createTemp('mcp-script-test-');
    addTearDown(() => root.delete(recursive: true));
    final scriptRoot =
        Directory(path.join(root.path, 'mcp-packages', '.stroom-scripts'));
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => root.path,
    );
    final service =
        CustomMcpScriptService(rootProvider: () async => scriptRoot);
    final script = await service.save(
      id: null,
      name: 'Echo fixture',
      language: CustomMcpScriptLanguage.javascript,
      source: r'''
import { createInterface } from 'node:readline';
const input = createInterface({ input: process.stdin });
input.on('line', (line) => {
  const request = JSON.parse(line);
  let result;
  if (request.method === 'initialize') result = { protocolVersion: '2024-11-05', capabilities: { tools: {} }, serverInfo: { name: 'fixture', version: '1' } };
  else if (request.method === 'tools/list') result = { tools: [{ name: 'echo', description: 'Echo text', inputSchema: { type: 'object', properties: { text: { type: 'string' } } } }] };
  else if (request.method === 'tools/call') result = { content: [{ type: 'text', text: request.params.arguments.text }] };
  else return;
  if (request.id != null) process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: request.id, result }) + '\n');
});
''',
    );
    final customConfig = McpServerConfig.stdio(
      name: script.name,
      command: 'node',
      args: const [],
      customScriptId: script.id,
      env: {'PATH': Platform.environment['PATH'] ?? ''},
    );
    expect(customConfig.toMap()['customScriptId'], script.id);
    expect(customConfig.toMap().toString(), isNot(contains(script.file.path)));
    final client = McpClient(config: customConfig);
    addTearDown(client.dispose);

    expect(await client.connect().timeout(const Duration(seconds: 10)), isTrue);
    expect((await client.discoverTools()).map((tool) => tool.name), ['echo']);
    expect(await client.callTool('echo', {'text': 'works'}), 'works');
  });

  test('rejects a script ID directory symlink without touching its target',
      () async {
    final root = await Directory.systemTemp.createTemp('mcp-script-test-');
    final outside =
        await Directory.systemTemp.createTemp('mcp-script-outside-');
    addTearDown(() => root.delete(recursive: true));
    addTearDown(() => outside.delete(recursive: true));
    const id = '11111111-1111-4111-8111-111111111111';
    await Link(path.join(root.path, id)).create(outside.path);
    final target = File(path.join(outside.path, 'server.mjs'));
    await target.writeAsString('keep me');
    final service = CustomMcpScriptService(rootProvider: () async => root);

    await expectLater(
      service.save(
          id: id,
          name: 'Unsafe',
          language: CustomMcpScriptLanguage.javascript,
          source: 'overwrite'),
      throwsFormatException,
    );
    expect(await target.readAsString(), 'keep me');
  });

  test('refuses to overwrite a valid-ID directory it does not own', () async {
    final root = await Directory.systemTemp.createTemp('mcp-script-test-');
    addTearDown(() => root.delete(recursive: true));
    const id = '44444444-4444-4444-8444-444444444444';
    final directory = Directory(path.join(root.path, id));
    await directory.create(recursive: true);
    final source = File(path.join(directory.path, 'server.mjs'));
    final metadata = File(path.join(directory.path, 'studio.json'));
    await source.writeAsString('unrelated source');
    await metadata.writeAsString('{"owner":"someone-else"}');
    final service = CustomMcpScriptService(rootProvider: () async => root);

    await expectLater(
      service.save(
        id: id,
        name: 'Unsafe',
        language: CustomMcpScriptLanguage.javascript,
        source: 'overwrite',
      ),
      throwsFormatException,
    );
    expect(await source.readAsString(), 'unrelated source');
    expect(await metadata.readAsString(), '{"owner":"someone-else"}');
  });

  test('rejects a server entry symlink without overwriting its target',
      () async {
    final root = await Directory.systemTemp.createTemp('mcp-script-test-');
    final outside =
        await Directory.systemTemp.createTemp('mcp-script-outside-');
    addTearDown(() => root.delete(recursive: true));
    addTearDown(() => outside.delete(recursive: true));
    const id = '22222222-2222-4222-8222-222222222222';
    final directory = Directory(path.join(root.path, id));
    await directory.create(recursive: true);
    final target = File(path.join(outside.path, 'untouched.mjs'));
    await target.writeAsString('keep me');
    await Link(path.join(directory.path, 'server.mjs')).create(target.path);
    final service = CustomMcpScriptService(rootProvider: () async => root);

    await expectLater(
      service.save(
        id: id,
        name: 'Unsafe',
        language: CustomMcpScriptLanguage.javascript,
        source: 'overwrite',
      ),
      throwsFormatException,
    );
    expect(await target.readAsString(), 'keep me');
  });

  test('rejects a symlinked package root', () async {
    final root = await Directory.systemTemp.createTemp('mcp-script-test-');
    final outside =
        await Directory.systemTemp.createTemp('mcp-script-outside-');
    addTearDown(() => root.delete(recursive: true));
    addTearDown(() => outside.delete(recursive: true));
    final packageLink = Link(path.join(root.path, 'mcp-packages'));
    await packageLink.create(outside.path);
    final service = CustomMcpScriptService(
      rootProvider: () async =>
          Directory(path.join(packageLink.path, '.stroom-scripts')),
    );

    await expectLater(
      service.save(
        id: null,
        name: 'Unsafe',
        language: CustomMcpScriptLanguage.javascript,
        source: 'should not be written',
      ),
      throwsFormatException,
    );
    expect(outside.listSync(), isEmpty);
  });

  test('rejects a symlinked metadata file without replacing its target',
      () async {
    final root = await Directory.systemTemp.createTemp('mcp-script-test-');
    final outside =
        await Directory.systemTemp.createTemp('mcp-script-outside-');
    addTearDown(() => root.delete(recursive: true));
    addTearDown(() => outside.delete(recursive: true));
    const id = '33333333-3333-4333-8333-333333333333';
    final directory = Directory(path.join(root.path, id));
    await directory.create(recursive: true);
    final target = File(path.join(outside.path, 'untouched.json'));
    await target.writeAsString('keep me');
    await Link(path.join(directory.path, 'studio.json')).create(target.path);
    final service = CustomMcpScriptService(rootProvider: () async => root);

    await expectLater(
      service.save(
        id: id,
        name: 'Unsafe',
        language: CustomMcpScriptLanguage.javascript,
        source: 'server source',
      ),
      throwsFormatException,
    );
    expect(await target.readAsString(), 'keep me');
  });

  test('rejects IDs that could escape the app-private script root', () async {
    final root = await Directory.systemTemp.createTemp('mcp-script-test-');
    addTearDown(() => root.delete(recursive: true));
    final service = CustomMcpScriptService(rootProvider: () async => root);

    await expectLater(service.load('../outside'), throwsFormatException);
  });
}
