import 'dart:convert';

import 'package:gpt_markdown/plusparse/html_tags.dart' as html;
import 'package:gpt_markdown/plusparse/definitions.dart';
import 'package:gpt_markdown/plusparse/scanner.dart'
    show
        isHeading,
        isMathBody,
        isAsciiPunctuation,
        codeSpanAt,
        codeSpanContent,
        backtickRunAt;

import 'dart:math' as math;

import 'package:gpt_markdown/plusparse/entities.dart'
    show entityAt, decodeEntities;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'source_atom.dart';
import '../chat_types.dart' show caseInsensitiveMatchOffsets;
import 'math_syntax.dart';
import 'stream_repair.dart';
import 'table_syntax.dart';

/// One selection unit, including wide or independently rendered content.
/// The inner renderer must not register labels, controls or formula glyphs
/// with the surrounding SelectionArea.
Widget sourceAtom(
  Widget child, {
  Key? key,
  String? tex,
  String? codeSource,
  bool isDisplayFormula = false,
  BorderRadius? selectionBorderRadius,
}) =>
    SourceAtom(
      key: key ??
          (tex != null
              ? ValueKey(tex)
              : codeSource == null
                  ? null
                  : ValueKey('code:$codeSource')),
      selectedText:
          tex == null ? '\uFFFC' : '\uFFFC\uE350' + _texId(tex) + '\uE351',
      codeSource: codeSource,
      isDisplayFormula: isDisplayFormula,
      selectionBorderRadius: selectionBorderRadius,
      child: SelectionContainer.disabled(child: child),
    );

// Carry the actual TeX through Flutter's plain-text selection transport.
// The delegate strips the marker before reporting the selection.
String _texId(String tex) => base64Encode(utf8.encode(tex.trim()));

String referencePrefix(String source) {
  final defs = referenceRanges(source, MarkdownDefinitions.collect(source));
  if (defs.isEmpty) return '';
  return defs.entries.map((r) => source.substring(r.key, r.value)).join('\n') +
      '\n\n';
}

/// Visible UTF-16 offsets to the unmodified reply. Syntax belongs to a
/// selection when the entire formatted run is included, never a substring.
class SourceProjection {
  // Append-only provisional closers can participate in parsing without
  // changing any original offsets. Never include them in the clipboard.
  static String _selectionText(String raw) {
    final repaired = repairStreamingMarkdown(raw);
    final prefix = raw.trimRight();
    if (repaired.length > prefix.length &&
        repaired.startsWith(prefix) &&
        RegExp(r'^[*_~`]+$').hasMatch(repaired.substring(prefix.length)))
      return repaired;
    return raw;
  }

  final String original;
  SourceProjection(this.original, {this.streaming = false, this.search = false})
      : source = streaming && !search ? _selectionText(original) : original {
    // The renderer trims each standalone Markdown fragment. Preserve
    // those spaces in source coordinates without creating visible offsets.
    void fragment(int start, int end) {
      while (start < end && source[start].trim().isEmpty) {
        // Fence matching is anchored to the original line, indentation included.
        if (_fence.matchAsPrefix(source, start) != null) break;
        start++;
      }
      while (end > start && source[end - 1].trim().isEmpty) {
        end--;
      }
      if (start < end) _read(start, end, 0);
    }

    final tables = chatBlockRanges(source, streaming: streaming).iterator;
    var cursor = 0;
    while (tables.moveNext()) {
      final t = tables.current;
      fragment(cursor, t.start);
      if (t.code) {
        _atom(t.start, t.end);
        cursor = t.end;
        continue;
      }
      final first = _output.length;
      var from = t.start;
      var row = 0;
      for (final line in source.substring(t.start, t.end).split('\n')) {
        if (row != 1) {
          var start = from;
          for (final pipe in cellSeparators(line)) {
            fragment(start, from + pipe);
            start = from + pipe + 1;
          }
          fragment(start, from + line.length);
        }
        from += line.length + 1;
        row++;
      }
      if (_output.length > first) {
        _styles.add((
          a: first,
          b: _output.length,
          start: t.start,
          end: t.end,
          inner: t.start,
          limit: t.end,
        ));
      }
      cursor = t.end;
    }
    fragment(cursor, source.length);
    plain = _output.toString();
  }
  final String source;
  final bool streaming, search;
  late final String plain;
  final _output = StringBuffer();
  final imageLabels = <String, List<({String? alt, String? target})>>{};
  final _layoutBreaks = <int>[];
  String? _enclosingUrl;
  final _formulas = <String, List<int>>{};
  final _formulaSources = <String, List<String>>{};
  static final _texMarker = RegExp('\uFFFC\uE350([A-Za-z0-9+/=]*)\uE351');
  final _starts = <int>[];
  final _ends = <int>[];
  final _styles =
      <({int a, int b, int start, int end, int inner, int limit})>[];

