// Adapted from dsh-Go c7a17b1 (AGPL-3.0), see NOTICE.md.
// Formulas in replies, drawn by gpt_markdown's own maths engine
// (val_latex_flutter) with chat typography, and a quiet fallback.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:val_latex_flutter/val_latex_flutter.dart';

import 'package:stroom/widgets/science/scientific_diagram.dart';
import 'package:stroom/l10n/app_localizations.dart';

import 'preview.dart';
import 'source_selection.dart';

/// Inline formulas use a small optical correction to match chat text.
const inlineMathScale = 1.2;

/// Display formulas need more presence at their own line size.
const displayMathScale = 1.5;

/// Formulas in [MarkdownBody]: the gpt_markdown builders and the views they
/// return. Static, so the builders are the same function on every build
/// (gpt_markdown compares configuration by identity).
abstract final class MarkdownMath {
  /// `$…$` / `\(…\)`: text style (small fractions, limits beside the
  /// operator), on the baseline of the sentence, at its size and colour.
  static InlineSpan inline(InlineLatexBuildDetails details) =>
      details.asWidgetSpan(_interactive(details.tex, details.style, false));

  /// `$$…$$` / `\[…\]`: display style, centred in the column; wider than the
  /// column, it starts at the left edge and scrolls sideways.
  static final _drawing = RegExp(
    r'\\(?:begin\{(?:tikzpicture|axis|document)\}|chemfig|documentclass|usepackage|draw|addplot)',
  );
  static bool isDrawing(String tex) => _drawing.hasMatch(tex);

  static Widget block(BlockLatexBuildDetails details) => isDrawing(details.tex)
      ? sourceAtom(
          ScientificDiagram(
            language: 'latex',
            source: details.tex,
            streaming: false,
          ),
          tex: details.tex,
          isDisplayFormula: true,
        )
      : _interactive(details.tex, details.style, true);

  static Widget _interactive(String tex, TextStyle style, bool display) =>
      sourceAtom(
        zoomable(tex, style, display),
        tex: tex,
        isDisplayFormula: display,
      );

  static Widget zoomable(String tex, TextStyle style, bool display) => Builder(
        builder: (context) => Semantics(
          button: true,
          label: AppLocalizations.of(context)!.htmlFullscreen,
          child: InkWell(
            onTap: () => previewContent(
              context,
              (_) => MathFormula(
                tex: tex,
                style: style.copyWith(fontSize: 24),
                display: true,
                preview: true,
              ),
            ),
            child: MathFormula(tex: tex, style: style, display: display),
          ),
        ),
      );
}

/// One formula, or — when it does not parse — its source, muted.
class MathFormula extends StatelessWidget {
  const MathFormula({
    super.key,
    required this.tex,
    required this.style,
    this.display = false,
    this.preview = false,
  });
  final bool preview;

  final String tex;

  /// The text around it (size, colour, weight).
  final TextStyle style;
  final bool display;

  @override
  Widget build(BuildContext context) {
    final fontSize = style.fontSize ?? 16;
    final color = style.color ?? Theme.of(context).colorScheme.onSurface;
    final inherited = DefaultTextStyle.of(context).style;
    final textFallback = <String>[
      if (style.fontFamily != null) style.fontFamily!,
      if (style.fontFamilyFallback != null) ...style.fontFamilyFallback!,
      if (inherited.fontFamily != null) inherited.fontFamily!,
      if (inherited.fontFamilyFallback != null)
        ...inherited.fontFamilyFallback!,
    ];
    // A formula in a heading is set bold, like the words around it.
    final bold = (style.fontWeight?.value ?? 400) >= 600;
    final scale = display && !preview ? displayMathScale : inlineMathScale;
    Widget math = Math.tex(
      bold ? '\\boldsymbol{$tex}' : tex,
      displayMode: display,
      // Never Math's own full-width block: its width test is a LayoutBuilder,
      // which cannot answer the intrinsic sizes a table cell asks for.
      block: false,
      wrap: false,
      overflow: MathOverflow.visible,
      textStyle: TextStyle(fontSize: fontSize * scale, color: color),
      textFonts: MathTextFonts.latinModern.withFallback(textFallback),
      // A closed formula is complete: an unfinished group is an error here,
      // shown as source rather than half-drawn.
      parseOptions: const ParseOptions(strict: Strict.ignore, streaming: false),
      onError: (context, _) =>
          MathSource(source: tex, style: style, display: display),
    );
    if (!display) {
      // The horizontal viewport accepts drags only for oversized expressions.
      math = _InlineBaseline(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: math,
        ),
      );
    }
    if (display && !preview) {
      // Centred when it fits; wider than the column, the scroll view takes
      // the column's width and the formula starts at its left edge.
      math = _BottomBaseline(
        child: Center(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: math,
          ),
        ),
      );
      // Same breathing room above and below as a paragraph line gives its
      // text, so a block formula sits in the rhythm of the prose.
      math = Padding(
        padding: EdgeInsets.symmetric(vertical: fontSize * 0.25),
        child: math,
      );
    }
    return math;
  }
}

/// A formula's TeX source in a muted monospace: what a formula that does not
/// parse shows, and what a display formula shows while it is still
/// streaming in.
class MathSource extends StatelessWidget {
  const MathSource({
    super.key,
    required this.source,
    required this.style,
    this.display = true,
    this.trailing,
  });

  final String source;
  final TextStyle style;
  final bool display;

  /// After the source (the streaming cursor while the formula arrives).
  final InlineSpan? trailing;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final mono = TextStyle(
      fontFamily: 'monospace',
      fontSize: (style.fontSize ?? 16) * 0.875,
      color: muted,
      height: display ? 1.55 : 1.3,
    );
    final text = Text.rich(
      TextSpan(
        text: source.trim(),
        children: trailing == null ? null : [trailing!],
      ),
      style: mono,
    );
    if (!display) return text;
    // Wrapped, not scrolled: the point is to read what has arrived.
    return Padding(
      padding: EdgeInsets.symmetric(vertical: (style.fontSize ?? 16) * 0.25),
      child: text,
    );
  }
}

/// A display formula's baseline is its bottom edge. Said explicitly because
/// a block formula inside a table cell is measured "dry" (without layout),
/// and the scroll view inside cannot report a dry baseline of its own.
class _BottomBaseline extends SingleChildRenderObjectWidget {
  const _BottomBaseline({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBottomBaseline();
}

class _RenderBottomBaseline extends RenderProxyBox {
  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) =>
      getDryLayout(constraints).height;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => size.height;
}

class _InlineBaseline extends SingleChildRenderObjectWidget {
  const _InlineBaseline({required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderInlineBaseline();
}

class _RenderInlineBaseline extends RenderProxyBox {
  // ScrollView does not implement dry baselines. Intrinsic table probes
  // must not force it to lay out. Actual layout uses the child's baseline.
  @override
  double computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) =>
      getDryLayout(constraints).height;
}
