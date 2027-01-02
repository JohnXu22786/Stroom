// Adapted from dsh-Go c7a17b1 (AGPL-3.0), see NOTICE.md.
// Turns the maths delimiters models write into the ones gpt_markdown parses,
// without mistaking prices for formulas.
//
// The rules follow remark-math / Pandoc (`tex_math_dollars`), which is what
// ChatGPT-style renderers converge on:
//
// * `$…$` is inline maths when the opening `$` is followed by a non-space,
//   the closing `$` is preceded by a non-space and not followed by a digit;
//   multi-line bodies are also allowed, while prices stay prose;
// * `$$…$$` is display maths and may span lines;
// * `\(…\)` and `\[…\]` are passed through (gpt_markdown parses them itself);
// * nothing inside code (fences or code spans) is touched, and `\$` is a
//   literal dollar.

import 'package:gpt_markdown/plusparse/definitions.dart';
import 'package:gpt_markdown/plusparse/html_tags.dart' as html;
import 'package:gpt_markdown/plusparse/scanner.dart'
    show isMathBody, indentWidth, listMarkerAt;

final codeIndent = RegExp(r'^(?:    |\t)', multiLine: true);

/// Keep document-wide reference links available to independently rendered
/// table and prose fragments. Let the engine decide which labels are defined.
Map<int, int> referenceRanges(String source, MarkdownDefinitions definitions) {
  final ranges = <int, int>{};
  if (!source.contains(']:')) return ranges;
  final lines = source.split('\n');
  var offset = 0;
  for (var i = 0; i < lines.length;) {
    final entry = linkDefinitionIn(lines, i);
    if (entry == null || definitions.link(entry.label) != entry.definition) {
      offset += lines[i++].length + 1;
      continue;
    }
    final start = offset;
    while (i < entry.next) {
      offset += lines[i++].length + 1;
    }
    ranges[start] = offset - 1;
  }
  return ranges;
}

// Link targets share the same boundaries for math normalization and copying.
// An escaped parenthesis is part of the destination.
const inlineDestinationPattern =
    r'\((?:\\[^\n]|[^()\\\n]|\((?:\\[^\n]|[^()\\\n])*\))*\)';

// gpt_markdown interprets punctuation-only bracket math as escaped prose.
// Preserve explicit dollars around symbols by giving TeX an ordinary atom.
String dollarBody(String tex) => isMathBody(tex.trim()) || tex.trim().isEmpty
    ? tex
    : r'\mathord{' + tex + '}';

/// Info string of the fence that stands in for a display formula still
/// streaming in (its closing `$$` / `\]` has not arrived): the code builder
/// shows its source, muted, until the formula can be drawn whole.
const pendingMathLanguage = 'dsh-math-pending';

final displayEnvironment = RegExp(
    r'\\begin\{((?:equation|align|gather|multline|flalign|alignat|split|aligned|alignedat|cases|matrix|pmatrix|bmatrix|Bmatrix|vmatrix|Vmatrix|smallmatrix)\*?)\}[\s\S]+?\\end\{\1\}');

final _structuredEnvironment = RegExp(
    r'\\begin\{((?:equation|align|gather|multline|flalign|alignat|split|aligned|alignedat|cases|matrix|pmatrix|bmatrix|Bmatrix|vmatrix|Vmatrix|smallmatrix)\*?)\}');

bool _startsStructuredMath(String body) =>
    _structuredEnvironment.matchAsPrefix(body) != null;

bool _isStructuredMath(String body) {
  final begin = _structuredEnvironment.firstMatch(body);
  if (begin == null) return false;
  final environment = begin.group(1)!;
  return body.indexOf(r'\end{' + environment + '}', begin.end) >= 0;
}