  static final _fence = RegExp(
    r'^[ \t]*((?:>[ \t]*)*)(?:[-+*][ \t]+|\d+[.)][ \t]+)?(`{3,}(?![^\n]*`)|~{3,})[^\n]*',
    multiLine: true,
  );
  // A rule and a setext underline have no selectable or searchable
  // characters. Inserting directives here would turn them into prose.
  static final _structural = RegExp(
    r'^[ \t]{0,3}(?:>[ \t]?)*(?:(?:\*[ \t]*){3,}|(?:-[ \t]*){3,}|(?:_[ \t]*){3,}|=+[ \t]*)\r?$',
    multiLine: true,
  );
  bool _displayAt(int start) {
    while (start < source.length &&
        (source[start] == ' ' || source[start] == '\t')) {
      start++;
    }
    if (start == source.length) return false;
    if (displayEnvironment.matchAsPrefix(source, start) != null) return true;
    final (open, _, close) = _mathAt(start);
    return (open == r'$$' || open == r'\[') && (close >= 0 || streaming);
  }

  static final _lineBreak = RegExp(r'</?br\s*/?>', caseSensitive: false);
  final _htmlGaps = <(int, int)>[];
  String get withoutTags {
    final out = StringBuffer();
    var cursor = 0;
    for (final (from, to) in _htmlGaps) {
      out
        ..write(source.substring(cursor, from))
        ..write('\n\n');
      cursor = to;
    }
    return (out..write(source.substring(cursor))).toString();
  }

  static final _heading = RegExp(
    r'^(?:(?:[ \t]{0,3}>[ \t]?|[ \t]{0,3}(?:[-+*]|\d+[.)])[ \t]+)+(?:#{1,6}[ \t]+)?|#{1,6}[ \t]+)',
    multiLine: true,
  );
  static final _taskMarker = RegExp(r'(?:\[[xX ]\]|\([xX ]\)) ');
  static final _identifier = RegExp(r'(?<=[A-Za-z0-9])_(?=[A-Za-z0-9])');

  final _autoLinks = <({int start, int end})>[];
  late final _hasEmail = source.contains('@');
  static final _autoLink = RegExp(
    r'(?<![a-z0-9@.+/-])(?:(?:https?://|www\.|mailto:|xmpp:)[^\s<>]+|[a-z0-9._+-]+@[a-z0-9][a-z0-9._-]*\.[a-z0-9-]+)',
    caseSensitive: false,
  );
  // Match gpt_markdown's web host rule (AutolinkMd._isValidDomain).
  // A rejected candidate remains searchable as ordinary prose.
  static final _host = RegExp(
    r'^(?:[a-z0-9_-]+\.)*[a-z0-9-]+\.[a-z0-9-]+$',
    caseSensitive: false,
  );
  static bool _linked(String value) {
    final rest = value.replaceFirst(
      RegExp(r'^[a-z]+:(?://)?', caseSensitive: false),
      '',
    );
    if (rest.isEmpty) return false;
    if (!rest.contains('@') &&
        RegExp(r'^(?:mailto|xmpp):', caseSensitive: false).hasMatch(value)) {
      return true;
    }
    final host = rest.split('@').last.split(RegExp(r'[/?#]')).first;
    return _host.hasMatch(host);
  }

  static final _entitySuffix = RegExp(r'&[A-Za-z0-9]+;');
  static int _urlEnd(Match link, int limit) {
    final value = link[0]!;
    var end = math.min(value.length, limit - link.start);
    var extra =
        ')'.allMatches(value, 0).length - '('.allMatches(value, 0).length;
    while (end > 0) {
      final last = value[end - 1];
      if (last == ')' && extra > 0) {
        extra--;
      } else if (last == ';') {
        final amp = value.lastIndexOf('&', end - 1);
        if (amp < 0 || _entitySuffix.matchAsPrefix(value, amp)?.end != end)
          break;
        end = amp;
        continue;
      } else if (!'?!.,:*_~'.contains(last)) {
        break;
      }
      end--;
    }
    return link.start + end;
  }

  static final _markers = RegExp(r'\*+|_+|~{2,}');

  static final _tokens = RegExp(r'\*+|_+|~{2,}|[`\\$\[!]');

  (String?, String?, int) _mathAt(int i) {
    final char = source[i];
    final open = source.startsWith(r'$$', i)
        ? r'$$'
        : source.startsWith(r'\(', i)
            ? r'\('
            : source.startsWith(r'\[', i)
                ? r'\['
                : null;
    final closer = switch (open) {
      r'$$' => r'$$',
      r'\(' => r'\)',
      r'\[' => r'\]',
      _ => null,
    };
    final close = open == r'$$'
        ? displayDollarCloser(source, i + 2)
        : closer != null
            ? mathDelimiterCloser(source, i + 2, closer)
            : char == r'$'
                ? inlineDollarCloser(source, i)
                : -1;
    // Empty and punctuation-only bracket pairs are escaped prose.
    if (char == '\\' &&
        close >= 0 &&
        !isMathBody(source.substring(i + 2, close).trim())) {
      return (null, null, -1);
    }
    return (open, closer, close);
  }

