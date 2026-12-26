import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:stroom/l10n/app_localizations.dart';

import 'action_button.dart';

/// Action button row for chat messages (copy, save, retry/edit, raw data
/// view, JSON inspection, delete).
///
/// Builds children dynamically to avoid orphaned [SizedBox] spacers when
/// conditional buttons are hidden. Ensures consistent 2px gaps between
/// all consecutive visible buttons.
class MessageActionRow extends StatelessWidget {
  const MessageActionRow({
    super.key,
    required this.messageText,
    required this.isAi,
    required this.showRawData,
    required this.showJsonInspection,
    required this.onCopy,
    required this.onRetryOrEdit,
    this.onSave,
    this.onViewRawData,
    this.onJsonInspection,
    required this.onDelete,
  });

  /// Text content to copy.
  final String messageText;

  /// Whether this is an AI message (shows Retry instead of Edit).
  final bool isAi;

  /// Whether the raw data (查看请求数据/查看响应数据) button is visible.
  final bool showRawData;

  /// Whether the JSON inspection (developer mode) button is visible.
  final bool showJsonInspection;

  /// Called when the copy button is pressed.
  final VoidCallback onCopy;

  /// Called when the retry (AI) or edit (user) button is pressed.
  final VoidCallback? onRetryOrEdit;

  /// Called when the save button is pressed. When non-null, it is shown in the
  /// second position (AI messages only).
  final VoidCallback? onSave;

  /// Called when the raw data button is pressed. Ignored when [showRawData] is
  /// false.
  final VoidCallback? onViewRawData;

  /// Called when the JSON inspection button is pressed. Ignored when
  /// [showJsonInspection] is false.
  final VoidCallback? onJsonInspection;

  /// Called when the delete button is pressed.
  final VoidCallback onDelete;

  static const double _spacerWidth = 2;

  @override
  Widget build(BuildContext context) {
    // Assert that callbacks are provided when their corresponding buttons are
    // visible. This catches misconfigured callers at development time.
    assert(
      !showRawData || onViewRawData != null,
      'onViewRawData must be provided when showRawData is true',
    );
    assert(
      !showJsonInspection || onJsonInspection != null,
      'onJsonInspection must be provided when showJsonInspection is true',
    );

    // Build children dynamically so SizedBox spacers only appear between
    // consecutive visible buttons. This avoids orphaned spacers that create
    // uneven gaps when conditional buttons are hidden.
    final children = <Widget>[
      // [1] Copy — always visible
      ActionButton(
        icon: Icons.copy,
        tooltip: AppLocalizations.of(context)!.chatCopy,
        onPressed: onCopy,
      ),
    ];

    // [2] Save — AI messages only, shown when a callback is provided.
    if (isAi && onSave != null) {
      children.add(const SizedBox(width: _spacerWidth));
      children.add(
        ActionButton(
          icon: Icons.save_outlined,
          tooltip: AppLocalizations.of(context)!.actionSave,
          onPressed: onSave!,
        ),
      );
    }

    // [3] Retry (AI) / Edit (user) — hidden for archived search results
    if (onRetryOrEdit != null) {
      children.add(const SizedBox(width: _spacerWidth));
      children.add(
        ActionButton(
          icon: isAi ? Icons.refresh : Icons.edit_outlined,
          tooltip: isAi
              ? AppLocalizations.of(context)!.actionRetry
              : AppLocalizations.of(context)!.actionEdit,
          onPressed: onRetryOrEdit!,
        ),
      );
    }

    // [4] Raw data (查看请求数据 / 查看响应数据) — conditional
    if (showRawData) {
      children.add(const SizedBox(width: _spacerWidth));
      children.add(
        ActionButton(
          icon: Icons.data_exploration,
          tooltip: isAi
              ? AppLocalizations.of(context)!.chatViewResponseData
              : AppLocalizations.of(context)!.chatViewRequestData,
          onPressed: onViewRawData!,
        ),
      );
    }

    // [5] JSON inspection — conditional (developer mode + AI)
    if (showJsonInspection) {
      children.add(const SizedBox(width: _spacerWidth));
      children.add(
        ActionButton(
          icon: Icons.code,
          tooltip: AppLocalizations.of(context)!.chatInspectJson,
          onPressed: onJsonInspection!,
        ),
      );
    }

    // [6] Delete — always visible
    children.add(const SizedBox(width: _spacerWidth));
    children.add(
      ActionButton(
        icon: Icons.delete_outline,
        destructive: true,
        tooltip: AppLocalizations.of(context)!.actionDelete,
        onPressed: onDelete,
      ),
    );

    return LayoutBuilder(builder: (context, box) {
      final commands = children.whereType<ActionButton>().toList();
      if (box.maxWidth <
          commands.length * 36 + (commands.length - 1) * _spacerWidth) {
        return Wrap(spacing: _spacerWidth, children: commands);
      }
      return Row(mainAxisSize: MainAxisSize.min, children: children);
    });
  }
}

