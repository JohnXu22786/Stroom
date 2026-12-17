import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/ai_stream_event.dart';

/// Public listing only. A listed model does not establish account access.
Future<Map<String, String>> listHuggingChatModels(http.Client client) async {
  try {
    final request = http.Request(
      'GET',
      Uri.https('huggingface.co', '/chat/api/v2/models'),
    )..followRedirects = false;
    final response = await client.send(request);
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw const FormatException();
    }
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > 8 * 1024 * 1024) {
        throw const FormatException();
      }
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes));
    final items = data is Map ? data['json'] : null;
    if (items is! List || items.isEmpty) {
      throw const FormatException();
    }
    final models = <String, String>{};
    for (final item in items) {
      final id = item is Map ? item['id'] : null;
      if (id is! String ||
          id.trim().isEmpty ||
          id.trim() != id ||
          models.containsKey(id)) {
        throw const FormatException();
      }
      final name = item['displayName'];
      models[id] = name is String && name.trim().isNotEmpty ? name : id;
    }
    return models;
  } catch (_) {
    throw StateError('HuggingChat catalog unavailable');
  }
}

/// Caller owns the account-scoped client and selects an entitled model.
Stream<AIStreamEvent> sendHuggingChat(
  http.Client client, {
  required String model,
  required String text,
  bool Function()? cancelled,
  Future<void> Function(String thread)? cleanup,
}) async* {
  if (model.trim().isEmpty || text.trim().isEmpty) {
    throw ArgumentError('Missing model or input');
  }
  Uri endpoint(String path) => Uri.https('huggingface.co', '/chat/$path');
  Future<http.ByteStream> send(http.BaseRequest request) async {
    if (cancelled?.call() == true) throw StateError('HuggingChat cancelled');
    final response = await client.send(request..followRedirects = false);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await response.stream.listen(null).cancel();
      throw StateError('HuggingChat request failed');
    }
    return response.stream;
  }

  Future<String> identifier(http.Request request, String field) async {
    final bytes = await send(request);
    try {
      final result = jsonDecode(await bytes.bytesToString());
      final body = result is Map && result.containsKey('json')
          ? result['json']
          : result;
      if (field == 'rootMessageId' && body is Map) {
        final models = [
          for (final key in ['model', 'modelId'])
            if (body.containsKey(key)) body[key],
        ];
        if (models.isEmpty || models.any((value) => value != model)) {
          throw StateError('Unexpected HuggingChat conversation model');
        }
      }
      final id = body is Map ? body[field] : null;
      if (id is String && RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) return id;
    } on FormatException {
      throw StateError('Invalid HuggingChat metadata');
    }
    throw StateError('Missing HuggingChat identifier');
  }

  final thread = await identifier(
    http.Request('POST', endpoint('conversation'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'model': model}),
    'conversationId',
  );
  try {
    final root = await identifier(
      http.Request('GET', endpoint('api/v2/conversations/$thread')),
      'rootMessageId',
    );
    final message = http.MultipartRequest(
      'POST',
      endpoint('conversation/$thread'),
    )..fields['data'] = jsonEncode({'inputs': text, 'id': root});
    yield* decodeHuggingChat(await send(message));
  } finally {
    // Only the ID returned by this turn's creation request is eligible.
    if (cleanup != null && RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(thread)) {
      try {
        await cleanup(thread);
      } catch (_) {
        // Cleanup must not replace the answer or trigger a duplicate turn.
      }
    }
  }
}

/// HuggingChat MessageUpdate JSONL, OmniRoute d1ba822 huggingchat.ts.
Stream<AIStreamEvent> decodeHuggingChat(Stream<List<int>> bytes) async* {
  final answer = StringBuffer();
  try {
    await for (final line
        in utf8.decoder.bind(bytes).transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      final frame = jsonDecode(line);
      if (frame is! Map) throw StateError('Invalid HuggingChat update');
      switch (frame['type']) {
        case 'status':
          if (frame['status'] == 'error') {
            throw StateError('HuggingChat generation failed');
          }
        case 'reasoning':
        case 'stream':
          final thinking = frame['type'] == 'reasoning';
          if (thinking && frame['subtype'] != 'stream') continue;
          final token = frame['token'];
          if (token is! String) throw StateError('Missing HuggingChat token');
          final text = token.replaceFirst(RegExp(r'\x00+$'), '');
          if (text.isEmpty) continue;
          if (!thinking) answer.write(text);
          yield AIStreamEvent(text, isReasoning: thinking);
        case 'finalAnswer':
          final full = frame['text'];
          if (full is! String ||
              full.isEmpty ||
              !full.startsWith(answer.toString())) {
            throw StateError('Invalid HuggingChat completion');
          }
          if (full.length > answer.length) {
            yield AIStreamEvent(full.substring(answer.length));
          }
          return;
      }
    }
  } on FormatException {
    throw StateError('Malformed HuggingChat update');
  }
  throw StateError('Incomplete HuggingChat response');
}
