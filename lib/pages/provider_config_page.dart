import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../widgets/island_feedback.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/tool_call.dart';
import '../providers/provider_config.dart';
import '../providers/provider_config_display_names.dart';
import '../providers/provider_preset_localizations.dart';
import '../ai_gateway/ai_gateway.dart';
import '../services/llm_model_group_provider.dart';
import '../services/connectivity_test_service.dart';
import '../services/http_tool_service.dart';
import '../services/todo_tool_service.dart';
import '../services/web_search_service.dart';
import 'connectivity_test_dialog.dart';
import 'provider_config_detail_page.dart';
import 'media_provider_setup_page.dart';
import 'llm_account_management_page.dart';
import 'mcp_server_config_page.dart';
import 'provider_config_tool_dialogs.dart';
import 'provider_settings_panel.dart';

import '../widgets/constrained_text.dart';
import '../widgets/provider_surfaces/provider_surfaces.dart';

final _builtinToolDefinitions = [
  ...TodoToolService.toolDefinitions,
  ...WebSearchService.toolDefinitions,
];

ToolDefinition? _httpToolDefinition(String providerName) {
  final toolName = switch (providerName) {
    'Brave Search' => 'brave_web_search',
    'Bocha' => 'bocha_web_search',
    'Querit' => 'querit_search',
    'Searxng' => 'searxng_search',
    _ => null,
  };
  if (toolName == null) return null;
  for (final definition in HttpToolService.toolDefinitions) {
    if (definition.name == toolName) return definition;
  }
  return null;
}

ProviderConfigItem syncLegacyLlmAccountCredentialReference(
  ProviderConfigItem config,
  AiGatewayAccount account,
) {
  final raw = config.toMap();
  final credentialRef = account.credentialRef;
  if (account.hasCredential) {
    if (credentialRef != null) raw['credentialRef'] = credentialRef;
  } else {
    raw.remove('credentialRef');
  }
  return ProviderConfigItem.fromMap(raw);
}

class ProviderConfigPage extends ConsumerStatefulWidget {
  final String entryId;
  final bool showAppBar;
  final String? groupId;
  final bool showTodoOnly;
  final bool showTypeBadges;
  const ProviderConfigPage({
    super.key,
    required this.entryId,
    this.showAppBar = true,
    this.groupId,
    this.showTodoOnly = false,
    this.showTypeBadges = true,
  });

  @override
  ConsumerState<ProviderConfigPage> createState() => _ProviderConfigPageState();
}

class _ProviderConfigPageState extends ConsumerState<ProviderConfigPage> {
  final Map<String, bool> _expandedMcpGroups = {};
  bool _builtinToolsExpanded = true;
  final _surfaceSearch = TextEditingController();
  String _surfaceModelFilter = '';
  final Set<String> _collapsedProviderGroups = {};

  @override
  void initState() {
    super.initState();
    _surfaceSearch.addListener(_refreshMediaSurface);
  }

