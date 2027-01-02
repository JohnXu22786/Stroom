// Adapted from dsh-Go c7a17b1, MarkdownBody. See NOTICE.md (AGPL-3.0,
// portions from PiPilot, MIT, Copyright (c) 2026 CikeSeven).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderMetaData, RenderParagraph;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/code_block_source_widget.dart';
import 'package:stroom/widgets/html_code_block_widget.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';
import 'package:stroom/widgets/science/scientific_diagram.dart';
import 'package:stroom/widgets/science/science_renderer.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:stroom/widgets/intelligent_ui/intelligent_ui_block.dart';

import 'intelligent_ui_scope.dart';
import 'intelligent_ui_fences.dart';
import 'chat_markdown_table.dart';
import 'markdown_math.dart';
import 'live_markdown_preview.dart';
import 'math_syntax.dart';
import 'preview.dart';
import 'source_selection.dart';
import 'stream_repair.dart';
import 'table_syntax.dart';

typedef ChatSearch = ({String query, int start, int current});

const _streamingCursorSentinel = '\uE000\uE001\uE002\uE003';

/// dsh-Go's message preparation and gpt_markdown rendering for both the
/// transcript and Select text. Selection offsets always use the raw input.
class ChatMarkdown extends StatefulWidget {
  const ChatMarkdown({
    super.key,
    required this.data,
    this.streaming = false,
    this.livePreview,
    this.plainText,
    this.selectable = true,
    this.incremental = false,
    this.incrementalKey,
    this.incrementalAppend,
    this.incrementalSequence,
    this.incrementalInitialUpdateCount = 0,
    this.fullTextOnInvalidation,
    this.search,
    this.secondary = false,
    this.sharedSelection = false,
  });
  final String data;
  final TextSpan? plainText;
  final LiveMarkdownPreview? livePreview;
  final bool streaming, selectable, incremental, secondary;
  // This fragment is rendered inside a parent SourceSelection that owns the
  // source coordinates for several Markdown and Intelligent UI children.
  final bool sharedSelection;
  final Object? incrementalKey;
  final int? incrementalSequence;
  final int incrementalInitialUpdateCount;
  final String? incrementalAppend;
  final ValueGetter<String>? fullTextOnInvalidation;
  final ChatSearch? search;
  // The search parser treats unescaped pairs of dollars as math. After
  // normalization only literal prices remain, so keep them searchable.
  static final _optionPrefix = RegExp(
    r'^((?:>[ \t]*)*(?:(?:[-+*]|\d+[.)])[ \t]+)?)(?:\[[xX ]\]|\([xX ]\)) ',
    multiLine: true,
  );
  static String searchSource(String text) {
    if (text.contains('<'))
      text = SourceProjection(text, search: true).withoutTags;
    return withoutTableBorders(
      normalizeMath(text, search: true)
          .replaceAll(r'\$', r'$')
          .replaceAll(r'$', '&#36;')
          .replaceAllMapped(_optionPrefix, (m) => m[1]!),
    );
  }

  static String prepareSource(
    String text, {
    bool streaming = false,
    bool showCursor = false,
    String? cursorSentinel,
  }) {
    final source = boldTableHeaders(normalizeMath(text, streaming: streaming));
    if (!streaming) return source;
    final repaired = repairStreamingMarkdown(source);
    return showCursor
        ? _withCursor(repaired, cursorSentinel ?? cursorSentinelFor(text))
        : repaired;
  }

  static String cursorSentinelFor(String text) {
    var sentinel = _streamingCursorSentinel;
    while (text.contains(sentinel)) {
      sentinel += '\uE004';
    }
    return sentinel;
  }

  static String _withCursor(String text, String sentinel) {
    // Leave open code/math fences intact; the caller puts the cursor after
    // the opaque block instead of making it part of copied source.
    if (openStreamingFence(text) != null) return text;
    final last = text.substring(text.lastIndexOf('\n') + 1).trim();
    if (RegExp(r'^(?:>\s*)?(?:`{3,}|~{3,})\s*$').hasMatch(last) ||
        last.endsWith(r'\]')) {
      return '$text\n$sentinel';
    }
    if (last.length > 1 && last.startsWith('|') && last.endsWith('|')) {
      final pipe = text.lastIndexOf('|');
      return '${text.substring(0, pipe).trimRight()} $sentinel '
          '${text.substring(pipe)}';
    }
    return '$text$sentinel';
  }