  final _unclosed = <(int, int)>{};

  /// A closing run may resolve multiple nested spans. Keep the inner
  /// markers inside the outer range, e.g. **bold *inner***.
  ({int inner, int limit, int end})? _emphasis(int start, int end) {
    if (_unclosed.contains((start, end))) return null;
    final open = _markers.matchAsPrefix(source, start);
    if (open == null || open.end >= end || source[open.end].trim().isEmpty)
      return null;
    final char = source[start];
    final size = open.end - start;
    var needed = size;
    // Track each nested opener by delimiter depth. When the enclosing
    // scan fails, the remaining openers also failed against this suffix.
    final pending = <(int, int)>[];
    var skipUntil = open.end;
    for (final run in _tokens.allMatches(source, open.end)) {
      final i = run.start;
      if (i >= end) break;
      if (i < skipUntil) continue;
      if (source[i] == '`') {
        final code = codeSpanAt(source, i, end: end);
        skipUntil =
            code == null ? i + backtickRunAt(source, i) : code.close + code.run;
        continue;
      }
      if (source[i] == r'$' || source[i] == '\\') {
        final (_, closer, close) = _mathAt(i);
        if (close >= 0) {
          skipUntil = close + (closer?.length ?? 1);
        } else if (source[i] == '\\') {
          skipUntil = i + 2;
        }
        continue;
      }
      if (source[i] == '[' || source[i] == '!') {
        skipUntil = _linkAt(i)?.end ?? i + 1;
        continue;
      }
      if (source[run.start] != char ||
          source[run.start - 1] == '\\' ||
          (char == '_' && _identifier.matchAsPrefix(source, run.start) != null))
        continue;
      final length = math.min(run.end, end) - run.start;
      if (source[run.start - 1].trim().isNotEmpty) {
        // A run between words can both open and close. CommonMark's
        // rule of three keeps the multiplication sign in **2*3** literal.
        if (run.end < end &&
            source[run.end].trim().isNotEmpty &&
            (size + length) % 3 == 0 &&
            size % 3 != 0) continue;
        if (length >= needed) {
          final stop = run.start + needed;
          return (inner: open.end, limit: stop - size, end: stop);
        }
        needed -= length;
        while (pending.isNotEmpty && pending.last.$2 >= needed) {
          pending.removeLast();
        }
      } else if (run.end < end && source[run.end].trim().isNotEmpty) {
        pending.add((run.start, needed));
        needed += length;
      }
    }
    for (final (offset, _) in pending) {
      _unclosed.add((offset, end));
    }
    return null;
  }

  late final _references = MarkdownDefinitions.collect(source);
  late final _definitionsByOffset = referenceRanges(source, _references);
  // As with inline destinations, consume escaped punctuation and balanced
  // brackets before testing whether the next bracket closes the label.
  static const _labelChar = r'(?:\\[^\n]|[^\[\]\\\n]|\n(?![ \t]*\r?\n))';
  static const _labelPart = '(?:$_labelChar|\\[$_labelChar*\\])';
  static final _reference = RegExp(
    '(!?)\\[($_labelPart+)\\](?:\\[($_labelChar*)\\])?',
  );
  Match? _linkAt(int i) {
    final inline =
        _linkedImage.matchAsPrefix(source, i) ?? _link.matchAsPrefix(source, i);
    if (inline != null) return inline;
    final ref = _reference.matchAsPrefix(source, i);
    if (ref == null) return null;
    final label = ref[3];
    return _references.link(label == null || label.isEmpty ? ref[2]! : label) !=
            null
        ? ref
        : null;
  }

  static final _angleLink = RegExp(
    r'<([a-z][a-z0-9+.\-]{1,31}:[^\s<>]+|[^\s<>@]+@[^\s<>@]+\.[^\s<>@]+)>',
    caseSensitive: false,
  );
  final _shortcuts = <Match>[];
  // Highlight directives change a label's raw spelling. Make implicit
  // reference keys explicit first, keeping original selection offsets.
  String get searchMarkup {
    if (_shortcuts.isEmpty) return source;
    final out = StringBuffer();
    var cursor = 0;
    for (final link in _shortcuts) {
      if (link.start < cursor) continue;
      out.write(source.substring(cursor, link.start));
      if (link[0]!.startsWith('<')) {
        final label = link[1]!;
        final target = label.contains(':') ? label : 'mailto:$label';
        out.write('[$label](<$target>)');
      } else {
        out.write('[${link[2]}][${link[2]}]');
      }
      cursor = link.end;
    }
    out.write(source.substring(cursor));
    return out.toString();
  }