/// Repair a single trailing slash used as an alignment row break.
String _repairMathRowBreaks(String body) {
  if (!RegExp(
          r'\\begin\{(?:align\*?|aligned|alignat\*?|alignedat|split|cases|gather\*?|flalign\*?|multline\*?|matrix|pmatrix|bmatrix|Bmatrix|vmatrix|Vmatrix|smallmatrix)\}')
      .hasMatch(body)) return body;
  final output = StringBuffer();
  for (var i = 0; i < body.length; i++) {
    if (body.codeUnitAt(i) != _backslash) {
      output.write(body[i]);
      continue;
    }
    var end = i;
    while (end < body.length && body.codeUnitAt(end) == _backslash) {
      end++;
    }
    final lineBreak = end < body.length &&
        (body.codeUnitAt(end) == _newline ||
            (body.codeUnitAt(end) == 0x0D &&
                end + 1 < body.length &&
                body.codeUnitAt(end + 1) == _newline));
    if (lineBreak && end - i == 1) {
      output.write(String.fromCharCode(_backslash));
    }
    output.write(body.substring(i, end));
    i = end - 1;
  }
  return output.toString();
}

/// [source] with `$$…$$` rewritten to `\[…\]` and `$…$` to `\(…\)`.
///
/// When [streaming], a display formula left open at the end (`$$` or `\[`
/// without its closer) becomes a [pendingMathLanguage] fence holding its
/// source, so the half-written formula never flashes as an error or as
/// Markdown-mangled prose.
String normalizeMath(String source,
    {bool streaming = false,
    bool search = false,
    void Function(int start, int end)? onIndentedCode,
    void Function(int start, int end)? onProtectedRange}) {
  if (!(onIndentedCode != null && codeIndent.hasMatch(source)) &&
      !(onProtectedRange != null && source.contains('<')) &&
      !source.contains(r'\begin{') &&
      !source.contains(r'$') &&
      !source.contains(r'\(') &&
      !source.contains(r'\[')) {
    return source;
  }
  return _MathScanner(
          source, streaming, search, onProtectedRange, onIndentedCode)
      .run();
}

/// Whether the `$` at [open] is a valid inline-math opener.
bool _inlineDollarCanOpen(String text, int open) {
  if (open + 1 >= text.length) return false;
  if (open > 0 && text.codeUnitAt(open - 1) == _dollar) return false;
  final first = text.codeUnitAt(open + 1);
  return first != _dollar &&
      (first == _newline || first == 0x0D || !_isSpace(first));
}

/// Whether the `$` at [open] starts inline maths, and where its closing `$`
/// is (-1 when it is prose).
int inlineDollarCloser(String text, int open) {
  final n = text.length;
  if (!_inlineDollarCanOpen(text, open)) return -1;
  final first = text.codeUnitAt(open + 1);
  var k = open + 1;
  while (k < n) {
    final c = text.codeUnitAt(k);
    // Math can span lines, but not code spans or fenced code blocks.
    if (c == _backtick) return -1;
    if (c == _newline) {
      final lineEnd = text.indexOf('\n', k + 1);
      final line = text.substring(k + 1, lineEnd < 0 ? n : lineEnd);
      if (_Fence.open(line) != null) return -1;
    }
    if (c == _backslash && k + 1 < n) {
      k += 2;
      continue;
    }
    if (c == _dollar) break;
    k += 1;
  }
  if (k >= n) return -1;
  // Half of a `$$`.
  if (k + 1 < n && text.codeUnitAt(k + 1) == _dollar) return -1;
  // `$5 and $10`: the closer hugs the text before it, never a space.
  if (_isSpace(text.codeUnitAt(k - 1)) &&
      (!text.substring(open + 1, k).contains('\n') ||
          text.substring(open + 1, k).trim().isEmpty)) return -1;
  // `$5-$10`, `$5，$10`: a closer followed by a digit is the next price.
  if (k + 1 < n && _isDigit(text.codeUnitAt(k + 1))) return -1;
  final body = text.substring(open + 1, k);
  // In `|$5|USD|$x$|` the second dollar opens the final cell's math.
  // Do not consume it as the closing mark of `$5|USD|$`.
  if (body.endsWith('|') &&
      _isDigit(first) &&
      ('|'.allMatches(body).length.isOdd ||
          RegExp(r'[^|\s$][^|\n$]*\$[ \t]*(?:\||\r?$)', multiLine: true)
                  .matchAsPrefix(text, k + 1) !=
              null)) return -1;
  // CJK prose can run straight from a price into the next formula.
  if (_isDigit(first) &&
      RegExp(r'^[0-9.,]+[，。！？、：；\u3400-\u9fff]').hasMatch(body) &&
      RegExp(r'[^\s$\n][^$\n]*\$').matchAsPrefix(text, k + 1) != null)
    return -1;
  if (_readsAsPrices(body)) return -1;
  return k;
}

