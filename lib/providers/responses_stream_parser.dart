import '../models/ai_stream_event.dart';

/// Removes binary image payloads from response snapshots that may be persisted
/// with conversation diagnostics. Image events keep their original bytes for
/// attachment storage and rendering.
Map<String, dynamic> sanitizeResponsesDiagnosticData(
  Map<String, dynamic> responseData,
) =>
    Map<String, dynamic>.from(_sanitizeDiagnosticValue(responseData) as Map);

dynamic _sanitizeDiagnosticValue(dynamic value) {
  if (value is List) {
    return value.map(_sanitizeDiagnosticValue).toList();
  }
  if (value is Map) {
    final type = value['type'];
    return {
      for (final entry in value.entries)
        entry.key: _isImagePayloadField(type, entry.key, entry.value)
            ? '[image data stored as attachment]'
            : _sanitizeDiagnosticValue(entry.value),
    };
  }
  return value;
}

bool _isImagePayloadField(dynamic type, dynamic key, dynamic value) {
  if (key == 'partial_image_b64') return true;
  if (type == 'image_generation_call' && key == 'result') return true;
  if ((type == 'image' || type == 'output_image') && key == 'data') return true;
  if ((key == 'image_url' || key == 'result') &&
      value is String &&
      value.startsWith('data:image/')) {
    return true;
  }
  return false;
}

/// Accumulated state for the Responses SSE item/delta event protocol.
class ResponsesStreamAccumulator {
  final Map<int, Map<String, dynamic>> functionCalls = {};
  final Map<int, StringBuffer> argumentBuffers = {};
  final List<_ReasoningSummary> _summaries = [];
  int _deltaSequence = 0;
  final Map<String, int> _reasoningOutputs = {};
  final Map<int, String> _reasoningItems = {};

  (int?, String?) _identityFor(int? index, String? id) {
    if (index != null && id != null && _reasoningItems[index] != id) {
      _reasoningOutputs[id] = index;
      _reasoningItems[index] = id;
      // A later announcement can also identify previously partial deltas.
      final keys = <int>{};
      for (final part in _summaries) {
        if (part.outputIndex != index && part.itemId != id) continue;
        part.bind(index, null, id);
        final key = part.summaryIndex ?? part.announcedIndex;
        if (key != null && part.completed == null && part.acceptsDeltas) {
          keys.add(key);
        }
      }
      final active = <int?, _ReasoningSummary>{};
      int? announced;
      _summaries.removeWhere((part) {
        if (part.outputIndex != index) return false;
        if (part.announcedIndex != null) announced = part.announcedIndex;
        if (part.completed != null) {
          announced = null;
          return false;
        }
        final key = part.summaryIndex ??
            part.announcedIndex ??
            announced ??
            keys.singleOrNull;
        if (key == null && !part.acceptsDeltas) return false;
        final first = active.putIfAbsent(key, () => part);
        if (first == part) return false;
        first.deltas.addAll(part.deltas);
        first.deltas.sort((a, b) => a.$1.compareTo(b.$1));
        first.announcedIndex ??= part.announcedIndex;
        first.summaryIndex ??= part.summaryIndex;
        return true;
      });
    }
    return (index ?? _reasoningOutputs[id], id ?? _reasoningItems[index]);
  }

  final Set<String> emittedImageItems = {};
  final Set<String> emittedUnsupportedItems = {};
}

class _ReasoningSummary {
  _ReasoningSummary(this.outputIndex, this.summaryIndex, this.itemId);

  int? outputIndex;
  int? summaryIndex;
  String? itemId;
  final deltas = <(int, String)>[];
  String get streamed => deltas.map((delta) => delta.$2).join();
  String? completed;
  bool acceptsDeltas = true;
  int? announcedIndex;

  bool identifies(int? output, int? summary, String? id) =>
      summary != null &&
      summaryIndex == summary &&
      ((output != null && outputIndex == output) ||
          (id != null && itemId == id));

