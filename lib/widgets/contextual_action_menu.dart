import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../pages/chat/chat_action_surface.dart';

import 'constrained_text.dart';

class ContextualAction {
  const ContextualAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool destructive;
}

/// Shows a compact Material 3 action surface on phones and a centered dialog
/// on wider layouts. Callbacks run only after the surface has been dismissed.
Future<void> showContextualActionMenu({
  required BuildContext context,
  required String title,
  String? excerpt,
  Widget? excerptWidget,
  Widget? status,
  double mobileHorizontalInset = 0,
  required List<ContextualAction> actions,
}) async {
  if (actions.isEmpty) return;
  final wide = MediaQuery.sizeOf(context).width >= 900;
  final viewport = MediaQuery.sizeOf(context);
  final sheetWidth = viewport.width >= 600
      ? (viewport.width - 48).clamp(0.0, 640.0).toDouble()
      : (viewport.width - mobileHorizontalInset * 2)
          .clamp(0.0, viewport.width)
          .toDouble();
  final sheetHeight = (viewport.height * 0.8).clamp(0.0, 640.0).toDouble();
  final selected = await (wide
      ? showDialog<int>(
          context: context,
          useRootNavigator: true,
          barrierColor:
              Theme.of(context).colorScheme.scrim.withValues(alpha: 0.23),
          builder: (dialogContext) => _ActionDialog(
            title: title,
            excerpt: excerpt,
            excerptWidget: excerptWidget,
            status: status,
            actions: actions,
          ),
        )
      : showModalBottomSheet<int>(
          context: context,
          useRootNavigator: true,
          constraints: BoxConstraints(
            minWidth: sheetWidth,
            maxWidth: sheetWidth,
            maxHeight: sheetHeight,
          ),
          useSafeArea: true,
          showDragHandle: mobileHorizontalInset == 0,
          isScrollControlled: true,
          barrierColor:
              Theme.of(context).colorScheme.scrim.withValues(alpha: 0.23),
          backgroundColor: mobileHorizontalInset > 0
              ? Colors.transparent
              : chatActionSurfaceColor(Theme.of(context).colorScheme),
          shape: RoundedRectangleBorder(
            borderRadius: mobileHorizontalInset > 0
                ? BorderRadius.circular(28)
                : const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          clipBehavior: Clip.antiAlias,
          builder: (sheetContext) => mobileHorizontalInset > 0
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Material(
                    color: chatActionSurfaceColor(
                      Theme.of(sheetContext).colorScheme,
                    ),
                    borderRadius: BorderRadius.circular(28),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 8),
                        Container(
                          width: 32,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Theme.of(sheetContext)
                                .colorScheme
                                .onSurfaceVariant
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        Flexible(
                          child: _ActionList(
                            title: title,
                            excerpt: excerpt,
                            excerptWidget: excerptWidget,
                            status: status,
                            actions: actions,
                            onSelected: (index) =>
                                Navigator.of(sheetContext).pop(index),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : _ActionList(
                  title: title,
                  excerpt: excerpt,
                  excerptWidget: excerptWidget,
                  status: status,
                  actions: actions,
                  onSelected: (index) => Navigator.of(sheetContext).pop(index),
                ),
        ));
  if (selected != null && context.mounted) actions[selected].onPressed();
}

class _ActionDialog extends StatelessWidget {
  const _ActionDialog({
    required this.title,
    this.excerpt,
    this.excerptWidget,
    this.status,
    required this.actions,
  });

  final String title;
  final String? excerpt;
  final Widget? excerptWidget;
  final Widget? status;
  final List<ContextualAction> actions;

  @override
  Widget build(BuildContext context) => Align(
        child: SizedBox(
          width: 448,
          child: Dialog(
            insetPadding: EdgeInsets.zero,
            constraints: const BoxConstraints(maxWidth: 448, maxHeight: 640),
            backgroundColor:
                chatActionSurfaceColor(Theme.of(context).colorScheme),
            surfaceTintColor: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            child: _ActionList(
              title: title,
              excerpt: excerpt,
              excerptWidget: excerptWidget,
              status: status,
              actions: actions,
              onSelected: (index) => Navigator.of(context).pop(index),
            ),
          ),
        ),
      );
}

class _ActionList extends StatelessWidget {
  const _ActionList({
    required this.title,
    this.excerpt,
    this.excerptWidget,
    this.status,
    required this.actions,
    required this.onSelected,
  });

  final String title;
  final String? excerpt;
  final Widget? excerptWidget;
  final Widget? status;
  final List<ContextualAction> actions;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final firstDestructive = actions.indexWhere((action) => action.destructive);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: AppLocalizations.of(context)!.actionClose,
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: status,
            ),
          if (excerptWidget != null ||
              (excerpt != null && excerpt!.trim().isNotEmpty)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: excerptWidget ??
                  Text(
                    excerpt!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
            ),
          ],
          for (var index = 0; index < actions.length; index++) ...[
            if (index == firstDestructive && index > 0)
              const Divider(height: 1),
            _ActionButton(
              action: actions[index],
              onPressed: () => onSelected(index),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.action, required this.onPressed});

  final ContextualAction action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = action.destructive
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.onSurface;
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: color,
        iconColor: color,
        minimumSize: const Size(0, 56),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        alignment: AlignmentDirectional.centerStart,
      ),
      onPressed: onPressed,
      child: Row(
        children: [
          Icon(action.icon, size: 24),
          const SizedBox(width: 16),
          Expanded(child: ConstrainedText(action.label, maxLines: 2)),
        ],
      ),
    );
  }
}