  static final _linkedImage = RegExp(
    '\\[(!\\[$_labelPart*\\](?:$inlineDestinationPattern|\\[$_labelChar*\\]))'
    '\\](?:$inlineDestinationPattern|\\[$_labelChar+\\])',
  );
  static final _link = RegExp(
    '(!?)\\[($_labelPart*)\\]$inlineDestinationPattern',
  );
  static final _break = RegExp(r'\r?\n[ \t]*\r?\n(?:[ \t]*\r?\n)*');

  void _atom(int a, int b) {
    _starts.add(a);
    _ends.add(b);
    _output.write('\uFFFC');
  }

  void _text(int a, int b) {
    for (var i = a; i < b; i++) {
      _starts.add(i);
      _ends.add(i + 1);
    }
    _output.write(source.substring(a, b));
  }

  // The paragraph parser normalizes CRLF and trims continuation lines
  // before parsing inline code. Map one rendered break back to that range.
  static final _continuation = RegExp(r'(?:\r\n?|\n)[^\S\r\n]*');
  int _codeNext(int i, int end) =>
      math.min(end, _continuation.matchAsPrefix(source, i)?.end ?? i + 1);

  void _read(
    int start,
    int end,
    int depth, {
    bool inLink = false,
    bool htmlCode = false,
  }) {
    if (depth > 16) {
      _text(start, end);
      return;
    }
    var i = start;
    var blockEnd = -1;
    while (i < end) {
      final char = source[i];
      if (char == '&') {
        final entity = entityAt(source, i);
        if (entity != null && entity.next <= end) {
          for (var j = 0; j < entity.value.length; j++) {
            _starts.add(i);
            _ends.add(entity.next);
          }
          _output.write(entity.value);
          i = entity.next;
          continue;
        }
      }
      // HTML code decodes entities but keeps other Markdown syntax literal.
      if (htmlCode) {
        _starts.add(i);
        final next = _codeNext(i, end);
        _ends.add(next);
        _output.write(char == '\r' ? '\n' : char);
        i = next;
        continue;
      }
      if (char == '<') {
        if (source.startsWith('<!--', i)) {
          final close = source.indexOf('-->', i + 4);
          if (close >= 0 && close + 3 <= end) {
            _htmlGaps.add((i, close + 3));
            i = close + 3;
            continue;
          }
        }
        final angle = _angleLink.matchAsPrefix(source, i);
        if (!inLink && angle != null && angle.end <= end) {
          final a = _output.length;
          _text(i + 1, angle.end - 1);
          if (search) _shortcuts.add(angle);
          _styles.add((
            a: a,
            b: _output.length,
            start: i,
            end: angle.end,
            inner: i + 1,
            limit: angle.end - 1,
          ));
          i = angle.end;
          continue;
        }
        final br = _lineBreak.matchAsPrefix(source, i);
        if (br != null && br.end <= end) {
          _starts.add(i);
          _ends.add(br.end);
          _output.write('\n');
          i = br.end;
          continue;
        }
        final tag = html.htmlTagAt(source, i);
        if (tag != null && !tag.closing && tag.end <= end) {
          final syntax = html.MarkdownHtml.defaults[tag.name];
          if (syntax != null) {
            final kind = syntax.kind;
            if (tag.isVoid && kind == html.HtmlTagKind.image) {
              final url = tag.attributes['src'];
              if (url != null) {
                final alt = decodeEntities(tag.attributes['alt'] ?? '');
                (imageLabels[decodeEntities(url)] ??= []).add((
                  alt: alt.isEmpty ? null : alt,
                  target: _enclosingUrl,
                ));
              }
              _htmlGaps.add((i, tag.end));
              _atom(i, tag.end);
              i = tag.end;
              continue;
            }
            final close = tag.isVoid
                ? null
                : html.matchingCloseTag(
                    source,
                    tag.name,
                    tag.end,
                    nested: !html.htmlContentIsRaw(syntax),
                  );
            if (close != null && close.end <= end) {
              final a = _output.length;
              if (kind == html.HtmlTagKind.hidden ||
                  kind == html.HtmlTagKind.codeBlock ||
                  (kind == html.HtmlTagKind.code && search)) {
                _htmlGaps.add((i, close.end));
                if (kind != html.HtmlTagKind.hidden) _atom(i, close.end);
              } else {
                _htmlGaps.add((i, tag.end));
                if (kind == html.HtmlTagKind.code) {
                  _read(tag.end, close.start, depth, htmlCode: true);
                } else {
                  final previous = _enclosingUrl;
                  final href = tag.attributes['href'];
                  if (kind == html.HtmlTagKind.link && href != null)
                    _enclosingUrl = decodeEntities(href);
                  _read(
                    tag.end,
                    close.start,
                    depth + 1,
                    inLink: inLink || kind == html.HtmlTagKind.link,
                  );
                  _enclosingUrl = previous;
                }
                _htmlGaps.add((close.start, close.end));
                _styles.add((
                  a: a,
                  b: _output.length,
                  start: i,
                  end: close.end,
                  inner: tag.end,
                  limit: close.start,
                ));
              }
              i = close.end;
              continue;
            }
          }
        }
      }
      if (i == 0 || source[i - 1] == '\n') {
        final fence = _fence.matchAsPrefix(source, i);
        if (fence != null) {
          final mark = fence[2]!;
          final quoteCount = '>'.allMatches(fence[1]!).length;
          final prefix = r'^[ \t]*(?:>[ \t]*){' + quoteCount.toString() + '}';
          final close = RegExp(
            prefix + mark[0] + '{' + mark.length.toString() + r',}[ \t]*\r?$',
            multiLine: true,
          ).allMatches(source, fence.end).firstOrNull;
          final stop = math.min(end, close?.end ?? end);
          _atom(i, stop);
          blockEnd = stop;
          i = stop;
          continue;
        }
        final definitionEnd = _definitionsByOffset[i];
        if (definitionEnd != null && definitionEnd <= end) {
          i = definitionEnd;
          continue;
        }
        if (char == '#' || char == ' ' || char == '\t') {
          final newline = source.indexOf('\n', i);
          final stop = newline < 0 ? end : math.min(end, newline);
          final line = source.substring(i, stop);
          final heading = isHeading(line.trim());
          if (heading != null) {
            final h = line.indexOf('#') + heading.level;
            final inner = i + line.indexOf(heading.content, h);
            _read(inner, inner + heading.content.length, depth + 1);
            i = stop;
            continue;
          }
        }
        final marker = _structural.matchAsPrefix(source, i) ??
            _heading.matchAsPrefix(source, i);
        final task = _taskMarker.matchAsPrefix(source, marker?.end ?? i);
        final after = task?.end ?? marker?.end;
        if (after != null && after <= end) {
          i = after;
          continue;
        }
      }
      if (char == ' ' && (i == 0 || source[i - 1] != '\n')) {
        var next = i + 1;
        while (next < end && source[next] == ' ') {
          next++;
        }
        if (next < end && source[next] != '\n' && source[next] != '\r') {
          _text(i, next);
        }
        i = next;
        continue;
      }
      if (char == '\n' || char == '\r') {
        final blank = _break.matchAsPrefix(source, i);
        if (blank != null) {
          i = blank.end;
          continue;
        }
        // Flutter stacks block widgets without registering a selectable
        // newline between them. Keep the gap in the original source only.
        final next = i + (source.startsWith('\r\n', i) ? 2 : 1);
        final atDisplay = _displayAt(next);
        if (i == blockEnd || atDisplay) {
          _layoutBreaks.add(_output.length);
        } else if (_fence.matchAsPrefix(source, next) == null &&
            (source.startsWith('>', next) ||
                _heading.matchAsPrefix(source, next) == null) &&
            _structural.matchAsPrefix(source, next) == null) {
          _starts.add(i);
          _ends.add(next);
          _output.write('\n');
        }
        i = next;
        continue;
      }
      // plusparse trims the left edge of continuation lines. The
      // indentation stays inside any source slice crossing that newline.
      if (i > 0 && source[i - 1] == '\n' && (char == ' ' || char == '\t')) {
        while (i < end && (source[i] == ' ' || source[i] == '\t')) {
          i++;
        }
        continue;
      }
      if (char == r'$' || char == '\\') {
        final env = displayEnvironment.matchAsPrefix(source, i);
        if (env != null && env.end <= end) {
          if (!search) {
            final id = _texId(env[0]!);
            (_formulas[id] ??= []).add(_output.length);
            (_formulaSources[id] ??= []).add(source.substring(i, env.end));
          }
          _atom(i, env.end);
          i = blockEnd = env.end;
          continue;
        }
        final (open, closer, close) = _mathAt(i);
        if (streaming &&
            (open == r'$$' || open == r'\[') &&
            close < 0 &&
            source.substring(i + 2, end).trim().isNotEmpty) {
          _atom(i, end);
          return;
        }
        final stop = close + (closer?.length ?? 1);
        if (close >= 0 && stop <= end) {
          if (!search) {
            final tex = source.substring(i + (open?.length ?? 1), close);
            final id = _texId(char == r'$' ? dollarBody(tex) : tex);
            (_formulas[id] ??= []).add(_output.length);
            (_formulaSources[id] ??= []).add(source.substring(i, stop));
          }
          _atom(i, stop);
          if (open == r'$$' || open == r'\[') blockEnd = stop;
          i = stop;
          continue;
        }
        if (char == '\\' &&
            i + 1 < end &&
            (source[i + 1] == '\n' || source[i + 1] == '\r')) {
          _starts.add(i);
          i += source.startsWith('\r\n', i + 1) ? 3 : 2;
          _ends.add(i);
          _output.write('\n');
          continue;
        }
        if (char == '\\' &&
            i + 1 < end &&
            isAsciiPunctuation(source.codeUnitAt(i + 1))) {
          _text(i + 1, i + 2);
          _starts.last = i;
          i += 2;
          continue;
        }
      }
      if (!inLink && ('hHwWmMxX'.contains(char) || _hasEmail)) {
        final url = _autoLink.matchAsPrefix(source, i);
        final stop = url == null ? i : _urlEnd(url, end);
        if (stop > i && _linked(source.substring(i, stop))) {
          if (search) _autoLinks.add((start: i, end: stop));
          _text(i, stop);
          i = stop;
          continue;
        }
      }
      if (char == '`') {
        final code = codeSpanAt(source, i, end: end);
        if (code == null) {
          final stop = math.min(end, i + backtickRunAt(source, i));
          _text(i, stop);
          i = stop;
        } else {
          final stop = code.close + code.run;
          if (search) {
            _atom(i, stop);
          } else {
            final a = _output.length;
            final inner = i + code.run;
            final raw = source
                .substring(inner, code.close)
                .replaceAll(_continuation, '\n');
            final clean = codeSpanContent(raw);
            final start = raw.length == clean.length
                ? inner
                : _codeNext(inner, code.close);
            var cursor = start;
            for (var j = 0; j < clean.length; j++) {
              _starts.add(cursor);
              cursor = _codeNext(cursor, code.close);
              _ends.add(cursor);
            }
            _output.write(clean);
            _styles.add((
              a: a,
              b: _output.length,
              start: i,
              end: stop,
              inner: start,
              limit: cursor,
            ));
          }
          i = stop;
        }
        continue;
      }
      if (char == '[' || char == '!' || '*_~'.contains(char)) {
        final link = _linkAt(i);
        final emphasis =
            link == null && _identifier.matchAsPrefix(source, i) == null
                ? _emphasis(i, end)
                : null;
        final stop = link?.end ?? emphasis?.end;
        if (stop != null && stop <= end) {
          if (link != null && link.groupCount == 1) {
            final inner = i + 1, limit = inner + link[1]!.length;
            final a = _output.length;
            final previous = _enclosingUrl;
            final destination = source.substring(limit + 2, stop - 1);
            _enclosingUrl = source[limit + 1] == '['
                ? _references.link(destination)?.url
                : parseLinkTarget(destination)?.url;
            _read(inner, limit, depth + 1, inLink: true);
            _enclosingUrl = previous;
            _styles.add((
              a: a,
              b: _output.length,
              start: i,
              end: stop,
              inner: inner,
              limit: limit,
            ));
          } else if (link != null && link[1] == '!') {
            final alt = link[2]!;
            final url = link.groupCount == 3
                ? _references
                    .link((link[3]?.isNotEmpty ?? false) ? link[3]! : alt)
                    ?.url
                : parseLinkTarget(
                    source.substring(i + alt.length + 4, stop - 1),
                  )?.url;
            if (url != null)
              (imageLabels[url] ??= []).add((
                alt: alt.isEmpty ? null : alt,
                target: _enclosingUrl,
              ));
            _atom(i, stop);
          } else {
            final a = _output.length;
            if (search &&
                link != null &&
                link.groupCount == 3 &&
                (link[3]?.isEmpty ?? true)) {
              _shortcuts.add(link);
            }
            final inner = emphasis?.inner ?? i + 1;
            final limit = emphasis?.limit ?? inner + link![2]!.length;
            _read(inner, limit, depth + 1, inLink: inLink || link != null);
            _styles.add((
              a: a,
              b: _output.length,
              start: i,
              end: stop,
              inner: inner,
              limit: limit,
            ));
          }
          i = stop;
          continue;
        }
      }
      _text(i, i + 1);
      i++;
    }
  }

