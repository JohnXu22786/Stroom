import 'dart:convert';

import '../models/ai_stream_event.dart';

/// Runs on a dedicated, already connected socket. Its owner handles cancellation
/// and closes the socket. The invocation callback must check current authority.
Stream<AIStreamEvent> startM365Turn({
  required Stream<String> incoming,
  required void Function(String) send,
  required void Function() invoke,
  Duration timeout = const Duration(seconds: 15),
}) {
  Stream<Map<String, dynamic>> records() async* {
    var ready = false;
    send('{"protocol":"json","version":1}\x1e');
    await for (final record in m365Frames(incoming.timeout(timeout))) {
      if (!ready) {
        if (record.isNotEmpty) throw StateError('M365 handshake failed');
        ready = true;
        send('{"type":6}\x1e');
        invoke();
      } else {
        if (record.isEmpty) throw StateError('Repeated M365 handshake');
        yield record;
      }
    }
    if (!ready) throw StateError('Missing M365 handshake');
  }

  return decodeM365Turn(records());
}

/// Text WebSocket payloads, one invocation per socket.
Stream<Map<String, dynamic>> m365Frames(Stream<String> chunks) async* {
  final buffer = StringBuffer();
  await for (final chunk in chunks) {
    var start = 0;
    while (start < chunk.length) {
      final end = chunk.indexOf('\x1e', start);
      final stop = end < 0 ? chunk.length : end;
      if (buffer.length + stop - start > 8 * 1024 * 1024) {
        throw StateError('Oversized M365 frame');
      }
      buffer.write(chunk.substring(start, stop));
      if (end < 0) break;
      final Object? frame;
      try {
        frame = jsonDecode(buffer.toString());
      } on FormatException {
        throw StateError('Malformed M365 frame');
      }
      if (frame is! Map<String, dynamic>)
        throw StateError('Invalid M365 frame');
      buffer.clear();
      yield frame;
      start = end + 1;
    }
  }
  if (buffer.isNotEmpty) throw StateError('Truncated M365 frame');
}

/// One isolated M365 invocation after SignalR framing and handshake.
/// Protocol evidence: OmniRoute d1ba822, copilot-m365-frames.ts.
Stream<AIStreamEvent> decodeM365Turn(
  Stream<Map<String, dynamic>> frames,
) async* {
  var text = '';
  String? fallback;
  await for (final frame in frames) {
    if (frame['error'] != null || frame['type'] == 7) {
      throw StateError('M365 invocation failed');
    }
    if (frame.containsKey('invocationId') && frame['invocationId'] != '0') {
      throw StateError('Unexpected M365 invocation');
    }
    switch (frame['type']) {
      case 3:
        if (text.isEmpty && fallback != null) {
          text = fallback;
          if (text.trim().isNotEmpty) yield AIStreamEvent(text);
        }
        if (text.trim().isEmpty) throw StateError('Empty M365 response');
        return;
      case 2:
        final item = frame['item'];
        if (item is! Map || item['error'] != null)
          throw StateError('Invalid M365 result');
        final result = item['result'];
        if (result is! Map ||
            result['error'] != null ||
            (result['value'] != null && result['value'] != 'Success')) {
          throw StateError('M365 result failed');
        }
        final message = result['message'];
        if (message is String && message.isNotEmpty) {
          if (message.length > 8 * 1024 * 1024)
            throw StateError('Oversized M365 answer');
          fallback = message;
        }
      case 1 when frame['target'] == 'update':
        final args = frame['arguments'];
        if (args is! List || args.isEmpty || args.first is! Map) {
          throw StateError('Invalid M365 update');
        }
        final update = args.first as Map;
        final messages = update['messages'] ?? const [];
        if (messages is! List) throw StateError('Invalid M365 messages');
        String? snapshot;
        for (final message in messages) {
          if (message is! Map) throw StateError('Invalid M365 message');
          final value = message['text'];
          if (message['author'] == 'bot' &&
              (message['messageType'] == null ||
                  message['messageType'] == 'Chat') &&
              (message['contentType'] == null ||
                  message['contentType'] == 'Text') &&
              value is String &&
              value.isNotEmpty)
            snapshot = value;
        }
        String delta;
        if (snapshot != null) {
          if (!snapshot.startsWith(text))
            throw StateError('M365 answer rewritten');
          delta = snapshot.substring(text.length);
        } else {
          if (messages.isNotEmpty) continue;
          final cursor = update['writeAtCursor'];
          if (cursor == null) continue;
          if (cursor is! String) throw StateError('Invalid M365 cursor');
          delta = cursor;
        }
        if (text.length + delta.length > 8 * 1024 * 1024)
          throw StateError('Oversized M365 answer');
        if (delta.isNotEmpty) {
          text += delta;
          yield AIStreamEvent(delta);
        }
    }
  }
  throw StateError('Incomplete M365 response');
}