  static final _defaultCursorPatterns = [
    InlinePattern(
      pattern: RegExp(RegExp.escape(_streamingCursorSentinel)),
      builder: (context, match, style) => _cursorSpan(style),
    ),
  ];

  static List<InlinePattern> _patternsForCursor(String sentinel) =>
      sentinel == _streamingCursorSentinel
          ? _defaultCursorPatterns
          : [
              InlinePattern(
                pattern: RegExp(RegExp.escape(sentinel)),
                builder: (context, match, style) => _cursorSpan(style),
              ),
            ];

  static final _cursorMarker = Object();

  /// A live cursor and real inline objects both appear as U+FFFC. Only
  /// remove the final placeholder when its render subtree contains our cursor.
  static String outlineText(RenderParagraph paragraph) {
    final text = paragraph.text.toPlainText();
    if (!text.endsWith('\uFFFC')) return text;
    var hasCursor = false;
    void visit(RenderObject child) {
      if (child is RenderMetaData && identical(child.metaData, _cursorMarker)) {
        hasCursor = true;
      } else if (!hasCursor) {
        child.visitChildren(visit);
      }
    }

    final last = paragraph.lastChild;
    if (last != null) visit(last);
    return hasCursor ? text.substring(0, text.length - 1) : text;
  }

  static WidgetSpan _cursorSpan(TextStyle style) {
    final fontSize = style.fontSize ?? 16;
    final height = fontSize * (style.height ?? 1.6) * 0.66;
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Padding(
        padding: const EdgeInsets.only(left: 2),
        child: SelectionContainer.disabled(
          child: MetaData(
            metaData: _cursorMarker,
            child: RepaintBoundary(child: _StreamingCursor(height: height)),
          ),
        ),
      ),
    );
  }

  static final _themes = Expando<GptMarkdownThemeData>('chatMarkdown');
  static GptMarkdownThemeData _themeFor(ThemeData theme) =>
      _themes[theme] ??= _buildTheme(theme);
  static TableStyle _tableStyleFor(ColorScheme colors) => TableStyle(
        borderColor: colors.outlineVariant.withValues(alpha: .55),
        borderWidth: 1,
        borderRadius: const Radius.circular(12),
        headerBackground: colors.surfaceContainerHigh,
        cellPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        columnWidth: const MinColumnWidth(
          IntrinsicColumnWidth(),
          FixedColumnWidth(260),
        ),
        overflow: TableOverflow.scroll,
      );
  static TableStyle _fallbackTableStyleFor(ColorScheme colors) =>
      _tableStyleFor(colors).copyWith(
        // The package's HTML renderer paints header and stripe fills as full
        // row rectangles, outside its rounded outline. Keep the outline and
        // header hierarchy when spans require that renderer.
        headerBackground: Colors.transparent,
        headerTextStyle: const TextStyle(fontWeight: FontWeight.w600),
      );
  static GptMarkdownThemeData _buildTheme(ThemeData theme) {
    final colors = theme.colorScheme;
    TextStyle heading(double size, {double height = 1.45}) => TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w600,
          height: height,
          color: colors.onSurface,
          leadingDistribution: TextLeadingDistribution.even,
        );
    return GptMarkdownThemeData(
      brightness: theme.brightness,
      h1: heading(20, height: 1.4),
      h2: heading(18, height: 1.4),
      h3: heading(16.5),
      h4: heading(16),
      h5: heading(15),
      h6: heading(15),
      hrLineThickness: .5,
      hrLineColor: colors.outlineVariant,
      hrLinePadding: const EdgeInsets.symmetric(vertical: 12),
      linkColor: colors.primary,
      linkHoverColor: colors.primary,
      autoAddDividerLineAfterH1: false,
      inlineCode: InlineCodeStyle(
        fontFamily: 'monospace',
        fontSizeFactor: .875,
        color: colors.onSurface,
        backgroundColor: colors.surfaceContainerHigh,
        borderColor: colors.outlineVariant,
        borderWidth: .5,
        borderRadius: const Radius.circular(4),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      ),
      styleSheet: GptMarkdownStyleSheet(
        blockQuote: BlockQuoteStyle(
          barWidth: 3,
          barColor: colors.outlineVariant,
          barRadius: const Radius.circular(2),
          textStyle: TextStyle(color: colors.onSurfaceVariant),
        ),
        list: ListStyle(
          bulletColor: colors.onSurfaceVariant,
          bulletSize: 5,
          markerTextStyle: TextStyle(color: colors.onSurfaceVariant),
        ),
        link: LinkStyle(
          color: colors.primary,
          hoverColor: colors.primary,
          decoration: TextDecoration.underline,
          decorationThickness: .6,
        ),
        hr: HrStyle(thickness: .5, color: colors.outlineVariant),
        table: _fallbackTableStyleFor(colors),
      ),
    );
  }

  @override
  State<ChatMarkdown> createState() => _ChatMarkdownState();
}

