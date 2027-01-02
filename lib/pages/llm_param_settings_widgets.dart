import 'package:flutter/material.dart';

import '../models/tts_models.dart';
import '../widgets/constrained_text.dart';

String reasoningOptionDisplayName(String wireValue) => switch (wireValue) {
      'low' => 'Low',
      'medium' => 'Medium',
      'high' => 'High',
      'xhigh' => 'X-High',
      'max' => 'Max',
      _ => wireValue,
    };

/// Compact, theme-aware parameter row shared by provider and model settings.
/// The visibility switch is independent from editing its expanded value fields.
class LlmParamSettingRow extends StatefulWidget {
  final String title;
  final String subtitle;
  final bool enabled;
  final ValueChanged<bool> onEnabledChanged;
  final Widget details;
  final bool initiallyExpanded;
  final bool canReset;
  final VoidCallback? onReset;
  final Widget? leading;
  final bool flat;

  const LlmParamSettingRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onEnabledChanged,
    required this.details,
    this.initiallyExpanded = false,
    this.canReset = false,
    this.onReset,
    this.leading,
    this.flat = false,
  });

  @override
  State<LlmParamSettingRow> createState() => _LlmParamSettingRowState();
}

class _LlmParamSettingRowState extends State<LlmParamSettingRow> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: widget.title,
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (widget.leading != null) ...[
                widget.leading!,
                const SizedBox(width: 8),
              ],
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ConstrainedText(widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.canReset)
                IconButton(
                  tooltip: MaterialLocalizations.of(context)
                      .refreshIndicatorSemanticLabel,
                  onPressed: widget.onReset,
                  icon: Icon(Icons.refresh, color: colors.primary),
                ),
              Switch(value: widget.enabled, onChanged: widget.onEnabledChanged),
            ],
          ),
        ),
        if (_expanded) ...[
          Divider(height: 1, color: colors.outlineVariant),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 16),
            child: widget.details,
          ),
        ],
      ],
    );
    if (widget.flat) return content;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: content,
    );
  }
}

class LlmParamSection extends StatelessWidget {
  final String title;
  final Widget? action;
  final List<Widget> children;

  const LlmParamSection({
    super.key,
    required this.title,
    required this.children,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: 8,
            end: 4,
            bottom: 8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (action != null) action!,
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: colors.outlineVariant),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

List<ReasoningParam> defaultLlmReasoningParams() => [
      ReasoningParam(
        paramName: kDefaultReasoningToggleParamName,
        enabled: false,
        isReasoningToggle: true,
        localGate: true,
        type: 'boolean',
      ),
      ReasoningParam(
        paramName: 'reasoning_effort',
        enabled: false,
        isEffortParam: true,
        options: const ['low', 'medium', 'high', 'xhigh', 'max'],
        optionOrder: const ['low', 'medium', 'high', 'xhigh', 'max'],
      ),
    ];
