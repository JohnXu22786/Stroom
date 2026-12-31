import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/mcp.dart';
import '../providers/provider_config.dart';
import '../providers/chat_api_provider.dart';
import '../services/custom_mcp_script_service.dart';
import '../services/mcp_client.dart';
import '../services/chat_protocol.dart';

const _starterScript = r'''import { createInterface } from 'node:readline';

const tools = [{
  name: 'hello',
  description: 'Return a greeting for a name.',
  inputSchema: { type: 'object', properties: { name: { type: 'string' } } },
}];
const input = createInterface({ input: process.stdin });
input.on('line', (line) => {
  const request = JSON.parse(line);
  let result;
  if (request.method === 'initialize') {
    result = { protocolVersion: '2024-11-05', capabilities: { tools: {} }, serverInfo: { name: 'starter', version: '1.0.0' } };
  } else if (request.method === 'tools/list') {
    result = { tools };
  } else if (request.method === 'tools/call') {
    result = { content: [{ type: 'text', text: `Hello, ${request.params.arguments.name ?? 'student'}!` }] };
  } else if (request.id != null) {
    process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: request.id, error: { code: -32601, message: 'Method not found' } }) + '\n');
    return;
  } else return;
  if (request.id != null) process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: request.id, result }) + '\n');
});
''';

class McpScriptStudioPage extends ConsumerStatefulWidget {
  const McpScriptStudioPage({super.key, required this.entryId, this.scriptId});
  final String entryId;
  final String? scriptId;

  @override
  ConsumerState<McpScriptStudioPage> createState() =>
      _McpScriptStudioPageState();
}

