import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as m;
import 'package:markdown_widget/markdown_widget.dart';
import 'package:flutter_highlight/themes/dracula.dart';

import '../utils/mhchem_syntax.dart';
import 'code_block_source_widget.dart';
import 'html_code_block_widget.dart';
import 'mermaid_render_widget.dart';

import 'constrained_text.dart';

/// Tag used by the LaTeX custom generator.
const _latexTag = 'latex';

/// Scale factor for block/display math (`$$...$$`) relative to the
/// surrounding text size. Only display math is scaled; inline math
/// (`$...$`) keeps the regular text size.
const double _displayMathScaleFactor = 1.3;

/// Char code of '<', the start character of the HTML-like inline syntaxes
/// ([BrSyntax], [USyntax]).
const int _ltCharCode = 0x3C;
const String _brTagPattern = r'</?br\s*/?>';

/// Custom [m.InlineSyntax] that parses HTML line-break tags (`<br>`,
/// `<br/>`, `<br />`, `</br>`) as hard line breaks.
///
/// The `markdown` package's [m.InlineHtmlSyntax] passes inline HTML through
/// as literal text, so without this syntax `<br>` in table cells (and
/// paragraphs) would render as the characters "<br>" instead of a line
/// break. Emitting a `br` element lets `markdown_widget`'s built-in
/// [BrNode] render it as a newline (`\n`).
///
/// Attributed forms (`<br class="x">`) are not matched and keep rendering
/// as literal text — models do not emit them, and keeping the match strict
/// avoids false positives.
class BrSyntax extends m.InlineSyntax {
  BrSyntax()
      : super(
          // Optional leading "/" for </br>, optional whitespace before an
          // optional self-closing "/". Case-insensitive: models also output
          // <BR> or <Br>.
          _brTagPattern,
          startCharacter: _ltCharCode,
          caseSensitive: false,
        );

  @override
  bool onMatch(m.InlineParser parser, Match match) {
    parser.addNode(m.Element.text('br', ''));
    return true;
  }
}

/// Custom [m.InlineSyntax] that parses HTML underline tags (`<u>text</u>`)
/// into a `u` element.
///
/// The `markdown` package's [m.InlineHtmlSyntax] passes inline HTML through
/// as literal text, so without this syntax `<u>下划线文本</u>` would render
/// as the characters "<u>下划线文本</u>" instead of underlined text.
///
/// The inner content is re-parsed with the document's inline syntaxes, so
/// nested markdown (`<u>**加粗**</u>`) keeps rendering inside the
/// underline. Only the plain paired form is matched: attributed
/// (`<u class="x">`) and unclosed tags keep rendering as literal text —
/// models do not emit attributes, and keeping the match strict avoids
/// false positives.
///
/// Known limitation (CommonMark HTML-block rule): an opening `<u>` alone on
/// a line at block start (document start or right after a blank line)
/// begins an HTML block and renders literally. Everywhere else — including
/// `<u>text</u>` at the start of a line, or on a line following paragraph
/// text (an HTML block cannot interrupt a paragraph) — it underlines
/// normally.
class USyntax extends m.InlineSyntax {
  USyntax()
      : super(
          // Case-insensitive: models also output <U> or </U>. The inner
          // group is re-parsed by [m.Document.parseInline] in [onMatch].
          r'<u>([\s\S]*?)</u>',
          startCharacter: _ltCharCode,
          caseSensitive: false,
        );

  @override
  bool onMatch(m.InlineParser parser, Match match) {
    // Parse the inner content with the same inline syntaxes as the rest of
    // the document so markdown inside the underline keeps working.
    final content = match.group(1) ?? '';
    final el = m.Element('u', parser.document.parseInline(content));
    parser.addNode(el);
    return true;
  }
}

/// A [SpanNode] that renders its children with an underline
/// ([TextDecoration.underline]), mirroring how `markdown_widget`'s
/// [DelNode] renders strikethrough for `<del>`.
class UNode extends ElementNode {
  @override
  TextStyle get style => parentStyle?.merge(_defaultUStyle) ?? _defaultUStyle;
}

/// See [UNode].
const _defaultUStyle = TextStyle(decoration: TextDecoration.underline);

/// [SpanNodeGeneratorWithTag] that creates [LatexNode] instances when
/// the markdown parser encounters a LaTeX element.
final SpanNodeGeneratorWithTag latexGenerator = SpanNodeGeneratorWithTag(
  tag: _latexTag,
  generator: (e, config, visitor) =>
      LatexNode(e.attributes, e.textContent, config),
);

/// Parses standalone `$$` display-math blocks before Markdown can interpret
/// their formula lines as separate paragraphs or list items.
class DisplayMathBlockSyntax extends m.BlockSyntax {
  // CommonMark reserves four leading spaces for indented code blocks.
  static final RegExp _delimiter = RegExp(r'^ {0,3}\$\$\s*$');
  static final RegExp _fenceOpening = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');

  @override
  RegExp get pattern => _delimiter;

  @override
  bool canParse(m.BlockParser parser) {
    if (!super.canParse(parser)) return false;
    final search = _findClosingDelimiter(
      parser,
      parser.lines.indexWhere((line) => identical(line, parser.current)),
    );
    return search.closingIndex != null || !search.foundFence;
  }

  @override
  m.Node parse(m.BlockParser parser) {
    final currentIndex = parser.lines.indexWhere(
      (line) => identical(line, parser.current),
    );
    final search = _findClosingDelimiter(parser, currentIndex);
    assert(search.closingIndex != null || !search.foundFence);
    final closingIndex = search.closingIndex;
    parser.advance();
    final content = <String>[];
    final contentEnd = closingIndex ?? parser.lines.length;
    for (var i = currentIndex + 1; i < contentEnd; i++) {
      content.add(parser.current.content);
      parser.advance();
    }

    if (closingIndex == null) {
      final source = parser.lines
          .sublist(currentIndex, parser.lines.length)
          .map((line) => line.content)
          .join('\n');
      return m.Element.text('latex', source);
    }
    parser.advance();

    final formula = content.join('\n');
    final element = m.Element.text('latex', '\$\$$formula\$\$');
    element.attributes['content'] = formula;
    element.attributes['isInline'] = 'false';
    return element;
  }

  ({int? closingIndex, bool foundFence}) _findClosingDelimiter(
    m.BlockParser parser,
    int openingIndex,
  ) {
    String? fenceMarker;
    var fenceLength = 0;
    var foundFence = false;
    for (var i = openingIndex + 1; i < parser.lines.length; i++) {
      final line = parser.lines[i].content;
      if (fenceMarker != null) {
        final closingFence = RegExp(
          '^ {0,3}${RegExp.escape(fenceMarker)}{$fenceLength,}[ \\t]*\$',
        );
        if (closingFence.hasMatch(line)) fenceMarker = null;
        continue;
      }

      final fence = _fenceOpening.firstMatch(line);
      if (fence != null &&
          (fence.group(1)![0] != '`' || !fence.group(2)!.contains('`'))) {
        foundFence = true;
        fenceMarker = fence.group(1)![0];
        fenceLength = fence.group(1)!.length;
        continue;
      }
      if (_delimiter.hasMatch(line)) {
        return (closingIndex: i, foundFence: foundFence);
      }
    }
    return (closingIndex: null, foundFence: foundFence);
  }
}

/// [SpanNodeGeneratorWithTag] that creates [UNode] instances when
/// the markdown parser encounters a `u` (underline) element.
final SpanNodeGeneratorWithTag uGenerator = SpanNodeGeneratorWithTag(
  tag: 'u',
  generator: (e, config, visitor) => UNode(),
);

/// Custom [m.InlineSyntax] that parses dollar, parenthesized, bracketed, and
/// common equation-environment math expressions in Markdown text.
///
/// Dollar display syntax (`$$...$$`) is checked before inline dollar syntax.
class LatexSyntax extends m.InlineSyntax {
  /// Matches existing dollar forms and the common LaTeX display/inline
  /// delimiters. Markdown handles code spans and fences before this syntax.
  static const String latexPattern = r'(\$\$(?:(?:\\.)|[^\\])+?\$\$)|'
      r'(\\\((?:(?:\\.)|[^\\])+?\\\))|'
      r'(\\\[(?:(?:\\.)|[^\\])+?\\\])|'
      r'(\\begin\{(equation|align|gather)\}[\s\S]+?\\end\{\5\})|'
      r'(\$(?!\$)(?:(?:\\.)|[^\\$\n])+?\$(?!\$))|'
      // Preserve unmatched math openers as literal text instead of letting
      // Markdown's EscapeSyntax remove their leading backslash.
      r'(\\\()|'
      r'(\\\[)';

  LatexSyntax() : super(latexPattern);

  @override
  bool tryMatch(m.InlineParser parser, [int? startMatchPos]) {
    final position = startMatchPos ?? parser.pos;
    final match = pattern.matchAsPrefix(parser.source, position);
    if (match != null &&
        !_hasEscapedBackslash(parser.source, position) &&
        match[0]!.startsWith(r'$') &&
        !match[0]!.startsWith(r'$$') &&
        _isCrossPairedInlineDollar(parser.source, position, match[0]!)) {
      parser.writeText();
      parser.addNode(m.Text(r'$'));
      parser.consume(1);
      return true;
    }
    return super.tryMatch(parser, startMatchPos);
  }

  @override
  bool onMatch(m.InlineParser parser, Match match) {
    final input = match.input;
    final matchValue = input.substring(match.start, match.end);
    const blockSyntax = r'$$';
    const inlineSyntax = r'$';

    if (_hasEscapedBackslash(input, match.start)) {
      parser.addNode(m.Text(matchValue));
      return true;
    }
    if (matchValue == r'\(' || matchValue == r'\[') {
      parser.addNode(m.Text(matchValue));
      return true;
    }
    String content = '';
    bool isInline = true;

    if (matchValue.startsWith(blockSyntax) &&
        matchValue.endsWith(blockSyntax) &&
        matchValue != blockSyntax) {
      content = matchValue.substring(2, matchValue.length - 2);
      isInline = false;
    } else if (matchValue.startsWith(r'\(') && matchValue.endsWith(r'\)')) {
      content = matchValue.substring(2, matchValue.length - 2);
    } else if (matchValue.startsWith(r'\[') && matchValue.endsWith(r'\]')) {
      content = matchValue.substring(2, matchValue.length - 2);
      isInline = false;
    } else if (matchValue.startsWith(r'\begin{')) {
      content = matchValue;
      isInline = false;
    } else if (matchValue.startsWith(inlineSyntax) &&
        matchValue.endsWith(inlineSyntax) &&
        matchValue != inlineSyntax) {
      content = matchValue.substring(1, matchValue.length - 1);
    }

    final el = m.Element.text(_latexTag, matchValue);
    el.attributes['content'] = content;
    el.attributes['isInline'] = '$isInline';
    parser.addNode(el);
    return true;
  }
}

bool _hasEscapedBackslash(String input, int index) {
  var count = 0;
  for (var i = index - 1; i >= 0 && input[i] == r'\'; i--) {
    count++;
  }
  return count.isOdd;
}

bool _isCrossPairedInlineDollar(String input, int index, String matchValue) {
  if (index == 0) return false;
  final previousDollar = input.lastIndexOf(r'$', index - 1);
  if (previousDollar < 0 || !_hasEscapedBackslash(input, previousDollar)) {
    return false;
  }
  final precedingContent = input.substring(previousDollar + 1, index);
  final formulaContent = matchValue.substring(1, matchValue.length - 1);
  return precedingContent.isNotEmpty &&
      precedingContent.trim() == precedingContent &&
      formulaContent.trimLeft() != formulaContent;
}

String _prepareMathEnvironment(String content) {
  const equationStart = r'\begin{equation}';
  const equationEnd = r'\end{equation}';
  if (content.startsWith(equationStart) && content.endsWith(equationEnd)) {
    return content
        .substring(equationStart.length, content.length - equationEnd.length)
        .trim();
  }
  const alignStart = r'\begin{align}';
  const alignEnd = r'\end{align}';
  if (content.startsWith(alignStart) && content.endsWith(alignEnd)) {
    return r'\begin{aligned}' +
        content.substring(alignStart.length, content.length - alignEnd.length) +
        r'\end{aligned}';
  }
  const gatherStart = r'\begin{gather}';
  const gatherEnd = r'\end{gather}';
  if (content.startsWith(gatherStart) && content.endsWith(gatherEnd)) {
    return r'\begin{gathered}' +
        content.substring(
          gatherStart.length,
          content.length - gatherEnd.length,
        ) +
        r'\end{gathered}';
  }
  return content;
}

/// A [SpanNode] that renders LaTeX math content using [flutter_math_fork].
///
/// Inline math is rendered as an inline [WidgetSpan] with
/// [PlaceholderAlignment.middle]. Display math is rendered
/// centered in a full-width container with vertical margin.
class LatexNode extends SpanNode {
  final Map<String, String> attributes;
  final String textContent;
  final MarkdownConfig config;

  LatexNode(this.attributes, this.textContent, this.config);

  @override
  InlineSpan build() {
    final content = attributes['content'] ?? '';
    final isInline = attributes['isInline'] == 'true';

    final style = parentStyle ?? config.p.textStyle;

    // Empty content → fall back to plain text
    if (content.isEmpty) {
      return TextSpan(style: style, text: textContent);
    }

    // Block/display math (`$$...$$`) is rendered [_displayMathScaleFactor]
    // larger than the surrounding text so it stands out as its own centered
    // line. Scaling the text style's font size scales the whole equation
    // (flutter_math_fork derives every dimension from `fontSize`), and the
    // [WidgetSpan] then grows with it — so the line height of that line
    // changes together with the formula. Inline math (`$...$`) keeps the
    // plain text style.
    final mathTextStyle = isInline
        ? style
        : style.copyWith(
            fontSize: (style.fontSize ?? config.p.textStyle.fontSize ?? 16.0) *
                _displayMathScaleFactor,
          );

    // mhchem (`\ce{...}`, `\pu{...}`) is expanded to plain KaTeX first;
    // flutter_math_fork does not load the mhchem extension.
    final latex = Math.tex(
      preprocessMhchem(_prepareMathEnvironment(content)),
      textStyle: mathTextStyle,
      textScaleFactor: 1,
      mathStyle: MathStyle.text,
      onErrorFallback: (error) {
        return Builder(
          builder: (context) => InkWell(
            onTap: () => showDialog<void>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: ConstrainedText(
                  AppLocalizations.of(dialogContext)!.mathParseError,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                content: SingleChildScrollView(
                  child: SelectableText(error.messageWithType),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: ConstrainedText(
                      AppLocalizations.of(dialogContext)!.mathClose,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            child: Text(textContent, style: style.copyWith(color: Colors.red)),
          ),
        );
      },
    );

    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: isInline
          ? _wrapMathWithHorizontalScroll(latex)
          : Container(
              width: double.infinity,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 8),
              margin: const EdgeInsets.symmetric(vertical: 8),
              child: _wrapMathWithHorizontalScroll(latex),
            ),
    );
  }
}

/// Keeps oversized formulas within their markdown line while allowing them to
/// be explored horizontally, matching the chat renderer's wide-table behavior.
Widget _wrapMathWithHorizontalScroll(Widget child) {
  const defaultBehavior = MaterialScrollBehavior();
  return ScrollConfiguration(
    behavior: defaultBehavior.copyWith(
      dragDevices: {...defaultBehavior.dragDevices, PointerDeviceKind.mouse},
    ),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.hardEdge,
      child: child,
    ),
  );
}