  void bind(int? output, int? summary, String? id) {
    outputIndex ??= output;
    summaryIndex ??= summary;
    itemId ??= id;
  }

  bool compatible(int? output, int? summary, String? id) =>
      (output == null || outputIndex == null || outputIndex == output) &&
      (summary == null || summaryIndex == null || summaryIndex == summary) &&
      (id == null || itemId == null || itemId == id);
}

/// Parses one Responses SSE event. The returned events are safe to consume
/// incrementally; function calls are finalized from item/done or completed.
List<AIStreamEvent> processResponsesStreamData(
  Map<String, dynamic> data,
  ResponsesStreamAccumulator acc,
) {
  final events = <AIStreamEvent>[];
  final type = data['type'] as String?;
  switch (type) {
    case 'response.output_text.delta':
    case 'response.refusal.delta':
      final text = data['delta'] as String?;
      if (text != null && text.isNotEmpty) {
        events.add(AIStreamEvent(text));
      }

    case 'response.reasoning_text.delta':
      final text = data['delta'] as String?;
      if (text != null && text.isNotEmpty) {
        events.add(AIStreamEvent(text, isReasoning: true));
      }

    case 'response.reasoning_summary_part.added':
      // A new part delimits adjacent deltas even without a summary index.
      final (output, id) = acc._identityFor(
          data['output_index'] as int?, data['item_id'] as String?);
      final summary = data['summary_index'] as int?;
      _ReasoningSummary? announced;
      var nextIndex = 0;
      for (final part in acc._summaries) {
        if (!part.compatible(output, null, id)) continue;
        part.acceptsDeltas = false;
        final previous = part.summaryIndex ?? part.announcedIndex;
        if (previous == null) {
          nextIndex++;
        } else if (previous >= nextIndex) {
          nextIndex = previous + 1;
        }
        if (part.identifies(output, summary, id)) announced = part;
      }
      if (announced != null) {
        announced.acceptsDeltas = true;
        announced.bind(output, summary, id);
      } else {
        acc._summaries.add(_ReasoningSummary(output, summary, id)
          ..announcedIndex = summary ?? nextIndex);
      }

    case 'response.reasoning_summary_text.delta':
      final text = data['delta'] as String?;
      if (text != null && text.isNotEmpty) {
        final (output, id) = acc._identityFor(
            data['output_index'] as int?, data['item_id'] as String?);
        final summary = data['summary_index'] as int?;
        final compatible = acc._summaries.where(
          (part) => part.compatible(output, summary, id),
        );
        if (compatible.any((part) =>
            part.completed != null && part.identifies(output, summary, id))) {
          break;
        }
        final active = compatible.where((part) =>
            part.completed == null &&
            // An ID alone does not establish which indexed item it belongs to.
            (output == null ||
                part.outputIndex != null ||
                part.itemId == null) &&
            (id == null || part.itemId != null || part.outputIndex == null) &&
            (part.acceptsDeltas || part.identifies(output, summary, id)));
        final match = active
                .where((part) => part.identifies(output, summary, id))
                .firstOrNull ??
            active.singleOrNull;
        final current = match ?? _ReasoningSummary(output, summary, id);
        if (match == null) acc._summaries.add(current);
        current.bind(output, summary, id);
        current.deltas.add((acc._deltaSequence++, text));
        events.add(AIStreamEvent(text, isReasoning: true));
      }

    case 'response.reasoning_summary_text.done':
    case 'response.reasoning_summary_part.done':
      final part = data['part'];
      final text = type == 'response.reasoning_summary_text.done'
          ? data['text']
          : part is Map && part['type'] == 'summary_text'
              ? part['text']
              : null;
      if (text is String && text.isNotEmpty) {
        final (output, id) = acc._identityFor(
            data['output_index'] as int?, data['item_id'] as String?);
        _emitCompletedReasoningSummary(
          text,
          output,
          data['summary_index'] as int?,
          acc,
          events,
          itemId: id,
        );
      }

    case 'response.function_call_arguments.delta':
      final index = data['output_index'] as int? ?? 0;
      final delta = data['delta'] as String?;
      if (delta != null && delta.isNotEmpty) {
        acc.argumentBuffers.putIfAbsent(index, StringBuffer.new).write(delta);
      }

    case 'response.function_call_arguments.done':
      final index = data['output_index'] as int? ?? 0;
      final arguments = data['arguments'] as String?;
      if (arguments != null) {
        acc.argumentBuffers[index] = StringBuffer(arguments);
      }

    case 'response.output_item.added':
    case 'response.output_item.done':
      final item = data['item'];
      if (item is Map) {
        _recordOutputItem(
          Map<String, dynamic>.from(item),
          data['output_index'] as int? ?? 0,
          acc,
          events,
          includeReasoning: type == 'response.output_item.done',
          streamingReasoning: true,
          reasoningOutputIndex: data['output_index'] as int?,
        );
      }

    case 'response.completed':
    case 'response.incomplete':
      final response = data['response'];
      if (response is Map) {
        final responseMap = Map<String, dynamic>.from(response);
        final usage = normalizeResponsesUsage(responseMap['usage']);
        if (usage != null) events.add(AIStreamEvent('', usage: usage));
        final output = responseMap['output'];
        if (output is List) {
          for (var i = 0; i < output.length; i++) {
            final item = output[i];
            if (item is Map) {
              _recordOutputItem(
                Map<String, dynamic>.from(item),
                i,
                acc,
                events,
                streamingReasoning: true,
                reasoningOutputIndex: i,
              );
            }
          }
        }
      }

    case 'error':
    case 'response.failed':
      final error = data['error'] ??
          (data['response'] is Map ? (data['response'] as Map)['error'] : null);
      final details = error is Map ? error['message'] ?? error['code'] : error;
      throw Exception('Responses API error: ${details ?? data}');
  }
  if (type?.startsWith('response.audio.') == true &&
      acc.emittedUnsupportedItems.add('event:$type')) {
    events.add(AIStreamEvent('[Responses 输出类型暂不支持: $type]'));
  }
  return events;
}