class _ChatMarkdownState extends State<ChatMarkdown> with _ReadingSelection {
  final _selectionOwners = <Object>{};
  final _sealedBlockWidgets = <String, Widget>{};
  Object? _sealedBlockEnvironment;
  Object? _blockCacheKey;
  Widget? _blockCache;
  LiveMarkdownPreview? _live;
  String Function(int, int)? _frozenSlice;
  LiveMarkdownPreview? get _preview => widget.livePreview ?? _live;
  String? _frozen;
  TextSpan? _frozenPlain;
  bool _frozenRaw = false;
  bool? _frozenStreaming;
  int _codeBlockIndex = 0;
  // Active search supplies a shared live excerpt instead of appending here.
  bool get _streaming =>
      _frozenStreaming ??
      (widget.streaming || widget.incremental || widget.livePreview != null);
  (String, String?, ScienceRenderer)? _rawHint;
  String get _data => _preview?.displayFragments.join() ?? widget.data;
  LiveMarkdownPreview? _initial() => widget.incremental
      ? LiveMarkdownPreview(
          widget.fullTextOnInvalidation?.call() ?? widget.data,
          initialUpdates: widget.incrementalInitialUpdateCount,
          lastSequence: widget.incrementalSequence,
        )
      : null;
  @override
  void initState() {
    super.initState();
    _live = _initial();
  }