/// A simple loading placeholder shown while a mermaid code block is still
/// being generated during streaming. The markdown parser strips the
/// backtick fences from the code content, so we cannot detect completion
/// by checking for closing backticks. Instead, during streaming the
/// placeholder shows only while the block's fence is still open (detected
/// via [unclosedFenceTail]); blocks whose fence has closed render
/// immediately, and the placeholder shows for the whole stream when the
/// streaming text is unavailable.
class _MermaidLoadingWidget extends StatelessWidget {
  const _MermaidLoadingWidget();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: const Key('mermaid_loading_card'),
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 100),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.5),
          width: 0.5,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(height: 8),
          Text(
            AppLocalizations.of(context)!.markdownGenerating,
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// True when [code] is the code of the block that is currently still being
/// generated: the message must be streaming AND [code] must be the
/// still-open trailing fence (or the streaming text must be unavailable,
/// the legacy whole-stream fallback).
///
/// Shares the fence-completion detection of mermaid/html blocks
/// ([isStreamingMermaidTail]). Mermaid builders supply [mermaidFenceIndex]
/// to distinguish identical blocks by their source order; calls without an
/// index retain the content-based comparison.
bool isCodeBlockStillGenerating({
  required bool isStreaming,
  String? streamingText,
  int? mermaidFenceIndex,
  required String code,
}) {
  return _isCodeBlockStillGenerating(
    isStreaming: isStreaming,
    streamingText: streamingText,
    mermaidFenceIndex: mermaidFenceIndex,
    code: code,
  );
}

bool _isCodeBlockStillGenerating({
  required bool isStreaming,
  String? streamingText,
  int? mermaidFenceIndex,
  int? fenceIndex,
  required String code,
  _MermaidFenceInfo? fenceInfo,
}) {
  if (!isStreaming) return false;
  if (streamingText == null) return true;
  if (streamingText.isEmpty) return false;
  return _isStreamingMermaidTailWithInfo(
    code,
    fenceInfo ?? _unclosedFenceInfo(streamingText),
    mermaidFenceIndex: mermaidFenceIndex,
    fenceIndex: fenceIndex,
  );
}

/// Builds a code block widget for the given [code] and [language].
///
/// If [language] is `'mermaid'`, renders the code using [MermaidRenderWidget].
/// During streaming, shows a [_MermaidLoadingWidget] with a spinning
/// indicator and "正在生成..." text — but ONLY while the block's fence is
/// still open. A block whose fence has closed renders immediately (once),
/// even if the stream continues after it. This avoids repeatedly loading
/// the WebView on each incremental streaming update.
/// If [language] is `'html'`, renders the code using [HtmlCodeBlockWidget]
/// which shows an HTML card (with full-screen preview / view-code actions)
/// while streaming and a compact card with action buttons once the block
/// finishes generating; the user must tap "查看代码" to see the raw HTML
/// source (where the preview button renders the HTML in a dialog).
/// Otherwise, renders the code using [CodeBlockSourceView] which provides
/// a unified code display area with line numbers, copy / save / wrap
/// toolbar buttons and the language label in the top-left corner.
///
/// While the block is the one currently being generated
/// ([isCodeBlockStillGenerating]), [CodeBlockSourceView] receives
/// isStreaming=true and auto-scrolls to its bottom edge, animating back
/// to the top when the fence closes.
Widget _buildCodeBlock(
  String code,
  String language,
  PreConfig preConfig, {
  bool isStreaming = false,
  String? streamingText,
  int? mermaidFenceIndex,
  int? fenceIndex,
  _MermaidFenceInfo? fenceInfo,
}) {
  if (const {'math', 'latex', 'tex'}.contains(language.trim().toLowerCase())) {
    final node = LatexNode(
      {'content': code, 'isInline': 'false'},
      code,
      MarkdownConfig.defaultConfig,
    )..style = preConfig.textStyle;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(child: RichText(text: node.build())),
    );
  }

  if (_isMermaidCodeLanguage(language)) {
    // During streaming, show a loading animation only while the block's
    // fence is still open. The markdown parser strips backtick fences from
    // the code content and swallows the rest of the document into an
    // unclosed fence, so completion is detected by matching the builder's
    // Mermaid-fence position and code with the still-open trailing fence.
    // Callers that cannot provide the streaming text (streamingText ==
    // null) keep the legacy behavior: loading for the whole stream.
    if (_isCodeBlockStillGenerating(
      isStreaming: isStreaming,
      streamingText: streamingText,
      mermaidFenceIndex: mermaidFenceIndex,
      fenceIndex: fenceIndex,
      code: code,
      fenceInfo: fenceInfo,
    )) {
      return const _MermaidLoadingWidget();
    }
    return MermaidRenderWidget(mermaidCode: code);
  }

  if (language.toLowerCase() == 'html') {
    // The same fence-completion check as mermaid: the HTML card shows its
    // "正在生成中" state only while the block's fence is still open, so a
    // closed block renders as a finished card even mid-stream.
    return HtmlCodeBlockWidget(
      htmlCode: code,
      language: language,
      isStreaming: _isCodeBlockStillGenerating(
        isStreaming: isStreaming,
        streamingText: streamingText,
        code: code,
        fenceIndex: fenceIndex,
        fenceInfo: fenceInfo,
      ),
    );
  }

  // Fallback: render using the unified source code display widget
  // ([CodeBlockSourceView]) with line numbers, copy / save / wrap toolbar
  // buttons and the language label (from the opening fence's info string).
  //
  // The same fence-completion check as mermaid/html: only the block that
  // is currently the still-open trailing fence of the streaming reply gets
  // isStreaming=true, which makes it auto-scroll to its bottom edge while
  // generating and animate back to the top once its fence closes. Closed
  // blocks in the same message are untouched (each block owns its own
  // auto-scroll state), except for the known limitations of the unindexed
  // check (streamingText == null treats every block as generating; two
  // identical blocks, see [isStreamingMermaidTail]).
  return CodeBlockSourceView(
    code: code,
    language: language,
    isStreaming: _isCodeBlockStillGenerating(
      isStreaming: isStreaming,
      streamingText: streamingText,
      code: code,
      fenceIndex: fenceIndex,
      fenceInfo: fenceInfo,
    ),
  );
}

bool _isMermaidCodeLanguage(String language) =>
    language.trim().toLowerCase().split('-').last == 'mermaid';

/// Returns the content of the still-OPEN trailing fenced code block in
/// [text], or `null` when every fenced block is closed.
///
/// While a message streams, the markdown parser treats an unclosed fence
/// as swallowing the rest of the document, so the parser hands the whole
/// tail (the partial code plus everything after the opening fence) to the
/// code-block builder as one block. Comparing the builder's code with this
/// tail identifies the still-open block.
///
/// Both backtick (```` ``` ````) and tilde (`~~~`) fences are detected,
/// with CommonMark rules: opening fences may have 1-3 leading spaces;
/// closing fences must be the same character with an equal-or-longer run
/// and no info string; backtick fences cannot contain backticks in their
/// info string. Line endings are normalized the same way the parser
/// normalizes them (`\r\n` / `\r` → `\n`).
String? unclosedFenceTail(String text) {
  return _unclosedFenceInfo(text).tail;
}

class _SegmentedText {
  _SegmentedText([String initialText = '']) {
    append(initialText);
  }

  static const int _chunkSize = 4096;
  final List<String> _completeChunks = [];
  StringBuffer _pendingChunk = StringBuffer();

  Iterable<String> get segments sync* {
    yield* _completeChunks;
    if (_pendingChunk.length > 0) yield _pendingChunk.toString();
  }

  void append(String text) {
    var offset = 0;
    while (offset < text.length) {
      final available = _chunkSize - _pendingChunk.length;
      final remaining = text.length - offset;
      final length = remaining < available ? remaining : available;
      _pendingChunk.write(text.substring(offset, offset + length));
      offset += length;
      if (_pendingChunk.length == _chunkSize) {
        _completeChunks.add(_pendingChunk.toString());
        _pendingChunk = StringBuffer();
      }
    }
  }

  void appendCodeUnit(int codeUnit) {
    _pendingChunk.writeCharCode(codeUnit);
    if (_pendingChunk.length == _chunkSize) {
      _completeChunks.add(_pendingChunk.toString());
      _pendingChunk = StringBuffer();
    }
  }

  void writeTo(StringBuffer target) {
    for (final chunk in _completeChunks) {
      target.write(chunk);
    }
    target.write(_pendingChunk);
  }

  void clear() {
    _completeChunks.clear();
    _pendingChunk = StringBuffer();
  }

  @override
  String toString() {
    final text = StringBuffer();
    writeTo(text);
    return text.toString();
  }
}

class _NormalizedContainerTailSource {
  _NormalizedContainerTailSource(
    String initialText,
    this.quoteDepth,
    this.listIndent,
    this.innerQuoteDepth,
    this.fenceIndent,
  ) {
    append(initialText);
  }

  final int quoteDepth;
  final int listIndent;
  final int innerQuoteDepth;
  final int fenceIndent;
  final _SegmentedText _completeLines = _SegmentedText();
  final _SegmentedText _pendingPrefix = _SegmentedText();
  final _SegmentedText _pendingLine = _SegmentedText();
  String _transformedPendingPrefix = '';
  bool _pendingPrefixResolved = false;
  int _pendingQuoteMarkers = 0;

  Iterable<String> get segments sync* {
    yield* _completeLines.segments;
    yield* _pendingSegments();
  }

  void append(String text) {
    var start = 0;
    while (start < text.length) {
      final newline = text.indexOf('\n', start);
      if (newline == -1) {
        _appendPending(text.substring(start));
        return;
      }
      if (newline > start) _appendPending(text.substring(start, newline));
      _completeLines.append(_stripPendingContainerPrefix());
      _completeLines.append('\n');
      _pendingPrefix.clear();
      _pendingLine.clear();
      _transformedPendingPrefix = '';
      _pendingPrefixResolved = false;
      _pendingQuoteMarkers = 0;
      start = newline + 1;
    }
  }

  void _appendPending(String text) {
    if (_pendingPrefixResolved) {
      _pendingLine.append(text);
      return;
    }
    for (var offset = 0; offset < text.length; offset++) {
      final codeUnit = text.codeUnitAt(offset);
      _pendingPrefix.appendCodeUnit(codeUnit);
      if (_isTrimWhitespace(codeUnit)) continue;
      if (codeUnit == 0x3e) {
        _pendingQuoteMarkers++;
        if (_pendingQuoteMarkers < quoteDepth + innerQuoteDepth) continue;
      }
      final prefixText = _pendingPrefix.toString();
      if (_hasIncompleteContainerPrefix(
        prefixText,
        quoteDepth,
        listIndent,
        innerQuoteDepth,
      )) {
        continue;
      }
      final transformed = _stripFenceContainerPrefix(
        prefixText,
        quoteDepth,
        listIndent,
        innerQuoteDepth,
        fenceIndent,
      );
      if (!transformed.codeUnits.any((unit) => !_isTrimWhitespace(unit))) {
        continue;
      }
      _transformedPendingPrefix = transformed;
      _pendingPrefixResolved = true;
      if (offset + 1 < text.length) {
        _pendingLine.append(text.substring(offset + 1));
      }
      return;
    }
  }

  Iterable<String> _pendingSegments() sync* {
    if (!_pendingPrefixResolved) return;
    yield _transformedPendingPrefix;
    yield* _pendingLine.segments;
  }

  String _stripPendingContainerPrefix() {
    final line = StringBuffer();
    _pendingPrefix.writeTo(line);
    _pendingLine.writeTo(line);
    return _stripFenceContainerPrefix(
      line.toString(),
      quoteDepth,
      listIndent,
      innerQuoteDepth,
      fenceIndent,
    );
  }
}

bool _hasIncompleteContainerPrefix(
  String line,
  int quoteDepth,
  int listIndent,
  int innerQuoteDepth,
) {
  bool hasIncompleteQuotePrefix(String text, int depth) {
    var remaining = text;
    var matchedDepth = 0;
    while (matchedDepth < depth) {
      final stripped = _stripOneBlockQuotePrefix(remaining);
      if (!stripped.matched) {
        return matchedDepth > 0 && _isMarkdownBlankLine(remaining);
      }
      matchedDepth++;
      remaining = stripped.line;
    }
    return false;
  }

  if (hasIncompleteQuotePrefix(line, quoteDepth)) return true;
  final outerQuoteStripped = _stripBlockQuoteDepth(line, quoteDepth);
  if (listIndent > 0 &&
      _isMarkdownBlankLine(outerQuoteStripped) &&
      _leadingIndentColumns(outerQuoteStripped) < listIndent) {
    return true;
  }
  final listStripped = _stripListItemIndent(outerQuoteStripped, listIndent);
  return hasIncompleteQuotePrefix(listStripped, innerQuoteDepth);
}

typedef _MermaidFenceInfo = ({
  String? tail,
  String? tailSource,
  _SegmentedText? normalizedTailSource,
  _NormalizedContainerTailSource? normalizedContainerTailSource,
  bool isCached,
  bool hasUnfencedIndentedCode,
  int? openFenceIndex,
  int? mermaidFenceIndex,
  int mermaidFenceCount,
  int tailStart,
  int tailSourceStart,
  String? fenceChar,
  int fenceLength,
  int fenceQuoteDepth,
  int fenceInnerQuoteDepth,
  int fenceListIndent,
  int fenceIndent,
  bool trailingLineClosedFence,
  int mermaidFenceQuoteDepth,
  int mermaidFenceInnerQuoteDepth,
  int mermaidFenceListIndent,
  int mermaidFenceIndent,
  _FenceScanCheckpoint? scanCheckpoint,
  _SegmentedText pendingLine,
});