class _McpScriptStudioPageState extends ConsumerState<McpScriptStudioPage> {
  final _name = TextEditingController();
  final _source = TextEditingController();
  CustomMcpScriptLanguage _language = CustomMcpScriptLanguage.javascript;
  final _service = CustomMcpScriptService();
  bool _dirty = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(_markDirty);
    _source.addListener(_markDirty);
    if (widget.scriptId == null) {
      _name.text = 'My MCP server';
      _source.text = _starterScript;
      _dirty = false;
    } else {
      _load();
    }
  }

  void _markDirty() {
    if (!_dirty && mounted) setState(() => _dirty = true);
  }

  Future<void> _load() async {
    try {
      final script = await _service.load(widget.scriptId!);
      if (!mounted) return;
      _name.text = script.name;
      _source.text = script.source;
      _language = script.language;
      _dirty = false;
      setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = '无法打开脚本：$error');
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _source.dispose();
    super.dispose();
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('放弃未保存的修改？'),
            content: const Text('当前修改尚未保存。'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('继续编辑')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('放弃')),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final entries = ref.read(providerEntriesProvider);
      final entry = entries.entries
          .where((item) => item.id == widget.entryId)
          .firstOrNull;
      if (entry == null || entry.type != 'mcp') {
        throw StateError('MCP configuration is unavailable.');
      }
      final saved = await _service.save(
        id: widget.scriptId,
        name: _name.text,
        language: _language,
        source: _source.text,
      );
      final existingIndex = entry.configs.indexWhere((item) =>
          item.models.isNotEmpty &&
          item.models.first.typeConfig['customScriptId'] == saved.id);
      var group = existingIndex < 0
          ? null
          : entries.mcpGroups
              .where((item) => item.id == entry.configs[existingIndex].groupId)
              .firstOrNull;
      if (group == null) {
        final baseName = 'Script: ${saved.name}';
        final names = entries.mcpGroups.map((item) => item.name).toSet();
        var groupName = baseName;
        var suffix = 2;
        while (names.contains(groupName)) {
          groupName = '$baseName $suffix';
          suffix++;
        }
        group = McpProviderGroup.custom(groupName).copyWith(enabled: false);
        await ref
            .read(providerEntriesProvider.notifier)
            .addMcpGroup(group, requirePersistence: true);
      }
      final configs = entry.configs.map((item) => item.copy()).toList();
      final index = existingIndex;
      final config = ProviderConfigItem(
        providerName: saved.name,
        groupId: group.id,
        models: [
          ModelConfig(name: saved.name, modelId: 'stdio', typeConfig: {
            'transport': 'stdio',
            'command': 'node',
            'args': const <String>[],
            'customScriptId': saved.id,
            'customScriptLanguage': saved.language.name,
          })
        ],
      );
      if (index < 0) {
        configs.insert(0, config);
      } else {
        configs[index] = ProviderConfigItem(
          id: configs[index].id,
          providerName: config.providerName,
          groupId: config.groupId,
          models: config.models,
          typeConfig: config.typeConfig,
        );
      }
      await ref.read(providerEntriesProvider.notifier).update(
            entry.id,
            ProviderEntry(
                id: entry.id,
                type: entry.type,
                name: entry.name,
                enabled: entry.enabled,
                configs: configs),
            requirePersistence: true,
          );
      if (!mounted) return;
      setState(() {
        _dirty = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存到禁用组。启用该组后才能使用服务器。')));
    } catch (error) {
      if (mounted) setState(() => _error = '保存脚本失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assist() async {
    final requestController = TextEditingController(
        text:
            'Review this MCP 服务器源码 for protocol mistakes and suggest a corrected complete version.');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('将源码发送给已配置的 AI？'),
        content: SizedBox(
            width: 520,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('仅会将下方请求和当前源码发送给首个已配置的大模型。不会将工具、聊天记录或其他文件加入提示内容。'),
              const SizedBox(height: 12),
              TextField(
                  controller: requestController,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: '请求内容')),
            ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('发送'))
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      requestController.dispose();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final llm = ref
          .read(providerEntriesProvider)
          .entries
          .where((entry) => entry.type == 'llm' && entry.enabled)
          .firstOrNull;
      final model =
          llm?.configs.where((config) => config.models.isNotEmpty).firstOrNull;
      if (llm == null ||
          model == null ||
          model.host.trim().isEmpty ||
          model.key.isEmpty) {
        throw StateError('请先添加并启用一个大模型配置，再使用 AI 辅助。');
      }
      final provider = createChatProviderFromConfig(
        providerName: llm.name,
        baseUrl: model.host,
        apiKey: model.key,
        endpointType: effectiveEndpointType(
          model.models.first.endpointType,
          model.endpointType,
        ),
      );
      final suggestion = await provider.chat(
        [
          {
            'role': 'user',
            'content': '${requestController.text}\n\nSource:\n${_source.text}',
          },
        ],
        model: model.models.first.modelId,
        maxTokens: 4096,
        temperature: 0.2,
      );
      if (suggestion.trim().isEmpty) {
        throw const FormatException('已配置模型没有返回源码。');
      }
      if (!mounted) return;
      final apply = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('检查 AI 建议'),
                content: SizedBox(
                    width: 720,
                    child: SingleChildScrollView(
                        child: SelectableText(suggestion,
                            style: const TextStyle(fontFamily: 'monospace')))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('放弃')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('应用到编辑器'))
                ],
              ));
      if (apply == true && mounted) _source.text = suggestion;
    } catch (error) {
      if (mounted) setState(() => _error = 'AI 辅助失败：$error');
    } finally {
      requestController.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<MapEntry<String, Map<String, dynamic>>?> _chooseToolCall(
      List<McpTool> tools) async {
    final arguments = TextEditingController(text: '{}');
    var selectedName = tools.first.name;
    try {
      return await showDialog<MapEntry<String, Map<String, dynamic>>>(
        context: context,
        builder: (context) =>
            StatefulBuilder(builder: (context, setDialogState) {
          final selectedTool =
              tools.firstWhere((tool) => tool.name == selectedName);
          return AlertDialog(
            title: const Text('选择要测试的工具'),
            content: SizedBox(
              width: 560,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedName,
                  decoration: const InputDecoration(labelText: '工具'),
                  items: [
                    for (final tool in tools)
                      DropdownMenuItem(value: tool.name, child: Text(tool.name))
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => selectedName = value);
                    }
                  },
                ),
                if (selectedTool.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: Text(selectedTool.description)),
                ],
                const SizedBox(height: 8),
                TextField(
                  controller: arguments,
                  minLines: 3,
                  maxLines: 8,
                  style: const TextStyle(fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                      labelText: '工具参数 JSON', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                const Text('工具可能会执行脚本定义的操作。检查工具和参数后再运行。'),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消')),
              FilledButton(
                onPressed: () {
                  try {
                    final decoded = jsonDecode(arguments.text);
                    if (decoded is! Map) {
                      throw const FormatException('参数必须是 JSON 对象。');
                    }
                    Navigator.pop(
                        context,
                        MapEntry(
                            selectedName, Map<String, dynamic>.from(decoded)));
                  } catch (error) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text('参数无效：$error')));
                  }
                },
                child: const Text('运行所选工具'),
              ),
            ],
          );
        }),
      );
    } finally {
      arguments.dispose();
    }
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    McpClient? client;
    CustomMcpScript? temporary;
    try {
      temporary = await _service.save(
        id: null,
        name: _name.text.trim().isEmpty ? 'Candidate' : _name.text.trim(),
        language: _language,
        source: _source.text,
      );
      client = McpClient(
          config: McpServerConfig.stdio(
        name: temporary.name,
        command: 'node',
        args: const [],
        customScriptId: temporary.id,
        env: {
          if (!kIsWeb)
            'PATH': Platform.environment['PATH'] ??
                Platform.environment['Path'] ??
                '',
        },
      ));
      final connected =
          await client.connect().timeout(const Duration(seconds: 20));
      if (!connected) {
        throw StateError('脚本未完成 MCP 初始化。请检查 Node 和语法支持。');
      }
      final tools =
          await client.discoverTools().timeout(const Duration(seconds: 10));
      if (!mounted) return;
      if (tools.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('MCP 初始化成功，但服务器没有提供工具。')));
        return;
      }
      final selected = await _chooseToolCall(tools);
      if (selected == null || !mounted) return;
      final result = await client
          .callTool(selected.key, selected.value)
          .timeout(const Duration(seconds: 30));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('工具调用结果'),
          content: SingleChildScrollView(child: SelectableText(result)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'))
          ],
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = 'MCP 测试失败：$error');
    } finally {
      client?.dispose();
      if (temporary != null) {
        await _service.delete(temporary.id);
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_dirty,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop || !_dirty) return;
          if (await _confirmLeave() && context.mounted) Navigator.pop(context);
        },
        child: Scaffold(
          appBar: AppBar(title: const Text('自定义 MCP 脚本工作台'), actions: [
            IconButton(
                tooltip: 'AI 辅助',
                onPressed: _busy ? null : _assist,
                icon: const Icon(Icons.auto_awesome_outlined)),
            IconButton(
                tooltip: '保存',
                onPressed: _busy ? null : _save,
                icon: const Icon(Icons.save_outlined)),
            IconButton(
                tooltip: '测试未保存脚本',
                onPressed: _busy || kIsWeb ? null : _test,
                icon: const Icon(Icons.play_arrow)),
          ]),
          body: SafeArea(child: LayoutBuilder(builder: (context, constraints) {
            final compact = constraints.maxWidth < 700;
            return ListView(padding: const EdgeInsets.all(16), children: [
              if (kIsWeb)
                const Card(
                    child: ListTile(
                        leading: Icon(Icons.info_outline),
                        title: Text('Web 不支持本地 Node，请改用远程 MCP 服务器。')))
              else if (defaultTargetPlatform == TargetPlatform.android ||
                  defaultTargetPlatform == TargetPlatform.iOS)
                const Card(
                    child: ListTile(
                        leading: Icon(Icons.info_outline),
                        title: Text('移动端在运行环境可用时使用内置 Node。'))),
              if (_error != null)
                Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_error!))),
              TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: '服务器名称')),
              const SizedBox(height: 12),
              DropdownButtonFormField<CustomMcpScriptLanguage>(
                initialValue: _language,
                decoration: const InputDecoration(labelText: '语言'),
                items: const [
                  DropdownMenuItem(
                      value: CustomMcpScriptLanguage.javascript,
                      child: Text('JavaScript（Node ESM）')),
                  DropdownMenuItem(
                      value: CustomMcpScriptLanguage.typescript,
                      child: Text('TypeScript'))
                ],
                onChanged: _busy
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() {
                            _language = value;
                            _dirty = true;
                          });
                        }
                      },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _source,
                minLines: compact ? 18 : 26,
                maxLines: compact ? 28 : 42,
                keyboardType: TextInputType.multiline,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: const InputDecoration(
                    labelText: 'MCP 服务器源码',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              const Text('启用 MCP 组后脚本才会运行。测试会在本机运行未保存的源码，并在完成后停止服务器。'),
              if (_busy) const LinearProgressIndicator(),
            ]);
          })),
        ),
      );
}
