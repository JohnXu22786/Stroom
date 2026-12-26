// Adapted for Stroom from dsh-Go's stream_row.dart (see THIRD_PARTY_NOTICES.md).
import 'package:flutter/material.dart';

/// Signals a deliberate reveal, distinct from streamed content growth.
class ProcessExpansionNotification extends Notification {}

/// An explicit identifier keeps expansion state separate from any scroll
/// offsets stored by the Markdown lists nested inside this row.
class ProcessKey extends ValueKey<Object> {
  const ProcessKey(super.value);
}

/// Committing a live answer can replace the list item. Preserve deliberate
/// opens across that replacement using the message and row's storage key.
mixin ProcessExpansion<T extends StatefulWidget> on State<T> {
  bool expanded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.key is ProcessKey) {
      expanded = PageStorage.maybeOf(context)
              ?.readState(context, identifier: widget.key) ==
          true;
    }
  }

  void toggleExpansion() => setState(() => saveExpansion(!expanded));

  void saveExpansion(bool value) {
    expanded = value;
    if (widget.key is ProcessKey) {
      PageStorage.maybeOf(context)
          ?.writeState(context, expanded, identifier: widget.key);
    }
  }
}

/// Thoughts fade at the reading edge. Tool previews use an ellipsis.
/// Both are static with full details available by expanding.
class _Preview extends StatelessWidget {
  const _Preview(this.text, this.style, this.ellipsis);
  final bool ellipsis;
  final String text;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final direction = Directionality.of(context);
        final line = Text(text,
            style: style,
            maxLines: 1,
            softWrap: false,
            overflow: ellipsis ? TextOverflow.ellipsis : TextOverflow.clip);
        if (ellipsis || box.maxWidth <= 0 || !box.hasBoundedWidth) return line;
        final painter = TextPainter(
            text: TextSpan(
                text: text,
                style: DefaultTextStyle.of(context).style.merge(style)),
            textDirection: direction,
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1)
          ..layout(maxWidth: box.maxWidth);
        final overflow = painter.didExceedMaxLines;
        painter.dispose();
        if (!overflow) return line;
        return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => LinearGradient(
                    begin: AlignmentDirectional.centerStart,
                    end: AlignmentDirectional.centerEnd,
                    colors: const [Colors.black, Colors.transparent],
                    stops: [(1 - 40 / box.maxWidth).clamp(0, 1), 1])
                .createShader(rect, textDirection: direction),
            child: SizedBox(width: box.maxWidth, child: line));
      });
}

class ProcessRow extends StatelessWidget {
  const ProcessRow(
      {super.key,
      required this.label,
      required this.icon,
      required this.expanded,
      required this.onToggle,
      required this.child,
      this.preview = '',
      this.error = false,
      this.ellipsis = false,
      this.badge});
  final String label, preview;
  final Widget icon, child;
  final Widget? badge;
  final bool expanded, error, ellipsis;
  final VoidCallback? onToggle;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = error ? cs.error : cs.onSurfaceVariant;
    final style = TextStyle(fontSize: 14, height: 1.3, color: color);
    final accent = error ? cs.error : cs.primary;
    final lead = Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          color: accent.withValues(alpha: .09),
          borderRadius: BorderRadius.circular(7)),
      child:
          IconTheme(data: IconThemeData(size: 16, color: accent), child: icon),
    );
    final header = Row(children: [
      lead,
      const SizedBox(width: 8),
      Expanded(child: _title(style, color)),
      if (badge != null)
        ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 75), child: badge!),
      if (onToggle != null)
        Icon(expanded ? Icons.expand_less : Icons.expand_more,
            size: 16, color: color),
    ]);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: onToggle != null,
          expanded: onToggle == null ? null : expanded,
          child: InkWell(
            onTap: onToggle == null
                ? null
                : () {
                    if (!expanded)
                      ProcessExpansionNotification().dispatch(context);
                    onToggle!();
                  },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: header),
          ),
        ),
        ProcessReveal(
          expanded: expanded,
          child: Container(
            margin:
                const EdgeInsetsDirectional.only(start: 11, top: 4, bottom: 4),
            padding: const EdgeInsetsDirectional.only(start: 20),
            decoration: BoxDecoration(
                border: BorderDirectional(
                    start: BorderSide(color: cs.outlineVariant))),
            child: child,
          ),
        ),
      ],
    );
  }

  Widget _title(TextStyle style, Color color) {
    if (expanded) return Text(label, style: style);
    if (preview.isEmpty) return _Preview(label, style, ellipsis);
    return LayoutBuilder(builder: (context, box) {
      const gap = 15.0;
      if (box.maxWidth < gap) return _Preview(label, style, ellipsis);
      return Row(children: [
        ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth - gap),
            child: _Preview(label, style, ellipsis)),
        Container(
            margin: const EdgeInsets.symmetric(horizontal: 6),
            width: 3,
            height: 3,
            decoration: BoxDecoration(
                shape: BoxShape.circle, color: color.withValues(alpha: .55))),
        Expanded(
            child: _Preview(
                preview,
                TextStyle(
                    color: color.withValues(alpha: .78),
                    fontSize: 13,
                    height: 1.3),
                ellipsis)),
      ]);
    });
  }
}

/// Keep the body mounted through the fade. For a turn finishing on-screen,
/// shrink its original rows as the summary takes their place (dsh-Go).
class ProcessReveal extends StatelessWidget {
  const ProcessReveal(
      {super.key,
      required this.expanded,
      required this.child,
      this.settle = false,
      this.summary});
  final bool expanded, settle;
  final Widget child;
  final Widget? summary;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
      tween: Tween(
          begin: expanded || (settle && !reduceMotion) ? 1.0 : 0.0,
          end: expanded ? 1.0 : 0.0),
      curve: Curves.easeInOutCubic,
      builder: (context, factor, _) {
        if (!expanded && factor == 0) return summary ?? const SizedBox.shrink();
        Widget reveal(double height, double opacity, Widget content) =>
            ClipRect(
                child: Align(
                    alignment: AlignmentDirectional.topStart,
                    heightFactor: height,
                    child: Opacity(opacity: opacity, child: content)));
        final body = reveal(
            factor,
            const Interval(.3, 1, curve: Curves.easeOut).transform(factor),
            child);
        if (summary == null) {
          return IgnorePointer(ignoring: !expanded, child: body);
        }
        return IgnorePointer(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [reveal(1 - factor, 1 - factor, summary!), body]));
      },
    );
  }
}
