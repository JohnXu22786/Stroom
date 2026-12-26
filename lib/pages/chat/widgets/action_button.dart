import 'dart:async';

import 'package:flutter/material.dart';

/// Small icon button for message actions (copy, retry, edit, delete).
class ActionButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool destructive;
  final String? copiedTooltip;

  const ActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.destructive = false,
    this.copiedTooltip,
  });

  @override
  State<ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<ActionButton> {
  Timer? _copied;

  @override
  void dispose() {
    _copied?.cancel();
    super.dispose();
  }

  void _press() {
    widget.onPressed();
    if (!mounted || widget.copiedTooltip == null) return;
    _copied?.cancel();
    setState(() {
      _copied = Timer(const Duration(milliseconds: 1400),
          () => setState(() => _copied = null));
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final copied = _copied != null && widget.copiedTooltip != null;
    return IconButton(
      icon: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                  scale: Tween(begin: .7, end: 1.0).animate(animation),
                  child: child)),
          child: Icon(copied ? Icons.check : widget.icon,
              key: ValueKey(copied), size: 20)),
      tooltip: copied ? widget.copiedTooltip : widget.tooltip,
      style: IconButton.styleFrom(
        foregroundColor: copied
            ? colors.primary
            : widget.destructive
                ? colors.error
                : colors.onSurfaceVariant.withValues(alpha: .78),
        padding: const EdgeInsets.all(4),
        minimumSize: const Size.square(36),
        maximumSize: const Size.square(36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
      ),
      onPressed: _press,
    );
  }
}