typedef _FenceScanCheckpoint = ({
  bool inFence,
  String? fenceChar,
  int fenceLength,
  int fenceQuoteDepth,
  int fenceInnerQuoteDepth,
  int fenceListIndent,
  int fenceIndent,
  int fenceCount,
  int? openFenceIndex,
  List<int> listContentIndents,
  int listQuoteDepth,
  int listInnerQuoteDepth,
  int mermaidFenceCount,
  int? openMermaidFenceIndex,
  int openMermaidFenceQuoteDepth,
  int openMermaidFenceInnerQuoteDepth,
  int openMermaidFenceListIndent,
  int openMermaidFenceIndent,
  RegExp? htmlBlockTerminator,
  bool htmlBlockUntilBlank,
  int htmlBlockQuoteDepth,
  int htmlBlockListIndent,
  int htmlBlockInnerQuoteDepth,
  bool paragraphOpen,
  bool hasUnfencedIndentedCode,
  int tailStart,
  int offset,
  bool trailingLineClosedFence,
});

_MermaidFenceInfo _unclosedFenceInfo(
  String text, {
  bool includeTail = true,
  String? normalizedText,
  _FenceScanCheckpoint? resume,
  String? resumeText,
}) {
  final normalized = normalizedText ??
      (resume == null
          ? text.replaceAll('\r\n', '\n').replaceAll('\r', '\n')
          : resumeText!);
  final normalizedLength =
      resume == null ? normalized.length : resume.offset + normalized.length;
  final lines = normalized.split('\n');
  var inFence = resume?.inFence ?? false;
  String? fenceChar = resume?.fenceChar;
  var fenceLength = resume?.fenceLength ?? 0;
  var fenceQuoteDepth = resume?.fenceQuoteDepth ?? 0;
  var fenceInnerQuoteDepth = resume?.fenceInnerQuoteDepth ?? 0;
  var fenceListIndent = resume?.fenceListIndent ?? 0;
  var fenceIndent = resume?.fenceIndent ?? 0;
  var fenceCount = resume?.fenceCount ?? 0;
  int? openFenceIndex = resume?.openFenceIndex;
  final listContentIndents = [...?resume?.listContentIndents];
  var listQuoteDepth = resume?.listQuoteDepth ?? 0;
  var listInnerQuoteDepth = resume?.listInnerQuoteDepth ?? 0;
  var mermaidFenceCount = resume?.mermaidFenceCount ?? 0;
  int? openMermaidFenceIndex = resume?.openMermaidFenceIndex;
  var openMermaidFenceQuoteDepth = resume?.openMermaidFenceQuoteDepth ?? 0;
  var openMermaidFenceInnerQuoteDepth =
      resume?.openMermaidFenceInnerQuoteDepth ?? 0;
  var openMermaidFenceListIndent = resume?.openMermaidFenceListIndent ?? 0;
  var openMermaidFenceIndent = resume?.openMermaidFenceIndent ?? 0;
  RegExp? htmlBlockTerminator = resume?.htmlBlockTerminator;
  var htmlBlockUntilBlank = resume?.htmlBlockUntilBlank ?? false;
  var htmlBlockQuoteDepth = resume?.htmlBlockQuoteDepth ?? 0;
  var htmlBlockListIndent = resume?.htmlBlockListIndent ?? 0;
  var htmlBlockInnerQuoteDepth = resume?.htmlBlockInnerQuoteDepth ?? 0;
  var paragraphOpen = resume?.paragraphOpen ?? false;
  var hasUnfencedIndentedCode = resume?.hasUnfencedIndentedCode ?? false;
  var tailStart = resume?.tailStart ?? 0;
  var offset = resume?.offset ?? 0;
  var trailingLineClosedFence = resume?.trailingLineClosedFence ?? false;
  _FenceScanCheckpoint? scanCheckpoint;

  void clearHtmlBlock() {
    htmlBlockTerminator = null;
    htmlBlockUntilBlank = false;
    htmlBlockQuoteDepth = 0;
    htmlBlockListIndent = 0;
    htmlBlockInnerQuoteDepth = 0;
  }

  void clearFence() {
    inFence = false;
    fenceChar = null;
    fenceLength = 0;
    fenceQuoteDepth = 0;
    fenceInnerQuoteDepth = 0;
    fenceListIndent = 0;
    fenceIndent = 0;
    openFenceIndex = null;
    openMermaidFenceIndex = null;
    openMermaidFenceQuoteDepth = 0;
    openMermaidFenceInnerQuoteDepth = 0;
    openMermaidFenceListIndent = 0;
    openMermaidFenceIndent = 0;
  }

  for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
    if (lineIndex == lines.length - 1) {
      scanCheckpoint = (
        inFence: inFence,
        fenceChar: fenceChar,
        fenceLength: fenceLength,
        fenceQuoteDepth: fenceQuoteDepth,
        fenceInnerQuoteDepth: fenceInnerQuoteDepth,
        fenceListIndent: fenceListIndent,
        fenceIndent: fenceIndent,
        fenceCount: fenceCount,
        openFenceIndex: openFenceIndex,
        listContentIndents: [...listContentIndents],
        listQuoteDepth: listQuoteDepth,
        listInnerQuoteDepth: listInnerQuoteDepth,
        mermaidFenceCount: mermaidFenceCount,
        openMermaidFenceIndex: openMermaidFenceIndex,
        openMermaidFenceQuoteDepth: openMermaidFenceQuoteDepth,
        openMermaidFenceInnerQuoteDepth: openMermaidFenceInnerQuoteDepth,
        openMermaidFenceListIndent: openMermaidFenceListIndent,
        openMermaidFenceIndent: openMermaidFenceIndent,
        htmlBlockTerminator: htmlBlockTerminator,
        htmlBlockUntilBlank: htmlBlockUntilBlank,
        htmlBlockQuoteDepth: htmlBlockQuoteDepth,
        htmlBlockListIndent: htmlBlockListIndent,
        htmlBlockInnerQuoteDepth: htmlBlockInnerQuoteDepth,
        paragraphOpen: paragraphOpen,
        hasUnfencedIndentedCode: hasUnfencedIndentedCode,
        tailStart: tailStart,
        offset: offset,
        trailingLineClosedFence: trailingLineClosedFence,
      );
    }
    final line = lines[lineIndex];
    trailingLineClosedFence = false;
    final trimmed = _trimMarkdownTrailingWhitespace(line);
    if (htmlBlockTerminator != null || htmlBlockUntilBlank) {
      final htmlContainer = _stripActiveContainerPrefixes(
        trimmed,
        htmlBlockQuoteDepth,
        htmlBlockListIndent,
        htmlBlockInnerQuoteDepth,
      );
      if (htmlContainer.matches) {
        if (htmlBlockTerminator != null) {
          if (htmlBlockTerminator!.hasMatch(htmlContainer.line)) {
            clearHtmlBlock();
          }
        } else if (_isMarkdownBlankLine(htmlContainer.line)) {
          clearHtmlBlock();
        }
        paragraphOpen = false;
        offset += line.length + 1;
        continue;
      }
      clearHtmlBlock();
      paragraphOpen = false;
    }
    if (inFence) {
      final fenceContainer = _stripActiveContainerPrefixes(
        trimmed,
        fenceQuoteDepth,
        fenceListIndent,
        fenceInnerQuoteDepth,
      );
      if (fenceContainer.matches) {
        if (_isClosingFenceLine(fenceContainer.line, fenceChar!, fenceLength)) {
          clearFence();
          trailingLineClosedFence = true;
        }
        paragraphOpen = false;
        offset += line.length + 1;
        continue;
      }
      clearFence();
      paragraphOpen = false;
    }

    final quotedLine = _stripLeadingBlockQuotes(trimmed);
    if (_leadingIndentColumns(quotedLine.line) >= 4) {
      hasUnfencedIndentedCode = true;
    }
    if (quotedLine.depth != listQuoteDepth) {
      final lazyParagraphContinuation =
          quotedLine.depth < listQuoteDepth && paragraphOpen;
      listQuoteDepth = quotedLine.depth;
      listContentIndents.clear();
      listInnerQuoteDepth = 0;
      if (!lazyParagraphContinuation) paragraphOpen = false;
    }
    var listContainerIndent =
        listContentIndents.isEmpty ? 0 : listContentIndents.last;
    var listContent = quotedLine.line;
    if (!_isMarkdownBlankLine(listContent)) {
      final lineIndent = _leadingIndentColumns(listContent);
      while (listContentIndents.isNotEmpty &&
          lineIndent < listContentIndents.last &&
          !(paragraphOpen &&
              _isLazyListParagraphContinuation(
                listContent,
                listContentIndents.last,
              ))) {
        listContentIndents.removeLast();
      }
      listContainerIndent =
          listContentIndents.isEmpty ? 0 : listContentIndents.last;
      listContent = _stripListItemIndent(listContent, listContainerIndent);
    }
    final listLine = _stripListItemPrefix(
      listContent,
      paragraphOpen: paragraphOpen,
      isInsideList: listContentIndents.isNotEmpty,
      sourceColumnOffset: listContainerIndent,
    );
    final listItemIndent = listContainerIndent + listLine.indent;
    if (listLine.indent > 0) paragraphOpen = false;
    if (listLine.indent > 0 &&
        (listContentIndents.isEmpty ||
            listItemIndent > listContentIndents.last)) {
      listContentIndents.add(listItemIndent);
    }
    final innerQuotedLine = _stripLeadingBlockQuotes(listLine.line);
    if (innerQuotedLine.depth != listInnerQuoteDepth) {
      final lazyParagraphContinuation =
          innerQuotedLine.depth < listInnerQuoteDepth && paragraphOpen;
      listInnerQuoteDepth = innerQuotedLine.depth;
      if (!lazyParagraphContinuation) paragraphOpen = false;
    }
    if (_leadingIndentColumns(innerQuotedLine.line) >= 4) {
      hasUnfencedIndentedCode = true;
    }
    final htmlBlock = _htmlBlockStart(innerQuotedLine.line);
    if (htmlBlock != null &&
        (htmlBlock.canInterruptParagraph || !paragraphOpen)) {
      paragraphOpen = false;
      htmlBlockQuoteDepth = quotedLine.depth;
      htmlBlockListIndent = listItemIndent;
      htmlBlockInnerQuoteDepth = innerQuotedLine.depth;
      if (htmlBlock.untilBlank) {
        htmlBlockUntilBlank = true;
      } else if (!htmlBlock.terminator!.hasMatch(innerQuotedLine.line)) {
        htmlBlockTerminator = htmlBlock.terminator;
      } else {
        htmlBlockQuoteDepth = 0;
        htmlBlockListIndent = 0;
        htmlBlockInnerQuoteDepth = 0;
      }
      offset += line.length + 1;
      continue;
    }
    final opening = _openingFence(innerQuotedLine.line);
    if (opening != null) {
      paragraphOpen = false;
      inFence = true;
      openFenceIndex = fenceCount++;
      fenceChar = opening.fenceChar;
      fenceLength = opening.fenceLength;
      fenceQuoteDepth = quotedLine.depth;
      fenceInnerQuoteDepth = innerQuotedLine.depth;
      fenceListIndent = listItemIndent;
      fenceIndent = opening.indent;
      if (_isMermaidFenceLanguage(
        opening.infoString,
        fenceChar: opening.fenceChar,
        fenceLength: opening.fenceLength,
      )) {
        openMermaidFenceIndex = mermaidFenceCount++;
        openMermaidFenceQuoteDepth = quotedLine.depth;
        openMermaidFenceInnerQuoteDepth = innerQuotedLine.depth;
        openMermaidFenceListIndent = listItemIndent;
        openMermaidFenceIndent = opening.indent;
      } else {
        openMermaidFenceIndex = null;
        openMermaidFenceQuoteDepth = 0;
        openMermaidFenceInnerQuoteDepth = 0;
        openMermaidFenceListIndent = 0;
        openMermaidFenceIndent = 0;
      }
      // Content starts after the fence line and its newline.
      tailStart = offset + line.length + 1;
    } else {
      paragraphOpen = !_isParagraphBoundaryLine(
            innerQuotedLine.line,
            paragraphOpen: paragraphOpen,
          ) &&
          !_isMarkdownBlankLine(innerQuotedLine.line);
    }
    offset += line.length + 1;
  }
  if (!inFence) {
    return (
      tail: null,
      tailSource: null,
      normalizedTailSource: null,
      normalizedContainerTailSource: null,
      isCached: !includeTail,
      hasUnfencedIndentedCode: hasUnfencedIndentedCode,
      openFenceIndex: null,
      mermaidFenceIndex: null,
      mermaidFenceCount: mermaidFenceCount,
      tailStart: tailStart,
      tailSourceStart: 0,
      fenceChar: null,
      fenceLength: 0,
      fenceQuoteDepth: 0,
      fenceInnerQuoteDepth: 0,
      fenceListIndent: 0,
      fenceIndent: 0,
      trailingLineClosedFence: trailingLineClosedFence,
      mermaidFenceQuoteDepth: 0,
      mermaidFenceInnerQuoteDepth: 0,
      mermaidFenceListIndent: 0,
      mermaidFenceIndent: 0,
      scanCheckpoint: scanCheckpoint,
      pendingLine: _SegmentedText(lines.last),
    );
  }
  final shouldCacheTail = !includeTail && hasUnfencedIndentedCode;
  final needsContainerTransform = openMermaidFenceIndex != null &&
      (openMermaidFenceQuoteDepth != 0 ||
          openMermaidFenceListIndent != 0 ||
          openMermaidFenceInnerQuoteDepth != 0 ||
          openMermaidFenceIndent != 0);
  final normalizedTail = includeTail || shouldCacheTail
      ? tailStart >= normalizedLength
          ? ''
          : resume == null
              ? normalized.substring(tailStart)
              : tailStart >= resume.offset
                  ? normalized.substring(tailStart - resume.offset)
                  : null
      : null;
  final tail = includeTail ? normalizedTail : null;
  final normalizedTailSource =
      shouldCacheTail && !needsContainerTransform && normalizedTail != null
          ? _SegmentedText(normalizedTail)
          : null;
  final normalizedContainerTailSource =
      shouldCacheTail && needsContainerTransform && normalizedTail != null
          ? _NormalizedContainerTailSource(
              normalizedTail,
              openMermaidFenceQuoteDepth,
              openMermaidFenceListIndent,
              openMermaidFenceInnerQuoteDepth,
              openMermaidFenceIndent,
            )
          : null;
  return (
    tail: tail,
    tailSource: !includeTail && hasUnfencedIndentedCode ? text : null,
    normalizedTailSource: normalizedTailSource,
    normalizedContainerTailSource: normalizedContainerTailSource,
    isCached: !includeTail,
    hasUnfencedIndentedCode: hasUnfencedIndentedCode,
    openFenceIndex: openFenceIndex,
    mermaidFenceIndex: openMermaidFenceIndex,
    mermaidFenceCount: mermaidFenceCount,
    tailStart: tailStart,
    tailSourceStart: 0,
    fenceChar: fenceChar,
    fenceLength: fenceLength,
    fenceQuoteDepth: fenceQuoteDepth,
    fenceInnerQuoteDepth: fenceInnerQuoteDepth,
    fenceListIndent: fenceListIndent,
    fenceIndent: fenceIndent,
    trailingLineClosedFence: trailingLineClosedFence,
    mermaidFenceQuoteDepth: openMermaidFenceQuoteDepth,
    mermaidFenceInnerQuoteDepth: openMermaidFenceInnerQuoteDepth,
    mermaidFenceListIndent: openMermaidFenceListIndent,
    mermaidFenceIndent: openMermaidFenceIndent,
    scanCheckpoint: scanCheckpoint,
    pendingLine: _SegmentedText(lines.last),
  );
}

