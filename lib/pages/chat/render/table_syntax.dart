// Adapted from dsh-Go c7a17b1 (AGPL-3.0), see NOTICE.md.
// Table headers set in bold, the way GitHub and the chat apps show them.
// gpt_markdown hands the header style to its cells as an inherited default,
// which the reply's explicit body weight overrides, so the header cells are
// marked up as bold before parsing instead.

import 'package:gpt_markdown/plusparse/scanner.dart'
    show codeSpanAt, backtickRunAt;
import 'math_syntax.dart';

/// [source] with the header cells of every pipe table wrapped in `**…**`.
///
/// Code fences are skipped; a cell that is empty or already carries
/// emphasis markers is left as written.
String boldTableHeaders(String source) {
  if (!source.contains('|') || !source.contains('-')) return source;
  final out = StringBuffer();
  var cursor = 0;
  for (final table in tableRanges(source)) {
    final end = source.indexOf('\n', table.start);
    final line = source.substring(table.start, end);
    out
      ..write(source.substring(cursor, table.start))
      ..write(_boldRow(line));
    cursor = end;
  }
  return cursor == 0
      ? source
      : (out..write(source.substring(cursor))).toString();
}

final _fence = RegExp(
    r'^[ \t]*(?:>[ \t]?)*[ \t]*(?:[-+*][ \t]+|\d+[.)][ \t]+)?(`{3,}(?![^\n]*`)|~{3,})');
final _fenceClose = RegExp(r'^[ \t]*(?:>[ \t]?)*[ \t]*(`{3,}|~{3,})[ \t]*\r?$');
final _delimiterCell = RegExp(r'^\s*:?-+:?\s*$');

/// GFM cell boundaries in raw or normalized text. Pipes inside a
/// complete code span or a pair of math delimiters belong to that cell.
Iterable<int> cellSeparators(String row) sync* {
  var i = 0;
  while (i < row.length) {
    final c = row[i];
    if (c == '`') {
      final span = codeSpanAt(row, i);
      i = span == null ? i + backtickRunAt(row, i) : span.close + span.run;
      continue;
    }
    if (c == '\\') {
      final end = row.startsWith(r'\(', i) ? row.indexOf(r'\)', i + 2) : -1;
      i = end < 0 ? i + 2 : end + 2;
      continue;
    }
    if (c == r'$') {
      final close = inlineDollarCloser(row, i);
      if (close >= 0) {
        i = close + 1;
        continue;
      }
    }
    if (c == '|') yield i;
    i++;
  }
}

List<String> splitCells(String row) {
  final parts = <String>[];
  var start = 0;
  for (final i in cellSeparators(row)) {
    parts.add(row.substring(start, i));
    start = i + 1;
  }
  return parts..add(row.substring(start));
}

String _unquoted(String line) =>
    line.trim().replaceFirst(RegExp(r'^(?:>[ \t]?)*'), '').trim();

/// A GFM delimiter row with as many cells as the header (`a | b` over `---`
/// is a heading, not a table).
bool _isDelimiterRow(String line, int headerCells) {
  final t = _unquoted(line);
  if (!t.contains('-') || !t.contains('|')) return false;
  final cells = _cellsOf(t);
  return cells.length == headerCells && cells.every(_delimiterCell.hasMatch);
}

List<String> _cellsOf(String row) {
  var t = row;
  if (t.startsWith('|')) t = t.substring(1);
  if (t.endsWith('|') && !t.endsWith(r'\|')) t = t.substring(0, t.length - 1);
  return splitCells(t);
}

