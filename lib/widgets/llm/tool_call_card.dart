import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/tool_call.dart';
import '../../services/context_manager.dart'
    show kCompactedToolResultPlaceholder;
import 'process_row.dart';

/// 工具调用卡片。
///
/// 折叠交互：
/// - 调用进行中（[ToolCallStatus.pending] / [ToolCallStatus.running]）：
///   始终展开显示参数与结果，不可折叠；
/// - 调用完成（[ToolCallStatus.completed] / [ToolCallStatus.error]）：
///   自动收起为一行（名称及参数预览），失败时名称使用主题错误色，点击可展开/收起。
class ToolCallCard extends StatefulWidget {
  final ToolCallData data;

  const ToolCallCard({super.key, required this.data});

  @override
  State<ToolCallCard> createState() => _ToolCallCardState();
}

class _ToolCallCardState extends State<ToolCallCard>
    with ProcessExpansion<ToolCallCard> {
  /// 调用结束后才可折叠。进行中时点击为 no-op（见 [_toggle]），
  /// 且状态退回进行中时 [didUpdateWidget] 会重置 expanded，
  /// 因此状态一转为 completed/error 即自动收起。
  bool get _collapsible =>
      widget.data.status == ToolCallStatus.completed ||
      widget.data.status == ToolCallStatus.error;

  bool get _showDetails => expanded || !_collapsible;

  @override
  void didUpdateWidget(ToolCallCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 重置展开状态：
    // - 新工具调用复用同一 element（例如列表原地替换）时；
    // - 状态从可折叠（completed/error）退回进行中（pending/running）时
    //   （同 id 重跑场景），保证"完成后自动收起"的不变量始终成立。
    final oldCollapsible = oldWidget.data.status == ToolCallStatus.completed ||
        oldWidget.data.status == ToolCallStatus.error;
    if (oldWidget.data.id != widget.data.id ||
        (oldCollapsible && !_collapsible)) {
      saveExpansion(false);
    }
  }

  void _toggle() {
    // 进行中（pending/running）卡片点击为 no-op，绝不收起。
    if (!_collapsible) return;
    toggleExpansion();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final borderColor = colorScheme.outlineVariant;
    final preview = data.arguments.values.firstOrNull
            ?.toString()
            .trim()
            .split('\n')
            .first
            .replaceAll('**', '') ??
        '';
    return ProcessRow(
      // A running card finishes already collapsed. Only deliberate toggles
      // animate its details.
      key: ValueKey(_collapsible),
      label: data.name,
      preview: preview,
      wrapLabel: true,
      expanded: _showDetails,
      error: data.status == ToolCallStatus.error,
      onToggle: _collapsible ? _toggle : null,
      icon: data.status == ToolCallStatus.running
          ? const SizedBox.square(
              dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
          : data.status == ToolCallStatus.error
              ? Icon(Icons.error_outline,
                  semanticLabel: AppLocalizations.of(context)!.statusFailed)
              : const Icon(Icons.troubleshoot),
      badge: data.compactedAt == null
          ? null
          : Text(AppLocalizations.of(context)!.toolCallCompacted,
              style:
                  TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (data.arguments.isNotEmpty) ...[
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
            if (data.result != null) ...[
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