/// Sent messages have no persistent footer. Use the same commands as the
/// action row, with edit omitted when reading archived conversations.
class UserMessageMenu extends StatelessWidget {
  const UserMessageMenu(
      {super.key,
      required this.timestamp,
      required this.actions,
      required this.child});
  final String timestamp;
  final MessageActionRow actions;
  final Widget child;

  // Like dsh-Go, keep long press available for the message menu even on
  // highlighted search results. Selection has its own scrollable surface.
  void _selectText(BuildContext context) {
    if (!context.mounted) return;
    showModalBottomSheet<void>(
        context: context,
        constraints: modalBottomSheetWidthConstraints(context),
        useSafeArea: true,
        isScrollControlled: true,
        builder: (context) => ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight:
                      (MediaQuery.sizeOf(context).height * .8).clamp(0, 640)),
              child: SafeArea(
                child: SingleChildScrollView(
                    child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const SizedBox(width: 16),
                      Expanded(
                          child: ConstrainedText(
                              AppLocalizations.of(context)!.chatSelectText,
                              maxLines: 1,
                              style: Theme.of(context).textTheme.titleMedium)),
                      const CloseButton(),
                    ]),
                    Padding(
                        padding: const EdgeInsets.all(16),
                        child: SelectableText(actions.messageText)),
                  ],
                )),
              ),
            ));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final hasText = actions.messageText.trim().isNotEmpty;
    Widget item(IconData icon, String label, VoidCallback action,
            {bool destructive = false, bool autofocus = false}) =>
        MenuItemButton(
          autofocus: autofocus,
          style: destructive
              ? MenuItemButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                  iconColor: theme.colorScheme.error)
              : null,
          leadingIcon: Icon(icon, size: 18),
          onPressed: action,
          child: ConstrainedText(label, maxLines: 1),
        );
    return MenuAnchor(
      crossAxisUnconstrained: false,
      style: StroomMenuStyle.dropdownMenu(theme.colorScheme),
      menuChildren: [
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(timestamp,
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
        if (hasText) ...[
          item(Icons.copy, l.chatCopy, actions.onCopy, autofocus: true),
          item(Icons.text_fields, l.chatSelectText, () => _selectText(context)),
        ],
        if (actions.onRetryOrEdit != null)
          item(Icons.edit_outlined, l.actionEdit, actions.onRetryOrEdit!,
              autofocus: !hasText),
        if (hasText || actions.onRetryOrEdit != null) const Divider(height: 1),
        item(Icons.delete_outline, l.actionDelete, actions.onDelete,
            destructive: true,
            autofocus: !hasText && actions.onRetryOrEdit == null),
      ],
      builder: (context, menu, child) {
        void open() => menu.open();
        final shortcuts = CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.contextMenu): open,
              const SingleActivator(LogicalKeyboardKey.f10, shift: true): open,
              const SingleActivator(LogicalKeyboardKey.enter): open,
              const SingleActivator(LogicalKeyboardKey.space): open,
            },
            child: Focus(child: Builder(builder: (context) {
              final focused = Focus.of(context).hasPrimaryFocus;
              return Semantics(
                key: const ValueKey('message-actions-focus'),
                hint: l.assistantMoreActions,
                onTap: open,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPress: open,
                  onSecondaryTap: open,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: focused
                            ? Border.all(
                                color: theme.colorScheme.primary, width: 2)
                            : null),
                    child: child,
                  ),
                ),
              );
            })));
        // MenuAnchor is an overlay, so the nested chat navigator needs an
        // explicit back handler while it is open.
        return PopScope(
          canPop: !menu.isOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && menu.isOpen) menu.close();
          },
          child: shortcuts,
        );
      },
      child: child,
    );
  }
}