  /// Match contiguous visible runs. A link's target, an image, code and
  /// TeX never receive highlighting markup in the parser input.
  List<({int start, int end})> get autoLinks => _autoLinks;

  Iterable<({int start, int end, String visible, String before, String after})>
      matches(String query) sync* {
    var from = 0;
    for (var to = 1; to <= plain.length; to++) {
      if (to < plain.length && _starts[to] <= _ends[to - 1]) continue;
      final run = plain.substring(from, to);
      for (final (start, end) in caseInsensitiveMatchOffsets(run, query)) {
        if (end <= start) continue;
        final a = _starts[from + start], b = _ends[from + end - 1];
        final visible = run.substring(start, end);
        if (visible.contains('\uFFFC')) continue;
        // A single entity may decode to multiple visible characters.
        // Preserve the unmatched part when replacing its source interval.
        var first = from + start, last = from + end;
        while (first > from && _starts[first - 1] == a) {
          first--;
        }
        while (last < to && _ends[last] == b) {
          last++;
        }
        yield (
          start: a,
          end: b,
          visible: visible,
          before: plain.substring(first, from + start),
          after: plain.substring(from + end, last),
        );
      }
      from = to;
    }
  }

  String slice(int anchor, int extent) {
    final a = math.min(anchor, extent).clamp(0, plain.length);
    final b = math.max(anchor, extent).clamp(0, plain.length);
    if (a == b) return '';
    if (a == 0 && b == plain.length) return original;
    var start = _starts[a], end = _ends[b - 1];
    final omit = <(int, int)>[];
    for (final s in _styles) {
      if (s.b <= s.a) continue;
      if (a <= s.a && b >= s.b) {
        start = math.min(start, s.start);
        end = math.max(end, s.end);
      } else if (a > s.a && a < s.b && b > s.b) {
        omit.add((s.limit, s.end));
      } else if (b < s.b && b > s.a && a < s.a) {
        omit.add((s.start, s.inner));
      }
    }
    if (source != original) end = math.min(end, original.trimRight().length);
    start = math.min(start, end);
    if (omit.isEmpty) return original.substring(start, end);
    final out = StringBuffer();
    omit.sort((x, y) => x.$1.compareTo(y.$1));
    for (final (left, right) in omit) {
      if (left > start) out.write(source.substring(start, left));
      start = math.max(start, right);
    }
    return (out..write(source.substring(start, end))).toString();
  }