/// Converts a completed non-streaming Responses object into the same events
/// emitted by the SSE parser, including images and function calls.
List<AIStreamEvent> parseResponsesOutput(Map<String, dynamic> response) {
  final acc = ResponsesStreamAccumulator();
  final events = <AIStreamEvent>[];
  final usage = normalizeResponsesUsage(response['usage']);
  if (usage != null) events.add(AIStreamEvent('', usage: usage));
  final output = response['output'];
  if (output is List) {
    for (var i = 0; i < output.length; i++) {
      final item = output[i];
      if (item is Map) {
        _recordOutputItem(Map<String, dynamic>.from(item), i, acc, events);
      }
    }
  }
  final calls = buildResponsesToolCallEvent(acc);
  if (calls != null) events.add(calls);
  return events;
}

AIStreamEvent? buildResponsesToolCallEvent(ResponsesStreamAccumulator acc) {
  if (acc.functionCalls.isEmpty) return null;
  final calls = acc.functionCalls.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  return AIStreamEvent(
    '',
    toolCalls: [
      for (final entry in calls)
        {
          'id': entry.value['call_id'] as String? ??
              entry.value['id'] as String? ??
              'call_${entry.key}',
          'type': 'function',
          'function': {
            'name': entry.value['name'] as String? ?? 'unknown',
            'arguments': acc.argumentBuffers[entry.key]?.toString() ??
                entry.value['arguments'] as String? ??
                '{}',
          },
        },
    ],
  );
}

