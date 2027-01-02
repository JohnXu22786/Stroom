import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stroom/feedback/stroom_feedback.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/contextual_action_menu.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:stroom/l10n/app_localizations.dart';

import '../render/chat_markdown.dart';
import '../render/preview.dart';
import 'action_button.dart';

/// Copy, retry on the latest reply and More, as in dsh-Go's message_actions.
/// The sheet keeps Stroom's save command, diagnostics and deletion.
class MessageActionRow extends StatelessWidget {
  const MessageActionRow({
    super.key,
    required this.messageText,
    this.readText,
    this.hasSegmentText = false,
    this.inlineRetry = true,
    this.trailing,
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

  /// Live and restored text blocks may be absent from the stored snapshot.
  /// Avoid materializing the reply from its deltas just to show the buttons.
  final bool hasSegmentText;
  final bool inlineRetry;
  final Widget? trailing;

  String get _currentText => readText?.call() ?? messageText;

  bool get _hasText => hasSegmentText || messageText.trim().isNotEmpty;
  bool get _hasActions =>
      _hasText ||
      onDelete != null ||
      onRetryOrEdit != null ||
      (isAi && (showRawData || showJsonInspection));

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

  /// Save Markdown is grouped with text actions in the reply sheet.
  final VoidCallback? onSave;

  /// Called when the raw data button is pressed. Ignored when [showRawData] is
  /// false.
  final VoidCallback? onViewRawData;

  /// Called when the JSON inspection button is pressed. Ignored when
  /// [showJsonInspection] is false.
  final VoidCallback? onJsonInspection;

  /// Called when the delete button is pressed.
  final VoidCallback? onDelete;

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
      if (_hasText)
        ActionButton(
            icon: Icons.copy,
            tooltip: l.chatCopy,
            copiedTooltip: isAi ? l.chatCopied : null,
            onPressed: onCopy),
      if (onRetryOrEdit != null && (!isAi || inlineRetry))
        ActionButton(
            icon: isAi ? Icons.refresh : Icons.edit_outlined,
            tooltip: isAi ? l.actionRetry : l.actionEdit,
            onPressed: onRetryOrEdit!),
      if (isAi) ...[
        if (_hasActions)
          ActionButton(
              icon: Icons.more_horiz,
              tooltip: l.assistantMoreActions,
              onPressed: () => openMenu(context))
      ] else ...[
        if (showRawData)
          ActionButton(
              icon: Icons.data_exploration,
              tooltip: l.chatViewRequestData,
              onPressed: onViewRawData!),
        if (onDelete != null)
          ActionButton(
              icon: Icons.delete_outline,
              destructive: true,
              tooltip: l.actionDelete,
              onPressed: onDelete!),
      ]
    ];

    if (commands.isEmpty) return trailing ?? const SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) {
      final width = commands.length * 36 + (commands.length - 1) * _spacerWidth;
      final buttons = box.maxWidth < width
          ? Wrap(spacing: _spacerWidth, children: commands)
          : Row(mainAxisSize: MainAxisSize.min, children: [
              for (final (i, command) in commands.indexed) ...[
                if (i != 0) const SizedBox(width: _spacerWidth),
                command,
              ],
            ]);
      if (trailing == null) return buttons;
      if (box.maxWidth < width + 96 || !box.hasBoundedWidth) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          buttons,
          Align(alignment: AlignmentDirectional.centerEnd, child: trailing)
        ]);
      }
      return Row(children: [
        buttons,
        const SizedBox(width: 8),
        Expanded(
            child: Align(
                alignment: AlignmentDirectional.centerEnd, child: trailing))
      ]);
    });
  }

  void _selectText(BuildContext context) {
    if (!context.mounted) return;
    final text = _currentText;
    showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        constraints: modalBottomSheetWidthConstraints(context),
        useSafeArea: true,
        isScrollControlled: true,
        clipBehavior: Clip.antiAlias,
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
                      IconButton(
                          tooltip: AppLocalizations.of(context)!.chatCopy,
                          onPressed: () => copySource(context, text),
                          icon: const Icon(Icons.copy)),
                      const CloseButton(),
                    ]),
                    Padding(
                        padding: const EdgeInsets.all(16),
                        child: isAi
                            ? ChatMarkdown(data: text)
                            : SelectableText(text)),
                  ],
                )),
              ),
            ));
  }

  // Like dsh-Go's menuPreview, omit Markdown markers in the excerpt only.
  String _preview(String text) => text
      .replaceAll(RegExp(r'\*\*|__|\x60+'), '')
      .replaceAll(RegExp(r'^[ \t]{0,3}#{1,6}[ \t]+', multiLine: true), '')
      .replaceAll(RegExp(r'\n[ \t\n]*\n'), '\n')
      .trim();

  Widget _excerpt(String source, TextStyle? style) {
    final text = _preview(source);
    Widget render(String value) =>
        Text(value, style: style, maxLines: 3, overflow: TextOverflow.ellipsis);
    if (!text.contains('\n')) return render(text);
    // Flutter only paints an ellipsis on a soft wrap. When the third
    // visible line ends with a newline, mark the omitted paragraph here.
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.localeOf(context),
          maxLines: 3)
        ..layout(maxWidth: box.maxWidth);
      try {
        if (painter.didExceedMaxLines) {
          final line = painter.computeLineMetrics().last;
          if (line.hardBreak) {
            final position = painter.getPositionForOffset(
                Offset(line.left + line.width / 2, line.baseline));
            final end = painter.getLineBoundary(position).end;
            return render('${text.substring(0, end).trimRight()}…');
          }
        }
        return render(text);
      } finally {
        painter.dispose();
      }
    });
  }

  Future<void> openMenu(BuildContext context, {String? timestamp}) async {
    final l = AppLocalizations.of(context)!;
    final text = _currentText.trim();
    HapticFeedback.mediumImpact();
    final actions = <ContextualAction>[
      if (text.isNotEmpty) ...[
        ContextualAction(
            icon: Icons.copy_outlined,
            label: l.chatCopy,
            onPressed: () {
              onCopy();
              if (isAi)
                StroomFeedback.showText(
                  context,
                  l.chatCopied,
                  kind: IslandFeedbackKind.success,
                  duration: const Duration(seconds: 1),
                );
            }),
        ContextualAction(
            icon: Icons.text_fields,
            label: l.chatSelectText,
            onPressed: () => _selectText(context)),
        if (isAi && onSave != null)
          ContextualAction(
              icon: Icons.save_outlined,
              label: l.actionSave,
              onPressed: onSave!),
      ],
      if (onRetryOrEdit != null)
        ContextualAction(
            icon: isAi ? Icons.refresh : Icons.edit_outlined,
            label: isAi ? l.actionRetry : l.actionEdit,
            onPressed: onRetryOrEdit!),
      if (isAi && showRawData)
        ContextualAction(
            icon: Icons.data_exploration,
            label: l.chatViewResponseData,
            onPressed: onViewRawData!),
      if (isAi && showJsonInspection)
        ContextualAction(
            icon: Icons.code,
            label: l.chatInspectJson,
            onPressed: onJsonInspection!),
      if (onDelete != null)
        ContextualAction(
            icon: Icons.delete_outline,
            label: l.actionDelete,
            destructive: true,
            onPressed: onDelete!),
    ];
    await showContextualActionMenu(
      context: context,
      title: timestamp ?? l.assistantMoreActions,
      excerptWidget: text.isEmpty
          ? null
          : _excerpt(
              text,
              Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
      actions: actions,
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
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context)!;
    if (!actions._hasActions) return child ?? const SizedBox.shrink();
    void open() => actions.openMenu(context, timestamp: timestamp);
    if (child == null) {
      return IconButton(
          icon: const Icon(Icons.more_horiz),
          tooltip: l.assistantMoreActions,
          onPressed: open);
    }
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
            onPressed: open,
            tooltip: l.assistantMoreActions,
            icon: const Icon(Icons.more_horiz, size: 18),
            color: theme.colorScheme.onSurfaceVariant,
            visualDensity: VisualDensity.compact),
        Flexible(child: child!),
      ],
    );
    return CallbackShortcuts(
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
                        ? Border.all(color: theme.colorScheme.primary, width: 2)
                        : null),
                child: content,
              ),
            ),
          );
        })));
  }
}
