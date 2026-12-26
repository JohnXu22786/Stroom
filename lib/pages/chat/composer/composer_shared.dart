import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';

import '../../../widgets/constrained_text.dart';

// ═══════════════════════════════════════════════════════════════
// SettingsChip
// ═══════════════════════════════════════════════════════════════

/// A small chip button for the settings row above the composer input.
/// An optional [badgeCount] shows the active tool or parameter count.
class SettingsChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool enabled;

  /// Positive counts appear as muted text beside the chevron.
  final int? badgeCount;
  final bool dropdown;
  final String? status;

  const SettingsChip({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    this.onTap,
    this.enabled = true,
    this.badgeCount,
    this.dropdown = false,
    this.status,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (dropdown) {
      return TextButton(
        onPressed: enabled ? onTap : null,
        style: TextButton.styleFrom(
            foregroundColor: cs.onSurface,
            backgroundColor: cs.onSurface.withValues(alpha: .05),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(0, 36)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
              child: ConstrainedText(label,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600, color: cs.onSurface))),
          Icon(Icons.expand_more, size: 16, color: cs.primary),
        ]),
      );
    }
    final isDisabled = !enabled;
    final showBadge = badgeCount != null && badgeCount! > 0;

    return InkWell(
      onTap: isDisabled ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                  color: color.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(11)),
              child:
                  Icon(icon, size: 19, color: isDisabled ? cs.outline : color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ConstrainedText(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: isDisabled
                      ? Colors.grey.withValues(alpha: 0.4)
                      : cs.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (status != null) ...[
              const SizedBox(width: 8),
              Expanded(
                  child: ConstrainedText(status!,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant))),
            ],
            if (showBadge) ...[
              const SizedBox(width: 6),
              Text(badgeCount! > 99 ? '99+' : badgeCount.toString(),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant)),
            ],
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, size: 17, color: cs.primary),
          ],
        ),
      ),
    );
  }
}

/// A small circular badge showing a number.
class ChipBadge extends StatelessWidget {
  final int count;

  /// The background color of the badge circle. Should match the parent chip's
  /// accent color so the badge visually ties to the chip icon.
  final Color color;

  const ChipBadge({super.key, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? '99+' : count.toString();
    return Container(
      constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(horizontal: text.length == 1 ? 0 : 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// ModelNameChip
// ═══════════════════════════════════════════════════════════════

/// A chip that displays the current model name. When [displayName] is empty,
/// it shows the localized model fallback. Long names remain complete and move
/// within the available width when clipped.
class ModelNameChip extends StatelessWidget {
  final String displayName;
  final Color color;
  final VoidCallback? onTap;
  final bool enabled;

  const ModelNameChip({
    super.key,
    required this.displayName,
    required this.color,
    this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return SettingsChip(
      label: displayName.isNotEmpty
          ? displayName
          : AppLocalizations.of(context)!.chatModelFallback,
      color: color,
      icon: Icons.expand_more,
      dropdown: true,
      enabled: enabled,
      onTap: onTap,
    );
  }
}