  void _refreshMediaSurface() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _surfaceSearch.removeListener(_refreshMediaSurface);
    _surfaceSearch.dispose();
    super.dispose();
  }

  ProviderEntry? get _entry {
    if (widget.entryId == kBuiltinWebSearchEntryId) {
      return createBuiltinWebSearchEntry();
    }
    final state = ref.read(providerEntriesProvider);
    try {
      return state.entries.firstWhere((e) => e.id == widget.entryId);
    } catch (_) {
      return null;
    }
  }

  Future<void> _addConfig({String? groupId}) async {
    final entry = _entry;
    if (entry == null || entry.id == kBuiltinWebSearchEntryId) return;

    if (entry.type == 'mcp') {
      await showMcpServerConfigDialog(
        context: context,
        entryId: widget.entryId,
        configIndex: -1,
        groupId: groupId,
      );
    } else if (const {'ocr', 'asr', 'tts'}.contains(entry.type)) {
      final preset = await showMediaProviderSetup(
        context: context,
        providerType: entry.type,
      );
      if (!mounted || preset == null) return;
      await showMediaProviderConfigEditor(
        context: context,
        entryId: widget.entryId,
        providerType: entry.type,
        preset: preset,
      );
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProviderConfigDetailPage(
            entryId: widget.entryId,
            configIndex: -1,
          ),
        ),
      );
    }
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _editConfig(int configIndex) async {
    final entry = _entry;
    if (entry == null ||
        entry.id == kBuiltinWebSearchEntryId ||
        configIndex < 0 ||
        configIndex >= entry.configs.length) {
      return;
    }

    if (entry.type == 'mcp') {
      final config = entry.configs[configIndex];
      final typeConfig = config.models.isNotEmpty
          ? config.models[0].typeConfig
          : null;
      if (typeConfig?['isHttpTool'] == true) {
        await _editHttpToolConfig(configIndex);
        return;
      }

      await showMcpServerConfigDialog(
        context: context,
        entryId: widget.entryId,
        configIndex: configIndex,
      );
    } else if (const {'ocr', 'asr', 'tts'}.contains(entry.type)) {
      final configId = entry.configs[configIndex].id;
      await showMediaProviderConfigEditor(
        context: context,
        entryId: widget.entryId,
        providerType: entry.type,
        configId: configId,
      );
      final refreshed = _entry;
      if (entry.type == 'ocr' && refreshed != null) {
        final config = refreshed.configs
            .where((item) => item.id == configId)
            .firstOrNull;
        if (config != null) {
          try {
            await ensureLegacyOcrProviderConfigGroups(
              runtime: await AiGateway.sharedPlatform(),
              config: config,
            );
          } catch (_) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    AppLocalizations.of(context)?.llmOcrAccountSyncFailed ??
                        'OCR account sync failed.',
                  ),
                ),
              );
            }
          }
        }
      }
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProviderConfigDetailPage(
            entryId: widget.entryId,
            configIndex: configIndex,
          ),
        ),
      );
    }
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _editHttpToolConfig(int configIndex) async {
    final entry = _entry;
    if (entry == null ||
        configIndex < 0 ||
        configIndex >= entry.configs.length) {
      return;
    }

    final config = entry.configs[configIndex];
    final definition = _httpToolDefinition(config.providerName);
    final updatedConfig = await showDialog<ProviderConfigItem>(
      context: context,
      builder: (_) =>
          HttpToolConfigDialog(config: config, definition: definition),
    );
    if (updatedConfig == null || !mounted) return;

    final configs = entry.configs.map((c) => c.copy()).toList();
    configs[configIndex] = updatedConfig;
    final updatedEntry = ProviderEntry(
      id: entry.id,
      type: entry.type,
      name: entry.name,
      configs: configs,
      enabled: entry.enabled,
    );
    await ref
        .read(providerEntriesProvider.notifier)
        .update(entry.id, updatedEntry);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _showBuiltinToolDetails(ToolDefinition definition) async {
    await showDialog<void>(
      context: context,
      builder: (_) => BuiltinToolDetailsDialog(definition: definition),
    );
  }

  Future<void> _testProviderConnectivity(int configIndex) async {
    final entry = _entry;
    if (entry == null ||
        configIndex < 0 ||
        configIndex >= entry.configs.length) {
      return;
    }

    final config = entry.configs[configIndex];
    if (const {'ocr', 'asr', 'tts'}.contains(entry.type)) {
      if (!await _confirmMediaTestDestination(entry.type, config)) return;
      ProviderConfigItem resolved;
      try {
        resolved = await ref
            .read(providerEntriesProvider.notifier)
            .resolveServiceCredential(entry.id, config.id);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.connectivityTestHttpFailure,
              ),
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      final localizations = AppLocalizations.of(context)!;
      await showDialog<void>(
        context: context,
        builder: (_) => ConnectivityTestDialog(
          title: config.providerName,
          initialContent: jsonEncode({'method': 'GET', 'path': '/models'}),
          note: localizations.providerTestSafetyNote,
          onSave: (content) =>
              _saveProviderConnectivityTest(configIndex, content),
          onRun: (content) => ConnectivityTestService.runMediaProviderTest(
            config: config,
            apiKey: resolved.key,
            testContent: content,
            localizations: localizations,
          ),
        ),
      );
      return;
    }
    final typeConfig = config.models.isNotEmpty
        ? config.models[0].typeConfig
        : config.typeConfig;
    final isHttpTool = typeConfig['isHttpTool'] == true;
    final localizations = AppLocalizations.of(context)!;
    await showDialog<void>(
      context: context,
      builder: (_) => ConnectivityTestDialog(
        title: config.providerName,
        initialContent: ConnectivityTestService.configuredTestContent(
          config,
          isHttpTool: isHttpTool,
        ),
        note: localizations.providerTestSafetyNote,
        onSave: (content) =>
            _saveProviderConnectivityTest(configIndex, content),
        onRun: (content) => ConnectivityTestService.runProviderTest(
          config: config,
          testContent: content,
          localizations: localizations,
          locale: Localizations.localeOf(context),
        ),
      ),
    );
  }

  Future<bool> _confirmMediaTestDestination(
    String providerType,
    ProviderConfigItem config,
  ) async {
    final uri = Uri.tryParse(config.host.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
    final isDefaultPort =
        !uri.hasPort ||
        (uri.scheme == 'https' && uri.port == 443) ||
        (uri.scheme == 'http' && uri.port == 80);
    final origin =
        '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}'
        '${isDefaultPort ? '' : ':${uri.port}'}';
    final connector =
        config.typeConfig['credentialConnector'] as String? ??
        config.typeConfig['providerConnectorType'] as String?;
    final expectedPath = mediaModuleEndpointPath(providerType);
    final trustedOpenAi =
        connector == 'openai-api' &&
        origin == 'https://api.openai.com' &&
        (uri.path == expectedPath ||
            providerType == 'ocr' && uri.path == '/v1/responses') &&
        uri.query.isEmpty &&
        uri.fragment.isEmpty;
    if (config.typeConfig['credentialOrigin'] == origin || trustedOpenAi) {
      return true;
    }

    final l10n = AppLocalizations.of(context)!;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.mediaProviderConfirmDestinationTitle),
            content: Text(l10n.mediaProviderConfirmDestinationMessage(origin)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(l10n.batchDlgCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(l10n.mediaProviderConfirmButton),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _saveProviderConnectivityTest(
    int configIndex,
    Map<String, dynamic> content,
  ) async {
    final entry = _entry;
    if (entry == null ||
        configIndex < 0 ||
        configIndex >= entry.configs.length) {
      return;
    }

    final configs = entry.configs.map((config) => config.copy()).toList();
    final config = configs[configIndex];
    if (config.models.isNotEmpty) {
      final model = config.models[0];
      model.typeConfig = Map<String, dynamic>.from(model.typeConfig)
        ..['connectivityTest'] = content;
    } else {
      config.typeConfig = Map<String, dynamic>.from(config.typeConfig)
        ..['connectivityTest'] = content;
    }
    await ref
        .read(providerEntriesProvider.notifier)
        .update(
          entry.id,
          ProviderEntry(
            id: entry.id,
            type: entry.type,
            name: entry.name,
            configs: configs,
            enabled: entry.enabled,
          ),
          requirePersistence: true,
        );
  }

  Future<void> _testBuiltinTool(ToolDefinition definition) async {
    final initialContent = await ConnectivityTestService.loadBuiltinTestContent(
      definition.name,
    );
    if (!mounted) return;
    final localizations = AppLocalizations.of(context)!;
    await showDialog<void>(
      context: context,
      builder: (_) => ConnectivityTestDialog(
        title: definition.name,
        initialContent: initialContent,
        note: localizations.providerTestSafetyNote,
        onSave: (content) => ConnectivityTestService.saveBuiltinTestContent(
          definition.name,
          content,
        ),
        onRun: (content) => ConnectivityTestService.runBuiltinTest(
          toolName: definition.name,
          testContent: content,
          localizations: localizations,
          locale: Localizations.localeOf(context),
        ),
      ),
    );
  }

  Future<void> _reorderConfigs(int oldIndex, int newIndex) async {
    final entry = _entry;
    if (entry == null) return;

    // onReorderItem 的 newIndex 已是移除后的索引，直接使用
    var configs = entry.configs.map((c) => c.copy()).toList();
    final item = configs.removeAt(oldIndex);
    configs.insert(newIndex, item);

    final updated = ProviderEntry(
      id: entry.id,
      type: entry.type,
      name: entry.name,
      configs: configs,
      enabled: entry.enabled,
    );

    await ref.read(providerEntriesProvider.notifier).update(entry.id, updated);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _deleteConfig(int configIndex) async {
    final entry = _entry;
    if (entry == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.providerDeleteConfigTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          AppLocalizations.of(context)!.providerDeleteConfigConfirm,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.batchDlgCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerDelete,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    var configs = entry.configs.map((c) => c.copy()).toList();
    configs.removeAt(configIndex);

    final updated = ProviderEntry(
      id: entry.id,
      type: entry.type,
      name: entry.name,
      configs: configs,
      enabled: entry.enabled,
    );

    await ref.read(providerEntriesProvider.notifier).update(entry.id, updated);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _openSettingsPanel(int configIndex) async {
    final entry = _entry;
    if (entry == null ||
        configIndex < 0 ||
        configIndex >= entry.configs.length) {
      return;
    }

    final result = await showProviderSettingsPanel(
      context: context,
      config: entry.configs[configIndex],
      providerType: entry.type,
    );

    if (result != null && mounted) {
      var configs = entry.configs.map((c) => c.copy()).toList();
      configs[configIndex] = result;
      final updated = ProviderEntry(
        id: entry.id,
        type: entry.type,
        name: entry.name,
        configs: configs,
        enabled: entry.enabled,
      );
      await ref
          .read(providerEntriesProvider.notifier)
          .update(entry.id, updated);
      if (!mounted) return;
      setState(() {});
    }
  }

  /// 切换 MCP 总开关。关闭后 MCP 工具不再发布，助手页面与对话页
  /// 都不再显示这些工具。
  Future<void> _toggleMcpEnabled(bool value) async {
    final entry = _entry;
    if (entry == null ||
        entry.type != 'mcp' ||
        entry.id == kBuiltinWebSearchEntryId) {
      return;
    }

    final updated = ProviderEntry(
      id: entry.id,
      type: entry.type,
      name: entry.name,
      configs: entry.configs,
      enabled: value,
    );
    await ref.read(providerEntriesProvider.notifier).update(entry.id, updated);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _setMcpGroupEnabled(McpProviderGroup group, bool value) async {
    await ref
        .read(providerEntriesProvider.notifier)
        .setMcpGroupEnabled(group.id, value);
    if (mounted) setState(() {});
  }

  Future<void> _setMcpConfigEnabled(
    ProviderEntry entry,
    ProviderConfigItem config,
    bool value,
  ) async {
    final configs = entry.configs.map((item) => item.copy()).toList();
    final index = configs.indexWhere((item) => item.id == config.id);
    if (index < 0) return;
    configs[index].enabled = value;
    await ref
        .read(providerEntriesProvider.notifier)
        .update(
          entry.id,
          ProviderEntry(
            id: entry.id,
            type: entry.type,
            name: entry.name,
            configs: configs,
            enabled: entry.enabled,
          ),
        );
    if (mounted) setState(() {});
  }

  Future<String?> _showGroupNameDialog({String? initialName}) async {
    final controller = TextEditingController(text: initialName ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          initialName == null
              ? AppLocalizations.of(context)!.providerCreateGroup
              : AppLocalizations.of(context)!.providerEditGroup,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 30,
          decoration: InputDecoration(
            label: ConstrainedText(
              AppLocalizations.of(context)!.providerGroupName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          onSubmitted: (value) => Navigator.pop(ctx, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: ConstrainedText(
              AppLocalizations.of(context)!.batchDlgCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: ConstrainedText(
              AppLocalizations.of(context)!.mermaidSaveButton,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _createMcpGroup() async {
    final name = await _showGroupNameDialog();
    if (name == null || name.isEmpty || !mounted) return;
    final groups = ref.read(providerEntriesProvider).mcpGroups;
    if (groups.any((group) => group.name.toLowerCase() == name.toLowerCase())) {
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.providerGroupNameExists),
        kind: IslandFeedbackKind.warning,
      );
      return;
    }
    await ref
        .read(providerEntriesProvider.notifier)
        .addMcpGroup(McpProviderGroup.custom(name));
    if (mounted) setState(() {});
  }

  Future<void> _editMcpGroup(McpProviderGroup group) async {
    if (group.isBuiltin) return;
    final name = await _showGroupNameDialog(initialName: group.name);
    if (name == null || name.isEmpty || !mounted) return;
    final groups = ref.read(providerEntriesProvider).mcpGroups;
    if (groups.any(
      (item) =>
          item.id != group.id && item.name.toLowerCase() == name.toLowerCase(),
    )) {
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.providerGroupNameExists),
        kind: IslandFeedbackKind.warning,
      );
      return;
    }
    await ref
        .read(providerEntriesProvider.notifier)
        .updateMcpGroup(group.copyWith(name: name));
    if (mounted) setState(() {});
  }

  Future<void> _deleteMcpGroup(McpProviderGroup group) async {
    if (group.isBuiltin) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.providerDeleteGroup,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          AppLocalizations.of(context)!.providerDeleteGroupConfirm(group.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.batchDlgCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: ConstrainedText(
              AppLocalizations.of(context)!.providerDeleteGroup,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(providerEntriesProvider.notifier).removeMcpGroup(group.id);
    } catch (_) {
      if (!mounted) return;
      StroomFeedback.show(
        context,
        content: Text(AppLocalizations.of(context)!.taskFlowUiSaveFailed),
        kind: IslandFeedbackKind.error,
      );
      return;
    }
    if (mounted) setState(() {});
  }

  Future<void> _moveMcpConfig(ProviderConfigItem config) async {
    final groups = ref.read(providerEntriesProvider).mcpGroups;
    final currentGroupId = config.groupId ?? defaultMcpGroupIdForConfig(config);
    final targetGroupId = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(AppLocalizations.of(context)!.providerMoveToGroup),
        children: [
          for (final group in groups.where((g) => g.id != currentGroupId))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, group.id),
              child: Text(
                mcpGroupDisplayName(group, AppLocalizations.of(context)!),
              ),
            ),
        ],
      ),
    );
    if (targetGroupId == null) return;
    await ref
        .read(providerEntriesProvider.notifier)
        .moveMcpConfigToGroup(config.id, targetGroupId);
    if (mounted) setState(() {});
  }

  Future<void> _reorderMcpGroupConfigs(
    ProviderEntry entry,
    String groupId,
    int oldIndex,
    int newIndex,
  ) async {
    final configs = entry.configs.map((config) => config.copy()).toList();
    final groupIndices = [
      for (var i = 0; i < configs.length; i++)
        if ((configs[i].groupId ??
                defaultMcpGroupIdForProvider(configs[i].providerName)) ==
            groupId)
          i,
    ];
    if (oldIndex < 0 ||
        oldIndex >= groupIndices.length ||
        newIndex < 0 ||
        newIndex >= groupIndices.length) {
      return;
    }
    final groupConfigs = groupIndices.map((index) => configs[index]).toList();
    final moved = groupConfigs.removeAt(oldIndex);
    groupConfigs.insert(newIndex, moved);
    for (var i = 0; i < groupIndices.length; i++) {
      configs[groupIndices[i]] = groupConfigs[i];
    }
    await ref
        .read(providerEntriesProvider.notifier)
        .update(
          entry.id,
          ProviderEntry(
            id: entry.id,
            type: entry.type,
            name: entry.name,
            configs: configs,
            enabled: entry.enabled,
          ),
        );
    if (mounted) setState(() {});
  }

  Widget _buildMcpConfigCard(
    ProviderEntry entry,
    ProviderConfigItem config,
    int groupIndex,
  ) {
    final fullIndex = entry.configs.indexOf(config);
    final providerName = config.providerName.isNotEmpty
        ? config.providerName
        : AppLocalizations.of(context)!.providerUnnamed;
    final typeConfig = config.models.isNotEmpty
        ? config.models[0].typeConfig
        : null;
    final isVendor = typeConfig?['isVendor'] as bool? ?? false;
    final isHttpTool = typeConfig?['isHttpTool'] as bool? ?? false;
    final transport = typeConfig?['transport'] as String? ?? 'sse';
    final integrationType = isHttpTool
        ? AppLocalizations.of(context)!.providerHttpSearch
        : 'MCP · ${transport == 'stdio' ? 'stdio' : 'SSE'}';
    late final String subtitle;
    late final IconData leadIcon;
    late final Color iconColor;
    if (isHttpTool) {
      final url = typeConfig?['url'] as String? ?? '';
      leadIcon = Icons.http;
      iconColor = Colors.orange;
      subtitle = AppLocalizations.of(context)!.providerHttpToolSubtitle(
        url.isNotEmpty
            ? url
            : AppLocalizations.of(context)!.providerValueNotSet,
      );
    } else if (transport == 'stdio') {
      leadIcon = Icons.desktop_windows;
      iconColor = Colors.purple;
      subtitle = AppLocalizations.of(context)!
          .providerLocalStdioSubtitle(typeConfig?['command'] as String? ?? '');
    } else {
      final url = typeConfig?['url'] as String? ?? config.host;
      leadIcon = Icons.cloud;
      iconColor = Colors.blue;
      subtitle = AppLocalizations.of(context)!.providerRemoteSseSubtitle(
        url.isNotEmpty
            ? url
            : AppLocalizations.of(context)!.providerValueNotSet,
      );
    }
    return _McpConfigCard(
      // The full entry index stays unique across groups and preserves the
      // stable key used by existing card finders.
      key: ValueKey('config_${widget.entryId}_$fullIndex'),
      isMcp: true,
      isVendor: widget.showTypeBadges && isVendor,
      integrationType: widget.showTypeBadges ? integrationType : '',
      providerName: providerName,
      leadIcon: leadIcon,
      iconColor: iconColor,
      subtitle: subtitle,
      apiKeyHint: localizedProviderPresetApiKeyHint(
        AppLocalizations.of(context)!,
        providerName,
        typeConfig?['apiKeyHint'] as String?,
        isVendor: isVendor,
      ),
      mcpDescription: localizedProviderPresetDescription(
        AppLocalizations.of(context)!,
        providerName,
        typeConfig?['description'] as String?,
        isVendor: isVendor,
      ),
      dragHandle: ReorderableDragStartListener(
        index: groupIndex,
        child: const Icon(Icons.drag_handle, color: Colors.grey),
      ),
      onSettings: null,
      onDelete: isVendor ? null : () => _deleteConfig(fullIndex),
      onTest: () => _testProviderConnectivity(fullIndex),
      onMove: isVendor ? null : () => _moveMcpConfig(config),
      enabled: config.enabled,
      showTypeBadges: widget.showTypeBadges,
      onEnabledChanged: (value) => _setMcpConfigEnabled(entry, config, value),
      onTap: () => _editConfig(fullIndex),
    );
  }

  Widget _buildMcpGroupsPage(
    ProviderEntry entry,
    List<McpProviderGroup> groups,
  ) {
    if (widget.groupId != null) {
      groups = groups.where((group) => group.id == widget.groupId).toList();
    } else if (widget.showTodoOnly) {
      groups = const [];
    }
    final webSearchDefinition = _builtinToolDefinitions.firstWhere(
      (definition) => definition.name == 'web_search',
    );
    final builtinDetailTools = _builtinToolDefinitions.where((definition) {
      if (widget.showTodoOnly) return definition.name == 'todowrite';
      if (widget.groupId != null) return false;
      return definition.name != 'web_search';
    });
    final configsByGroup = <String, List<ProviderConfigItem>>{
      for (final group in groups)
        group.id: entry.configs.where((config) {
          final groupId = config.groupId ?? defaultMcpGroupIdForConfig(config);
          return groupId == group.id;
        }).toList(),
    };
    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: ConstrainedText(
                widget.showTodoOnly
                    ? AppLocalizations.of(context)!.providerTodoToolTitle
                    : widget.groupId != null && groups.isNotEmpty
                    ? mcpGroupDisplayName(
                        groups.first,
                        AppLocalizations.of(context)!,
                      )
                    : providerEntryDisplayName(
                        entry,
                        AppLocalizations.of(context)!,
                      ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              centerTitle: true,
            )
          : null,
      body: CustomScrollView(
        slivers: [
          if (widget.groupId == null && !widget.showTodoOnly)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              sliver: SliverToBoxAdapter(
                child: _McpPageIntro(
                  colorScheme: Theme.of(context).colorScheme,
                ),
              ),
            ),
          if (widget.groupId == null && !widget.showTodoOnly)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!widget.showTodoOnly)
                      _McpMasterSwitchCard(
                        enabled: entry.enabled,
                        onChanged: _toggleMcpEnabled,
                      ),
                    if (!widget.showTodoOnly) const SizedBox(height: 24),
                    if (!widget.showTodoOnly)
                      _McpSectionHeader(
                        title: AppLocalizations.of(context)!.providerServices,
                        description: AppLocalizations.of(context)!
                            .providerServicesDescription,
                        count: entry.configs.length,
                        action: FilledButton.tonalIcon(
                          onPressed: _createMcpGroup,
                          icon: const Icon(
                            Icons.create_new_folder_outlined,
                            size: 18,
                          ),
                          label: Text(
                            AppLocalizations.of(context)!
                                .providerCreateGroupAction,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (!widget.showTodoOnly &&
              widget.groupId == null &&
              entry.configs.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              sliver: SliverToBoxAdapter(
                child: _McpEmptyState(
                  onAdd: () => _addConfig(groupId: builtinMcpServicesGroupId),
                ),
              ),
            ),
          if (!widget.showTodoOnly)
            for (final group in groups) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: _McpGroupHeaderCard(
                    group: group,
                    itemCount:
                        (configsByGroup[group.id]?.length ?? 0) +
                        (group.id == builtinSearchMcpGroupId ? 1 : 0),
                    onEnabledChanged: (value) =>
                        _setMcpGroupEnabled(group, value),
                    onAdd: () => _addConfig(groupId: group.id),
                    onEdit: group.isBuiltin ? null : () => _editMcpGroup(group),
                    onDelete: group.isBuiltin
                        ? null
                        : () => _deleteMcpGroup(group),
                    isExpanded: _expandedMcpGroups[group.id] ?? true,
                    showBuiltinBadge: widget.showTypeBadges,
                    onExpandedChanged: (expanded) =>
                        setState(() => _expandedMcpGroups[group.id] = expanded),
                  ),
                ),
              ),
              if ((_expandedMcpGroups[group.id] ?? true) &&
                  group.id == builtinSearchMcpGroupId)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverToBoxAdapter(
                    child: _buildBuiltinToolCard(webSearchDefinition),
                  ),
                ),
              if ((_expandedMcpGroups[group.id] ?? true) &&
                  (configsByGroup[group.id]?.isEmpty ?? true))
                if (group.id != builtinSearchMcpGroupId)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: Text(
                        AppLocalizations.of(context)!.providerGroupEmpty,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
              if ((_expandedMcpGroups[group.id] ?? true) &&
                  (configsByGroup[group.id]?.isNotEmpty ?? false))
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverReorderableList(
                    itemCount: configsByGroup[group.id]!.length,
                    onReorderItem: (oldIndex, newIndex) =>
                        _reorderMcpGroupConfigs(
                          entry,
                          group.id,
                          oldIndex,
                          newIndex,
                        ),
                    proxyDecorator: (child, index, animation) => Material(
                      elevation: 2,
                      borderRadius: BorderRadius.circular(16),
                      child: child,
                    ),
                    itemBuilder: (context, index) => _buildMcpConfigCard(
                      entry,
                      configsByGroup[group.id]![index],
                      index,
                    ),
                  ),
                ),
            ],
          if (widget.showTodoOnly || widget.groupId == null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(
                      child: _McpSectionHeader(
                        title: AppLocalizations.of(context)!
                            .providerBuiltinTools,
                        description: AppLocalizations.of(context)!
                            .providerBuiltinToolsDescription,
                        count: builtinDetailTools.length,
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(
                        () => _builtinToolsExpanded = !_builtinToolsExpanded,
                      ),
                      icon: Icon(
                        _builtinToolsExpanded
                            ? Icons.expand_less
                            : Icons.expand_more,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_builtinToolsExpanded)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final definition = builtinDetailTools.elementAt(index);
                  return _buildBuiltinToolCard(definition);
                }, childCount: builtinDetailTools.length),
              ),
            ),
          const SliverPadding(padding: EdgeInsets.all(20)),
        ],
      ),
    );
  }

  Widget _buildBuiltinToolCard(ToolDefinition definition) {
    final state = ref.watch(providerEntriesProvider);
    final enabled = !state.disabledBuiltinToolNames.contains(definition.name);
    return _McpConfigCard(
      key: ValueKey('builtin_tool_${definition.name}'),
      isMcp: true,
      isVendor: false,
      integrationType: AppLocalizations.of(context)!.providerBuiltinTools,
      providerName: definition.name,
      leadIcon: Icons.build_outlined,
      iconColor: Colors.deepPurple,
      subtitle: AppLocalizations.of(context)!.providerBuiltinToolInterface,
      apiKeyHint: null,
      mcpDescription: definition.description,
      dragHandle: const SizedBox(width: 32),
      settingsIcon: Icons.info_outline,
      settingsTooltip: AppLocalizations.of(context)!.providerViewInterface,
      onSettings: () => _showBuiltinToolDetails(definition),
      onDelete: null,
      onTest: () => _testBuiltinTool(definition),
      enabled: enabled,
      showTypeBadges: widget.showTypeBadges,
      onEnabledChanged: (value) => ref
          .read(providerEntriesProvider.notifier)
          .setBuiltinToolEnabled(definition.name, value),
      onTap: () => _showBuiltinToolDetails(definition),
    );
  }

  Future<void> _syncLegacyLlmAccountConfig(AiGatewayAccount account) async {
    final state = ref.read(providerEntriesProvider);
    final entry = state.entries.where((item) => item.type == 'llm').firstOrNull;
    if (entry == null ||
        !entry.configs.any((config) => config.id == account.id)) {
      return;
    }
    final configs = entry.configs
        .map((config) {
          if (config.id != account.id) return config;
          final raw = config.toMap()
            ..['providerName'] = account.displayName
            ..['connectorType'] = account.connectorType
            ..['authType'] = account.authType
            ..['apiProtocol'] =
                config.apiProtocol ??
                apiProtocolFromLegacyEndpointType(config.endpointType)
            ..['endpointType'] = legacyEndpointTypeForApiProtocol(
              config.apiProtocol ??
                  apiProtocolFromLegacyEndpointType(config.endpointType),
            )
            ..['models'] = account.models.map((model) {
              final modelConfig = Map<String, dynamic>.from(model.config)
                ..['id'] = model.id
                ..['name'] = model.displayName
                ..['modelId'] = model.upstreamModelId
                ..['capabilities'] = Map<String, dynamic>.from(
                  model.capabilities,
                )
                // Legacy imports default these two capabilities to true.
                // Mark account-edited rows so an omitted value stays unknown.
                ..['accountCapabilitiesEdited'] = true;
              final streaming = model.capabilities['streaming'];
              if (streaming is bool) {
                modelConfig['supportStream'] = streaming;
              } else {
                modelConfig.remove('supportStream');
              }
              final instruction = model.capabilities['instruction'];
              if (instruction is bool) {
                modelConfig['supportInstruction'] = instruction;
              } else {
                modelConfig.remove('supportInstruction');
              }
              return modelConfig;
            }).toList();
          final endpoint =
              account.endpointConfig['baseUrl'] ??
              account.endpointConfig['host'] ??
              account.endpointConfig['apiBase'];
          raw['host'] = endpoint is String ? endpoint : '';
          for (final key in const ['baseUrl', 'apiBase']) {
            final value = account.endpointConfig[key];
            if (value is String && value.isNotEmpty) {
              raw[key] = value;
            } else {
              raw.remove(key);
            }
          }
          return syncLegacyLlmAccountCredentialReference(
            ProviderConfigItem.fromMap(raw),
            account,
          );
        })
        .toList(growable: false);
    await ref
        .read(providerEntriesProvider.notifier)
        .update(
          entry.id,
          ProviderEntry(
            id: entry.id,
            type: entry.type,
            name: entry.name,
            enabled: entry.enabled,
            legacyFields: entry.legacyFields,
            configs: configs,
          ),
        );
  }

  Future<void> _removeLegacyLlmAccountConfig(AiGatewayAccount account) async {
    final state = ref.read(providerEntriesProvider);
    final next = removeLegacyLlmAccountSourceConfigsById(
      state,
      accountId: account.id,
      endpointConfig: account.endpointConfig,
    );
    if (identical(next, state)) return;
    final notifier = ref.read(providerEntriesProvider.notifier);
    for (final updated in next.entries) {
      final previous = state.entries
          .where((entry) => entry.id == updated.id)
          .firstOrNull;
      if (previous != null && !identical(previous, updated)) {
        await notifier.update(updated.id, updated);
      }
    }
  }

  Widget _buildMediaProviderSurface(ProviderEntry entry) {
    final l10n = AppLocalizations.of(context)!;
    final groups = <String, List<({int index, ProviderConfigItem config})>>{};
    for (var index = 0; index < entry.configs.length; index++) {
      final config = entry.configs[index];
      final brand = _mediaBrandLabel(config, l10n);
      groups.putIfAbsent(brand, () => []).add((index: index, config: config));
    }
    final query = _surfaceSearch.text.trim().toLowerCase();
    final visibleGroups = groups.entries.where((group) {
      return query.isEmpty ||
          group.key.toLowerCase().contains(query) ||
          group.value.any(
            (item) =>
                item.config.host.toLowerCase().contains(query) ||
                item.config.models.any(
                  (model) =>
                      model.name.toLowerCase().contains(query) ||
                      model.modelId.toLowerCase().contains(query),
                ),
          );
    }).toList();

    return Scaffold(
      body: SafeArea(
        child: ProviderSurfacesShell(
          title: providerEntryDisplayName(entry, l10n),
          onBack: () => Navigator.maybePop(context),
          onAdd: () => _addConfig(),
          onAddModel: () {
            final candidates = entry.configs;
            if (candidates.isNotEmpty) {
              final matching = candidates
                  .where((config) => config.id == _surfaceModelFilter)
                  .firstOrNull;
              _addModelForConfig((matching ?? candidates.first).id);
            } else {
              _addConfig();
            }
          },
          providersBuilder: (_) => Column(
            children: [
              ProviderSurfaceSearchField(
                controller: _surfaceSearch,
                hintText: l10n.providerSurfacesSearchProviders,
              ),
              Expanded(
                child: visibleGroups.isEmpty
                    ? Center(child: Text(l10n.providerSurfacesNoResults))
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        children: [
                          for (final group in visibleGroups)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: ProviderGroupCard(
                                name: group.key,
                                accountCount: group.value.length,
                                logo: const Icon(Icons.dns_outlined),
                                expanded: !_collapsedProviderGroups.contains(
                                  group.key,
                                ),
                                onToggle: () => setState(() {
                                  if (!_collapsedProviderGroups.add(
                                    group.key,
                                  )) {
                                    _collapsedProviderGroups.remove(group.key);
                                  }
                                }),
                                children: [
                                  for (final item in group.value)
                                    ProviderAccountRow(
                                      title: item.config.providerName.isEmpty
                                          ? l10n.providerUnnamed
                                          : item.config.providerName,
                                      authSummary:
                                          item.config.credentialRef != null ||
                                              item.config.key.isNotEmpty
                                          ? l10n.providerSurfacesApiKey
                                          : l10n.mediaProviderNoCredential,
                                      modelCount: item.config.models.length,
                                      enabled: item.config.enabled,
                                      onTap: () =>
                                          _editConfigById(item.config.id),
                                      onMenu: () => _showMediaAccountMenu(
                                        entry,
                                        item.config.id,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
          modelsBuilder: (_) => _buildMediaModels(entry),
        ),
      ),
    );
  }

  void _editConfigById(String configId) {
    final entry = _entry;
    if (entry == null) return;
    final index = entry.configs.indexWhere((config) => config.id == configId);
    if (index >= 0) _editConfig(index);
  }

  void _addModelForConfig(String configId) {
    final entry = _entry;
    if (entry == null) return;
    final index = entry.configs.indexWhere((config) => config.id == configId);
    if (index < 0) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProviderConfigDetailPage(
          entryId: widget.entryId,
          configIndex: index,
          initialAddModel: true,
        ),
      ),
    ).then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _showMediaAccountMenu(
    ProviderEntry entry,
    String configId,
  ) async {
    final configIndex = entry.configs.indexWhere(
      (config) => config.id == configId,
    );
    if (configIndex < 0) return;
    final l10n = AppLocalizations.of(context)!;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              title: Text(l10n.providerEnabled),
              value: entry.configs[configIndex].enabled,
              onChanged: (value) async {
                await _setMediaConfigEnabled(entry.id, configId, value);
                if (sheetContext.mounted) Navigator.pop(sheetContext);
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: Text(l10n.providerEditSettings),
              onTap: () => Navigator.pop(sheetContext, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.network_check),
              title: Text(l10n.providerConnectivityTest),
              onTap: () => Navigator.pop(sheetContext, 'test'),
            ),
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(l10n.providerDeleteTooltip),
              onTap: () => Navigator.pop(sheetContext, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final current = _entry;
    final currentIndex =
        current?.configs.indexWhere((config) => config.id == configId) ?? -1;
    if (current == null || currentIndex < 0) return;
    switch (action) {
      case 'edit':
        _openSettingsPanel(currentIndex);
      case 'test':
        _testProviderConnectivity(currentIndex);
      case 'delete':
        _deleteConfig(currentIndex);
    }
  }

  Future<void> _setMediaConfigEnabled(
    String entryId,
    String configId,
    bool enabled,
  ) async {
    final current = _entry;
    if (current == null || current.id != entryId) return;
    final index = current.configs.indexWhere((config) => config.id == configId);
    if (index < 0) return;
    final configs = current.configs.map((config) => config.copy()).toList();
    configs[index].enabled = enabled;
    await ref
        .read(providerEntriesProvider.notifier)
        .update(
          current.id,
          ProviderEntry(
            id: current.id,
            type: current.type,
            name: current.name,
            configs: configs,
            enabled: current.enabled,
            legacyFields: current.legacyFields,
          ),
          requirePersistence: true,
        );
    if (mounted) setState(() {});
  }

  Widget _buildMediaModels(ProviderEntry entry) {
    final l10n = AppLocalizations.of(context)!;
    final query = _surfaceSearch.text.trim().toLowerCase();
    final labelsByConfigId = _mediaFilterLabels(entry.configs);
    final filters = <String>['', ...entry.configs.map((config) => config.id)];
    final filterLabels = <String, String>{
      '': l10n.providerConfigurationHeading,
      ...labelsByConfigId,
    };
    final selected = filters.contains(_surfaceModelFilter)
        ? _surfaceModelFilter
        : filters.first;
    final configs = entry.configs.where((config) {
      if (selected.isNotEmpty && config.id != selected) {
        return false;
      }
      return query.isEmpty ||
          config.providerName.toLowerCase().contains(query) ||
          config.models.any(
            (model) =>
                model.name.toLowerCase().contains(query) ||
                model.modelId.toLowerCase().contains(query),
          );
    }).toList();
    return Column(
      children: [
        ProviderModelControls(
          searchController: _surfaceSearch,
          filters: filters,
          filterLabels: filterLabels,
          selectedFilter: selected,
          onFilterChanged: (value) =>
              setState(() => _surfaceModelFilter = value),
        ),
        Expanded(
          child:
              configs.isEmpty ||
                  configs.every(
                    (config) => config.models
                        .where(
                          (model) =>
                              query.isEmpty ||
                              model.name.toLowerCase().contains(query) ||
                              model.modelId.toLowerCase().contains(query),
                        )
                        .isEmpty,
                  )
              ? Center(
                  child: Text(
                    entry.configs.isNotEmpty && query.isEmpty
                        ? l10n.providerNoModels
                        : l10n.providerSurfacesNoResults,
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    for (final config in configs)
                      for (final model in config.models.where(
                        (model) =>
                            query.isEmpty ||
                            model.name.toLowerCase().contains(query) ||
                            model.modelId.toLowerCase().contains(query),
                      ))
                        ListTile(
                          leading: const Icon(Icons.smart_toy_outlined),
                          title: ConstrainedText(
                            model.name.isEmpty ? model.modelId : model.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: ConstrainedText(
                            '${config.providerName} · ${model.modelId}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _editModelForConfig(config.id, model),
                        ),
                  ],
                ),
        ),
      ],
    );
  }

  Map<String, String> _mediaFilterLabels(List<ProviderConfigItem> configs) {
    final byBaseLabel = <String, List<ProviderConfigItem>>{};
    for (final config in configs) {
      final name = config.providerName.isEmpty
          ? AppLocalizations.of(context)!.providerUnnamed
          : config.providerName;
      final host = Uri.tryParse(config.host.trim())?.host;
      final baseLabel = host == null || host.isEmpty ? name : '$name · $host';
      byBaseLabel.putIfAbsent(baseLabel, () => []).add(config);
    }
    return {
      for (final group in byBaseLabel.entries)
        for (var index = 0; index < group.value.length; index++)
          group.value[index].id: group.value.length == 1
              ? group.key
              : '${group.key} · ${index + 1}',
    };
  }

  String _mediaBrandLabel(ProviderConfigItem config, AppLocalizations l10n) {
    final connector =
        config.typeConfig['providerConnectorType'] as String? ??
        config.typeConfig['credentialConnector'] as String?;
    return switch (connector) {
      'openai-api' => 'OpenAI',
      'openai-compatibility' => 'OpenAI-compatible endpoint',
      _ =>
        config.providerName.trim().isEmpty
            ? l10n.providerUnnamed
            : config.providerName.trim(),
    };
  }

  void _editModelForConfig(String configId, ModelConfig model) {
    final entry = _entry;
    if (entry == null) return;
    final configIndex = entry.configs.indexWhere(
      (config) => config.id == configId,
    );
    if (configIndex < 0) return;
    final modelIndex = entry.configs[configIndex].models.indexWhere(
      (candidate) => candidate.id == model.id,
    );
    if (modelIndex >= 0) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProviderConfigDetailPage(
            entryId: widget.entryId,
            configIndex: configIndex,
            initialModelConfigId:
                entry.configs[configIndex].models[modelIndex].id,
          ),
        ),
      );
    }
  }

  Widget build(BuildContext context) {
    final entriesState = ref.watch(providerEntriesProvider);
    final entry = widget.entryId == kBuiltinWebSearchEntryId
        ? createBuiltinWebSearchEntry()
        : entriesState.entries.where((e) => e.id == widget.entryId).firstOrNull;
    if (entry == null) {
      return Scaffold(
        appBar: widget.showAppBar
            ? AppBar(
                title: ConstrainedText(
                  AppLocalizations.of(context)!.providerConfigTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              )
            : null,
        body: Center(
          child: Text(AppLocalizations.of(context)!.providerNotFound),
        ),
      );
    }
    if (entry.type == 'llm' &&
        !entriesState.llmCredentialMigrationUnavailable &&
        !entriesState.llmModelGroupCatalogUnavailable) {
      return LlmAccountManagementPage(
        onConfigurationChanged: () =>
            ref.read(providerEntriesProvider.notifier).load(),
        onAccountSaved: _syncLegacyLlmAccountConfig,
        onAccountDeleted: _removeLegacyLlmAccountConfig,
      );
    }
    if (entry.type == 'mcp') {
      return _buildMcpGroupsPage(entry, entriesState.mcpGroups);
    }
    if (const {'ocr', 'asr', 'tts'}.contains(entry.type)) {
      return _buildMediaProviderSurface(entry);
    }
    final isBuiltinWebSearch = entry.id == kBuiltinWebSearchEntryId;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: ConstrainedText(
                providerEntryDisplayName(entry, AppLocalizations.of(context)!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              centerTitle: true,
            )
          : null,
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isBuiltinWebSearch
                            ? AppLocalizations.of(context)!.providerBuiltinTools
                            : AppLocalizations.of(context)!
                                  .providerConfigurationHeading,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: cs.primary,
                        ),
                      ),
                    ),
                    if (!isBuiltinWebSearch)
                      TextButton.icon(
                        icon: const Icon(Icons.add, size: 18),
                        label: ConstrainedText(
                          AppLocalizations.of(context)!.builtInPromptAdd,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: _addConfig,
                      ),
                  ],
                ),
              ]),
            ),
          ),
          if (entry.configs.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    isBuiltinWebSearch
                        ? AppLocalizations.of(context)!
                              .providerBuiltinWebSearchEmpty
                        : AppLocalizations.of(context)!.providerNoConfigsAdd,
                    style: const TextStyle(color: Colors.grey),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverReorderableList(
                itemCount: entry.configs.length,
                onReorderItem: _reorderConfigs,
                proxyDecorator: (child, index, animation) => Material(
                  elevation: 2,
                  borderRadius: BorderRadius.circular(16),
                  child: child,
                ),
                itemBuilder: (context, index) {
                  final config = entry.configs[index];
                  final providerName = config.providerName.isNotEmpty
                      ? config.providerName
                      : AppLocalizations.of(context)!.providerUnnamed;
                  return _McpConfigCard(
                    key: ValueKey('config_${widget.entryId}_$index'),
                    isMcp: false,
                    isVendor: false,
                    integrationType: '',
                    providerName: providerName,
                    leadIcon: Icons.dns,
                    iconColor: Colors.teal,
                    subtitle: config.host.isNotEmpty
                        ? config.host
                        : AppLocalizations.of(context)!.providerNoHost,
                    apiKeyHint: null,
                    mcpDescription: null,
                    dragHandle: ReorderableDragStartListener(
                      index: index,
                      child: const Icon(Icons.drag_handle, color: Colors.grey),
                    ),
                    onSettings: () => _openSettingsPanel(index),
                    onDelete: () => _deleteConfig(index),
                    onTap: () => _editConfig(index),
                  );
                },
              ),
            ),
          const SliverPadding(padding: EdgeInsets.all(16)),
        ],
      ),
    );
  }
}

class _McpPageIntro extends StatelessWidget {
  final ColorScheme colorScheme;

  const _McpPageIntro({required this.colorScheme});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppLocalizations.of(context)!.providerServicesAndTools,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(color: colorScheme.onSurface),
        ),
        const SizedBox(height: 4),
        Text(
          AppLocalizations.of(context)!.providerManageServicesDescription,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _McpSectionHeader extends StatelessWidget {
  final String title;
  final String description;
  final int count;
  final Widget? action;

  const _McpSectionHeader({
    required this.title,
    required this.description,
    required this.count,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      '$count',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                description,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (action != null) ...[const SizedBox(width: 12), action!],
      ],
    );
  }
}

class _McpEmptyState extends StatelessWidget {
  final VoidCallback onAdd;

  const _McpEmptyState({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        children: [
          Icon(Icons.hub_outlined, size: 30, color: cs.onSurfaceVariant),
          const SizedBox(height: 10),
          Text(
            AppLocalizations.of(context)!.providerNoServices,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(color: cs.onSurface, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            AppLocalizations.of(context)!.providerAddServiceDescription,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          FilledButton.tonalIcon(
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 18),
            label: Text(AppLocalizations.of(context)!.providerAddService),
          ),
        ],
      ),
    );
  }
}

// ====================================================================
// _McpConfigCard — MCP / provider entry card.
//
// 卡片样式与 LLM 供应商页等其它设置条目的卡片保持一致：所有卡片
// （内置/用户添加、stdio/SSE/HTTP）统一使用主题自适应的中性背景
// （浅色模式 surfaceContainerLow / 深色模式 surfaceContainerHigh）
// 与柔和的 outlineVariant 描边，不再区分内置供应商配色——深浅色
// 模式下都清晰可辨，页面整体观感一致。
// ====================================================================

class _McpConfigCard extends StatelessWidget {
  final bool isMcp;
  final bool isVendor;
  final String integrationType;
  final String providerName;
  final IconData leadIcon;
  final Color iconColor;
  final String subtitle;
  final String? apiKeyHint;
  final String? mcpDescription;
  final Widget dragHandle;
  final VoidCallback? onSettings;
  final IconData settingsIcon;
  final String? settingsTooltip;
  final VoidCallback? onDelete;
  final VoidCallback? onTest;
  final VoidCallback? onMove;
  final bool? enabled;
  final ValueChanged<bool>? onEnabledChanged;
  final bool showTypeBadges;
  final VoidCallback onTap;

  const _McpConfigCard({
    super.key,
    required this.isMcp,
    required this.isVendor,
    required this.integrationType,
    required this.providerName,
    required this.leadIcon,
    required this.iconColor,
    required this.subtitle,
    required this.apiKeyHint,
    required this.mcpDescription,
    required this.dragHandle,
    required this.onSettings,
    this.settingsIcon = Icons.tune,
    this.settingsTooltip,
    required this.onDelete,
    this.onTest,
    this.onMove,
    this.enabled,
    this.onEnabledChanged,
    this.showTypeBadges = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Keep provider rows neutral and consistent with the rest of settings.
    final Color backgroundColor = isDark
        ? cs.surfaceContainerHigh
        : cs.surfaceContainerLow;
    final l10n = AppLocalizations.of(context)!;
    final inheritedTextStyle = DefaultTextStyle.of(context).style;
    double measureLabel(String value, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.localeOf(context),
      )..layout();
      return painter.width;
    }

    final titleGroupWidth =
        measureLabel(
          providerName,
          inheritedTextStyle.copyWith(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ) +
        (showTypeBadges && isVendor
            ? 6 +
                  measureLabel(
                    l10n.providerBuiltinBadge,
                    inheritedTextStyle.copyWith(fontSize: 11),
                  )
            : 0) +
        (showTypeBadges && integrationType.isNotEmpty
            ? 6 +
                  measureLabel(
                    integrationType,
                    inheritedTextStyle.copyWith(fontSize: 11),
                  )
            : 0);
    final iconButtonExtent = kMinInteractiveDimension;
    final inlineActionsWidth =
        (onSettings == null ? 0 : iconButtonExtent) +
        (enabled == null || onEnabledChanged == null ? 0 : 60) +
        (onTest == null ? 0 : iconButtonExtent) +
        (onMove == null ? 0 : 8 + iconButtonExtent) +
        (onDelete == null ? 0 : 4 + iconButtonExtent) +
        4 +
        24;
    final leadingWidth = 24 + 8 + (isMcp ? 0 : 22 + 14);
    final minimumReadableTitleWidth = 120.0;
    final trailingActions = <Widget>[
      if (onSettings != null)
        IconButton(
          icon: Icon(settingsIcon, size: 20, color: cs.onSurfaceVariant),
          onPressed: onSettings,
          tooltip: settingsTooltip ?? AppLocalizations.of(context)!.appSettings,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      if (enabled != null && onEnabledChanged != null)
        Switch.adaptive(value: enabled!, onChanged: onEnabledChanged),
      if (onTest != null)
        IconButton(
          icon: const Icon(Icons.network_check, size: 20),
          onPressed: onTest,
          tooltip: AppLocalizations.of(context)!.providerConnectivityTest,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      if (onMove != null) ...[
        const SizedBox(width: 8),
        IconButton(
          icon: Icon(
            Icons.drive_file_move_outline,
            size: 20,
            color: cs.onSurfaceVariant,
          ),
          onPressed: onMove,
          tooltip: AppLocalizations.of(context)!.providerMoveGroupTooltip,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ],
      if (onDelete != null) ...[
        const SizedBox(width: 4),
        IconButton(
          icon: Icon(Icons.delete_outline, size: 20, color: cs.error),
          onPressed: onDelete,
          tooltip: AppLocalizations.of(context)!.providerDeleteTooltip,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ],
      const SizedBox(width: 4),
      Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isMcp ? 14 : 12,
                vertical: isMcp ? 12 : 10,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final availableInlineTextWidth =
                      constraints.maxWidth - leadingWidth - inlineActionsWidth;
                  // Only move controls after the measured label group is
                  // constrained and the remaining title slot is unreadable.
                  final compact =
                      titleGroupWidth > availableInlineTextWidth &&
                      availableInlineTextWidth < minimumReadableTitleWidth;
                  final contentRow = Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      dragHandle,
                      const SizedBox(width: 8),
                      if (!isMcp) ...[
                        Icon(leadIcon, color: iconColor, size: 22),
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                ConstrainedText(
                                  providerName,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurface,
                                    fontSize: 14,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (showTypeBadges && isVendor) ...[
                                  ConstrainedText(
                                    AppLocalizations.of(context)!
                                        .providerBuiltinBadge,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: cs.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                                if (showTypeBadges &&
                                    integrationType.isNotEmpty) ...[
                                  ConstrainedText(
                                    integrationType,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: cs.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ],
                            ),
                            if (showTypeBadges) ...[
                              const SizedBox(height: 4),
                              ConstrainedText(
                                subtitle,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (apiKeyHint != null &&
                                  apiKeyHint!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  AppLocalizations.of(context)!
                                      .providerApiKeyHint(apiKeyHint!),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant.withValues(
                                      alpha: 0.7,
                                    ),
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ],
                            ],
                            if (mcpDescription != null &&
                                mcpDescription!.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                mcpDescription!,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
                                ),
                                maxLines: showTypeBadges ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!compact) ...trailingActions,
                    ],
                  );
                  if (!compact) return contentRow;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      contentRow,
                      Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: trailingActions,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _McpGroupHeaderCard extends StatelessWidget {
  final McpProviderGroup group;
  final int itemCount;
  final ValueChanged<bool> onEnabledChanged;
  final VoidCallback onAdd;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final bool isExpanded;
  final ValueChanged<bool> onExpandedChanged;
  final bool showBuiltinBadge;

  const _McpGroupHeaderCard({
    required this.group,
    required this.itemCount,
    required this.onEnabledChanged,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    required this.isExpanded,
    required this.onExpandedChanged,
    this.showBuiltinBadge = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? cs.surfaceContainerHigh : cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.5),
          width: 0.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ConstrainedText(
                        mcpGroupDisplayName(
                          group,
                          AppLocalizations.of(context)!,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (showBuiltinBadge && group.isBuiltin) ...[
                        ConstrainedText(
                          AppLocalizations.of(context)!.providerBuiltinBadge,
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    AppLocalizations.of(context)!
                        .providerGroupItemCount(itemCount),
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (onEdit != null || onDelete != null)
              PopupMenuButton<String>(
                tooltip: AppLocalizations.of(context)!.providerGroupActions,
                onSelected: (action) {
                  if (action == 'edit') {
                    onEdit?.call();
                  } else {
                    onDelete?.call();
                  }
                },
                itemBuilder: (context) => [
                  if (onEdit != null)
                    PopupMenuItem(
                      value: 'edit',
                      child: ConstrainedText(
                        AppLocalizations.of(context)!.providerEditGroupAction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (onEdit != null && onDelete != null)
                    const PopupMenuDivider(),
                  if (onDelete != null)
                    PopupMenuItem(
                      value: 'delete',
                      child: ConstrainedText(
                        AppLocalizations.of(context)!.providerDeleteGroupAction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            IconButton(
              onPressed: () => onExpandedChanged(!isExpanded),
              tooltip: isExpanded ? 'Collapse' : 'Expand',
              icon: Icon(isExpanded ? Icons.expand_less : Icons.expand_more),
            ),
            IconButton(
              onPressed: onAdd,
              tooltip: AppLocalizations.of(context)!.providerAddItem,
              icon: const Icon(Icons.add_circle_outline),
            ),
            Switch(value: group.enabled, onChanged: onEnabledChanged),
          ],
        ),
      ),
    );
  }
}

// ====================================================================
// _McpMasterSwitchCard — MCP 总开关卡片（MCP 列表页顶部）。
//
// 与下方配置卡片同风格（中性背景 + 柔和描边）。关闭后 MCP 服务器和
// 内置搜索工具都不再提供给助手页面或对话页。
// ====================================================================

class _McpMasterSwitchCard extends StatelessWidget {
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _McpMasterSwitchCard({required this.enabled, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color backgroundColor = isDark
        ? cs.surfaceContainerHigh
        : cs.surfaceContainerLow;

    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.5),
          width: 0.5,
        ),
      ),
      // 裁剪到圆角：SwitchListTile 的 ink 涟漪是矩形，不裁剪会画出方角。
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => onChanged(!enabled),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(
                    Icons.power_settings_new,
                    color: cs.onSurfaceVariant,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                AppLocalizations.of(context)!
                                    .providerMcpMasterLabel,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(
                                      color: cs.onSurface,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _McpStatusLabel(enabled: enabled),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          AppLocalizations.of(context)!
                              .providerMcpMasterDescription,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Switch(value: enabled, onChanged: onChanged),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _McpStatusLabel extends StatelessWidget {
  final bool enabled;

  const _McpStatusLabel({required this.enabled});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Text(
      enabled
          ? AppLocalizations.of(context)!.providerEnabled
          : AppLocalizations.of(context)!.providerDisabled,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: cs.onSurfaceVariant),
    );
  }
}