  /// Layout-only separators differ between the engine's block and inline
  /// paths. Match the nearest occurrence, using the native offset to
  /// disambiguate repeated labels.
  String selected(
    int offset,
    String visible, {
    int? Function(String, int)? occurrence,
    int? nativeLength,
  }) {
    // A mixed paragraph has two layout characters per display boundary.
    // A column of standalone blocks has none. Check against the actual
    // selection length before correcting offsets after a mixed paragraph.
    if (nativeLength == plain.length + 2 * _layoutBreaks.length) {
      for (final at in _layoutBreaks) {
        if (offset >= at + 2) offset -= 2;
      }
    }
    if (visible.isEmpty) return '';
    // Consecutive explicit <br> tags can look like layout separators.
    // Prefer an exact match before collapsing synthetic block spacing.
    if (visible.contains('\n\n')) {
      final exact = visible.replaceAll(_texMarker, '\uFFFC');
      if (plain.startsWith(exact, math.min(offset, plain.length)))
        return slice(offset, offset + exact.length);
    }
    // Mixed prose and display blocks can share a RichText. Its layout
    // separators are absent from both the atom and its projected offsets.
    visible = visible.replaceAll(
      RegExp(r'\n{2,}(?=\uFFFC)|(?<=\uE351)\n{2,}'),
      '',
    );
    // The renderer may insert a double line break between blocks that
    // share one RichText. Keep only the source newline in the projection.
    visible = visible.replaceAll(RegExp(r'\n{2,}'), '\n');
    final marker = _texMarker.firstMatch(visible);
    if (marker != null) {
      final indexes = _formulas[marker[1]];
      if (indexes != null) {
        final target = offset + marker.start;
        final order = indexes.length > 1
            ? occurrence?.call(marker[1]!, indexes.length)
            : null;
        final actual = order != null
            ? indexes[order]
            : indexes.reduce(
                (a, b) => (a - target).abs() <= (b - target).abs() ? a : b,
              );
        offset = math.max(0, actual - marker.start);
      }
      visible = visible.replaceAll(_texMarker, '\uFFFC');
    }
    if (plain.startsWith(visible, math.min(offset, plain.length)))
      return slice(offset, offset + visible.length);
    var best = -1;
    for (var i = plain.indexOf(visible);
        i >= 0;
        i = plain.indexOf(visible, i + 1)) {
      if (best < 0 || (i - offset).abs() < (best - offset).abs()) best = i;
      if (i >= offset) break;
    }
    if (best >= 0) return slice(best, best + visible.length);
    return visible.contains('\uFFFC')
        ? slice(offset, offset + visible.length)
        : visible;
  }

