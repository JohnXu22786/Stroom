import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:stroom/l10n/app_localizations.dart';

import 'action_button.dart';

/// Copy, save and retry stay inline. As in dsh-Go, the last reply button
/// opens the message menu. Stroom keeps its diagnostics and delete there.
class MessageActionRow extends StatelessWidget {
  const MessageActionRow({
    super.key,
    required this.messageText,
    this.readText,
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

  /// Stored message snapshot.
  final String messageText;

  /// Read on demand because streaming deltas do not rebuild the footer.
  final ValueGetter<String>? readText;

  String get _currentText => readText?.call() ?? messageText;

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

    final l = AppLocalizations.of(context)!;
    final commands = <Widget>[
      ActionButton(icon: Icons.copy, tooltip: l.chatCopy, onPressed: onCopy),
      if (isAi && onSave != null)
        ActionButton(
            icon: Icons.save_outlined,
            tooltip: l.actionSave,
            onPressed: onSave!),
      if (onRetryOrEdit != null)
        ActionButton(
            icon: isAi ? Icons.refresh : Icons.edit_outlined,
            tooltip: isAi ? l.actionRetry : l.actionEdit,
            onPressed: onRetryOrEdit!),
      if (isAi)
        _buildMenu(context)
      else ...[
        if (showRawData)
          ActionButton(
              icon: Icons.data_exploration,
              tooltip: l.chatViewRequestData,
              onPressed: onViewRawData!),
        ActionButton(
            icon: Icons.delete_outline,
            destructive: true,
            tooltip: l.actionDelete,
            onPressed: onDelete),
      ]
    ];

    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth <
          commands.length * 36 + (commands.length - 1) * _spacerWidth) {
        return Wrap(spacing: _spacerWidth, children: commands);
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, command) in commands.indexed) ...[
          if (i != 0) const SizedBox(width: _spacerWidth),
          command,
        ],
      ]);
    });
  }

  // Like dsh-Go, keep long press available for the message menu even on
  // highlighted search results. Selection has its own scrollable surface.
  void _selectText(BuildContext context) {
    if (!context.mounted) return;
    final text = _currentText;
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
                        child: SelectableText(text)),
                  ],
                )),
              ),
            ));
  }

  Widget _buildMenu(BuildContext context, {String? timestamp, Widget? child}) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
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
        Builder(builder: (_) {
          final hasText = _currentText.trim().isNotEmpty;
          final deleteOnly = !hasText &&
              (isAi
                  ? !showRawData && !showJsonInspection
                  : onRetryOrEdit == null);
          return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (timestamp != null)
                  Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      child: Text(timestamp,
                          style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant))),
                if (!isAi && hasText)
                  item(Icons.copy, l.chatCopy, onCopy, autofocus: true),
                if (hasText)
                  item(Icons.text_fields, l.chatSelectText,
                      () => _selectText(context),
                      autofocus: isAi),
                if (!isAi && onRetryOrEdit != null)
                  item(Icons.edit_outlined, l.actionEdit, onRetryOrEdit!,
                      autofocus: !hasText),
                if (isAi && showRawData)
                  item(Icons.data_exploration, l.chatViewResponseData,
                      onViewRawData!,
                      autofocus: !hasText),
                if (isAi && showJsonInspection)
                  item(Icons.code, l.chatInspectJson, onJsonInspection!,
                      autofocus: !hasText && !showRawData),
                if (!deleteOnly) const Divider(height: 1),
                item(Icons.delete_outline, l.actionDelete, onDelete,
                    destructive: true, autofocus: deleteOnly),
              ]);
        }),
      ],
      builder: (context, menu, child) {
        void open() => menu.open();
        final trigger = isAi
            ? ActionButton(
                icon: Icons.more_horiz,
                tooltip: l.assistantMoreActions,
                onPressed: menu.isOpen ? menu.close : open,
              )
            : CallbackShortcuts(
                bindings: {
                    const SingleActivator(LogicalKeyboardKey.contextMenu): open,
                    const SingleActivator(LogicalKeyboardKey.f10, shift: true):
                        open,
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
          child: trigger,
        );
      },
      child: child,
    );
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

  @override
  Widget build(BuildContext context) =>
      actions._buildMenu(context, timestamp: timestamp, child: child);
}