  @override
  void didUpdateWidget(ChatMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.streaming || oldWidget.incremental) &&
        !widget.streaming &&
        !widget.incremental) {
      _sealedBlockWidgets.clear();
      _blockCacheKey = null;
      _blockCache = null;
    }
    if (!widget.incremental ||
        _live == null ||
        oldWidget.incrementalKey != widget.incrementalKey ||
        widget.incrementalAppend == null) {
      _live = _initial();
    } else if (oldWidget.incrementalSequence != widget.incrementalSequence) {
      final sequence = oldWidget.incrementalSequence;
      if (sequence != null && widget.incrementalSequence == sequence + 1) {
        _live!.append(
          widget.incrementalAppend!,
          sequence: widget.incrementalSequence,
        );
      } else {
        _live = _initial();
      }
    }
  }

  static const _texLanguages = {'math', 'latex', 'tex', 'mhchem'};

  void _prepareRawPreview(String text) {
    final session =
        context.dependOnInheritedWidgetOfExactType<ScienceSession>();
    if (session?.active == false) return;
    final renderer = session?.renderer ?? ScienceRenderer.shared;
    final hint = (text, session?.conversation, renderer);
    if (_rawHint == hint) return;
    _rawHint = hint;
    final fence = openStreamingFence(text);
    if (fence == null) return;
    final isTex = _texLanguages.contains(fence.language);
    if (isTex && !MarkdownMath.isDrawing(fence.code)) return;
    unawaited(renderer.prepare(isTex ? 'latex' : fence.language));
  }

  Widget _code(BuildContext context, String info, String code, bool closed) {
    final blockKey = ValueKey('markdown-code-${_codeBlockIndex++}');
    final name = info.trim().split(RegExp(r'\s+')).first.toLowerCase();
    final language = name.endsWith('-mermaid') ? 'mermaid' : name;
    final pending = !closed && _streaming;
    if (language == pendingMathLanguage)
      return sourceAtom(
        MathSource(source: code, style: Theme.of(context).textTheme.bodyLarge!),
        key: blockKey,
        codeSource: code,
        isDisplayFormula: true,
      );
    final isTeX = _texLanguages.contains(language);
    final drawing = MarkdownMath.isDrawing(code);
    if (isTeX && !drawing) {
      final tex = language == 'mhchem' &&
              !RegExp(r'\\ce\s*\{|^\s*\\pu\s*\{(?:[^{}]|\{[^{}]*\})*\}\s*$')
                  .hasMatch(code)
          ? '\\ce{' + code.trim() + '}'
          : code.trim();
      final style = Theme.of(context).textTheme.bodyLarge!;
      return sourceAtom(
        pending
            ? MathSource(source: code, style: style)
            : MarkdownMath.zoomable(tex, style, true),
        key: blockKey,
        codeSource: code,
        isDisplayFormula: true,
      );
    }
    if (language == 'mermaid' && !pending) {
      return sourceAtom(
        MermaidRenderWidget(mermaidCode: code),
        key: blockKey,
        codeSource: code,
      );
    }
    if (ScienceRenderer.languages.contains(language) || isTeX) {
      return sourceAtom(
        ScientificDiagram(
          language: isTeX ? 'latex' : language,
          source: code,
          streaming: pending,
        ),
        key: blockKey,
        codeSource: code,
        selectionBorderRadius: BorderRadius.circular(8),
      );
    }
    return sourceAtom(
      language == 'html'
          ? HtmlCodeBlockWidget(
              htmlCode: code,
              language: language,
              isStreaming: pending,
            )
          : CodeBlockSourceView(
              code: code,
              language: language,
              isStreaming: pending,
            ),
      key: blockKey,
      codeSource: code,
      selectionBorderRadius: BorderRadius.circular(8),
    );
  }

  Widget _body(
    BuildContext context,
    String text, {
    int start = 0,
    ValueChanged<int>? onMatchEnd,
    bool clipTable = false,
    bool showCursor = true,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = widget.secondary
        ? theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)
        : theme.textTheme.bodyLarge?.copyWith(color: colors.onSurface);
    final search = widget.search;
    final cursorRequested = showCursor && _streaming && search == null;
    final cursorSentinel =
        cursorRequested ? ChatMarkdown.cursorSentinelFor(text) : null;
    var prepared = ChatMarkdown.prepareSource(
      text,
      streaming: _streaming,
      showCursor: cursorSentinel != null,
      cursorSentinel: cursorSentinel,
    );
    final cursorOutsideFence =
        cursorSentinel != null && !prepared.contains(cursorSentinel);
    final directives = <InlineDirective>[];
    final autoHighlights = <int, List<(int, int, bool)>>{};
    var autoIndex = 0;
    TextSpan marked(String text, TextStyle style, bool active) => TextSpan(
          text: text,
          style: style.copyWith(
            backgroundColor: active ? Colors.orangeAccent : Colors.yellow,
            color: Colors.black87,
            fontWeight: active ? FontWeight.bold : FontWeight.normal,
          ),
        );

    if (search != null && search.query.isNotEmpty) {
      var projection = SourceProjection(prepared, search: true);
      final expanded = projection.searchMarkup;
      if (expanded != prepared) {
        prepared = expanded;
        projection = SourceProjection(prepared, search: true);
      }
      final hits = projection.matches(search.query);
      var open = '\uE680', close = '\uE681';
      while (prepared.contains(open)) {
        open += '\uE680';
      }
      while (prepared.contains(close)) {
        close += '\uE681';
      }
      final output = StringBuffer();
      var cursor = 0, index = start;
      var url = 0;
      for (final hit in hits) {
        final active = index++ == search.current;
        void highlight(int start, int end) {
          if (start >= end) return;
          output
            ..write(prepared.substring(cursor, start))
            ..write(start == hit.start ? hit.before : '')
            ..write(open)
            ..write(active ? '1' : '0')
            ..write(
              start == hit.start && end == hit.end
                  ? hit.visible
                  : prepared.substring(start, end),
            )
            ..write(close)
            ..write(end == hit.end ? hit.after : '');
          cursor = end;
        }

        // A single search occurrence can include prose and one or more
        // links. Decorate the URL span without editing its destination.
        var from = hit.start;
        while (url < projection.autoLinks.length) {
          final link = projection.autoLinks[url];
          if (link.start >= hit.end) break;
          if (link.end <= from) {
            url++;
            continue;
          }
          highlight(from, link.start);
          final a = from.clamp(link.start, link.end);
          final b = hit.end.clamp(link.start, link.end);
          (autoHighlights[url] ??= []).add((
            a - link.start,
            b - link.start,
            active,
          ));
          from = b;
          if (from == hit.end) break;
          url++;
        }
        highlight(from, hit.end);
      }
      onMatchEnd?.call(index);
      output.write(prepared.substring(cursor));
      prepared = output.toString();
      directives.add(
        InlineDirective(
          open: open,
          close: close,
          builder: (context, payload, style) {
            final active = payload.startsWith('1');
            return marked(payload.substring(1), style, active);
          },
        ),
      );
    }
    final tableSource = clipTable ? _singleTable(prepared, directives) : null;
    // The engine's image builder omits alt text. Read it from the same
    // source intervals used by selection, only when an image is built.
    late final labels = SourceProjection(text).imageLabels;
    final imageIndexes = <String, int>{};
    String? tappedAlt;
    void openLink(String url) {
      final uri = Uri.tryParse(url);
      if (uri != null &&
          const {'https', 'http', 'mailto'}.contains(uri.scheme)) {
        launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    }

    // If an address occurs twice, a cached first paragraph would skip
    // its builder and shift the following label to the wrong occurrence.
    final repeatedImage = (text.contains('![') ||
            (text.contains('<') && text.toLowerCase().contains('<img'))) &&
        labels.values.any((alts) => alts.length > 1);
    final markdown = GptMarkdownTheme(
      gptThemeData: ChatMarkdown._themeFor(theme),
      child: GptMarkdown(
        prepared,
        // The engine caches unchanged spans across builder changes.
        // Invalidate pending fences and URL-only search highlights.
        key: ValueKey((
          _streaming,
          autoHighlights.isEmpty ? null : (search, start),
          repeatedImage || autoHighlights.isNotEmpty ? prepared : null,
        )),
        style: style,
        followLinkColor: false,
        isStreaming: false,
        inlinePatterns: cursorSentinel == null || cursorOutsideFence
            ? null
            : ChatMarkdown._patternsForCursor(cursorSentinel),
        textDirection: Directionality.of(context),
        inlineDirectives: directives.isEmpty ? null : directives,
        inlineLinkBuilder: autoHighlights.isEmpty
            ? null
            : (link) {
                if (!link.isAutolink) return link.defaultSpan();
                final spans = <InlineSpan>[];
                var cursor = 0;
                final ranges = autoHighlights[autoIndex++];
                if (ranges == null || ranges.last.$2 > link.label.length)
                  return link.defaultSpan();
                for (final (a, b, active) in ranges) {
                  if (cursor < a)
                    spans.add(
                      TextSpan(
                        text: link.label.substring(cursor, a),
                        style: link.style,
                      ),
                    );
                  spans.add(
                    marked(link.label.substring(a, b), link.style, active),
                  );
                  cursor = b;
                }
                if (cursor < link.label.length)
                  spans.add(
                    TextSpan(
                      text: link.label.substring(cursor),
                      style: link.style,
                    ),
                  );
                return link.defaultSpan(children: spans);
              },
        imageBuilder: (context, url, width, height) {
          final current = imageIndexes[url] ?? 0;
          imageIndexes[url] = current + 1;
          final image = labels[url]?.elementAtOrNull(current);
          final alt = image?.alt;
          final target = image?.target;
          void preview() =>
              previewContent(context, (_) => _image(url, null, null, alt));
          // Let gpt_markdown arbitrate pointer taps. Inside a link the
          // engine calls onLinkTap instead of onImageTap.
          return sourceAtom(
            Listener(
              onPointerDown: (_) => tappedAlt = alt,
              child: Semantics(
                label: alt == null
                    ? AppLocalizations.of(context)!.mediaPreview
                    : null,
                button: true,
                child: FocusableActionDetector(
                  mouseCursor: SystemMouseCursors.click,
                  actions: {
                    ActivateIntent: CallbackAction<ActivateIntent>(
                      onInvoke: (_) {
                        if (target == null) {
                          preview();
                        } else {
                          openLink(target);
                        }
                        return null;
                      },
                    ),
                  },
                  child: Builder(
                    builder: (context) => DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        border: Focus.of(context).hasFocus
                            ? Border.all(
                                color: Theme.of(context).colorScheme.primary,
                                width: 2,
                              )
                            : null,
                      ),
                      child: _image(url, width, height, alt),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        onImageTap: (url) {
          final alt = tappedAlt ?? labels[url]?.firstOrNull?.alt;
          previewContent(context, (_) => _image(url, null, null, alt));
        },
        onLinkTap: (url, title) => openLink(url),
        checkboxBuilder: (_, checked, label, _) => _option(checked, label),
        radioOptionBuilder: (_, checked, label, _) =>
            _option(checked, label, radio: true),
        codeBuilder: _code,
        tableBuilder: tableSource == null
            ? null
            : (context, rows, _, config) => ChatMarkdownTable(
                  rows: rows,
                  source: tableSource,
                  config: config,
                  style: ChatMarkdown._tableStyleFor(theme.colorScheme),
                ),
        inlineLatexBuilder: MarkdownMath.inline,
        blockLatexBuilder: MarkdownMath.block,
      ),
    );
    if (!cursorOutsideFence) return markdown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        markdown,
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text.rich(
            TextSpan(
              children: [ChatMarkdown._cursorSpan(style ?? const TextStyle())],
            ),
          ),
        ),
      ],
    );
  }

  MdTable? _singleTable(String source, List<InlineDirective> directives) {
    if (RegExp(r'<\s*table\b', caseSensitive: false).hasMatch(source)) {
      return null;
    }
    final masked =
        directives.isEmpty ? source : maskInlineDirectives(source, directives);
    final tables = <MdTable>[];
    void visit(List<MdNode> nodes) {
      for (final node in nodes) {
        switch (node) {
          case MdTable():
            tables.add(node);
          case MdBlockQuote(:final children):
          case MdHeading(:final children):
          case MdParagraph(:final children):
          case MdCheckbox(:final children):
          case MdRadio(:final children):
            visit(children);
          case MdUnorderedList(:final items):
          case MdOrderedList(:final items):
            for (final item in items) {
              visit(item.children);
            }
          default:
            break;
        }
      }
    }

    visit(Plusparse.parse(masked).children);
    return tables.length == 1 ? tables.single : null;
  }

  // The package's default controls expect a material_ui Material ancestor.
  // Chat uses Flutter Material and these model-generated options are read-only.
  Widget _option(bool checked, Widget label, {bool radio = false}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            checked: checked,
            inMutuallyExclusiveGroup: radio,
            child: Icon(
              radio
                  ? (checked
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked)
                  : (checked
                      ? Icons.check_box_outlined
                      : Icons.check_box_outline_blank),
              size: 18,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(child: label),
        ],
      );

  Widget _image(String url, double? width, double? height, String? alt) {
    double? bounded(double? value) =>
        value != null && value.isFinite && value > 0
            ? value.clamp(1.0, 2048.0)
            : null;
    width = bounded(width);
    height = bounded(height);
    final uri = Uri.tryParse(url);
    final label = alt ?? AppLocalizations.of(context)!.chatImageLoadFailed;
    final error = Semantics(
      label: label,
      image: true,
      excludeSemantics: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [const Icon(Icons.broken_image_outlined), Text(label)],
      ),
    );
    if (uri == null) return error;
    final network = uri.scheme == 'https' || uri.scheme == 'http';
    final asset = uri.scheme.isEmpty;
    if (uri.path.toLowerCase().endsWith('.svg')) {
      if (asset)
        return SvgPicture.asset(
          url,
          semanticsLabel: alt,
          width: width,
          height: height,
          errorBuilder: (_, _, _) => error,
        );
      if (network)
        return SvgPicture.network(
          url,
          semanticsLabel: alt,
          width: width,
          height: height,
          errorBuilder: (_, _, _) => error,
        );
    }
    final ImageProvider provider;
    if (network) {
      provider = NetworkImage(url);
    } else if (asset) {
      provider = AssetImage(url);
    } else if (uri.scheme == 'data' &&
        uri.data?.mimeType.startsWith('image/') == true) {
      try {
        final bytes = uri.data!.contentAsBytes();
        if (uri.data!.mimeType == 'image/svg+xml')
          return SvgPicture.memory(
            bytes,
            semanticsLabel: alt,
            width: width,
            height: height,
            errorBuilder: (_, _, _) => error,
          );
        provider = MemoryImage(bytes);
      } on FormatException {
        return error;
      }
    } else {
      return error;
    }
    return Image(
      image: provider,
      semanticLabel: alt,
      width: width,
      height: height,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => error,
    );
  }

  Widget _table(BuildContext context, String raw, String prefix, int start,
      ValueChanged<int> onMatchEnd,
      {bool showCursor = false}) {
    final l = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _body(
          context,
          prefix + raw,
          start: start,
          onMatchEnd: onMatchEnd,
          clipTable: true,
          showCursor: showCursor,
        ),
        Wrap(
          children: [
            IconButton(
              tooltip: l.chatCopy,
              onPressed: () => copySource(context, raw),
              icon: const Icon(Icons.copy, size: 18),
            ),
            IconButton(
              tooltip: l.htmlFullscreen,
              onPressed: () => previewContent(
                context,
                (context) => MediaQuery.withClampedTextScaling(
                  minScaleFactor: 1.25,
                  child: _body(context, prefix + raw, clipTable: true),
                ),
                source: raw,
              ),
              icon: const Icon(Icons.fullscreen, size: 20),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final plain = _frozen != null ? _frozenPlain : widget.plainText;
    final renderedPlain = plain != null &&
            _frozenPlain == null &&
            _streaming &&
            _selectionOwners.isEmpty
        ? TextSpan(
            children: [
              plain,
              ChatMarkdown._cursorSpan(plain.style ?? const TextStyle()),
            ],
          )
        : plain;
    final text = _frozen ?? _data;
    final raw =
        _frozen != null ? _frozenRaw : (_preview?.exceedsBudget ?? false);
    if (raw && _streaming && _frozen == null && plain == null) {
      _prepareRawPreview(_preview!.streamingFenceTail);
    } else if (!raw) {
      _rawHint = null;
    }
    final slice = _frozen != null
        ? _frozenSlice
        : _preview?.selectionSource(
            widget.fullTextOnInvalidation ?? () => widget.data,
          );
    // Isolate OpenUI before Markdown repair can turn a truncated fence into
    // a closed one. Keep each surrounding text run on the native selection path.
    Widget? sharedBody;
    if (!raw &&
        plain == null &&
        widget.search == null &&
        text.contains('```openui')) {
      final scope =
          context.dependOnInheritedWidgetOfExactType<IntelligentUiScope>();
      if (scope != null) {
        final fences = intelligentUiFences(text, streaming: _streaming);
        if (fences.isNotEmpty) {
          final children = <Widget>[];
          var offset = 0;
          void markdown(int end, {bool live = false}) {
            final data = text.substring(offset, end);
            if (data.trim().isNotEmpty) {
              children.add(
                ChatMarkdown(
                  data: data,
                  streaming: live,
                  selectable: widget.selectable,
                  secondary: widget.secondary,
                  sharedSelection: true,
                ),
              );
            }
          }

          for (final (index, fence) in fences.indexed) {
            markdown(fence.start);
            final id = '${scope.scopeId}:v1:$index';
            children.add(
              IntelligentUiBlock(
                key: ValueKey(id),
                scopeId: id,
                source: fence.source,
                complete: fence.closed,
                enabled: scope.enabled,
                onSubmit: scope.enabled && fence.closed ? scope.onSubmit : null,
              ),
            );
            offset = fence.end;
          }
          markdown(text.length, live: _streaming);
          sharedBody = Column(
            spacing: 16,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: children,
          );
        }
      }
    }
    final body = sharedBody ??
        (plain != null
            ? Text.rich(renderedPlain!,
                style: Theme.of(context).textTheme.bodyMedium)
            : raw
                ? Text(text)
                : _blocks(context, text));
    if (widget.sharedSelection || !widget.selectable) return body;
    void select(Object owner, bool selected) {
      if (selected) {
        _selectionOwners.add(owner);
      } else {
        _selectionOwners.remove(owner);
      }
      final active = _selectionOwners.isNotEmpty;
      if (!_changeSelection(active)) return;
      if (active) {
        _frozenStreaming = _streaming;
        _frozen = text;
        _frozenPlain = renderedPlain;
        _frozenRaw = raw;
        _frozenSlice = slice;
      } else {
        _frozen = null;
        _frozenPlain = null;
        _frozenSlice = null;
        final previousMode = _frozenStreaming;
        _frozenStreaming = null;
        if (plain != widget.plainText ||
            text != _data ||
            previousMode != _streaming ||
            raw != (_preview?.exceedsBudget ?? false))
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() {});
          });
      }
    }

    return NotificationListener<CodeSelectionStarted>(
      onNotification: (selection) {
        select(selection, true);
        selection.onEnd(() {
          if (mounted) select(selection, false);
        });
        return true;
      },
      child: SourceSelection(
        source: text,
        raw: raw || plain != null,
        rawSlice: slice,
        streaming: _streaming,
        preferVisible: sharedBody != null,
        onChanged: (active) => select(this, active),
        child: body,
      ),
    );
  }

  Widget _blocks(BuildContext context, String text) {
    final theme = Theme.of(context);
    final environment = (
      theme,
      Localizations.localeOf(context),
      Directionality.of(context),
      MediaQuery.textScalerOf(context),
    );
    if (_sealedBlockEnvironment != environment) {
      _sealedBlockEnvironment = environment;
      _sealedBlockWidgets.clear();
      _blockCacheKey = null;
      _blockCache = null;
    }
    final blocks = <Widget>[];
    final search = widget.search;
    final cacheKey = (
      text,
      _streaming,
      widget.secondary,
      widget.selectable,
      environment,
    );
    if (search == null &&
        _selectionOwners.isEmpty &&
        _blockCacheKey == cacheKey &&
        _blockCache != null) {
      return _blockCache!;
    }
    var ordinal = search?.start ?? 0;
    void advance(int end) => ordinal = end;

    var cursor = 0;
    _codeBlockIndex = 0;
    late final prefix = referencePrefix(text);
    var cursorInTrailingTable = false;
    final canReuse = _streaming &&
        search == null &&
        text.contains('|') &&
        !text.contains('[') &&
        !text.contains(']') &&
        !text.contains('```') &&
        !text.contains('~~~') &&
        !codeIndent.hasMatch(text);
    Widget reuse(String key, Widget Function() create) {
      final cached = _sealedBlockWidgets[key];
      if (cached != null) return cached;
      final created = create();
      if (_sealedBlockWidgets.length >= 64) {
        _sealedBlockWidgets.remove(_sealedBlockWidgets.keys.first);
      }
      _sealedBlockWidgets[key] = created;
      return created;
    }

    for (final table in chatBlockRanges(text, streaming: _streaming)) {
      cursorInTrailingTable = false;
      final before = text.substring(cursor, table.start);
      if (before.trim().isNotEmpty) {
        Widget beforeWidget() => _body(
              context,
              prefix + before,
              start: ordinal,
              onMatchEnd: advance,
              showCursor: false,
            );
        blocks.add(
            canReuse ? reuse('text:$before', beforeWidget) : beforeWidget());
      }
      final raw = text.substring(table.start, table.end);
      cursor = table.end;
      if (table.code) {
        blocks.add(_code(context, '', raw.replaceAll(codeIndent, ''), true));
        continue;
      }
      final isTrailingTable = text.substring(table.end).trim().isEmpty;
      cursorInTrailingTable = isTrailingTable;
      Widget tableWidget() => Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: _table(
              context,
              raw,
              prefix,
              ordinal,
              advance,
              showCursor: isTrailingTable,
            ),
          );
      final stableTable =
          canReuse && text.substring(table.end).startsWith('\n\n');
      blocks.add(
        stableTable
            ? reuse('table:$raw:$isTrailingTable', tableWidget)
            : tableWidget(),
      );
    }
    final rest = text.substring(cursor);
    if (rest.trim().isNotEmpty || blocks.isEmpty)
      blocks.add(
        _body(context, cursor == 0 ? rest : prefix + rest, start: ordinal),
      );
    else if (_streaming && blocks.isNotEmpty && !cursorInTrailingTable) {
      blocks.add(
        Text.rich(
          TextSpan(children: [ChatMarkdown._cursorSpan(const TextStyle())]),
        ),
      );
    }
    final built = blocks.length == 1
        ? blocks.first
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: blocks,
          );
    if (search == null && _selectionOwners.isEmpty) {
      _blockCacheKey = cacheKey;
      _blockCache = built;
    }
    return built;
  }
}