  /// Copies native rendered text while restoring formula source delimiters.
  String visibleSelection(
    String visible, {
    int? Function(String, int)? occurrence,
  }) {
    final occurrences = <String, int>{};
    return visible.replaceAllMapped(_texMarker, (marker) {
      final sources = _formulaSources[marker[1]];
      if (sources == null || sources.isEmpty) return '\uFFFC';
      final index = occurrences.putIfAbsent(
        marker[1]!,
        () => occurrence?.call(marker[1]!, sources.length) ?? 0,
      );
      occurrences[marker[1]!] = index + 1;
      return sources[math.min(index, sources.length - 1)];
    });
  }
}

/// Override the native delegate once, so the OS toolbar, keyboard shortcuts
/// and assistive copy all ask for the same source text.
class _SourceDelegate extends StaticSelectionContainerDelegate {
  String source = '';
  bool raw = false, streaming = false;
  bool preferVisible = false;
  String Function(int, int)? rawSlice;
  SourceProjection? _projection;
  int? _occurrence(String id, int expected) {
    var count = 0;
    int? result;
    void visit(List<Selectable> items) {
      for (final selectable in items) {
        if (selectable is State<SelectionContainer>) {
          final child =
              (selectable as State<SelectionContainer>).widget.delegate;
          if (child is MultiSelectableSelectionContainerDelegate) {
            visit(child.selectables);
          }
          continue;
        }

        if (selectable is RenderSourceAtom &&
            selectable.selectedText == '\uFFFC\uE350$id\uE351') {
          if (selectable.value.hasSelection) result ??= count;
          count++;
        }
      }
    }

    visit(selectables);
    return count == expected ? result : null;
  }