/// The header row with each cell's text in `**…**`, keeping the row's quote
/// prefix, its pipes and the spaces around each cell.
String _boldRow(String line) {
  final prefix = RegExp(r'^[ \t]*(?:>[ \t]?)*').firstMatch(line)!.group(0)!;
  final body = line.substring(prefix.length);
  final parts = splitCells(body);
  for (var i = 0; i < parts.length; i++) {
    final cell = parts[i];
    final text = cell.trim();
    // The empty parts outside the leading / trailing pipe, and cells that
    // already have emphasis, stay as they are.
    if (text.isEmpty || text.contains('*') || text.contains('_')) continue;
    final start = cell.indexOf(text);
    parts[i] =
        '${cell.substring(0, start)}**$text**${cell.substring(start + text.length)}';
  }
  return prefix + parts.join('|');
}

/// Source ranges of standalone pipe tables, skipping fenced samples.
Iterable<({int start, int end})> tableRanges(String source) sync* {
  for (final block in chatBlockRanges(source)) {
    if (!block.code) yield (start: block.start, end: block.end);
  }
}

/// Standalone indented samples and tables need custom Stroom actions.
/// Fenced samples belong to the Markdown engine, including their indentation.
Iterable<({int start, int end, bool code})> chatBlockRanges(String source,
    {bool streaming = false}) sync* {
  if (!source.contains('|') && !codeIndent.hasMatch(source)) return;
  // The same scanner handles escaped markers, code spans and fenced samples.
  // Blank lines and indentation inside a display belong to the formula.
  final indented = <int, int>{};
  final protected = <({int start, int end})>[];
  normalizeMath(source,
      streaming: streaming,
      onIndentedCode: (start, end) => indented[start] = end,
      onProtectedRange: (start, end) =>
          protected.add((start: start, end: end)));
  var range = 0;
  final lines = source.split('\n');
  String? fence;
  var offset = 0;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final start = offset;
    offset += line.length + 1;
    while (range < protected.length && protected[range].end <= start) {
      range++;
    }
    if (range < protected.length && protected[range].start < start) continue;
    final codeEnd = indented[start];
    if (codeEnd != null) {
      while (offset <= codeEnd) {
        offset += lines[++i].length + 1;
      }
      yield (start: start, end: codeEnd, code: true);
      continue;
    }
    final marker = _fence.firstMatch(line)?.group(1);
    if (fence != null) {
      final close = _fenceClose.firstMatch(line)?.group(1);
      if (close != null && close[0] == fence[0] && close.length >= fence.length)
        fence = null;
      continue;
    }
    if (marker != null) {
      fence = marker;
      continue;
    }
    if (i + 1 >= lines.length ||
        !line.contains('|') ||
        !_isDelimiterRow(lines[i + 1], _cellsOf(_unquoted(line)).length))
      continue;
    offset += lines[++i].length + 1;
    while (i + 1 < lines.length &&
        lines[i + 1].contains('|') &&
        !_fence.hasMatch(lines[i + 1])) {
      offset += lines[++i].length + 1;
    }
    yield (start: start, end: offset - 1, code: false);
  }
}

/// Search the text in cells without also counting the Markdown grid itself.
String withoutTableBorders(String source) {
  if (!source.contains('|')) return source;
  final out = StringBuffer();
  var cursor = 0;
  for (final table in tableRanges(source)) {
    out.write(source.substring(cursor, table.start));
    final lines = source.substring(table.start, table.end).split('\n');
    for (var row = 0; row < lines.length; row++) {
      if (row == 1) continue;
      for (final cell in _cellsOf(_unquoted(lines[row]))) {
        // Cells are inline. Keep the paragraph indexer from interpreting
        // a comparison, heading or list marker as block syntax.
        final text = cell.trim();
        out.write(text.replaceFirstMapped(
          RegExp(r'^(?:>|#{1,6}(?=\s|$)|[-+*](?=\s|$)|\d+[.)](?=\s|$))'),
          (m) =>
              m[0]!.substring(0, m[0]!.length - 1) +
              '\\' +
              m[0]![m[0]!.length - 1],
        ));
        out.write('\n\n');
      }
    }
    cursor = table.end;
  }
  if (cursor == 0) return source;
  out.write(source.substring(cursor));
  return out.toString();
}