/// Closer for `\(...\)` / `\[...\]`, refusing to cross a Markdown fence.
int mathDelimiterCloser(String text, int from, String closer) {
  final end = text.indexOf(closer, from);
  return end < 0 || _hasFenceBefore(text, from, end) ? -1 : end;
}

/// Whether a Markdown fence opens after [from] and before [end]. When [end]
/// is omitted, inspect the rest of the source. All math delimiters and bare
/// environments use this boundary so a formula cannot absorb fenced code.
bool _hasFenceBefore(String text, int from, [int? end]) {
  var newline = text.indexOf('\n', from);
  while (newline >= 0 && (end == null || newline < end)) {
    final lineStart = newline + 1;
    if (end != null && lineStart >= end) return false;
    final lineEnd = text.indexOf('\n', lineStart);
    final stop =
        end == null ? lineEnd : (lineEnd < 0 || lineEnd >= end ? end : lineEnd);
    if (_Fence.open(text.substring(lineStart, stop < 0 ? text.length : stop)) !=
        null) return true;
    if (lineEnd < 0 || (end != null && lineEnd >= end)) return false;
    newline = lineEnd;
  }
  return false;
}

/// `5 and 10` between two dollars (`$5 and 10$`): an amount followed by words
/// and nothing a formula would contain.
bool _readsAsPrices(String body) {
  if (body.isEmpty || !_isDigit(body.codeUnitAt(0))) return false;
  if (!body.contains(RegExp(r'\s'))) return false;
  // Opening Markdown emphasis before the next formula is not an operator.
  final candidate = body.replaceFirst(RegExp(r'\s[*_~]+$'), '');
  if (candidate.contains(RegExp(r'[\\^_{}=+<>*/×÷−]'))) return false;
  final hasArithmeticHyphen = RegExp(r'(?:\d-\d|\s-\s)').hasMatch(candidate) ||
      RegExp(r'\b([A-Za-z]+)-([A-Za-z]+)\b').allMatches(candidate).any(
          (match) =>
              match.group(1)!.length == 1 && match.group(2)!.length == 1);
  return !hasArithmeticHyphen;
}

bool _looksLikeMultilineMath(String body) {
  final lines = body.split('\n');
  if (lines.skip(1).any((line) => RegExp(
          r'^[ \t]*(?:[-+*][ \t]+|\d+[.)][ \t]+|#{1,6}[ \t]+|>[ \t]?|`{3,}|~{3,})')
      .hasMatch(line))) {
    return false;
  }
  return RegExp(r'[\\^_{}=+<>*/×÷−-]').hasMatch(body);
}

/// The closing `$$` of a display formula whose body starts at [from], or
/// -1. The formula does not run into a code fence.
int displayDollarCloser(String text, int from) {
  var end = text.indexOf(r'$$', from);
  while (end > 0) {
    var run = end;
    while (run > from && text.codeUnitAt(run - 1) == _backslash) {
      run--;
    }
    if ((end - run).isEven) break;
    end = text.indexOf(r'$$', end + 1);
  }
  if (end == -1) return -1;
  final body = text.substring(from, end);
  if (body.trim().isEmpty) return -1;
  return _hasFenceBefore(text, from, end) ? -1 : end;
}

class _MathScanner {
  _MathScanner(this.text, this.streaming, this.search, this.onProtectedRange,
      this.onIndentedCode);
  final void Function(int start, int end)? onIndentedCode;
  final bool search;
  final void Function(int start, int end)? onProtectedRange;

  final String text;
  final bool streaming;
  final _out = StringBuffer();

  int get _n => text.length;

  // A token between dollar signs in a URL belongs to the address.
  // Only the visible label is eligible for formula normalization.
  static final _destination = RegExp(r'\]' + inlineDestinationPattern);
  static final _address = RegExp(
      r'<?(?:https?://|www\.|mailto:|xmpp:)(?:\\\||[^\s<>|])+',
      caseSensitive: false);

