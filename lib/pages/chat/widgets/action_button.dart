import 'package:flutter/material.dart';

/// Small icon button for message actions (copy, retry, edit, delete).
class ActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool destructive;

  const ActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      icon: Icon(icon, size: 17),
      tooltip: tooltip,
      style: IconButton.styleFrom(
        foregroundColor: destructive
            ? colors.error
            : colors.onSurfaceVariant.withValues(alpha: .78),
        padding: const EdgeInsets.all(4),
        minimumSize: const Size(36, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
      ),
      onPressed: onPressed,
    );
  }
}
