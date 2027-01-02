import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../l10n/app_localizations.dart';
import '../providers/provider_config.dart';
import '../providers/provider_config_display_names.dart';
import 'provider_config_page.dart';

/// Settings content for the Tools tab. The surrounding settings page owns the
/// app bar and tab navigation.
class ToolsPane extends ConsumerStatefulWidget {
  const ToolsPane({super.key});

  @override
  ConsumerState<ToolsPane> createState() => _ToolsPaneState();
}

class _ToolsPaneState extends ConsumerState<ToolsPane> {
  final _searchController = TextEditingController();
  String? _selectedGroupId = builtinSearchMcpGroupId;
  static const _todoGroupId = 'builtin_todo_tool';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _setMasterEnabled(ProviderEntry entry, bool enabled) async {
    try {
      await ref.read(providerEntriesProvider.notifier).update(
            entry.id,
            ProviderEntry(
              id: entry.id,
              type: entry.type,
              name: entry.name,
              configs: entry.configs,
              enabled: enabled,
            ),
          );
    } catch (_) {
      if (!mounted) return;
      StroomFeedback.showText(
        context,
        AppLocalizations.of(context)!.taskFlowUiSaveFailed,
        kind: IslandFeedbackKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(providerEntriesProvider);
    final l10n = AppLocalizations.of(context)!;
    final entry = state.entries.where((item) => item.type == 'mcp').firstOrNull;
    if (entry == null) return const SizedBox.shrink();

    final query = _searchController.text.trim().toLowerCase();
    final groups = state.mcpGroups.where((group) {
      if (group.id == builtinMcpServicesGroupId &&
          !entry.configs.any(
            (config) =>
                (config.groupId ?? defaultMcpGroupIdForConfig(config)) ==
                group.id,
          )) {
        return false;
      }
      if (query.isEmpty ||
          (group.id == builtinSearchMcpGroupId && 'web_search'.contains(query)))
        return true;
      if (group.name.toLowerCase().contains(query) ||
          mcpGroupDisplayName(group, l10n).toLowerCase().contains(query)) {
        return true;
      }
      final configs = entry.configs.where(
        (config) =>
            (config.groupId ?? defaultMcpGroupIdForConfig(config)) == group.id,
      );
      return configs.any(
        (config) =>
            config.providerName.toLowerCase().contains(query) ||
            config.models.any(
              (model) => model.name.toLowerCase().contains(query),
            ),
      );
    }).toList();
    final showTodo = query.isEmpty ||
        'todowrite'.contains(query) ||
        l10n.providerTodoToolTitle.toLowerCase().contains(query);

    final selectTodo =
        showTodo && (_selectedGroupId == _todoGroupId || groups.isEmpty);
    final selectedGroup = selectTodo
        ? null
        : groups.where((group) => group.id == _selectedGroupId).firstOrNull ??
            groups.firstOrNull;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 760;
        final list = ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: l10n.providerSearchServicesAndTools,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: l10n.providerClearSearch,
                        onPressed: _searchController.text.isEmpty
                            ? null
                            : () {
                                _searchController.clear();
                                setState(() {});
                              },
                        icon: const Icon(Icons.close),
                      ),
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                secondary: const Icon(Icons.extension_outlined),
                title: Text(l10n.providerMcpMasterLabel),
                subtitle: Text(l10n.providerMcpMasterDescription),
                value: entry.enabled,
                onChanged: (value) => _setMasterEnabled(entry, value),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.providerServices,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ProviderConfigPage(entryId: entry.id),
                    ),
                  ),
                  child: Text(l10n.providerManageGroups),
                ),
              ],
            ),
            if (!showTodo && groups.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(l10n.batchDlgNoMatches),
              ),
            for (final group in groups)
              _groupTile(
                context,
                group,
                entry,
                selected: isWide && selectedGroup?.id == group.id,
                onTap: () {
                  setState(() => _selectedGroupId = group.id);
                  if (!isWide) {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ProviderConfigPage(
                          entryId: entry.id,
                          groupId: group.id,
                          showTypeBadges: false,
                        ),
                      ),
                    );
                  }
                },
              ),
            if (showTodo)
              Card(
                clipBehavior: Clip.antiAlias,
                color: isWide && selectTodo
                    ? Theme.of(context).colorScheme.secondaryContainer
                    : null,
                child: ListTile(
                  leading: const Icon(Icons.checklist),
                  title: Text(l10n.providerTodoToolTitle),
                  subtitle: const Text('todowrite'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    setState(() => _selectedGroupId = _todoGroupId);
                    if (!isWide) {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ProviderConfigPage(
                            entryId: entry.id,
                            showTodoOnly: true,
                            showTypeBadges: false,
                          ),
                        ),
                      );
                    }
                  },
                ),
              ),
          ],
        );

        if (!isWide) return list;
        return Row(
          children: [
            SizedBox(width: 380, child: list),
            const VerticalDivider(width: 1),
            Expanded(
              child: selectTodo
                  ? ProviderConfigPage(
                      entryId: entry.id,
                      showAppBar: false,
                      showTodoOnly: true,
                      showTypeBadges: false,
                    )
                  : selectedGroup == null
                      ? Center(child: Text(l10n.providerGroupEmpty))
                      : ProviderConfigPage(
                          entryId: entry.id,
                          showAppBar: false,
                          groupId: selectedGroup.id,
                          showTypeBadges: false,
                        ),
            ),
          ],
        );
      },
    );
  }

  Widget _groupTile(
    BuildContext context,
    McpProviderGroup group,
    ProviderEntry entry, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final configs = entry.configs.where(
      (config) =>
          (config.groupId ?? defaultMcpGroupIdForConfig(config)) == group.id,
    );
    final count =
        configs.length + (group.id == builtinSearchMcpGroupId ? 1 : 0);
    final summary = group.id == builtinSearchMcpGroupId
        ? l10n.providerSearchGroupSummary(count)
        : l10n.providerMcpGroupSummary(count);
    return Card(
      clipBehavior: Clip.antiAlias,
      color: selected ? Theme.of(context).colorScheme.secondaryContainer : null,
      child: ListTile(
        leading: Icon(
          group.id == builtinSearchMcpGroupId ? Icons.search : Icons.checklist,
        ),
        title: Text(mcpGroupDisplayName(group, l10n)),
        subtitle: Text(summary),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
