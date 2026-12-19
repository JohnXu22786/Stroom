import 'dart:convert';
import 'dart:typed_data';

const _limit = 8 * 1024 * 1024;

Future<String> readGeminiWebSnapshot(
  Stream<List<int>> bytes, {
  Duration idle = const Duration(seconds: 60),
}) async {
  final buffer = BytesBuilder();
  try {
    await for (final chunk in bytes.where((b) => b.isNotEmpty).timeout(idle)) {
      if (chunk.length > _limit - buffer.length) {
        throw const FormatException();
      }
      buffer.add(chunk);
    }
    return geminiWebSnapshot(utf8.decode(buffer.takeBytes()));
  } on Exception {
    throw const FormatException('Invalid Gemini website stream');
  }
}

/// Offline decoder for cumulative Gemini website snapshots. A snapshot alone
/// cannot establish successful completion of the upstream conversation.
String geminiWebSnapshot(String raw) {
  const invalid = FormatException('Invalid Gemini website snapshot');
  if (raw.length > _limit) throw invalid;
  String? latest;
  var started = false;
  var pending = false;
  try {
    for (final line in const LineSplitter().convert(raw)) {
      final value = line.trim();
      if (value.isEmpty) continue;
      if (!started) {
        if (value != ")]}'") throw invalid;
        started = true;
        continue;
      }
      if (RegExp(r'^[0-9]+$').hasMatch(value)) {
        if (pending) throw invalid;
        pending = true;
        continue;
      }
      pending = false;
      final rows = jsonDecode(value);
      if (rows is! List || rows.isEmpty) throw invalid;
      for (final row in rows) {
        if (row is! List ||
            row.length < 3 ||
            row[0] != 'wrb.fr' ||
            row[2] is! String)
          throw invalid;
        final inner = jsonDecode(row[2] as String);
        if (inner case [_, _, _, _, [[_, final List chunks, ...], ...], ...]) {
          if (chunks.any((chunk) => chunk is! String)) throw invalid;
          final text = chunks.join();
          if (text.trim().isNotEmpty) latest = text;
        } else {
          throw invalid;
        }
      }
    }
  } on FormatException {
    throw invalid;
  }
  if (pending || latest == null) throw invalid;
  return latest;
}