void _recordOutputItem(
  Map<String, dynamic> item,
  int index,
  ResponsesStreamAccumulator acc,
  List<AIStreamEvent> events, {
  bool includeReasoning = true,
  bool streamingReasoning = false,
  int? reasoningOutputIndex,
}) {
  final itemId = item['id'] as String?;
  final type = item['type'] as String?;
  if (type == 'function_call') {
    acc.functionCalls[index] = Map<String, dynamic>.from(item);
    final arguments = item['arguments'] as String?;
    if (arguments != null && arguments.isNotEmpty) {
      acc.argumentBuffers[index] = StringBuffer(arguments);
    }
  } else if (type == 'image_generation_call') {
    final result = item['result'];
    if (result is String &&
        result.isNotEmpty &&
        acc.emittedImageItems.add('output:$index')) {
      final dataUri = RegExp(
        r'^data:([^;,]+);base64,(.*)$',
        dotAll: true,
      ).firstMatch(result);
      final outputFormat = item['output_format'] as String?;
      final outputMime = item['mime_type'] as String? ??
          switch (outputFormat?.toLowerCase()) {
            'jpeg' || 'jpg' => 'image/jpeg',
            'webp' => 'image/webp',
            _ => 'image/png',
          };
      events.add(
        AIStreamEvent(
          '',
          images: [
            AIStreamImage(
              mimeType: dataUri?.group(1) ?? outputMime,
              base64Data: dataUri?.group(2) ?? result,
            ),
          ],
        ),
      );
    }
  } else if (type == 'reasoning') {
    final (output, id) = acc._identityFor(reasoningOutputIndex, itemId);
    if (includeReasoning) {
      final summary = item['summary'];
      if (summary is List) {
        for (var summaryIndex = 0;
            summaryIndex < summary.length;
            summaryIndex++) {
          final part = summary[summaryIndex];
          if (part is! Map || part['type'] != 'summary_text') continue;
          final text = part['text'];
          if (text is! String || text.isEmpty) continue;
          if (streamingReasoning) {
            _emitCompletedReasoningSummary(
              text,
              output,
              part['index'] as int? ?? summaryIndex,
              acc,
              events,
              itemId: id,
              hasSiblingParts: summary.length > 1,
            );
          } else {
            events.add(AIStreamEvent(text, isReasoning: true));
          }
        }
      }
    }
  } else if (type == 'message') {
    final content = item['content'];
    if (content is List) {
      for (var partIndex = 0; partIndex < content.length; partIndex++) {
        final part = content[partIndex];
        if (part is! Map) continue;
        final type = part['type'];
        if (type == 'output_text') {
          // In completed response events the streamed delta already delivered
          // this text. Non-stream parsing handles it separately below.
          continue;
        }
        if (type == 'image' || type == 'output_image') {
          final image = part['result'] ?? part['image_url'];
          if (image is String &&
              image.isNotEmpty &&
              acc.emittedImageItems.add('output:$index:content:$partIndex')) {
            final dataUri = RegExp(
              r'^data:([^;,]+);base64,(.*)$',
              dotAll: true,
            ).firstMatch(image);
            if (dataUri != null) {
              events.add(
                AIStreamEvent(
                  '',
                  images: [
                    AIStreamImage(
                      mimeType: dataUri.group(1) ?? 'image/png',
                      base64Data: dataUri.group(2) ?? '',
                    ),
                  ],
                ),
              );
            }
          }
        } else if (type is String &&
            type != 'output_text' &&
            type != 'refusal' &&
            acc.emittedUnsupportedItems
                .add('output:$index:content:$partIndex')) {
          events.add(AIStreamEvent('[Responses 输出类型暂不支持: $type]'));
        }
      }
    }
  } else if (type != null && acc.emittedUnsupportedItems.add('output:$index')) {
    events.add(AIStreamEvent('[Responses 输出类型暂不支持: $type]'));
  }
}

