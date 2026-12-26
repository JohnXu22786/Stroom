import 'package:flutter/material.dart';

import '../../../widgets/constrained_text.dart';

/// A chip/button for selecting a reasoning parameter option.
class OptionChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool flat;
  final VoidCallback? onTap;

  const OptionChip({
    super.key,
    required this.label,
    this.flat = false,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(flat ? 24 : 8);
    final chip = InkWell(
      onTap: onTap,
      borderRadius: radius,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
        decoration: BoxDecoration(
          color: flat
              ? selected
                  ? cs.primary.withValues(alpha: .12)
                  : cs.onSurface.withValues(alpha: .05)
              : selected
                  ? cs.primaryContainer
                  : Colors.transparent,
          borderRadius: radius,
          border: flat
              ? null
              : Border.all(
                  color: selected ? cs.primary : cs.outlineVariant,
                  width: selected ? 1.5 : 1,
                ),
        ),
        child: ConstrainedText(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          useNaturalWidthLayout: true,
          style: TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            color: selected
                ? (flat ? cs.primary : cs.onPrimaryContainer)
                : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
    return Semantics(
        button: true,
        selected: selected,
        enabled: onTap != null,
        child: onTap == null ? Opacity(opacity: .52, child: chip) : chip);
  }
}