  void _display(int start, int stop, {int delimiter = 2}) {
    onProtectedRange?.call(start, stop);
    // Search splits paragraphs before removing bracket math. Hide the
    // entire atom now so blank lines never expose TeX as searchable prose.
    if (search) {
      _out.write(r'\[0\]');
      return;
    }
    final body = _repairMathRowBreaks(
        text.substring(start + delimiter, stop - delimiter));
    _out
      ..write(r'\[')
      ..write(text[start] == r'$' ? dollarBody(body) : body)
      ..write(r'\]');
    // Keep a trailing sentence out of the parser's display closing line.
    if (stop >= _n || text[stop] == '\n' || text[stop] == '\r') return;
    if (text.substring(start, stop).contains('\n') &&
        text.substring(stop, _lineEnd(stop)).trim().isNotEmpty) {
      _out.write('\n');
    }
  }

  int? _rawHtmlEnd(int start) {
    if (text.startsWith('<!--', start)) {
      final stop = text.indexOf('-->', start + 4);
      return stop < 0 ? null : stop + 3;
    }
    final tag = html.htmlTagAt(text, start);
    if (tag == null) return null;
    final kind = html.MarkdownHtml.defaults[tag.name]?.kind;
    if (kind == null) return null;
    if (tag.closing || tag.isVoid) return tag.end;
    if (kind != html.HtmlTagKind.code &&
        kind != html.HtmlTagKind.codeBlock &&
        kind != html.HtmlTagKind.hidden) return tag.end;
    return html.matchingCloseTag(text, tag.name, tag.end, nested: false)?.end;
  }