/// Reuses parser state while an active streaming section grows.
///
/// The trailing partial line is kept beside a checkpoint from before that
/// line. New chunks resume there, so fence transitions process only the
/// pending line and appended text instead of rescanning the accumulated
/// message.
class StreamingFenceInfoCache {
  _MermaidFenceInfo? _info;
  int _textLength = 0;
  int _pendingLineStart = 0;
  bool _textEndedWithCarriageReturn = false;
  String _markerSuffix = '';
  bool _pendingLineCanCloseFence = false;
  int _pendingFenceLeadingSpaces = 0;
  int _pendingFenceMarkerRun = 0;
  bool _pendingFenceHasMarker = false;
  bool _pendingFenceTrailingWhitespace = false;
  bool _pendingFencePrefixInvalid = false;

  _MermaidFenceInfo _infoFor(String text) {
    final cached = _info;
    if (cached == null || text.length < _textLength) {
      final updated = _scanFromStart(text);
      _setPendingLineFenceState(
        updated.pendingLine,
        updated.fenceChar,
        updated.fenceLength,
      );
      return updated;
    }
    if (text.length == _textLength) return cached;

    final rawAppended = text.substring(_textLength);
    var appended = rawAppended;
    final splitCarriageReturnLineFeed =
        _textEndedWithCarriageReturn && appended.startsWith('\n');
    if (splitCarriageReturnLineFeed) {
      // The CR was already normalized at the previous chunk boundary.
      appended = appended.substring(1);
    }
    final normalizedAppended =
        appended.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final checkpoint = cached.scanCheckpoint!;
    final canReuseFenceState = cached.fenceChar == null ||
        (checkpoint.inFence &&
            cached.fenceQuoteDepth == 0 &&
            cached.fenceListIndent == 0 &&
            cached.fenceInnerQuoteDepth == 0);
    final markerCannotCloseFence = cached.fenceChar != null &&
        checkpoint.inFence &&
        cached.fenceQuoteDepth == 0 &&
        cached.fenceListIndent == 0 &&
        cached.fenceInnerQuoteDepth == 0 &&
        !_pendingLineCanCloseFence;
    final pendingFencePrefixCanClose =
        canReuseFenceState && _pendingLineCanCloseFence;
    if ((!_mayContainFenceMarker('$_markerSuffix$normalizedAppended') ||
            markerCannotCloseFence ||
            pendingFencePrefixCanClose) &&
        !normalizedAppended.contains('\n') &&
        !cached.trailingLineClosedFence &&
        canReuseFenceState) {
      if (cached.fenceChar != null && cached.hasUnfencedIndentedCode) {
        cached.normalizedTailSource?.append(normalizedAppended);
        cached.normalizedContainerTailSource?.append(normalizedAppended);
      }
      if (canReuseFenceState) {
        _extendPendingLineFenceState(
          normalizedAppended,
          cached.fenceChar,
          cached.fenceLength,
        );
      }
      _markerSuffix = _suffixAfterAppend(_markerSuffix, normalizedAppended);
      final updated = _copyWithPendingLine(cached, text);
      _info = updated;
      _pendingLineStart = _trailingLineStartAfterAppend(
        rawAppended,
        _textLength,
        _pendingLineStart,
      );
      _textLength = text.length;
      _textEndedWithCarriageReturn = text.endsWith('\r');
      return updated;
    }
    final resumedText = '${_previousPendingLine(text)}$normalizedAppended';
    final updated = _scanFromStart(
      text,
      resume: checkpoint,
      resumeText: resumedText,
      cached: cached,
      normalizedAppended: normalizedAppended,
      rawAppended: rawAppended,
    );
    _markerSuffix = _lastTwoRawCharacters(text);
    _setPendingLineFenceState(
      updated.pendingLine,
      updated.fenceChar,
      updated.fenceLength,
    );
    return updated;
  }

  void _setPendingLineFenceState(
    _SegmentedText line,
    String? fenceChar,
    int fenceLength,
  ) {
    _pendingFenceLeadingSpaces = 0;
    _pendingFenceMarkerRun = 0;
    _pendingFenceHasMarker = false;
    _pendingFenceTrailingWhitespace = false;
    _pendingFencePrefixInvalid = fenceChar == null;
    _pendingLineCanCloseFence = fenceChar != null;
    if (fenceChar != null) {
      for (final segment in line.segments) {
        _extendPendingLineFenceState(segment, fenceChar, fenceLength);
      }
    }
    // Fence state above is sufficient for incremental checks. Keeping this
    // full trailing line duplicates text already held by the streaming body.
    line.clear();
  }

  String _previousPendingLine(String text) {
    return text
        .substring(_pendingLineStart, _textLength)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
  }

  void _extendPendingLineFenceState(
    String appended,
    String? fenceChar,
    int fenceLength,
  ) {
    if (fenceChar == null || _pendingFencePrefixInvalid) return;
    final markerCodeUnit = fenceChar.codeUnitAt(0);
    for (var offset = 0; offset < appended.length; offset++) {
      final codeUnit = appended.codeUnitAt(offset);
      if (!_pendingFenceHasMarker) {
        if (codeUnit == 0x20 && _pendingFenceLeadingSpaces < 4) {
          _pendingFenceLeadingSpaces++;
        } else if (_pendingFenceLeadingSpaces > 3 ||
            codeUnit != markerCodeUnit) {
          _pendingFencePrefixInvalid = true;
        } else {
          _pendingFenceHasMarker = true;
          _pendingFenceMarkerRun = 1;
        }
      } else if (codeUnit == markerCodeUnit &&
          !_pendingFenceTrailingWhitespace) {
        if (_pendingFenceMarkerRun < fenceLength) _pendingFenceMarkerRun++;
      } else if (_isTrimWhitespace(codeUnit) &&
          _pendingFenceMarkerRun >= fenceLength) {
        _pendingFenceTrailingWhitespace = true;
      } else {
        _pendingFencePrefixInvalid = true;
      }
    }
    _pendingLineCanCloseFence = !_pendingFencePrefixInvalid;
  }

  _MermaidFenceInfo _scanFromStart(
    String text, {
    _FenceScanCheckpoint? resume,
    String? resumeText,
    _MermaidFenceInfo? cached,
    String normalizedAppended = '',
    String? rawAppended,
  }) {
    final info = _unclosedFenceInfo(
      text,
      includeTail: false,
      normalizedText: resumeText,
      resume: resume,
      resumeText: resumeText,
    );
    final continuesSameFence = cached != null &&
        info.openFenceIndex == cached.openFenceIndex &&
        info.tailStart == cached.tailStart &&
        info.fenceChar != null;
    if (continuesSameFence && info.hasUnfencedIndentedCode) {
      cached.normalizedTailSource?.append(normalizedAppended);
      cached.normalizedContainerTailSource?.append(normalizedAppended);
      _info = (
        tail: info.tail,
        tailSource: text,
        normalizedTailSource: cached.normalizedTailSource,
        normalizedContainerTailSource: cached.normalizedContainerTailSource,
        isCached: info.isCached,
        hasUnfencedIndentedCode: info.hasUnfencedIndentedCode,
        openFenceIndex: info.openFenceIndex,
        mermaidFenceIndex: info.mermaidFenceIndex,
        mermaidFenceCount: info.mermaidFenceCount,
        tailStart: info.tailStart,
        tailSourceStart: cached.tailSourceStart,
        fenceChar: info.fenceChar,
        fenceLength: info.fenceLength,
        fenceQuoteDepth: info.fenceQuoteDepth,
        fenceInnerQuoteDepth: info.fenceInnerQuoteDepth,
        fenceListIndent: info.fenceListIndent,
        fenceIndent: info.fenceIndent,
        trailingLineClosedFence: info.trailingLineClosedFence,
        mermaidFenceQuoteDepth: info.mermaidFenceQuoteDepth,
        mermaidFenceInnerQuoteDepth: info.mermaidFenceInnerQuoteDepth,
        mermaidFenceListIndent: info.mermaidFenceListIndent,
        mermaidFenceIndent: info.mermaidFenceIndent,
        scanCheckpoint: info.scanCheckpoint,
        pendingLine: info.pendingLine,
      );
    } else {
      _info = info;
    }
    _textLength = text.length;
    _pendingLineStart = resume == null
        ? _trailingLineStart(text)
        : _trailingLineStartAfterAppend(
            rawAppended!,
            _textLength - rawAppended.length,
            _pendingLineStart,
          );
    _textEndedWithCarriageReturn = text.endsWith('\r');
    _markerSuffix = _lastTwoRawCharacters(text);
    return _info!;
  }

  _MermaidFenceInfo _copyWithPendingLine(_MermaidFenceInfo info, String text) =>
      (
        tail: info.tail,
        tailSource: info.tailSource == null ? null : text,
        normalizedTailSource: info.normalizedTailSource,
        normalizedContainerTailSource: info.normalizedContainerTailSource,
        isCached: info.isCached,
        hasUnfencedIndentedCode: info.hasUnfencedIndentedCode,
        openFenceIndex: info.openFenceIndex,
        mermaidFenceIndex: info.mermaidFenceIndex,
        mermaidFenceCount: info.mermaidFenceCount,
        tailStart: info.tailStart,
        tailSourceStart: info.tailSourceStart,
        fenceChar: info.fenceChar,
        fenceLength: info.fenceLength,
        fenceQuoteDepth: info.fenceQuoteDepth,
        fenceInnerQuoteDepth: info.fenceInnerQuoteDepth,
        fenceListIndent: info.fenceListIndent,
        fenceIndent: info.fenceIndent,
        trailingLineClosedFence: info.trailingLineClosedFence,
        mermaidFenceQuoteDepth: info.mermaidFenceQuoteDepth,
        mermaidFenceInnerQuoteDepth: info.mermaidFenceInnerQuoteDepth,
        mermaidFenceListIndent: info.mermaidFenceListIndent,
        mermaidFenceIndent: info.mermaidFenceIndent,
        scanCheckpoint: info.scanCheckpoint,
        pendingLine: info.pendingLine,
      );

  static String _suffixAfterAppend(String suffix, String appended) {
    final newline = appended.lastIndexOf('\n');
    final currentLine =
        newline == -1 ? '$suffix$appended' : appended.substring(newline + 1);
    return currentLine.length <= 2
        ? currentLine
        : currentLine.substring(currentLine.length - 2);
  }

  static String _lastTwoRawCharacters(String text) =>
      text.length <= 2 ? text : text.substring(text.length - 2);

  static int _trailingLineStart(String text) {
    final lastLineFeed = text.lastIndexOf('\n');
    final lastCarriageReturn = text.lastIndexOf('\r');
    return (lastLineFeed > lastCarriageReturn
            ? lastLineFeed
            : lastCarriageReturn) +
        1;
  }

  static int _trailingLineStartAfterAppend(
    String appended,
    int previousTextLength,
    int previousLineStart,
  ) {
    final lastLineFeed = appended.lastIndexOf('\n');
    final lastCarriageReturn = appended.lastIndexOf('\r');
    final lastLineBreak =
        lastLineFeed > lastCarriageReturn ? lastLineFeed : lastCarriageReturn;
    return lastLineBreak < 0
        ? previousLineStart
        : previousTextLength + lastLineBreak + 1;
  }
}

bool _mayContainFenceMarker(String text) =>
    text.contains('```') || text.contains('~~~');

bool _isTrimWhitespace(int codeUnit) =>
    (codeUnit >= 0x0009 && codeUnit <= 0x000d) ||
    codeUnit == 0x0020 ||
    codeUnit == 0x0085 ||
    codeUnit == 0x00a0 ||
    codeUnit == 0x1680 ||
    (codeUnit >= 0x2000 && codeUnit <= 0x200a) ||
    codeUnit == 0x2028 ||
    codeUnit == 0x2029 ||
    codeUnit == 0x202f ||
    codeUnit == 0x205f ||
    codeUnit == 0x3000 ||
    codeUnit == 0xfeff;

/// True when [code] is the still-open trailing fenced code block of the
/// streaming [text] (see [unclosedFenceTail]).
///
/// [text] must be the raw text that the markdown parser is rendering;
/// pass `null` when the text is unavailable (falls back to the legacy
/// always-loading behavior in [_buildCodeBlock]).
///
/// When supplied, [mermaidFenceIndex] identifies this Mermaid block in
/// document order, so an earlier block with identical content is not
/// mistaken for the open tail. Calls without an index retain the
/// content-based check for compatibility.
bool isStreamingMermaidTail(
  String code,
  String? text, {
  int? mermaidFenceIndex,
}) {
  if (text == null || text.isEmpty) return false;
  return _isStreamingMermaidTailWithInfo(
    code,
    _unclosedFenceInfo(text),
    mermaidFenceIndex: mermaidFenceIndex,
  );
}

