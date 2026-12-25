import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../widgets/constrained_text.dart';
import '../../widgets/running_elapsed_label.dart';
import 'task_utils.dart';

class TaskSummary extends StatelessWidget {
  const TaskSummary({
    super.key,
    required this.title,
    this.titleKey,
    required this.category,
    required this.categoryIcon,
    this.categoryColor,
    required this.state,
    required this.status,
    required this.createdAt,
    required this.isUnread,
    required this.expanded,
    required this.onToggle,
    this.nested = false,
    this.progress,
    this.progressLabel,
    this.metadata,
    this.error,
    this.quickAction,
    required this.children,
  });

  final String title, category, status;
  final Key? titleKey;
  final IconData categoryIcon;
  final Color? categoryColor;
  final TaskStateStyle state;
  final DateTime createdAt;
  final bool isUnread, expanded, nested;
  final VoidCallback onToggle;
  final double? progress;
  final String? progressLabel, metadata, error;
  final Widget? quickAction;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final strings = AppLocalizations.of(context)!;
    final accent = state.color(cs);
    final secondary =
        theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final content =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
          expanded: expanded,
          label: isUnread ? strings.unifiedTaskUnread : null,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _titleRow(context, accent, secondary),
                    if (progress != null && progressLabel != null)
                      Padding(
                        padding:
                            const EdgeInsetsDirectional.only(start: 36, top: 6),
                        child: _progressRow(context, accent, secondary),
                      ),
                    if (error?.trim().isNotEmpty == true)
                      Padding(
                        padding: EdgeInsetsDirectional.only(
                            start: expanded ? 0 : 36, top: 8),
                        child: _errorRow(context, strings, cs.error),
                      ),
                  ],
                )),
          )),
      ...children,
    ]);
    if (nested) {
      return Padding(
          padding: const EdgeInsetsDirectional.only(start: 12), child: content);
    }
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      clipBehavior: Clip.antiAlias,
      color: cs.surfaceContainerLow,
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
              color: isUnread ? cs.primary : cs.outlineVariant,
              width: isUnread ? 1 : .65)),
      child: content,
    );
  }

  Widget _titleRow(BuildContext context, Color accent, TextStyle? secondary) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final strings = AppLocalizations.of(context)!;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
          width: 24,
          height: 44,
          child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(state.icon, size: 24, color: accent),
                if (isUnread)
                  PositionedDirectional(
                      start: -3,
                      top: 0,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              shape: BoxShape.circle, color: cs.primary),
                          child: const SizedBox.square(dimension: 6))),
              ])),
      const SizedBox(width: 12),
      Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LayoutBuilder(builder: (context, bounds) {
          final badge =
              _Badge(category, categoryColor ?? cs.primary, icon: categoryIcon);
          final name = ConstrainedText(title,
              key: titleKey,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600));
          final scale = MediaQuery.textScalerOf(context);
          if (bounds.maxWidth < scale.scale(185)) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [badge, const SizedBox(height: 4), name]);
          }
          return Row(children: [
            ConstrainedBox(
                constraints: BoxConstraints(maxWidth: bounds.maxWidth * .44),
                child: badge),
            const SizedBox(width: 8),
            Expanded(child: name),
          ]);
        }),
        const SizedBox(height: 4),
        Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Badge(status, accent),
              if (metadata != null) Text(metadata!, style: secondary),
              if (state == TaskStateStyle.running)
                RunningElapsedLabel(startedAt: createdAt, style: secondary)
              else
                Text(formatRelativeTime(createdAt, strings), style: secondary),
            ]),
      ])),
      if (!expanded && quickAction != null) quickAction!,
      SizedBox(
          height: 44,
          width: 28,
          child: Icon(expanded ? Icons.expand_less : Icons.expand_more,
              color: cs.onSurfaceVariant)),
    ]);
  }

  Widget _progressRow(
      BuildContext context, Color accent, TextStyle? secondary) {
    final duration = MediaQuery.disableAnimationsOf(context) ||
            !TickerMode.valuesOf(context).enabled
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return LayoutBuilder(
        builder: (context, bounds) => Row(children: [
              Expanded(
                  child: LinearProgressIndicator(
                value: progress!.clamp(0, 1),
                color: accent,
                backgroundColor: Theme.of(context).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              )),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: bounds.maxWidth * .72),
                child: AnimatedSize(
                  key: ValueKey(MediaQuery.textScalerOf(context)),
                  duration: duration,
                  alignment: AlignmentDirectional.centerEnd,
                  child: ConstrainedText(progressLabel!,
                      maxLines: 1,
                      useNaturalWidthLayout: true,
                      style: secondary?.copyWith(
                          color: accent, fontWeight: FontWeight.w500)),
                ),
              ),
            ]));
  }

  Widget _errorRow(
      BuildContext context, AppLocalizations strings, Color color) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: color);
    return Material(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _showError(context, strings),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: LayoutBuilder(
              builder: (context, bounds) => Row(children: [
                    Icon(Icons.error_outline, size: 16, color: color),
                    const SizedBox(width: 6),
                    Expanded(
                        child: ConstrainedText(error!.trim().split('\n').first,
                            maxLines: expanded ? 2 : 1, style: style)),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                        constraints:
                            BoxConstraints(maxWidth: bounds.maxWidth * .35),
                        child: ConstrainedText(strings.unifiedTaskDetails,
                            maxLines: 1,
                            useNaturalWidthLayout: true,
                            style: style)),
                    Icon(Icons.chevron_right, size: 16, color: color),
                  ])),
        ),
      ),
    );
  }

  void _showError(BuildContext context, AppLocalizations strings) {
    showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
              scrollable: true,
              title:
                  ConstrainedText(strings.unifiedTaskErrorDetails, maxLines: 2),
              content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(ctx).textTheme.titleSmall),
                    const SizedBox(height: 12),
                    SelectableText(error!),
                  ]),
              actions: [
                TextButton.icon(
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: error!)),
                    icon: const Icon(Icons.copy),
                    label: Text(strings.taskFlowCopy)),
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(strings.unifiedTaskClose)),
              ],
            ));
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.color, {this.icon});
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(16)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, color: color, size: 13),
            const SizedBox(width: 3)
          ],
          Flexible(
              child: ConstrainedText(label,
                  maxLines: 1,
                  useNaturalWidthLayout: true,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: color))),
        ]),
      );
}