  String run() {
    var i = 0;
    var lineStart = 0;
    var atLineStart = true;
    _Fence? fence;
    var paragraphEnd = -1;
    int? itemColumn;
    late final definitions =
        referenceRanges(text, MarkdownDefinitions.collect(text));
    while (i < _n) {
      if (atLineStart) {
        atLineStart = false;
        lineStart = i;
        final lineEnd = _lineEnd(i);
        final line = text.substring(i, lineEnd);
        final open = fence;
        if (open != null) {
          if (open.closedBy(line)) fence = null;
          _copyLine(i, lineEnd);
          i = lineEnd < _n ? lineEnd + 1 : _n;
          atLineStart = true;
          continue;
        }
        // Skip standalone indented samples before interpreting dollars.
        // List continuations are relative to their item's content column.
        if (line.trim().isNotEmpty) {
          final indent = indentWidth(line);
          final afterBlank = i == 0 ||
              i == 1 ||
              text
                  .substring(text.lastIndexOf('\n', i - 2) + 1, i - 1)
                  .trim()
                  .isEmpty;
          if (afterBlank && indent < (itemColumn ?? 0)) itemColumn = null;
          if (indent < 4)
            itemColumn = listMarkerAt(line)?.contentCol ?? itemColumn;
          if (afterBlank &&
              indent >= (itemColumn ?? 0) + 4 &&
              codeIndent.hasMatch(line)) {
            var stop = lineEnd;
            for (var next = lineEnd + 1; next < _n;) {
              final nextEnd = _lineEnd(next);
              final continuation = text.substring(next, nextEnd);
              if (continuation.trim().isNotEmpty) {
                if (!codeIndent.hasMatch(continuation)) break;
                stop = nextEnd;
              }
              next = nextEnd + 1;
            }
            onIndentedCode?.call(i, stop);
            _copyLine(i, stop);
            i = stop < _n ? stop + 1 : _n;
            atLineStart = true;
            continue;
          }
        }
        if (line.contains(']:') && definitions[i] != null) {
          final stop = definitions[i]!;
          _copyLine(i, stop);
          i = stop < _n ? stop + 1 : _n;
          atLineStart = true;
          continue;
        }
        final opens = _Fence.open(line);
        if (opens != null) {
          fence = opens;
          _copyLine(i, lineEnd);
          i = lineEnd < _n ? lineEnd + 1 : _n;
          atLineStart = true;
          continue;
        }
      }
      final c = text.codeUnitAt(i);
      if (c == _newline) {
        _out.writeCharCode(c);
        i += 1;
        atLineStart = true;
        continue;
      }
      if (text[i] == '<') {
        final stop = _rawHtmlEnd(i);
        if (stop != null) {
          onProtectedRange?.call(i, stop);
          _out.write(text.substring(i, stop));
          i = stop;
          continue;
        }
      }
      if (text[i] == ']' || text[i] == '<' || 'hHwWmMxX'.contains(text[i])) {
        final target =
            (text[i] == ']' ? _destination : _address).matchAsPrefix(text, i);
        if (target != null) {
          _out.write(target[0]);
          i = target.end;
          continue;
        }
      }
      if (c == _backtick) {
        if (i > paragraphEnd) paragraphEnd = _paragraphEnd(i);
        final end = _codeSpanEnd(i, paragraphEnd);
        _out.write(text.substring(i, end));
        i = end;
        continue;
      }
      if (c == _backslash && i + 1 < _n) {
        final env = displayEnvironment.matchAsPrefix(text, i);
        if (env != null) {
          if (!_hasFenceBefore(text, i, env.end)) {
            _display(i, env.end, delimiter: 0);
            i = env.end;
            continue;
          }
        }
        if (streaming &&
            text.substring(lineStart, i).trim().isEmpty &&
            _structuredEnvironment.matchAsPrefix(text, i) != null &&
            !_hasFenceBefore(text, i)) {
          _pending(i, 0, lineStart);
          return _out.toString();
        }
        final next = text.codeUnitAt(i + 1);
        if (next == _openBracket || text[i + 1] == '(') {
          final close = mathDelimiterCloser(
              text, i + 2, next == _openBracket ? r'\]' : r'\)');
          if (close >= 0) {
            final body = text.substring(i + 2, close);
            final formula = isMathBody(body.trim());
            if ((next == _openBracket && formula) || _isStructuredMath(body)) {
              _display(i, close + 2);
            } else if (!formula) {
              // Keep escaped punctuation visible in the index and prevent
              // highlight directives making the pair look like math.
              _out
                ..write(next == _openBracket ? '&#91;' : '&#40;')
                ..write(body)
                ..write(next == _openBracket ? '&#93;' : '&#41;');
            } else {
              _out.write(text.substring(i, close + 2));
            }
            i = close + 2;
            continue;
          }
        }
        if ((next == _openBracket || text[i + 1] == '(') &&
            streaming &&
            !_hasFenceBefore(text, i + 2)) {
          _pending(i, 2, lineStart);
          return _out.toString();
        }
        _out.write(text.substring(i, i + 2));
        i += 2;
        if (next == _newline) atLineStart = true;
        continue;
      }
      if (c == _dollar) {
        if (i + 1 < _n && text.codeUnitAt(i + 1) == _dollar) {
          final end = displayDollarCloser(text, i + 2);
          if (end != -1) {
            _display(i, end + 2);
            i = end + 2;
            continue;
          }
          if (streaming &&
              _hasDisplayBody(i + 2) &&
              !_hasFenceBefore(text, i + 2)) {
            _pending(i, 2, lineStart);
            return _out.toString();
          }
          _out.write(r'$$');
          i += 2;
          continue;
        }
        final end = inlineDollarCloser(text, i);
        if (end != -1) {
          final body = text.substring(i + 1, end);
          if (_isStructuredMath(body)) {
            _display(i, end + 1, delimiter: 1);
          } else {
            _out
              ..write(r'\(')
              ..write(dollarBody(body))
              ..write(r'\)');
          }
          i = end + 1;
          continue;
        }
        if (streaming &&
            _inlineDollarCanOpen(text, i) &&
            _startsStructuredMath(text.substring(i + 1)) &&
            !_hasFenceBefore(text, i + 1)) {
          _pending(i, 1, lineStart);
          return _out.toString();
        }
        final remaining = text.substring(i + 1);
        if (streaming &&
            remaining.contains('\n') &&
            _looksLikeMultilineMath(remaining) &&
            !_readsAsPrices(remaining) &&
            !_hasFenceBefore(text, i + 1)) {
          _pending(i, 1, lineStart);
          return _out.toString();
        }
      }
      _out.writeCharCode(c);
      i += 1;
    }
    return _out.toString();
  }

  int _lineEnd(int from) {
    final end = text.indexOf('\n', from);
    return end == -1 ? _n : end;
  }

  void _copyLine(int from, int lineEnd) {
    _out.write(text.substring(from, lineEnd));
    if (lineEnd < _n) _out.write('\n');
  }

  /// Whether an open `$$` at the end has anything but blanks after it — a
  /// bare `$$` (or `$$$` of a price) is not worth a pending block yet.
  bool _hasDisplayBody(int from) => text.substring(from).trim().isNotEmpty;