  String _visibleSelectedContent() {
    final parts = <(String, Rect)>[];
    void visit(List<Selectable> items) {
      for (final selectable in items) {
        if (selectable is State<SelectionContainer>) {
          final child =
              (selectable as State<SelectionContainer>).widget.delegate;
          if (child is MultiSelectableSelectionContainerDelegate) {
            visit(child.selectables);
          }
          continue;
        }
        final content = selectable.getSelectedContent();
        if (content == null || content.plainText.isEmpty) continue;
        final boxes = selectable.boundingBoxes;
        if (boxes.isEmpty) continue;
        final transform = selectable.getTransformTo(null);
        final bounds = boxes
            .map((box) => MatrixUtils.transformRect(transform, box))
            .reduce((a, b) => a.expandToInclude(b));
        parts.add((content.plainText, bounds));
      }
    }

    visit(selectables);
    final out = StringBuffer();
    Rect? previousBounds;
    String? previousText;
    double? previousBottom;
    for (final (text, bounds) in parts) {
      if (previousBottom != null && bounds.top - previousBottom > 3) {
        out.write('\n');
      } else if (previousBounds != null &&
          bounds.left - previousBounds.right > 3 &&
          previousText!.isNotEmpty &&
          !RegExp(r'\s$').hasMatch(previousText) &&
          text.isNotEmpty &&
          !RegExp(r'^\s').hasMatch(text)) {
        out.write(' ');
      }
      out.write(text);
      previousBounds = bounds;
      previousText = text;
      previousBottom = bounds.bottom;
    }
    return out.toString();
  }

  @override
  SelectedContent? getSelectedContent() {
    final data = super.getSelectedContent();
    if (data == null || data.plainText.isEmpty) return data;
    if (raw) {
      final range = getSelection();
      final slice = rawSlice;
      if (range == null || slice == null) return data;
      return SelectedContent(
        plainText: slice(
          math.min(range.startOffset, range.endOffset),
          math.max(range.startOffset, range.endOffset),
        ),
      );
    }
    if (preferVisible) {
      if (_projection?.original != source ||
          _projection?.streaming != streaming) {
        _projection = SourceProjection(source, streaming: streaming);
      }
      final visible = _projection!.visibleSelection(
        _visibleSelectedContent(),
        occurrence: _occurrence,
      );
      return SelectedContent(plainText: visible);
    }
    final range = getSelection();
    if (range == null) return data;
    final start = math.min(range.startOffset, range.endOffset);
    final end = math.max(range.startOffset, range.endOffset);
    if (start == 0 && end == contentLength)
      return SelectedContent(plainText: source);
    if (_projection?.original != source || _projection?.streaming != streaming)
      _projection = SourceProjection(source, streaming: streaming);
    return SelectedContent(
      plainText: _projection!.selected(
        start,
        data.plainText,
        occurrence: _occurrence,
        nativeLength: contentLength,
      ),
    );
  }
}

class SourceSelection extends StatefulWidget {
  const SourceSelection({
    super.key,
    required this.source,
    required this.child,
    this.onChanged,
    this.rawSlice,
    this.streaming = false,
    this.raw = false,
    this.preferVisible = false,
  });
  final bool streaming;
  final String Function(int, int)? rawSlice;
  final bool raw;
  final bool preferVisible;
  final String source;
  final Widget child;
  final ValueChanged<bool>? onChanged;
  @override
  State<SourceSelection> createState() => _SourceSelectionState();
}

class _SourceSelectionState extends State<SourceSelection> {
  final _delegate = _SourceDelegate();
  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _delegate.source = widget.source;
    _delegate.raw = widget.raw;
    _delegate.preferVisible = widget.preferVisible;
    _delegate.streaming = widget.streaming;
    _delegate.rawSlice = widget.rawSlice;
    return SelectionArea(
      onSelectionChanged: (value) =>
          widget.onChanged?.call(value?.plainText.isNotEmpty ?? false),
      child: SelectionContainer(delegate: _delegate, child: widget.child),
    );
  }
}