void _emitCompletedReasoningSummary(
  String text,
  int? output,
  int? summary,
  ResponsesStreamAccumulator acc,
  List<AIStreamEvent> events, {
  String? itemId,
  bool hasSiblingParts = false,
}) {
  // Prefer a known item and part. Some compatible servers omit indices on
  // either deltas or snapshots, so use matching text only as a fallback.
  _ReasoningSummary? match;
  _ReasoningSummary? ordered;
  var longestPrefix = -1;
  for (final part in acc._summaries.reversed) {
    if (!part.compatible(output, summary, itemId)) continue;
    if (part.identifies(output, summary, itemId)) {
      match = part;
      ordered = null;
      break;
    }
    final sameItem = (output != null && output == part.outputIndex) ||
        (itemId != null && itemId == part.itemId);
    final announced = part.announcedIndex != null &&
        (summary == null
            ? part.acceptsDeltas && part.completed == null
            : part.announcedIndex == summary);
    // In a multi-part snapshot an unannounced earlier part can shift
    // inferred indices. Require a matching prefix before consuming one.
    if (sameItem && announced && !hasSiblingParts) ordered ??= part;
    final prefix = part.completed ?? part.streamed;
    if (prefix != text &&
        (part.completed != null || !text.startsWith(prefix))) {
      continue;
    }
    if (announced ||
        (sameItem &&
            summary == null &&
            part.completed == null &&
            part.acceptsDeltas)) {
      ordered ??= part;
    }
    if (prefix.length > longestPrefix) {
      match = part;
      longestPrefix = prefix.length;
    }
  }
  match = ordered ?? match;
  final part = match ?? _ReasoningSummary(output, summary, itemId);
  if (match == null) acc._summaries.add(part);
  // Bind missing indices so a second output with identical text stays distinct.
  part.bind(output, summary, itemId);
  if (part.completed != null) return;
  part.completed = text;
  final streamed = part.streamed;
  if (text.startsWith(streamed) && text.length > streamed.length) {
    events
        .add(AIStreamEvent(text.substring(streamed.length), isReasoning: true));
  }
}

Map<String, dynamic>? normalizeResponsesUsage(dynamic value) {
  if (value is! Map) return null;
  final input = _number(value['input_tokens']);
  final output = _number(value['output_tokens']);
  final result = <String, dynamic>{};
  if (input != null) result['inputTokens'] = input.toInt();
  if (output != null) result['outputTokens'] = output.toInt();
  final inputDetails = value['input_tokens_details'];
  final outputDetails = value['output_tokens_details'];
  if (inputDetails is Map && _number(inputDetails['cached_tokens']) != null) {
    result['cachedInputTokens'] =
        _number(inputDetails['cached_tokens'])!.toInt();
  }
  if (outputDetails is Map &&
      _number(outputDetails['reasoning_tokens']) != null) {
    result['reasoningTokens'] =
        _number(outputDetails['reasoning_tokens'])!.toInt();
  }
  final cost = _number(value['total_cost']) ?? _number(value['cost']);
  if (cost != null && cost.isFinite) result['cost'] = cost.toDouble();
  return result.isEmpty ? null : result;
}

num? _number(dynamic value) {
  final parsed = value is num
      ? value
      : value is String
          ? num.tryParse(value)
          : null;
  return parsed != null && parsed.isFinite ? parsed : null;
}

/// Extracts user-visible text from a complete Responses object.
String responsesText(Map<String, dynamic> response) {
  final text = StringBuffer();
  final output = response['output'];
  if (output is List) {
    for (final item in output) {
      if (item is! Map || item['type'] != 'message') continue;
      final content = item['content'];
      if (content is! List) continue;
      for (final part in content) {
        if (part is Map) {
          final type = part['type'];
          if (type == 'output_text' && part['text'] is String) {
            text.write(part['text']);
          } else if (type == 'refusal' && part['refusal'] is String) {
            text.write(part['refusal']);
          }
        }
      }
    }
  }
  return text.toString();
}
