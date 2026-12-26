import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:flutter/gestures.dart' show LongPressGestureRecognizer;
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:stroom/l10n/app_localizations.dart';

import 'package:markdown_widget/markdown_widget.dart' show MarkdownWidget;
import 'package:stroom/widgets/markdown_extensions.dart'
    show buildMarkdownConfig, markdownGenerator;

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
                        child: isAi
                            ? MarkdownWidget(
                                data: text,
                                selectable: true,
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                config: buildMarkdownConfig(
                                    isDark: Theme.of(context).brightness ==
                                        Brightness.dark),
                                markdownGenerator: markdownGenerator,
                              )
                            : SelectableText(text)),
                  ],
                )),
              ),
            ));
  }

  /// Let touch long press open the same sheet as More before the inner
  /// Markdown SelectionArea starts its own selection. Mouse drag still selects.
  Widget replyTarget(BuildContext context, Widget child) => RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: !_hasActions
          ? const {}
          : {
              LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                    duration: const Duration(milliseconds: 450)),
                (gesture) => gesture.onLongPress = () => openMenu(context),
              )
            },
      child: child);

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
    final action = await showModalBottomSheet<VoidCallback>(
        context: context,
        constraints: modalBottomSheetWidthConstraints(context),
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheet) {
          final theme = Theme.of(sheet);
          final colors = theme.colorScheme;
          Widget item(IconData icon, String label, VoidCallback action,
              {bool destructive = false}) {
            final color = destructive ? colors.error : colors.onSurface;
            return TextButton(
                style: TextButton.styleFrom(
                    foregroundColor: color,
                    iconColor: color,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14))),
                onPressed: () => Navigator.pop(sheet, action),
                child: Row(children: [
                  Icon(icon, size: 20),
                  const SizedBox(width: 12),
                  Expanded(child: ConstrainedText(label, maxLines: 1)),
                ]));
          }

          Widget group(List<Widget> children) => Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Material(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(16),
                  child: Column(
                      mainAxisSize: MainAxisSize.min, children: children)));
          final primary = [
            if (text.isNotEmpty) ...[
              item(Icons.copy, l.chatCopy, () {
                onCopy();
                if (isAi)
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
                      content: Text(l.chatCopied),
                      duration: const Duration(seconds: 1)));
              }),
              item(Icons.text_fields, l.chatSelectText,
                  () => _selectText(context)),
              if (isAi && onSave != null)
                item(Icons.save_outlined, l.actionSave, onSave!),
            ],
          ];
          return ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight:
                      (MediaQuery.sizeOf(sheet).height * .8).clamp(0, 640)),
              child: SafeArea(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(children: [
                              Expanded(
                                  child: Text(
                                      timestamp ?? l.assistantMoreActions,
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                              color: colors.onSurfaceVariant))),
                              const CloseButton(),
                            ]),
                            if (text.isNotEmpty)
                              _excerpt(
                                  text,
                                  theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant)),
                            if (primary.isNotEmpty) group(primary),
                            if (onRetryOrEdit != null)
                              group([
                                item(
                                    isAi ? Icons.refresh : Icons.edit_outlined,
                                    isAi ? l.actionRetry : l.actionEdit,
                                    onRetryOrEdit!)
                              ]),
                            if (onDelete != null ||
                                showRawData ||
                                showJsonInspection)
                              group([
                                if (isAi && showRawData)
                                  item(Icons.data_exploration,
                                      l.chatViewResponseData, onViewRawData!),
                                if (isAi && showJsonInspection)
                                  item(Icons.code, l.chatInspectJson,
                                      onJsonInspection!),
                                if (onDelete != null) ...[
                                  if (primary.isNotEmpty ||
                                      onRetryOrEdit != null ||
                                      showRawData ||
                                      showJsonInspection)
                                    const Divider(height: 1),
                                  item(Icons.delete_outline, l.actionDelete,
                                      onDelete!,
                                      destructive: true),
                                ],
                              ]),
                          ]))));
        });
    if (context.mounted) action?.call();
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
                child: child,
              ),
            ),
          );
        })));
  }
}