  /// Where the paragraph holding [i] ends (a blank line, or the text's end).
  int _paragraphEnd(int i) {
    final blank = _blankLine.allMatches(text, i).firstOrNull;
    return blank == null ? _n : blank.start;
  }

  static final _blankLine = RegExp(r'\n[ \t>]*\n');

  /// End of the code span opening at [i] (past its closing backticks), or of
  /// the backtick run itself when nothing closes it before [limit].
  int _codeSpanEnd(int i, int limit) {
    var run = 0;
    while (i + run < _n && text.codeUnitAt(i + run) == _backtick) {
      run += 1;
    }
    var k = i + run;
    while (k < limit) {
      final close = text.indexOf('`', k);
      if (close == -1 || close >= limit) break;
      var len = 0;
      while (close + len < _n && text.codeUnitAt(close + len) == _backtick) {
        len += 1;
      }
      if (len == run) return close + len;
      k = close + len;
    }
    return i + run;
  }

  /// The rest of the text, from the opener at [at] ([length] code units), as
  /// a [pendingMathLanguage] fence. The fence repeats the line's quote /
  /// indent prefix so it stays inside the block the formula was in.
  void _pending(int at, int length, int lineStart) {
    onProtectedRange?.call(at, _n);
    var prefixEnd = lineStart;
    while (prefixEnd < at && _isPrefixChar(text.codeUnitAt(prefixEnd))) {
      prefixEnd += 1;
    }
    final prefix = text.substring(lineStart, prefixEnd);
    final rest = text.substring(at + length);
    final fence = '`' * _fenceLength(rest);
    if (prefixEnd < at) _out.write('\n$prefix');
    _out
      ..write(fence)
      ..write(pendingMathLanguage)
      ..write('\n');
    final firstEnd = rest.indexOf('\n');
    final first = firstEnd == -1 ? rest : rest.substring(0, firstEnd);
    final after = firstEnd == -1 ? '' : rest.substring(firstEnd + 1);
    if (first.trim().isNotEmpty) {
      _out.write('$prefix${first.trimLeft()}');
      if (firstEnd != -1) _out.write('\n$after');
    } else {
      _out.write(after);
    }
  }

  /// A fence longer than any backtick run at the start of a line in [body].
  static int _fenceLength(String body) {
    var longest = 0;
    for (final match
        in RegExp(r'^[ \t>]*(`+)', multiLine: true).allMatches(body)) {
      if (match.group(1)!.length > longest) longest = match.group(1)!.length;
    }
    return longest < 3 ? 3 : longest + 1;
  }
}

/// An open code fence: its character, run length and quote depth.
class _Fence {
  const _Fence(this.char, this.length);

  final int char;
  final int length;

  static final _opener = RegExp(
      r'^[ \t]*(?:>[ \t]?)*[ \t]*(?:[-+*][ \t]+|\d+[.)][ \t]+)?(`{3,}|~{3,})');

  /// The fence [line] opens, if it opens one.
  static _Fence? open(String line) {
    final match = _opener.firstMatch(line);
    if (match == null) return null;
    final run = match.group(1)!;
    // A backtick fence's info string cannot contain backticks.
    if (run.codeUnitAt(0) == _backtick && line.indexOf('`', match.end) != -1) {
      return null;
    }
    return _Fence(run.codeUnitAt(0), run.length);
  }

  bool closedBy(String line) {
    final match =
        RegExp(r'^[ \t]*(?:>[ \t]?)*[ \t]*(`+|~+)[ \t]*\r?$').firstMatch(line);
    if (match == null) return false;
    final run = match.group(1)!;
    return run.codeUnitAt(0) == char && run.length >= length;
  }
}

const _dollar = 0x24;
const _backslash = 0x5C;
const _backtick = 0x60;
const _newline = 0x0A;
const _openBracket = 0x5B;

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

bool _isSpace(int c) =>
    c == 0x20 ||
    c == 0x09 ||
    c == 0x0A ||
    c == 0x0D ||
    c == 0xA0 ||
    c == 0x3000;

bool _isPrefixChar(int c) => c == 0x20 || c == 0x09 || c == 0x3E /* > */;