bool _matchesTrimmedNormalizedSource(
  String text,
  String source,
  int sourceOffset,
) {
  final expected = text.trim();
  var expectedOffset = 0;
  var started = false;
  for (var offset = sourceOffset; offset < source.length; offset++) {
    var codeUnit = source.codeUnitAt(offset);
    if (codeUnit == 0x0d) {
      codeUnit = 0x0a;
      if (offset + 1 < source.length && source.codeUnitAt(offset + 1) == 0x0a) {
        offset++;
      }
    }
    if (!started && _isTrimWhitespace(codeUnit)) continue;
    started = true;
    if (expectedOffset == expected.length) {
      if (!_isTrimWhitespace(codeUnit)) return false;
      continue;
    }
    if (codeUnit != expected.codeUnitAt(expectedOffset)) return false;
    expectedOffset++;
  }
  return expectedOffset == expected.length;
}

bool _matchesTrimmedSegments(String text, Iterable<String> segments) {
  final expected = text.trim();
  var expectedOffset = 0;
  var started = false;
  for (final segment in segments) {
    for (var offset = 0; offset < segment.length; offset++) {
      final codeUnit = segment.codeUnitAt(offset);
      if (!started && _isTrimWhitespace(codeUnit)) continue;
      started = true;
      if (expectedOffset == expected.length) {
        if (!_isTrimWhitespace(codeUnit)) return false;
        continue;
      }
      if (codeUnit != expected.codeUnitAt(expectedOffset)) return false;
      expectedOffset++;
    }
  }
  return expectedOffset == expected.length;
}

bool _isStreamingMermaidTailWithInfo(
  String code,
  _MermaidFenceInfo fenceInfo, {
  int? mermaidFenceIndex,
  int? fenceIndex,
}) {
  if (fenceInfo.isCached) {
    final tailSource = fenceInfo.tailSource;
    if (tailSource != null) {
      if (mermaidFenceIndex != null) {
        return mermaidFenceIndex == fenceInfo.mermaidFenceIndex;
      }
      final normalizedTailSource = fenceInfo.normalizedTailSource;
      final matchesTail = normalizedTailSource != null
          ? _matchesTrimmedSegments(code, normalizedTailSource.segments)
          : _matchesTrimmedNormalizedSource(
              code,
              tailSource,
              fenceInfo.tailSourceStart,
            );
      if (!matchesTail) return false;
      return true;
    }
    if (fenceIndex == null || fenceIndex != fenceInfo.openFenceIndex) {
      return false;
    }
    if (mermaidFenceIndex != null) {
      return mermaidFenceIndex == fenceInfo.mermaidFenceIndex;
    }
    return fenceInfo.fenceQuoteDepth == 0 &&
        fenceInfo.fenceListIndent == 0 &&
        fenceInfo.fenceInnerQuoteDepth == 0 &&
        fenceInfo.fenceIndent == 0;
  }
  var tail = fenceInfo.tail;
  if (mermaidFenceIndex != null &&
      mermaidFenceIndex == fenceInfo.mermaidFenceIndex) {
    tail = _stripFenceContainerPrefix(
      tail!,
      fenceInfo.mermaidFenceQuoteDepth,
      fenceInfo.mermaidFenceListIndent,
      fenceInfo.mermaidFenceInnerQuoteDepth,
      fenceInfo.mermaidFenceIndent,
    );
  }
  if (tail == null || code.trim() != tail.trim()) return false;
  return mermaidFenceIndex == null ||
      mermaidFenceIndex == fenceInfo.mermaidFenceIndex;
}

bool _isMermaidFenceLanguage(
  String infoString, {
  required String fenceChar,
  required int fenceLength,
}) {
  final info = infoString.trim();
  if (info.isEmpty) return false;
  if (info.contains('&')) {
    // FencedCodeBlockSyntax decodes HTML character references in the first
    // info-string word before CodeBlockNode derives its language. Reuse the
    // Markdown parser for entity-bearing tokens so the scanner counts the
    // same Mermaid blocks as the builder. Keep the source fence marker because
    // CommonMark allows backticks in a tilde-fence info string.
    final fenceMarker = List.filled(fenceLength, fenceChar).join();
    final parsed =
        m.Document(encodeHtml: false).parseLines(['$fenceMarker$info']);
    for (final node in parsed) {
      if (node is! m.Element || node.tag != 'pre') continue;
      final children = node.children;
      if (children == null ||
          children.isEmpty ||
          children.first is! m.Element) {
        continue;
      }
      final codeClass = (children.first as m.Element).attributes['class'];
      if (codeClass != null && codeClass.startsWith('language-')) {
        return codeClass
                .substring('language-'.length)
                .split('-')
                .last
                .trim()
                .toLowerCase() ==
            'mermaid';
      }
      return false;
    }
    return false;
  }
  final firstWordEnd = RegExp(r'[ \t]').firstMatch(info)?.start ?? -1;
  final firstWord = firstWordEnd == -1 ? info : info.substring(0, firstWordEnd);
  return firstWord.split('-').last.trim().toLowerCase() == 'mermaid';
}

final _htmlRawTagStart = RegExp(
  r'^ {0,3}<(?:pre|script|style|textarea)(?:\s|>|$)',
  caseSensitive: false,
);
final _htmlCommentStart = RegExp(r'^ {0,3}<!--');
final _htmlProcessingInstructionStart = RegExp(r'^ {0,3}<\?');
final _htmlDeclarationStart = RegExp(r'^ {0,3}<![a-z]', caseSensitive: false);
final _htmlCdataStart = RegExp(r'^ {0,3}<!\[CDATA\[', caseSensitive: false);
final _htmlBlockTagStart = RegExp(
  r'^ {0,3}</?(?:address|article|aside|base|basefont|blockquote|body|'
  r'caption|center|col|colgroup|dd|details|dialog|dir|div|dl|dt|fieldset|'
  r'figcaption|figure|footer|form|frame|frameset|h1|h2|h3|h4|h5|h6|head|'
  r'header|hr|html|iframe|legend|li|link|main|menu|menuitem|nav|noframes|ol|'
  r'optgroup|option|p|param|section|source|summary|table|tbody|td|tfoot|th|'
  r'thead|title|tr|track|ul)(?:\s|>|/>|$)',
  caseSensitive: false,
);
final _standaloneHtmlTag = RegExp(
  r'''^ {0,3}(?:<[a-zA-Z][a-zA-Z0-9-]*(?:\s+[a-zA-Z_:][a-zA-Z0-9._:-]*(?:\s*=\s*(?:[^\s"'=<>`]+|'[^']*?'|"[^"]*?"))?)*\s*/?>|</[a-zA-Z][a-zA-Z0-9-]*\s*>)\s*$''',
  caseSensitive: false,
);

({RegExp? terminator, bool untilBlank, bool canInterruptParagraph})?
    _htmlBlockStart(String line) {
  if (_htmlRawTagStart.hasMatch(line)) {
    return (
      terminator: RegExp(
        r'</(?:pre|script|style|textarea)>',
        caseSensitive: false,
      ),
      untilBlank: false,
      canInterruptParagraph: true,
    );
  }
  if (_htmlCommentStart.hasMatch(line)) {
    return (
      terminator: RegExp(r'-->'),
      untilBlank: false,
      canInterruptParagraph: true,
    );
  }
  if (_htmlProcessingInstructionStart.hasMatch(line)) {
    return (
      terminator: RegExp(r'\?>'),
      untilBlank: false,
      canInterruptParagraph: true,
    );
  }
  if (_htmlDeclarationStart.hasMatch(line)) {
    return (
      terminator: RegExp(r'>'),
      untilBlank: false,
      canInterruptParagraph: true,
    );
  }
  if (_htmlCdataStart.hasMatch(line)) {
    return (
      terminator: RegExp(r'\]\]>'),
      untilBlank: false,
      canInterruptParagraph: true,
    );
  }
  if (_htmlBlockTagStart.hasMatch(line)) {
    return (terminator: null, untilBlank: true, canInterruptParagraph: true);
  }
  if (_standaloneHtmlTag.hasMatch(line)) {
    return (terminator: null, untilBlank: true, canInterruptParagraph: false);
  }
  return null;
}

bool _isParagraphBoundaryLine(String line, {required bool paragraphOpen}) {
  if (!paragraphOpen && _leadingIndentColumns(line) >= 4) return true;
  if (RegExp(r'^ {0,3}#{1,6}(?:[ \t\x0b\x0c]|$)').hasMatch(line) ||
      (!paragraphOpen && _isLinkReferenceDefinitionStart(line)) ||
      _footnoteDefinitionStart.hasMatch(line) ||
      _thematicBreakLine.hasMatch(line)) {
    return true;
  }
  return paragraphOpen && RegExp(r'^ {0,3}(?:=+|-+)\s*$').hasMatch(line);
}

bool _isMarkdownBlankLine(String line) {
  for (final codeUnit in line.codeUnits) {
    if (codeUnit != 0x20 && codeUnit != 0x09) return false;
  }
  return true;
}

String _trimMarkdownTrailingWhitespace(String line) {
  var end = line.length;
  while (end > 0) {
    final codeUnit = line.codeUnitAt(end - 1);
    if (codeUnit != 0x20 && codeUnit != 0x09) break;
    end--;
  }
  return line.substring(0, end);
}

final _thematicBreakLine = RegExp(
  r'^ {0,3}(?:(?:\*[ \t]*){3,}|(?:-[ \t]*){3,}|(?:_[ \t]*){3,})$',
);
final _footnoteDefinitionStart = RegExp(
  r'^ {0,3}\[\^[^\] \r\n\x00\t]+\]:[ \t]*',
);
final _linkReferenceDefinitionCandidate = RegExp(
  r'^ {0,3}\[(?:\\.|[^\[\]])+\]:',
);

bool _isLinkReferenceDefinitionStart(String line) {
  if (!_linkReferenceDefinitionCandidate.hasMatch(line)) return false;
  final document = m.Document(encodeHtml: false)..parseLines([line]);
  return document.linkReferences.isNotEmpty;
}

String _stripFenceContainerPrefix(
  String text,
  int quoteDepth,
  int listIndent,
  int innerQuoteDepth,
  int fenceIndent,
) {
  if (quoteDepth == 0 &&
      listIndent == 0 &&
      innerQuoteDepth == 0 &&
      fenceIndent == 0) {
    return text;
  }
  return text.split('\n').map((line) {
    final outerQuoteStripped = _stripBlockQuoteDepth(line, quoteDepth);
    final listStripped = _stripListItemIndent(
      outerQuoteStripped,
      listIndent,
    );
    final innerQuoteStripped = _stripBlockQuoteDepth(
      listStripped,
      innerQuoteDepth,
    );
    return _stripFenceContentIndent(innerQuoteStripped, fenceIndent);
  }).join('\n');
}

String _stripFenceContentIndent(String line, int indent) {
  var spaces = 0;
  while (spaces < indent && spaces < line.length && line[spaces] == ' ') {
    spaces++;
  }
  return line.substring(spaces);
}

({String fenceChar, int fenceLength, String infoString, int indent})?
    _openingFence(String line) {
  // CommonMark allows 1-3 leading spaces on fences.
  final stripped = _stripUpTo3Spaces(line);
  if (stripped.length < 3) return null;
  final char = stripped[0];
  if (char != '`' && char != '~') return null;
  var run = 0;
  while (run < stripped.length && stripped[run] == char) {
    run++;
  }
  if (run < 3) return null;
  // CommonMark: backtick fences cannot have backticks in the info string.
  if (char == '`' && stripped.substring(run).contains('`')) return null;
  return (
    fenceChar: char,
    fenceLength: run,
    infoString: stripped.substring(run),
    indent: line.length - stripped.length,
  );
}

({String line, int depth}) _stripLeadingBlockQuotes(String line) {
  var remaining = line;
  var depth = 0;
  while (true) {
    final stripped = _stripOneBlockQuotePrefix(remaining);
    if (!stripped.matched) {
      return (line: remaining, depth: depth);
    }
    remaining = stripped.line;
    depth++;
  }
}

String _stripBlockQuoteDepth(String line, int depth) {
  var remaining = line;
  for (var quote = 0; quote < depth; quote++) {
    final stripped = _stripOneBlockQuotePrefix(remaining);
    if (!stripped.matched) {
      return line;
    }
    remaining = stripped.line;
  }
  return remaining;
}

({String line, bool matches}) _stripActiveContainerPrefixes(
  String line,
  int quoteDepth,
  int listIndent,
  int innerQuoteDepth,
) {
  final outerQuoteStripped = _stripBlockQuoteDepth(line, quoteDepth);
  if (quoteDepth > 0 && outerQuoteStripped == line) {
    return (line: line, matches: false);
  }
  final listStripped = _stripListItemIndent(outerQuoteStripped, listIndent);
  final blankLineInList =
      listIndent > 0 && _isMarkdownBlankLine(outerQuoteStripped);
  if (listIndent > 0 &&
      listStripped == outerQuoteStripped &&
      !blankLineInList) {
    return (line: line, matches: false);
  }
  final innerQuoteStripped = _stripBlockQuoteDepth(
    listStripped,
    innerQuoteDepth,
  );
  if (innerQuoteDepth > 0 && innerQuoteStripped == listStripped) {
    return (line: line, matches: false);
  }
  return (line: innerQuoteStripped, matches: true);
}

({String line, bool matched}) _stripOneBlockQuotePrefix(String line) {
  var markerIndex = 0;
  while (markerIndex < line.length &&
      markerIndex < 3 &&
      line[markerIndex] == ' ') {
    markerIndex++;
  }
  if (markerIndex >= line.length || line[markerIndex] != '>') {
    return (line: line, matched: false);
  }

  var consumed = markerIndex + 1;
  if (consumed < line.length &&
      (line[consumed] == ' ' || line[consumed] == '\t')) {
    consumed++;
  }
  return (
    // The Markdown parser strips each quote prefix into a new child line.
    // Any remaining tab therefore expands from column zero of that line.
    line: _expandLeadingTabs(line.substring(consumed), 0),
    matched: true,
  );
}

String _expandLeadingTabs(String line, int column) {
  var index = 0;
  final expanded = StringBuffer();
  while (index < line.length && (line[index] == ' ' || line[index] == '\t')) {
    if (line[index] == '\t') {
      final nextColumn = (column ~/ 4 + 1) * 4;
      expanded.write(List.filled(nextColumn - column, ' ').join());
      column = nextColumn;
    } else {
      expanded.write(' ');
      column++;
    }
    index++;
  }
  expanded.write(line.substring(index));
  return expanded.toString();
}

