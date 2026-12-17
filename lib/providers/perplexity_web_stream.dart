import 'dart:convert';

import '../models/ai_stream_event.dart';
import '../services/sse_data_line.dart';

List<String> _snapshot(Object? value) {
  if (value is Map) {
    final chunks = value['chunks'];
    if (chunks is List && chunks.every((v) => v is String)) {
      return List<String>.of(chunks.cast<String>());
    }
    if (value['answer'] is String) return [value['answer'] as String];
  }
  throw StateError('Invalid Perplexity snapshot');
}

/// Keep the latest ask_text revision until the terminal event.
Stream<AIStreamEvent> decodePerplexityWeb(Stream<List<int>> bytes) async* {
  var parts = <String>[];
  var remaining = 16 * 1024 * 1024;
  final lines = bytes
      .map((chunk) {
        remaining -= chunk.length;
        if (remaining < 0) throw StateError('Oversized Perplexity response');
        return chunk;
      })
      .transform(utf8.decoder)
      .transform(const LineSplitter());
  try {
    await for (final line in lines) {
      if (line.startsWith('event:')) {
        final event = line.substring(6).trim();
        if (event == 'error') throw StateError('Perplexity request failed');
        if (event == 'end_of_stream') {
          final answer = parts.join();
          if (answer.trim().isEmpty) break;
          yield AIStreamEvent(answer);
          return;
        }
      }
      final data = sseDataLineValue(line);
      if (data == null || data.trim().isEmpty) continue;
      final frame = jsonDecode(data);
      if (frame is! Map ||
          frame['error'] != null ||
          const {'FAILED', 'ERROR', 'CANCELLED'}.contains(frame['status'])) {
        throw StateError('Perplexity request failed');
      }
      final blocks = frame['blocks'] ?? const [];
      if (blocks is! List) throw StateError('Invalid Perplexity blocks');
      for (final block in blocks) {
        if (block is! Map) throw StateError('Invalid Perplexity block');
        if (block['intended_usage'] != 'ask_text') continue;
        final diff = block['diff_block'];
        if (diff == null) {
          parts = _snapshot(block['markdown_block']);
          continue;
        }
        if (diff is! Map ||
            diff['field'] != 'markdown_block' ||
            diff['patches'] is! List) {
          throw StateError('Unsupported Perplexity update');
        }
        for (final patch in diff['patches'] as List) {
          if (patch is! Map ||
              !const {null, 'add', 'replace'}.contains(patch['op'])) {
            throw StateError('Unsupported Perplexity operation');
          }
          final path = patch['path'];
          final value = patch['value'];
          if (path == '') {
            parts = _snapshot(value);
            continue;
          }
          final match = path is String
              ? RegExp(r'^/chunks/([0-9]+)$').firstMatch(path)
              : null;
          final index = match == null ? null : int.tryParse(match[1]!);
          if (index == null || index > parts.length || value is! String) {
            throw StateError('Invalid Perplexity patch');
          }
          if (index == parts.length) {
            parts.add(value);
          } else {
            parts[index] = value;
          }
        }
      }
    }
  } on FormatException {
    throw StateError('Malformed Perplexity response');
  }
  throw StateError('Incomplete Perplexity response');
}
