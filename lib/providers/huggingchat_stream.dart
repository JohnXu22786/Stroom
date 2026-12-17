import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/ai_stream_event.dart';

/// Caller owns the account-scoped client and selects an entitled model.
Stream<AIStreamEvent> sendHuggingChat(
  http.Client client, {
  required String model,
  required String text,
  bool Function()? cancelled,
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
      final id = result is Map ? result[field] : null;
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
  final root = await identifier(
    http.Request('GET', endpoint('api/v2/conversations/$thread')),
    'rootMessageId',
  );
  final message = http.MultipartRequest(
    'POST',
    endpoint('conversation/$thread'),
  )..fields['data'] = jsonEncode({'inputs': text, 'id': root});
  yield* decodeHuggingChat(await send(message));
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
