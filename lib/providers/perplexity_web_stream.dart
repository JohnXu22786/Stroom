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

// Workflow items have independent chunk indices. Only explicitly labelled
// answers may contribute text, even when a status item uses the same schema.
class _Workflow {
  final items = <(int, int), List<String>>{};
  Never invalid() => throw StateError('Invalid Perplexity workflow');
  String get answer {
    final keys = items.keys.toList()
      ..sort(
        (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1),
      );
    return keys.map((k) => items[k]!.join()).join();
  }

  void item((int, int) key, Object? value) {
    items.remove(key);
    if (value is! Map) invalid();
    final payload = value['payload'];
    final text = payload is Map ? payload['text_payload'] : null;
    if (((text is Map ? text['variant'] : null) ?? value['variant']) !=
        'answer')
      return;
    final chunks = text is Map ? text['chunks'] : null;
    final content = text is Map ? text['text'] : null;
    if (chunks is List && chunks.isNotEmpty) {
      if (!chunks.every((c) => c is String)) invalid();
      items[key] = chunks.cast<String>().toList();
    } else {
      items[key] = [if (content is String && content.isNotEmpty) content];
    }
  }

  void step(int i, Object? value) {
    if (value is! Map) invalid();
    final entries = value['items'] ?? const [];
    if (entries is! List) invalid();
    items.removeWhere((k, _) => k.$1 == i);
    for (var j = 0; j < entries.length; j++) {
      item((i, j), entries[j]);
    }
  }

  void snapshot(Object? value) {
    if (value is! Map) invalid();
    final steps = value['steps'];
    if (steps is! List) invalid();
    items.clear();
    for (var i = 0; i < steps.length; i++) {
      step(i, steps[i]);
    }
  }

  void apply(Map block) {
    final diff = block['diff_block'];
    if (diff == null) {
      snapshot(block['workflow_block']);
      return;
    }
    if (diff is! Map ||
        diff['field'] != 'workflow_block' ||
        diff['patches'] is! List)
      invalid();
    for (final patch in diff['patches'] as List) {
      if (patch is! Map || patch['path'] is! String) invalid();
      final path = patch['path'] as String;
      final value = patch['value'];
      if (path == '') {
        snapshot(value);
        continue;
      }
      final match = RegExp(
        r'^/steps/([0-9]+)(?:/items/([0-9]+)(?:/payload/text_payload/(text|chunks/([0-9]+)))?)?$',
      ).firstMatch(path);
      if (match == null) {
        if (path.contains('/text_payload')) invalid();
        continue;
      }
      if (!const {'add', 'replace'}.contains(patch['op'])) invalid();
      final i = int.parse(match[1]!);
      if (match[2] == null) {
        step(i, value);
        continue;
      }
      final key = (i, int.parse(match[2]!));
      if (match[3] == null) {
        item(key, value);
        continue;
      }
      final parts = items[key];
      if (parts == null) continue;
      if (value is! String) invalid();
      if (match[3] == 'text') {
        if (value.isNotEmpty && parts.every((part) => part.isEmpty)) {
          items[key] = [value];
        }
        continue;
      }
      final index = int.parse(match[4]!);
      if (index > parts.length) invalid();
      if (index == parts.length) {
        parts.add(value);
      } else {
        parts[index] = value;
      }
    }
  }
}

/// Keep the latest answer revision until the terminal event.
Stream<AIStreamEvent> decodePerplexityWeb(Stream<List<int>> bytes) async* {
  final workflow = _Workflow();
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
          final answer = workflow.items.isEmpty
              ? parts.join()
              : workflow.answer;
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
        if (block['intended_usage'] == 'workflow_root') {
          workflow.apply(block);
          continue;
        }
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