({String line, int indent}) _stripListItemPrefix(
  String line, {
  bool paragraphOpen = false,
  bool isInsideList = false,
  int sourceColumnOffset = 0,
}) {
  if (_thematicBreakLine.hasMatch(line)) return (line: line, indent: 0);

  var markerStart = 0;
  var markerStartIndent = 0;
  while (markerStart < line.length &&
      (line[markerStart] == ' ' || line[markerStart] == '\t')) {
    final nextIndent = _indentColumnsAfter(
          line,
          markerStart,
          sourceColumnOffset + markerStartIndent,
        ) -
        sourceColumnOffset;
    if (nextIndent > 3) return (line: line, indent: 0);
    markerStartIndent = nextIndent;
    markerStart++;
  }
  if (markerStart >= line.length) return (line: line, indent: 0);

  var markerEnd = markerStart;
  final first = line[markerStart];
  if (first == '-' || first == '+' || first == '*') {
    markerEnd++;
  } else if (RegExp(r'[0-9]').hasMatch(first)) {
    final numberStart = markerStart;
    while (markerEnd < line.length &&
        markerEnd - markerStart < 9 &&
        RegExp(r'[0-9]').hasMatch(line[markerEnd])) {
      markerEnd++;
    }
    if (paragraphOpen &&
        !isInsideList &&
        line.substring(numberStart, markerEnd) != '1') {
      return (line: line, indent: 0);
    }
    if (markerEnd >= line.length ||
        (line[markerEnd] != '.' && line[markerEnd] != ')')) {
      return (line: line, indent: 0);
    }
    markerEnd++;
  } else {
    return (line: line, indent: 0);
  }

  final markerIndent = markerStartIndent + markerEnd - markerStart;
  var separatorEnd = markerEnd;
  var separatorIndent = markerIndent;
  while (separatorEnd < line.length &&
      (line[separatorEnd] == ' ' || line[separatorEnd] == '\t')) {
    separatorIndent = _indentColumnsAfter(
          line,
          separatorEnd,
          sourceColumnOffset + separatorIndent,
        ) -
        sourceColumnOffset;
    separatorEnd++;
  }
  if (separatorEnd == markerEnd) {
    if (paragraphOpen || markerEnd < line.length) {
      return (line: line, indent: 0);
    }
    return (line: '', indent: markerIndent + 1);
  }

  final separatorColumns = separatorIndent - markerIndent;
  final consumesWholeSeparator = separatorColumns <= 4;
  final consumedSeparator =
      consumesWholeSeparator ? separatorEnd - markerEnd : 1;
  final consumed = markerEnd + consumedSeparator;
  final consumedIndent =
      consumesWholeSeparator ? separatorIndent : markerIndent + 1;
  var contentLine = line.substring(consumed);
  if (!consumesWholeSeparator) {
    if (line[markerEnd] == '\t') {
      final markerEndColumn = sourceColumnOffset + markerIndent;
      final tabWidth = _indentColumnsAfter(line, markerEnd, markerEndColumn) -
          markerEndColumn;
      contentLine = '${List.filled(tabWidth - 1, ' ').join()}$contentLine';
    }
    contentLine = _expandLeadingTabs(
      contentLine,
      sourceColumnOffset + consumedIndent,
    );
  }
  return (line: contentLine, indent: consumedIndent);
}

String _stripListItemIndent(String line, int indent) {
  if (indent == 0) return line;
  var index = 0;
  var columns = 0;
  while (index < line.length &&
      columns < indent &&
      (line[index] == ' ' || line[index] == '\t')) {
    columns = _indentColumnsAfter(line, index, columns);
    index++;
  }
  if (columns < indent) return line;
  final remainingIndent = List.filled(columns - indent, ' ').join();
  return _expandLeadingTabs('$remainingIndent${line.substring(index)}', indent);
}

bool _isLazyListParagraphContinuation(String line, int listIndent) {
  final listContent = _stripListItemIndent(line, listIndent);
  final listLine = _stripListItemPrefix(
    listContent,
    paragraphOpen: true,
    isInsideList: true,
    sourceColumnOffset: listIndent,
  );
  if (listLine.indent > 0 ||
      _stripLeadingBlockQuotes(listLine.line).depth > 0 ||
      _openingFence(listLine.line) != null ||
      _isParagraphBoundaryLine(listLine.line, paragraphOpen: true)) {
    return false;
  }
  final htmlBlock = _htmlBlockStart(listLine.line);
  return htmlBlock == null || !htmlBlock.canInterruptParagraph;
}

int _leadingIndentColumns(String line) {
  var index = 0;
  var columns = 0;
  while (index < line.length && (line[index] == ' ' || line[index] == '\t')) {
    columns = _indentColumnsAfter(line, index, columns);
    index++;
  }
  return columns;
}

int _indentColumnsAfter(String line, int index, int columns) {
  return line[index] == '\t' ? (columns ~/ 4 + 1) * 4 : columns + 1;
}

String _stripUpTo3Spaces(String line) {
  var i = 0;
  while (i < line.length && i < 3 && line[i] == ' ') {
    i++;
  }
  return line.substring(i);
}

bool _isClosingFenceLine(String line, String char, int openingLength) {
  // CommonMark allows 1-3 leading spaces on closing fences too.
  final stripped = _stripUpTo3Spaces(line).trimRight();
  if (stripped.isEmpty || stripped[0] != char) return false;
  var run = 0;
  while (run < stripped.length && stripped[run] == char) {
    run++;
  }
  if (run < openingLength) return false;
  // Closing fences cannot carry an info string (CommonMark).
  return stripped.substring(run).trim().isEmpty;
}

/// Returns a [PreConfig] for code blocks that adapts to dark/light mode.
///
/// - Dark mode: uses a dark grey background (`0xff555555`).
/// - Light mode: uses a light grey background (`0xffeff1f3`).
///
/// Mermaid code blocks (```` ```mermaid ````) are rendered using
/// [MermaidRenderWidget].
///
/// HTML code blocks (```` ```html ````) are rendered using
/// [HtmlCodeBlockWidget] which shows an HTML card (with full-screen preview
/// and view-code actions) instead of the raw source by default; the user
/// must tap the "查看代码" button to see the raw HTML source.
///
/// All other code blocks are rendered using [CodeBlockSourceView] which
/// provides a unified code display area with line numbers, copy / save /
/// wrap toolbar buttons and the language label (from the opening fence)
/// in the top-left corner.
PreConfig codeBlockPreConfig({
  required bool isDark,
  bool isStreaming = false,
  String? streamingText,
  StreamingFenceInfoCache? streamingFenceInfoCache,
}) {
  final baseConfig = PreConfig(
    theme: draculaTheme,
    decoration: BoxDecoration(
      color: isDark ? const Color(0xff555555) : const Color(0xffeff1f3),
      borderRadius: BorderRadius.all(Radius.circular(8.0)),
    ),
  );
  _MermaidFenceInfo? streamingFenceInfo;
  var hasStreamingFenceInfo = false;
  var mermaidFenceCount = 0;
  var nextMermaidFenceIndex = 0;
  var nextFenceIndex = 0;
  // Use a builder so mermaid and html code blocks get rendered via WebView
  // while all other code blocks still get syntax highlighting.
  return PreConfig(
    theme: baseConfig.theme,
    decoration: baseConfig.decoration,
    margin: baseConfig.margin,
    padding: baseConfig.padding,
    textStyle: baseConfig.textStyle,
    styleNotMatched: baseConfig.styleNotMatched,
    language: baseConfig.language,
    // The builder is recreated to capture the current stream snapshot. Its
    // rendering mode is stable until the stream or theme mode changes.
    incrementalConfigKey: (isDark, isStreaming),
    builder: (code, language) {
      final fenceIndex = nextFenceIndex++;
      if (isStreaming && streamingText != null && !hasStreamingFenceInfo) {
        streamingFenceInfo = streamingFenceInfoCache?._infoFor(streamingText) ??
            _unclosedFenceInfo(streamingText);
        mermaidFenceCount = streamingFenceInfo!.mermaidFenceCount;
        hasStreamingFenceInfo = true;
      }
      int? mermaidFenceIndex;
      if (_isMermaidCodeLanguage(language)) {
        if (mermaidFenceCount > 0 &&
            nextMermaidFenceIndex >= mermaidFenceCount) {
          nextMermaidFenceIndex = 0;
        }
        mermaidFenceIndex = nextMermaidFenceIndex++;
      }
      return _buildCodeBlock(
        code,
        language,
        baseConfig,
        isStreaming: isStreaming,
        streamingText: streamingText,
        mermaidFenceIndex: mermaidFenceIndex,
        fenceIndex: fenceIndex,
        fenceInfo: streamingFenceInfo,
      );
    },
  );
}

/// Cached [MarkdownGenerator] pre-configured with LaTeX support.
///
/// Adds the [LatexSyntax] parser and [latexGenerator] so that
/// `$...$` and `$$...$$` expressions in markdown content are
/// rendered as mathematical formulas.
///
/// Adds the [BrSyntax] parser so that `<br>` in table cells (and
/// paragraphs) renders as a line break instead of literal text.
///
/// Adds the [USyntax] parser and [uGenerator] so that `<u>text</u>`
/// renders as underlined text instead of literal characters.
///
/// Created once and reused to avoid re-allocation on every
/// [MarkdownWidget] build.
final MarkdownGenerator markdownGenerator = MarkdownGenerator(
  inlineSyntaxList: [LatexSyntax(), BrSyntax(), USyntax()],
  blockSyntaxList: [DisplayMathBlockSyntax()],
  generators: [latexGenerator, uGenerator],
);

/// Counts case-insensitive occurrences of [lowerQuery] in [text].
///
/// [lowerQuery] must already be lower-cased. Used to keep search-match
/// ordinals aligned across the multiple markdown widgets a single message is
/// split into (text segments around tool calls).
int countOccurrences(String text, String lowerQuery) {
  if (lowerQuery.isEmpty) return 0;
  final lower = _lowerSearchText(text);
  var count = 0;
  var start = 0;
  while (true) {
    final idx = lower.indexOf(lowerQuery, start);
    if (idx == -1) break;
    count++;
    start = idx + lowerQuery.length;
  }
  return count;
}

/// Returns [text] with the markdown constructs whose content is never
/// rendered as visited text removed: fenced code blocks (also inside
/// blockquotes), inline code spans and display math (`$$...$$`).
///
/// Chat search counts matches on the raw message text, but the render-time
/// highlight generator can only paint occurrences inside visited text nodes
/// — code blocks, inline code and math are rendered as dedicated widgets and
/// never visited as text. Without stripping, those raw matches would shift
/// the highlight ordinals (the orange "current" match would land on the
/// wrong occurrence) and overstate the match counter. Line structure is
/// preserved so the occurrence ORDER matches the rendered text's order.
///
/// Inline link/image destinations, math, and indented code are also removed
/// because they render outside visited text nodes.
///
/// This flattened value is intended for display/order inspection. Search
/// matching should use [searchableMarkdownTextNodes] or
/// [countSearchableMarkdownOccurrences] so a query cannot span separate
/// rendered text nodes.
String stripSearchIrrelevantMarkdown(String text) {
  return _searchableMarkdownTextBlocks(text)
      .map((block) => block.join())
      .join('\n\n');
}

/// Returns the searchable text nodes in display order, preserving boundaries
/// where the Markdown renderer creates separate text nodes.
List<String> searchableMarkdownTextNodes(String text) =>
    _searchableMarkdownTextBlocks(text).expand((block) => block).toList();

/// Counts matches separately in each searchable Markdown text node, matching
/// the render-time generator's behavior when a query would cross node edges.
int countSearchableMarkdownOccurrences(String text, String lowerQuery) {
  var count = 0;
  for (final node in searchableMarkdownTextNodes(text)) {
    count += countOccurrences(node, lowerQuery);
  }
  return count;
}

List<List<String>> _searchableMarkdownTextBlocks(String text) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final nodeBoundary = _searchNodeBoundaryFor(normalized);
  final lines = normalized.split('\n');
  final linkReferences = normalized.contains('[')
      ? (m.Document(encodeHtml: false)..parseLines(lines)).linkReferences
      : const <String, m.LinkReference>{};
  final kept = <String>[];
  var inFence = false;
  var inIndentedCode = false;
  var activeBlockquoteDepth = 0;
  var inBlockquoteParagraph = false;
  String? fenceChar;
  var fenceLength = 0;
  for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
    final line = lines[lineIndex];
    final trimmed = line.trimRight();
    // Fence detection ignores leading blockquote markers (">"), so fences
    // inside blockquotes are stripped too — matching the renderer, which
    // parses them as code blocks.
    final withoutQuotes = _stripAllBlockquoteMarkers(trimmed);
    final quoteDepth = _blockquoteMarkerDepth(line);
    final contentLine = _stripAllBlockquoteMarkers(line);
    final listContentLine = _stripAllListItemPrefixes(contentLine);
    final visibleLine = _stripAtxHeadingMarkers(listContentLine);
    final isBlank = contentLine.trim().isEmpty;
    final isIndented = m.CodeBlockSyntax().pattern.hasMatch(contentLine);
    final startsQuoteContext =
        quoteDepth > 0 && quoteDepth != activeBlockquoteDepth;
    final wasInFence = inFence;
    final opening = wasInFence ? null : _openingFence(withoutQuotes);
    if (inFence) {
      if (_isClosingFenceLine(withoutQuotes, fenceChar!, fenceLength)) {
        inFence = false;
        // Keep the line count so later occurrences keep their relative
        // order; the fence content itself is dropped.
        kept.add('');
      }
      // Content inside the fence is dropped.
    } else {
      if (opening != null) {
        inFence = true;
        fenceChar = opening.fenceChar;
        fenceLength = opening.fenceLength;
        kept.add(''); // The opening fence line is replaced by a blank line.
      } else {
        final previousLineIsBlank = lineIndex == 0 ||
            _stripAllBlockquoteMarkers(lines[lineIndex - 1]).trim().isEmpty ||
            startsQuoteContext;
        if (isIndented && (inIndentedCode || previousLineIsBlank)) {
          inIndentedCode = true;
          kept.add('');
        } else if (_isLinkReferenceDefinitionLine(visibleLine)) {
          if (!isBlank) inIndentedCode = false;
          kept.add('');
        } else if (_isSetextHeadingUnderlineLine(lines, lineIndex)) {
          if (!isBlank) inIndentedCode = false;
          kept.add('');
        } else if (_thematicBreakLine.hasMatch(visibleLine)) {
          if (!isBlank) inIndentedCode = false;
          kept.add('');
        } else {
          if (!isBlank) inIndentedCode = false;
          kept.add(visibleLine);
        }
      }
    }
    if (quoteDepth > 0) {
      activeBlockquoteDepth = quoteDepth;
      inBlockquoteParagraph =
          !isBlank && !isIndented && !wasInFence && opening == null;
    } else if (!(activeBlockquoteDepth > 0 &&
        inBlockquoteParagraph &&
        !isBlank &&
        !isIndented &&
        !wasInFence)) {
      activeBlockquoteDepth = 0;
      inBlockquoteParagraph = false;
    }
  }
  if (inFence) {
    // Unclosed trailing fence: drop everything after its opening fence.
    kept.add('');
  }
  final withoutFences = kept.join('\n');
  // Inline pass: drop inline code spans, link/image destinations and math.
  // The renderer inline-parses each paragraph separately, so the code-span
  // scan is split per paragraph (a span can never cross a blank line).
  // Matches are walked manually instead of replaceAll because the parser
  // refuses to start a span right after a backtick — a regex scan would
  // otherwise strip prose on ragged backtick runs.
  // Unmatched backticks/`$` are left alone: the renderer treats them as
  // literal text too, so search and rendering stay consistent.
  final paragraphs = withoutFences.split('\n\n');
  final inlineStripped = paragraphs.map((paragraph) {
    final withoutLinkDestinations = _stripLinkDestinations(
      paragraph,
      nodeBoundary,
    );
    final buffer = StringBuffer();
    var last = 0;
    for (final match in _codeSpanPattern.allMatches(
      withoutLinkDestinations,
    )) {
      if (match.start > 0 && withoutLinkDestinations[match.start - 1] == '`') {
        continue;
      }
      buffer.write(withoutLinkDestinations.substring(last, match.start));
      buffer.write(nodeBoundary);
      last = match.end;
    }
    buffer.write(withoutLinkDestinations.substring(last));
    return buffer.toString();
  }).join('\n\n');
  final withoutDisplayMath = inlineStripped.replaceAll(
    _displayMathPattern,
    nodeBoundary,
  );
  return withoutDisplayMath
      .split('\n\n')
      .map((paragraph) => _stripInlineMath(paragraph, nodeBoundary))
      .map(
        (paragraph) =>
            _renderedInlineTextNodes(paragraph, nodeBoundary, linkReferences),
      )
      .toList(growable: false);
}

