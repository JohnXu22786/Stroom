import 'dart:convert';

/// One WebSocket message can carry adjacent JSON objects. Accept only
/// complete UTF-8 messages. Unknown binary envelopes need separate decoding.
Stream<Map<String, dynamic>> museSparkFrames(Stream<Object?> messages) async* {
  var remaining = 16 * 1024 * 1024;
  const invalid = FormatException('Invalid Meta AI message');
  await for (final message in messages) {
    final String text;
    if (message is String) {
      text = message;
    } else if (message is List<int> && message.length <= remaining) {
      try {
        text = utf8.decode(message);
      } on FormatException {
        throw invalid;
      }
    } else {
      throw invalid;
    }
    remaining -= message is List<int> ? message.length : text.length;
    if (remaining < 0) {
      throw invalid;
    }
    var depth = 0;
    var start = 0;
    var quoted = false;
    var escaped = false;
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (depth == 0) {
        if (c == 32 || c == 9 || c == 10 || c == 13) {
          continue;
        }
        if (c != 123) {
          throw invalid;
        }
        start = i;
      }
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (c == 92) {
          escaped = true;
        } else if (c == 34) {
          quoted = false;
        }
      } else if (c == 34) {
        quoted = true;
      } else if (c == 123 || c == 91) {
        if (++depth > 64) {
          throw invalid;
        }
      } else if (c == 125 || c == 93) {
        if (--depth == 0) {
          try {
            yield jsonDecode(text.substring(start, i + 1))
                as Map<String, dynamic>;
          } on FormatException {
            throw invalid;
          }
        }
      }
    }
    if (depth != 0) {
      throw invalid;
    }
  }
}
