import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/mcp.dart';
import '../providers/provider_config.dart';
import '../services/mcp_import_service.dart';
import '../services/mobile_mcp_packages.dart';
import 'mcp_server_config_shared.dart';
import 'mobile_mcp_package_panel.dart';

Future<bool?> showMcpServerConfigDialog({
  required BuildContext context,
  required String entryId,
  required int configIndex,
  String? groupId,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _McpServerConfigDialog(
      entryId: entryId,
      configIndex: configIndex,
      groupId: groupId,
    ),
  );
}

/// MCP 服务器配置对话框，用于添加或编辑服务器连接信息。
class _McpServerConfigDialog extends ConsumerStatefulWidget {
  final String entryId;
  final int configIndex; // -1 for new config
  final String? groupId;

  const _McpServerConfigDialog({
    super.key,
    required this.entryId,
    required this.configIndex,
    this.groupId,
  });

  @override
  ConsumerState<_McpServerConfigDialog> createState() =>
      _McpServerConfigDialogState();
}

class _McpServerConfigDialogState
    extends ConsumerState<_McpServerConfigDialog> {
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _commandController = TextEditingController();
  final _argsController = TextEditingController();
  final _urlController = TextEditingController();
  final _apiKeyController = TextEditingController();

  McpTransportType _transportType = McpTransportType.sse;
  bool _isSaving = false;
  bool _isEditMode = false;
  bool _hasUnsavedChanges = false;
  bool _obscureApiKey = true;

  String _originalName = '';
  String _originalDescription = '';
  McpTransportType _originalTransport = McpTransportType.sse;
  String _originalCommand = '';
  String _originalArgs = '';
  List<String> _savedArgs = const [];
  String _originalUrl = '';
  String _originalApiKey = '';
  bool _isVendor = false;

  bool get _isExistingConfig => widget.configIndex >= 0;

  ProviderEntry? get _entry {
    final state = ref.read(providerEntriesProvider);
    try {
      return state.entries.firstWhere((e) => e.id == widget.entryId);
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    if (_isExistingConfig) {
      _loadExistingConfig();
      _isEditMode = false;
    } else {
      _isEditMode = true;
    }
  }

  void _loadExistingConfig() {
    final entry = _entry;
    if (entry == null) return;
    if (widget.configIndex < 0 || widget.configIndex >= entry.configs.length) {
      return;
    }
    final config = entry.configs[widget.configIndex];
    final mcpConfig =
        config.models.isNotEmpty ? config.models[0].typeConfig : null;
    final serverConfig = McpServerConfig.fromProviderConfig(
      providerName: config.providerName,
      typeConfig: mcpConfig,
    );

    if (serverConfig != null) {
      _nameController.text = serverConfig.name;
      _transportType = serverConfig.transportType;
      _commandController.text = serverConfig.command ?? '';
      _savedArgs = serverConfig.args ?? const [];
      _argsController.text = _savedArgs.join(', ');
      _urlController.text = serverConfig.url ?? '';
      _isVendor = serverConfig.isVendor;

      // Load description from typeConfig
      final desc = mcpConfig?['description'] as String? ?? '';
      _descriptionController.text = desc;

      // Extract API key from apiKey field, env, or headers
      // （'Bearer ' 占位符视为未设置，不自动填入假 Key）
      _apiKeyController.text = _extractApiKeyFromEnvOrHeaders(serverConfig);

      _originalName = serverConfig.name;
      _originalDescription = _descriptionController.text;
      _originalTransport = serverConfig.transportType;
      _originalCommand = _commandController.text;
      _originalArgs = _argsController.text;
      _originalUrl = _urlController.text;
      _originalApiKey = _apiKeyController.text;
    } else {
      // Legacy: use providerName and host
      _nameController.text = config.providerName;
      _urlController.text = config.host;
      _originalName = config.providerName;
      _originalUrl = config.host;
    }
  }

  /// Extract API key from apiKey field, env, or headers.
  /// This handles legacy configs and provides a better editing experience.
  /// Placeholders ('Bearer ' 前缀等) are treated as unset so the field is
  /// never auto-filled with a fake key.
  String _extractApiKeyFromEnvOrHeaders(McpServerConfig config) {
    final explicitApiKey = McpServerConfig.extractApiKeyFromTypeConfig({
      if (config.apiKey != null) 'apiKey': config.apiKey,
    });
    if (explicitApiKey.isNotEmpty) return explicitApiKey;

    for (final entry in config.headers.entries) {
      if (!_isApiKeySourceFieldName(entry.key)) continue;
      final apiKey = _extractApiKeyFromFieldValue(entry.value);
      if (apiKey.isNotEmpty) return apiKey;
    }

    for (final entry in config.env.entries) {
      if (!_isApiKeySourceFieldName(entry.key)) continue;
      final apiKey = _extractApiKeyFromFieldValue(entry.value);
      if (apiKey.isNotEmpty) return apiKey;
    }
    return '';
  }

  String _extractApiKeyFromFieldValue(String value) {
    final trimmedValue = value.trim();
    if (trimmedValue.isEmpty || trimmedValue.toLowerCase() == 'bearer') {
      return '';
    }
    final bearerMatch =
        RegExp(r'^bearer\s+', caseSensitive: false).firstMatch(trimmedValue);
    if (bearerMatch == null) return trimmedValue;

    final key = trimmedValue.substring(bearerMatch.end).trim();
    return key.toLowerCase() == 'bearer' ? '' : key;
  }

  bool _isApiKeySourceFieldName(String name) {
    final separatedName = name.replaceAllMapped(
      RegExp(r'([a-z0-9])([A-Z])'),
      (match) => '${match[1]} ${match[2]}',
    );
    final nameParts = separatedName
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((part) => part.isNotEmpty);
    final hasToken = nameParts.contains('token');
    const unrelatedTokenNameParts = {
      'refresh',
      'session',
      'csrf',
      'xsrf',
      'id',
    };
    // Custom MCPs often use provider-specific names such as OPENAI_TOKEN.
    final isApiToken =
        hasToken && !nameParts.any(unrelatedTokenNameParts.contains);

    return nameParts.contains('authorization') ||
        nameParts.contains('apikey') ||
        (nameParts.contains('api') &&
            (nameParts.contains('key') || nameParts.contains('secret'))) ||
        isApiToken;
  }

  String _apiKeyValueForSource(
      String fieldName, String originalValue, String newApiKey) {
    final trimmedValue = originalValue.trim();
    final bearerMatch =
        RegExp(r'^bearer\s+', caseSensitive: false).firstMatch(trimmedValue);
    if (bearerMatch != null) {
      return '${trimmedValue.substring(0, bearerMatch.end)}$newApiKey';
    }

    if (fieldName.toLowerCase() == 'authorization') {
      return 'Bearer $newApiKey';
    }
    return newApiKey;
  }

  bool _isApiKeyPlaceholder(String fieldName, String value) {
    final trimmedValue = value.trim();
    return trimmedValue.isEmpty ||
        trimmedValue.toLowerCase() == 'bearer' ||
        trimmedValue.toLowerCase() == fieldName.trim().toLowerCase();
  }

  void _syncExistingApiKey(Map<String, String> values, String? newApiKey) {
    if (_originalApiKey.isEmpty || newApiKey == _originalApiKey) return;

    for (final entry in values.entries.toList()) {
      if (!_isApiKeySourceFieldName(entry.key)) continue;

      if (newApiKey == null) {
        values.remove(entry.key);
      } else {
        values[entry.key] =
            _apiKeyValueForSource(entry.key, entry.value, newApiKey);
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _commandController.dispose();
    _argsController.dispose();
    _urlController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  void _checkUnsavedChanges() {
    // Vendor configs: only track API key changes
    if (_isVendor) {
      final changed = _apiKeyController.text != _originalApiKey;
      setState(() => _hasUnsavedChanges = changed);
      return;
    }

    final changed = _nameController.text != _originalName ||
        _descriptionController.text != _originalDescription ||
        _transportType != _originalTransport ||
        _commandController.text != _originalCommand ||
        _argsController.text != _originalArgs ||
        _urlController.text != _originalUrl ||
        _apiKeyController.text != _originalApiKey;
    setState(() => _hasUnsavedChanges = changed);
  }

  void _enterEditMode() {
    setState(() {
      _isEditMode = true;
      _hasUnsavedChanges = false;
      _obscureApiKey = true;
    });
  }

  void _discardChanges() {
    _nameController.text = _originalName;
    _descriptionController.text = _originalDescription;
    _transportType = _originalTransport;
    _commandController.text = _originalCommand;
    _argsController.text = _originalArgs;
    _urlController.text = _originalUrl;
    _apiKeyController.text = _originalApiKey;
    setState(() {
      _isEditMode = false;
      _hasUnsavedChanges = false;
      _obscureApiKey = true;
    });
    if (!_isExistingConfig) {
      Navigator.pop(context);
    }
  }

  void _exitEditMode() {
    _originalName = _nameController.text;
    _originalDescription = _descriptionController.text;
    _originalTransport = _transportType;
    _originalCommand = _commandController.text;
    _originalArgs = _argsController.text;
    _originalUrl = _urlController.text;
    _originalApiKey = _apiKeyController.text;
    setState(() {
      _isEditMode = false;
      _hasUnsavedChanges = false;
      _obscureApiKey = true;
    });
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请输入 MCP 服务器名称')));
      return;
    }

    // Validate transport-specific fields
    if (_transportType == McpTransportType.stdio &&
        _commandController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('stdio 模式需要指定命令')));
      return;
    }
    if (_transportType == McpTransportType.sse &&
        _urlController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('SSE 模式需要指定 URL')));
      return;
    }

    final entry = _entry;
    if (entry == null) return;

    setState(() => _isSaving = true);

    // Build MCP server config
    final argsStr = _argsController.text.trim();
    final args = argsStr.isNotEmpty
        ? argsStr
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList()
        : <String>[];

    final apiKey = _apiKeyController.text.trim();
    final effectiveApiKey = apiKey.isNotEmpty ? apiKey : null;

    McpServerConfig serverConfig;
    if (_transportType == McpTransportType.stdio) {
      // For stdio: merge apiKey into env vars
      // Load existing env from the original config if editing
      var effectiveEnv = <String, String>{
        'PATH': '/usr/local/bin:/usr/bin:/bin',
      };
      if (_isExistingConfig) {
        final entry = _entry;
        if (entry != null && widget.configIndex < entry.configs.length) {
          final existingConfig = entry.configs[widget.configIndex];
          if (existingConfig.models.isNotEmpty) {
            final tc = existingConfig.models[0].typeConfig;
            final envRaw = tc['env'];
            if (envRaw is Map) {
              effectiveEnv = envRaw.map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              );
            }
          }
        }
      }
      _syncExistingApiKey(effectiveEnv, effectiveApiKey);
      // Merge apiKey: replace empty placeholder values in env
      if (effectiveApiKey != null) {
        for (final entry in effectiveEnv.entries.toList()) {
          if (_isApiKeySourceFieldName(entry.key) &&
              _isApiKeyPlaceholder(entry.key, entry.value)) {
            effectiveEnv[entry.key] = effectiveApiKey;
          }
        }
      }
      serverConfig = McpServerConfig.stdio(
        name: name,
        command: _commandController.text.trim(),
        args: args,
        env: effectiveEnv,
        apiKey: effectiveApiKey,
        isVendor: _isVendor,
      );
    } else {
      // For sse: merge apiKey into headers
      var effectiveHeaders = <String, String>{};
      var effectiveEnv = <String, String>{};
      // Load existing headers/env from original config if editing
      if (_isExistingConfig) {
        final entry = _entry;
        if (entry != null && widget.configIndex < entry.configs.length) {
          final existingConfig = entry.configs[widget.configIndex];
          if (existingConfig.models.isNotEmpty) {
            final tc = existingConfig.models[0].typeConfig;
            final headersRaw = tc['headers'];
            if (headersRaw is Map) {
              effectiveHeaders = headersRaw.map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              );
            }
            final envRaw = tc['env'];
            if (envRaw is Map) {
              effectiveEnv = envRaw.map(
                (k, v) => MapEntry(k.toString(), v.toString()),
              );
            }
          }
        }
      }
      _syncExistingApiKey(effectiveHeaders, effectiveApiKey);
      _syncExistingApiKey(effectiveEnv, effectiveApiKey);
      // Merge apiKey into headers: replace placeholder values
      if (effectiveApiKey != null) {
        for (final entry in effectiveHeaders.entries.toList()) {
          if (_isApiKeySourceFieldName(entry.key) &&
              _isApiKeyPlaceholder(entry.key, entry.value)) {
            effectiveHeaders[entry.key] =
                _apiKeyValueForSource(entry.key, entry.value, effectiveApiKey);
          }
        }
      }
      serverConfig = McpServerConfig.sse(
        name: name,
        url: _urlController.text.trim(),
        env: effectiveEnv,
        headers: effectiveHeaders,
        apiKey: effectiveApiKey,
        isVendor: _isVendor,
      );
    }

    // Add description to typeConfig
    final typeConfigMap = serverConfig.toMap();
    final description = _descriptionController.text.trim();
    if (description.isNotEmpty) {
      typeConfigMap['description'] = description;
    }
    final savedApiKey = _extractApiKeyFromEnvOrHeaders(serverConfig);

    // Store in ProviderConfigItem with typeConfig in models[0]
    final modelConfig = ModelConfig(
      name: name,
      modelId: _transportType.value,
      typeConfig: typeConfigMap,
    );

    var configs = entry.configs.map((c) => c.copy()).toList();
    final existingConfig = _isExistingConfig &&
            widget.configIndex >= 0 &&
            widget.configIndex < configs.length
        ? configs[widget.configIndex]
        : null;
    final newConfig = ProviderConfigItem(
      id: existingConfig?.id,
      providerName: name,
      groupId: existingConfig == null ? widget.groupId : existingConfig.groupId,
      host: _transportType == McpTransportType.sse
          ? _urlController.text.trim()
          : '',
      key: '',
      models: [modelConfig],
    );

    if (existingConfig != null) {
      final existingTypeConfig = existingConfig.models.isNotEmpty
          ? existingConfig.models[0].typeConfig
          : existingConfig.typeConfig;
      final connectivityTest = existingTypeConfig['connectivityTest'];
      if (connectivityTest is Map) {
        newConfig.models[0].typeConfig['connectivityTest'] =
            Map<String, dynamic>.from(connectivityTest);
      }
      final previousReview = existingTypeConfig['importReview'];
      if (previousReview is Map) {
        newConfig.models[0].typeConfig['importReview'] =
            McpImportService.invalidateReviewRecord(
          Map<String, dynamic>.from(previousReview),
        );
      }
      configs[widget.configIndex] = newConfig;
    } else {
      configs.insert(0, newConfig);
    }

    final updated = ProviderEntry(
      id: entry.id,
      type: entry.type,
      name: entry.name,
      configs: configs,
      // 保留 MCP 总开关状态：编辑服务器配置不应悄悄重置总开关。
      enabled: entry.enabled,
    );

    await ref.read(providerEntriesProvider.notifier).update(entry.id, updated);
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (_isExistingConfig) {
      _nameController.text = name;
      _descriptionController.text = description;
      _commandController.text = _transportType == McpTransportType.stdio
          ? _commandController.text.trim()
          : '';
      _savedArgs = args;
      _argsController.text =
          _transportType == McpTransportType.stdio ? args.join(', ') : '';
      _urlController.text = _transportType == McpTransportType.sse
          ? _urlController.text.trim()
          : '';
      _apiKeyController.text = savedApiKey;
      _exitEditMode();
    } else {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final title = _isExistingConfig
        ? (_nameController.text.isNotEmpty ? _nameController.text : '编辑MCP服务器')
        : '新建MCP服务器';

    return PopScope(
      canPop: !_isEditMode || !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldDiscard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('未保存的更改'),
            content: const Text('有未保存的更改，确定要放弃吗？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('放弃'),
              ),
            ],
          ),
        );
        if (shouldDiscard == true) {
          if (!context.mounted) return;
          setState(() {
            _isEditMode = false;
            _hasUnsavedChanges = false;
          });
          Navigator.pop(context);
        }
      },
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: SizedBox(
          width: 560,
          height: MediaQuery.sizeOf(context).height * 0.85,
          child: Scaffold(
            appBar: AppBar(title: Text(title), actions: _buildAppBarActions()),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Transport type
                const SectionHeader(title: '传输方式'),
                const SizedBox(height: 8),
                if (_isEditMode && !_isVendor)
                  _buildTransportSelector()
                else
                  _buildReadOnlyTransport(),

                const SizedBox(height: 16),

                // Server name
                const SectionHeader(title: '服务器名称'),
                const SizedBox(height: 8),
                if (_isEditMode && !_isVendor)
                  TextField(
                    controller: _nameController,
                    enabled: !_isSaving,
                    decoration: const InputDecoration(
                      hintText: '输入 MCP 服务器名称',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.label, color: Colors.teal),
                    ),
                    onChanged: (_) => _checkUnsavedChanges(),
                  )
                else
                  ReadOnlyField(
                    icon: Icons.label,
                    iconColor: Colors.teal,
                    label: '名称',
                    value: _nameController.text,
                  ),

                const SizedBox(height: 16),

                // Transport-specific fields
                if (_transportType == McpTransportType.stdio) ...[
                  const SectionHeader(title: '命令'),
                  const SizedBox(height: 8),
                  if (_isEditMode && !_isVendor)
                    TextField(
                      controller: _commandController,
                      enabled: !_isSaving,
                      decoration: const InputDecoration(
                        hintText: '例如: npx',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.terminal, color: Colors.orange),
                      ),
                      onChanged: (_) => _checkUnsavedChanges(),
                    )
                  else
                    ReadOnlyField(
                      icon: Icons.terminal,
                      iconColor: Colors.orange,
                      label: '命令',
                      value: _commandController.text,
                    ),
                  const SizedBox(height: 12),
                  const SectionHeader(title: '参数'),
                  const SizedBox(height: 8),
                  if (_isEditMode && !_isVendor)
                    TextField(
                      controller: _argsController,
                      enabled: !_isSaving,
                      decoration: const InputDecoration(
                        hintText:
                            '用逗号分隔，例如: -y, @modelcontextprotocol/server-filesystem, /tmp',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.list, color: Colors.purple),
                      ),
                      onChanged: (_) => _checkUnsavedChanges(),
                    )
                  else
                    ReadOnlyField(
                      icon: Icons.list,
                      iconColor: Colors.purple,
                      label: '参数',
                      value: _argsController.text,
                    ),
                  if (!_isEditMode && mobilePackagesSupported) ...[
                    const SizedBox(height: 16),
                    MobileMcpPackagePanel(
                      spec: mobilePackageSpec(
                          _commandController.text, _savedArgs),
                    ),
                  ],
                ] else ...[
                  const SectionHeader(title: 'SSE URL'),
                  const SizedBox(height: 8),
                  if (_isEditMode && !_isVendor)
                    TextField(
                      controller: _urlController,
                      enabled: !_isSaving,
                      decoration: const InputDecoration(
                        hintText: '例如: http://localhost:3001/sse',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.link, color: Colors.blue),
                      ),
                      onChanged: (_) => _checkUnsavedChanges(),
                    )
                  else
                    ReadOnlyField(
                      icon: Icons.link,
                      iconColor: Colors.blue,
                      label: 'URL',
                      value: _urlController.text,
                    ),
                ],

                const SizedBox(height: 16),

                // API Key (for built-in and regular configs)
                const SectionHeader(title: 'API 密钥'),
                const SizedBox(height: 8),
                if (_isEditMode)
                  TextField(
                    controller: _apiKeyController,
                    enabled: !_isSaving,
                    decoration: InputDecoration(
                      hintText: '输入 API Key（可选）',
                      border: const OutlineInputBorder(),
                      prefixIcon:
                          const Icon(Icons.vpn_key, color: Colors.amber),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureApiKey
                              ? Icons.visibility_off
                              : Icons.visibility,
                          size: 20,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        tooltip: _obscureApiKey ? '显示密钥' : '隐藏密钥',
                        onPressed: _isSaving
                            ? null
                            : () => setState(
                                  () => _obscureApiKey = !_obscureApiKey,
                                ),
                      ),
                    ),
                    obscureText: _obscureApiKey,
                    onChanged: (_) => _checkUnsavedChanges(),
                  )
                else
                  ReadOnlyField(
                    icon: Icons.vpn_key,
                    iconColor: Colors.amber,
                    label: 'API 密钥',
                    value: _apiKeyController.text.isNotEmpty ? '••••••••' : '',
                  ),

                const SizedBox(height: 16),

                // Description
                const SectionHeader(title: '描述'),
                const SizedBox(height: 8),
                if (_isEditMode && !_isVendor)
                  TextField(
                    controller: _descriptionController,
                    enabled: !_isSaving,
                    decoration: const InputDecoration(
                      hintText: '输入此 MCP 服务器的描述信息（可选）',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.description, color: Colors.teal),
                    ),
                    maxLines: 2,
                    minLines: 1,
                    onChanged: (_) => _checkUnsavedChanges(),
                  )
                else
                  ReadOnlyField(
                    icon: Icons.description,
                    iconColor: Colors.teal,
                    label: '描述',
                    value: _descriptionController.text,
                  ),

                const SizedBox(height: 16),

                // Description
                Card(
                  color: cs.surfaceContainerLow,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, size: 18, color: cs.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _transportType == McpTransportType.stdio
                                ? 'stdio 模式：在本地启动一个子进程作为 MCP 服务器，通过标准输入/输出通信。推荐用于本地工具。'
                                : 'SSE 模式：连接到一个远程 MCP 服务器，通过 HTTP SSE 通信。推荐用于远程服务。',
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTransportSelector() {
    return Row(
      children: [
        Expanded(
          child: _buildTransportOption(
            McpTransportType.stdio,
            Icons.desktop_windows,
            '本地 (stdio)',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildTransportOption(
            McpTransportType.sse,
            Icons.cloud,
            '远程 (SSE)',
          ),
        ),
      ],
    );
  }

  Widget _buildTransportOption(
    McpTransportType type,
    IconData icon,
    String label,
  ) {
    final selected = _transportType == type;
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: _isSaving
          ? null
          : () {
              setState(() {
                _transportType = type;
                _checkUnsavedChanges();
              });
            },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? cs.primaryContainer : cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? cs.primary : cs.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
              size: 28,
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReadOnlyTransport() {
    final cs = Theme.of(context).colorScheme;
    final icon = _transportType == McpTransportType.stdio
        ? Icons.desktop_windows
        : Icons.cloud;
    final label =
        _transportType == McpTransportType.stdio ? '本地 (stdio)' : '远程 (SSE)';
    return ReadOnlyField(
      icon: icon,
      iconColor: cs.primary,
      label: '传输方式',
      value: label,
    );
  }

  List<Widget> _buildAppBarActions() {
    if (_isEditMode) {
      return [
        TextButton.icon(
          onPressed: _isSaving ? null : _save,
          icon: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save, size: 20),
          label: Text(_isSaving ? '保存中...' : '保存'),
        ),
        TextButton.icon(
          onPressed: _isSaving ? null : _discardChanges,
          icon: const Icon(Icons.close, size: 20),
          label: const Text('放弃'),
        ),
      ];
    }
    return [
      if (_isExistingConfig)
        TextButton.icon(
          icon: const Icon(Icons.edit, size: 20),
          label: const Text('编辑'),
          onPressed: _enterEditMode,
        ),
    ];
  }
}