class ReadingSelectionStarted extends Notification {
  VoidCallback? onEnd;
}

class _StreamingCursor extends StatefulWidget {
  const _StreamingCursor({required this.height});
  final double height;

  @override
  State<_StreamingCursor> createState() => _StreamingCursorState();
}

class _StreamingCursorState extends State<_StreamingCursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );
  late final Animation<double> _opacity = _controller.drive(
    Tween(begin: 1.0, end: 0.25).chain(
      CurveTween(curve: Easing.standard),
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _opacity,
        child: Container(
          width: 2.5,
          height: widget.height,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: const BorderRadius.all(Radius.circular(1.5)),
          ),
        ),
      );
}

// A selected bubble can be recycled without an explicit selection-clear event.
mixin _ReadingSelection<T extends StatefulWidget> on State<T> {
  ReadingSelectionStarted? _selection;

  bool _changeSelection(bool active) {
    if (active == (_selection != null)) return false;
    if (active) {
      _selection = ReadingSelectionStarted()..dispatch(context);
    } else {
      _selection?.onEnd?.call();
      _selection = null;
    }
    return true;
  }

  @override
  void dispose() {
    _changeSelection(false);
    super.dispose();
  }
}

class ReadingSelectionArea extends StatefulWidget {
  const ReadingSelectionArea({super.key, required this.child});
  final Widget child;

  @override
  State<ReadingSelectionArea> createState() => _ReadingSelectionAreaState();
}

class _ReadingSelectionAreaState extends State<ReadingSelectionArea>
    with _ReadingSelection {
  @override
  Widget build(BuildContext context) => SelectionArea(
        onSelectionChanged: (value) =>
            _changeSelection(value?.plainText.isNotEmpty ?? false),
        child: widget.child,
      );
}