bool _isLinkReferenceDefinitionLine(String line) {
  if (!m.LinkReferenceDefinitionSyntax().pattern.hasMatch(line)) return false;
  final document = m.Document(encodeHtml: false)..parseLines([line]);
  return document.linkReferences.isNotEmpty;
}

String _stripAllListItemPrefixes(String line) {
  var current = line;
  while (true) {
    final stripped = _stripListItemPrefix(current).line;
    if (stripped == current) return current;
    current = stripped;
  }
}

bool _isSetextHeadingUnderlineLine(List<String> lines, int lineIndex) {
  if (lineIndex == 0) return false;
  final line = _stripAtxHeadingMarkers(
    _stripAllListItemPrefixes(_stripAllBlockquoteMarkers(lines[lineIndex])),
  );
  if (!m.SetextHeaderSyntax().pattern.hasMatch(line)) return false;
  final previousLine = _stripAllListItemPrefixes(
    _stripAllBlockquoteMarkers(lines[lineIndex - 1]),
  );
  return previousLine.trim().isNotEmpty &&
      !_isParagraphBoundaryLine(previousLine, paragraphOpen: false) &&
      _openingFence(previousLine) == null;
}

String _stripAtxHeadingMarkers(String line) {
  final match = m.HeaderSyntax().pattern.firstMatch(line);
  if (match == null) return line;
  final matchedText = match[0]!;
  final openingMarker = match[1]!;
  final openingEnd = matchedText.indexOf(openingMarker) + openingMarker.length;
  final closingMarker = match[2];
  final contentEnd = closingMarker == null
      ? matchedText.length
      : matchedText.lastIndexOf(closingMarker);
  return line.substring(openingEnd, contentEnd).trim();
}

String _searchNodeBoundaryFor(String text) {
  // Choose a private-use character absent from the user's source so temporary
  // separators cannot be mistaken for literal text.
  for (var codePoint = 0xe000; codePoint <= 0xf8ff; codePoint++) {
    final candidate = String.fromCharCode(codePoint);
    if (!text.contains(candidate)) return candidate;
  }
  for (var codePoint = 0xf0000; codePoint <= 0xffffd; codePoint++) {
    final candidate = String.fromCharCode(codePoint);
    if (!text.contains(candidate)) return candidate;
  }
  return '\u{10fffd}';
}

/// Returns text nodes produced by Markdown's inline syntax, leaving literal
/// punctuation searchable.
List<String> _renderedInlineTextNodes(
  String text,
  String nodeBoundary,
  Map<String, m.LinkReference> linkReferences,
) {
  // Link destinations, code spans and math have already been handled by the
  // context-aware passes above. Parse only text-formatting syntax here; split
  // around temporary markers to preserve rendered text-node boundaries.
  final document = m.Document(
    encodeHtml: false,
    withDefaultInlineSyntaxes: false,
    inlineSyntaxes: [
      USyntax(),
      BrSyntax(),
      m.EscapeSyntax(),
      m.DecodeHtmlSyntax(),
      m.LinkSyntax(),
      m.ImageSyntax(),
      m.EmailAutolinkSyntax(),
      m.AutolinkSyntax(),
      m.EmphasisSyntax.asterisk(),
      m.EmphasisSyntax.underscore(),
      m.StrikethroughSyntax(),
    ],
  );
  document.linkReferences.addAll(linkReferences);
  final nodes = document.parseInline(text);
  final result = <String>[];

  void appendText(m.Node node) {
    if (node is m.Text) {
      result.addAll(
        node.text.split(nodeBoundary).where((part) => part.isNotEmpty),
      );
    } else if (node is m.Element) {
      if (node.tag == 'img') return;
      for (final child in node.children ?? const <m.Node>[]) {
        appendText(child);
      }
    }
  }

  for (final node in nodes) {
    appendText(node);
  }
  return result;
}

/// The markdown parser's inline code pattern (see `CodeSyntax`): a run of
/// backticks, non-greedy content ending in a non-backtick, then a
/// same-length run of backticks.
final RegExp _codeSpanPattern = RegExp(r'(`+(?!`))((?:.|\n)*?[^`])\1(?!`)');

/// Display math (`$$...$$`) pattern used by the search stripper.
final RegExp _displayMathPattern = RegExp(r'\$\$[\s\S]*?\$\$');

String _stripInlineMath(String text, String nodeBoundary) {
  final buffer = StringBuffer();
  var last = 0;
  for (final match in RegExp(LatexSyntax.latexPattern).allMatches(text)) {
    final value = match[0]!;
    if (value == r'\(' || value == r'\[') continue;
    if (_hasEscapedBackslash(text, match.start)) continue;
    if (value.startsWith(r'$') &&
        !value.startsWith(r'$$') &&
        _isCrossPairedInlineDollar(text, match.start, value)) {
      continue;
    }
    buffer.write(text.substring(last, match.start));
    buffer.write(nodeBoundary);
    last = match.end;
  }
  buffer.write(text.substring(last));
  return buffer.toString();
}

String _stripLinkDestinations(String text, String nodeBoundary) {
  final buffer = StringBuffer();
  final bracketOpeners = <int>[];
  final codeSpans = _codeSpanPattern.allMatches(text).where((match) {
    return match.start == 0 || text[match.start - 1] != '`';
  }).toList();
  // Link destinations are parsed before inline code spans by the renderer.
  // Keep raw parentheses in the destination map even when backticks in a
  // destination would otherwise make the code-span pass skip its closer.
  final matchingParens = _matchingLinkParens(text);
  final nextWhitespace = _nextMatchingIndex(text, _isLinkWhitespace);
  final nextNonWhitespace = _nextMatchingIndex(
    text,
    (value, index) => !_isLinkWhitespace(value, index),
  );
  final nextUnescapedAngleBracket = _nextUnescapedAngleBracket(text);
  var last = 0;
  var index = 0;
  var codeSpanIndex = 0;
  var failedFallbackScannedTo = -1;
  while (index < text.length) {
    while (codeSpanIndex < codeSpans.length &&
        codeSpans[codeSpanIndex].end <= index) {
      codeSpanIndex++;
    }
    if (codeSpanIndex < codeSpans.length &&
        codeSpans[codeSpanIndex].start == index) {
      index = codeSpans[codeSpanIndex].end;
      codeSpanIndex++;
      continue;
    }
    if (text[index] == r'\' && index + 1 < text.length) {
      index += 2;
      continue;
    }
    if (text[index] == '[') {
      bracketOpeners.add(index);
      index++;
      continue;
    }
    if (text[index] != ']' || bracketOpeners.isEmpty) {
      index++;
      continue;
    }
    final linkOpener = bracketOpeners.removeLast();
    final openParen = index + 1;
    if (openParen >= text.length || text[openParen] != '(') {
      index++;
      continue;
    }
    var destinationEnd = matchingParens[openParen];
    if (destinationEnd != null &&
        (_hasInvalidBareDestinationAngle(
              text,
              openParen,
              destinationEnd,
              nextWhitespace,
              nextNonWhitespace,
              nextUnescapedAngleBracket,
            ) ||
            _hasInvalidMappedLinkTail(
              text,
              openParen,
              destinationEnd,
              nextWhitespace,
              nextNonWhitespace,
            ))) {
      index++;
      continue;
    }
    if (destinationEnd == null ||
        !_isValidInlineLink(text, linkOpener, destinationEnd)) {
      if (openParen < failedFallbackScannedTo &&
          !_hasLinkTitleAfterWhitespace(
            text,
            openParen,
            nextWhitespace,
            nextNonWhitespace,
          )) {
        index++;
        continue;
      }
      final linkScan = _linkDestinationEnd(text, openParen);
      destinationEnd = linkScan.end;
      if (destinationEnd == null) {
        failedFallbackScannedTo = linkScan.scannedTo;
        index++;
        continue;
      }
      if (!_isValidInlineLink(text, linkOpener, destinationEnd)) {
        index++;
        continue;
      }
    }
    if (linkOpener >= last) {
      final isImage = linkOpener > 0 &&
          text[linkOpener - 1] == '!' &&
          !_hasEscapedBackslash(text, linkOpener - 1);
      // Link punctuation and destinations are not rendered as text. Keep the
      // link label so it can still be searched, but omit image alt text: the
      // Markdown renderer produces an image widget rather than a text span.
      buffer.write(text.substring(last, isImage ? linkOpener - 1 : linkOpener));
      buffer.write(nodeBoundary);
      if (!isImage) {
        buffer.write(text.substring(linkOpener + 1, index));
        buffer.write(nodeBoundary);
      }
    } else {
      // Invalidly nested links can make an inner link consume part of the
      // outer source range. Preserve that remaining literal syntax rather
      // than slicing before the already-emitted content.
      buffer.write(text.substring(last, openParen));
    }
    last = destinationEnd;
    index = destinationEnd;
  }
  buffer.write(text.substring(last));
  return buffer.toString();
}

List<int> _nextMatchingIndex(String text, bool Function(String, int) matches) {
  final next = List<int>.filled(text.length + 1, text.length);
  var nextIndex = text.length;
  for (var index = text.length - 1; index >= 0; index--) {
    if (matches(text, index)) nextIndex = index;
    next[index] = nextIndex;
  }
  return next;
}

List<int> _nextUnescapedAngleBracket(String text) {
  final unescapedAngles = List<bool>.filled(text.length, false);
  var index = 0;
  while (index < text.length) {
    if (text[index] == r'\' && index + 1 < text.length) {
      index += 2;
      continue;
    }
    if (text[index] == '<' || text[index] == '>') {
      unescapedAngles[index] = true;
    }
    index++;
  }

  final next = List<int>.filled(text.length + 1, text.length);
  var nextIndex = text.length;
  for (var cursor = text.length - 1; cursor >= 0; cursor--) {
    if (unescapedAngles[cursor]) nextIndex = cursor;
    next[cursor] = nextIndex;
  }
  return next;
}

bool _hasInvalidBareDestinationAngle(
  String text,
  int openParen,
  int destinationEnd,
  List<int> nextWhitespace,
  List<int> nextNonWhitespace,
  List<int> nextUnescapedAngleBracket,
) {
  final destinationStart = nextNonWhitespace[openParen + 1];
  if (destinationStart >= destinationEnd || text[destinationStart] == '<') {
    return false;
  }
  final whitespaceIndex = nextWhitespace[openParen + 1];
  final bareEnd =
      whitespaceIndex < destinationEnd ? whitespaceIndex : destinationEnd;
  return nextUnescapedAngleBracket[openParen + 1] < bareEnd;
}

bool _hasInvalidMappedLinkTail(
  String text,
  int openParen,
  int destinationEnd,
  List<int> nextWhitespace,
  List<int> nextNonWhitespace,
) {
  final destinationStart = nextNonWhitespace[openParen + 1];
  if (destinationStart < destinationEnd && text[destinationStart] == '<') {
    return false;
  }
  final whitespaceIndex = nextWhitespace[openParen + 1];
  if (whitespaceIndex >= destinationEnd) return false;
  final titleStart = nextNonWhitespace[whitespaceIndex + 1];
  if (titleStart >= destinationEnd) return true;
  final titleDelimiter = text[titleStart];
  if (titleDelimiter == ')') return false;
  return titleDelimiter != '"' &&
      titleDelimiter != "'" &&
      titleDelimiter != '(';
}

bool _hasLinkTitleAfterWhitespace(
  String text,
  int openParen,
  List<int> nextWhitespace,
  List<int> nextNonWhitespace,
) {
  final contentStart = nextNonWhitespace[openParen + 1];
  if (contentStart < text.length && text[contentStart] == '<') return true;
  final whitespaceIndex = nextWhitespace[openParen + 1];
  if (whitespaceIndex >= text.length) return false;
  final titleStart = nextNonWhitespace[whitespaceIndex + 1];
  if (titleStart >= text.length) return false;
  return text[titleStart] == '"' ||
      text[titleStart] == "'" ||
      text[titleStart] == '(';
}

Map<int, int> _matchingLinkParens(String text) {
  final matching = <int, int>{};
  final openParens = <int>[];
  for (var index = 0; index < text.length; index++) {
    if (text[index] == r'\' && index + 1 < text.length) {
      index++;
      continue;
    }
    if (text[index] == '(') {
      openParens.add(index);
    } else if (text[index] == ')' && openParens.isNotEmpty) {
      matching[openParens.removeLast()] = index + 1;
    }
  }
  return matching;
}

