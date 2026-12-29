import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/tool_call.dart';
import '../../services/context_manager.dart'
    show kCompactedToolResultPlaceholder;
import 'process_row.dart';

/// Tool rows start folded, including running tools. Keep the reader's
/// choice when new results arrive for this call.
class ToolCallCard extends StatefulWidget {
  final ToolCallData data;

  const ToolCallCard({super.key, required this.data});

  @override
  State<ToolCallCard> createState() => _ToolCallCardState();
}

class _ToolCallCardState extends State<ToolCallCard>
    with ProcessExpansion<ToolCallCard> {
  bool _finished(ToolCallStatus status) =>
      status == ToolCallStatus.completed || status == ToolCallStatus.error;
  @override
  void didUpdateWidget(ToolCallCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.id != widget.data.id ||
        (_finished(oldWidget.data.status) && !_finished(widget.data.status))) {
      saveExpansion(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final borderColor = colorScheme.outlineVariant;
    final l = AppLocalizations.of(context)!;
    final (icon, label, summary) = _toolSummary(data, l);
    return ProcessRow(
      label: label,
      preview:
          summary.trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll('**', ''),
      ellipsis: true,
      expanded: data.loadedSkillId == null && expanded,
      error: data.status == ToolCallStatus.error,
      onToggle: data.loadedSkillId == null ? toggleExpansion : null,
      icon:
          data.status == ToolCallStatus.error
              ? Icon(Icons.error_outline, semanticLabel: l.statusFailed)
              : Icon(icon),
      badge:
          data.status == ToolCallStatus.running
              ? const SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
              : data.compactedAt == null
              ? null
              : Text(l.toolCallCompacted,
                  style: TextStyle(
                      fontSize: 11, color: colorScheme.onSurfaceVariant)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: toggleExpansion,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (label != data.name && data.loadedSkillId == null)
              Text(data.name, style: theme.textTheme.labelMedium),
            if (data.arguments.isNotEmpty && data.loadedSkillId == null) ...[
              const SizedBox(height: 4),
              Text(
                _formatArgs(data.arguments),
                style: TextStyle(
                  fontSize: 13,
                  fontFamily: 'monospace',
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (data.result != null && data.loadedSkillId == null) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: borderColor.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  // 软删除语义：compacted 后渲染占位符（数据仍保留，
                  // 旧工具结果清除提示）
                  data.compactedAt != null
                      ? kCompactedToolResultPlaceholder
                      : data.result!,
                  style: TextStyle(
                    fontSize: 13,
                    fontFamily: 'monospace',
                    color: data.status == ToolCallStatus.error
                        ? colorScheme.error
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatArgs(Map<String, dynamic> args) {
    return args.entries.map((e) => '${e.key}: ${e.value}').join(', ');
  }
}

/// Prefer the subject of the operation over argument insertion order.
/// Keep unknown MCP tool names and all original details on expansion.
(IconData, String, String) _toolSummary(ToolCallData tool, AppLocalizations l) {
  final args = tool.arguments;
  if (tool.loadedSkillId != null) {
    return (
      Icons.auto_awesome,
      l.skillLoadedLabel(tool.loadedSkillName ?? tool.loadedSkillId!),
      '',
    );
  }
  if (tool.name == 'load_skill' && tool.status == ToolCallStatus.error) {
    return (
      Icons.error_outline,
      l.skillFailedLabel(tool.arguments['id']?.toString() ?? ''),
      '',
    );
  }
  String value(List<String> keys) {
    for (final key in keys) {
      final v = args[key];
      if (v is String && v.trim().isNotEmpty) return v;
    }
    return args.values.whereType<String>().firstOrNull ?? '';
  }

  final name = tool.name.split('__').last.toLowerCase();
  switch (name) {
    case 'web_search' ||
          'bocha_web_search' ||
          'brave_web_search' ||
          'querit_search' ||
          'searxng_search' ||
          'search' ||
          'grep':
      return (
        Icons.search,
        l.conversationSearch,
        value(['query', 'q', 'pattern']),
      );
    case 'read_file' ||
          'read' ||
          'write_file' ||
          'write' ||
          'edit_file' ||
          'edit':
      final path = value(['path', 'file_path', 'filePath', 'filename']);
      if (name.startsWith('read'))
        return (Icons.description_outlined, l.chatToolRead, path);
      if (name.startsWith('write'))
        return (Icons.save_outlined, l.chatToolWrite, path);
      return (Icons.edit_outlined, l.actionEdit, path);
    case 'bash' || 'shell' || 'run_command' || 'exec':
      return (
        Icons.terminal,
        l.chatToolRun,
        value(['command', 'cmd', 'script']),
      );
    case 'web_fetch' || 'fetch' || 'fetch_url':
      return (Icons.language, l.chatToolFetch, value(['url', 'uri']));
    case 'todowrite':
      final todos = args['todos'];
      if (todos is! List) return (Icons.checklist, l.chatToolViewTasks, '');
      final tasks = todos.whereType<Map>();
      final active =
          tasks.where((t) => t['status'] == 'in_progress').firstOrNull ??
              tasks.where((t) => t['status'] == 'pending').firstOrNull ??
              tasks.firstOrNull;
      return (
        Icons.checklist,
        l.chatToolUpdateTasks,
        active?['content']?.toString() ?? '',
      );
    default:
      return (
        Icons.build_outlined,
        tool.name,
        value(['query', 'path', 'url', 'title', 'name']),
      );
  }
}