({int? end, int scannedTo}) _linkDestinationEnd(String text, int openParen) {
  var index = openParen + 1;
  while (_isLinkWhitespace(text, index)) {
    index++;
  }
  if (index >= text.length) return (end: null, scannedTo: index);

  if (text[index] == '<') {
    index++;
    while (index < text.length) {
      final char = text[index];
      if (char == r'\' && index + 1 < text.length) {
        index += 2;
        continue;
      }
      if (char == '<' || char == '\n' || char == '\r' || char == '\f') {
        return (end: null, scannedTo: index);
      }
      if (char == '>') {
        index++;
        return _linkTitleOrCloseParen(text, index);
      }
      index++;
    }
    return (end: null, scannedTo: index);
  }

  var depth = 1;
  while (index < text.length) {
    final char = text[index];
    if (char == r'\' && index + 1 < text.length) {
      index += 2;
      continue;
    }
    if (_isLinkWhitespace(text, index)) {
      return _linkTitleOrCloseParen(text, index);
    }
    if (char == '<' || char == '>') {
      return (end: null, scannedTo: index);
    }
    if (char == '(') depth++;
    if (char == ')') {
      depth--;
      if (depth == 0) {
        return (end: index + 1, scannedTo: index + 1);
      }
    }
    index++;
  }
  return (end: null, scannedTo: index);
}

({int? end, int scannedTo}) _linkTitleOrCloseParen(String text, int index) {
  while (_isLinkWhitespace(text, index)) {
    index++;
  }
  if (index >= text.length) return (end: null, scannedTo: index);
  if (text[index] == ')') return (end: index + 1, scannedTo: index + 1);

  final titleDelimiter = text[index];
  if (titleDelimiter != '"' && titleDelimiter != "'" && titleDelimiter != '(') {
    return (end: null, scannedTo: index);
  }
  final closingDelimiter = titleDelimiter == '(' ? ')' : titleDelimiter;
  index++;
  while (index < text.length) {
    if (text[index] == r'\' && index + 1 < text.length) {
      index += 2;
      continue;
    }
    if (text[index] == closingDelimiter) {
      index++;
      while (_isLinkWhitespace(text, index)) {
        index++;
      }
      if (index < text.length && text[index] == ')') {
        return (end: index + 1, scannedTo: index + 1);
      }
      return (end: null, scannedTo: index);
    }
    index++;
  }
  return (end: null, scannedTo: index);
}

bool _isLinkWhitespace(String text, int index) {
  if (index >= text.length) return false;
  return switch (text.codeUnitAt(index)) {
    0x20 || 0x09 || 0x0A || 0x0B || 0x0D || 0x0C => true,
    _ => false,
  };
}

bool _isValidInlineLink(String text, int opener, int end) {
  final nodes =
      m.Document(encodeHtml: false).parseInline(text.substring(opener, end));
  if (nodes.length != 1 || nodes.single is! m.Element) return false;
  final element = nodes.single as m.Element;
  return element.tag == 'a' || element.tag == 'img';
}

/// Strips one leading blockquote marker (`>`), with up to 3 leading spaces
/// and an optional space or tab after it, from [line]. Returns [line] unchanged
/// when it is not a blockquote line.
String _stripBlockquoteMarker(String line) {
  var i = 0;
  // CommonMark allows up to 3 leading spaces before the '>'.
  while (i < line.length && i < 3 && line[i] == ' ') {
    i++;
  }
  if (i >= line.length || line[i] != '>') return line;
  i++; // consume '>'
  if (i < line.length && (line[i] == ' ' || line[i] == '\t')) {
    i++; // optional whitespace after '>'
  }
  return line.substring(i);
}

String _stripAllBlockquoteMarkers(String line) {
  var current = line;
  while (true) {
    final stripped = _stripBlockquoteMarker(current);
    if (stripped == current) return current;
    current = stripped;
  }
}

int _blockquoteMarkerDepth(String line) {
  var current = line;
  var depth = 0;
  while (true) {
    final stripped = _stripBlockquoteMarker(current);
    if (stripped == current) return depth;
    current = stripped;
    depth++;
  }
}

/// A [TextNode] that highlights every case-insensitive occurrence of the
/// search query within its own text.
///
/// The surrounding markdown structure (headings, emphasis, links, math, ...)
/// is preserved because only the text node's content is split into
/// highlighted spans.
///
/// [startGlobalIndex] is the global index (into the search's flat match list)
/// of the first occurrence inside this node; the occurrence whose global
/// index equals [currentGlobalIndex] is drawn as the "current" match.
class SearchHighlightTextNode extends SpanNode {
  final String text;
  final String lowerQuery;
  final int startGlobalIndex;
  final int currentGlobalIndex;

  SearchHighlightTextNode({
    required this.text,
    required this.lowerQuery,
    required this.startGlobalIndex,
    required this.currentGlobalIndex,
    required TextStyle? baseStyle,
  }) {
    style = baseStyle;
  }

  @override
  InlineSpan build() {
    final effectiveStyle = style?.merge(parentStyle);
    // An empty query must not loop forever (indexOf('') matches everywhere).
    if (lowerQuery.isEmpty) {
      return TextSpan(text: text, style: effectiveStyle);
    }
    final spans = <InlineSpan>[];
    final folded = _foldSearchText(text);
    var start = 0;
    var sourceStart = 0;
    var ordinal = 0;
    while (true) {
      final idx = folded.text.indexOf(lowerQuery, start);
      if (idx == -1) break;
      final matchStart = folded.sourceStarts[idx];
      final matchEnd = folded.sourceEnds[idx + lowerQuery.length - 1];
      final highlightStart =
          matchStart < sourceStart ? sourceStart : matchStart;
      final highlightEnd =
          matchEnd < highlightStart ? highlightStart : matchEnd;
      if (highlightStart > sourceStart) {
        spans.add(
          TextSpan(
            text: text.substring(sourceStart, highlightStart),
            style: effectiveStyle,
          ),
        );
      }
      final isCurrent = startGlobalIndex + ordinal == currentGlobalIndex;
      spans.add(
        TextSpan(
          text: text.substring(highlightStart, highlightEnd),
          style: effectiveStyle?.copyWith(
            backgroundColor: isCurrent ? Colors.orangeAccent : Colors.yellow,
            color: Colors.black87,
            fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      );
      ordinal++;
      start = idx + lowerQuery.length;
      sourceStart = highlightEnd;
    }
    if (sourceStart < text.length) {
      spans.add(
        TextSpan(text: text.substring(sourceStart), style: effectiveStyle),
      );
    }
    return TextSpan(children: spans);
  }
}

/// The folded search text plus a source range for each folded UTF-16 unit.
/// Multiple folded units can map to one source character, as with U+0130.
class _FoldedSearchText {
  final String text;
  final List<int> sourceStarts;
  final List<int> sourceEnds;

  const _FoldedSearchText(this.text, this.sourceStarts, this.sourceEnds);
}

/// Lowercases text while retaining the original UTF-16 range for each folded
/// code unit. Dart's lowercase conversion is simple (one-code-point) on some
/// runtimes and full (expanding) on others, so spell out U+0130's Unicode
/// default lowercase mapping to keep search behavior consistent.
_FoldedSearchText _foldSearchText(String source) {
  final folded = _lowerSearchText(source);
  final sourceStarts = <int>[];
  final sourceEnds = <int>[];
  var sourceOffset = 0;

  for (final rune in source.runes) {
    final originalLength = rune > 0xFFFF ? 2 : 1;
    final originalEnd = sourceOffset + originalLength;
    final lower = _lowercaseSearchRune(rune);
    for (var index = 0; index < lower.length; index++) {
      sourceStarts.add(sourceOffset);
      sourceEnds.add(originalEnd);
    }
    sourceOffset = originalEnd;
  }

  return _FoldedSearchText(folded, sourceStarts, sourceEnds);
}

String _lowerSearchText(String source) =>
    source.replaceAll('\u0130', 'i\u0307').toLowerCase();

String _lowercaseSearchRune(int rune) =>
    rune == 0x0130 ? 'i\u0307' : String.fromCharCode(rune).toLowerCase();

/// Renders inline code the same way the library's [CodeNode] does, but as a
/// plain (non-element) span that never accepts child text nodes.
///
/// The library's [CodeNode] is an [ElementNode], so its content is still
/// visited — which would make the search generator count (and try to
/// highlight) text inside inline code or fenced code blocks even though that
/// text is never painted. Code content is rendered by dedicated widgets, so
/// it must never contribute to the highlight ordinals.
class _SearchCodeNode extends SpanNode {
  final String text;

  _SearchCodeNode(this.text, CodeConfig codeConfig) {
    style = codeConfig.style;
  }

  @override
  InlineSpan build() => TextSpan(text: text, style: style?.merge(parentStyle));
}

/// Builds a [MarkdownGenerator] that renders the search [query]'s occurrences
/// highlighted inside the markdown text while keeping the markdown structure
/// intact.
///
/// Matches are matched again inside every text node, so raw offsets do not
/// need to survive markdown parsing. [messageFirstMatchIndex] is the global
/// index (into the search's flat match list) of this message's first match;
/// [occurrenceOffset] is how many occurrences appeared in earlier text
/// segments of the same message. Together they align the "current" (orange)
/// highlight with the navigation cursor across messages and segments.
MarkdownGenerator buildSearchMarkdownGenerator({
  required String query,
  required int messageFirstMatchIndex,
  required int occurrenceOffset,
  required int currentMatchIndex,
}) {
  final lowerQuery = _lowerSearchText(query);
  var counter = occurrenceOffset;
  return MarkdownGenerator(
    inlineSyntaxList: [LatexSyntax(), BrSyntax(), USyntax()],
    blockSyntaxList: [DisplayMathBlockSyntax()],
    generators: [
      latexGenerator,
      uGenerator,
      // Inline/fenced code must not be counted or highlighted: the library's
      // CodeNode accepts (and discards) child text nodes, which would advance
      // the ordinal counter for content that can never be painted.
      SpanNodeGeneratorWithTag(
        tag: MarkdownTag.code.name,
        generator: (e, config, visitor) =>
            _SearchCodeNode(e.textContent, config.code),
      ),
    ],
    textGenerator: (node, config, visitor) {
      if (node is! m.Text) return null;
      final count = countOccurrences(node.text, lowerQuery);
      final startIndex = counter;
      counter += count;
      if (count == 0) return null;
      return SearchHighlightTextNode(
        text: node.text,
        lowerQuery: lowerQuery,
        startGlobalIndex: messageFirstMatchIndex + startIndex,
        currentGlobalIndex: currentMatchIndex,
        baseStyle: config.p.textStyle,
      );
    },
  );
}

/// A custom [H1Config] that removes the bottom divider line.
/// Accepts an optional [style] to preserve dark-mode text color.
class NoDividerH1Config extends H1Config {
  const NoDividerH1Config({super.style});

  @override
  HeadingDivider? get divider => null;
}

/// A custom [H2Config] that removes the bottom divider line.
/// Accepts an optional [style] to preserve dark-mode text color.
class NoDividerH2Config extends H2Config {
  const NoDividerH2Config({super.style});

  @override
  HeadingDivider? get divider => null;
}

/// A custom [H3Config] that removes the bottom divider line.
/// Accepts an optional [style] to preserve dark-mode text color.
class NoDividerH3Config extends H3Config {
  const NoDividerH3Config({super.style});

  @override
  HeadingDivider? get divider => null;
}

/// Builds a [MarkdownConfig] suitable for the current brightness.
///
/// [isDark] controls whether dark or default markdown styling is used.
/// The [PreConfig] for code blocks is overridden to use [draculaTheme]
/// with a background colour that matches the brightness.
///
/// Headers h1/h2/h3 use custom configs that remove the bottom divider
/// line (light gray `---` under each heading), while the thematic break
/// (`---` in markdown) remains unaffected. Dark-mode text colour is
/// preserved by passing the dark config's style when applicable.

/// Wraps a [Table] widget in a horizontally scrollable container so that
/// wide tables can be dragged/scrolled left-right without affecting the
/// layout of other markdown content. The container clips to prevent
/// overflow beyond the chat bubble boundary.
Widget _wrapTableWithHorizontalScroll(Widget child) {
  return SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.hardEdge,
    child: child,
  );
}

MarkdownConfig buildMarkdownConfig({
  required bool isDark,
  bool isStreaming = false,
  String? streamingText,
  StreamingFenceInfoCache? streamingFenceInfoCache,
}) {
  final base =
      isDark ? MarkdownConfig.darkConfig : MarkdownConfig.defaultConfig;
  return base.copy(
    configs: [
      codeBlockPreConfig(
        isDark: isDark,
        isStreaming: isStreaming,
        streamingText: streamingText,
        streamingFenceInfoCache: streamingFenceInfoCache,
      ),
      TableConfig(wrapper: _wrapTableWithHorizontalScroll),
      if (isDark) ...[
        NoDividerH1Config(style: H1Config.darkConfig.style),
        NoDividerH2Config(style: H2Config.darkConfig.style),
        NoDividerH3Config(style: H3Config.darkConfig.style),
      ] else ...[
        const NoDividerH1Config(),
        const NoDividerH2Config(),
        const NoDividerH3Config(),
      ],
    ],
    incrementalConfigKey: (isDark, isStreaming),
  );
}

/// Builds the [MarkdownConfig] used to render a single chat message.
///
/// Only the message that is currently being generated
/// ([messageId] == [streamingMsgId] while [conversationIsStreaming]) uses
/// the streaming config, which shows a loading placeholder for mermaid
/// code blocks. Every other message uses the regular config so that
/// already-rendered mermaid diagrams keep their rendered state and are
/// NOT rebuilt (or shown as "正在生成...") when a new message starts
/// streaming.
///
/// [streamingText] is the message's raw text at the current stream
/// position; it lets the streaming config render mermaid blocks whose
/// fence has already closed (only the still-open trailing block keeps the
/// loading placeholder).
MarkdownConfig buildMessageMarkdownConfig({
  required bool isDark,
  required bool conversationIsStreaming,
  required String? streamingMsgId,
  required String messageId,
  String? streamingText,
  StreamingFenceInfoCache? streamingFenceInfoCache,
}) {
  final isThisMessageStreaming =
      conversationIsStreaming && streamingMsgId == messageId;
  return buildMarkdownConfig(
    isDark: isDark,
    isStreaming: isThisMessageStreaming,
    streamingText: isThisMessageStreaming ? streamingText : null,
    streamingFenceInfoCache:
        isThisMessageStreaming ? streamingFenceInfoCache : null,
  );
}
